// BXZArchive.m — IPA(ZIP) 读取与解压（libarchive）
#import "BXZArchive.h"

@implementation BXZArchive

+ (NSError *)errorWithMessage:(NSString *)message code:(NSInteger)code {
    return [NSError errorWithDomain:@"com.bxz.ipamanager.archive"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"未知解压错误"}];
}

+ (NSDictionary *)infoPlistFromIPA:(NSString *)ipaPath error:(NSError **)error {
    struct archive *a = archive_read_new();
    if (!a) {
        if (error) *error = [self errorWithMessage:@"无法初始化 libarchive" code:1];
        return nil;
    }
    archive_read_support_filter_all(a);
    archive_read_support_format_zip(a);

    int r = archive_read_open_filename(a, [ipaPath fileSystemRepresentation], 64 * 1024);
    if (r != BXZ_ARCHIVE_OK) {
        const char *e = archive_error_string(a);
        if (error) *error = [self errorWithMessage:[NSString stringWithUTF8String:e ?: "IPA 打开失败"] code:r];
        archive_read_free(a);
        return nil;
    }

    NSDictionary *result = nil;
    struct archive_entry *entry = NULL;
    while (archive_read_next_header(a, &entry) == BXZ_ARCHIVE_OK) {
        const char *cpath = archive_entry_pathname(entry);
        NSString *path = cpath ? [NSString stringWithUTF8String:cpath] : @"";
        // 形如 Payload/Foo.app/Info.plist（可能带顶层目录）
        BOOL isInfo = [[path lastPathComponent] isEqualToString:@"Info.plist"] &&
                      [path rangeOfString:@".app/" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (isInfo) {
            NSMutableData *data = [NSMutableData data];
            char buf[16384];
            ssize_t n;
            while ((n = archive_read_data(a, buf, sizeof(buf))) > 0) {
                [data appendBytes:buf length:(NSUInteger)n];
            }
            NSError *plistError = nil;
            id plist = [NSPropertyListSerialization propertyListWithData:data
                                                                options:NSPropertyListImmutable
                                                                 format:NULL
                                                                  error:&plistError];
            if ([plist isKindOfClass:[NSDictionary class]]) {
                result = (NSDictionary *)plist;
            }
            break;
        }
        archive_read_data_skip(a);
    }

    archive_read_free(a);
    if (!result && error) *error = [self errorWithMessage:@"IPA 中未找到有效的 Payload/*.app/Info.plist" code:2];
    return result;
}

+ (BOOL)extractIPA:(NSString *)ipaPath toDirectory:(NSString *)dest error:(NSError **)error {
    [[NSFileManager defaultManager] createDirectoryAtPath:dest
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];

    struct archive *a = archive_read_new();
    if (!a) {
        if (error) *error = [self errorWithMessage:@"无法初始化 libarchive" code:1];
        return NO;
    }
    archive_read_support_filter_all(a);
    archive_read_support_format_zip(a);

    int r = archive_read_open_filename(a, [ipaPath fileSystemRepresentation], 64 * 1024);
    if (r != BXZ_ARCHIVE_OK) {
        const char *e = archive_error_string(a);
        if (error) *error = [self errorWithMessage:[NSString stringWithUTF8String:e ?: "IPA 打开失败"] code:r];
        archive_read_free(a);
        return NO;
    }

    struct archive *ext = archive_write_disk_new();
    int flags = BXZ_EXTRACT_TIME | BXZ_EXTRACT_PERM | BXZ_EXTRACT_UNLINK |
                BXZ_EXTRACT_SECURE_SYMLINKS | BXZ_EXTRACT_SECURE_NODOTDOT;
    archive_write_disk_set_options(ext, flags);

    BOOL ok = YES;
    struct archive_entry *entry = NULL;
    while (archive_read_next_header(a, &entry) == BXZ_ARCHIVE_OK) {
        const char *cpath = archive_entry_pathname(entry);
        NSString *rel = cpath ? [NSString stringWithUTF8String:cpath] : @"";
        // 安全：拒绝绝对路径与 .. 穿越
        if ([rel hasPrefix:@"/"] || [rel rangeOfString:@".."].location != NSNotFound) {
            archive_read_data_skip(a);
            continue;
        }
        NSString *full = [dest stringByAppendingPathComponent:rel];
        // 用改写后的路径落盘（write_disk 用 entry 的 pathname）
        archive_entry_set_pathname(entry, [full fileSystemRepresentation]);

        int hr = archive_write_header(ext, entry);
        if (hr == BXZ_ARCHIVE_OK) {
            char buf[16384];
            ssize_t n;
            while ((n = archive_read_data(a, buf, sizeof(buf))) > 0) {
                archive_write_data(ext, buf, (size_t)n);
            }
            archive_write_finish_entry(ext);
        } else {
            ok = NO;
            if (error) *error = [self errorWithMessage:@"解压写出头文件失败" code:hr];
            archive_read_data_skip(a);
            break;
        }
    }

    archive_write_free(ext);
    archive_read_free(a);
    return ok;
}

@end
