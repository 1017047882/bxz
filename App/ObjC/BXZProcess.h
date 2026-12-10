// BXZProcess.h — 以 root 执行 shell 命令的封装（posix_spawn，先捕获输出）
#import <Foundation/Foundation.h>

@interface BXZProcessResult : NSObject
@property (nonatomic, assign) int exitCode;
@property (nonatomic, copy) NSString *stdoutText;
@property (nonatomic, copy) NSString *stderrText;
@property (nonatomic, copy) NSString *command;
- (BOOL)succeeded;
@end

@interface BXZProcess : NSObject

/** 执行 /bin/sh -c <command>，同步等待并返回合并结果。 */
+ (BXZProcessResult *)run:(NSString *)command;

/** 执行并将结果追加到日志文件（用于审计）。 */
+ (BXZProcessResult *)run:(NSString *)command logTo:(NSString *)logPath;

/** 探测可执行文件是否存在且可执行。 */
+ (BOOL)executableExists:(NSString *)path;

@end
