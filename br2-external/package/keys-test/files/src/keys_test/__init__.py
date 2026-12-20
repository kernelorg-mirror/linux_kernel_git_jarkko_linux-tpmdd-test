# SPDX-License-Identifier: GPL-2.0-or-later
"""Measure unused and expired key GC under CPU and memory load."""

import ctypes as ct
import errno
import hashlib
import multiprocessing
import os
import signal
import sys
import time
from collections.abc import Iterator
from contextlib import ExitStack, contextmanager
from dataclasses import dataclass
from multiprocessing.process import BaseProcess
from pathlib import Path
from typing import Any, NamedTuple

TIMEOUT = 600
GC_DELAY = Path("/proc/sys/kernel/keys/gc_delay")
SESSION = -3  # KEY_SPEC_SESSION_KEYRING
COPY_WORKERS = 4
DIGEST_WORKERS = 2
BUFFER_SIZE = 64 * 1024 * 1024
WORKER_KB = 2 * BUFFER_SIZE // 1024
PR_SET_PDEATHSIG = 1
interrupted = False


def interrupt(signum: int, frame: object) -> None:
    # Defer interruption until any newly acquired resources have a cleanup handler.
    global interrupted
    interrupted = True


def check_interrupt() -> None:
    if interrupted:
        raise InterruptedError("interrupted")


def check_result(result: int | None, func: Any, args: tuple[object, ...]) -> int:
    if result is None or result < 0:
        code = ct.get_errno()
        raise OSError(code, f"{func.__name__}: {os.strerror(code)}")
    return result


def bind(func: Any, result: type | None, *args: type) -> None:
    """Bind a void function or one returning -1/NULL with errno on failure."""
    func.argtypes = args
    func.restype = result
    if result is not None:
        func.errcheck = check_result


def keyutils() -> ct.CDLL:
    lib = ct.CDLL("libkeyutils.so.1", use_errno=True)
    serial = ct.c_int32
    bind(lib.keyctl_join_session_keyring, serial, ct.c_char_p)
    bind(lib.keyctl_get_keyring_ID, serial, serial, ct.c_int)
    bind(lib.add_key, serial, ct.c_char_p, ct.c_char_p, ct.c_char_p, ct.c_size_t, serial)
    bind(lib.keyctl_read, ct.c_long, serial, ct.c_void_p, ct.c_size_t)
    bind(lib.keyctl_set_timeout, ct.c_long, serial, ct.c_uint)
    bind(lib.keyctl_clear, ct.c_long, serial)
    bind(lib.keyctl_unlink, ct.c_long, serial, serial)
    bind(lib.keyctl_invalidate, ct.c_long, serial)
    return lib


def set_delay(seconds: int) -> None:
    data = f"{seconds}\n".encode()
    with GC_DELAY.open("wb", buffering=0) as stream:
        if stream.write(data) != len(data):
            raise OSError(f"{GC_DELAY}: short write")


def key_count() -> int:
    with open("/proc/key-users", encoding="ascii") as stream:
        for line in stream:
            fields = line.split()
            if len(fields) >= 3 and fields[0] == "0:":
                return int(fields[2].partition("/")[0])
    raise RuntimeError("/proc/key-users: root entry not found")


def wait_count(expected: int, interval: float = 0.1) -> None:
    deadline = time.monotonic() + TIMEOUT
    while True:
        check_interrupt()
        count = key_count()
        if count == expected:
            return
        if time.monotonic() >= deadline:
            raise TimeoutError(f"key count {count}, expected {expected}")
        time.sleep(interval)


@dataclass(slots=True)
class Population:
    lib: ct.CDLL
    rings: list[int]
    links: list[int]
    baseline: int
    trigger: int

    def verify(self, expected: int) -> None:
        wait_count(expected)
        for ring, count in zip(self.rings, self.links, strict=True):
            size = self.lib.keyctl_read(ring, None, 0)
            link_bytes = count * ct.sizeof(ct.c_int32)
            if size != link_bytes:
                raise RuntimeError(f"ring {ring}: {size} link bytes, expected {link_bytes}")

    def collect_unused(self) -> int:
        for i in range(0, len(self.rings), 2):
            check_interrupt()
            self.lib.keyctl_clear(self.rings[i])
            self.links[i] = 0
        return self.baseline + 1 + sum(self.links)

    def collect_expired(self) -> int:
        check_interrupt()
        set_delay(0)
        self.lib.keyctl_invalidate(self.trigger)
        self.links = [0] * len(self.rings)
        return self.baseline


@contextmanager
def population() -> Iterator[Population]:
    lib = keyutils()
    lib.keyctl_join_session_keyring(None)
    lib.keyctl_get_keyring_ID(-4, 1)  # KEY_SPEC_USER_KEYRING
    lib.keyctl_get_keyring_ID(-5, 1)  # KEY_SPEC_USER_SESSION_KEYRING
    with ExitStack() as cleanup:
        cleanup.callback(set_delay, int(GC_DELAY.read_text()))
        set_delay(86400)
        # The private session contains only our rings, warmup and trigger keys.
        cleanup.callback(lib.keyctl_clear, SESSION)
        rings = []
        for i in range(6):
            check_interrupt()
            ring = lib.add_key(b"keyring", f"keygc:ring:{i}".encode(), None, 0, SESSION)
            cleanup.callback(lib.keyctl_clear, ring)
            rings.append(ring)

        baseline = key_count()
        warmup = lib.add_key(b"user", b"keygc:warmup", b"x", 1, SESSION)
        lib.keyctl_unlink(warmup, SESSION)
        wait_count(baseline)
        trigger = lib.add_key(b"user", b"keygc:trigger", b"x", 1, SESSION)
        links = [0] * len(rings)
        index = 0
        while True:
            check_interrupt()
            i = index % len(rings)
            name = f"keygc:{'l' if i % 2 else 'u'}:{index // 2:08x}".encode()
            try:
                key = lib.add_key(b"user", name, b"x", 1, rings[i])
            except OSError as exc:
                if exc.errno != errno.EDQUOT:
                    raise
                break
            if i % 2:
                lib.keyctl_set_timeout(key, 1)
            links[i] += 1
            index += 1
        if index < 2:
            raise RuntimeError("key quota too small to populate both phases")
        check_interrupt()
        # Let the odd rings expire while gc_delay keeps them linked.
        time.sleep(2)
        pop = Population(lib, rings, links, baseline, trigger)
        pop.verify(baseline + 1 + index)
        yield pop


def worker(parent: int, copy: bool) -> None:
    signals = {signal.SIGINT, signal.SIGTERM}
    for sig in signals:
        signal.signal(sig, signal.SIG_DFL)
    libc = ct.CDLL(None, use_errno=True)
    bind(libc.prctl, ct.c_int, ct.c_int, ct.c_ulong, ct.c_ulong, ct.c_ulong, ct.c_ulong)
    libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    signal.pthread_sigmask(signal.SIG_UNBLOCK, signals)
    if os.getppid() != parent:
        raise RuntimeError("benchmark parent exited")
    if copy:
        memory = ct.create_string_buffer(2 * BUFFER_SIZE)
        src = ct.addressof(memory)
        dst = src + BUFFER_SIZE
        ct.memset(src, 0x5A, BUFFER_SIZE)
        ct.memset(dst, 0xA5, BUFFER_SIZE)
        while True:
            ct.memmove(dst, src, BUFFER_SIZE)
    block = bytes(4096)
    while True:
        hashlib.sha256(block).digest()


def read_kb(path: Path, field: str) -> int:
    with path.open(encoding="ascii") as stream:
        for line in stream:
            if line.startswith(field + ":"):
                return int(line.split()[1])
    raise RuntimeError(f"{path}: missing {field}")


class WorkerState(NamedTuple):
    ticks: int
    faults: int
    rss_kb: int


def worker_state(pid: int) -> WorkerState:
    proc = Path("/proc") / str(pid)
    # The comm field can contain spaces and parentheses. State is field 3.
    fields = (proc / "stat").read_bytes().rpartition(b")")[2].split()
    if len(fields) < 13 or fields[0] not in (b"R", b"S", b"D"):
        raise RuntimeError(f"worker {pid}: invalid task state")
    ticks = int(fields[11]) + int(fields[12])
    faults = int(fields[7]) + int(fields[9])
    return WorkerState(ticks, faults, read_kb(proc / "status", "VmRSS"))


def warm_up(pids: list[int]) -> None:
    deadline = time.monotonic() + TIMEOUT
    previous = [worker_state(pid) for pid in pids]
    stable_since = [state.ticks for state in previous]
    while time.monotonic() < deadline:
        check_interrupt()
        time.sleep(0.1)
        ready = True
        for i, pid in enumerate(pids):
            state = worker_state(pid)
            low_rss = i < COPY_WORKERS and state.rss_kb < WORKER_KB
            if low_rss or state.faults != previous[i].faults:
                stable_since[i] = state.ticks
            if state.ticks - stable_since[i] < 10:
                ready = False
            previous[i] = state
        if ready:
            return
    raise TimeoutError("load workers did not warm up")


def reap(process: BaseProcess) -> None:
    pid = process.pid
    process.join(TIMEOUT)
    status = process.exitcode
    if status is None:
        process.kill()
        process.join(5)
        if process.exitcode is None:
            raise TimeoutError(f"worker {pid} did not exit after SIGKILL")
    process.close()
    if status is None:
        raise TimeoutError(f"worker {pid} ignored SIGTERM")
    if status != -signal.SIGTERM:
        raise RuntimeError(f"worker {pid} exited with status {status}")


@contextmanager
def load() -> Iterator[None]:
    available = read_kb(Path("/proc/meminfo"), "MemAvailable")
    required = 2 * COPY_WORKERS * WORKER_KB
    if available < required:
        raise RuntimeError(f"insufficient MemAvailable: {available} kB (need {required} kB)")
    context = multiprocessing.get_context("fork")
    pids = []
    with ExitStack() as cleanup, ExitStack() as shutdown:
        saved = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGINT, signal.SIGTERM})
        try:
            for i in range(COPY_WORKERS + DIGEST_WORKERS):
                check_interrupt()
                process = context.Process(target=worker, args=(os.getpid(), i < COPY_WORKERS))
                process.start()
                cleanup.callback(reap, process)
                shutdown.callback(process.terminate)
                if process.pid is None:
                    raise RuntimeError("worker did not start")
                pids.append(process.pid)
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, saved)
        warm_up(pids)
        yield
        for i, pid in enumerate(pids):
            check_interrupt()
            rss = worker_state(pid).rss_kb
            if i < COPY_WORKERS and rss < WORKER_KB:
                raise RuntimeError(f"worker {pid} resident memory dropped to {rss} kB")


class Trace(ct.Structure):
    # Field order matches struct keygc_stats in keys_test.h.
    _fields_ = [(name, ct.c_uint64) for name in (
        "queued", "started", "ended", "errors", "count", "total_ns",
        "min_ns", "max_ns", "sum_sq_lo", "sum_sq_hi",
    )]


@dataclass(frozen=True, slots=True)
class Stats:
    count: int
    total: int
    minimum: int
    maximum: int
    sum_sq: int

    def __add__(self, other: "Stats") -> "Stats":
        return Stats(self.count + other.count, self.total + other.total,
                     min(self.minimum, other.minimum), max(self.maximum, other.maximum),
                     self.sum_sq + other.sum_sq)

    def report(self, label: str) -> None:
        mean = self.total / self.count / 1e6
        diff = max(0, self.sum_sq * self.count - self.total ** 2)
        variance = diff / (self.count ** 2 * 10**12)
        print(f"{label:<9} min={self.minimum / 1e6:.3f} avg={mean:.3f} "
              f"max={self.maximum / 1e6:.3f} var={variance:.3f}")


def gc_address() -> int:
    with open("/proc/kallsyms", "rb") as stream:
        for line in stream:
            fields = line.split()
            if len(fields) >= 3 and fields[2] == b"key_garbage_collector":
                address = int(fields[0], 16)
                if address:
                    return address
                break
    raise RuntimeError("failed to resolve key_garbage_collector in /proc/kallsyms")


class Probe:
    def __init__(self) -> None:
        lib = ct.CDLL(str(Path(__file__).resolve().with_name("probe.so")), use_errno=True)
        bind(lib.probe_open, ct.c_void_p, ct.c_uint64)
        bind(lib.probe_close, None, ct.c_void_p)
        bind(lib.probe_counts, None, ct.c_void_p, ct.POINTER(ct.c_uint64))
        bind(lib.probe_start, None, ct.c_void_p)
        bind(lib.probe_stop, ct.c_int, ct.c_void_p, ct.POINTER(Trace), ct.c_size_t)
        self.lib = lib
        self.handle = lib.probe_open(gc_address())

    def close(self) -> None:
        self.lib.probe_close(self.handle)

    def drain(self) -> None:
        deadline = time.monotonic() + TIMEOUT
        previous = None
        counts = (ct.c_uint64 * 3)()
        while time.monotonic() < deadline:
            check_interrupt()
            self.lib.probe_counts(self.handle, counts)
            queued, started, ended = counts
            if queued == started == ended == previous:
                return
            previous = ended
            time.sleep(0.01)
        raise TimeoutError("GC workqueue did not drain")

    def measure(self, pop: Population, *, expired: bool) -> Stats:
        self.drain()
        with load():
            trace = Trace()
            self.lib.probe_start(self.handle)
            try:
                expected = pop.collect_expired() if expired else pop.collect_unused()
                wait_count(expected, 0.01)
                self.drain()
            finally:
                self.lib.probe_stop(self.handle, ct.byref(trace), ct.sizeof(trace))
            pop.verify(expected)
        if (not trace.count or trace.errors or trace.min_ns > trace.max_ns or
                not trace.queued == trace.started == trace.ended == trace.count):
            raise RuntimeError("inconsistent workqueue trace statistics")
        return Stats(trace.count, trace.total_ns, trace.min_ns, trace.max_ns,
                     (trace.sum_sq_hi << 64) | trace.sum_sq_lo)


def run() -> None:
    if os.geteuid():
        raise PermissionError("keys_test must run as root")
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP, signal.SIGPIPE):
        signal.signal(sig, interrupt)
    os.sched_setaffinity(0, {0})
    with ExitStack() as cleanup:
        probe = Probe()
        cleanup.callback(probe.close)
        pop = cleanup.enter_context(population())
        unused = probe.measure(pop, expired=False)
        expired = probe.measure(pop, expired=True)
        unused.report("unused:")
        expired.report("expired:")
        (unused + expired).report("combined:")
        sys.stdout.flush()


def main() -> None:
    try:
        run()
    except (OSError, RuntimeError, ValueError) as error:
        sys.exit(str(error))
