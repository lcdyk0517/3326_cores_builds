/* Force-included while building malisx2 for the 3326 SDK sysroot.
 * The tree calls gettid() and kcmp(), which are newer than the glibc the
 * driver must run against. glibc 2.30+ headers already declare gettid(), so
 * rename the call sites to a local syscall wrapper instead of redefining it.
 */
#pragma once

#include <sys/types.h>
#include <sys/syscall.h>
#include <unistd.h>

/* syscall() is only declared by glibc under _DEFAULT_SOURCE/_GNU_SOURCE, and
 * Mesa compiles some units in strict C11. Declare it here. */
#ifdef __cplusplus
extern "C" {
#endif
extern long syscall(long number, ...);
#ifdef __cplusplus
}
#endif

#define gettid gettid_malisx2
static inline pid_t gettid_malisx2(void)
{
	return (pid_t)syscall(SYS_gettid);
}

#ifndef KCMP_FILE
#define KCMP_FILE 0
#endif

#ifndef SYS_kcmp
#define SYS_kcmp 272
#endif
