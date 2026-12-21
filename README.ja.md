<div align="center">
  <img src="ios/Kotolia/Assets.xcassets/KotoliaLogo.imageset/KotoliaLogo.png" width="96" alt="Kotolia">
  <h1>Kotolia</h1>
  <p><strong>端末内の AI で二言語字幕を作成。動画の整理もブラウザでのリアルタイム翻訳もひとつのアプリで</strong></p>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <a href="README.en.md">English</a> &nbsp;·&nbsp; <strong>日本語</strong></p>
  <p>
    <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-167D55?logo=android&amp;logoColor=white">
    <img alt="iOS 16.4+" src="https://img.shields.io/badge/iOS-16.4%2B-24292F?logo=apple&amp;logoColor=white">
    <img alt="C++17" src="https://img.shields.io/badge/C%2B%2B-17-235A96?logo=cplusplus&amp;logoColor=white">
    <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/License-Apache_2.0-6B50B6"></a>
    <a href="https://github.com/QRICHQ/Kotolia/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/QRICHQ/Kotolia?style=flat&amp;logo=github&amp;label=Stars&amp;color=E6A419"></a>
    <a href="https://github.com/QRICHQ/Kotolia/releases"><img alt="GitHub Releases の添付ファイルの累計ダウンロード数" src="https://img.shields.io/github/downloads/QRICHQ/Kotolia/total?style=flat&amp;label=Downloads&amp;color=16866B"></a>
  </p>
  <p><a href="https://github.com/QRICHQ/Kotolia/releases/latest"><strong>Android 版をダウンロード</strong></a> · Android 7.0+ · arm64-v8a</p>
  <p align="center">
    <a href="#offline">オフライン翻訳</a> ·
    <a href="#browser">ブラウザ</a> ·
    <a href="#media">動画と字幕の検出</a> ·
    <a href="#subtitles">字幕の編集</a> ·
    <a href="#privacy">プライバシー</a> ·
    <a href="#project">構成</a> ·
    <a href="#build">ビルド</a> ·
    <a href="CHANGELOG.md">更新履歴</a> ·
    <a href="CONTRIBUTING.md">貢献ガイド</a>
  </p>
</div>

見たいインタビューに日本語字幕がない。そんなときは **Kotolia** で再生すると、スマホが音声を文字に起こし、順次翻訳します。ウェブ動画なら、ページを開いたまま字幕を生成できます。 ( •̀ᴗ•́ )و

<table>
  <tr>
    <th width="33%">端末で二言語字幕</th>
    <th width="33%">ブラウザ内で再生</th>
    <th width="33%">一文だけ再翻訳</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="灯台の映像に中英字幕を表示し、再生中のセリフを一覧で強調"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="オーロラの動画と右上の CC ボタン"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="字幕の編集、音声の再認識、一文の再翻訳を選べるメニュー"></a></td>
  </tr>
</table>

<sub>iPhone 17 シミュレータで撮影。自作の風景動画、ローカルのデモページ、あらかじめ用意した二言語のセリフを使用しています。クリックで拡大できます。</sub>

<a id="offline"></a>

## 📱 機内モードでも翻訳できる

設定で音声認識と翻訳のモデルをダウンロードし、ライブラリの **＋** から動画を読み込みます。ローカルモードなら、プライベートな録画や講義、ダウンロード済みの番組にオフラインで字幕を付けられます。

- **字幕があるとき** は、埋め込みのテキスト字幕を優先します。翻訳先と同じ言語だと明示された字幕は自動翻訳を省きます。
- **途中から見るとき** は、音声認識と翻訳を並行して進められます。40 分の位置に移動すると、その付近の会話を優先し、前の部分は後から補います。
- **二人の声が重なるとき** は、話者の区別を有効にして、重なった部分の分離を試せます。途中で止めても作成済みの字幕は残り、後で再開できます。

<a id="browser"></a>

## 🌐 ブラウザで見ながら翻訳

内蔵ブラウザで動画を開き、プレーヤーの **⋯** から字幕生成を開始します。自動翻訳を有効にしておくと、認識したセリフが順次翻訳されます。全画面にしても同じページで再生が続き、動画を丸ごとダウンロードする必要はありません。

ウェブでは字幕の自動生成が初期設定でオフになっています。**CC** でサイトの原文字幕を切り替えられます。字幕がない場合は **CC** から生成を開始できます。対応するライブ配信でも使えますが、処理に多少の遅れが生じます。ウェブ再生には通信環境が必要で、音声を取得できないサイトでは生成できません。

<a id="media"></a>

## 🔎 ページ内の動画と字幕を見つける

予告編と本編が同じページにある場合は、まず本編を再生し、ブラウザ下部の **「ウェブ動画」** をタップします。プレーヤー、字幕トラック、最近読み込んだリソースを調べ、重複するリンクをまとめて表示します。

- **動画**　再生中の印を目安に、画質、ファイル名、配信元を確認できます。MP4、WebM、MKV、HLS（`.m3u8`）などのリンクを検出し、対応するオンデマンド動画を再生・ダウンロードできます。
- **字幕を追加**　再生中に「字幕ファイルを読み込む」で UTF-8 の SRT、VTT、ASS ファイルを選ぶか、「サイトの字幕を使う」で字幕を取得します。YouTube では先に文字起こしを開いてみてください。字幕が取得できない場合は「再生中の音声から字幕を生成」を選び、通常速度で再生します。自動翻訳には字幕の設定を使用します。
- **動画を保存**　まず動画の「ダウンロード」か「動画全体をダウンロード」を試してください。直接ダウンロードできない場合、保存が許可された動画は「再生しながら保存」で再生した部分だけを保存できます。ページを開いたまま「停止して保存」を押すとライブラリに追加されます。ブラウザから映像と音声の両方を取得できる場合に限ります。
- **字幕**　「ウェブ字幕」で言語、形式、ファイル名を確認し、VTT、SRT、ASS などのリンクをコピーできます。他の動画の字幕も含まれることがあります。リンクをコピーしても自動で読み込んだり翻訳したりはしません。リンクには一時的な認証情報が含まれることがあるので、公開しないでください。
- **見つからないとき**　数秒再生してから一覧を開き直してください。ログインが必要な場合や、リンクの期限が切れた場合、`blob:` の URL しかない場合は、単独での再生やダウンロードができないことがあります。保護された動画は元のページでのみ再生できます。

<details>
<summary>サイトごとに検出ルールを追加する</summary>

「設定 → ブラウザ → ウェブ動画スクリプト」で新規作成するか、[サンプル](native/resources/web/example.js)を読み込みます。動画の URL が `data-video-url` にある場合は `detectVideos(api)` で属性を読み取り、標準の検出結果も残すには `api.defaults` を含めます。字幕には `detectSubtitles(api)` を使います。指定した HTTPS ホストでのみ動作します。信頼できるスクリプトだけを有効にしてください。

</details>

<a id="subtitles"></a>

## 💬 聞き取れなかったら、その一文をタップ

たとえば画面の *Does it still light up?* というセリフ。ライブラリのプレーヤーでその行をタップすると、同じ場面に戻れます。前後の会話を確認し、一文だけ訳し直してから元に戻すこともできます。

| やりたいこと | 使える機能 |
| --- | --- |
| 会話の流れを訳に反映する | 参照する直前のセリフの数、文体、翻訳指示をローカル・クラウドの両方で調整できます。 |
| 字幕を比べる | 埋め込み字幕と端末で作成した字幕を切り替えられます。再生成しても以前の修正は別のバージョンに残ります。 |
| 好きなセリフを残す | 一文を検索・コピーしたり、字幕を SRT や ASS で書き出したりできます。 |
| シリーズの続きを見る | 話数の整理、カバー変更、続きからの再生に対応。直接リンクや一部の HLS オンデマンド動画はダウンロード中も再生できます。 |

表示言語は簡体字中国語、英語、日本語から選べます。音声の言語と翻訳先は個別に設定できます。一部の埋め込み画像字幕は表示できますが、OCR や焼き込み字幕の認識には対応していません。

<a id="privacy"></a>

## 🔒 端末の外に送られる情報

**初期設定では端末内で翻訳します。** クラウド翻訳を有効にした場合、選択したサービスに字幕の原文、直前の文脈、翻訳指示、リクエストのパラメーターが送られます。翻訳のために動画、音声、声紋を送信することはありません。

診断ログは設定から手動で書き出せます。自動送信はされません。不具合を報告する際は添付内容を確認し、端末名、OS のバージョン、再現手順をお知らせください。

<a id="project"></a>

## 🧭 プロジェクト構成

| 場所 | 主な役割 |
| --- | --- |
| [`android/…/kotolia/`](android/app/src/main/kotlin/com/siulyn/kotolia/) | Kotlin で実装した Android 版。画面は Compose、再生は Media3、ブラウザは WebView を使用します。 |
| [`ios/Kotolia/`](ios/Kotolia/) | Swift で実装した iOS 版。SwiftUI、AVPlayer、WKWebView を使用します。 |
| [`native/resources/web/`](native/resources/web/) | 共通スクリプト。[`media.js`](native/resources/web/media.js) でリソースを検出し、[`inline.js`](native/resources/web/inline.js) でページ内に操作ボタンを表示します。 |
| [`native/src/`](native/src/) | C++17 の共通コア。音声のデコード、推論、字幕のバージョン管理、HLS、データベース移行を担当します。 |
| [`native/tests/`](native/tests/) | 共通コアの回帰テスト、ブラウザ用のテストページ、翻訳リソースの検査。 |

たとえば `media.js` が検出した字幕トラックは、[Android](android/app/src/main/kotlin/com/siulyn/kotolia/browser/WebVideoDialog.kt) と [iOS](ios/Kotolia/Browser/BrowserVideos.swift) の各画面に表示されます。音声から字幕を作るときは、各クライアントが取得した音声を共通コアで処理します。モデルは必要に応じてダウンロードします。バージョンとハッシュ値は[モデル一覧](native/resources/MODELS_MANIFEST.json)をご覧ください。

<a id="build"></a>

## 🛠️ ソースからビルドする

macOS に Python 3、CMake 3.22 以上、Make、Bash、curl、shasum、Xcode Command Line Tools を用意してください。初回ビルド時に[依存ライブラリ](native/scripts/deps.py)と [FFmpeg のソース](native/scripts/ffmpeg.lock)をダウンロードします。

| 対象 | 追加で必要なもの | リポジトリのルートで実行 |
| --- | --- | --- |
| Android デバッグ APK（arm64） | JDK 21、SDK 36、NDK 28.2.13676358、環境変数 `ANDROID_HOME` | `make android` |
| 複数 ABI 対応 APK と Android Lint | 同上 | `make android-all` |
| iOS シミュレータ | Apple Silicon、Xcode、XcodeGen | `make ios-simulator` |
| iOS 実機向けビルド（未署名） | Xcode、XcodeGen | `make ios-device` |

v0.1.1 から、[リリースページ](https://github.com/QRICHQ/Kotolia/releases)で Android APK と未署名の iOS IPA を配布します。IPA はインストール前にご自身で署名してください。「設定 → Kotolia について → アップデートを確認」で GitHub に問い合わせ、新しいバージョンがあればリリースページを開けます。自動ダウンロードは行いません。正式版のみを通知します。

APK は `android/app/build/outputs/apk/debug/app-debug.apk` に出力されます。通常のデバッグ版とリリース版は同じアプリ ID を使うため、上書きする前に署名を確認し、データをバックアップしてください。

<details>
<summary>自分の iPhone で実行する</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

Xcode で Kotolia ターゲットを選び、Signing & Capabilities で自動署名を有効にします。自分の Team と一意の Bundle Identifier を設定してください。iPhone を接続し、必要に応じてデベロッパモードを有効にしてから、端末を選んで ⌘R を押します。プロジェクトを再生成するとローカルの署名設定は上書きされます。

</details>

## 🧪 テストと拡張

環境の準備や不具合の報告、変更の提出については[貢献ガイド](CONTRIBUTING.md)をご覧ください。

- ブラウザテストには Node.js 22 を使います。初回は `npm ci --ignore-scripts` と `npm run install-browser` を実行してください。
- `make check` で書式、翻訳リソース、ブラウザの動作を確認します。`make test` は共通コアのテストも実行するため、libx264 と libopus に対応した `ffmpeg` が必要です。
- `make test-android` と `make test-ios` は、起動中の arm64 エミュレータまたはシミュレータでコアをテストします。
- `python3 native/tests/localization.py` で言語リソースを検査できます。

## 📄 ライセンスとブランド

Kotolia 独自のコードと文書には [Apache License 2.0](LICENSE) が適用されます。再配布時は該当する[帰属表示](NOTICE)を維持してください。個人利用や内部テストでは元の名称とアイコンを使用できます。独自のビルドを公開する際は、[ブランドの使用方針](TRADEMARKS.md)に従い、独自のブランドを使うか、事前に書面で許可を得てください。[依存ライブラリ](native/licenses/README.md)と[モデルの重み](native/resources/MODELS_MANIFEST.json)にはそれぞれのライセンスが適用されます。

## ⭐ スター数の推移

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="Kotolia の GitHub スター数の推移" width="800">
    </picture>
  </a>
</p>
