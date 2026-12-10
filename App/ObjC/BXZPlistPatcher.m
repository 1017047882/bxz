// BXZPlistPatcher.m — Info.plist 平台键补全
#import "BXZPlistPatcher.h"

@implementation BXZPlistPatcher

+ (NSString *)infoPathForApp:(NSString *)appBundlePath {
    return [appBundlePath stringByAppendingPathComponent:@"Info.plist"];
}

+ (NSDictionary *)infoPlistForApp:(NSString *)appBundlePath {
    NSString *path = [self infoPathForApp:appBundlePath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    NSError *e = nil;
    id obj = [NSPropertyListSerialization propertyListWithData:data
                                                      options:NSPropertyListMutableContainers
                                                       format:NULL
                                                        error:&e];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

+ (BOOL)patchAppBundle:(NSString *)appBundlePath error:(NSError **)error {
    NSString *path = [self infoPathForApp:appBundlePath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.bxz.ipamanager.plist" code:1
                                    userInfo:@{NSLocalizedDescriptionKey: @"Info.plist 不存在"}];
        }
        return NO;
    }
    NSError *parseError = nil;
    NSMutableDictionary *info = [[NSPropertyListSerialization propertyListWithData:data
                                                                           options:NSPropertyListMutableContainers
                                                                            format:NULL
                                                                             error:&parseError] mutableCopy];
    if (![info isKindOfClass:[NSMutableDictionary class]]) {
        if (error) *error = parseError;
        return NO;
    }

    // 平台键：从 mini 真机通道总结——缺失会被 lsd 拒绝安装
    info[@"CFBundleSupportedPlatforms"] = @[ @"iPhoneOS" ];
    info[@"DTPlatformName"] = @"iphoneos";
    info[@"DTSDKName"] = info[@"DTSDKName"] ?: @"iphoneos10.3";
    NSArray *family = info[@"UIDeviceFamily"];
    NSMutableArray *patchedFamily = [NSMutableArray arrayWithArray:family ?: @[]];
    if (![patchedFamily containsObject:@1]) [patchedFamily addObject:@1];
    if (![patchedFamily containsObject:@2]) [patchedFamily addObject:@2]; // iPad mini 2
    info[@"UIDeviceFamily"] = patchedFamily;
    if (!info[@"CFBundleInfoDictionaryVersion"]) info[@"CFBundleInfoDictionaryVersion"] = @"6.0";
    if (!info[@"CFBundlePackageType"]) info[@"CFBundlePackageType"] = @"APPL";
    if (!info[@"LSRequiresIPhoneOS"]) info[@"LSRequiresIPhoneOS"] = @YES;

    NSError *writeError = nil;
    NSData *out = [NSPropertyListSerialization dataWithPropertyList:info
                                                             format:NSPropertyListXMLFormat_v1_0
                                                            options:0
                                                              error:&writeError];
    if (!out) {
        if (error) *error = writeError;
        return NO;
    }
    return [out writeToFile:path options:NSDataWritingAtomic error:error];
}

@end
