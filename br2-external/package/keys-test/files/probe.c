// SPDX-License-Identifier: GPL-2.0-or-later
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <unistd.h>
#include <bpf/bpf.h>
#include <bpf/libbpf.h>

#include "keys_test.h"
#include "probe.skel.h"

/* Keep the generated skeleton and atomic access to its BSS on the C side. */
struct probe_bpf *probe_open(uint64_t gc_func)
{
	struct probe_bpf *skel;
	int ret;

	skel = probe_bpf__open_and_load();
	if (!skel)
		return NULL;
	skel->bss->gc_func = gc_func;
	ret = probe_bpf__attach(skel);
	if (ret < 0) {
		probe_bpf__destroy(skel);
		errno = -ret;
		return NULL;
	}
	return skel;
}

void probe_close(struct probe_bpf *skel)
{
	probe_bpf__destroy(skel);
}

void probe_counts(struct probe_bpf *skel, uint64_t counts[3])
{
	counts[0] = __atomic_load_n(&skel->bss->total_queued, __ATOMIC_ACQUIRE);
	counts[1] = __atomic_load_n(&skel->bss->total_started, __ATOMIC_ACQUIRE);
	counts[2] = __atomic_load_n(&skel->bss->total_ended, __ATOMIC_ACQUIRE);
}

void probe_start(struct probe_bpf *skel)
{
	skel->bss->stats = (struct keygc_stats){};
	skel->bss->run_start_ns = 0;
	__atomic_store_n(&skel->bss->active, 1, __ATOMIC_RELEASE);
}

int probe_stop(struct probe_bpf *skel, struct keygc_stats *stats, size_t size)
{
	struct bpf_program *prog;

	__atomic_store_n(&skel->bss->active, 0, __ATOMIC_RELEASE);
	if (size != sizeof(*stats)) {
		errno = EINVAL;
		return -1;
	}
	*stats = skel->bss->stats;
	bpf_object__for_each_program(prog, skel->obj) {
		struct bpf_prog_info info = {};
		uint32_t len = sizeof(info);

		if (bpf_prog_get_info_by_fd(bpf_program__fd(prog), &info, &len))
			return -1;
		if (info.recursion_misses) {
			dprintf(STDERR_FILENO,
				"%s: %" PRIu64 " recursive trace misses\n",
				bpf_program__name(prog),
				(uint64_t)info.recursion_misses);
			errno = EOVERFLOW;
			return -1;
		}
	}
	return 0;
}
