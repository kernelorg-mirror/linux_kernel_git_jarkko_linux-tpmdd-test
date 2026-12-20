/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifndef KEYS_TEST_H
#define KEYS_TEST_H

#ifndef __VMLINUX_H__
#include <stdint.h>
#endif

struct keygc_stats {
	uint64_t queued;
	uint64_t started;
	uint64_t ended;
	uint64_t errors;
	uint64_t count;
	uint64_t total_ns;
	uint64_t min_ns;
	uint64_t max_ns;
	uint64_t sum_sq_lo;
	uint64_t sum_sq_hi;
};

#endif /* KEYS_TEST_H */
