<div align="center">
  <h1>Kotolia</h1>
  <img src="assets/readme/hero-ja.png" width="100%" alt="再生ボタンの上でウインクする Kotolia のマスコット。隣にライブラリと二言語字幕の画面、下に字幕のタイムライン">
  <p><strong>字幕のない動画に、スマホの中で二言語字幕を</strong></p>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <a href="README.en.md">English</a> &nbsp;·&nbsp; <strong>日本語</strong></p>
  <p>
    <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-167D55?logo=android&amp;logoColor=white">
    <img alt="iOS 16.4+" src="https://img.shields.io/badge/iOS-16.4%2B-24292F?logo=apple&amp;logoColor=white">
    <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/License-Apache_2.0-6B50B6"></a>
    <a href="https://github.com/QRICHQ/Kotolia/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/QRICHQ/Kotolia?style=flat&amp;logo=github&amp;label=Stars&amp;color=E6A419"></a>
    <a href="https://github.com/QRICHQ/Kotolia/releases"><img alt="GitHub Releases の添付ファイルの累計ダウンロード数" src="https://img.shields.io/github/downloads/QRICHQ/Kotolia/total?style=flat&amp;label=Downloads&amp;color=16866B"></a>
  </p>
  <p>
    <a href="#start">はじめかた</a> ·
    <a href="#offline">オフライン字幕</a> ·
    <a href="#browser">ウェブ動画の字幕</a> ·
    <a href="#library">NAS とライブラリ</a> ·
    <a href="#models">モデル</a> ·
    <a href="#privacy">プライバシー</a> ·
    <a href="#limits">制限事項</a> ·
    <a href="#build">ビルド</a> ·
    <a href="CHANGELOG.md">更新履歴</a>
  </p>
</div>

```srt
1
00:00:01,000 --> 00:00:04,000
Does it still light up?
今でも光るのかな？
```

字幕がない？ **Kotolia** にまかせて！ ( •̀ᴗ•́ )و

Android と iOS で動く動画プレーヤーです。端末内でセリフを文字に起こして翻訳し、二言語の字幕を映像に重ねて表示します。モデルをダウンロードしておけば、端末内の動画には**機内モードでも字幕を付けられます**。

スマホの中の動画はもちろん、NAS やメディアサーバーの動画、内蔵ブラウザで再生中のウェブ動画にも使えます。

<table>
  <tr>
    <th width="25%">ライブラリ</th>
    <th width="25%">二言語字幕</th>
    <th width="25%">ウェブページ内で再生</th>
    <th width="25%">一文ずつ修正</th>
  </tr>
  <tr>
    <td><a href="assets/screenshots/library.png"><img src="assets/screenshots/library.png" width="100%" alt="大きなカバーに前回見ていた場面の二言語字幕を重ねたライブラリ画面"></a></td>
    <td><a href="assets/screenshots/bilingual.png"><img src="assets/screenshots/bilingual.png" width="100%" alt="灯台の映像に中英字幕を表示し、再生中のセリフを一覧で強調"></a></td>
    <td><a href="assets/screenshots/browser.png"><img src="assets/screenshots/browser.png" width="100%" alt="オーロラの動画と右上の CC ボタン"></a></td>
    <td><a href="assets/screenshots/line-actions.png"><img src="assets/screenshots/line-actions.png" width="100%" alt="字幕の編集、音声の再認識、一文の再翻訳を選べるメニュー"></a></td>
  </tr>
</table>

<sub>iPhone 18 Pro シミュレータで撮影。自作の動画、ローカルのデモページ、用意したセリフを使用しています。クリックで拡大できます。</sub>

<a id="start"></a>

## 👋 はじめまして、まずは3ステップ

> 「先にモデルを運び込んでね。あとは圏外でも働けるよ。」

1. **インストール**　Android 7.0 以降の arm64 端末では、[リリースページ](https://github.com/QRICHQ/Kotolia/releases/latest)から APK をダウンロードします。iOS 16.4 以降では、同じページの未署名 IPA にご自身で署名するか、[ソースからビルド](#build)してください。
2. **モデルのダウンロード**　「設定 → モデルとサービス」でおすすめセットをダウンロードします。約 1.5 GB あるため、Wi-Fi の利用をおすすめします。
3. **動画を開く**　ライブラリの **＋** から動画を追加し、再生中に字幕ボタンをタップして字幕を生成します。

動画の言語は自動検出、日本語、英語から、翻訳先は簡体字中国語、繁体字中国語、英語、日本語から選べます。表示言語は簡体字中国語、英語、日本語に対応し、字幕の言語とは別に設定できます。

<a id="offline"></a>

## 🎧 スキル1：オフラインで文字起こしと翻訳

> 「機内モード？ 平気だよ、スマホの中に住んでるから。」

- **見ている場所から始める**　40 分の位置に移動すると、その付近のセリフを先に認識して翻訳し、前の部分は後から補います。
- **既存の字幕を活かす**　動画に埋め込まれたテキスト字幕を優先します。翻訳先の言語だと明示された字幕は翻訳し直しません。
- **いつでも中断できる**　作成済みの字幕は残り、後で続きから再開できます。
- **重なった声の分離を試みる**　「設定 → 字幕と翻訳」で「重なった声を分離」をオンにすると、二人が同時に話した部分をできるだけ二つの字幕に分けます。区別できない場合は一つにまとめます。

### ✏️ 聞き間違えたら、その一文だけやり直し

字幕をタップすると、その場面に戻ります。聞き取りが怪しい一文だけを認識し直したり、指示を添えて訳し直したりできます。気に入らなければ元に戻せます。

字幕を再生成すると新しいバージョンとして保存されるため、以前の修正は失われません。翻訳スタイル、参照する前の字幕の行数、翻訳指示も調整できます。仕上げた字幕は SRT や ASS で書き出せます。

<a id="browser"></a>

## 🌐 スキル2：ウェブ動画を見ながら翻訳

<img src="assets/screenshots/home.png" width="190" align="right" alt="検索欄にマスコットが寄りかかるブラウザのスタートページ">

> 「ウェブも担当だよ。先に全部ダウンロードしなくて大丈夫。」

内蔵ブラウザで動画のページを開き、プレーヤーの字幕ボタンをタップします。サイトの字幕があればそれを表示し、なければ音声から生成します。**⋯ → 再生しながら字幕を生成** からも始められます。全画面でも元のページのまま再生でき、先に動画全体をダウンロードする必要はありません。

ウェブプレーヤーはジェスチャにも対応しています。左側の上下スワイプで明るさ、右側で音量、左右のスワイプで再生位置を調整し、長押しで一時的に早送りできます。

<a id="media"></a>

### 🔍 ページに隠れた動画を見つけ出す

見たい動画を再生してから、下部の「ウェブ動画」をタップします。プレーヤー、字幕トラック、最近読み込んだリソースをまとめて調べ、再生中の動画を示し、重複するリンクを整理します。

- MP4、WebM、MKV、HLS（`.m3u8`）などのリンクを検出します。対応するオンデマンド動画では、画質の選択、Kotolia での再生、ダウンロードができます。
- 「すべてのリソース」でウェブ字幕の言語と形式を確認し、リンクをコピーできます。一時的な認証情報を含むことがあるため、リンクは公開しないでください。
- 何も表示されないときは、数秒再生してから開き直してください。

<details>
<summary>サイトごとに検出ルールを追加する</summary>

「設定 → ブラウザ → ウェブ動画スクリプト」で新規作成するか、[サンプル](native/resources/web/example.js)を読み込みます。`detectVideos(api)` は動画を、`detectSubtitles(api)` は字幕を返します。`api.defaults` を含めると標準の検出結果も残ります。スクリプトはホスト名が完全に一致する HTTPS ページでのみ動作し、そのページのログイン中の内容にもアクセスできます。内容を確認したものだけを有効にしてください。

</details>

<a id="library"></a>

## 🗄️ スキル3：NAS やメディアサーバーに直接つながる

> 「見るだけ。サーバーのファイルは1バイトも変えないよ。」

v0.1.5 以降では、「ライブラリ → ＋ → サーバーに接続」からサーバー上の動画を閲覧、検索、再生、ダウンロードできます。接続は読み取り専用で、サーバー上のファイルは変更しません。

| 種類 | 対応 |
| --- | --- |
| メディアサーバー | Jellyfin、Emby、Plex（アクセストークンを使用）、DLNA / UPnP |
| ファイル共有 | SMB 2/3、WebDAV、SFTP（初回接続時にホストのフィンガープリントを確認）、NFSv3 |

動画をシリーズにまとめたり、カバーを変えたり、お気に入りに追加したり、続きから再生したりできます。ダウンロードは順番待ちになり、再生中の動画が優先されます。直接リンクと一部の HLS オンデマンド動画は、ダウンロードしながら視聴できます。

<a id="models"></a>

## 🎒 装備：端末内モデル

> 「必要なものだけどうぞ。ひとつずつ指紋を確認してるよ。」

必要なものだけをダウンロードし、[モデル一覧](native/resources/MODELS_MANIFEST.json)の SHA-256 で検証します。

| 用途 | モデル | ダウンロード容量 |
| --- | --- | --- |
| 音声区間の検出 | Silero VAD | 1 MB 未満 |
| 音声認識 | SenseVoice Small INT8 | 163 MB |
| 翻訳（標準） | Tencent Hy-MT3 1.8B Q4 | 1.35 GB |
| 翻訳（任意） | Qwen3.5 0.8B / 2B / 4B Q4 | 0.53 / 1.28 / 2.74 GB |
| 重なった声の分離（任意） | pyannote 3.0、CAM++、Conv-TasNet | 合計約 55 MB |

翻訳モデルの代わりにクラウド翻訳も使えます。DeepSeek Flash のプリセットがあり、ほかの OpenAI 互換サービスにも対応しています。API キーはご自身で用意してください。音声認識は常に端末内で行います。

<a id="privacy"></a>

## 🤫 秘密は守ります

> 「何を見たかは、ふたりだけの秘密。」

**初期設定では、音声認識も翻訳も端末内で行います。** クラウド翻訳を有効にすると、選択したサービスに字幕の原文、参照する前の字幕、翻訳指示、リクエストのパラメーターが送られます。動画、音声、声紋は送られません。API キーは iOS ではキーチェーン、Android では Keystore で保護します。

診断ログは手動で書き出したときだけアプリの外に出ます。自動送信はしません。

<a id="limits"></a>

## 🙈 できないこともあります

> 「聞き間違えたときは、やさしくしてね。」

- 音声認識と翻訳には誤りが含まれることがあります。重要な内容は元の音声で確認してください。
- ウェブ動画の字幕生成には、サイトの音声を読み取れる必要があります。ライブ配信の字幕には遅れが生じます。
- 保護された動画は元のページでのみ再生できます。ログインが必要な場合、リンクの期限が切れた場合、`blob:` の URL しかない場合は、単独での再生やダウンロードができないことがあります。
- 一部の埋め込み画像字幕は表示できますが、OCR や焼き込み字幕の認識には対応していません。

<a id="project"></a>

## 🔧 中をのぞいてみる：しくみ

各アプリはそれぞれのプラットフォームのネイティブ技術で作られ、C++17 のコアを共有しています。

<p align="center"><img src="assets/readme/how-ja.png" width="100%" alt="手描きの構成図：スマホ、NAS、ウェブの動画が C++17 共通コアに入り、デコード、音声区間の検出、文字起こし、翻訳を経て字幕のバージョン管理に保存され、iOS と Android のプレーヤーやファイル書き出しに渡る。クラウド翻訳は任意で、送るのは文字だけ"></p>

| ディレクトリ | 内容 |
| --- | --- |
| [`android/`](android/app/src/main/kotlin/com/siulyn/kotolia/) | Kotlin、Jetpack Compose、Media3 |
| [`ios/`](ios/Kotolia/) | Swift、SwiftUI、AVPlayer |
| [`native/src/`](native/src/) | 共通コア。デコード、推論、字幕のバージョン管理、HLS、データベースを担当 |
| [`native/remote/`](native/remote/) | Go で書かれた、NAS とメディアサーバー用の読み取り専用アダプター |
| [`native/resources/web/`](native/resources/web/) | 共通のウェブスクリプト。動画の検出とページ内の操作ボタンを担当 |
| [`native/tests/`](native/tests/) | コアの回帰テスト、ブラウザテスト、翻訳リソースの検査 |

<a id="build"></a>

## 🛠️ ソースからビルドする

macOS に Python 3、Go 1.26.4 以上、CMake 3.22 以上、Xcode Command Line Tools を用意してください。初回ビルド時に[依存ライブラリ](native/scripts/deps.py)と [FFmpeg のソース](native/scripts/ffmpeg.lock)をダウンロードします。

| 対象 | 追加で必要なもの | コマンド |
| --- | --- | --- |
| Android デバッグ APK（arm64） | JDK 21、SDK 36、NDK 28.2.13676358、環境変数 `ANDROID_HOME` | `make android` |
| 複数 ABI 対応 APK と Lint | 同上 | `make android-all` |
| iOS シミュレータ | Apple Silicon、Xcode、XcodeGen | `make ios-simulator` |
| iOS 実機向け（未署名） | Xcode、XcodeGen | `make ios-device` |

APK は `android/app/build/outputs/apk/debug/app-debug.apk` に出力されます。デバッグ版とリリース版はアプリ ID が同じで署名が異なるため、互いに上書きインストールできません。アンインストールするとアプリのデータが消えるので、先にバックアップしてください。

<details>
<summary>自分の iPhone で実行する</summary>

```sh
make ios-project
KOTOLIA_JOBS=1 native/scripts/build.sh ios-device
open ios/Kotolia.xcodeproj
```

Xcode で Kotolia ターゲットを選び、Signing & Capabilities で自動署名を有効にします。自分の Team と一意の Bundle Identifier を設定してください。iPhone を接続し、必要に応じてデベロッパモードを有効にしてから ⌘R を押します。プロジェクトを再生成すると、ローカルの署名設定は上書きされます。

</details>

## 🤝 開発に参加する

不具合の報告、翻訳の改善、コードの提供を歓迎します。まず[貢献ガイド](CONTRIBUTING.md)をご覧ください。提出前に次の簡易チェックを実行してください。Node.js 22 が必要です。

```sh
npm ci --ignore-scripts
npm run install-browser
make check
```

`make test` では共通コアのテストも実行します。libx264 と libopus に対応した `ffmpeg` が必要です。

## 📄 ライセンス

ソースコードと文書には [Apache License 2.0](LICENSE) が適用されます。再配布時は[帰属表示](NOTICE)を残してください。[依存ライブラリ](native/licenses/README.md)と[モデルの重み](native/resources/MODELS_MANIFEST.json)には、それぞれのライセンスが適用されます。

Kotolia の名称、ロゴ、アイコンは Apache 2.0 の対象外です。個人でのビルドや内部テストではそのまま使えますが、独自のビルドを公開する際はご自身のブランドを使用してください。詳しくは[ブランドの使用方針](TRADEMARKS.md)をご覧ください。

## ⭐ スター数の推移

<p align="center">
  <a href="https://www.star-history.com/?repos=QRICHQ%2FKotolia&amp;type=date&amp;legend=top-left">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left&amp;theme=dark">
      <img src="https://api.star-history.com/chart?repos=QRICHQ/Kotolia&amp;type=date&amp;legend=top-left" alt="Kotolia の GitHub スター数の推移" width="800">
    </picture>
  </a>
</p>
