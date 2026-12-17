#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <Foundation/Foundation.h>

static UIColor *OCBg(void) {
    return [UIColor colorWithRed:14.0/255.0 green:17.0/255.0 blue:23.0/255.0 alpha:1.0];
}
static UIColor *OCPanel(void) {
    return [UIColor colorWithRed:20.0/255.0 green:25.0/255.0 blue:35.0/255.0 alpha:1.0];
}
static UIColor *OCSeparator(void) {
    return [UIColor colorWithRed:36.0/255.0 green:43.0/255.0 blue:56.0/255.0 alpha:1.0];
}
static UIColor *OCAccent(void) {
    return [UIColor colorWithRed:59.0/255.0 green:110.0/255.0 blue:246.0/255.0 alpha:1.0];
}
static UIColor *OCText(void) {
    return [UIColor colorWithRed:230.0/255.0 green:233.0/255.0 blue:239.0/255.0 alpha:1.0];
}
static UIColor *OCSub(void) {
    return [UIColor colorWithRed:139.0/255.0 green:149.0/255.0 blue:167.0/255.0 alpha:1.0];
}

#pragma mark - Remote web view

@interface RemoteViewController : UIViewController <WKNavigationDelegate>
@property (nonatomic, strong) NSURL *targetURL;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation RemoteViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = OCBg();
    self.edgesForExtendedLayout = UIRectEdgeNone;

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.allowsInlineMediaPlayback = YES;
    self.webView = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:cfg];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.navigationDelegate = self;
    self.webView.backgroundColor = OCBg();
    self.webView.opaque = YES;
    self.webView.scrollView.backgroundColor = OCBg();
    [self.view addSubview:self.webView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    self.spinner.color = OCText();
    self.spinner.hidesWhenStopped = YES;
    self.spinner.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds));
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:self.spinner];

    UIBarButtonItem *reload = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadPage)];
    self.navigationItem.rightBarButtonItem = reload;

    [self loadTarget];
}

- (void)loadTarget {
    if (!self.targetURL) return;
    [self.spinner startAnimating];
    NSURLRequest *req = [NSURLRequest requestWithURL:self.targetURL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20.0];
    [self.webView loadRequest:req];
}

- (void)reloadPage {
    [self loadTarget];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self.spinner stopAnimating];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self.spinner stopAnimating];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self.spinner stopAnimating];
    if (error.code == NSURLErrorCancelled) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (webView.URL == nil) {
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Нет связи"
                                                                      message:@"Не удалось открыть пульт. Проверьте, что ПК включён и Tailscale активен."
                                                               preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Повторить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self loadTarget]; }]];
            [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:a animated:YES completion:nil];
        }
    });
}

@end

#pragma mark - Servers list

@interface ServersViewController : UITableViewController
@property (nonatomic, strong) NSArray *discovered;
@property (nonatomic, strong) NSMutableArray *manual;
@property (nonatomic, strong) NSArray *servers;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) NSTimeInterval lastDiscovery;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) NSTimer *retryTimer;
@end

@implementation ServersViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"OpenCode";
    self.view.backgroundColor = OCBg();
    self.tableView.backgroundColor = OCBg();
    self.tableView.separatorColor = OCSeparator();
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 14, 0, 14);
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 66.0;
    self.tableView.contentInset = UIEdgeInsetsMake(6, 0, 8, 0);

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.spinner.color = OCText();
    self.spinner.hidesWhenStopped = YES;
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addManual)],
        [[UIBarButtonItem alloc] initWithCustomView:self.spinner]
    ];

    UIRefreshControl *rc = [[UIRefreshControl alloc] init];
    [rc addTarget:self action:@selector(discover) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    self.headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 38)];
    self.headerView.backgroundColor = OCBg();
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, 292, 28)];
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.statusLabel.backgroundColor = [UIColor clearColor];
    self.statusLabel.textColor = OCSub();
    self.statusLabel.font = [UIFont systemFontOfSize:12.5];
    self.statusLabel.text = @"Поиск компьютеров в Tailscale…";
    [self.headerView addSubview:self.statusLabel];
    self.tableView.tableHeaderView = self.headerView;

    [self loadPersisted];
    [self rebuildList];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appBecameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGFloat w = self.tableView.bounds.size.width;
    if (w > 0 && fabs(self.headerView.frame.size.width - w) > 0.5) {
        CGRect f = self.headerView.frame;
        f.size.width = w;
        self.headerView.frame = f;
        CGRect lf = self.statusLabel.frame;
        lf.size.width = MAX(100.0, w - 28.0);
        self.statusLabel.frame = lf;
        self.tableView.tableHeaderView = self.headerView;
    }
}

- (void)dealloc {
    [self.retryTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)retryTick {
    if (self.task) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (self.servers.count == 0 || now - self.lastDiscovery > 14.0) {
        [self discover];
    }
}

- (void)loadPersisted {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSArray *man = [d arrayForKey:@"OCManualServers"];
    self.manual = man ? [man mutableCopy] : [NSMutableArray array];
    NSArray *cached = [d arrayForKey:@"OCLastDiscovered"];
    if (cached && [cached isKindOfClass:[NSArray class]]) {
        self.discovered = cached;
    } else {
        self.discovered = @[];
    }
}

- (void)saveManual {
    [[NSUserDefaults standardUserDefaults] setObject:self.manual forKey:@"OCManualServers"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)saveDiscovered {
    [[NSUserDefaults standardUserDefaults] setObject:self.discovered forKey:@"OCLastDiscovered"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)appBecameActive {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - self.lastDiscovery > 12.0) {
        [self discover];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - self.lastDiscovery > 2.0) {
        [self discover];
    }
    [self.retryTimer invalidate];
    self.retryTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(retryTick) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.retryTimer invalidate];
    self.retryTimer = nil;
}

- (void)setStatus:(NSString *)text {
    self.statusLabel.text = text;
}

- (NSString *)seedURLString {
    id v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"OCSeedURL"];
    return [v isKindOfClass:[NSString class]] ? (NSString *)v : nil;
}

- (NSString *)seedTokenString {
    id v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"OCSeedToken"];
    return [v isKindOfClass:[NSString class]] ? (NSString *)v : nil;
}

- (void)discover {
    [self.refreshControl endRefreshing];
    if (self.task) return;

    NSString *seed = [self seedURLString];
    NSString *seedToken = [self seedTokenString];
    if (seed.length == 0) {
        [self setStatus:@"Автопоиск не настроен — добавьте сервер кнопкой ＋"];
        [self.spinner stopAnimating];
        return;
    }
    while ([seed hasSuffix:@"/"]) seed = [seed substringToIndex:seed.length - 1];
    NSString *urlStr = [seed stringByAppendingString:@"/api/oc/machines"];
    if (seedToken.length) {
        urlStr = [urlStr stringByAppendingFormat:@"?token=%@", [seedToken stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]]];
    }
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) {
        [self setStatus:@"Некорректный адрес автопоиска"];
        return;
    }
    [self.spinner startAnimating];
    [self setStatus:@"Поиск компьютеров в Tailscale…"];
    self.lastDiscovery = [[NSDate date] timeIntervalSince1970];

    NSURLSessionConfiguration *sc = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    sc.timeoutIntervalForRequest = 7.0;
    sc.timeoutIntervalForResource = 10.0;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:sc];
    NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:7.0];
    __weak typeof(self) weakSelf = self;
    self.task = [session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSArray *machines = nil;
        NSString *fail = nil;
        if (error) {
            fail = [NSString stringWithFormat:@"Основной ПК недоступен: %@", error.localizedDescription];
        } else if (!data) {
            fail = @"Пустой ответ сервера поиска";
        } else {
            NSError *jerr = nil;
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jerr];
            if ([obj isKindOfClass:[NSDictionary class]] && [obj[@"machines"] isKindOfClass:[NSArray class]]) {
                machines = obj[@"machines"];
            } else {
                fail = @"Сервер поиска вернул неожиданный ответ";
            }
        }
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *m in machines) {
            if (![m isKindOfClass:[NSDictionary class]]) continue;
            NSString *name = [m[@"name"] isKindOfClass:[NSString class]] ? m[@"name"] : @"OpenCode";
            NSString *ip = [m[@"ip"] isKindOfClass:[NSString class]] ? m[@"ip"] : @"";
            NSNumber *portNum = [m[@"port"] isKindOfClass:[NSNumber class]] ? m[@"port"] : @8787;
            NSString *base = [m[@"url"] isKindOfClass:[NSString class]] ? m[@"url"] : nil;
            NSString *token = [m[@"token"] isKindOfClass:[NSString class]] ? m[@"token"] : @"";
            BOOL ready = YES;
            if ([m[@"ready"] isKindOfClass:[NSNumber class]]) {
                ready = [m[@"ready"] boolValue];
            }
            if (!ready) {
                NSString *where = ip.length ? ip : (base.length ? base : @"Tailscale");
                NSString *subtitle = [NSString stringWithFormat:@"%@ · нет агента OpenCode", where];
                [out addObject:@{@"name": name, @"subtitle": subtitle, @"openURL": @"", @"online": @NO, @"ready": @NO}];
                continue;
            }
            if (base.length == 0 && ip.length) {
                base = [NSString stringWithFormat:@"http://%@:%@", ip, portNum];
            }
            if (base.length == 0) continue;
            while ([base hasSuffix:@"/"]) base = [base substringToIndex:base.length - 1];
            NSString *openURL = base;
            if (token.length) {
                NSString *sep = ([base rangeOfString:@"?"].location == NSNotFound) ? @"?" : @"&";
                openURL = [base stringByAppendingFormat:@"%@token=%@", sep, token];
            }
            NSString *subtitle = [NSString stringWithFormat:@"%@:%@ · Tailscale", ip.length ? ip : base, portNum];
            [out addObject:@{@"name": name, @"subtitle": subtitle, @"openURL": openURL, @"online": @YES, @"ready": @YES}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            ServersViewController *ss = weakSelf;
            if (!ss) return;
            ss.task = nil;
            [ss.spinner stopAnimating];
            if (out.count > 0 || !fail) {
                ss.discovered = out;
                [ss saveDiscovered];
            }
            [ss rebuildList];
            if (fail && out.count == 0) {
                [ss setStatus:[NSString stringWithFormat:@"%@ — пробую снова…", fail]];
            } else {
                NSUInteger readyCount = 0;
                for (NSDictionary *x in ss.discovered) {
                    if ([x isKindOfClass:[NSDictionary class]] && [x[@"openURL"] length] > 0) readyCount++;
                }
                for (NSDictionary *x in ss.manual) {
                    if ([x isKindOfClass:[NSDictionary class]] && [x[@"openURL"] length] > 0) readyCount++;
                }
                NSUInteger total = ss.discovered.count + ss.manual.count;
                if (readyCount < total) {
                    [ss setStatus:[NSString stringWithFormat:@"ПК в Tailscale: %lu · OpenCode готов: %lu", (unsigned long)total, (unsigned long)readyCount]];
                } else {
                    [ss setStatus:[NSString stringWithFormat:@"Компьютеров с OpenCode: %lu", (unsigned long)total]];
                }
            }
        });
    }];
    [self.task resume];
}

- (UIImage *)dotImageWithColor:(UIColor *)color {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(12, 12), NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(1, 1, 10, 10));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

- (void)rebuildList {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *d in self.discovered) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        if (!d[@"name"]) continue;
        [all addObject:d];
    }
    for (NSDictionary *d in self.manual) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        if (!d[@"name"]) continue;
        [all addObject:d];
    }
    self.servers = all;
    if (self.servers.count == 0) {
        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 300, 160)];
        lbl.numberOfLines = 0;
        lbl.textAlignment = NSTextAlignmentCenter;
        lbl.textColor = OCSub();
        lbl.font = [UIFont systemFontOfSize:14];
        lbl.text = @"Компьютеры с OpenCode не найдены.\n\nПроверьте Tailscale на ПК и iPad,\nпотяните список вниз для обновления\nили добавьте адрес вручную кнопкой ＋.";
        self.tableView.backgroundView = lbl;
    } else {
        self.tableView.backgroundView = nil;
    }
    [self.tableView reloadData];
}

- (void)addManual {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Добавить сервер"
                                                              message:@"Введите адрес пульта OpenCode Remote с токеном"
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Название (например, MSI)";
        tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"http://100.x.x.x:8787/?token=...";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.keyboardType = UIKeyboardTypeURL;
        tf.font = [UIFont systemFontOfSize:13];
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Добавить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act) {
        ServersViewController *ss = weakSelf;
        NSString *name = [a.textFields[0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *addr = [a.textFields[1].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (addr.length == 0) return;
        if (![addr hasPrefix:@"http://"] && ![addr hasPrefix:@"https://"]) {
            addr = [@"http://" stringByAppendingString:addr];
        }
        if (name.length == 0) name = addr;
        NSDictionary *entry = @{@"name": name, @"subtitle": @"добавлен вручную", @"openURL": addr, @"online": @YES, @"ready": @YES};
        [ss.manual addObject:entry];
        [ss saveManual];
        [ss rebuildList];
        [ss setStatus:[NSString stringWithFormat:@"Серверов: %lu", (unsigned long)ss.servers.count]];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.servers.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"serverCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    }
    NSDictionary *s = self.servers[(NSUInteger)indexPath.row];
    cell.backgroundColor = OCPanel();
    cell.textLabel.textColor = OCText();
    cell.detailTextLabel.textColor = OCSub();
    cell.textLabel.font = [UIFont boldSystemFontOfSize:16.0];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
    cell.textLabel.text = s[@"name"];
    cell.detailTextLabel.text = s[@"subtitle"];
    BOOL isReady = ([s[@"openURL"] length] > 0) && (!s[@"ready"] || [s[@"ready"] boolValue]);
    UIColor *dotColor = isReady
        ? [UIColor colorWithRed:52.0/255.0 green:211.0/255.0 blue:153.0/255.0 alpha:1.0]
        : [UIColor colorWithRed:251.0/255.0 green:191.0/255.0 blue:36.0/255.0 alpha:1.0];
    cell.imageView.image = [self dotImageWithColor:dotColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    UIView *sel = [[UIView alloc] initWithFrame:cell.bounds];
    sel.backgroundColor = [UIColor colorWithRed:25.0/255.0 green:36.0/255.0 blue:59.0/255.0 alpha:1.0];
    cell.selectedBackgroundView = sel;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *s = self.servers[(NSUInteger)indexPath.row];
    if ([s[@"openURL"] length] == 0) {
        NSString *msg = [NSString stringWithFormat:@"На компьютере %@ пока не запущен агент OpenCode Remote.\n\nЗапусти на нём один раз install.bat из архива OpenCodeRemoteAgent-Windows.zip (лежит на основном ПК). После этого компьютер появится здесь с зелёной точкой, и им можно будет управлять.", s[@"name"]];
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Нужен агент OpenCode" message:msg preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    NSURL *u = [NSURL URLWithString:s[@"openURL"]];
    if (!u) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ошибка" message:@"Некорректный адрес сервера" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    RemoteViewController *vc = [[RemoteViewController alloc] init];
    vc.title = s[@"name"];
    vc.targetURL = u;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    NSDictionary *s = self.servers[(NSUInteger)indexPath.row];
    if ([self.manual containsObject:s]) {
        [self.manual removeObject:s];
        [self saveManual];
        [self rebuildList];
    }
}

@end

#pragma mark - App delegate

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = OCBg();
    ServersViewController *vc = [[ServersViewController alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = [UIColor colorWithRed:20.0/255.0 green:25.0/255.0 blue:35.0/255.0 alpha:1.0];
    nav.navigationBar.tintColor = OCAccent();
    nav.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: OCText()};
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
