//
//  XMTabSlim.xm  (v3)
//  喜马拉雅底栏精简：去掉「刷刷」和「会员」两个 tab，只留首页 / 中央播放 / 我的。
//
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
    if ([cls containsString:@"VipTab"] || [cls containsString:@"VIPTab"]) return YES;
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

static void XMTSCollectLabelTexts(UIView *v, NSMutableArray<NSString *> *out, NSUInteger depth) {
    if (!v || depth > 4) return;
    if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text;
        if (t.length) [out addObject:t];
    }
    for (UIView *sub in v.subviews) XMTSCollectLabelTexts(sub, out, depth + 1);
}

static BOOL XMTSButtonIsBanned(UIView *btn) {
    NSString *dress = nil;
    @try { dress = [btn valueForKey:@"dressText"]; } @catch (__unused id e) {}
    if ([dress isEqualToString:@"刷刷"] || [dress containsString:@"刷刷"] || [dress containsString:@"会员"]) return YES;
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    XMTSCollectLabelTexts(btn, texts, 0);
    for (NSString *t in texts) {
        if ([t containsString:@"刷刷"] || [t isEqualToString:@"会员"]) return YES;
    }
    return NO;
}

static void XMTSRelayoutButtons(XMMainTabBarController *ctrl) {
    NSMutableArray *btns = ctrl.tabBarButtons;
    if (![btns isKindOfClass:[NSMutableArray class]] || btns.count == 0) return;
    NSMutableArray<UIView *> *visible = [NSMutableArray array];
    UIView *host = nil;
    for (id b in btns) {
        if ([b isKindOfClass:[UIView class]] && !((UIView *)b).hidden) {
            [visible addObject:(UIView *)b];
            if (!host) host = ((UIView *)b).superview;
        }
    }
    if (visible.count < 2 || !host) return;
    [visible sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.x < b.frame.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    CGFloat slot = host.bounds.size.width / visible.count;
    if (slot <= 0) return;
    for (NSUInteger i = 0; i < visible.count; i++) {
        UIView *v = visible[i];
        CGRect f = v.frame;
        f.origin.x = slot * i;
        f.size.width = slot;
        v.frame = f;
    }
}

static BOOL gXMTSEnforcing = NO;

static void XMTSEnforce(XMMainTabBarController *ctrl) {
    if (gXMTSEnforcing || !ctrl) return;
    gXMTSEnforcing = YES;
    NSArray<UIViewController *> *raw = nil;
    @try { raw = ctrl.rawTabControllers; } @catch (__unused id e) {}
    if ([raw isKindOfClass:[NSArray class]] && raw.count >= 3) {
        NSMutableIndexSet *bannedIdx = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < raw.count; i++) {
            if (XMTSIsBannedVC(raw[i], 0)) [bannedIdx addIndex:i];
        }
        if (bannedIdx.count > 0 && raw.count - bannedIdx.count >= 2) {
            NSMutableArray *btns = nil;
            @try { btns = ctrl.tabBarButtons; } @catch (__unused id e) {}
            if ([btns isKindOfClass:[NSMutableArray class]] && btns.count == raw.count) {
                NSArray *toRemove = [btns objectsAtIndexes:bannedIdx];
                for (id b in toRemove) {
                    if ([b isKindOfClass:[UIView class]]) [(UIView *)b removeFromSuperview];
                }
                [btns removeObjectsAtIndexes:bannedIdx];
            }
            NSMutableArray<UIViewController *> *kept = [raw mutableCopy];
            [kept removeObjectsAtIndexes:bannedIdx];
            @try { ctrl.rawTabControllers = [kept copy]; } @catch (__unused id e) {}
        }
    }
    // 文本兜底摘按钮（下标对不上时靠这层）
    NSMutableArray *btns2 = nil;
    @try { btns2 = ctrl.tabBarButtons; } @catch (__unused id e) {}
    if ([btns2 isKindOfClass:[NSMutableArray class]] && btns2.count > 2) {
        NSMutableIndexSet *rm = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < btns2.count; i++) {
            id b = btns2[i];
            if ([b isKindOfClass:[UIView class]] && XMTSButtonIsBanned((UIView *)b)) [rm addIndex:i];
        }
        if (rm.count > 0 && btns2.count - rm.count >= 2) {
            NSArray *toRemove = [btns2 objectsAtIndexes:rm];
            for (id b in toRemove) [(UIView *)b removeFromSuperview];
            [btns2 removeObjectsAtIndexes:rm];
        }
    }
    NSArray<UIViewController *> *vcs = ctrl.viewControllers;
    NSArray<UIViewController *> *filtered = XMTSFiltered(vcs);
    if (filtered.count != vcs.count) {
        ctrl.viewControllers = filtered;
    }
    XMTSRelayoutButtons(ctrl);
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
        label.text = @"XMTabSlim v3 已加载";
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
