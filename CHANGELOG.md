# Kotolia 更新日志

## [Unreleased]

## [0.1.3-beta.2] - 2026-12-21

### 媒体库与播放器

- 在媒体库顶部左右滑动切换视频封面。列表支持筛选，也可按最近添加、最近播放或标题排序。
- 从封面进入播放时增加过渡动画。网页和媒体库播放器统一了字幕入口、进度拖动和全屏方向设置。
- 没有字幕的视频可直接全屏播放，需要字幕时点 CC 生成或导入。

### 网页视频

- 在「网页视频」中查看当前视频、选择可用画质，或展开全部资源，选择播放或下载。
- 改进 HLS 视频的起播和拖动定位。可选画质和下载方式取决于网站提供的资源。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 下载签名版 `Kotolia-v0.1.3-beta.2-arm64-v8a.apk`，构建号为 7。
- **iOS / iPadOS 16.4+** 本页提供的 `Kotolia-v0.1.3-beta.2-unsigned.ipa` 需自行签名。系统版本号为 0.1.3，构建号为 7。

**English** — Swipe through video covers, filter and sort your library, and tap CC to create or import subtitles. Web and library players now share playback controls. Choose video quality where the site offers it. The Android APK is signed. Sign the iOS IPA before installing.

**日本語** — 動画のカバーをスワイプして切り替え、ライブラリの絞り込みや並べ替えができます。字幕の生成と読み込みは CC から行えます。ウェブとライブラリの再生操作を統一し、対応サイトでは画質も選べるようになりました。Android 版 APK は署名済みです。iOS 版 IPA はインストール前に署名してください。

## [0.1.3-beta.1] - 2026-12-19

### 网页字幕与保存

- 播放视频后，打开浏览器底栏的「网页视频」，可导入 SRT、VTT 或 ASS 文件，读取网站字幕，或从播放中的音频生成字幕。翻译沿用字幕设置。
- 优先使用「下载」或「完整下载视频」。无法直接下载时，可对允许保存的视频选「边播边保存」，保持网页打开，点「停止并保存」将播放过的部分加入媒体库。
- YouTube 等网站的完整下载和字幕读取取决于页面提供的资源。可先展开文字稿再试。受保护视频不支持录制。

### 播放器改进

- 更早检测网页播放器，减少隐藏视频干扰。改进全屏退出后的画面缩放和网页布局恢复。
- 网页和本地播放器共用「跟随视频」或「跟随系统」偏好，手动横屏和竖屏只对本次全屏生效。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 下载签名版 `Kotolia-v0.1.3-beta.1-arm64-v8a.apk`。测试版构建号高于 0.1.2，回退前请备份数据。
- **iOS / iPadOS 16.4+** 构建完成后会追加 `Kotolia-v0.1.3-beta.1-unsigned.ipa` 和校验文件。安装前需自行签名。

**English** — This beta adds subtitle import, website captions and transcription from playing audio. Where supported, save the portion you watch. Full downloads and caption availability vary by site. The Android APK is signed. Sign the iOS IPA before installing.

**日本語** — このベータ版では字幕ファイルの読み込み、サイトの字幕の取得、再生中の音声からの字幕生成に対応しました。対応サイトでは再生した部分を保存できます。動画全体のダウンロードや字幕の取得はサイトによって異なります。Android 版 APK は署名済みです。iOS 版 IPA はインストール前に署名してください。

## [0.1.2] - 2026-12-17

### 播放与字幕

- 在线播放、字幕识别和下载可复用已缓存的视频数据。网络较慢时优先响应播放和拖动进度，下载完成后可接续已有字幕进度。
- 支持为兼容的未加密 HLS 直播滚动缓存分片。网页直播点 CC 后，可切到 Kotolia 播放并生成字幕，或留在网页保留聊天和弹幕。切换播放器时可能重新加载少量分片，留在网页识别可能额外消耗流量。
- 网页和媒体库共用一条进度条，用不同明暗标出字幕、缓存或下载以及两者重合的区间。网页长按加速时只显示小型倍速提示，松手即恢复。

### 浏览器

- 网页菜单可直接进入探索首页、媒体库和设置。第一页从左侧边缘右滑可退出网页，标签会保留。
- 改进网页全屏显示。开启广告过滤后会拦截已知广告域名、隐藏可识别的广告浮层，并在跳过按钮可用时自动点击。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 下载签名版 `Kotolia-v0.1.2-arm64-v8a.apk`，可覆盖安装上一正式版。
- **iOS / iPadOS 16.4+** 构建完成后，`Kotolia-v0.1.2-unsigned.ipa` 和对应的 `.sha256` 文件会追加到本页。安装前需自行签名。

**English** — Playback, captions and downloads can share cached video data. Switch compatible HLS live streams to Kotolia to reuse segments for speech recognition. The browser menu now opens Explore, Library and Settings directly. The Android APK is signed. Sign the iOS IPA before installing.

**日本語** — 再生、字幕生成、ダウンロードで動画のキャッシュを共有できます。対応する HLS ライブ配信は Kotolia で再生すると、音声認識にも同じデータを利用できます。ブラウザのメニューから探索、ライブラリ、設定に直接移動できます。Android 版 APK は署名済みです。iOS 版 IPA はインストール前に署名してください。

## [0.1.1] - 2026-12-16

### 关于 Kotolia 与版本检查

- 在「设置 → 关于 Kotolia」查看当前版本、访问 GitHub 项目主页或手动检查更新。
- 只提示适用于当前平台的正式版。启动时不检查，发现新版后可前往 GitHub 查看发布说明，不会自动下载或安装。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 请下载 `Kotolia-v0.1.1-arm64-v8a.apk`。从 0.1.0 正式版升级时，直接覆盖安装即可。
- **iOS / iPadOS 16.4+** 构建成功后，`Kotolia-v0.1.1-unsigned.ipa` 和对应的 `.sha256` 文件会补充到本页。IPA 安装前需自行签名。
- `SHA256SUMS` 包含 Android 附件校验值，`Kotolia-v0.1.1-relink.tar.gz` 提供 FFmpeg 源码、Android 重新链接材料和许可声明。

**English** — Open Settings → About Kotolia to check for stable updates manually. Android users can install the APK over the previous official release. The unsigned iOS IPA will appear here after its build succeeds. Sign it before installation.

**日本語** — 「設定 → Kotolia について」から正式版の更新を手動で確認できます。Android の旧正式版には APK を上書きインストールできます。iOS 用 IPA はビルド成功後に追加されます。インストール前にご自身で署名してください。

## [0.1.0] - 2026-12-16

### Kotolia 首个公开版本

**Android 7.0 及以上的 64 位 ARM 手机，请下载 `Kotolia-v0.1.0-arm64-v8a.apk`。**

- 本地视频可离线听写、翻译和显示双语字幕。首次使用请在「设置 → 模型与服务」按需下载模型。
- 在内置浏览器中发现视频和字幕资源，支持在兼容的网页上边看边生成字幕。
- 在媒体库中管理剧集、封面和播放进度，逐句校对、重译并导出字幕。

使用调试版的用户请先备份重要数据。正式版签名与调试版不同，无法直接覆盖同包名的调试版。卸载应用会删除其私有数据。

**Android 7.0+ · arm64-v8a** — Download the APK below. Models are downloaded separately. Back up your data before switching from a debug build.

**Android 7.0 以上・arm64-v8a** — 下の APK をダウンロードしてください。モデルはアプリ内で取得できます。デバッグ版から移行する前にデータをバックアップしてください。

`SHA256SUMS` 提供文件校验值，`relink.tar.gz` 包含 FFmpeg 源码、重新链接材料和许可声明。iOS 用户可按 README 从源码构建。
