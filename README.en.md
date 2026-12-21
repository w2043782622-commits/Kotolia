<div align="center">
  <img src="ios/Kotolia/Assets.xcassets/KotoliaLogo.imageset/KotoliaLogo.png" width="96" alt="Kotolia">
  <h1>Kotolia</h1>
  <p><strong>On-device AI subtitles, a media library and live translation in the built-in browser</strong></p>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <strong>English</strong> &nbsp;·&nbsp; <a href="README.ja.md">日本語</a></p>
  <p>
    <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-167D55?logo=android&amp;logoColor=white">
    <img alt="iOS 16.4+" src="https://img.shields.io/badge/iOS-16.4%2B-24292F?logo=apple&amp;logoColor=white">
    <img alt="C++17" src="https://img.shields.io/badge/C%2B%2B-17-235A96?logo=cplusplus&amp;logoColor=white">
    <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/License-Apache_2.0-6B50B6"></a>
    <a href="https://github.com/QRICHQ/Kotolia/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/QRICHQ/Kotolia?style=flat&amp;logo=github&amp;label=Stars&amp;color=E6A419"></a>
    <a href="https://github.com/QRICHQ/Kotolia/releases"><img alt="Total downloads of GitHub release assets" src="https://img.shields.io/github/downloads/QRICHQ/Kotolia/total?style=flat&amp;label=Downloads&amp;color=16866B"></a>
  </p>
  <p><a href="https://github.com/QRICHQ/Kotolia/releases/latest"><strong>Download for Android</strong></a> · Android 7.0+ · arm64-v8a</p>
  <p align="center">
    <a href="#offline">Offline</a> ·
    <a href="#browser">Browser</a> ·
    <a href="#media">Media detection</a> ·
    <a href="#subtitles">Subtitles</a> ·
    <a href="#privacy">Privacy</a> ·
    <a href="#project">Project layout</a> ·
    <a href="#build">Build</a> ·
    <a href="CHANGELOG.md">Changelog</a> ·
    <a href="CONTRIBUTING.md">Contribute</a>
  </p>
</div>

Found an interview with no subtitles? **Kotolia** can transcribe and translate it on your phone while you watch. If the video is on a website, you can stay on the page and start captions there. ( •̀ᴗ•́ )و

<table>
  <tr>
    <th width="33%">Bilingual playback</th>
    <th width="33%">In the browser</th>
    <th width="33%">One line at a time</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="English and Chinese subtitles over a lighthouse scene, with the current line highlighted below"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="An aurora video playing inline with CC and more controls"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="Menu for editing, transcribing or translating a single line again"></a></td>
  </tr>
</table>

<sub>Captured in the iPhone 17 simulator with original landscape clips, a local demo page and scripted bilingual dialogue. Click to enlarge.</sub>

<a id="offline"></a>

## 📱 Translate offline, even in airplane mode

Download speech recognition and translation models in Settings, then tap **+** in the library to import a video. In local mode you can caption a private recording, a lecture or a downloaded episode with the network turned off.

- **Already have subtitles?** Kotolia looks for embedded text tracks first. Automatic translation skips tracks explicitly marked as being in your target language.
- **Starting halfway through?** Speech recognition and translation can run together. Seek to minute 40 and Kotolia prioritizes nearby dialogue before filling earlier gaps.
- **Two people talking at once?** Enable two-speaker detection to try separating overlapping speech. You can stop and resume later without losing completed lines.

<a id="browser"></a>

## 🌐 Live captions in the browser

Open a video in Explore and choose **⋯ → Generate while watching**. With automatic translation enabled, new lines are translated as they appear. Full screen keeps you on the same page. There’s no need to download the entire video first.

Generation is off by default on the web. **CC** switches the site's original captions, or offers to start generation when there are none. Supported live streams work too, with some processing delay. Streaming requires a connection and caption generation needs access to the audio.

<a id="media"></a>

## 🔎 Find videos and subtitle tracks on a page

When the trailer and the full episode share a page, start the episode first. Tap **Web video** in the bottom toolbar. Kotolia checks the page’s players, subtitle tracks and recently loaded resources, then removes duplicate links.

- **Video** · Look for **Current** and compare quality labels, file names and hosts when available. Kotolia recognizes links such as MP4, WebM, MKV and HLS (`.m3u8`). You can play or download supported on-demand sources.
- **Add subtitles** · Play a video, then choose **Import subtitle file** for UTF-8 SRT, VTT or ASS files, or **Use website captions** for a readable track. On YouTube, try opening the transcript first. If no track is available, choose **Generate from playing audio** and play at normal speed. Automatic translation follows your subtitle settings.
- **Save a video** · Try **Download** on the video or **Download full video** first. For videos you have permission to save, **Save while playing** can capture the part you watch when a direct download is unavailable. Keep the page open, then choose **Stop and save** to add the recording to your library. The browser must provide both audio and video tracks.
- **Subtitles** · Open **Web subtitles** to check language, format and file name, or copy a VTT, SRT or ASS link. A track may belong to another player. Copying a link does not import or translate it. Keep links private since they may contain temporary access tokens.
- **Empty list?** · Play for a few seconds and reopen the list. Sign-in requirements, expired URLs and browser-only `blob:` sources may prevent independent playback or downloads. Protected videos play only on the original page.

<details>
<summary>Add a detection rule for a site</summary>

Under Settings → Browser → Web video scripts, create a script or import the [example](native/resources/web/example.js). If a site stores URLs in `data-video-url`, read the attribute in `detectVideos(api)` and include `api.defaults` to keep built-in matches. Use `detectSubtitles(api)` for subtitle tracks. Scripts run only on the matching HTTPS host. Enable only scripts you trust.

</details>

<a id="subtitles"></a>

## 💬 Missed a line? Tap it to replay

Take *Does it still light up?* in the screenshot. In the library player, tap the line to hear it again, check the surrounding dialogue or translate just that sentence again. You can undo the new translation.

| What you want to do | How Kotolia helps |
| --- | --- |
| Keep the conversation coherent | Adjust how many preceding lines to include, the translation style and your instructions for local or cloud translation. |
| Compare versions | Switch between embedded subtitles and local transcripts. Regenerating creates a new version and keeps earlier edits. |
| Save a favorite quote | Search or copy a line, or export your edits as SRT or ASS. |
| Pick up a series | Organize episodes, change covers and resume playback. Watch while downloading direct videos and compatible HLS on-demand streams. |

Choose Simplified Chinese, English or Japanese independently of the spoken and target languages. Some embedded bitmap subtitles can be displayed. OCR and recognition of burned-in subtitles are unsupported.

<a id="privacy"></a>

## 🔒 What leaves your phone?

**Translation runs locally by default.** If you opt into cloud translation, the provider receives subtitle text, context, instructions and request parameters. Kotolia sends no video, audio or voiceprints for translation.

Diagnostics are exported manually from Settings. Review the file before sharing it. When reporting a problem, include your device, OS version and steps to reproduce it.

<a id="project"></a>

## 🧭 Project layout

| Entry point | Responsibility |
| --- | --- |
| [`android/…/kotolia/`](android/app/src/main/kotlin/com/siulyn/kotolia/) | Android client in Kotlin with Compose for UI, Media3 for playback and WebView for browsing. |
| [`ios/Kotolia/`](ios/Kotolia/) | iOS client in Swift with SwiftUI, AVPlayer and WKWebView. |
| [`native/resources/web/`](native/resources/web/) | Shared scripts. [`media.js`](native/resources/web/media.js) discovers resources and [`inline.js`](native/resources/web/inline.js) renders controls on the page. |
| [`native/src/`](native/src/) | Shared C++17 core for audio decoding, inference, subtitle versions, HLS and database migrations. |
| [`native/tests/`](native/tests/) | Core regression tests, browser fixtures and localization checks. |

For example, `media.js` finds subtitle tracks and the [Android](android/app/src/main/kotlin/com/siulyn/kotolia/browser/WebVideoDialog.kt) and [iOS](ios/Kotolia/Browser/BrowserVideos.swift) clients display the results. When you generate subtitles from audio, the clients pass accessible audio to the shared core. The app downloads models on demand using versions and checksums from the [model manifest](native/resources/MODELS_MANIFEST.json).

<a id="build"></a>

## 🛠️ Build from source

On macOS, install Python 3, CMake 3.22+, Make, Bash, curl, shasum and Xcode Command Line Tools. The first build downloads [native dependencies](native/scripts/deps.py) and [FFmpeg source](native/scripts/ffmpeg.lock).

| Target | Additional requirements | Run from the repository root |
| --- | --- | --- |
| Android debug APK (arm64) | JDK 21, SDK 36, NDK 28.2.13676358, `ANDROID_HOME` | `make android` |
| Multi-ABI APK and Android Lint | Same as above | `make android-all` |
| iOS Simulator | Apple Silicon, Xcode, XcodeGen | `make ios-simulator` |
| Unsigned iOS device build | Xcode, XcodeGen | `make ios-device` |

[Releases](https://github.com/QRICHQ/Kotolia/releases) starting with v0.1.1 include an Android APK and an unsigned iOS IPA. Sign the IPA before installation. Settings → About Kotolia → Check for updates queries GitHub on request and lets you open the release page without downloading an update. Only stable releases are shown.

Find the APK at `android/app/build/outputs/apk/debug/app-debug.apk`. Standard debug and release builds share an app identifier. Check signing and back up data before installing over an existing app.

<details>
<summary>Run on your iPhone</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

Select the Kotolia target in Xcode. Under Signing & Capabilities, enable automatic signing, select your team and set a unique bundle identifier. Connect your iPhone, enable Developer Mode if prompted, select the device and press ⌘R. Regenerating the project overwrites local signing settings.

</details>

## 🧪 Tests and extensions

See [Contributing](CONTRIBUTING.md) for setup, bug reports and pull requests.

- Browser tests use Node.js 22. Run `npm ci --ignore-scripts` and `npm run install-browser` before the first run.
- `make check` checks formatting, localization and browser behavior. `make test` also runs host core tests, which need `ffmpeg` with libx264 and libopus.
- `make test-android` and `make test-ios` run core tests on a running arm64 emulator or simulator.
- `python3 native/tests/localization.py` checks localization resources.

## 📄 License and branding

Kotolia's original code and documentation are licensed under [Apache 2.0](LICENSE). Preserve applicable [notices](NOTICE) when redistributing. Personal builds and internal tests may retain the name and icons. For public distribution of your own builds, use your own branding or obtain written permission under the [brand policy](TRADEMARKS.md). [Third-party dependencies](native/licenses/README.md) and [model weights](native/resources/MODELS_MANIFEST.json) have separate licenses.

## ⭐ Star history

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="GitHub stars for Kotolia over time" width="800">
    </picture>
  </a>
</p>
