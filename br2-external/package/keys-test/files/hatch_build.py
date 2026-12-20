# SPDX-License-Identifier: GPL-2.0-or-later

import subprocess
import sysconfig
from typing import Any

from hatchling.builders.hooks.plugin.interface import BuildHookInterface


class ProbeBuildHook(BuildHookInterface):
    def initialize(self, version: str, build_data: dict[str, Any]) -> None:
        # Disable implicit rules so a forced rebuild cannot relink vmlinux.o.
        subprocess.run(
            ["make", "-rB", "PROBE=src/keys_test/probe.so"], cwd=self.root, check=True
        )
        platform = sysconfig.get_platform().replace("-", "_")
        build_data["tag"] = f"py3-none-{platform}"
        build_data["pure_python"] = False
