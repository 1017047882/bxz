// BxzCoreSmoke/main.m — 宿主原生逻辑冒烟（不依赖 UIKit）
#import <Foundation/Foundation.h>
#import "BXZPaths.h"
#import "BXZSettings.h"
#import "BXZPlistPatcher.h"
#import "BXZManifest.h"

static int gFail = 0;
#define CHECK(cond, msg) do { \
    if (!(cond)) { NSLog(@"FAIL: %@", msg); gFail++; } \
    else { NSLog(@"PASS: %@", msg); } \
} while (0)

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        // 路径契约
        CHECK([[BXZPaths documentsDirectory] isEqualToString:@"/var/mobile/Documents"], @"Documents 路径");
        CHECK([[BXZPaths installedAppDirectories] count] == 2, @"已安装应用扫描目录数量");

        // 设置默认值（危险项默认关闭）
        BXZSettings *s = [[BXZSettings alloc] init];
        [s load];
        CHECK(s.autoScanEnabled == YES, @"自动扫描默认开启");
        CHECK(s.deleteDataOnUninstall == NO, @"卸载删数据默认关闭");
        CHECK(s.respringAfterInstall == YES, @"respring 默认开启");

        // plist 补全：构造临时 .app，验证平台键
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bxz-smoke.app"];
        [[NSFileManager defaultManager] createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:NULL];
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        info[@"CFBundleIdentifier"] = @"com.smoke.test";
        info[@"CFBundleExecutable"] = @"Smoke";
        [info writeToFile:[tmp stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
        NSError *e = nil;
        BOOL patched = [BXZPlistPatcher patchAppBundle:tmp error:&e];
        CHECK(patched, @"plist 补全执行成功");
        NSDictionary *out = [BXZPlistPatcher infoPlistForApp:tmp];
        CHECK([out[@"CFBundleSupportedPlatforms"] containsObject:@"iPhoneOS"], @"平台键 iPhoneOS");
        CHECK([out[@"DTPlatformName"] isEqualToString:@"iphoneos"], @"DTPlatformName");
        NSArray *fam = out[@"UIDeviceFamily"];
        CHECK([fam containsObject:@1] && [fam containsObject:@2], @"UIDeviceFamily 含 iPhone+iPad");
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];

        if (gFail == 0) {
            printf("BXZ CORE SMOKE OK\n");
            return 0;
        }
        printf("BXZ CORE SMOKE FAILED: %d checks\n", gFail);
        return 1;
    }
}
