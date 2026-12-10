// BXZIpaItem.h — 扫描到的 IPA 条目模型
#import <Foundation/Foundation.h>

@interface BXZIpaItem : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *build;
@property (nonatomic, assign) unsigned long long sizeBytes;
@property (nonatomic, strong) NSDate *modifiedDate;
@property (nonatomic, copy) NSString *status;      // 待安装 / 已安装 / 解析失败
@property (nonatomic, copy) NSString *detail;      // 说明 / 错误原因

- (NSString *)subtitle;
@end
