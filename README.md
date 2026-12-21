<div align="center">
  <img src="ios/Kotolia/Assets.xcassets/KotoliaLogo.imageset/KotoliaLogo.png" width="96" alt="Kotolia">
  <h1>Kotolia</h1>
  <p><strong>本地 AI 双语字幕与媒体管理，在内置浏览器里也能边看边译</strong></p>
  <p><strong>简体中文</strong> &nbsp;·&nbsp; <a href="README.en.md">English</a> &nbsp;·&nbsp; <a href="README.ja.md">日本語</a></p>
  <p>
    <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-167D55?logo=android&amp;logoColor=white">
    <img alt="iOS 16.4+" src="https://img.shields.io/badge/iOS-16.4%2B-24292F?logo=apple&amp;logoColor=white">
    <img alt="HarmonyOS 5.0+" src="https://img.shields.io/badge/HarmonyOS-5.0%2B-0A59A7?logo=huawei&amp;logoColor=white">
    <img alt="C++17" src="https://img.shields.io/badge/C%2B%2B-17-235A96?logo=cplusplus&amp;logoColor=white">
    <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/License-Apache_2.0-6B50B6"></a>
    <a href="https://github.com/QRICHQ/Kotolia/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/QRICHQ/Kotolia?style=flat&amp;logo=github&amp;label=Stars&amp;color=E6A419"></a>
    <a href="https://github.com/QRICHQ/Kotolia/releases"><img alt="GitHub Releases 附件累计下载次数" src="https://img.shields.io/github/downloads/QRICHQ/Kotolia/total?style=flat&amp;label=Downloads&amp;color=16866B"></a>
  </p>
  <p><a href="https://github.com/QRICHQ/Kotolia/releases/latest"><strong>下载 Android 版</strong></a> · Android 7.0+ · arm64-v8a</p>
  <p align="center">
    <a href="#offline">离线翻译</a> ·
    <a href="#browser">网页播放</a> ·
    <a href="#media">资源嗅探</a> ·
    <a href="#subtitles">字幕校对</a> ·
    <a href="#privacy">隐私</a> ·
    <a href="#project">项目结构</a> ·
    <a href="#build">构建</a> ·
    <a href="CHANGELOG.md">更新日志</a> ·
    <a href="CONTRIBUTING.md">参与贡献</a>
  </p>
</div>

想看一段没有中文字幕的访谈？把视频导入 **Kotolia**，手机就能一边听写，一边翻译。也可以直接在内置浏览器里看，遇到没有字幕的网页视频，点几下就能让字幕跟上来。 ( •̀ᴗ•́ )و

<table>
  <tr>
    <th width="33%">本地双语字幕</th>
    <th width="33%">网页原位播放</th>
    <th width="33%">单句重译</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="灯塔前的帆船，画面同时显示中英文，字幕列表高亮当前句"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="内置浏览器中的极光短片，播放器右上角有 CC 和更多菜单"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="单句菜单可编辑字幕、重新识别或翻译这一句"></a></td>
  </tr>
</table>

<sub>iPhone 17 模拟器实拍 · 使用自制风景短片、本地演示网页和预先编写的双语台词。点击图片可放大。</sub>

<a id="offline"></a>

## 📱 一部手机，离线也能翻译

在「设置 → 模型与服务」下载语音识别和翻译模型，再到「媒体库」点 **＋** 导入视频。用本地模式看私人录像、课堂录屏或下载好的节目，**即使开着飞行模式，也能生成双语字幕**。

- **有字幕，直接用。** 优先读取可用的内封文字字幕。开启自动翻译后，已标明是目标语言的字幕会跳过翻译。
- **没字幕，从正在看的地方开始。** 识别和翻译可以同时进行。拖到第 40 分钟，Kotolia 会先处理附近的对白，再回头补齐前面的部分。
- **两个人同时说话？** 可按需开启双人区分，尝试分离重叠片段。中途停止会保留已生成的字幕，下次可以接着做。

<a id="browser"></a>

## 🌐 在浏览器里，边看边译

在「探索」打开视频网页，点播放器的 **⋯ → 边看边生成**。开启「自动翻译外语字幕」后，新识别的对白会随播放翻译。切到全屏也留在原网页，不用先下载整部视频。

网页默认不自动生成字幕。有网站字幕时，**CC** 切换原文轨；没有字幕时，点 **CC** 也能启动生成。支持的直播同样可以使用，字幕会有处理延迟。网页播放需要联网，能否生成取决于站点是否提供可读取的音频。

<a id="media"></a>

## 🔎 资源嗅探，找出网页里的视频和字幕

网页里有正片、预告片和好几条字幕，怎么知道自己在看哪一个？先播放正片，再点浏览器底栏的**「网页视频」图标**。Kotolia 会从页面播放器、字幕轨和最近加载的资源里查找链接，合并重复项。

- **找视频**　优先看标有「当前」的条目，再对照清晰度、文件名或来源域名。可识别 MP4、WebM、MKV 和 HLS（`.m3u8`）等链接，支持的点播可以直接播放或下载。
- **给正在播放的视频加字幕**　点「导入字幕文件」选择 UTF-8 的 SRT、VTT 或 ASS 文件，也可以点「使用网站字幕」读取播放器提供的字幕。YouTube 可先展开文字稿。没有可读字幕时，点「从播放中的音频生成字幕」并保持正常速度播放。自动翻译沿用字幕设置。
- **保存网页视频**　优先用视频条目的「下载」或「完整下载视频」。没有可用直链时，可对允许保存的视频选择「边播边保存」。保持网页打开，点「停止并保存」将这段内容放进媒体库。仅保存播放过的部分，网页或系统不提供音视频轨时无法保存。
- **找字幕**　在「网页字幕」中查看语言、格式和文件名，复制 VTT、SRT、ASS 等字幕链接。同一页面的字幕可能属于其他视频，复制链接不会自动导入或翻译。链接可能含临时凭证，请勿公开分享。
- **没找到？**　有些网站在播放后才加载地址，先播放几秒再打开列表。需要登录、链接过期或只有浏览器内部的 `blob:` 地址时，独立播放和下载可能不可用。受保护的视频仅在原网页播放。

<details>
<summary>给特定网站添加识别规则</summary>

在「设置 → 浏览器 → 网页视频脚本」创建或导入[示例脚本](native/resources/web/example.js)。例如，网站把视频地址写在 `data-video-url` 属性里时，可用 `detectVideos(api)` 读取该属性，并保留 `api.defaults` 中的内置结果。字幕规则使用 `detectSubtitles(api)`。脚本只在匹配的 HTTPS 主机上运行，请只启用可信脚本。

</details>

<a id="subtitles"></a>

## 💬 有一句没听清？点它就好

在媒体库播放器中，点一句字幕就能回到那一刻。比如图里的 *Does it still light up?*，可以重听这句、对照上下文，或只重译这一句。对新译法不满意，还能撤销。

| 想做什么 | 怎么做 |
| --- | --- |
| 让译文接得上前一句 | 在翻译设置里调整参考前文、翻译风格和提示词。本地与云端翻译都可以使用。 |
| 比较两份字幕 | 在视频自带字幕与本机识别版本之间切换。重新生成会另存一版，保留之前的校对成果。 |
| 留下喜欢的台词 | 搜索、复制单句，或把校对好的字幕导出为 SRT、ASS。 |
| 继续追剧 | 按集数整理、换封面、接续播放。支持直连和部分 HLS 点播下载，也能边下边看。 |

界面支持简体中文、English 和日本語。界面语言、视频语言和翻译目标可分别设置。部分内封图片字幕可直接显示，暂不支持 OCR 或识别画面中的硬字幕。

<a id="privacy"></a>

## 🔒 哪些内容会离开手机？

**默认在本机翻译。** 只有选择云端翻译时，所选翻译服务才会收到待译字幕、参考前文、翻译指令和请求参数。Kotolia 不会为翻译上传视频、音频或声纹。

诊断日志由你手动导出，不会自动上传。反馈问题时，请先检查附件，并附上设备型号、系统版本和复现步骤。

<a id="project"></a>

## 🧭 项目结构

| 入口 | 主要职责 |
| --- | --- |
| [`android/…/kotolia/`](android/app/src/main/kotlin/com/siulyn/kotolia/) | Android 客户端使用 Kotlin。Compose 绘制界面，Media3 播放视频，WebView 承载网页。 |
| [`ios/Kotolia/`](ios/Kotolia/) | iOS 客户端使用 Swift。SwiftUI、AVPlayer 和 WKWebView 分别负责界面、播放和浏览。 |
| [`harmonyos/entry/src/main/ets/`](harmonyos/entry/src/main/ets/) | HarmonyOS 客户端使用 ArkTS。ArkUI 绘制界面，Web 组件承载网页，NAPI 桥接 C++ 核心。 |
| [`native/resources/web/`](native/resources/web/) | 双端共用的网页脚本。[`media.js`](native/resources/web/media.js) 发现资源，[`inline.js`](native/resources/web/inline.js) 在网页原位显示播放控件。 |
| [`native/src/`](native/src/) | C++17 共享核心。处理音频解码、模型推理、字幕版本、HLS 和数据库迁移。 |
| [`native/tests/`](native/tests/) | 核心回归、浏览器合成页面测试和三语资源检查。 |

以网页字幕为例，`media.js` 找到字幕轨后，由 [Android](android/app/src/main/kotlin/com/siulyn/kotolia/browser/WebVideoDialog.kt) 和 [iOS](ios/Kotolia/Browser/BrowserVideos.swift) 各自展示资源列表。选择从音频生成字幕时，客户端把可读取的音频交给共享核心处理。模型按需下载，版本和校验值见[模型清单](native/resources/MODELS_MANIFEST.json)。

<a id="build"></a>

## 🛠️ 从源码构建

在 macOS 上准备 Python 3、CMake 3.22+、Make、Bash、curl、shasum 和 Xcode 命令行工具。首次构建会联网下载[原生依赖](native/scripts/deps.py)和 [FFmpeg 源码](native/scripts/ffmpeg.lock)。

| 目标 | 额外依赖 | 在仓库根目录执行 |
| --- | --- | --- |
| Android 调试 APK（arm64） | JDK 21、SDK 36、NDK 28.2.13676358，设置 `ANDROID_HOME` | `make android` |
| Android 多架构 APK 与 Lint | 同上 | `make android-all` |
| iOS 模拟器 | Apple Silicon、Xcode、XcodeGen | `make ios-simulator` |
| iOS 真机架构验证（未签名） | Xcode、XcodeGen | `make ios-device` |
| HarmonyOS HAP | DevEco Studio 5.0+、HarmonyOS SDK 12 | `devecocli build --build-mode release` |

HarmonyOS 的 `entry/libs` 原生库不随仓库分发。首次构建前执行 `native/scripts/build-ohos.sh`，生成 `libkotolia_core.so`、`libonnxruntime.so` 和 `libsherpa-onnx-c-api.so`。上架流程见 [`harmonyos/RELEASE.md`](harmonyos/RELEASE.md)。

从 v0.1.1 起，[发布页](https://github.com/QRICHQ/Kotolia/releases) 提供 Android APK 和未签名的 iOS IPA。IPA 需自行签名后才能安装。在「设置 → 关于 Kotolia → 检查更新」手动查询 GitHub，发现新版后可打开发布页。只提示正式版，不自动下载更新。

Android 调试包位于 `android/app/build/outputs/apk/debug/app-debug.apk`。常规调试版与发布版使用相同应用标识，覆盖安装前请核对签名并备份数据。

<details>
<summary>在自己的 iPhone 上运行</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

在 Xcode 中选择 Kotolia 目标，在 Signing & Capabilities 开启自动签名，选择自己的 Team，并设置唯一的 Bundle Identifier。连接 iPhone，按系统提示开启开发者模式，选择设备后按 ⌘R。重新生成工程会覆盖本地签名设置。

</details>

## 🧪 测试与反馈

[贡献指南](CONTRIBUTING.md)介绍了如何报告问题、准备测试环境和提交改动。

- 浏览器测试需要 Node.js 22。首次运行前执行 `npm ci --ignore-scripts` 和 `npm run install-browser`。
- `make check` 检查格式、多语言资源和浏览器行为。`make test` 还会运行主机核心测试，需要支持 libx264 和 libopus 的 `ffmpeg`。
- `make test-android` 和 `make test-ios` 分别在已启动的 arm64 模拟器上运行核心测试。
- `python3 native/tests/localization.py` 检查三种语言的资源。

## 📄 许可与品牌

Kotolia 自有源码和文档采用 [Apache License 2.0](LICENSE)。再分发时请保留适用的[署名声明](NOTICE)。个人编译和内部测试可以保留原名称及图标。公开分发自己的版本时，请使用自己的品牌或提前取得书面许可，详见[品牌使用声明](TRADEMARKS.md)。[第三方依赖](native/licenses/README.md)与[模型权重](native/resources/MODELS_MANIFEST.json)各有其许可条款。

## ⭐ Star 趋势

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="Kotolia 的 GitHub Star 数量随时间的变化" width="800">
    </picture>
  </a>
</p>
