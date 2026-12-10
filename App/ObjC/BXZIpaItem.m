// BXZIpaItem.m — IPA 条目模型
#import "BXZIpaItem.h"

@implementation BXZIpaItem

- (NSString *)subtitle {
    NSMutableArray *parts = [NSMutableArray array];
    if (self.bundleIdentifier.length > 0) [parts addObject:self.bundleIdentifier];
    if (self.version.length > 0) [parts addObject:[NSString stringWithFormat:@"v%@", self.version]];
    if (self.sizeBytes > 0) {
        double mb = (double)self.sizeBytes / 1024.0 / 1024.0;
        [parts addObject:[NSString stringWithFormat:@"%.1f MB", mb]];
    }
    if (self.detail.length > 0) [parts addObject:self.detail];
    return [parts componentsJoinedByString:@"  ·  "];
}

@end
