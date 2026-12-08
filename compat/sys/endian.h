#ifndef AIRSCAN_SYS_ENDIAN_SHIM_H
#define AIRSCAN_SYS_ENDIAN_SHIM_H
#include <libkern/OSByteOrder.h>
#define le16toh(x) ((unsigned short)OSSwapLittleToHostInt16((unsigned short)(x)))
#define le32toh(x) ((unsigned int)OSSwapLittleToHostInt32((unsigned int)(x)))
#define le64toh(x) ((unsigned long long)OSSwapLittleToHostInt64((unsigned long long)(x)))
#define be16toh(x) ((unsigned short)OSSwapBigToHostInt16((unsigned short)(x)))
#define be32toh(x) ((unsigned int)OSSwapBigToHostInt32((unsigned int)(x)))
#define be64toh(x) ((unsigned long long)OSSwapBigToHostInt64((unsigned long long)(x)))
#define htole16(x) ((unsigned short)OSSwapHostToLittleInt16((unsigned short)(x)))
#define htole32(x) ((unsigned int)OSSwapHostToLittleInt32((unsigned int)(x)))
#define htole64(x) ((unsigned long long)OSSwapHostToLittleInt64((unsigned long long)(x)))
#define htobe16(x) ((unsigned short)OSSwapHostToBigInt16((unsigned short)(x)))
#define htobe32(x) ((unsigned int)OSSwapHostToBigInt32((unsigned int)(x)))
#define htobe64(x) ((unsigned long long)OSSwapHostToBigInt64((unsigned long long)(x)))
#endif
