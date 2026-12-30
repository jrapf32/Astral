#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

BOOL KRWIsCanonicalKernelAddress(uint64_t address);
NSString *KRWHex64(uint64_t value);

uint32_t KRWRead32(NSData *data, NSUInteger offset);
uint64_t KRWRead64(NSData *data, NSUInteger offset);
BOOL KRWWrite32(NSMutableData *data, NSUInteger offset, uint32_t value);
BOOL KRWWrite64(NSMutableData *data, NSUInteger offset, uint64_t value);

/// True on A19 / M5 and newer (hw.optional.arm.FEAT_MTE*).
/// On these devices kernel data pointers carry a 4-bit logical tag in bits 59:56.
BOOL KRWHardwareMTEEnabled(void);

/// Extract the 4-bit MTE logical tag from bits 59:56.
static inline uint64_t KRWGetMTETag(uint64_t ptr) {
    return ptr & 0x0F00000000000000ULL;
}

/// Put an MTE tag back onto a canonicalized pointer (Cyanide kptr_strip style).
/// Safe to call on non-MTE devices; it is a no-op when the tag is zero.
static inline uint64_t KRWPreserveMTETag(uint64_t canonical, uint64_t original) {
    return (canonical & ~0x0F00000000000000ULL) | KRWGetMTETag(original);
}

/// Untag only for range checks. The actual read/write must keep the original tagged address.
static inline uint64_t KRWUntagForRangeCheck(uint64_t addr) {
    if (!addr || !KRWHardwareMTEEnabled()) return addr;
    return addr | 0x0F00000000000000ULL;
}

NS_ASSUME_NONNULL_END
