# Venera 1.6.3 · iOS Glass V3

V3 从 [JM 本地收藏缓存版 9590435](https://github.com/wyyxhump45-maker/venera/commit/959043568c590a2d320371740cd4274a18866409) 分支开发。首次启动默认启用，可在「设置 → 外观 → 液态玻璃界面」关闭。该开关随原有设置保存。关闭只切换界面，不清空数据，也不切换漫画源版本。

## 架构与边界

沿用项目指定的 Flutter 3.41.4、Dart 状态管理、嵌套路由、PageStorage、现有漫画源及阅读器。NaviPaneState.updatePage 负责页面切换，UIKit 负责控件显示、触摸与无障碍。保留已有分类和搜索请求参数、排序、连续模式和分页两条路径。原有简洁模式、缩放值和角标均沿用用户设置。

选择 UiKitView 嵌入 UIKit。纯 Flutter 效果无法调用系统玻璃渲染器。另建 SwiftUI 导航栈或把整页改写为原生控制器会引入双份路由、焦点和阅读进度状态。本版只在控制层使用平台视图，封面、漫画图片、滚动列表保持 Flutter 绘制。未引入额外渲染库，未调用私有 API。

| 位置 | iOS 26 及以上 | iOS 17 等较旧系统 |
| --- | --- | --- |
| 紧凑布局底栏 | UITabBar、UITabBarItem 和 SF Symbols，系统负责选中指示器与自身手势 | UIBlurEffect.systemMaterial 和原生按钮组成的悬浮栏，点按切换 |
| 常用返回、搜索、刷新、下载、阅读等按钮 | UIButton.Configuration.glass 或 prominentGlass，移除重复的手动拉伸 | UIButton 配合原生模糊背景 |
| 阅读控制 | 原生 UISlider、两组 UIGlassEffect，UIGlassContainerEffect 统一合成，切页带选择反馈 | UISlider 和系统模糊材质，保留同一批操作 |
| 搜索与部分详情控件 | UIGlassEffect 背景，Flutter 负责文字编辑、联想、复合操作与轻微触摸反馈 | 系统模糊背景，沿用 Flutter 输入 |
| 设置与选项 | 窄屏入口使用 UITableView.insetGrouped 和 SF Symbols，常用选择弹窗使用 UIAlertController | 使用同一套 UIKit 列表和弹窗 |
| 分页与菜单 | Flutter 布局标题及页码。数字跳页用 UIAlertController。兼容的菜单使用 UIMenu | 同左 |

Flutter 继续负责分组设置详情、平台自适应开关和滑块、复杂弹窗、筛选按钮、加载状态、章节列表及宽屏双栏。历史、书架、源管理、登录、下载等页面复用共享头部或主题。未逐项重写全部弹窗，也没有为每个缩略图创建原生视图。系统材质和指示器由 UIKit 决定。独立 UITabBar 嵌入 Flutter 后的折射范围、拖动效果会受系统版本和图层合成影响，不能保证与时钟逐帧一致。

## 交互与安全

- AppDelegate 仅额外注册 venera/glass 视图工厂和 venera/presentation 弹窗通道。各原生视图通过按 ID 区分的 venera/tabs、venera/control、venera/widget 通道回传选择、点击或页数。通道不传账号、密码、漫画图片或源数据。
- 分页模式下，收藏文件夹、分类、排行榜将页码并入标题。常用收藏文件夹的刷新在右侧更多菜单内。搜索等没有普通标题栏的页面使用随内容滚动的分页控件。窄空间优先保留可点击的数字。跳页输入限制为正整数，已知总页数时检查上限。原生弹窗不可用时保留 Flutter 路径。
- 内容下滚后暂时收起底栏，回滚、到底或停止约 0.9 秒后恢复。键盘弹起隐藏底栏。阅读器控件关闭后卸载，滑动中只更新局部预览，松手提交跳页。反向阅读保留相反进度方向。减少动态效果时停用自定义收起及部分过渡，降低透明度时自定义材质使用实色。
- 不更改 Bundle ID、签名、数据库、读写路径、收藏接口或网络处理。V3 继续读写基线 JM 缓存。V2 曾另用一种文件名，V3 不迁移该副本。从 V2 切换过来，较新的角标有可能需正常同步后才出现。旧版的 unexpected token 报错仅说明响应解析失败，未通过真实服务器复现，不能据此认定为 UI 引起或已修复。
- 升级前建议先用原版备份功能导出数据，保留可用的旧包。签名时沿用此前实际签名使用的标识、团队和适用的描述文件。不要先删应用。若签名工具改变标识或系统拒绝覆盖，先检查签名与备份。

## 构建

完整步骤见 [.github/workflows/ios-glass-v3.yml](../.github/workflows/ios-glass-v3.yml)。使用 macOS、兼容的 Xcode 26（优先 26.3）、CocoaPods、Rust 工具链和 pubspec 指定的 Flutter。先选好 Xcode，在仓库根目录执行以下命令。

```sh
set -e
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
rustup target add aarch64-apple-ios
flutter precache --ios
flutter pub get
base=959043568c590a2d320371740cd4274a18866409
dart analyze --no-fatal-warnings $(git diff --name-only "$base" HEAD -- lib | grep '\.dart$') test/ios_glass_test.dart
flutter test --reporter expanded test/network_favorite_index_test.dart test/ios_glass_test.dart
flutter build ios --release --no-codesign
lipo build/ios/iphoneos/Runner.app/Runner -verify_arch arm64
out=$(mktemp -d)
mkdir "$out/Payload"
ditto build/ios/iphoneos/Runner.app "$out/Payload/Runner.app"
(cd "$out" && zip -qry Venera-1.6.3-Liquid-Glass-v3-Unsigned.ipa Payload)
unzip -t "$out/Venera-1.6.3-Liquid-Glass-v3-Unsigned.ipa"
echo "$out"
```

## 设备验收

1. 先在同一网络、同一漫画源脚本与登录状态下验证 JM 分类首屏、排序、搜索、收藏、详情和实际翻页。若再次出现解析错误，记录时间、响应状态与类型，脱敏后对比开关前后和基线版。不要公开 Cookie、账号或完整日志。
2. 简洁模式 1.0 下检查首尾行、绿书签与阅读进度，测试页码 1、末页、越界、空输入和取消。抽查 Pic、E、JM 网络收藏与本地历史，重启核对进度。
3. 两台设备分别检查横竖屏、浅深色、键盘、减少动态效果、降低透明度、底栏拖动与返回手势。检查阅读器双页、反向、连续滚动、跳章、自动翻页、评论、下载与分享。
4. 自动测试采用离线数据。尚需真机验证网络账户、签名覆盖、实际折射、滚动帧时间、内存、发热和功耗。性能比较应使用相同图片、缓存状态和亮度，以 Instruments 采样为准。

参考 [Apple UIKit Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/284/)、[SwiftUI 自定义玻璃组件](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) 和 [Flutter iOS Platform Views](https://docs.flutter.dev/platform-integration/ios/platform-views)。

## 自动检查记录

- [发布构建](https://github.com/wyyxhump45-maker/venera/actions/runs/51914661060)使用提交 4f3a7188dea5dd3dcf1becf9a6f8fcb2f1efa985。此后追加的测试及说明不进入客户端。
- [扩展回归测试](https://github.com/wyyxhump45-maker/venera/actions/runs/51915653047)共 19 项通过。8 项覆盖网络收藏索引，11 项覆盖缩略图布局、键盘、页码、触摸、加载和导航。第一次补测时空列表未被测试查找器识别，补充等待布局及检查不占绘制空间的节点，并额外核验请求次数和总页数后通过。请求使用模拟响应，未向线上服务提交账号或收藏操作。
- 变更范围静态分析无错误。两条警告是多余的类型转换与检查，三条提示是控件参数顺序及条件语句风格。
- 另有原生控件独立测试。安装 Xcode 和 iOS 26 模拟器运行时后，在空闲的测试机上执行 `bash test/ios/probe.sh`。它在临时目录编译生产版 Glass.swift 的 UIKit 代码，用测试替身收集通道消息，未加载 Flutter 应用、网络或用户数据。该测试不会修改 Runner，也不打进 IPA。
- 仅修改测试时，工作流复用已有应用构建结果。需要重新打包可手动运行 Venera iOS Glass V3 工作流。

### 已核验的结果

- GitHub Actions 的发布任务成功。Flutter 3.41.4、Xcode 26.3、iPhoneOS 26.2 SDK，部署下限 14.0。归档包含 178 个条目，Runner、App、Flutter 均包含 ARM64。包标识 com.github.wgh136.venera，版本 1.6.3，与基线一致。已核验归档校验和、无分发描述文件、原生类和通道标识。
- 未签名 IPA 共 15,611,292 字节，SHA-256 为 `c1782fb84e6c101935fbe329dc5f25a2ef8ffe90fa99263e2ac5d826e604a97e`。
- [iPhone 17 模拟器独立测试](https://github.com/wyyxhump45-maker/venera/actions/runs/51915412728/job/160510053142)通过。iOS 26.5 上检查了四个系统标签、八个设置入口及一次选中回调、阅读滑块从 2 跳到 9、原生跳页框。输入框在窗口内，占 260 × 35 点。空值、0、32、非数字均禁止提交，1 和 31 允许提交。该次运行中独立模拟器任务成功，另一个 Flutter 测试任务的空列表断言已在上述后续运行中通过。
- 模拟器测试宿主仍使用旧版 UIWindow 初始化方式，产生弃用提示。模拟器未生成脚本预期位置的标准错误文件，无法通过该日志排除所有布局警告。几何及事件断言来自测试应用直接写出的结果，未做截图像素对比。此测试不覆盖整套 Flutter 合成、真实键盘输入、iOS 17 运行或网络登录。

## 修改文件

- `.github/workflows/ios-glass-v3.yml`
- `docs/IOS_GLASS_V3.md`
- `ios/Runner.xcodeproj/project.pbxproj`
- `ios/Runner/AppDelegate.swift`
- `ios/Runner/Glass.swift`
- `lib/components/appbar.dart`
- `lib/components/comic.dart`
- `lib/components/components.dart`
- `lib/components/ios_glass.dart`
- `lib/components/loading.dart`
- `lib/components/message.dart`
- `lib/components/navigation_bar.dart`
- `lib/components/pop_up_widget.dart`
- `lib/components/select.dart`
- `lib/main.dart`
- `lib/pages/auth_page.dart`
- `lib/pages/categories_page.dart`
- `lib/pages/category_comics_page.dart`
- `lib/pages/comic_details_page/chapters.dart`
- `lib/pages/comic_details_page/comic_page.dart`
- `lib/pages/comic_source_page.dart`
- `lib/pages/downloading_page.dart`
- `lib/pages/explore_page.dart`
- `lib/pages/favorites/network_favorites_page.dart`
- `lib/pages/home_page.dart`
- `lib/pages/ranking_page.dart`
- `lib/pages/reader/chapters.dart`
- `lib/pages/reader/scaffold.dart`
- `lib/pages/settings/about.dart`
- `lib/pages/settings/app.dart`
- `lib/pages/settings/appearance.dart`
- `lib/pages/settings/debug.dart`
- `lib/pages/settings/explore_settings.dart`
- `lib/pages/settings/local_favorites.dart`
- `lib/pages/settings/network.dart`
- `lib/pages/settings/reader.dart`
- `lib/pages/settings/setting_components.dart`
- `lib/pages/settings/settings_page.dart`
- `test/ios/Probe.swift`
- `test/ios/probe.sh`
- `test/ios_glass_test.dart`
