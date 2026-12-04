/* Helpers force-included into host compilations on Darwin.
 *
 * libiberty's qsort.c includes only <stdlib.h>; unlike glibc, the macOS
 * stdlib.h does not pull in ssize_t, so include <sys/types.h>.
 *
 * The Andes binutils RISC-V backend uses the BSD uint type, which the macOS
 * SDK does not declare.
 */
#ifndef NDS_DARWIN_COMPAT_H
#define NDS_DARWIN_COMPAT_H

#include <sys/types.h>

#if !defined(__cplusplus)
typedef unsigned int uint;
#endif

#endif /* NDS_DARWIN_COMPAT_H */
