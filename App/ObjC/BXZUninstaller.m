// BXZUninstaller.m — 应用卸载器
#import "BXZUninstaller.h"
#import "BXZPaths.h"
#import "BXZPlistPatcher.h"
#import "BXZProcess.h"
#import "BXZSettings.h"
#import "BXZManifest.h"
#include <unistd.h>

@implementation BXZUninstallResult
- (BOOL)succeeded { return self.success; }
@end

@implementation BXZUninstalledApp
@end

@implementation BXZUninstaller

+ (NSArray<BXZUninstalledApp *> *)listInstalledApps {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *dir in [BXZPaths installedAppDirectories]) {
        for (NSString *appPath in [BXZPaths appBundlesUnder:dir]) {
            NSDictionary *info = [BXZPlistPatcher infoPlistForApp:appPath];
            if (!info) continue;
            BXZUninstalledApp *app = [[BXZUninstalledApp alloc] init];
            app.appPath = appPath;
            app.bundleId = info[@"CFBundleIdentifier"] ?: @"";
            app.displayName = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: [appPath lastPathComponent];
            app.version = info[@"CFBundleShortVersionString"] ?: info[@"CFBundleVersion"] ?: @"";
            app.systemApp = [app.bundleId hasPrefix:@"com.apple."] || [appPath hasPrefix:@"/System/"];
            app.installedByBxz = [BXZManifest recordForAppPath:appPath] != nil;
            [result addObject:app];
        }
    }
    return result;
}

+ (NSString *)dataContainerForBundleId:(NSString *)bundleId {
    if (bundleId.length == 0) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [BXZPaths dataContainersDirectory];
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:root error:NULL] ?: @[]) {
        NSString *meta = [[root stringByAppendingPathComponent:uuid]
                          stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
        NSDictionary *m = [NSDictionary dictionaryWithContentsOfFile:meta];
        if ([[m[@"MCMMetadataIdentifier"] description] isEqualToString:bundleId]) {
            return [root stringByAppendingPathComponent:uuid];
        }
    }
    return nil;
}

+ (BXZUninstallResult *)uninstallApp:(BXZUninstalledApp *)app error:(NSError **)error {
    return [self uninstallApp:app progress:nil respring:YES error:error];
}

+ (BXZUninstallResult *)uninstallApp:(BXZUninstalledApp *)app
                            progress:(void (^)(NSString *line))progress
                             respring:(BOOL)doRespring
                               error:(NSError **)error {
    void (^say)(NSString *) = ^(NSString *line) {
        if (progress) progress(line);
    };
    BXZUninstallResult *result = [[BXZUninstallResult alloc] init];

    if (app.systemApp) {
        result.success = NO;
        result.message = @"拒绝卸载系统应用（com.apple.* / /System）";
        if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.uninstall" code:403
                                           userInfo:@{NSLocalizedDescriptionKey: result.message}];
        return result;
    }
    if (geteuid() != 0) {
        result.success = NO;
        result.message = @"未取得 root 权限，无法卸载应用";
        if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.uninstall" code:401
                                           userInfo:@{NSLocalizedDescriptionKey: result.message}];
        return result;
    }

    say(@"正在移除应用包…");
    // 备份式移除：改名到暂存区（可回滚），失败再尝试直接删
    NSString *trash = [BXZPaths freshScratchSubdirectory:@"trash"];
    NSString *appName = [app.appPath lastPathComponent];
    NSString *moved = [trash stringByAppendingPathComponent:appName];
    BXZProcessResult *mv = [BXZProcess run:[NSString stringWithFormat:@"mv %@ %@", app.appPath, moved]
                                    logTo:[BXZPaths logPath]];
    if (!mv.succeeded) {
        BXZProcessResult *rm = [BXZProcess run:[NSString stringWithFormat:@"rm -rf %@", app.appPath]
                                         logTo:[BXZPaths logPath]];
        if (!rm.succeeded) {
            result.success = NO;
            result.message = [NSString stringWithFormat:@"删除失败：%@", rm.stderrText];
            if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.uninstall" code:rm.exitCode
                                               userInfo:@{NSLocalizedDescriptionKey: result.message}];
            return result;
        }
    }

    // 数据容器：默认不删；显式开启时只删 bundle id 精确匹配的容器
    say(@"正在处理数据容器…");
    NSString *dataNote = @"数据容器已保留";
    if ([BXZSettings sharedSettings].deleteDataOnUninstall) {
        NSString *container = [self dataContainerForBundleId:app.bundleId];
        if (container) {
            BXZProcessResult *rmData = [BXZProcess run:[NSString stringWithFormat:@"rm -rf %@", container]
                                                 logTo:[BXZPaths logPath]];
            dataNote = rmData.succeeded ? @"已删除匹配的数据容器" : @"数据容器删除失败";
        } else {
            dataNote = @"未找到匹配的数据容器";
        }
    }

    // uicache -a：重建 SpringBoard 图标缓存，让卸载后的图标立即消失
    say(@"正在刷新图标缓存…");
    NSString *uicache = [BXZSettings sharedSettings].uicachePath ?: @"/usr/bin/uicache";
    if ([BXZProcess executableExists:uicache]) {
        [BXZProcess run:[NSString stringWithFormat:@"%@ -a", uicache] logTo:[BXZPaths logPath]];
    }

    [BXZManifest removeRecordForAppPath:app.appPath];

    if (doRespring && [BXZSettings sharedSettings].respringAfterInstall) {
        say(@"正在重启桌面…");
        [BXZProcess run:@"killall SpringBoard" logTo:[BXZPaths logPath]];
    }

    say(@"卸载完成");
    result.success = YES;
    result.message = [NSString stringWithFormat:@"已卸载 %@（%@）", app.displayName, dataNote];
    return result;
}

@end
