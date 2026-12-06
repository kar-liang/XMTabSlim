//
//  XMTabSlim.xm  (v7)
//  喜马拉雅底栏精简：去掉「刷刷」和「会员」两个 tab，只留首页 / 中央播放 / 我的。
//
//  v7 = v6 + 液态玻璃皮（Yuan 选方案 1）：不动按钮与点击逻辑，只把按钮
//  宿主容器的背景换成 iOS 26 UIGlassEffect 玻璃（悬浮胶囊），并隐藏
//  自带的背景图与皮肤 PAG 背景、清空系统 tabBar 背景。
//  v6 换思路，学 XHSNative：先把原始页面数组与按钮数组成套抓下来存好，
//  再按标题配对（两数组平行、同序），成套拼出只含首页/我的的精简版装回去；
//  App 每次重建都从存好的原始套装重拼，不再逐个调用去过滤/摘除。
//  喜马拉雅按钮无自带序号，点击按数组位置对应页面，两边必须成套动。
//  v4 教训：按钮数组与 VC 列表摘除不一致导致下标错位（「我的」点不动、
//  刷剧串位）。v5 原则：只过滤控制器列表（raw + viewControllers），然后调用
//  App 自己的 refreshTabBarItems 让它按过滤后的列表重建按钮与下标，
//  插件绝不手动删按钮、绝不改 frame；残留的违规按钮只 hidden 隐藏保下标。
//  v3 已生效（刷刷/会员消失）但误伤「我的」：按钮文本兜底递归扫了全部子标签，
//  扫到「我的」按钮上的会员推广气泡（bubbleText）而误判。v4 改为只认按钮
//  自身的 text / textLabel 精确等于「刷刷」「会员」，不再递归、不再模糊匹配；
//  VC 类名黑名单也去掉过宽的 VipTab 子串，只留 ShortStream 与 MultiVIP。
//  v1/v2 的方法 hook 均未见效。二进制侧已确认：XMMainTabBarController 是全 App
//  唯一的 tab 控制器、无子类，类名与方法名无误。因此 v3 增加两件事：
//    1. 自检提示：dylib 加载后在屏幕顶部短暂显示「XMTabSlim v3 已加载」，
//       用来区分「根本没加载」和「加载了但没打中」。
//    2. 主动查找 + 持续执行：不再只等 hook 时机，加载后定时遍历窗口视图树
//       找到 XMMainTabBarController 实例直接执行 Enforce；并 hook 它自己的
//       刷新通知处理与按钮重建方法，每次刷新后都再 Enforce 一次。
//  按钮识别除下标对应外，增加文本兜底：按钮的 dressText 或其子 Label 文本
//  含「刷刷」「会员」即摘除。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface XMMainTabBarController : UITabBarController
@property (nonatomic, strong) NSArray<UIViewController *> *rawTabControllers;
@property (nonatomic, strong) NSMutableArray *tabBarButtons;
- (void)initTabBarItems;
- (void)setupTabBarItems;
- (void)refreshTabBarItems;
- (void)reloadTabBarButtonsStyle;
- (void)p_handleTabBarRefreshNotification;
@end

static BOOL XMTSClassNameBanned(NSString *cls) {
    if ([cls containsString:@"ShortStream"]) return YES;
    if ([cls containsString:@"MultiVIP"]) return YES;
    return NO;
}

static BOOL XMTSIsBannedVC(UIViewController *vc, NSUInteger depth) {
    if (!vc || depth > 3) return NO;
    if (XMTSClassNameBanned(NSStringFromClass([vc class]))) return YES;
    NSString *title = vc.tabBarItem.title;
    if ([title isEqualToString:@"刷刷"] || [title isEqualToString:@"会员"]) return YES;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        UIViewController *root = ((UINavigationController *)vc).viewControllers.firstObject;
        if (root && root != vc) return XMTSIsBannedVC(root, depth + 1);
    }
    return NO;
}

static NSArray<UIViewController *> *XMTSFiltered(NSArray<UIViewController *> *vcs) {
    if (vcs.count < 3) return vcs;
    NSMutableArray<UIViewController *> *out = [NSMutableArray arrayWithCapacity:vcs.count];
    for (UIViewController *vc in vcs) {
        if (!XMTSIsBannedVC(vc, 0)) [out addObject:vc];
    }
    if (out.count < 2 || out.count == vcs.count) return vcs;
    return [out copy];
}

static NSString *XMTSButtonTitle(UIView *btn) {
    NSString *t = nil;
    @try { t = [btn valueForKey:@"text"]; } @catch (__unused id e) {}
    if ([t isKindOfClass:[NSString class]] && t.length) return t;
    UILabel *tl = nil;
    @try { tl = [btn valueForKey:@"textLabel"]; } @catch (__unused id e) {}
    if ([tl isKindOfClass:[UILabel class]] && tl.text.length) return tl.text;
    return nil;
}

static BOOL XMTSIsDropTitle(NSString *t) {
    return [t isEqualToString:@"刷刷"] || [t isEqualToString:@"刷剧"] || [t isEqualToString:@"会员"];
}

// 原始套装（第一次见到完整列表时抓下，之后都从它重拼）
static NSArray *gXMTSOrigRaw = nil;
static NSArray *gXMTSOrigButtons = nil;

static BOOL XMTSButtonIsBanned(UIView *btn) {
    // 只认按钮自身的标题（text 属性或 textLabel），精确相等才算；
    // 不递归子视图、不做包含匹配，避免误伤带会员推广气泡的「我的」按钮。
    NSString *t = nil;
    @try { t = [btn valueForKey:@"text"]; } @catch (__unused id e) {}
    if ([t isEqualToString:@"刷刷"] || [t isEqualToString:@"会员"]) return YES;
    UILabel *tl = nil;
    @try { tl = [btn valueForKey:@"textLabel"]; } @catch (__unused id e) {}
    if ([tl isKindOfClass:[UILabel class]]) {
        NSString *lt = tl.text;
        if ([lt isEqualToString:@"刷刷"] || [lt isEqualToString:@"会员"]) return YES;
    }
    return NO;
}

static BOOL gXMTSEnforcing = NO;

// ---------- 液态玻璃皮 ----------

static char kXMTSGlassKey;
static void XMTSApplyGlass(XMMainTabBarController *ctrl) {
    if (!ctrl) return;
    if (!NSClassFromString(@"UIGlassEffect")) return; // iOS 26 以下没有系统玻璃，跳过
    NSMutableArray *btns = nil;
    @try { btns = ctrl.tabBarButtons; } @catch (__unused id e) {}
    UIView *host = nil;
    if ([btns isKindOfClass:[NSArray class]]) {
        for (id b in btns) {
            if ([b isKindOfClass:[UIView class]] && ((UIView *)b).superview) {
                host = ((UIView *)b).superview;
                break;
            }
        }
    }
    if (!host) host = ctrl.tabBar;
    if (!host) return;

    // 藏掉 App 自带的背景图与皮肤动画背景，系统栏背景也清空
    @try {
        UIView *bg = [ctrl valueForKey:@"customBackgroundImage"];
        if ([bg isKindOfClass:[UIView class]]) bg.hidden = YES;
    } @catch (__unused id e) {}
    @try {
        UIView *dress = [ctrl valueForKey:@"tabDressBackgroundView"];
        if ([dress isKindOfClass:[UIView class]]) dress.hidden = YES;
    } @catch (__unused id e) {}
    @try {
        UITabBarAppearance *ap = [[UITabBarAppearance alloc] init];
        [ap configureWithTransparentBackground];
        ctrl.tabBar.standardAppearance = ap;
        ctrl.tabBar.scrollEdgeAppearance = ap;
        ctrl.tabBar.backgroundColor = [UIColor clearColor];
    } @catch (__unused id e) {}
    host.backgroundColor = [UIColor clearColor];

    UIVisualEffectView *glass = objc_getAssociatedObject(host, &kXMTSGlassKey);
    if (!glass) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        effect.interactive = YES;
        glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.layer.shadowColor = [UIColor blackColor].CGColor;
        glass.layer.shadowOpacity = 0.12;
        glass.layer.shadowRadius = 12;
        glass.layer.shadowOffset = CGSizeMake(0, 4);
        [host insertSubview:glass atIndex:0];
        objc_setAssociatedObject(host, &kXMTSGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 悬浮胶囊：左右各留 10、上下各留 6，圆角取半高
    CGRect b = host.bounds;
    CGRect f = CGRectMake(10, 6, b.size.width - 20, b.size.height - 12);
    if (f.size.width > 0 && f.size.height > 0) {
        glass.frame = f;
        glass.layer.cornerRadius = f.size.height / 2.0;
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.clipsToBounds = YES;
    }
}



static void XMTSEnforce(XMMainTabBarController *ctrl) {
    if (gXMTSEnforcing || !ctrl) return;
    gXMTSEnforcing = YES;
    XMTSApplyGlass(ctrl);
    NSArray<UIViewController *> *raw = nil;
    @try { raw = ctrl.rawTabControllers; } @catch (__unused id e) {}
    if (![raw isKindOfClass:[NSArray class]] || raw.count == 0) {
        raw = ctrl.viewControllers;
    }
    NSMutableArray *liveBtns = nil;
    @try { liveBtns = ctrl.tabBarButtons; } @catch (__unused id e) {}

    // 1) 抓原始套装：见到更完整的列表就更新存档
    if ([raw isKindOfClass:[NSArray class]] && raw.count >= 4 &&
        (!gXMTSOrigRaw || raw.count > gXMTSOrigRaw.count)) {
        gXMTSOrigRaw = [raw copy];
        if ([liveBtns isKindOfClass:[NSArray class]] && liveBtns.count == raw.count) {
            gXMTSOrigButtons = [liveBtns copy];
        }
    }

    if (gXMTSOrigRaw) {
        // 2) 从原始套装算出要留的下标（页面与按钮同序配对）
        NSMutableIndexSet *keepIdx = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < gXMTSOrigRaw.count; i++) {
            UIViewController *vc = gXMTSOrigRaw[i];
            NSString *title = vc.tabBarItem.title;
            BOOL drop = XMTSIsBannedVC(vc, 0) || XMTSIsDropTitle(title);
            if (!drop) [keepIdx addIndex:i];
        }
        if (keepIdx.count >= 2 && keepIdx.count < gXMTSOrigRaw.count) {
            NSArray *keptVCs = [gXMTSOrigRaw objectsAtIndexes:keepIdx];
            // 3) 成套装回：先页面，后按钮（原地摘除多余按钮，保住数组对象本身）
            if (![raw isEqualToArray:keptVCs]) {
                @try { ctrl.rawTabControllers = keptVCs; } @catch (__unused id e) {}
                @try { ctrl.viewControllers = keptVCs; } @catch (__unused id e) {}
            }
            if (gXMTSOrigButtons && [liveBtns isKindOfClass:[NSMutableArray class]]) {
                NSArray *keptBtns = [gXMTSOrigButtons objectsAtIndexes:keepIdx];
                if (liveBtns.count != keptBtns.count || ![liveBtns isEqualToArray:keptBtns]) {
                    NSMutableArray *toRemove = [NSMutableArray array];
                    for (id b in liveBtns) {
                        if (![keptBtns containsObject:b]) [toRemove addObject:b];
                    }
                    for (id b in toRemove) {
                        if ([b isKindOfClass:[UIView class]]) [(UIView *)b removeFromSuperview];
                    }
                    [liveBtns removeObjectsInArray:toRemove];
                }
            } else if ([liveBtns isKindOfClass:[NSMutableArray class]]) {
                // 没有配对存档时退一步：按按钮自身标题摘除
                NSMutableArray *toRemove = [NSMutableArray array];
                for (id b in liveBtns) {
                    if ([b isKindOfClass:[UIView class]] && XMTSIsDropTitle(XMTSButtonTitle((UIView *)b))) {
                        [toRemove addObject:b];
                    }
                }
                if (toRemove.count && liveBtns.count - toRemove.count >= 2) {
                    for (id b in toRemove) [(UIView *)b removeFromSuperview];
                    [liveBtns removeObjectsInArray:toRemove];
                }
            }
            // 4) 选中项别越界
            if (ctrl.selectedIndex >= keptVCs.count) {
                @try { ctrl.selectedIndex = 0; } @catch (__unused id e) {}
            }
            // 5) 让 App 按新数组自己重新布局
            @try { [ctrl refreshTabBarItems]; } @catch (__unused id e) {}
        }
    }
    gXMTSEnforcing = NO;
}

// ---------- 主动查找 ----------

static void XMTSWalkVC(UIViewController *vc, Class cls, XMMainTabBarController **found, NSUInteger depth) {
    if (!vc || *found || depth > 12) return;
    if ([vc isKindOfClass:cls]) { *found = (XMMainTabBarController *)vc; return; }
    for (UIViewController *child in vc.childViewControllers) {
        XMTSWalkVC(child, cls, found, depth + 1);
        if (*found) return;
    }
    if (vc.presentedViewController) XMTSWalkVC(vc.presentedViewController, cls, found, depth + 1);
}

static XMMainTabBarController *XMTSFindMainTab(void) {
    Class cls = objc_getClass("XMMainTabBarController");
    if (!cls) return nil;
    XMMainTabBarController *found = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            XMTSWalkVC(w.rootViewController, cls, &found, 0);
            if (found) return found;
        }
    }
    return found;
}

static void XMTSSeekAndEnforce(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        XMMainTabBarController *ctrl = XMTSFindMainTab();
        if (ctrl) XMTSEnforce(ctrl);
    });
}

// ---------- 自检提示 ----------

static BOOL gXMTSToastShown = NO;
static void XMTSShowToast(void) {
    if (gXMTSToastShown) return;
    gXMTSToastShown = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
        if (!win) return;
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 54, win.bounds.size.width, 26)];
        label.text = @"XMTabSlim v7 已加载";
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont boldSystemFontOfSize:13];
        label.textColor = [UIColor whiteColor];
        label.backgroundColor = [[UIColor systemGreenColor] colorWithAlphaComponent:0.85];
        [win addSubview:label];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [label removeFromSuperview];
        });
    });
}

// ---------- Hooks ----------

%hook XMMainTabBarController

- (void)setRawTabControllers:(NSArray<UIViewController *> *)raw {
    %orig(XMTSFiltered(raw));
}

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers {
    %orig(XMTSFiltered(viewControllers));
}

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers animated:(BOOL)animated {
    %orig(XMTSFiltered(viewControllers), animated);
}

- (void)initTabBarItems {
    %orig;
    XMTSEnforce(self);
}

- (void)setupTabBarItems {
    %orig;
    XMTSEnforce(self);
}

- (void)refreshTabBarItems {
    %orig;
    XMTSEnforce(self);
}

- (void)reloadTabBarButtonsStyle {
    %orig;
    XMTSEnforce(self);
}

- (void)p_handleTabBarRefreshNotification {
    %orig;
    XMTSEnforce(self);
}

- (void)viewDidLoad {
    %orig;
    XMTSEnforce(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    XMTSEnforce(self);
}

%end

%ctor {
    %init;
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        XMTSShowToast();
        XMTSSeekAndEnforce();
    }];
    for (NSNumber *delay in @[@1.5, @4.0, @8.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            XMTSSeekAndEnforce();
        });
    }
}
}
