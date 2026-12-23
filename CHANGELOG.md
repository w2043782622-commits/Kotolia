# Kotolia 更新日志

## [Unreleased]

## [0.1.6] - 2026-12-23

### 字幕

- 快速切换视频、字幕轨道或版本时，较晚加载的旧字幕不会再覆盖当前选择。
- 重新生成重叠对话中的一句时，保留另一位说话人的字幕和译文。
- 同一路径下的视频被替换后，重新检查文件大小和修改时间，避免误用旧字幕缓存。
- 修复 iOS 滚动字幕列表后，较少的搜索结果可能留在屏幕外的问题。

### 播放与下载

- 改进 HLS 直播的启动和收尾，减少低码率直播的等待，并在直播结束时读完最后的片段。
- 修复部分 HLS 视频保存后音画或字幕不同步的问题，保留预览时的字幕版本。
- 修复 iOS 播放器在分屏窗口过窄时可能出现的布局异常。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 签名安装包为 `Kotolia-v0.1.6-arm64-v8a.apk`，构建号为 9。
- **iOS / iPadOS 16.4+** 安装 `Kotolia-v0.1.6-unsigned.ipa` 前需自行签名。

**English** — Fixes stale subtitles after track changes, preserves the other speaker’s line when regenerating overlapping speech, and improves live HLS playback and subtitle timing in saved videos.

**日本語** — 字幕トラックの切り替え後に古い字幕が表示される問題を修正しました。重なった会話の片方を再生成しても、もう一人の字幕と訳文は残ります。HLS ライブの再生と保存後の字幕の同期も改善しました。

## [0.1.5] - 2026-12-23

本页列出 0.1.3-beta.2 之后的变化。从 0.1.2 升级还会获得两个测试版的内容，包括新版媒体库和统一的播放器操作，详见 [完整更新日志](https://github.com/QRICHQ/Kotolia/blob/main/CHANGELOG.md)。

### NAS 与媒体服务器

- 连接 Jellyfin、Plex、DLNA、WebDAV、SMB、SFTP 或 NFS，直接浏览、搜索、播放和下载其中的视频。Kotolia 不会修改服务器上的文件。
- 也可通过系统文件选择器浏览网络文件夹。

### 界面与播放

- 重新设计媒体库、浏览器起始页和设置，并适配折叠屏与横屏布局。
- 网页播放器支持滑动调节：左侧亮度，右侧音量，横向滑动定位。
- 倍速播放和长按加速更顺畅，iOS 切换倍速时减少画面停顿和重新加载。

### 字幕

- 边看边生成时，优先翻译当前播放位置附近的内容。
- 修复生成过程中字幕列表闪动、跳到其他句子的问题。
- 「区分两人说话」更名为「分开重叠人声」。两人同时说话时尽量拆成两条字幕，只影响之后新生成的字幕。首次开启会提示下载模型，下载完成后自动打开。
- 修复生成到一半更改这项设置后，继续生成时前半段字幕消失的问题。
- 搜索字幕时，键盘不再遮挡输入框和搜索结果。

### 下载

- 下载页按日期合并显示进行中的任务和已保存的视频。
- 可设置同时下载的视频数，超出的任务自动排队，并优先保证正在播放的视频。
- 视频边播边存时，字幕生成不再中断。

### 安装与升级

- **Android 7.0+ · arm64-v8a** 下载签名版 `Kotolia-v0.1.5-arm64-v8a.apk`，可覆盖安装之前的正式版和测试版，构建号为 8。
- **iOS / iPadOS 16.4+** 构建完成后会追加 `Kotolia-v0.1.5-unsigned.ipa` 和校验文件。安装前需自行签名。
- 首次打开会升级媒体库数据库。如需退回旧版，请先备份数据。

**English** — Browse, play and download videos from Jellyfin, Plex, DLNA, WebDAV, SMB, SFTP and NFS. The library, browser start page and settings have a new design, and downloads now queue. Subtitles stay still while they are generated, and lines near the playhead are translated first. Unfinished subtitles keep their earlier lines when the overlapping voices setting changes. The library database is upgraded on first launch, so back up before going back to an older version. The Android APK is signed. Sign the iOS IPA before installing.

**日本語** — Jellyfin、Plex、DLNA、WebDAV、SMB、SFTP、NFS の動画を閲覧、再生、ダウンロードできます。ライブラリ、ブラウザのスタートページ、設定のデザインを一新し、ダウンロードは順番待ちに対応しました。字幕の生成中に一覧が揺れる問題を修正し、再生位置に近い行から翻訳します。重なった声の設定を途中で変えても、生成済みの字幕は消えません。初回起動時にライブラリのデータベースを更新するため、旧バージョンに戻す場合は事前にバックアップしてください。Android 版 APK は署名済みです。iOS 版 IPA はインストール前に署名してください。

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
