// BXZInstaller.m — IPA 安装器
#import "BXZInstaller.h"
#import "BXZPaths.h"
#import "BXZArchive.h"
#import "BXZPlistPatcher.h"
#import "BXZProcess.h"
#import "BXZSettings.h"
#import "BXZManifest.h"
#include <unistd.h>

@implementation BXZInstallResult
- (BOOL)succeeded { return self.success; }
@end

@implementation BXZInstaller

+ (void (^)(NSString *))noopProgress {
    return ^(NSString *_) {};
}

+ (BXZInstallResult *)resultWithSuccess:(BOOL)ok message:(NSString *)message log:(NSMutableString *)log app:(NSString *)app {
    BXZInstallResult *r = [[BXZInstallResult alloc] init];
    r.success = ok;
    r.message = message;
    r.logText = log ?: [NSMutableString string];
    r.installedAppPath = app;
    return r;
}

/** 在解压目录中定位 Payload 下的 .app（容忍任意层级）。 */
+ (NSString *)findAppBundleInDirectory:(NSString *)root {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
    while (pending.count > 0) {
        NSString *dir = [pending lastObject];
        [pending removeLastObject];
        for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:NULL] ?: @[]) {
            NSString *full = [dir stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:full isDirectory:&isDir] || !isDir) continue;
            if ([name hasSuffix:@".app"]) {
                NSString *info = [full stringByAppendingPathComponent:@"Info.plist"];
                if ([fm fileExistsAtPath:info]) return full;
            }
            if ([pending count] < 64) [pending addObject:full];
        }
    }
    return nil;
}

/** 递归收集 app 内的 Mach-O 可执行文件（主二进制 + Frameworks/PlugIns 中的 dylib）。 */
+ (NSArray<NSString *> *)machOBinaryPathsInApp:(NSString *)appBundle mainExecutable:(NSString *)exeName {
    NSMutableArray *result = [NSMutableArray array];
    if (exeName.length > 0) {
        NSString *mainPath = [appBundle stringByAppendingPathComponent:exeName];
        if ([[NSFileManager defaultManager] fileExistsAtPath:mainPath]) [result addObject:mainPath];
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *sub in @[ @"Frameworks", @"PlugIns", @"Watch" ]) {
        NSString *subPath = [appBundle stringByAppendingPathComponent:sub];
        for (NSString *name in [fm contentsOfDirectoryAtPath:subPath error:NULL] ?: @[]) {
            NSString *full = [subPath stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;
            if (isDir) {
                // framework 同名可执行文件
                NSString *base = [[name stringByDeletingPathExtension] stringByAppendingPathExtension:@"framework"];
                if ([base isEqualToString:name]) {
                    NSString *inner = [full stringByAppendingPathComponent:[name stringByDeletingPathExtension]];
                    if ([[NSFileManager defaultManager] fileExistsAtPath:inner]) [result addObject:inner];
                }
            } else {
                NSString *ext = [[name pathExtension] lowercaseString];
                if ([ext isEqualToString:@"dylib"] || [ext isEqualToString:@"appex"]) [result addObject:full];
            }
        }
    }
    return result;
}

+ (BXZInstallResult *)installIPAAtPath:(NSString *)ipaPath progress:(void (^)(NSString *))progress error:(NSError **)error {
    NSMutableString *log = [NSMutableString string];
    void (^say)(NSString *) = ^(NSString *line) {
        [log appendFormat:@"%@\n", line];
        if (progress) progress(line);
    };

    BXZSettings *settings = [BXZSettings sharedSettings];
    BOOL isRoot = (geteuid() == 0);
    if (!isRoot) {
        if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.install" code:401
                                           userInfo:@{NSLocalizedDescriptionKey: @"未取得 root 权限，无法写入 /Applications 或伪签名"}];
        say(@"安装中止：当前非 root 权限");
        return [self resultWithSuccess:NO message:@"非 root 权限" log:log app:nil];
    }

    NSString *work = [BXZPaths freshScratchSubdirectory:@"install"];
    say([NSString stringWithFormat:@"暂存目录：%@", work]);

    NSError *readErr = nil;
    NSDictionary *info = [BXZArchive infoPlistFromIPA:ipaPath error:&readErr];
    if (!info) {
        if (error) *error = readErr;
        say([NSString stringWithFormat:@"IPA 解析失败：%@", readErr.localizedDescription ?: @""]);
        return [self resultWithSuccess:NO message:@"IPA 解析失败" log:log app:nil];
    }
    NSString *bundleId = info[@"CFBundleIdentifier"] ?: @"unknown.bundle";
    NSString *executable = info[@"CFBundleExecutable"] ?: @"";
    NSString *display = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: [ipaPath lastPathComponent];
    say([NSString stringWithFormat:@"应用：%@（%@）", display, bundleId]);

    NSError *extractErr = nil;
    if (![BXZArchive extractIPA:ipaPath toDirectory:work error:&extractErr]) {
        if (error) *error = extractErr;
        say([NSString stringWithFormat:@"解压失败：%@", extractErr.localizedDescription ?: @""]);
        return [self resultWithSuccess:NO message:@"解压失败" log:log app:nil];
    }

    // 找到 Payload/*.app
    NSArray *apps = [BXZPaths appBundlesUnder:[work stringByAppendingPathComponent:@"Payload"]];
    if (apps.count == 0) {
        apps = [BXZPaths appBundlesUnder:work];
    }
    if (apps.count == 0) {
        if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.install" code:2
                                           userInfo:@{NSLocalizedDescriptionKey: @"IPA 中未找到 .app 包"}];
        say(@"解压后未找到 .app 包");
        return [self resultWithSuccess:NO message:@"未找到 .app" log:log app:nil];
    }
    NSString *stagedApp = apps[0];
    NSString *appName = [stagedApp lastPathComponent];
    say([NSString stringWithFormat:@"定位应用包：%@", appName]);

    NSError *patchErr = nil;
    if (![BXZPlistPatcher patchAppBundle:stagedApp error:&patchErr]) {
        if (error) *error = patchErr;
        say([NSString stringWithFormat:@"Info.plist 补全失败：%@", patchErr.localizedDescription ?: @""]);
        return [self resultWithSuccess:NO message:@"plist 补全失败" log:log app:nil];
    }
    say(@"Info.plist 平台键已补全");

    NSString *targetApp = [@"/Applications" stringByAppendingPathComponent:appName];
    say([NSString stringWithFormat:@"目标路径：%@", targetApp]);

    // 若目标已存在：先备份为 .bak-<时间戳>，避免直接覆盖不可逆
    if ([[NSFileManager defaultManager] fileExistsAtPath:targetApp]) {
        NSString *backup = [NSString stringWithFormat:@"%@.bak-%ld", targetApp, (long)[[NSDate date] timeIntervalSince1970]];
        BXZProcessResult *mv = [BXZProcess run:[NSString stringWithFormat:@"mv %@ %@", targetApp, backup] logTo:[BXZPaths logPath]];
        say([NSString stringWithFormat:@"已存在的同名应用备份至 %@（exit %d）", backup, mv.exitCode]);
    }

    NSArray<NSString *> *commands = @[
        [NSString stringWithFormat:@"mkdir -p /Applications"],
        [NSString stringWithFormat:@"cp -R %@ %@", stagedApp, targetApp],
        [NSString stringWithFormat:@"chown -R root:wheel %@", targetApp],
        [NSString stringWithFormat:@"chmod -R 755 %@", targetApp]
    ];
    for (NSString *cmd in commands) {
        BXZProcessResult *r = [BXZProcess run:cmd logTo:[BXZPaths logPath]];
        say([NSString stringWithFormat:@"$ %@ → exit %d", cmd, r.exitCode]);
        if (!r.succeeded) {
            if (error) *error = [NSError errorWithDomain:@"com.bxz.ipamanager.install" code:r.exitCode
                                               userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"命令失败：%@\n%@", cmd, r.stderrText]}];
            return [self resultWithSuccess:NO message:[NSString stringWithFormat:@"命令失败：%@", cmd] log:log app:nil];
        }
    }

    // ldid 伪签名：主二进制 + 内嵌 Mach-O
    NSString *ldid = settings.ldidPath ?: @"/usr/bin/ldid";
    if ([BXZProcess executableExists:ldid]) {
        NSArray *binaries = [self machOBinaryPathsInApp:targetApp mainExecutable:executable];
        for (NSString *bin in binaries) {
            BXZProcessResult *r = [BXZProcess run:[NSString stringWithFormat:@"%@ -S %@", ldid, bin] logTo:[BXZPaths logPath]];
            say([NSString stringWithFormat:@"ldid -S %@ → exit %d", [bin lastPathComponent], r.exitCode]);
        }
    } else {
        say([NSString stringWithFormat:@"警告：未找到 ldid（%@），跳过伪签名；若 AppSync 可用仍可启动", ldid]);
    }

    // uicache 注册图标
    NSString *uicache = settings.uicachePath ?: @"/usr/bin/uicache";
    if ([BXZProcess executableExists:uicache]) {
        BXZProcessResult *r = [BXZProcess run:[NSString stringWithFormat:@"%@ -a", uicache] logTo:[BXZPaths logPath]];
        say([NSString stringWithFormat:@"uicache -a → exit %d", r.exitCode]);
    } else {
        say(@"警告：未找到 uicache，图标可能不会立即出现");
    }

    // 写安装清单
    [BXZManifest recordInstalledAppPath:targetApp bundleId:bundleId version:info[@"CFBundleShortVersionString"] ?: info[@"CFBundleVersion"] ?: @"" displayName:display sourceIPA:ipaPath];

    // respring（可选）
    if (settings.respringAfterInstall) {
        say(@"执行 killall SpringBoard（respring）");
        [BXZProcess run:@"killall SpringBoard" logTo:[BXZPaths logPath]];
    } else {
        say(@"已关闭自动 respring，图标稍后可见");
    }

    say(@"安装完成");
    return [self resultWithSuccess:YES message:[NSString stringWithFormat:@"已安装 %@", display] log:log app:targetApp];
}

@end
