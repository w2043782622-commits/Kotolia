# Kotolia Project Agent Rules

These rules apply throughout this repository. See [README.md](README.md) for build and test commands.

## Architecture and file ownership

Android uses Kotlin, Jetpack Compose and Media3. iOS uses Swift, SwiftUI and AVPlayer.
HarmonyOS uses ArkTS, ArkUI and the Web component. All three clients use the same C++17 core.
Keep the clients independently buildable with their native toolchains.

The platform paths below are relative to [the Android package](android/app/src/main/kotlin/com/siulyn/kotolia/),
[the iOS target](ios/Kotolia/), and [the HarmonyOS entry](harmonyos/entry/src/main/ets/).
Shared implementations live in [native/src/](native/src/).

| Responsibility | Android | iOS | HarmonyOS | Shared C++ |
| --- | --- | --- | --- | --- |
| Entry, navigation and app state | `MainActivity.kt`, `app/` | `App/KotoliaApp.swift`, `App/` | `entryability/EntryAbility.ets`, `pages/Index.ets` | `bridge/work.cpp` owns shared task coordination |
| Reusable UI and formatting | `shared/` | `Shared/` | `common/Components.ets`, `common/Format.ets` | — |
| Core calls and error handling | `core/CoreClient.kt`, `AudioCore.kt` | `Core/Core.swift`, `Playback/AudioCore.swift` | `core/CoreClient.ets` | `bridge/` |
| Central state management | `app/LibraryStore.kt` | `App/LibraryStore.swift` | `model/LibraryStore.ets` | — |
| Media library and file access | `library/` | `Library/` | `pages/LibraryPage.ets` | `media/`, `database/` |
| Browsing, downloads and streaming | `browser/`, `downloads/` | `Browser/`, `Downloads/`, `Core/Network/` | `pages/BrowserPage.ets`, `pages/DownloadsPage.ets` | `network/` |
| Player and subtitles | `playback/`, `subtitles/` | `Playback/`, `Subtitles/` | `pages/PlaybackPage.ets`, `pages/SubtitlePage.ets` | `audio/`, `subtitles/` |
| Model management and settings | `models/`, `settings/` | `Models/`, `Settings/` | `pages/ModelSettingsPage.ets`, `pages/SettingsPage.ets` | `models/`, `inference/` |
| Diagnostics and export | `diagnostics/`, `settings/DiagnosticExport.kt` | `Diagnostics/`, `Settings/DiagnosticExport.swift` | `pages/DiagnosticsPage.ets` | `diagnostics/` |

- Keep each file focused on one responsibility. Split unrelated screens, network transfers,
  persistence and inference into independently testable units. Use cohesion to decide when to split.
- Keep each platform's `LibraryStore` focused on shared UI state, selection and task lifecycles.
  Views render state and send actions. Keep feature workflows out of app entry points and view bodies.
- Platforms own file permissions, networking, OS lifecycle and playback. Share database rules,
  media identity, HLS processing, audio decoding, inference and subtitle versioning in C++.
- Keep command routing in `bridge/dispatch.cpp` and implementation in the owning module.
  Preserve the [C ABI](native/include/kotolia_core.h), UTF-8 JSON contract and caller-owned
  descriptor lifetimes. Android uses [JNI](native/android/jni.cpp). Swift uses the C module.
  HarmonyOS uses [NAPI](harmonyos/entry/src/main/cpp/napi_init.cpp).
  Run blocking calls off the UI thread and release returned buffers with `kt_free`.
- Preserve UI behavior, saved preferences, existing databases, subtitle versions and original
  media during refactors. Keep model versions and hashes in [the manifest](native/resources/MODELS_MANIFEST.json).
- Decide where each new feature lives before porting it across clients. Three layers differ in cost:
  shared C++ core, platform adapter, and UI.
  - **Shared core** (`native/src/**`, exposed as JSON ops in `bridge/dispatch.cpp`): protocol,
    data, business rules and anything reusable. A feature implemented here reaches every client by
    rebuilding the native library — no per-platform backend rewrite. Prefer this for new network
    protocols or data workflows (for example a Jellyfin-style client).
  - **Platform adapter** (Android `cloud/`, `browser/`, `downloads/`; iOS counterparts; ArkTS
    `@kit.NetworkKit` / Web component / NAPI): transports, permissions, pickers, playback engines,
    WebView injection and OS lifecycle. Features that live only in one platform's native code
    must be ported separately to each other platform.
  - **UI** is never shared: Compose, SwiftUI and ArkUI are mirrored by hand.
  When upstream adds a feature, first classify it. If it was written in platform code, evaluate
  moving the logic into the shared core, then add a thin per-platform wrapper and the UI. Do not
  assume a rebuilt library delivers a Kotlin/Swift-only feature. Update the `dispatch.cpp` op list
  and `CoreClient` together, and treat "core vs platform" placement as a review checkpoint.

## English source and multilingual UI

- Use English for identifiers, comments, internal messages, error descriptions, event names and logs.
  Use stable machine-readable codes such as `errorCode` for recovery and branching.
- Display UI text, errors, accessibility labels and system-generated labels in English, Simplified
  Chinese and Japanese. Support the system language and manual selection, with English fallback.
  Keep interface language independent of speech recognition and translation targets.
- Update Android `res/values/`, `values-zh/` and `values-ja/` together, including `strings.xml`
  and `core.xml` as applicable. Use `Localizable.xcstrings` and `CoreMessages.xcstrings` on iOS.
  Use `resources/base/element/string.json` on HarmonyOS.
  Keep placeholders and plural forms compatible. Preserve legacy labels needed to read saved data.
- Preserve user text and data whose literal spelling affects behavior. Use actual characters for
  script detection and matching, such as `一`, `ぁ` and `ァ`. Escape ambiguous whitespace when useful.
  Multilingual fixtures and [model prompts](native/resources/translation.json) retain their original
  language. Review translation cache compatibility before changing prompt content.

## Native UI and browser

- Preserve the iOS 27 Liquid Glass design, adaptive light and dark appearances, readable contrast,
  safe areas and folded or wide layouts. Use native SwiftUI controls on iOS and the existing
  Compose theme and components on Android. Use ArkUI native components and the Kotolia theme
  (`common/Theme.ets`) on HarmonyOS. Provide legible frosted or opaque fallbacks over web views.
- Use platform pickers, menus and the existing selection components. Route transient messages
  through `LibraryStore.note` and the top overlay. Keep bottom controls clear of snackbars.
- Keep the level-2 browser aligned with iOS 27 Safari Compact. Use an edge-to-edge WebView or
  WKWebView, a detached floating bottom bar and minimization driven by confirmed scrolling.
  Check expansion on upward scroll and preserve browsing state during layout changes.

## Diagnostics and privacy

- Use the platform `Diagnostics` helpers and [shared log writer](native/src/diagnostics/log.cpp).
  Initialize with `diagnosticStart`, submit platform events with `diagnosticEvent` and read a
  chronological snapshot with `diagnosticExport`. Keep logging off the UI thread.
- Record UTC timestamps, severity and English event names. Correlate core operations with
  process-local request numbers. Include duration, outcome, relevant model/backend configuration
  and stable failure codes. Log only failures for high-frequency polling and position updates.
- Allowlist events and fields in the shared writer. Never log raw requests, responses or exceptions,
  URLs, paths, titles, media identifiers, credentials, cookies, subtitle text, prompts or scripts.
  Logging failures must not interrupt playback or change task results.
- Keep at most **5 MiB** in private cache storage across two rotating files of **2.5 MiB** each.
  Support explicit export from Settings as `Kotolia-diagnostics.txt` through the system file picker.
  Include app, OS and device information. Let the user review and share the file. Never auto-upload.

## Verification

- Run checks relevant to the change. `make test` covers host core tests, diagnostics and localization.
  Use `python3 native/tests/diagnostics.py` after building the host CLI for targeted privacy and
  rotation checks, and `python3 native/tests/localization.py` for resource parity.
- Build Android with `make android` or `make android-all` for all supported ABIs and lint.
  Build iOS with `make ios-simulator`. Edit `ios/project.yml` and regenerate the Xcode project.
  Build HarmonyOS with DevEco Studio or `devecocli build --build-mode release`.
  Rebuild all clients after shared native changes.
- Verify changed screens, themes and flows on the relevant targets. For export changes, check
  the saved file, ordering and privacy. Report builds, automated checks and device observations
  separately, including anything left unverified.
