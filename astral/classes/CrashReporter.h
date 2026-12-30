//
//  CrashReporter.h
//  lara
//

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void lara_crash_install(void);
void lara_crash_set_breadcrumb(const char * _Nullable message);
void lara_crash_mark_active(void);
void lara_crash_mark_background(void);
void lara_crash_mark_clean_exit(void);
void lara_crash_clear_report(void);

/// Returns a one-time notice when the previous session ended without a clean
/// exit (crash, jetsam kill, or a device reboot/panic), then clears it.
NSString * _Nullable lara_crash_take_previous_session_notice(void);

/// Path to the persistent crash report log in Documents.
NSString * _Nonnull lara_crash_report_path(void);

#ifdef __cplusplus
}
#endif
