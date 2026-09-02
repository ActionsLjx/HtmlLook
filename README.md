# HTML 快看（HtmlReview）

一款 iOS 本地 HTML 站点预览工具。从手机「文件」中导入完整的网页目录（HTML + 分离的 CSS/JS/图片等资源），无需搭建服务器，即可离线预览真实渲染效果。

适合场景：前端开发者在手机上验收静态页面、查看下载的网页模板、离线浏览文档站点（如 JSDoc、MkDocs 输出目录）等。

## 功能特性

### 导入

- **文件夹导入**：通过系统文件选择器直接选取整个站点目录，支持多级子目录结构
- **ZIP 导入**：直接选择 zip 压缩包，自动解压
  - 内置轻量解压器，基于系统 Compression 框架，**零第三方依赖**
  - 支持 stored / deflate 两种压缩方式
  - 正确处理 UTF-8 与 GBK 编码的文件名（兼容 Windows 打包的中文压缩包）
  - 内置 zip-slip 防护，拒绝越界路径
  - 自动识别压缩包外层的单一包裹目录

### 预览

- 基于 **WKWebView** 全屏渲染，通过 `loadFileURL(allowingReadAccessTo:)` 授权站点根目录，`css/style.css`、`js/app.js`、图片等相对路径资源均可正常加载
- **入口自动识别**：优先根目录 `index.html` / `index.htm`（大小写不敏感）
- 目录中没有 index 且存在多个 HTML 时，弹出候选列表供手动选择入口页
- 预览页支持关闭返回首页
- **导航栏刷新按钮**：`reloadFromOrigin()` 绕过缓存从磁盘重载，配合书签持久化，修改源文件后无需退出预览即可看到最新效果（对沙盒拷贝的 ZIP 站点，刷新用于重置页面状态）

### 历史记录

- 导入成功的站点自动持久化，重启 App 后从首页「历史记录」一键重开
- **文件夹导入以 security-scoped bookmark 持久化原始目录**，历史记录始终读取源目录的最新内容，修改文件后重开（或点预览页刷新按钮）即可看到最新效果
- ZIP 导入没有稳定的源目录，解压后的内容仍保存在 App 沙盒中
- 每条记录显示站点名称与导入时间
- 左滑删除记录；ZIP 记录的站点文件一并清理，书签记录仅移除条目（不影响原始文件）
- 同名站点重复导入自动替换旧记录；最多保留 20 条，超出自动清理最旧记录
- 文件已失效的记录在启动时自动隐藏，打开失败时提示并移除

### 界面

- 深藏蓝渐变背景（取自 App 图标配色 `#21255A → #171F42`）
- 全局主题色为品牌蓝青 `#3FA9F2`，与图标代码符号渐变一致

## 使用方法

1. 打开 App，点击「导入文件夹」或「导入 ZIP 压缩包」
2. 在系统文件选择器中选择站点目录或压缩包
3. 自动进入全屏预览；若有多个候选 HTML，先选择入口页
4. 修改源文件后，点预览页右上角刷新按钮即可看到最新效果
5. 之后可从首页「历史记录」直接打开已导入的站点

## 技术架构

| 模块 | 文件 | 职责 |
| --- | --- | --- |
| 首页 | `HtmlReview/ContentView.swift` | 导入按钮（各挂一个 `fileImporter`）、历史记录列表、入口选择弹层、错误提示 |
| 导入与持久化 | `HtmlReview/SiteImporter.swift` | security-scoped 书签持久化、沙盒拷贝（ZIP）、入口检测、历史记录的读写与清理 |
| ZIP 解压 | `HtmlReview/WebArchive.swift` | 解析 ZIP local file header，Compression 框架解压 deflate，文件名编码处理，防 zip-slip |
| 网页预览 | `HtmlReview/WebPreviewView.swift` | `UIViewRepresentable` 包装 WKWebView，含刷新重载 |

### 关键实现

- **安全作用域与书签**：文件选择器返回 security-scoped URL。文件夹导入时创建 `bookmarkData`（security-scoped bookmark）持久化到历史记录，之后通过解析书签 + `startAccessingSecurityScopedResource()` 直接读取原始目录；作用域在预览期间保持持有，关闭预览时配对释放，避免内核资源泄漏
- **WKWebView 读取授权**：`loadFileURL(allowingReadAccessTo:)` 在 App 持有安全作用域的前提下向 WebContent 进程授权站点根目录，因此原始目录中的相对路径资源可正常加载
- **持久化布局**：ZIP 导入的站点文件存于 `Application Support/SiteHistory/<UUID>/site/`；所有记录的元信息（名称、入口相对路径、导入时间、可选的书签数据）存于 `manifest.json`，启动时校验并恢复
- **工程结构**：使用 Xcode 16 的文件夹同步（`PBXFileSystemSynchronizedRootGroup`），新增源码文件自动加入 target
- App 显示名「HTML 快看」通过 `INFOPLIST_KEY_CFBundleDisplayName` 配置

## 环境要求

- Xcode 26+
- iOS 26.2+
- Swift 5.0 / SwiftUI

## 构建运行

```bash
xcodebuild -project HtmlReview.xcodeproj -scheme HtmlReview \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

或直接用 Xcode 打开 `HtmlReview.xcodeproj`，选择模拟器运行。
