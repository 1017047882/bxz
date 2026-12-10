// BXZSettings.m — 设置持久化
#import "BXZSettings.h"
#import "BXZPaths.h"

@implementation BXZSettings

+ (instancetype)sharedSettings {
    static BXZSettings *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[BXZSettings alloc] init];
        [s load];
    });
    return s;
}

- (void)load {
    // 默认值：危险项（删除数据容器）必须显式 @NO
    NSDictionary *defaults = @{
        @"autoScanEnabled": @YES,
        @"autoScanInterval": @6.0,
        @"respringAfterInstall": @YES,
        @"deleteDataOnUninstall": @NO,
        @"includeRootDocuments": @NO,
        @"ldidPath": @"/usr/bin/ldid",
        @"uicachePath": @"/usr/bin/uicache"
    };
    self.autoScanEnabled = [defaults[@"autoScanEnabled"] boolValue];
    self.autoScanInterval = [defaults[@"autoScanInterval"] doubleValue];
    self.respringAfterInstall = [defaults[@"respringAfterInstall"] boolValue];
    self.deleteDataOnUninstall = [defaults[@"deleteDataOnUninstall"] boolValue];
    self.includeRootDocuments = [defaults[@"includeRootDocuments"] boolValue];
    self.ldidPath = defaults[@"ldidPath"];
    self.uicachePath = defaults[@"uicachePath"];

    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:[BXZPaths settingsPath]];
    if (!saved) return;
    if (saved[@"autoScanEnabled"]) self.autoScanEnabled = [saved[@"autoScanEnabled"] boolValue];
    if (saved[@"autoScanInterval"]) self.autoScanInterval = [saved[@"autoScanInterval"] doubleValue];
    if (saved[@"respringAfterInstall"]) self.respringAfterInstall = [saved[@"respringAfterInstall"] boolValue];
    if (saved[@"deleteDataOnUninstall"]) self.deleteDataOnUninstall = [saved[@"deleteDataOnUninstall"] boolValue];
    if (saved[@"includeRootDocuments"]) self.includeRootDocuments = [saved[@"includeRootDocuments"] boolValue];
    if (saved[@"ldidPath"]) self.ldidPath = saved[@"ldidPath"];
    if (saved[@"uicachePath"]) self.uicachePath = saved[@"uicachePath"];
}

- (void)save {
    NSDictionary *dict = @{
        @"autoScanEnabled": @(self.autoScanEnabled),
        @"autoScanInterval": @(self.autoScanInterval),
        @"respringAfterInstall": @(self.respringAfterInstall),
        @"deleteDataOnUninstall": @(self.deleteDataOnUninstall),
        @"includeRootDocuments": @(self.includeRootDocuments),
        @"ldidPath": self.ldidPath ?: @"",
        @"uicachePath": self.uicachePath ?: @""
    };
    [BXZPaths ensureDirectory:[BXZPaths scratchDirectory] error:NULL];
    [dict writeToFile:[BXZPaths settingsPath] atomically:YES];
}

- (NSArray<NSString *> *)scanDirectories {
    NSMutableArray *dirs = [NSMutableArray arrayWithObject:[BXZPaths documentsDirectory]];
    if (self.includeRootDocuments) [dirs addObject:[BXZPaths rootDocumentsDirectory]];
    return dirs;
}

@end
