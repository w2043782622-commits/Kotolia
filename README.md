<div align="center">
  <h1>Kotolia</h1>
  <img src="assets/readme/hero-zh.png" width="100%" alt="Kotolia 看板娘趴在播放按钮上眨眼，旁边是媒体库和双语播放界面，下方是一条字幕时间轴">
  <p><strong>在手机上给没有字幕的视频配上双语字幕</strong></p>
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
  <p>
    <a href="#start">快速开始</a> ·
    <a href="#offline">离线字幕</a> ·
    <a href="#browser">边看边译</a> ·
    <a href="#library">NAS 与媒体库</a> ·
    <a href="#models">模型</a> ·
    <a href="#privacy">隐私</a> ·
    <a href="#limits">已知限制</a> ·
    <a href="#build">构建</a> ·
    <a href="CHANGELOG.md">更新日志</a>
  </p>
</div>

```srt
1
00:00:01,000 --> 00:00:04,000
Does it still light up?
它现在还会亮吗？
```

没有字幕？交给 **Kotolia** 吧。 ( •̀ᴗ•́ )و

这是一个住在 Android 和 iOS 里的视频播放器。它在手机里听写对白、翻译，再把双语字幕叠到画面上。模型下载好以后，本地视频**开着飞行模式也能生成字幕**。

视频可以来自手机、NAS 和媒体服务器，也可以是内置浏览器里正在播放的网页。

<table>
  <tr>
    <th width="25%">打开就想看</th>
    <th width="25%">双语字幕</th>
    <th width="25%">在网页里播放</th>
    <th width="25%">逐句校对</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/library.png"><img src="assets/screenshots/library.png" width="100%" alt="媒体库首页，大幅封面上叠着上次看到的双语台词"></a></td>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="灯塔前的帆船，画面同时显示中英文，字幕列表高亮当前句"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="内置浏览器中的极光短片，播放器右上角有 CC 和更多菜单"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="单句菜单可编辑字幕、重新识别或翻译这一句"></a></td>
  </tr>
</table>

<sub>iPhone 18 Pro 模拟器实拍，使用自制短片、本地演示网页和预先编写的台词。点击可放大。</sub>

<a id="start"></a>

## 👋 初次见面，三步开工

> 「先把模型搬进来，之后断网也能干活。」

1. **安装。** Android 7.0 及以上的 arm64 手机，从[发布页](https://github.com/QRICHQ/Kotolia/releases/latest)下载 APK。iOS 16.4 及以上可用同页的未签名 IPA，需自行签名，也可以[从源码构建](#build)。
2. **下载模型。** 打开「设置 → 模型与服务」，下载推荐套件，约 1.5 GB，建议使用 Wi-Fi。
3. **打开视频。** 在「媒体库」点 **＋** 导入，播放时点字幕按钮生成字幕。

语音可设为自动识别、日语或英语，译文可选简体中文、繁体中文、英语和日语。界面有简体中文、English 和日本語，与字幕语言分开设置。

<a id="offline"></a>

## 🎧 技能一：离线听写与翻译

> 「飞行模式？没问题，我就住在手机里。」

- **从你正在看的地方开始。** 拖到第 40 分钟，附近的对白会先识别、先翻译，前面的部分随后补齐。
- **已有字幕就直接用。** 优先读取视频内封的文字字幕，标明是目标语言的字幕不会重复翻译。
- **可以随时停下。** 已生成的句子会保留，下次接着做。
- **两人同时说话时尝试拆开。** 在「设置 → 字幕与翻译」开启「分开重叠人声」，尽量拆成两条字幕，分不清时保留一条。

### ✏️ 听错了？单句重来

点一句字幕，画面就回到那一刻。没听清可以只重新识别这一句，译得不好可以附上要求重译，不满意还能撤销。

重新生成会另存为新版本，之前的校对不会丢。翻译风格、参考前文的句数和提示词都能调整。改好的字幕可导出为 SRT 或 ASS。

<a id="browser"></a>

## 🌐 技能二：网页视频边看边译

<img src="assets/screenshots/home.png" width="190" align="right" alt="浏览器起始页，看板娘趴在搜索框上">

> 「网页也归我管，不用先下载整部视频。」

用内置浏览器打开视频网页，点播放器上的字幕按钮。网站有字幕时显示网站字幕，没有字幕时根据声音生成。也可以从 **⋯ → 边看边生成** 开始。整个过程留在原网页，不用先下载整部视频，全屏时也一样。

网页播放器支持手势，左侧上下滑调亮度，右侧调音量，横向滑动定位，长按临时加速。

<a id="media"></a>

### 🔍 揪出藏在网页里的视频

先播放正片，再点底栏的「网页视频」。Kotolia 会汇总播放器、字幕轨和最近加载的资源，标出当前视频，合并重复链接。

- 识别 MP4、WebM、MKV 和 HLS（`.m3u8`）等链接，支持的点播可选清晰度、用 Kotolia 播放或下载。
- 在「全部资源」里查看网页字幕的语言和格式，并复制链接。链接可能含临时凭证，请勿公开。
- 列表为空时，先播放几秒再打开。

<details>
<summary>给特定网站添加识别规则</summary>

在「设置 → 浏览器 → 网页视频脚本」新建或导入[示例脚本](native/resources/web/example.js)。`detectVideos(api)` 返回视频，`detectSubtitles(api)` 返回字幕，保留 `api.defaults` 可沿用内置结果。脚本只在域名完全匹配的 HTTPS 网页运行，能访问该网页的登录内容，请只启用自己审查过的脚本。

</details>

<a id="library"></a>

## 🗄️ 技能三：直连 NAS 和媒体服务器

> 「只看不动，服务器上的文件一个字节都不改。」

从 v0.1.5 起，可在「媒体库 → ＋ → 连接服务器」直接浏览、搜索、播放和下载远程视频。连接是只读的，不会改动服务器上的文件。

| 类型 | 支持 |
| --- | --- |
| 媒体服务器 | Jellyfin、Emby、Plex（使用访问令牌）、DLNA / UPnP |
| 文件共享 | SMB 2/3、WebDAV、SFTP（首次连接需核对主机指纹）、NFSv3 |

视频可以按剧集整理、更换封面、收藏和接续播放。下载任务自动排队，优先保证正在播放的视频，直链和部分 HLS 点播可以边下边看。

<a id="models"></a>

## 🎒 装备栏：本地模型

> 「按需领取，每一件都验过指纹。」

全部按需下载，并按[模型清单](native/resources/MODELS_MANIFEST.json)中的 SHA-256 校验。

| 用途 | 模型 | 下载大小 |
| --- | --- | --- |
| 切分语音 | Silero VAD | 不到 1 MB |
| 语音识别 | SenseVoice Small INT8 | 163 MB |
| 翻译（默认） | Tencent Hy-MT3 1.8B Q4 | 1.35 GB |
| 翻译（可选） | Qwen3.5 0.8B / 2B / 4B Q4 | 0.53 / 1.28 / 2.74 GB |
| 分开重叠人声（可选） | pyannote 3.0、CAM++、Conv-TasNet | 共约 55 MB |

不想下载翻译模型，可以改用云端翻译。内置 DeepSeek Flash 预设，也支持其他兼容 OpenAI 接口的服务，需填写自己的 API 密钥。语音识别始终在本机完成。

<a id="privacy"></a>

## 🤫 保密协议

> 「你看了什么，我不会往外说。」

**默认的识别和翻译都在本机运行。** 启用云端翻译后，所选服务会收到字幕原文、参考前文、翻译要求和请求参数，不会收到视频、音频或声纹。API 密钥由系统的钥匙串（iOS）或 Keystore（Android）保护。

诊断日志只能由你手动导出，不会自动上传。

<a id="limits"></a>

## 🙈 我也有做不到的事

> 「听错的时候，请温柔一点。」

- 识别和翻译都会出错，重要内容请对照原声。
- 网页能否生成字幕，取决于站点是否提供可读取的音频。直播字幕有处理延迟。
- 受保护的视频只能在原网页播放。需要登录、链接过期或只有 `blob:` 地址时，可能无法单独播放或下载。
- 部分内封图片字幕可以显示，但不支持 OCR，也不能识别画面里的硬字幕。

<a id="project"></a>

## 🔧 拆开看看：工作原理

两个客户端各用原生技术实现，共用一个 C++17 核心。

<p align="center"><img src="assets/readme/how-zh.png" width="100%" alt="手绘架构图：手机、NAS 和网页里的视频进入 C++17 共享核心，依次解码、切出人声、听写和翻译，存入字幕版本库，再送到 iOS、Android 播放器或导出文件。云端翻译可选，只发送文字"></p>

| 目录 | 内容 |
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

在 macOS 上准备 Python 3、Go 1.26.4+、CMake 3.22+ 和 Xcode 命令行工具。首次构建会联网下载[原生依赖](native/scripts/deps.py)和 [FFmpeg 源码](native/scripts/ffmpeg.lock)。

| 目标 | 额外依赖 | 命令 |
| --- | --- | --- |
| Android 调试 APK（arm64） | JDK 21、SDK 36、NDK 28.2.13676358，设置 `ANDROID_HOME` | `make android` |
| Android 多架构 APK 与 Lint | 同上 | `make android-all` |
| iOS 模拟器 | Apple Silicon、Xcode、XcodeGen | `make ios-simulator` |
| iOS 真机架构验证（未签名） | Xcode、XcodeGen | `make ios-device` |
| HarmonyOS HAP | DevEco Studio 5.0+、HarmonyOS SDK 12 | `devecocli build --build-mode release` |

HarmonyOS 的 `entry/libs` 原生库不随仓库分发。首次构建前执行 `native/scripts/build-ohos.sh`，生成 `libkotolia_core.so`、`libonnxruntime.so` 和 `libsherpa-onnx-c-api.so`。上架流程见 [`harmonyos/RELEASE.md`](harmonyos/RELEASE.md)。

APK 输出到 `android/app/build/outputs/apk/debug/app-debug.apk`。调试版与发布版的应用标识相同但签名不同，不能互相覆盖安装。卸载会删除应用数据，请先备份。

<details>
<summary>在自己的 iPhone 上运行</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

在 Xcode 中选择 Kotolia 目标，在 Signing & Capabilities 开启自动签名，选择自己的 Team，并设置唯一的 Bundle Identifier。连接 iPhone，按提示开启开发者模式，再按 ⌘R。重新生成工程会覆盖本地签名设置。

</details>

## 🤝 参与贡献

欢迎报告问题、改进翻译或提交代码，请先看[贡献指南](CONTRIBUTING.md)。提交前运行轻量检查，需要 Node.js 22。

```sh
npm ci --ignore-scripts
npm run install-browser
make check
```

`make test` 会额外运行共享核心测试，需要支持 libx264 和 libopus 的 `ffmpeg`。

## 📄 许可

源码和文档采用 [Apache License 2.0](LICENSE)，再分发时请保留[署名声明](NOTICE)。[第三方依赖](native/licenses/README.md)与[模型权重](native/resources/MODELS_MANIFEST.json)各有其许可条款。
| [`native/remote/`](native/remote/) | Go 编写的只读 NAS 与媒体服务器适配器 |

Kotolia 的名称、标志和图标不在 Apache 2.0 授权内。个人编译和内部测试可以保留，公开分发自己的版本请换用自己的品牌，详见[品牌使用声明](TRADEMARKS.md)。

## ⭐ Star 趋势

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="Kotolia 的 GitHub Star 数量随时间的变化" width="800">
    </picture>
  </a>
</p>
