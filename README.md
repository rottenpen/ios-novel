# 半页・极简小说阅读器

<img src="App/Yuedu/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="半页 App 图标">

**把阅读，留给文字。**

半页是一个使用 SwiftUI 构建的 iOS 小说阅读器，采用浅青渐变、墨青强调色和轻盈的玻璃界面。支持 JSON 书源导入、多书源搜索、书架管理、翻页与上下滚动阅读、离线缓存和本地阅读统计。

<img src="docs/images/halfpage-header.png" width="100%" alt="半页产品展示：浅青玻璃界面、书架和夜间阅读页">

> 工程名称与 Scheme 仍为 `Yuedu`，Bundle ID 为 `com.yuedu.reader`；它们与对外名称「半页・极简小说阅读器」相互独立。

## 三步，开始阅读

### 1. 导入并启用书源

打开底部 **书源** 页，进入右上角菜单：

- **导入书源**：填写书源订阅地址，或切换到「粘贴内容」输入 JSON。
- **从文件导入**：选择包含书源规则的 JSON／文本文件。
- 导入后确认所需书源已启用。搜索结果由已启用书源及其对应网站决定。

这里导入的是**书源规则**，不是小说正文；当前版本尚未提供本地 TXT 小说导入入口。只使用你信任且有权访问的书源和内容。

### 2. 搜索书籍，加入书架

打开底部 **搜索** 页，输入关键词；选择结果进入书籍详情，待目录加载后点击 **加入书架**。也可以从 **发现** 页的书单点选书籍，跳转到搜索页查找。

### 3. 打开书籍，开始阅读

在详情页点击 **开始阅读**，已有进度时可 **继续阅读**。书架中点击书籍可进入详情并续看。

- **翻页模式**：轻点左侧上一页、右侧下一页；也支持左右滑动翻页。
- **阅读菜单**：轻点正文中间区域，调出目录、书签、换源、排版设置等操作。
- **上下滚动**：在阅读设置中切换阅读模式。
- **离线阅读**：在书籍详情页点击整本下载操作，或从书架长按菜单下载；已缓存的章节可离线阅读。
- **默认设置**：从书架右上角菜单进入「设置」，调整默认排版、自动续看与缓存管理。

<img src="docs/images/halfpage-quick-start.jpg" width="100%" alt="半页上手说明：导入并启用书源、搜索加入书架、打开阅读；轻点翻页和调出设置">

## 实际界面

<p>
  <img src="docs/images/iphone-bookshelf.jpg" width="300" alt="半页书架：阅读统计、书籍进度、书架与底部导航">
  <img src="docs/images/iphone-reader.jpg" width="300" alt="半页夜间阅读：章节标题、正文与页脚进度">
</p>

以上两张为 App 在 iPhone 模拟器中采集的实际界面截图，使用演示书籍与统计数据，并非真机摄影。顶部及上手展示图基于这些截图制作，含生成式手机展示与视觉合成；实际界面以原始截图和运行中的 App 为准。

## 阅读体验

- **两种阅读模式**：横向逐页阅读与上下滚动阅读，支持跨章切换；阅读进度保存到章内文字位置。
- **自动续看**：冷启动恢复上次在读的书，依赖本地目录缓存，无需等待网络；可在设置页关闭。
- **自定义排版**：主题、字体、字号、行距、边距、亮度调节与常亮设置；调整排版或旋转屏幕后继续定位原文。
- **书签与复制**：长按正文可复制本页、添加本页书签、复制章节标题或书名；支持辅助功能朗读与翻页。
- **正文图片**：支持正文图片加载与显示；图片是否可用取决于书源提供的地址和网络状态。
- **离线缓存**：自动缓存已读正文、预加载相邻章节；已缓存内容在离线或书源缺失时仍可阅读。
- **整本下载**可从书籍详情、阅读菜单或书架长按菜单发起，默认同时下载 4 章。停止后再点下载，会跳过已缓存的章节。阅读页可查看进度，详情页菜单支持从当前章往后下载和重试失败章节。正文缺页、为空或写入失败时会标为失败。
- **页脚与进度**：显示章节位置、当前时间和章内页码；章末可进入下一章，章首可返回上一章末页。
- **本地阅读统计**：书架展示今日时长与章节数、连续阅读天数、累计时长与章节数，统计保存在设备本地，不是第三方分析 SDK。
- **发现与换源**：发现页提供精选书单；阅读菜单可在其他已启用书源中查找同名书，预览对应章节后切换。优先按标题匹配章节，切换后从章首继续。
- **书架与设置**：网格／列表切换、筛选、阅读进度、更新提示与长按管理；设置页集中管理默认排版、自动续看与缓存占用。

## 书源与能力边界

应用不提供小说内容服务，书源是描述第三方网站搜索、目录和正文抓取方式的规则。书源来源与许可见 [第三方声明](THIRD_PARTY_NOTICES.md)。首次使用请自行导入并启用书源；导入面板也提供随包书源样本作为尝试入口，其可用性仍取决于第三方网站当前状态。

支持常用的 Legado 3.0 书源字段和规则子集，包括 CSS／JSoup 风格选择器、常用 XPath／JSONPath、正则、JavaScript、变量传递和分页抓取，不保证兼容所有社区书源。

- 依赖浏览器执行、验证码、字体解码、压缩包、本地脚本文件或远程脚本导入等能力的书源尚不支持。
- 搜索、目录、正文及图片的可用性取决于书源规则、网络与对应网站；可使用书源调试界面检查结果。
- 当前没有自建账号或跨设备云同步，书架、阅读进度、书签、统计和缓存保存在设备本地。
- 当前尚未提供本地 TXT 小说导入入口。
- 仅使用你有权访问、下载和阅读的内容；请勿在公开反馈中提交密码、Cookie、私人订阅地址或其他敏感信息。

## 构建

需要 macOS、Xcode 16 或更新版本、Swift 6 工具链和 Python 3；应用最低支持 iOS 17。已在 Xcode 26.6 工具链下验证构建。SwiftSoup 源码随仓库提供，无需额外下载包依赖。

```bash
python3 generate_project.py
open Yuedu.xcodeproj
```

在 Xcode 中选择 `Yuedu` Scheme 和模拟器运行。也可使用命令行：

```bash
xcodebuild -project Yuedu.xcodeproj -scheme Yuedu \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build build
```

真机需要自己的 Apple 开发团队、用于个人构建的 Bundle ID，并在设备上开启开发者模式。可在 Xcode 的 Signing & Capabilities 配置，或传入构建参数：

```bash
xcodebuild -project Yuedu.xcodeproj -scheme Yuedu \
  -destination 'platform=iOS,id=<设备UDID>' \
  -derivedDataPath build -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=<你的TeamID> \
  PRODUCT_BUNDLE_IDENTIFIER=<你的唯一BundleID> build
```

工程生成器也支持 `YUEDU_DEV_TEAM`、`YUEDU_BUNDLE_ID` 环境变量。公开工程默认不绑定个人团队；提交前使用无这些变量的环境重新生成。已有安装请沿用原 Bundle ID，以保留应用数据。

## 开发与验证

```bash
swift test --package-path ReaderCore
swift run --package-path ReaderCore LiveCheck 剑来 10
```

单元与集成测试覆盖规则解析、结构化脚本输入、本地 HTTP 重定向与 Cookie、搜索取消、文字分页、进度持久化、书签、图片分页、下载与翻页手势等。`LiveCheck` 会请求书源网站，结果取决于网络和站点状态。应用可用 `-selfcheck <关键词>` 启动参数打开抓取自检界面。

```text
App/Yuedu/                 SwiftUI 应用与资源
ReaderCore/Sources/        解析、网络、存储和分页核心
ReaderCore/Tests/          自动化测试与书源样本
Vendor/SwiftSoup/          HTML 解析依赖源码
docs/images/              产品展示素材与实际界面截图
Yuedu.xcodeproj/           可直接打开的 Xcode 工程
generate_project.py       可复现的工程生成器
```

功能要求见 [SPEC](SPEC.md)，验证记录和能力边界见 [代码审查](CODE_REVIEW.md)，数据处理方式见 [隐私说明](PRIVACY.md)。

## 反馈与许可

问题与建议请提交至 [GitHub Issues](https://github.com/rottenpen/ios-novel/issues)。

本项目按 [GNU GPL v3](LICENSE) 分发。相关代码、依赖与数据来源见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，其中 SwiftSoup 保留 MIT 许可证。书源规则与其引用的第三方内容不因本项目开源而自动获得授权。
