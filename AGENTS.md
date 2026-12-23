# Kotolia Agent Rules

These rules apply throughout this repository. See [README.md](README.md) for setup and
[CONTRIBUTING.md](CONTRIBUTING.md) for the scope of each check.

Kotolia plays local, network and web video and creates bilingual subtitles on the device.
Android uses Kotlin, Jetpack Compose and Media3. iOS uses Swift, SwiftUI and AVPlayer.
HarmonyOS uses ArkTS, ArkUI and the Web component. All three clients share one C++17 core
and build independently with their native toolchains.

## 1. Where code belongs

Android paths are relative to [the app package](android/app/src/main/kotlin/com/siulyn/kotolia/),
iOS paths to [the app target](ios/Kotolia/), HarmonyOS paths to
[the HarmonyOS entry](harmonyos/entry/src/main/ets/), and shared paths to [native/src/](native/src/).

| Responsibility | Android | iOS | Shared C++ |
| --- | --- | --- | --- |
| Entry, navigation, app state | `MainActivity.kt`, `app/` | `App/` | — |
| Contracts, records, commands, preferences, foreground task ownership | `core/` | `Core/` | `job.hpp`, `core.hpp` |
| Core entry points | `core/CoreClient.kt`, `AudioCore.kt` | `Core/Core.swift`, `Playback/AudioCore.swift` | `bridge/` |
| Library, series, covers, media servers | `library/` | `Library/` | `media/`, `database/` |
| Browser and web video | `browser/` | `Browser/` | `native/resources/web/` |
| Transfers, previews, HLS | `downloads/` | `Downloads/`, `Core/Network/` | `network/` |
| Player surface, gestures, controls | `playback/` | `Playback/` | `audio/` |
| Recognition, translation jobs, subtitle editing | `subtitles/` | `Subtitles/` | `subtitles/`, `inference/` |
| Cloud provider profile, transport, queue, credentials | `cloud/` | `Cloud/` | `subtitles/cloud*.cpp` |
| Model choice, packs, installation | `models/` | `Models/` | `models/` |
| Settings screens | `settings/` | `Settings/` | — |
| Theme, motion, shared controls | `shared/` | `Shared/` | — |
| Diagnostics | `diagnostics/` | `Diagnostics/` | `diagnostics/` |

- Give each file one responsibility and use cohesion, not length, to decide when to split.
  Put a new screen beside the feature it shows. `shared/` holds parts used by several features.
- Platforms own permissions, networking, lifecycle and playback. Database rules, media identity,
  HLS planning, audio decoding, inference, scheduling and subtitle versions belong in C++.
- In C++, declare a function in the header of the module that implements it. `core.hpp` holds only
  JSON, strings and failures, and `job.hpp` the progress and cancellation contract. Keep
  `bridge/dispatch.cpp` to routing.
- Preserve the [C ABI](native/include/kotolia_core.h), the UTF-8 JSON contract and caller-owned
  descriptors. Android enters through [JNI](native/android/jni.cpp), iOS through the C module,
  and HarmonyOS through [NAPI](harmonyos/entry/src/main/cpp/napi_init.cpp).
  Call the core off the UI thread and release returned buffers with `kt_free`.
- Keep model versions and hashes in [the manifest](native/resources/MODELS_MANIFEST.json).
  Append database steps to [the migrations](native/src/database/migrations.cpp). Never edit a released step.

### Dependencies

`LibraryStore` composes the app. It owns the selection and library snapshot, connects the features and
implements their host contracts. Workers depend on the contract they need, never on `LibraryStore`.

```
Messenger ─ LibraryAccess ─ DownloadHost ─ ModelHost ─ CaptionHost ─ LibraryStore
 core/       core/           downloads/     models/     subtitles/    app/
```

- Use the leftmost contract that has what the code uses. Android also has `SettingsAccess`, `CoreAccess`,
  `CloudHost` and `ServerHost`. Extend a contract only for a need shared by its users.
- Transfers reach the player through `DownloadRuntime` and caption audio through `CaptionInput`.
  Test both with fakes, without a library or a player.
- Features may depend on `core/` and `shared/`, which never depend on a feature. `cloud/` knows nothing
  of subtitles or the library. `subtitles/` runs translation jobs and calls `cloud/`.
- On Android pass the contract as a parameter. On iOS views read `LibraryStore` from the environment, while
  workers take the protocol. Do not add workflows to `LibraryStore`, entry points or view bodies.
- Existing exceptions: `library/` and `downloads/` refer to each other for server playback and the downloads
  page, and top-level screens take `LibraryStore`. Do not add new cycles.

### Core commands

- Library, history, bookmark, series, subtitle and model actions go through `CoreCommand`
  ([Android](android/app/src/main/kotlin/com/siulyn/kotolia/core/CoreCommand.kt),
  [iOS](ios/Kotolia/Core/CoreCommand.swift)), and changes to a subtitle version through `SubtitleCommand`.
  Views never write an operation name or an argument key.
- Add a command on both platforms with the same meaning and extend `CoreCommandTest` and `CoreCommandTests`.
  An omitted key and an empty value can mean different things, so keep that difference.
- Streaming, recognition and cloud workers keep their string protocol beside their transport.
  Do not call those operations from elsewhere.

### Preferences

- Declare each saved preference once, with key, type and default, in `core/Settings.kt` or
  `Core/Preferences.swift`. Read and write it through that declaration, including with `@AppStorage`.
- Preserve stored keys, types, defaults, explicit empty prompts and legacy values. Renaming a declaration
  must not rename its key. The two platforms may use different keys for the same choice.
- Use `AppPreferences` and `SubtitlePreferences` for derived subtitle defaults. The cloud service and media
  servers keep separate private stores. Credentials stay in `CredentialVault` or the Keychain.

## 2. State and asynchronous work

- Keep one writer for each value: Compose snapshot state on Android, main-actor publication on iOS.
  `PlaybackClock` owns frequent position samples and `PlaybackCaptions` automatic-start decisions.
- Route foreground imports, copies, model setup, recognition and translation through `LibraryTasks` and
  `TaskCoordinator`. Admit and cancel by task kind, phase and owner. Labels are display text only.
  Wait for polling, the worker and any global core cancellation before admitting a successor, and release
  ownership even if the last refresh fails.
- `SubtitleSession` owns the timeline, source tracks and read tokens. Invalidate outstanding reads on
  selection, edits and version changes. A confirmed read supersedes a poll. A missing `rows` field means
  loading and an empty array means no lines. Keep the session when web playback moves to the native player.
- Capture the session revision before loading tracks and check it again before trying another track or
  saving a result. For manual choices send the snapshot's `selectionGeneration`, even when it is zero.
  The core checks it inside the write transaction. Support callers that omit it.
- `CaptionContracts` converts wire data, `CaptionJob` describes the request, `CaptionSource` prepares audio,
  `CaptionWorker` owns each reader and producer, `CaptionRecovery` decides retries and `CaptionPollPolicy`
  decides when to read. Each attempt gets a fresh session token, and a seek interrupts only that attempt.
- Read a local file's size and modification time fresh and off the UI thread. A reused Swift `URL` can
  reuse cached attributes. Preserve the validator units of each platform.
- Window choice, prefetch, deferred work and cache completion live in
  [the shared scheduler](native/src/subtitles/schedule.cpp). Pass ordered half-open millisecond intervals
  once, then completion deltas. Release the [handle](native/include/kotolia_schedule.h) on every exit.
  Apply subtitle offsets once. Count recognized time apart from translation.
- To regenerate one side of an overlapping pair, use the saved overlap interval and validate the separated
  signals. Leave the other line, its translation, nearby speech and the previous version intact.
- `DownloadManager` owns background saves and the disposable preview. `VideoTransfers` runs transfers and
  `PlaybackDownload` holds the state of one video. Closing the player never cancels a promoted save.
  Keep playback request slots when the queue changes.
- Server connections, handles, schedules and captures are released on success, failure and cancellation.

## 3. Interface design

**The library is a small cinema and the film's own picture is the interface.**

- Be bold in one place, the large picture at the top of a page. Keep everything else quiet, with space
  and few lines. Do not show rows, labels or controls that have nothing to offer.
- Colour comes from the film. `Ambient` takes a `glow` that tints the page and a `shade` that sits under
  text. Colours follow the finger while a stage is swiped. Do not add fixed decorative gradients.
- Every source is equal. Local files, Jellyfin, Emby, Plex, WebDAV, SMB and the rest share one row of
  source tabs, and each has its own stage.
- Without artwork, develop a frame from the video. Failing that, print a cover from the title. The same
  title gets the same colours on both clients, so change the hash on both or neither.
- Watching and managing are separate. Servers are managed in Settings, and download options stay out of
  the download list. Hide file extensions in titles.
- The clients share colour, structure, wording and hierarchy, not widgets. iOS uses native SwiftUI controls
  and Liquid Glass. Android uses its own Compose components and never imitates iOS controls.
- Avoid solid tiles with an icon as covers, uniform rounded cards everywhere, and scattered shadows,
  gradients and entrance animations.

| Role | Light | Dark |
| --- | --- | --- |
| Background | `#F3F6FB` | `#080E18` |
| Surface | `#FFFFFF` | `#131C2A` |
| Action blue | `#0F5CB0` | `#8CCBFF` |

- Night `#06182E` is the default shade. Coral marks watch progress and nothing else.
- Colours live in `shared/KotoliaTheme.kt` and `Shared/Palette.swift`. Change both together and use the
  named roles in views. Support light, dark and system appearance.
- Page margins are 20. Posters are 2:3, folders and plain files 1.6:1. Capsules are for tabs and main actions.
- Motion answers a touch or shows where something came from. On Android use `Motion`: press 110 ms, emphasis
  210 ms, page 320 ms. Peers fade and deeper pages slide. Honour the system's reduced motion setting.
- Follow the look of iOS 27. Give glass a legible frosted or opaque fallback on older systems, over web
  views and with reduced transparency. The minimums are iOS 16.4 and Android 7.0 (API 24).

## 4. Screens and interaction

- The three tabs are Browser, Library and Settings, and the app opens on Library. Going back returns to
  the same scroll position, folder and page.
- **Library:** the stage shows up to five films with unfinished ones first, then the source tabs, which stay
  at the top while scrolling, then shelves or folders. A series has one page with a button that continues
  the right episode and tabs for seasons. Search covers local videos and connected servers.
- **Remote content:** read what is near the screen. Load categories as they appear, continue pages near the
  end and take frames one at a time. Never take them on a metered network, and give way to playback.
- **Player:** one tap shows or hides the controls. A double tap on the outer 35% jumps ten seconds and in
  the middle plays or pauses. Holding speeds up. Horizontal swipes seek if enabled. In full screen a
  vertical swipe changes brightness on the left and volume on the right, and a pinch zooms the picture.
- **Subtitles:** switch between bilingual, translation and original in place. The current line follows
  playback until the user scrolls, and a button returns to it. Recognition and translation show separate
  progress. Finished lines survive a stop. Ask before stopping only when live sound would be lost.
- **Browser:** the web page runs edge to edge beneath a floating bottom bar like Safari Compact. The bar
  shrinks only on confirmed scrolling and expands when scrolling up. Back moves through page history
  before leaving the tab. The start page stays simple: address field and frequent sites.
- **Messages:** show short results with `note` in the top overlay. Keep bottom controls uncovered.
  Use platform pickers, menus and the existing dialogs. Confirm destructive actions and say what is kept.
- **Layout:** respect safe areas, cameras, folds and wide windows. An open book fold puts the picture on one
  page and the content on the other. A laptop fold puts the picture above the crease. Size the player from
  finite, nonnegative bounds while a pane is still smaller than its insets.
- Every control needs an accessibility label and a comfortable target of about 44 points or 48 dp. Keep
  test identifiers stable. Text must survive large font sizes.

## 5. Languages

- Use English for identifiers, comments, logs, internal messages and event names. Branch on stable
  codes such as `errorCode`, never on text.
- Show interface text, errors, accessibility labels and generated labels in English, Simplified Chinese
  and Japanese. Follow the system language or the manual choice and fall back to English.
- The app language is independent of the recognition language and the translation target.
- Update `res/values/`, `values-zh/` and `values-ja/` together (`strings.xml`, `core.xml`). On iOS update
  `Localizable.xcstrings`, `CoreMessages.xcstrings` and `InfoPlist.xcstrings`. Keep placeholders and
  plurals compatible, and keep legacy labels needed to read saved data.
- Write short, plain labels that name the action. Say what happened and what to do next in an error.
  Use the same words on both platforms.
- Never rewrite user text. Use real characters for script matching, such as `一`, `ぁ` and `ァ`.
  Fixtures and [model prompts](native/resources/translation.json) keep their language. Check translation
  cache compatibility before changing a prompt.

## 6. Privacy and diagnostics

- Recognition, separation and audio stay on the device. Cloud translation sends subtitle text only after
  the user turns it on. State what a new request sends and how to stop it.
- Log through the platform `Diagnostics` helper and the [shared writer](native/src/diagnostics/log.cpp), off
  the UI thread. Allowlist event names and fields there. Record UTC time, severity, duration, outcome and
  codes. For frequent polling and position updates log only failures.
- Never log requests, responses, exceptions, URLs, paths, titles, media identifiers, credentials, cookies,
  subtitle text, prompts or scripts. A logging failure must not affect playback or a task.
- Keep at most 5 MiB in two rotating files in private cache storage. Settings exports
  `Kotolia-diagnostics.txt` through the system picker. Never upload it.

## 7. Verification

| Change | Run |
| --- | --- |
| Anything | `make format-check` |
| Text or resources | `python3 native/tests/localization.py` |
| Web scripts | `make test-web` |
| Shared C++ | `make test-core`, then build both clients |
| Android | `cd android && ./gradlew :app:testDebugUnitTest`, then `make android` |
| All Android ABIs and lint | `make android-all` |
| iOS | `make test-ios-unit`, then `make ios-simulator` |
| HarmonyOS | `devecocli build --build-mode release` in `harmonyos/` |

- Edit `ios/project.yml`, never the generated Xcode project. New files in a source folder are picked up when
  it is regenerated.
- Run one build or one simulator at a time across both platforms on this workstation. Check `adb devices`
  and `xcrun simctl list devices booted` first and build with simulators shut down. Use an isolated emulator
  or simulator. Leave connected phones, existing libraries and server accounts alone.
- For interface changes check light and dark, narrow and wide, and the three languages. Compare screenshots
  with the same media, theme, language and model selection. `-viewingTest` starts with a fresh library, but
  standard preferences persist across launches.
- For subtitles check a seek, pause and resume, late reads, cached windows, partial translation and version
  reuse. Run the [scheduling cases](native/tests/contracts/caption-scheduling.json) on all three test hosts.
- For track selection switch from text to a picture track, then to a second language and back. Include a
  delayed choice for cached and new tracks with [text_tracks.py](native/tests/text_tracks.py).
- For HLS run [check.py](native/tests/check.py) and reopen a saved stream offline. Compare first timestamps,
  track delay, duration and subtitle version. For live streams test startup before EOF, a growing playlist
  and segments that arrive with ENDLIST.
- For single-line regeneration use [regenerate.py](native/tests/regenerate.py) with an installed model and
  the local Station-EN-JA fixture. Check each speaker separately.
- For browser history open two local pages. Back returns to the first page and then to the start page,
  while the tab stays open.
- A refactor keeps behaviour, wording, preferences, databases, subtitle versions and original media as
  they were. Test a wire or storage contract before moving it.
- Report builds, automated checks and what you saw on a device separately. Name whatever was not verified.
- Commit in small, tested steps with descriptive English messages. Leave out generated files, test data,
  signing material and unrelated changes.
