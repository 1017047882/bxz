// BXZProcess.m — shell 命令执行封装
// iOS 10 越狱环境下使用 posix_spawn 直接执行 /bin/sh，输出重定向到临时文件后读取，
// 避免 NSTask 在 iOS 上的私有 API 风险。
#import "BXZProcess.h"
#import "BXZPaths.h"
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
#include <stdlib.h>
#include <fcntl.h>
#include <errno.h>

extern char **environ;

@implementation BXZProcessResult
- (BOOL)succeeded { return self.exitCode == 0; }
@end

@implementation BXZProcess

+ (BOOL)executableExists:(NSString *)path {
    return access([path fileSystemRepresentation], X_OK) == 0;
}

+ (NSString *)combineOut:(NSString *)out err:(NSString *)err {
    NSMutableString *m = [NSMutableString string];
    if (out.length > 0) [m appendString:out];
    if (err.length > 0) {
        if (m.length > 0) [m appendString:@"\n"];
        [m appendFormat:@"[stderr] %@", err];
    }
    return m;
}

+ (BXZProcessResult *)run:(NSString *)command {
    return [self run:command logTo:nil];
}

+ (BXZProcessResult *)run:(NSString *)command logTo:(NSString *)logPath {
    BXZProcessResult *result = [[BXZProcessResult alloc] init];
    result.command = command ?: @"";

    NSString *tmpBase = [BXZPaths freshScratchSubdirectory:@"cmd"];
    NSString *outPath = [tmpBase stringByAppendingPathComponent:@"stdout.txt"];
    NSString *errPath = [tmpBase stringByAppendingPathComponent:@"stderr.txt"];
    [[NSFileManager defaultManager] createFileAtPath:outPath contents:nil attributes:nil];
    [[NSFileManager defaultManager] createFileAtPath:errPath contents:nil attributes:nil];

    int outFD = open([outPath fileSystemRepresentation], O_WRONLY | O_TRUNC);
    int errFD = open([errPath fileSystemRepresentation], O_WRONLY | O_TRUNC);
    if (outFD < 0 || errFD < 0) {
        result.exitCode = -1;
        result.stderrText = @"无法创建命令输出临时文件";
        if (outFD >= 0) close(outFD);
        if (errFD >= 0) close(errFD);
        return result;
    }

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, outFD, STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, errFD, STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, outFD);
    posix_spawn_file_actions_addclose(&actions, errFD);

    const char *sh = "/bin/sh";
    char *argv[] = { (char *)sh, (char *)"-c", (char *)[command UTF8String], NULL };
    pid_t pid = -1;
    int spawnStatus = posix_spawn(&pid, sh, &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(outFD);
    close(errFD);

    if (spawnStatus != 0 || pid <= 0) {
        result.exitCode = -1;
        result.stderrText = [NSString stringWithFormat:@"posix_spawn 失败: %d", spawnStatus];
        return result;
    }

    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) break;
    }
    result.exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : (WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1);

    NSData *outData = [NSData dataWithContentsOfFile:outPath];
    NSData *errData = [NSData dataWithContentsOfFile:errPath];
    result.stdoutText = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] ?: @"";
    result.stderrText = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] ?: @"";

    if (logPath.length > 0) {
        NSString *line = [NSString stringWithFormat:@"$ %@\n[exit %d] %@\n",
                          command, result.exitCode, [self combineOut:result.stdoutText err:result.stderrText]];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
        if (fh) {
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        } else {
            [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:logPath atomically:YES];
        }
    }

    [[NSFileManager defaultManager] removeItemAtPath:tmpBase error:NULL];
    return result;
}

@end
