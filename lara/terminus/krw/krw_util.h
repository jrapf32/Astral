#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

BOOL KRWIsCanonicalKernelAddress(uint64_t address);
BOOL KRWHardwareMTEEnabled(void);
NSString *KRWHex64(uint64_t value);

// Memory Integrity Enforcement (A19 / A19 Pro / M5+) stores a 4-bit logical
// tag in bits 59:56 of every tagged kernel pointer. These helpers let callers
// extract, apply, or copy that tag without accidentally stripping it.
uint8_t KRWGetMTETag(uint64_t pointer);
uint64_t KRWSetMTETag(uint64_t pointer, uint8_t tag);
uint64_t KRWPreserveMTETag(uint64_t destination, uint64_t source);

uint32_t KRWRead32(NSData *data, NSUInteger offset);
uint64_t KRWRead64(NSData *data, NSUInteger offset);
BOOL KRWWrite32(NSMutableData *data, NSUInteger offset, uint32_t value);
BOOL KRWWrite64(NSMutableData *data, NSUInteger offset, uint64_t value);

NS_ASSUME_NONNULL_END
