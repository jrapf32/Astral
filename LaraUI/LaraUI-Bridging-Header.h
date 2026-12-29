//
//  LaraUI-Bridging-Header.h
//  LaraUI
//

@import UIKit;
#import <Foundation/Foundation.h>

#import "darksword.h"
#import "offsets.h"
#import "utils.h"
#import "vnode.h"
#import "apfs.h"
#import "vfs.h"
#import "sbx.h"
#import "rc.h"
#import "RemoteCall.h"
#import "decrypt.h"
#import "persistence.h"
#import "ota.h"
#import "screentime.h"
#import "classes/cyanide_home/CHome.h"
#import "classes/TweakLoader.h"
#import "classes/cyanide_status/snowboardlite.h"

// FilzaJailed27 backend
#import "sandbox_escape.h"
#import "terminus_bridge.h"

#import <zlib.h>

long findcachedataoff(const char *mgkey);
void LaraClearIconCache(void);

@interface UIDevice(Private)
+ (BOOL)_hasHomeButton;
@end

void cy_set_var_rw(int flag);
