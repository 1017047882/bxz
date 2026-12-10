// BXZArchive.h — libarchive 最小声明（Apple SDK 自带 libarchive.tbd，无公开头文件）
// 用途：在设备端读取 IPA（ZIP）元数据并解压，绕开设备上已损坏的 unzip 二进制。
#ifndef BXZ_ARCHIVE_H
#define BXZ_ARCHIVE_H

#include <stdint.h>
#include <sys/types.h>

struct archive;
struct archive_entry;

#define BXZ_ARCHIVE_EOF 1
#define BXZ_ARCHIVE_OK 0
#define BXZ_ARCHIVE_RETRY (-10)
#define BXZ_ARCHIVE_WARN (-20)
#define BXZ_ARCHIVE_FAILED (-25)
#define BXZ_ARCHIVE_FATAL (-30)

/* libarchive 抽取标志（值取自 archive.h 稳定 API） */
#define BXZ_EXTRACT_TIME                0x0004
#define BXZ_EXTRACT_PERM                0x0002
#define BXZ_EXTRACT_UNLINK              0x0010
#define BXZ_EXTRACT_SECURE_SYMLINKS     0x0100
#define BXZ_EXTRACT_SECURE_NODOTDOT     0x0200

/* --- 读取 API --- */
struct archive *archive_read_new(void);
int archive_read_support_filter_all(struct archive *);
int archive_read_support_format_zip(struct archive *);
int archive_read_open_filename(struct archive *, const char *, size_t);
int archive_read_next_header(struct archive *, struct archive_entry **);
ssize_t archive_read_data(struct archive *, void *, size_t);
int archive_read_data_skip(struct archive *);
int archive_read_free(struct archive *);
const char *archive_error_string(struct archive *);

/* --- 写出（磁盘）API --- */
struct archive *archive_write_disk_new(void);
int archive_write_disk_set_options(struct archive *, int);
int archive_write_header(struct archive *, struct archive_entry *);
ssize_t archive_write_data(struct archive *, const void *, size_t);
int archive_write_finish_entry(struct archive *);
int archive_write_free(struct archive *);

/* --- 便捷抽取 --- */
int archive_read_extract(struct archive *, struct archive_entry *, int);

/* --- entry 元数据 --- */
const char *archive_entry_pathname(struct archive_entry *);
void archive_entry_set_pathname(struct archive_entry *, const char *);
int64_t archive_entry_size(struct archive_entry *);
mode_t archive_entry_filetype(struct archive_entry *);

#import <Foundation/Foundation.h>

@interface BXZArchive : NSObject

/** 从 IPA 中读取指定 .app/Info.plist，不落地解压。找不到返回 nil。 */
+ (NSDictionary *)infoPlistFromIPA:(NSString *)ipaPath error:(NSError **)error;

/** 将 IPA 解压到目标目录（只解 Payload 下的 .app，带路径穿越防护）。 */
+ (BOOL)extractIPA:(NSString *)ipaPath toDirectory:(NSString *)dest error:(NSError **)error;

@end

#endif /* BXZ_ARCHIVE_H */
