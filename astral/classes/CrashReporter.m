//
//  CrashReporter.m
//  lara
//
//  Lightweight in-app crash reporting for builds that do not produce useful
//  iOS Analytics reports. Signal handlers and the uncaught-exception handler
//  append a synchronous report to Documents/lara-crash.log. A small session
//  marker survives sudden termination so the next launch can report crashes,
//  jetsam kills, or a kernel panic/reboot even when no signal handler ran.
//

#import "CrashReporter.h"

#import <Foundation/Foundation.h>
#import <errno.h>
#import <execinfo.h>
#import <fcntl.h>
#import <limits.h>
#import <signal.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <sys/ucontext.h>
#import <time.h>
#import <unistd.h>

#define LARA_CRASH_ALTSTACK_SIZE (128 * 1024)
#define LARA_CRASH_BREADCRUMB_SIZE 1024
#define LARA_CRASH_DEVICE_INFO_SIZE 512

static int gCrashFD = -1;
static volatile sig_atomic_t gHandlingCrash = 0;
static volatile sig_atomic_t gInstalled = 0;

static uint8_t gAltStack[LARA_CRASH_ALTSTACK_SIZE] __attribute__((aligned(16)));
static char gBreadcrumb[LARA_CRASH_BREADCRUMB_SIZE] = "app startup";
static char gDeviceInfo[LARA_CRASH_DEVICE_INFO_SIZE];
static char gBootSession[96];
static char gSessionPath[PATH_MAX];
static char gCrashPath[PATH_MAX];
static char gPreviousNotice[512];
static char gCrashSlide[64];

static void cr_copy(char *dst, size_t cap, const char *src) {
    if (!dst || cap == 0) return;
    if (!src) src = "";
    size_t n = strnlen(src, cap - 1);
    memcpy(dst, src, n);
    dst[n] = '\0';
}

static void cr_append(char *dst, size_t cap, size_t *len, const char *src) {
    if (!dst || !len || !src || cap == 0) return;
    if (*len >= cap - 1) return;
    size_t n = strnlen(src, cap - 1 - *len);
    memcpy(dst + *len, src, n);
    *len += n;
    dst[*len] = '\0';
}

static void cr_append_u64_dec(char *dst, size_t cap, size_t *len, uint64_t value) {
    char tmp[32];
    int i = 0;
    if (value == 0) {
        cr_append(dst, cap, len, "0");
        return;
    }
    while (value && i < (int)sizeof(tmp)) {
        tmp[i++] = (char)('0' + (value % 10));
        value /= 10;
    }
    char out[32];
    int j = 0;
    while (i > 0) out[j++] = tmp[--i];
    out[j] = '\0';
    cr_append(dst, cap, len, out);
}

static void cr_append_hex(char *dst, size_t cap, size_t *len, uint64_t value) {
    static const char digits[] = "0123456789abcdef";
    char tmp[19];
    int i = 0;
    if (value == 0) {
        cr_append(dst, cap, len, "0x0");
        return;
    }
    tmp[i++] = 'x';
    tmp[i++] = '0';
    while (value && i < (int)sizeof(tmp)) {
        tmp[i++] = digits[value & 0xf];
        value >>= 4;
    }
    char out[19];
    int j = 0;
    while (i > 0) out[j++] = tmp[--i];
    out[j] = '\0';
    cr_append(dst, cap, len, out);
}

static void cr_write_all(int fd, const char *buf, size_t len) {
    if (fd < 0 || !buf) return;
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n > 0) {
            off += (size_t)n;
            continue;
        }
        if (n < 0 && errno == EINTR) continue;
        break;
    }
}

static const char *cr_signal_name(int sig) {
    switch (sig) {
        case SIGABRT: return "SIGABRT";
        case SIGBUS: return "SIGBUS";
        case SIGFPE: return "SIGFPE";
        case SIGILL: return "SIGILL";
        case SIGSEGV: return "SIGSEGV";
        case SIGTRAP: return "SIGTRAP";
        case SIGSYS: return "SIGSYS";
#ifdef SIGXCPU
        case SIGXCPU: return "SIGXCPU";
#endif
        default: return "UNKNOWN";
    }
}

static void cr_signal_handler(int sig, siginfo_t *info, void *ucontext) {
    if (gHandlingCrash) {
        _exit(128 + sig);
    }
    gHandlingCrash = 1;
    int savedErrno = errno;

    int fd = gCrashFD;
    if (fd >= 0) {
        char line[1200];
        size_t len = 0;
        line[0] = '\0';

        cr_append(line, sizeof(line), &len, "\n=== LARA CRASH ===\n");
        cr_append(line, sizeof(line), &len, "time: ");
        cr_append_u64_dec(line, sizeof(line), &len, (uint64_t)time(NULL));
        cr_append(line, sizeof(line), &len, "\nsignal: ");
        cr_append_u64_dec(line, sizeof(line), &len, (uint64_t)sig);
        cr_append(line, sizeof(line), &len, " (");
        cr_append(line, sizeof(line), &len, cr_signal_name(sig));
        cr_append(line, sizeof(line), &len, ")\ncode: ");
        cr_append_u64_dec(line, sizeof(line), &len, info ? (uint64_t)info->si_code : 0);
        cr_append(line, sizeof(line), &len, "\nfault_addr: ");
        cr_append_hex(line, sizeof(line), &len,
                      info ? (uint64_t)(uintptr_t)info->si_addr : 0);
        cr_append(line, sizeof(line), &len, "\ndevice: ");
        cr_append(line, sizeof(line), &len, gDeviceInfo);
        cr_append(line, sizeof(line), &len, "\nbootsession: ");
        cr_append(line, sizeof(line), &len, gBootSession);
        cr_append(line, sizeof(line), &len, "\nimage_slide: ");
        cr_append(line, sizeof(line), &len, gCrashSlide);
        cr_append(line, sizeof(line), &len, "\nbreadcrumb: ");
        cr_append(line, sizeof(line), &len, gBreadcrumb);
        cr_append(line, sizeof(line), &len, "\n");

        ucontext_t *uc = (ucontext_t *)ucontext;
#if defined(__arm64__)
        if (uc) {
            struct __darwin_arm_thread_state64 state = uc->uc_mcontext->__ss;
            cr_append(line, sizeof(line), &len, "pc: ");
            cr_append_hex(line, sizeof(line), &len,
                          (uint64_t)__darwin_arm_thread_state64_get_pc(state));
            cr_append(line, sizeof(line), &len, "\nlr: ");
            cr_append_hex(line, sizeof(line), &len,
                          (uint64_t)__darwin_arm_thread_state64_get_lr(state));
            cr_append(line, sizeof(line), &len, "\nsp: ");
            cr_append_hex(line, sizeof(line), &len,
                          (uint64_t)__darwin_arm_thread_state64_get_sp(state));
            cr_append(line, sizeof(line), &len, "\nfp: ");
            cr_append_hex(line, sizeof(line), &len,
                          (uint64_t)__darwin_arm_thread_state64_get_fp(state));
            cr_append(line, sizeof(line), &len, "\nx0: ");
            cr_append_hex(line, sizeof(line), &len, (uint64_t)state.__x[0]);
            cr_append(line, sizeof(line), &len, "\nx1: ");
            cr_append_hex(line, sizeof(line), &len, (uint64_t)state.__x[1]);
            cr_append(line, sizeof(line), &len, "\n");
        }
#endif
        cr_write_all(fd, line, len);

        void *frames[96];
        int count = backtrace(frames, 96);
        if (count > 0) {
            cr_write_all(fd, "backtrace_addresses:\n", 22);
            for (int i = 0; i < count; i++) {
                char frame[64];
                size_t flen = 0;
                frame[0] = '\0';
                cr_append(frame, sizeof(frame), &flen, "  #");
                cr_append_u64_dec(frame, sizeof(frame), &flen, (uint64_t)i);
                cr_append(frame, sizeof(frame), &flen, " ");
                cr_append_hex(frame, sizeof(frame), &flen,
                              (uint64_t)(uintptr_t)frames[i]);
                cr_append(frame, sizeof(frame), &flen, "\n");
                cr_write_all(fd, frame, flen);
            }
            backtrace_symbols_fd(frames, count, fd);
        }
        cr_write_all(fd, "=== END LARA CRASH ===\n\n", 26);
        fsync(fd);
    }

    errno = savedErrno;
    signal(sig, SIG_DFL);
    raise(sig);
    _exit(128 + sig);
}

static void cr_exception_handler(NSException *exception) {
    @autoreleasepool {
        int fd = gCrashFD;
        if (fd < 0) return;
        NSString *report = [NSString stringWithFormat:
            @"\n=== LARA UNCAUGHT EXCEPTION ===\n"
             "device: %s\n"
             "bootsession: %s\n"
             "image_slide: %s\n"
             "breadcrumb: %s\n"
             "name: %@\n"
             "reason: %@\n"
             "userInfo: %@\n"
             "callStackSymbols:\n%@\n"
             "=== END LARA EXCEPTION ===\n\n",
            gDeviceInfo, gBootSession, gCrashSlide, gBreadcrumb,
            exception.name ?: @"(null)",
            exception.reason ?: @"(null)",
            exception.userInfo ?: @{},
            [exception.callStackSymbols componentsJoinedByString:@"\n"]];
        NSData *data = [report dataUsingEncoding:NSUTF8StringEncoding];
        if (data.length) {
            cr_write_all(fd, (const char *)data.bytes, (size_t)data.length);
            fsync(fd);
        }
    }
}

static NSString *cr_documents_dir(void) {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES);
    return dirs.firstObject ?: NSTemporaryDirectory();
}

static NSString *cr_sysctl_string(const char *name) {
    char buffer[256] = {0};
    size_t size = sizeof(buffer) - 1;
    if (sysctlbyname(name, buffer, &size, NULL, 0) != 0) return @"";
    buffer[size] = '\0';
    return [NSString stringWithUTF8String:buffer] ?: @"";
}

static void cr_write_marker(NSString *state) {
    if (gSessionPath[0] == '\0') return;
    @autoreleasepool {
        NSString *content = [NSString stringWithFormat:
            @"boot=%@\nstate=%@\nstarted=%lld\nstage=%s\n",
            [NSString stringWithUTF8String:gBootSession] ?: @"",
            state ?: @"active",
            (long long)time(NULL),
            gBreadcrumb];
        NSError *error = nil;
        [content writeToFile:[NSString stringWithUTF8String:gSessionPath]
                  atomically:YES
                    encoding:NSUTF8StringEncoding
                       error:&error];
        if (error) {
            // Fall back to a raw fd write if Foundation cannot create the marker.
            int fd = open(gSessionPath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd >= 0) {
                NSData *data = [content dataUsingEncoding:NSUTF8StringEncoding];
                if (data.length)
                    cr_write_all(fd, (const char *)data.bytes, (size_t)data.length);
                close(fd);
            }
        }
    }
}

static void cr_check_previous_session(NSString *docs) {
    NSString *markerPath = [docs stringByAppendingPathComponent:@".lara_active_session"];
    NSError *error = nil;
    NSString *content = [NSString stringWithContentsOfFile:markerPath
                                                  encoding:NSUTF8StringEncoding
                                                     error:&error];
    if (!content.length) return;

    NSString *previousBoot = @"";
    NSString *previousState = @"";
    for (NSString *line in [content componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"boot="])
            previousBoot = [line substringFromIndex:5];
        else if ([line hasPrefix:@"state="])
            previousState = [line substringFromIndex:6];
    }
    NSString *currentBoot = [NSString stringWithUTF8String:gBootSession] ?: @"";
    if (previousBoot.length && ![previousBoot isEqualToString:currentBoot]) {
        snprintf(gPreviousNotice, sizeof(gPreviousNotice),
                 "previous session ended with a device reboot/kernel panic "
                 "(boot changed from %s to %s)",
                 previousBoot.UTF8String ?: "?",
                 currentBoot.UTF8String ?: "?");
    } else if ([previousState isEqualToString:@"active"]) {
        snprintf(gPreviousNotice, sizeof(gPreviousNotice),
                 "previous session ended unexpectedly without a clean exit "
                 "(crash, jetsam kill, or force quit; same boot)");
    }
}

static void cr_update_device_info(void) {
    NSString *machine = cr_sysctl_string("hw.machine");
    NSString *build = cr_sysctl_string("kern.osversion");
    NSString *version = cr_sysctl_string("kern.osproductversion");
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *appVersion = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *appBuild = info[@"CFBundleVersion"] ?: @"?";
    uint64_t mem = 0;
    size_t memSize = sizeof(mem);
    sysctlbyname("hw.memsize", &mem, &memSize, NULL, 0);
    const char *bundleID = NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "?";
    snprintf(gDeviceInfo, sizeof(gDeviceInfo),
             "%s %s (%s) %s %s ram=%lluMB app=%s",
             machine.UTF8String ?: "?",
             version.UTF8String ?: "?",
             build.UTF8String ?: "?",
             bundleID,
             appVersion.UTF8String ?: "?",
             (unsigned long long)(mem >> 20),
             appBuild.UTF8String ?: "?");
    uintptr_t base = (uintptr_t)&cr_update_device_info;
    snprintf(gCrashSlide, sizeof(gCrashSlide), "0x%llx",
             (unsigned long long)base);
}

void lara_crash_install(void) {
    if (gInstalled) return;
    gInstalled = 1;

    @autoreleasepool {
        NSString *docs = cr_documents_dir();
        NSString *crashPath = [docs stringByAppendingPathComponent:@"lara-crash.log"];
        NSString *markerPath = [docs stringByAppendingPathComponent:@".lara_active_session"];

        cr_copy(gCrashPath, sizeof(gCrashPath), crashPath.fileSystemRepresentation);
        cr_copy(gSessionPath, sizeof(gSessionPath), markerPath.fileSystemRepresentation);

        NSString *boot = cr_sysctl_string("kern.bootsessionuuid");
        cr_copy(gBootSession, sizeof(gBootSession), boot.UTF8String ?: "");

        cr_update_device_info();
        cr_check_previous_session(docs);

        NSFileManager *fm = NSFileManager.defaultManager;
        if (![fm fileExistsAtPath:crashPath]) {
            [fm createFileAtPath:crashPath
                        contents:nil
                      attributes:@{NSFileProtectionKey: NSFileProtectionNone}];
        }
        gCrashFD = open(crashPath.fileSystemRepresentation,
                        O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    }

    stack_t ss;
    memset(&ss, 0, sizeof(ss));
    ss.ss_sp = gAltStack;
    ss.ss_size = sizeof(gAltStack);
    ss.ss_flags = 0;
    sigaltstack(&ss, NULL);

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = cr_signal_handler;
    action.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigfillset(&action.sa_mask);

    static const int signals[] = {
        SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV, SIGTRAP, SIGSYS,
#ifdef SIGXCPU
        SIGXCPU,
#endif
    };
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        sigaction(signals[i], &action, NULL);
    }

    NSSetUncaughtExceptionHandler(&cr_exception_handler);
    cr_write_marker(@"active");
}

void lara_crash_set_breadcrumb(const char *message) {
    if (!message) return;
    size_t len = strnlen(message, sizeof(gBreadcrumb) - 1);
    while (len > 0 && (message[len - 1] == '\n' || message[len - 1] == '\r'))
        len--;
    if (len == 0) return;
    size_t out = 0;
    for (size_t i = 0; i < len && out < sizeof(gBreadcrumb) - 1; i++) {
        char c = message[i];
        if (c == '\n' || c == '\r' || c == '\t') c = ' ';
        gBreadcrumb[out++] = c;
    }
    gBreadcrumb[out] = '\0';
}

void lara_crash_mark_active(void) {
    if (!gInstalled) return;
    cr_write_marker(@"active");
}

void lara_crash_mark_background(void) {
    if (!gInstalled) return;
    cr_write_marker(@"background");
}

void lara_crash_mark_clean_exit(void) {
    if (gSessionPath[0] == '\0') return;
    unlink(gSessionPath);
}

void lara_crash_clear_report(void) {
    if (gCrashFD >= 0) {
        if (lseek(gCrashFD, 0, SEEK_SET) >= 0) {
            ftruncate(gCrashFD, 0);
        }
    } else if (gCrashPath[0] != '\0') {
        int fd = open(gCrashPath, O_WRONLY | O_TRUNC);
        if (fd >= 0) close(fd);
    }
}

NSString *lara_crash_take_previous_session_notice(void) {
    if (gPreviousNotice[0] == '\0') return nil;
    NSString *notice = [NSString stringWithUTF8String:gPreviousNotice];
    gPreviousNotice[0] = '\0';
    return notice;
}

NSString *lara_crash_report_path(void) {
    if (gCrashPath[0] != '\0')
        return [NSString stringWithUTF8String:gCrashPath];
    return [cr_documents_dir() stringByAppendingPathComponent:@"lara-crash.log"];
}
