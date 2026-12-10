// BXZPaths.m — bxz IPA 管理器路径工具
#import "BXZPaths.h"
#include <sys/stat.h>

@implementation BXZPaths

+ (NSString *)documentsDirectory {
    return @"/var/mobile/Documents";
}

+ (NSString *)rootDocumentsDirectory {
    return @"/var/root/Documents";
}

+ (NSString *)scratchDirectory {
    return [[self documentsDirectory] stringByAppendingPathComponent:@".bxz"];
}

+ (NSArray<NSString *> *)installedAppDirectories {
    return @[ @"/Applications", @"/var/containers/Bundle/Application" ];
}

+ (NSString *)dataContainersDirectory {
    return @"/var/mobile/Containers/Data/Application";
}

+ (NSString *)settingsPath {
    return [[self scratchDirectory] stringByAppendingPathComponent:@"settings.plist"];
}

+ (NSString *)manifestPath {
    return [[self scratchDirectory] stringByAppendingPathComponent:@"installed.plist"];
}

+ (NSString *)logPath {
    return [[self scratchDirectory] stringByAppendingPathComponent:@"bxz.log"];
}

+ (NSString *)freshScratchSubdirectory:(NSString *)label {
    NSString *safe = [label stringByReplacingOccurrencesOfString:@"/" withString:@"_"] ?: @"work";
    NSString *name = [NSString stringWithFormat:@"%@-%ld", safe, (long)([[NSDate date] timeIntervalSince1970] * 1000)];
    NSString *path = [[self scratchDirectory] stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:path
                              withIntermediateDirectories:YES
                                               attributes:@{NSFilePosixPermissions: @0755}
                                                    error:NULL];
    return path;
}

+ (BOOL)ensureDirectory:(NSString *)path error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) return YES;
    return [fm createDirectoryAtPath:path
         withIntermediateDirectories:YES
                          attributes:@{NSFilePosixPermissions: @0755}
                               error:error];
}

+ (NSArray<NSString *> *)filesWithExtension:(NSString *)ext inDirectory:(NSString *)dir maxDepth:(NSUInteger)depth {
    NSMutableArray *result = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) return result;

    NSMutableArray *stack = [NSMutableArray arrayWithObject:@{ @"path": dir, @"depth": @0 }];
    while (stack.count > 0) {
        NSDictionary *node = [stack lastObject];
        [stack removeLastObject];
        NSString *current = node[@"path"];
        NSUInteger d = [node[@"depth"] unsignedIntegerValue];
        NSArray *entries = [fm contentsOfDirectoryAtPath:current error:NULL] ?: @[];
        for (NSString *name in entries) {
            if ([name hasPrefix:@"."]) continue;
            NSString *full = [current stringByAppendingPathComponent:name];
            BOOL subIsDir = NO;
            if (![fm fileExistsAtPath:full isDirectory:&subIsDir]) continue;
            if (subIsDir) {
                if (d < depth) [stack addObject:@{ @"path": full, @"depth": @(d + 1) }];
            } else if ([[name pathExtension] caseInsensitiveCompare:ext] == NSOrderedSame) {
                [result addObject:full];
            }
        }
    }
    [result sortUsingSelector:@selector(compare:)];
    return result;
}

+ (NSArray<NSString *> *)appBundlesUnder:(NSString *)dir {
    NSMutableArray *result = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) return result;
    for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:NULL] ?: @[]) {
        if (![name hasSuffix:@".app"]) continue;
        NSString *full = [dir stringByAppendingPathComponent:name];
        BOOL subIsDir = NO;
        if ([fm fileExistsAtPath:full isDirectory:&subIsDir] && subIsDir) [result addObject:full];
        // /var/containers/Bundle/Application/<UUID>/<App>.app 结构：下探一层
        if (!subIsDir) continue;
        for (NSString *child in [fm contentsOfDirectoryAtPath:full error:NULL] ?: @[]) {
            if (![child hasSuffix:@".app"]) continue;
            NSString *childFull = [full stringByAppendingPathComponent:child];
            BOOL childIsDir = NO;
            if ([fm fileExistsAtPath:childFull isDirectory:&childIsDir] && childIsDir) [result addObject:childFull];
        }
    }
    [result sortUsingSelector:@selector(compare:)];
    return result;
}

@end
