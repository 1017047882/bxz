// BXZArchive.m — IPA(ZIP) 自包含解析器
// 解析 ZIP 中央目录（EOCD → CD entries → local header），用 zlib inflateRaw 解压。
// 不依赖 libarchive（iOS 10 符号不兼容），只依赖 libz（系统稳定 ABI）。
#import "BXZArchive.h"
#import <zlib.h>

#pragma mark - ZIP 结构常量

#define BXZ_SIG_LOCAL   0x04034b50
#define BXZ_SIG_CDHDR   0x02014b50
#define BXZ_SIG_EOCD    0x06054b50

// 小端读取（ZIP 全为 little-endian）
static uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static uint64_t rd64(const uint8_t *p) {
    uint64_t lo = rd32(p), hi = rd32(p + 4);
    return lo | (hi << 32);
}

@interface BXZZipEntry : NSObject
@property (nonatomic, assign) uint16_t method;
@property (nonatomic, assign) uint32_t compSize;
@property (nonatomic, assign) uint32_t uncompSize;
@property (nonatomic, assign) uint32_t localOffset;
@property (nonatomic, assign) uint16_t flags;
@property (nonatomic, copy) NSString *name;
@end
@implementation BXZZipEntry
@end

@implementation BXZArchive

+ (NSError *)err:(NSString *)msg code:(NSInteger)code {
    return [NSError errorWithDomain:@"com.bxz.ipamanager.zip" code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"ZIP 解析错误"}];
}

#pragma mark - 中央目录解析

/** 从 EOCD 找中央目录，返回 NSArray<BXZZipEntry*>，失败返回 nil。data 为完整 IPA。 */
+ (NSArray *)readCentralDirectory:(NSData *)data error:(NSError **)error {
    const uint8_t *bytes = [data bytes];
    NSUInteger len = [data length];
    if (len < 22) {
        if (error) *error = [self err:@"IPA 太小，不是有效 ZIP" code:1];
        return nil;
    }
    // EOCD 在末尾，注释最长 65535；从后往前找签名 0x06054b50
    NSInteger minPos = (NSInteger)len - 22 - 65535;
    if (minPos < 0) minPos = 0;
    NSInteger eocd = -1;
    for (NSInteger i = (NSInteger)len - 22; i >= minPos; i--) {
        if (rd32(bytes + i) == BXZ_SIG_EOCD) {
            uint16_t commentLen = rd16(bytes + i + 20);
            if (i + 22 + commentLen <= (NSInteger)len) { eocd = i; break; }
        }
    }
    if (eocd < 0) {
        if (error) *error = [self err:@"未找到 ZIP EOCD（可能是非 ZIP 或损坏）" code:2];
        return nil;
    }
    uint16_t totalEntries = rd16(bytes + eocd + 10);
    uint32_t cdOffset = rd32(bytes + eocd + 16);

    // ZIP64 探测：若为 0xFFFF/0xFFFFFFFF，从 ZIP64 EOCD 取真实值
    if (totalEntries == 0xFFFF || cdOffset == 0xFFFFFFFF) {
        NSInteger loc = eocd - 20;
        if (loc >= 0 && rd32(bytes + loc) == 0x07064b50) {
            uint64_t z64off = rd64(bytes + loc + 8);
            if (z64off + 56 <= len && rd32(bytes + z64off) == 0x06064b50) {
                totalEntries = (uint16_t)rd64(bytes + z64off + 32);
                cdOffset = (uint32_t)rd64(bytes + z64off + 48);
            }
        }
    }

    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:totalEntries];
    NSUInteger pos = cdOffset;
    for (uint16_t i = 0; i < totalEntries; i++) {
        if (pos + 46 > len || rd32(bytes + pos) != BXZ_SIG_CDHDR) {
            if (error) *error = [self err:@"ZIP 中央目录条目签名错误" code:3];
            return nil;
        }
        BXZZipEntry *e = [[BXZZipEntry alloc] init];
        e.flags      = rd16(bytes + pos + 8);
        e.method     = rd16(bytes + pos + 10);
        e.compSize   = rd32(bytes + pos + 20);
        e.uncompSize = rd32(bytes + pos + 24);
        uint16_t nameLen    = rd16(bytes + pos + 28);
        uint16_t extraLen   = rd16(bytes + pos + 30);
        uint16_t commentLen = rd16(bytes + pos + 32);
        e.localOffset = rd32(bytes + pos + 42);

        if (pos + 46 + nameLen > len) {
            if (error) *error = [self err:@"ZIP 文件名越界" code:4];
            return nil;
        }
        e.name = [[NSString alloc] initWithBytes:bytes + pos + 46
                                         length:nameLen encoding:NSUTF8StringEncoding]
                 ?: [NSString stringWithFormat:@"entry-%d", i];
        [entries addObject:e];
        pos += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
}

#pragma mark - 单条目解压

/** 解压中央目录条目为 NSData。 */
+ (NSData *)dataForEntry:(BXZZipEntry *)entry inData:(NSData *)data error:(NSError **)error {
    const uint8_t *bytes = [data bytes];
    NSUInteger len = [data length];
    uint32_t off = entry.localOffset;
    if (off + 30 > len || rd32(bytes + off) != BXZ_SIG_LOCAL) {
        if (error) *error = [self err:@"ZIP 本地头签名错误" code:5];
        return nil;
    }
    uint16_t nameLen = rd16(bytes + off + 26);
    uint16_t extraLen = rd16(bytes + off + 28);
    NSUInteger dataOff = off + 30 + nameLen + extraLen;
    if (dataOff + entry.compSize > len) {
        if (error) *error = [self err:@"ZIP 数据区越界" code:6];
        return nil;
    }
    const uint8_t *src = bytes + dataOff;

    if (entry.method == 0) {  // stored
        return [NSData dataWithBytes:src length:entry.uncompSize];
    }
    if (entry.method != 8) {
        if (error) *error = [self err:[NSString stringWithFormat:@"不支持的 ZIP 压缩方法 %d", entry.method] code:7];
        return nil;
    }
    // deflate (raw)
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    strm.next_in = (Bytef *)src;
    strm.avail_in = (uInt)entry.compSize;
    int zr = inflateInit2(&strm, -MAX_WBITS);  // 负 windowBits = raw deflate
    if (zr != Z_OK) {
        if (error) *error = [self err:@"zlib inflateInit2 失败" code:zr];
        return nil;
    }
    NSMutableData *out = [NSMutableData dataWithCapacity:entry.uncompSize ?: 4096];
    uint8_t buf[16384];
    do {
        strm.next_out = buf;
        strm.avail_out = sizeof(buf);
        zr = inflate(&strm, Z_NO_FLUSH);
        if (zr != Z_OK && zr != Z_STREAM_END) break;
        NSUInteger produced = sizeof(buf) - strm.avail_out;
        if (produced > 0) [out appendBytes:buf length:produced];
    } while (zr == Z_OK && strm.avail_in > 0);
    inflateEnd(&strm);
    if (zr != Z_STREAM_END && zr != Z_OK) {
        if (error) *error = [self err:[NSString stringWithFormat:@"zlib inflate 失败 %d", zr] code:zr];
        return nil;
    }
    return out;
}

#pragma mark - 对外接口

+ (NSDictionary *)infoPlistFromIPA:(NSString *)ipaPath error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfFile:ipaPath];
    if (!data) {
        if (error) *error = [self err:@"无法读取 IPA 文件" code:8];
        return nil;
    }
    NSArray *entries = [self readCentralDirectory:data error:error];
    if (!entries) return nil;
    for (BXZZipEntry *e in entries) {
        NSString *name = e.name;
        BOOL isInfo = [[name lastPathComponent] isEqualToString:@"Info.plist"] &&
                      [name rangeOfString:@".app/" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (!isInfo) continue;
        NSError *e2 = nil;
        NSData *plistData = [self dataForEntry:e inData:data error:&e2];
        if (!plistData) { if (error) *error = e2; return nil; }
        NSError *plistErr = nil;
        id plist = [NSPropertyListSerialization propertyListWithData:plistData
                                                            options:NSPropertyListImmutable
                                                             format:NULL error:&plistErr];
        if ([plist isKindOfClass:[NSDictionary class]]) return (NSDictionary *)plist;
        if (error) *error = plistErr;
        return nil;
    }
    if (error) *error = [self err:@"IPA 中未找到 Payload/*.app/Info.plist" code:9];
    return nil;
}

+ (BOOL)extractIPA:(NSString *)ipaPath toDirectory:(NSString *)dest error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfFile:ipaPath];
    if (!data) {
        if (error) *error = [self err:@"无法读取 IPA 文件" code:8];
        return NO;
    }
    NSArray *entries = [self readCentralDirectory:data error:error];
    if (!entries) return NO;

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:NULL];

    for (BXZZipEntry *e in entries) {
        NSString *name = e.name;
        if (name.length == 0) continue;
        if ([name hasPrefix:@"/"] || [name rangeOfString:@".."].location != NSNotFound) continue;
        BOOL isDir = [name hasSuffix:@"/"];
        NSString *full = [dest stringByAppendingPathComponent:name];
        if (isDir) {
            [fm createDirectoryAtPath:full withIntermediateDirectories:YES attributes:nil error:NULL];
            continue;
        }
        NSError *e2 = nil;
        NSData *content = [self dataForEntry:e inData:data error:&e2];
        if (!content) { if (error) *error = e2; return NO; }
        NSString *parent = [full stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:NULL];
        if (![content writeToFile:full options:NSDataWritingAtomic error:error]) return NO;
    }
    return YES;
}

@end
