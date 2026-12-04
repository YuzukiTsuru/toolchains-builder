/* The Andes binutils 2.38 RISC-V backend uses the BSD `uint` type, which
   the macOS SDK does not declare.  The nds build scripts force-include this
   header (via CFLAGS) for the binutils build on Darwin.  */
#ifndef NDS_DARWIN_UINT_H
#define NDS_DARWIN_UINT_H

#if defined(__APPLE__) && !defined(__cplusplus)
typedef unsigned int uint;
#endif

#endif /* NDS_DARWIN_UINT_H */
