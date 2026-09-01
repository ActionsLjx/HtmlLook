# HTML 快看（HtmlReview）

一款 iOS 本地 HTML 站点预览工具：从手机文件里导入完整的网页目录（HTML + 分离的 CSS/JS/图片），无需服务器即可离线预览渲染效果。

## 功能

- **文件夹导入**：通过系统文件选择器直接选择整个站点目录
- **ZIP 导入**：支持 zip 压缩包，自动解压（内置轻量解压器，零第三方依赖）
- **入口自动识别**：优先根目录 `index.html` / `index.htm`；找不到时列出目录内所有 HTML 供手动选择
- **完整渲染**：基于 WKWebView，相对路径引用的 CSS/JS/图片都能正常加载
- **历史记录**：导入过的站点自动保存在首页历史列表，点击快速重开，左滑删除（最多保留 20 条）

## 使用方法

1. 打开 App，点击「导入文件夹」或「导入 ZIP 压缩包」
2. 在系统文件选择器中选择站点目录或压缩包
3. 自动进入全屏预览；目录中没有 `index.html` 且存在多个 HTML 时，会提示选择入口页
4. 之后可从首页「历史记录」直接打开已导入的站点

## 技术要点

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| 首页/导入入口 | `HtmlReview/ContentView.swift` | 两个 `fileImporter` 按钮、历史记录列表、入口选择弹层 |
| 导入与持久化 | `HtmlReview/SiteImporter.swift` | 安全作用域访问、沙盒拷贝、入口检测、历史存储（Application Support + manifest.json） |
| ZIP 解压 | `HtmlReview/WebArchive.swift` | 基于系统 Compression 框架的轻量解压（stored/deflate，UTF-8/GBK 文件名，防 zip-slip） |
| 网页预览 | `HtmlReview/WebPreviewView.swift` | `UIViewRepresentable` 包装 WKWebView，`loadFileURL(allowingReadAccessTo:)` 授权站点根目录 |

关键实现说明：

- 选中的文件/文件夹是 security-scoped URL，先复制到 App 沙盒再交给 WKWebView，保证 WebContent 进程可读
- 历史站点文件存于 `Application Support/SiteHistory/<UUID>/`，元信息存 `manifest.json`，重启自动恢复
- 同名站点重复导入会替换旧记录

## 环境要求

- Xcode 26+
- iOS 26.2+
- Swift 5.0，SwiftUI

## 构建运行

```bash
xcodebuild -project HtmlReview.xcodeproj -scheme HtmlReview \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

或直接用 Xcode 打开 `HtmlReview.xcodeproj` 运行。
