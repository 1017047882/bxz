// BXZInstalledViewController.m — 已安装应用列表 + 卸载确认（红色破坏性按钮）
#import "BXZInstalledViewController.h"
#import "BXZUninstaller.h"
#import "BXZSettings.h"

@interface BXZInstalledViewController ()
@property (nonatomic, strong) NSArray<BXZUninstalledApp *> *apps;
@end

@implementation BXZInstalledViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"已安装";
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"appCell"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                           target:self
                                                                                           action:@selector(refreshList)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshList];
}

- (void)refreshList {
    self.apps = [BXZUninstaller listInstalledApps];
    [self.tableView reloadData];
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"appCell" forIndexPath:indexPath];
    BXZUninstalledApp *app = self.apps[indexPath.row];
    NSMutableString *title = [NSMutableString stringWithString:app.displayName ?: @"?"];
    if (app.systemApp) [title appendString:@"  🔒"];
    if (app.installedByBxz) [title appendString:@"  ✓bxz"];
    cell.textLabel.text = title;
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont systemFontOfSize:14];
    cell.textLabel.text = [NSString stringWithFormat:@"%@\n%@  ·  v%@", title, app.bundleId ?: @"", app.version ?: @""];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 56.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BXZUninstalledApp *app = self.apps[indexPath.row];
    if (app.systemApp) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"禁止卸载"
                                                                   message:@"系统应用（com.apple.* / /System）不可卸载。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }

    BOOL deleteData = [BXZSettings sharedSettings].deleteDataOnUninstall;
    NSString *msg = deleteData
        ? [NSString stringWithFormat:@"将删除 %@ 及其数据容器。此操作不可恢复！", app.displayName]
        : [NSString stringWithFormat:@"将删除 %@ 的应用包，数据容器会保留。", app.displayName];
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"确认卸载？"
                                                                     message:msg
                                                              preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *uninstall = [UIAlertAction actionWithTitle:@"卸载（不可恢复）"
                                                        style:UIAlertActionStyleDestructive
                                                      handler:^(UIAlertAction *a) { [self performUninstall:app]; }];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [confirm addAction:uninstall];
    [confirm addAction:cancel];
    confirm.popoverPresentationController.sourceView = [tableView cellForRowAtIndexPath:indexPath];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)performUninstall:(BXZUninstalledApp *)app {
    NSError *error = nil;
    BXZUninstallResult *result = [BXZUninstaller uninstallApp:app error:&error];
    NSString *title = result.succeeded ? @"卸载完成" : @"卸载失败";
    NSString *msg = result.succeeded ? result.message : (error.localizedDescription ?: result.message);
    UIAlertController *done = [UIAlertController alertControllerWithTitle:title
                                                                  message:msg
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:done animated:YES completion:nil];
    [self refreshList];
}

@end
