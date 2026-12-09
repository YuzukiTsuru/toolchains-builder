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

#if defined(__cplusplus)
/* GCC's system.h includes safe-ctype.h, which defines toupper/tolower and
   friends as poison macros.  libc++'s <locale> declares member functions
   with those names, so parse the C++ headers that pull it in first.  */
#include <map>
#include <vector>
#else
typedef unsigned int uint;
#endif

#endif /* NDS_DARWIN_COMPAT_H */
