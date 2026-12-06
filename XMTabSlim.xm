//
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
