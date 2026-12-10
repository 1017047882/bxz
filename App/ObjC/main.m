// bxz IPA 管理器（Objective-C）
// 目标设备：iPad mini 2 / iOS 10.3.3（doubleH3lix 越狱，root）
// 功能：自动扫描 /var/mobile/Documents 下的 IPA，安装 / 卸载应用
// 构建：参照 tvbox-silicon 的命令行 clang + 手工 .app/IPA 组装路线
// 权限：启动时尝试 setuid(0) 提权；非 root 时给出警示（安装/卸载会拒绝）

#import <UIKit/UIKit.h>
#import <unistd.h>
#import "BXZIpaListViewController.h"
#import "BXZInstalledViewController.h"
#import "BXZSettingsViewController.h"
#import "BXZPaths.h"

#pragma mark - 应用代理

@interface BXZAppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation BXZAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // 越狱环境：尝试提权到 root（doubleH3lix / Meridian 下 setuid 可用）
    setuid(0);
    setgid(0);

    // 初始化工作目录
    [BXZPaths ensureDirectory:[BXZPaths scratchDirectory] error:NULL];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    BXZIpaListViewController *ipaList = [[BXZIpaListViewController alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *ipaNav = [[UINavigationController alloc] initWithRootViewController:ipaList];
    ipaNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"IPA 包" image:nil tag:0];

    BXZInstalledViewController *installed = [[BXZInstalledViewController alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *installedNav = [[UINavigationController alloc] initWithRootViewController:installed];
    installedNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"已安装" image:nil tag:1];

    BXZSettingsViewController *settings = [[BXZSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:settings];
    settingsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"设置" image:nil tag:2];

    UITabBarController *tabs = [[UITabBarController alloc] init];
    tabs.viewControllers = @[ ipaNav, installedNav, settingsNav ];

    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];

    if (getuid() != 0) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"未取得 root 权限"
                                                                   message:@"请用 root 身份运行（安装时 chown root:wheel + chmod 4755 主二进制），否则安装/卸载会被拒绝。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [tabs presentViewController:a animated:YES completion:nil];
    }

    return YES;
}

@end

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([BXZAppDelegate class]));
    }
}
