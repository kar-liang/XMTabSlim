//
//  XMTabSlim.xm  (v2)
//  喜马拉雅底栏精简：去掉「刷刷」和「会员」两个 tab，只留首页 / 中央播放 / 我的。
//
//  v1 只在 setViewControllers: 入口过滤，没生效：XMMainTabBarController 内部另有
//  rawTabControllers（原始 tab 列表）和 tabBarButtons（自绘按钮数组）两套数据，
//  底栏由 setupTabBarItems / refreshTabBarItems 按 rawTabControllers 重建，
//  过滤掉的 viewControllers 会被它盖回来。
//
//  v2 改为多层拦截：
//    1. setRawTabControllers: 入口过滤（源头）
//    2. setViewControllers: / setViewControllers:animated: 入口过滤（保留 v1 的）
//    3. initTabBarItems / setupTabBarItems / refreshTabBarItems 执行后强制执行一次
//       Enforce：过滤 rawTabControllers、按下标摘掉 tabBarButtons 里对应的按钮并
//       从界面上移除、再过滤 viewControllers、最后把剩余按钮按宽度均分重排
//    4. viewDidAppear: 再 Enforce 一次，兜住异步刷新
//
//  识别：根控制器类名含 ShortStream = 刷刷；含 MultiVIP / VipTab / VIPTab = 会员；
//  tabBarItem 标题「刷刷」「会员」兜底。任一列表过滤后不足 2 个则不动作（保险）。
//

#import <UIKit/UIKit.h>

@interface XMMainTabBarController : UITabBarController
@property (nonatomic, strong) NSArray<UIViewController *> *rawTabControllers;
@property (nonatomic, strong) NSMutableArray *tabBarButtons;
- (void)initTabBarItems;
- (void)setupTabBarItems;
- (void)refreshTabBarItems;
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

// 把 tabBarButtons 里剩下的按钮按其父视图宽度均分重排（中央播放钮是独立悬浮件，不在此数组内）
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
    // 1) 源头：rawTabControllers
    NSArray<UIViewController *> *raw = nil;
    @try { raw = ctrl.rawTabControllers; } @catch (__unused id e) {}
    if ([raw isKindOfClass:[NSArray class]] && raw.count >= 3) {
        NSMutableIndexSet *bannedIdx = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < raw.count; i++) {
            if (XMTSIsBannedVC(raw[i], 0)) [bannedIdx addIndex:i];
        }
        if (bannedIdx.count > 0 && raw.count - bannedIdx.count >= 2) {
            // 2) 按钮数组与 raw 下标对应，先摘按钮再改 raw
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
    // 3) viewControllers
    NSArray<UIViewController *> *vcs = ctrl.viewControllers;
    NSArray<UIViewController *> *filtered = XMTSFiltered(vcs);
    if (filtered.count != vcs.count) {
        ctrl.viewControllers = filtered;
    }
    // 4) 按钮重排
    XMTSRelayoutButtons(ctrl);
    gXMTSEnforcing = NO;
}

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

- (void)viewDidLoad {
    %orig;
    XMTSEnforce(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    XMTSEnforce(self);
}

%end

//  XMTabSlim.xm
//  喜马拉雅底栏精简：去掉「刷刷」和「会员」两个 tab，只留首页 / 中央播放 / 我的。
//
//  原理：底栏主控制器 XMMainTabBarController（UITabBarController 子类）自己重写了
//  setViewControllers: / setViewControllers:animated:，所有 tab 赋值都过它。
//  在赋值入口按根控制器类名过滤：
//    - 刷刷：类名含 ShortStream（XMShortStreamNavigationController / XMShortStreamBaseTabsVC）
//    - 会员：类名含 MultiVIP / VipTab / VIPTab（XMMultiVIPContainerViewController）
//  另以 tabBarItem 标题「刷刷」「会员」兜底。过滤后不足 2 个 tab 时不动作（保险）。
//

#import <UIKit/UIKit.h>

@interface XMMainTabBarController : UITabBarController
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
    // 保险：过滤后少于 2 个，说明识别错了，保持原样
    if (out.count < 2 || out.count == vcs.count) return vcs;
    return [out copy];
}

%hook XMMainTabBarController

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers {
    %orig(XMTSFiltered(viewControllers));
}

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers animated:(BOOL)animated {
    %orig(XMTSFiltered(viewControllers), animated);
}

- (void)viewDidLoad {
    %orig;
    // 兜底：若 tab 不是经 setViewControllers 赋值的，加载后再过滤一次
    NSArray<UIViewController *> *cur = self.viewControllers;
    NSArray<UIViewController *> *filtered = XMTSFiltered(cur);
    if (filtered.count != cur.count) {
        self.viewControllers = filtered;
    }
}

%end
