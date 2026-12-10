// BXZIpaListViewController.m — 自动扫描 Documents 中的 IPA 并列出
#import "BXZIpaListViewController.h"
#import "BXZIpaItem.h"
#import "BXZPaths.h"
#import "BXZArchive.h"
#import "BXZInstaller.h"
#import "BXZSettings.h"
#import "BXZManifest.h"

@interface BXZIpaListViewController ()
@property (nonatomic, strong) NSMutableArray<BXZIpaItem *> *items;
@property (nonatomic, strong) NSTimer *scanTimer;
@property (nonatomic, strong) UIRefreshControl *refresh;
@property (nonatomic, assign) BOOL scanning;
@end

@implementation BXZIpaListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"IPA 包";
    self.items = [NSMutableArray array];
    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(scanNow) forControlEvents:UIControlEventValueChanged];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"ipaCell"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"扫描"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(scanNow)];
    [self scanNow];
    [self scheduleAutoScan];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self scheduleAutoScan];
    [self scanNow];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.scanTimer invalidate];
    self.scanTimer = nil;
}

- (void)scheduleAutoScan {
    [self.scanTimer invalidate];
    self.scanTimer = nil;
    BXZSettings *settings = [BXZSettings sharedSettings];
    if (settings.autoScanEnabled && settings.autoScanInterval > 0) {
        self.scanTimer = [NSTimer scheduledTimerWithTimeInterval:settings.autoScanInterval
                                                          target:self
                                                        selector:@selector(scanNow)
                                                        userInfo:nil
                                                         repeats:YES];
    }
}

- (void)scanNow {
    if (self.scanning) return;
    self.scanning = YES;
    // 扫描放到全局队列，避免阻塞主线程（IPA 元数据解析读取 zip 中央目录）
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSMutableArray *found = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *dir in [[BXZSettings sharedSettings] scanDirectories]) {
            NSArray *paths = [BXZPaths filesWithExtension:@"ipa" inDirectory:dir maxDepth:2];
            for (NSString *path in paths) {
                BXZIpaItem *item = [[BXZIpaItem alloc] init];
                item.path = path;
                item.fileName = [path lastPathComponent];
                NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
                item.sizeBytes = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
                item.modifiedDate = attrs[NSFileModificationDate];
                NSError *e = nil;
                NSDictionary *info = [BXZArchive infoPlistFromIPA:path error:&e];
                if (info) {
                    item.bundleIdentifier = info[@"CFBundleIdentifier"] ?: @"";
                    item.displayName = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: item.fileName;
                    item.version = info[@"CFBundleShortVersionString"] ?: info[@"CFBundleVersion"] ?: @"";
                    item.status = [BXZManifest recordForBundleId:item.bundleIdentifier] ? @"已安装" : @"待安装";
                } else {
                    item.displayName = item.fileName;
                    item.status = @"解析失败";
                    item.detail = e.localizedDescription ?: @"无法读取 IPA";
                }
                [found addObject:item];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.items = found;
            [self.tableView reloadData];
            self.scanning = NO;
            [self.refreshControl endRefreshing];
        });
    });
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ipaCell" forIndexPath:indexPath];
    BXZIpaItem *item = self.items[indexPath.row];
    // 用两行 attributedText 显示（detailTextLabel 为只读，不直接赋值）
    // iOS 10 cell 默认 subtitle 样式需重建，这里用 textLabel.attributedText 两行
    NSString *combined = [NSString stringWithFormat:@"%@  [%@]\n%@",
                          item.displayName ?: @"?", item.status ?: @"", item.subtitle ?: @""];
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:combined];
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont systemFontOfSize:14];
    cell.textLabel.attributedText = attr;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 64.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BXZIpaItem *item = self.items[indexPath.row];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.displayName
                                                                   message:item.subtitle
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *install = [UIAlertAction actionWithTitle:@"安装此 IPA"
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *a) { [self installItem:item]; }];
    UIAlertAction *remove = [UIAlertAction actionWithTitle:@"删除 IPA 文件"
                                                     style:UIAlertActionStyleDestructive
                                                   handler:^(UIAlertAction *a) { [self confirmDeleteItem:item]; }];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [sheet addAction:install];
    [sheet addAction:remove];
    [sheet addAction:cancel];
    sheet.popoverPresentationController.sourceView = [tableView cellForRowAtIndexPath:indexPath];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)confirmDeleteItem:(BXZIpaItem *)item {
    NSString *msg = [NSString stringWithFormat:@"将删除安装包文件：\n%@\n\n应用本身不会被卸载。", item.fileName ?: item.path];
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"删除 IPA 安装包？"
                                                                     message:msg
                                                              preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *del = [UIAlertAction actionWithTitle:@"删除"
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *a) { [self deleteItem:item]; }];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [confirm addAction:cancel];
    [confirm addAction:del];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)deleteItem:(BXZIpaItem *)item {
    NSError *error = nil;
    BOOL ok = [[NSFileManager defaultManager] removeItemAtPath:item.path error:&error];
    NSString *title = ok ? @"已删除" : @"删除失败";
    NSString *msg = ok ? item.fileName : (error.localizedDescription ?: item.path);
    UIAlertController *done = [UIAlertController alertControllerWithTitle:title
                                                                  message:msg
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:done animated:YES completion:^{
        [self scanNow];  // 删除后立即重新扫描，列表刷新
    }];
}

- (void)installItem:(BXZIpaItem *)item {
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"正在安装"
                                                                      message:@"准备中…"
                                                               preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        BXZInstallResult *result = [BXZInstaller installIPAAtPath:item.path
                                                         progress:^(NSString *line) {
            dispatch_async(dispatch_get_main_queue(), ^{ progress.message = line; });
        }
                                                           error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [progress dismissViewControllerAnimated:YES completion:^{
                NSString *title = result.succeeded ? @"安装成功" : @"安装失败";
                NSString *msg = result.succeeded ? result.message : (error.localizedDescription ?: result.message);
                UIAlertController *done = [UIAlertController alertControllerWithTitle:title
                                                                              message:msg
                                                                       preferredStyle:UIAlertControllerStyleAlert];
                [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:done animated:YES completion:nil];
                [self scanNow];
            }];
        });
    });
}

@end
