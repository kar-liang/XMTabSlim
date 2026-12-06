# XMTabSlim

喜马拉雅（com.gemd.iting，9.5.31 实测）底栏精简插件，注入脱壳 IPA 用。

去掉底栏的「刷刷」和「会员」两个 tab，只保留首页 / 中央播放 / 我的。

## 原理

底栏主控制器 `XMMainTabBarController` 自己重写了 `setViewControllers:` /
`setViewControllers:animated:`，在赋值入口按根控制器类名过滤：

- 刷刷：类名含 `ShortStream`
- 会员：类名含 `MultiVIP` / `VipTab` / `VIPTab`

另以 tabBarItem 标题兜底；过滤后不足 2 个 tab 时不动作。

## 构建

GitHub Actions（macOS + Theos）出 `XMTabSlim-1.0.dylib`，推 `v*` 标签自动发 Release。

## 使用

用 LcSign 等工具把 dylib 注入喜马拉雅脱壳 IPA，重签安装。
