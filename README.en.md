<div align="center">
  <h1>Kotolia</h1>
  <img src="assets/readme/hero-en.png" width="100%" alt="The Kotolia mascot winks over a play button beside the library and bilingual player, above a subtitle timeline">
  <p><strong>Bilingual subtitles for videos that have none, made on your phone</strong></p>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <strong>English</strong> &nbsp;·&nbsp; <a href="README.ja.md">日本語</a></p>
  <p>
    <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-167D55?logo=android&amp;logoColor=white">
    <img alt="iOS 16.4+" src="https://img.shields.io/badge/iOS-16.4%2B-24292F?logo=apple&amp;logoColor=white">
    <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/License-Apache_2.0-6B50B6"></a>
    <a href="https://github.com/QRICHQ/Kotolia/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/QRICHQ/Kotolia?style=flat&amp;logo=github&amp;label=Stars&amp;color=E6A419"></a>
    <a href="https://github.com/QRICHQ/Kotolia/releases"><img alt="Total downloads of GitHub release assets" src="https://img.shields.io/github/downloads/QRICHQ/Kotolia/total?style=flat&amp;label=Downloads&amp;color=16866B"></a>
  </p>
  <p>
    <a href="#start">Quick start</a> ·
    <a href="#offline">Offline subtitles</a> ·
    <a href="#browser">Web captions</a> ·
    <a href="#library">NAS and library</a> ·
    <a href="#models">Models</a> ·
    <a href="#privacy">Privacy</a> ·
    <a href="#limits">Limits</a> ·
    <a href="#build">Build</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>
</div>

```srt
1
00:00:01,000 --> 00:00:04,000
字幕がない？
No subtitles?
```

Leave it to **Kotolia**. ( •̀ᴗ•́ )و

She lives in a video player for Android and iOS. The app transcribes the dialogue on your phone, translates it and shows both languages over the picture. Once the models are downloaded, it can subtitle local videos **in airplane mode**.

Videos can come from your phone, a NAS, a media server or a web page playing in the built-in browser.

<table>
  <tr>
    <th width="25%">Your library</th>
    <th width="25%">Bilingual subtitles</th>
    <th width="25%">Playing on a web page</th>
    <th width="25%">Line-by-line editing</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/library.png"><img src="assets/screenshots/library.png" width="100%" alt="Library home with a large cover and the bilingual line you last heard"></a></td>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="English and Chinese subtitles over a lighthouse scene, with the current line highlighted below"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="An aurora video playing inline with CC and more controls"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="Menu for editing, transcribing or translating a single line again"></a></td>
  </tr>
</table>

<sub>Captured in the iPhone 18 Pro simulator with original clips, a local demo page and scripted dialogue. Click to enlarge.</sub>

<a id="start"></a>

## 👋 Nice to meet you: three steps to start

> “Help me move the models in. After that, I can work without a connection.”

1. **Install.** On an arm64 phone with Android 7.0 or later, get the APK from [Releases](https://github.com/QRICHQ/Kotolia/releases/latest). For iOS 16.4 or later, the same page has an unsigned IPA that you sign yourself, or you can [build from source](#build).
2. **Download the models.** Open **Settings → Models and services** and download the recommended kit. It is about 1.5 GB, so use Wi-Fi.
3. **Open a video.** Tap **+** in the library to import one, then tap the subtitle button during playback to create subtitles.

Set the spoken language to automatic, Japanese or English. Translate into Simplified Chinese, Traditional Chinese, English or Japanese. The interface comes in Simplified Chinese, English and Japanese, and is set separately from the subtitle languages.

<a id="offline"></a>

## 🎧 Skill 1: Transcribe and translate offline

> “Airplane mode? No problem. I live in your phone.”

- **Starts where you are watching.** Seek to minute 40 and the dialogue there is transcribed and translated first. Earlier parts are filled in afterwards.
- **Uses existing subtitles.** Embedded text tracks come first, and tracks marked as being in your target language are not translated again.
- **Stops whenever you like.** Finished lines are kept and you can resume later.
- **Tries to separate overlapping voices.** Turn on **Split overlapping voices** under **Settings → Subtitles and translation** to get two subtitles when two people talk at once. If they can't be told apart, you get one.

### ✏️ Misheard? Redo just that line

Tap a line to jump back to that moment. You can transcribe just that line again, or retranslate it with extra instructions and undo the result if you don't like it.

Regenerating saves a new version, so earlier edits are never lost. You can adjust the translation style, the number of previous lines used as context and the prompt. Export the result as SRT or ASS.

<a id="browser"></a>

## 🌐 Skill 2: Live captions on web pages

<img src="assets/screenshots/home.png" width="190" align="right" alt="Browser start page with the mascot leaning on the search field">

> “Web pages are my job too. No need to download the whole video first.”

Open a video page in the built-in browser and tap the subtitle button on the player. It shows the site's own subtitles if there are any, or creates them from the audio if there are none. You can also start from **⋯ → Generate while watching**. You stay on the page throughout, including in full screen, and don't have to download the whole video first.

The web player supports gestures. Swipe up or down on the left for brightness and on the right for volume, swipe sideways to seek, and press and hold to speed up.

<a id="media"></a>

### 🔍 Track down videos hidden in a page

Start the video you want, then tap **Web video** in the bottom bar. Kotolia gathers players, subtitle tracks and recently loaded resources, marks the current video and merges duplicate links.

- It recognizes links such as MP4, WebM, MKV and HLS (`.m3u8`). For supported on-demand videos you can choose the quality, play in Kotolia or download.
- **All resources** lists the language and format of web subtitles and lets you copy their links. Keep links private, since they may contain temporary credentials.
- If the list is empty, play for a few seconds and open it again.

<details>
<summary>Add a detection rule for a site</summary>

Under **Settings → Browser → Web video scripts**, create a script or import the [example](native/resources/web/example.js). `detectVideos(api)` returns videos and `detectSubtitles(api)` returns subtitles. Include `api.defaults` to keep the built-in matches. Scripts run only on HTTPS pages whose host matches exactly. They can access signed-in content on those pages, so enable only scripts you have reviewed.

</details>

<a id="library"></a>

## 🗄️ Skill 3: Connect to NAS and media servers

> “I only look. Not one byte on your server changes.”

From v0.1.5, **Library → + → Connect a server** lets you browse, search, play and download remote videos. Connections are read-only, so files on the server are never changed.

| Type | Supported |
| --- | --- |
| Media servers | Jellyfin, Emby, Plex (with an access token), DLNA / UPnP |
| File sharing | SMB 2/3, WebDAV, SFTP (verify the host fingerprint on first connection), NFSv3 |

Organize videos into series, change covers, mark favorites and resume where you left off. Downloads queue automatically and give way to the video you are watching. Direct links and some HLS on-demand videos can be watched while they download.

<a id="models"></a>

## 🎒 Equipment: on-device models

> “Pick what you need. I check the fingerprint on every piece.”

Models are downloaded on demand and checked against the SHA-256 values in the [model manifest](native/resources/MODELS_MANIFEST.json).

| Purpose | Model | Download |
| --- | --- | --- |
| Speech detection | Silero VAD | Under 1 MB |
| Speech recognition | SenseVoice Small INT8 | 163 MB |
| Translation (default) | Tencent Hy-MT3 1.8B Q4 | 1.35 GB |
| Translation (optional) | Qwen3.5 0.8B / 2B / 4B Q4 | 0.53 / 1.28 / 2.74 GB |
| Overlapping voices (optional) | pyannote 3.0, CAM++, Conv-TasNet | About 55 MB in total |

To skip the translation model, use cloud translation instead. There is a preset for DeepSeek Flash, and other OpenAI-compatible services work too. You supply your own API key. Speech recognition always runs on the device.

<a id="privacy"></a>

## 🤫 Our privacy pact

> “What you watch stays between us.”

**By default, recognition and translation both run on the device.** If you turn on cloud translation, the service you choose receives the original subtitles, previous lines used as context, your instructions and request parameters. It does not receive video, audio or voiceprints. API keys are protected by Keychain on iOS and Keystore on Android.

Diagnostic logs leave the app only when you export them. They are never uploaded automatically.

<a id="limits"></a>

## 🙈 Things I can't do

> “When I mishear something, please be gentle.”

- Recognition and translation make mistakes. Check important content against the original audio.
- Captions on a web page need audio that Kotolia can read, which depends on the site. Live captions lag behind the stream.
- Protected videos play only on their original page. Sign-in requirements, expired links and `blob:` addresses may prevent separate playback or downloads.
- Some embedded image subtitles can be displayed, but there is no OCR and burned-in subtitles can't be read.

<a id="project"></a>

## 🔧 A look inside: how it works

Each client is built with its platform's native tools, and both share one C++17 core.

<p align="center"><img src="assets/readme/how-en.png" width="100%" alt="Hand-drawn diagram: videos from the phone, a NAS or a web page enter the shared C++17 core, which decodes audio, finds speech, transcribes, translates and stores subtitle versions for the iOS and Android players or for export. Cloud translation is optional and receives text only"></p>

| Directory | Contents |
| --- | --- |
| [`android/`](android/app/src/main/kotlin/com/siulyn/kotolia/) | Kotlin, Jetpack Compose, Media3 |
| [`ios/`](ios/Kotolia/) | Swift, SwiftUI, AVPlayer |
| [`native/src/`](native/src/) | Shared core for decoding, inference, subtitle versions, HLS and the database |
| [`native/remote/`](native/remote/) | Read-only NAS and media server adapters in Go |
| [`native/resources/web/`](native/resources/web/) | Shared web scripts for finding media and drawing in-page player controls |
| [`native/tests/`](native/tests/) | Core regression, browser and localization tests |

<a id="build"></a>

## 🛠️ Build from source

On macOS, install Python 3, Go 1.26.4+, CMake 3.22+ and the Xcode Command Line Tools. The first build downloads [native dependencies](native/scripts/deps.py) and the [FFmpeg source](native/scripts/ffmpeg.lock).

| Target | Also needed | Command |
| --- | --- | --- |
| Android debug APK (arm64) | JDK 21, SDK 36, NDK 28.2.13676358, `ANDROID_HOME` set | `make android` |
| Multi-ABI Android APK and Lint | Same as above | `make android-all` |
| iOS Simulator | Apple Silicon, Xcode, XcodeGen | `make ios-simulator` |
| iOS device architecture (unsigned) | Xcode, XcodeGen | `make ios-device` |

The APK is written to `android/app/build/outputs/apk/debug/app-debug.apk`. Debug and release builds share an app identifier but are signed differently, so one can't be installed over the other. Uninstalling deletes the app's data, so back it up first.

<details>
<summary>Run on your own iPhone</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

Select the Kotolia target in Xcode. Under Signing & Capabilities, enable automatic signing, choose your team and set a unique bundle identifier. Connect your iPhone, enable Developer Mode if prompted, then press ⌘R. Regenerating the project overwrites local signing settings.

</details>

## 🤝 Contributing

Bug reports, translation fixes and code are welcome. Start with the [contributing guide](CONTRIBUTING.md). Before submitting, run the quick checks, which need Node.js 22.

```sh
npm ci --ignore-scripts
npm run install-browser
make check
```

`make test` also runs the shared core tests and needs an `ffmpeg` with libx264 and libopus.

## 📄 License

Code and documentation are licensed under [Apache License 2.0](LICENSE). Keep the [notices](NOTICE) when redistributing. [Third-party dependencies](native/licenses/README.md) and [model weights](native/resources/MODELS_MANIFEST.json) have their own terms.

The Kotolia name, logo and icons are not covered by Apache 2.0. You may keep them in personal builds and internal tests, but use your own branding for anything you distribute publicly. See the [brand policy](TRADEMARKS.md).

## ⭐ Star history

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="GitHub stars for Kotolia over time" width="800">
    </picture>
  </a>
</p>
