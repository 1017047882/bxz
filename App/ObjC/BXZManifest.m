// BXZManifest.m — 安装清单持久化
#import "BXZManifest.h"
#import "BXZPaths.h"

@implementation BXZManifest

+ (NSString *)path { return [BXZPaths manifestPath]; }

+ (NSArray<NSDictionary *> *)records {
    NSArray *arr = [NSArray arrayWithContentsOfFile:[self path]];
    return [arr isKindOfClass:[NSArray class]] ? arr : @[];
}

+ (void)writeRecords:(NSArray *)records {
    [BXZPaths ensureDirectory:[BXZPaths scratchDirectory] error:NULL];
    [records writeToFile:[self path] atomically:YES];
}

+ (NSDictionary *)recordForBundleId:(NSString *)bundleId {
    for (NSDictionary *r in [self records]) {
        if ([[r[@"bundleId"] description] isEqualToString:bundleId]) return r;
    }
    return nil;
}

+ (NSDictionary *)recordForAppPath:(NSString *)appPath {
    for (NSDictionary *r in [self records]) {
        if ([[r[@"appPath"] description] isEqualToString:appPath]) return r;
    }
    return nil;
}

+ (void)recordInstalledAppPath:(NSString *)appPath
                      bundleId:(NSString *)bundleId
                       version:(NSString *)version
                   displayName:(NSString *)displayName
                     sourceIPA:(NSString *)sourceIPA {
    NSMutableArray *records = [[self records] mutableCopy];
    // 同 bundleId 先移除旧记录
    NSMutableArray *filtered = [NSMutableArray array];
    for (NSDictionary *r in records) {
        if ([[r[@"bundleId"] description] isEqualToString:bundleId]) continue;
        [filtered addObject:r];
    }
    [filtered addObject:@{
        @"appPath": appPath ?: @"",
        @"bundleId": bundleId ?: @"",
        @"version": version ?: @"",
        @"displayName": displayName ?: @"",
        @"sourceIPA": sourceIPA ?: @"",
        @"installedAt": [NSDate date]
    }];
    [self writeRecords:filtered];
}

+ (void)removeRecordForAppPath:(NSString *)appPath {
    NSMutableArray *records = [[self records] mutableCopy];
    NSMutableArray *filtered = [NSMutableArray array];
    for (NSDictionary *r in records) {
        if ([[r[@"appPath"] description] isEqualToString:appPath]) continue;
        [filtered addObject:r];
    }
    [self writeRecords:filtered];
}

@end
