#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^krw_log_block_t)(NSString *line);

typedef NS_ENUM(NSInteger, KRWStatus) {
    KRWStatusOK = 0,
    KRWStatusNotReady = -1,
    KRWStatusInvalidArgument = -2,
    KRWStatusOutOfRange = -3,
    KRWStatusPrimitiveFailed = -4,
};

/// Runtime kernel addresses for the active session. Both values are measured
/// in bytes. `kernelBase` is the loaded Mach-O header address and
/// `kernelSlide` is the amount added to an unslid kernelcache address.
typedef struct {
    uint64_t kernelSlide;
    uint64_t kernelBase;
} KRWInfo;

/// Initializes one process-wide kernel read/write session. Terminus selects
/// the usable carrier from the running kernel and ANE. A successful return
/// guarantees that both buffer functions below are available. Calls are
/// serialized, so callers can use the API from different threads. A repeated
/// call returns success when the existing session is ready. After a setup
/// failure, the next call finishes any incomplete cleanup before it retries.
FOUNDATION_EXPORT int krw_init(krw_log_block_t _Nullable logger);

/// Restores kernel state owned by the session and releases its resources.
/// Call this before the process exits. The socket carrier uses an app-backed
/// receive-queue header until this function restores the six kernel queue
/// words. Closing that socket first can panic the kernel.
FOUNDATION_EXPORT int krw_deinit(void);

/// Temporarily restores the kernel socket receive queue and releases the
/// socket carrier's descriptors/page while keeping the initialized context
/// available for krw_resume. Call before backgrounding or suspending the app
/// so a later force-quit cannot close the carrier socket with a fake queue.
FOUNDATION_EXPORT int krw_suspend(void);

/// Reactivates the carrier after krw_suspend. The exact kernelcache target is
/// still resident in the context; this re-runs the ANE-assisted socket carrier
/// setup and selects the socket primitives again.
FOUNDATION_EXPORT int krw_resume(void);

/// Copies `size` bytes from mapped kernel virtual address `kaddr` into the
/// caller-owned `output` buffer. The range can be unaligned and can cross
/// kernel pages. A zero-byte request succeeds without accessing either range.
FOUNDATION_EXPORT int krw_kreadbuf(uint64_t kaddr,
                                   void *output,
                                   size_t size);

/// Copies `size` bytes from the caller-owned `input` buffer to mapped kernel
/// virtual address `kaddr`. The range can be unaligned and can cross kernel
/// pages. Terminus preserves bytes outside the requested range.
FOUNDATION_EXPORT int krw_kwritebuf(uint64_t kaddr,
                                    const void *input,
                                    size_t size);

FOUNDATION_EXPORT BOOL krw_is_ready(void);
FOUNDATION_EXPORT KRWInfo krw_info(void);
FOUNDATION_EXPORT NSString *krw_last_error(void);

NS_ASSUME_NONNULL_END
