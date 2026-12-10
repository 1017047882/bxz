// BXZSettingsViewController.m — 设置页（自动扫描 / respring / 数据容器删除开关）
#import "BXZSettingsViewController.h"
#import "BXZSettings.h"
#import "BXZPaths.h"
#import "BXZProcess.h"
#include <unistd.h>

@interface BXZSettingsViewController ()
@property (nonatomic, strong) UISwitch *autoScanSwitch;
@property (nonatomic, strong) UISwitch *respringSwitch;
@property (nonatomic, strong) UISwitch *deleteDataSwitch;
@property (nonatomic, strong) UISwitch *rootDocsSwitch;
@end

@implementation BXZSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置";
}

- (UISwitch *)makeSwitch:(BOOL)on action:(SEL)action {
    UISwitch *s = [[UISwitch alloc] init];
    s.on = on;
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return s;
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 4;
    if (section == 1) return 2;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"扫描与安装";
    if (section == 1) return @"工具路径";
    return @"状态";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    BXZSettings *s = [BXZSettings sharedSettings];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"自动扫描 IPA";
            cell.detailTextLabel.text = @"按间隔重新扫描 Documents 目录";
            self.autoScanSwitch = [self makeSwitch:s.autoScanEnabled action:@selector(toggleAutoScan:)];
            cell.accessoryView = self.autoScanSwitch;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"安装后 respring";
            cell.detailTextLabel.text = @"立即刷新桌面图标（killall SpringBoard）";
            self.respringSwitch = [self makeSwitch:s.respringAfterInstall action:@selector(toggleRespring:)];
            cell.accessoryView = self.respringSwitch;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"卸载时删除数据容器";
            cell.detailTextLabel.text = @"危险：删除应用数据，默认关闭";
            self.deleteDataSwitch = [self makeSwitch:s.deleteDataOnUninstall action:@selector(toggleDeleteData:)];
            cell.accessoryView = self.deleteDataSwitch;
            cell.textLabel.textColor = [UIColor redColor];
        } else {
            cell.textLabel.text = @"扫描 root 文档目录";
            cell.detailTextLabel.text = @"/var/root/Documents（需 root）";
            self.rootDocsSwitch = [self makeSwitch:s.includeRootDocuments action:@selector(toggleRootDocs:)];
            cell.accessoryView = self.rootDocsSwitch;
        }
    } else if (indexPath.section == 1) {
        cell.textLabel.text = indexPath.row == 0 ? @"ldid 路径" : @"uicache 路径";
        cell.detailTextLabel.text = indexPath.row == 0 ? s.ldidPath : s.uicachePath;
    } else {
        if (indexPath.row == 0) {
            BOOL root = (geteuid() == 0);
            cell.textLabel.text = root ? @"权限：root ✓" : @"权限：非 root ✗（无法安装/卸载）";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"uid=%d", geteuid()];
            cell.textLabel.textColor = root ? [UIColor colorWithRed:0.0 green:0.5 blue:0.0 alpha:1.0] : [UIColor redColor];
        } else {
            cell.textLabel.text = @"扫描目录";
            cell.detailTextLabel.text = [[s scanDirectories] componentsJoinedByString:@", "];
        }
    }
    return cell;
}

- (void)toggleAutoScan:(UISwitch *)sender {
    [BXZSettings sharedSettings].autoScanEnabled = sender.on;
    [[BXZSettings sharedSettings] save];
}
- (void)toggleRespring:(UISwitch *)sender {
    [BXZSettings sharedSettings].respringAfterInstall = sender.on;
    [[BXZSettings sharedSettings] save];
}
- (void)toggleDeleteData:(UISwitch *)sender {
    if (sender.on) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"危险操作"
                                                                   message:@"开启后卸载应用会同时删除数据容器且不可恢复。确认开启？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"确认开启" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [BXZSettings sharedSettings].deleteDataOnUninstall = YES;
            [[BXZSettings sharedSettings] save];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
            sender.on = NO;
        }]];
        [self presentViewController:a animated:YES completion:nil];
    } else {
        [BXZSettings sharedSettings].deleteDataOnUninstall = NO;
        [[BXZSettings sharedSettings] save];
    }
}
- (void)toggleRootDocs:(UISwitch *)sender {
    [BXZSettings sharedSettings].includeRootDocuments = sender.on;
    [[BXZSettings sharedSettings] save];
}

@end
