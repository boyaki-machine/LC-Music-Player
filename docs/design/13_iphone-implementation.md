# iPhone版の実装設計

[設計書一覧](../README.md)に戻る。

本書は、iPhone版のアプリの構成と、macOS版と共用する部分のOSごとの分け方を記述する。画面の仕様は[UI・UX設計](01_ui-ux-design.md#6-iphone版の画面)に、ビルドの手順は[ビルド・配置手順](../build-and-deploy.md#iphone版)に記載する。

## 1. 概要

- iPhone版は、macOS版と同じSwiftパッケージのライブラリ（LibraryCore・PlayerUI・PlaybackCoreと、それらが依存するCoreモジュール）を使う。再生・解析・前処理・測定キャッシュ・ライブラリ・画面の部品は共通のソースである。
- iOSだけの部分は、Xcodeプロジェクト`iOS/LCMPiOS.xcodeproj`のアプリ（`iOS/LCMPiOS/`）に置く。アプリの入口、音声セッション、ロック画面の操作、書類の選択、画面の向きに応じた配置を受け持つ。
- ホーム画面のウィジェットは、同じプロジェクトのウィジェット拡張（`iOS/LCMPWidgets/`）に置く。アプリと拡張の両方で使うApp Intentsは`iOS/Shared/`に、記号・配置・状態は、パッケージのControlSurfacesモジュールに置く。ロック画面とDynamic IslandはiOSの「再生中」に任せ、ライブアクティビティは使わない。
- 対象はiOS 26以降のiPhoneとする。

## 2. 要件

- 共用部分のmacOSでの動作・寸法・テストの結果を変えない。
- 画面を閉じても、他のアプリに切り替えても、ロックしても再生を続ける。
- 電話や他のアプリの音声で中断されたら一時停止し、自動では再開しない。
- ロック画面・コントロールセンター・Dynamic Islandの「再生中」とウィジェットには、曲名・経過時間を出さない。
- ウィジェットのボタンは、アプリがバックグラウンドにあっても、終了していても動く。
- App Groupを使えない署名（無料の個人チーム）でも、ビルドと署名が通り、ウィジェットの操作が動く。
- ファイルアプリに出る場所（このiPhone内・iCloud Drive・OneDrive等のファイル提供元）の音源と、「ミュージック」のライブラリの曲を、コピーせずに参照する。
- バックグラウンドでは描画と解析の購読を止める。

## 3. 方式

### OSごとの分け方

共用のソースは、OSに依存する箇所だけを`#if os(macOS)`／`#if os(iOS)`で分ける。

| 箇所 | macOS | iOS |
| --- | --- | --- |
| 音源のブックマーク（`BookmarkFileReferences`） | 読み取り専用のsecurity-scoped bookmark | オプションなしのブックマーク（選択時のアクセス権を暗黙に持つ） |
| 「ミュージック」のライブラリ（`SystemMediaLibrary`） | なし（ライブラリの曲は参照切れ） | `MPMediaQuery`でpersistent IDから曲を探す |
| 出力の変化の監視（`PlaylistOutputObserver`） | Core Audio HALの既定出力・サンプルレート・ストリーム構成 | `AVAudioSession`の経路変更の通知 |
| 入力部品（シーク・音量・行の操作・クリック・ツールチップ等） | AppKitの`NSViewRepresentable`（`NativeControls.swift`ほか） | 同じ型名と引数の部品（`TouchControls.swift`。行のクリックと並べ替えはUIKitの`UIViewRepresentable`） |
| ライセンスの表示 | 専用のウィンドウ（`AcknowledgementsWindowController`） | シート（`AcknowledgementsSheet`） |
| Escapeで閉じる | `onExitCommand` | ハードウェアキーボードのEscape（`onKeyPress`） |
| 設定の説明文 | キーボードショートカットの説明を出す | ショートカットの説明は出さない |
| アプリの入口（`LCMPApp`） | AppKitのアプリとウィンドウ | 何もしない入口（iPhoneのアプリは`iOS/LCMPiOS/`） |

### 画面の枠

メイン画面の大きさは、環境値`playerFrame`で決める。macOSのウィンドウ（360×210pt）を基準とし、iPhoneの枠はこれから求める。

| 枠 | 使う場面 | 寸法 |
| --- | --- | --- |
| `window` | macOSのウィンドウ | 可視化144pt、操作部66pt、ボタンの間隔9pt、角丸12pt、周波数の文字9pt |
| `card` | iPhoneの縦置き | 幅/360の倍率で`window`の寸法を拡大（1倍未満にはしない）、角丸18pt |
| `fullScreen` | iPhoneの横置き・拡張を閉じたとき | 可視化は残りの高さ全部、操作部84pt、ボタン56pt（記号24pt）、ボタンの間隔は安全領域の幅から最大48pt、角丸なし、文字16pt。背景は画面の端まで、中身は安全領域の内側、上に10ptの余白 |
| `panel` | iPhoneの横置き・拡張の横 | 可視化は残りの高さ全部、操作部76pt、ボタン52pt（記号21pt）、ボタンの間隔は幅から最大48pt、角丸18pt、文字13pt |

- 音量バーの位置は、6つのボタンのうち5つ目（音量）の上になるよう、ボタンの間隔から求める。
- 拡張画面の文字は、macOSの指定の大きさに3ptを足して表示する（`Font.ui`）。
- iOSのシークバーは、指で操作しやすいよう高さ36ptとする。

### iOSのアプリ

| 型 | 受け持つこと |
| --- | --- |
| `LCMPiOSApp`・`AppModel` | PlaybackController・LibraryController・PlayerPresentationの所有、起動時の復元、画面の状態に応じた描画と解析の停止・再開、`lcmp://extension`で拡張画面を開く |
| `AudioSessionController` | 音声セッションの区分、中断の処理、ロック画面・コントロールセンターの操作と「再生中」の表示 |
| `RootView` | 画面の向きと拡張の開閉に応じた配置、書類の選択・書き出し、ライブラリの曲の選択、ライセンスのシート |
| `MusicLibraryPicker` | `MPMediaPickerController`による曲の選択と、ライブラリへのアクセスの許可 |
| `ControlSurfaceController` | App Groupがあるとき、再生の状態を共有の状態へ書き、ウィジェットを再読み込みする |
| `SystemVolumeSlider` | 出力デバイスごとの音量を戻すため、非表示の`MPVolumeView`のスライダーでシステム音量を設定する（公開のAPIがないため。画面には置かないので、音量ボタンのシステムの表示は残る） |

### ウィジェット拡張と共用の部分

| 置き場 | 型 | 受け持つこと |
| --- | --- | --- |
| ControlSurfaces（パッケージ） | `TransportState`・`TransportCommand` | ウィジェットに見せる3つの状態（再生中・一時停止・停止）と5つのボタン |
| | `SharedTransportStore` | App Groupの共有の状態の読み書き。App Groupの権利がなければ状態は不明（nil） |
| | `MeterMark`・`TransportGlyph`・`SmallWidgetLayout`・`MediumWidgetLayout` | 記号と配置。各記号をボタンにする方法は呼び出し側が渡す |
| PlayerUI（パッケージ） | `TransportState.init(_:)` | 再生の状態からの対応 |
| `iOS/Shared/`（アプリと拡張） | `PlayPauseIntent`ほか4つのApp Intents、`ControlSurfaceButton` | ボタンの操作、記号をIntentかリンクのボタンにする |
| `iOS/LCMPWidgets/`（拡張） | `PlayerWidget` | ウィジェット（小・中）の構成 |

## 4. 実装

### 音声セッションとバックグラウンド再生

- Info.plistの`UIBackgroundModes`に`audio`を入れる。音声セッションの区分は`.playback`、方針は`.longFormAudio`とし、消音スイッチの状態にかかわらず鳴らす。
- 再生を始めたときにセッションを有効にし、停止したときに他のアプリへ知らせて無効にする。曲の自然な終わりでは無効にしない（次の曲が続くため）。
- 中断の始まりで、再生中なら一時停止する。中断の終わりでは再開しない。
- 出力の機器が変わると（ヘッドホンの抜き差し・Bluetoothの接続と切断）、macOSと同じくその位置で一時停止する。形式（サンプルレート等）が変わる場合はAVAudioEngineの構成変更で、変わらない場合は経路の変更の通知で判定する。セッションは手放さず、再開すると新しい経路で同じ位置から再生する。同じ機器のまま経路の通知が来た場合は再生を続け、可視化の出力遅延だけを取り直す（次の節）。
- 画面がアクティブでないとき（バックグラウンド・ロック）は、`visualizationVisible`を偽にし、解析の設定を外す。再生は続ける。
- 画面が消えると、iOSは1回のレンダーを1024フレームから4096フレームに増やす（スピーカー・48kHzの実機で確認。`AVAudioSession.ioBufferDuration`は21.3msのまま変わらない）。iOSのAVAudioEngineは、開始時から全ノードの`maximumFramesToRender`を4096にしているので、処理は失敗しない。macOSのエンジンは開始時のIOバッファに合わせた上限にし、再生中にIOバッファが大きくなると、通知なしに音が止まる（通常の使い方では起きない）。先読みの長さは[単曲再生の実装設計](02_playback-implementation.md#pcmの供給と再生グラフ)のとおり。
- 同じとき、`LibraryController.isInBackground`を真にし、前処理のCPUの使用を1コアの半分までに抑え、曲の地図を前面に戻るまで作らない（[前処理の実装設計](04_preprocessing-implementation.md)）。iOSは、音楽を再生しているアプリでも、バックグラウンドで60秒のあいだにCPUの80%を使うと終了させる（解析データに`cpu_resource_fatal`が残る）。

### 出力遅延の取り方

可視化は「レンダーのhost時刻＋出力遅延」を推定提示時刻とし、音に合わせて表示する（[解析の実装設計](07_analysis-implementation.md)・[可視化の実装設計](08_visualization-implementation.md)）。利用者の機器（スピーカー・有線・各社のBluetoothイヤホン）は様々なので、特定の機器に合わせた補正値は持たず、OSが報告する遅延をそのまま使う。

- 出力遅延は、観測ノードの`outputPresentationLatency`だけを使う。iOSでは、この値は`AVAudioSession.outputLatency`と同じで、Bluetoothの経路の遅延を含む。セッションの値を足すと二重に数えるので足さない。
- iPhoneの実機での報告値は次のとおりだった。どちらの経路でも、全ノードの`outputPresentationLatency`とセッションの`outputLatency`は一致した。

| 経路 | 出力遅延 | IOバッファ | host時刻の先行（呼び出し時点から） |
| --- | --- | --- | --- |
| スピーカー（48kHz） | 15.8ms | 21.3ms | 約24.2ms |
| Bluetooth A2DP（44.1kHz） | 240.6ms | 23.2ms | 約23.1ms |

- レンダー通知のhost時刻はIOバッファ約1回分先を指し、macOSと同じ意味である。よって推定提示時刻の求め方はmacOSと共通にできる。
- 経路が変わったときは`OutputLatencyTracker`が`AVAudioSession.routeChangeNotification`を受けて遅延を読み直し、0.5ms以上変わっていれば`AnalysisSession.updateOutputLatency(_:)`で差し替える。不正な値（非有限・負・2秒以上）は使わない。機器が変わると再生は一時停止し、再開したときに新しいエンジンで取り直す。macOSでは既定の出力機器の変更が構成変更になり一時停止するので、通知は受けない。
- DEBUG版では、`AudioEngineBackend.recordsLatency`（iPhoneのアプリが起動時に有効にする。UIテストの専用ライブラリでは`-LCMPLatencyProbe YES`のときだけ）で、再生の開始・3秒ごと・経路の変更のたびに、各ノードの遅延・セッションの`outputLatency`・`ioBufferDuration`・サンプルレート・経路の種類・使っている遅延・host時刻の先行（p50・最小・最大）を`Library/Caches/lcmp-latency.jsonl`へ1行ずつ書く。曲名や機器名は書かない。`xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier <bundle ID> --source Library/Caches/lcmp-latency.jsonl`で取り出せる。

### ロック画面の操作

- `MPRemoteCommandCenter`の再生・一時停止・切り替え・停止・次の曲・前の曲を、LibraryControllerの操作へつなぐ。再生と切り替えは`LibraryController.canPlay`で受け付け、起動直後の先読みが確定する前や失敗した後でも、現在の曲を準備して再生する。再生位置の変更と早送り・早戻しは無効にする。
- バックグラウンドへの移行（`scenePhase`がactive以外、画面のロックを含む）で、現在の曲の再生位置を保存する。アプリの切り替え画面からの終了で届く`UIApplication.willTerminateNotification`では、Macの終了処理と同じく`LibraryController.shutdown()`を呼んで保存する。iOSはサスペンド中の終了・CPUやメモリの制限による終了を通知しないので、再生中はライブラリが5秒ごとにも保存する（[ライブラリの実装設計](03_library-implementation.md)）。
- `MPNowPlayingInfoCenter`には、タイトル「LC Music Player」、アートワークとしてアプリのアイコン、再生速度（再生中1・一時停止0）だけを渡す。長さと経過時間は渡さず、経過時間のバーを出さない。アプリのアイコンは画像として読めないため、同じ画像をアセット`NowPlayingArtwork`として持つ。

### ウィジェット

- ボタンのApp Intentsは`AudioPlaybackIntent`に準拠させ、アプリと拡張の両方でコンパイルする。iOSはこれらをアプリのプロセスで実行し、アプリが終了していればバックグラウンドで起動する。アプリは起動時に受け口（`TransportIntentHandler`）を登録し、メイン画面の同じボタンと同じLibraryControllerの操作を呼ぶ。
- メニュー（☰）は`lcmp://extension`へのリンクとし、アプリを開いて拡張画面を表示する。

### URLスキーム

`lcmp://`はどのWebページ・アプリからも開けるため、受け付ける値を`AppLink`（ControlSurfaces）に一覧で持ち、完全に一致するURLだけを受け付ける。一覧にないURLは、既知の値にパス・クエリ・フラグメント・ユーザ・ポートが付いたもの、大文字小文字の違うものを含めて何もしない。

| URL | 動作 |
| --- | --- |
| `lcmp://extension` | アプリを開き、拡張画面を表示する（表示中なら何もしない） |

値を足すときは、次の条件をすべて満たすものに限る。

- 画面を開く・表示を切り替えるだけで、ライブラリ・プレイリスト・設定・音量を変えない。
- 再生・停止・曲の切り替え・削除・書き出しなどの操作をしない（ウィジェットの再生の操作はApp Intentsで行う）。
- URLに含まれる値をファイルのパス・検索語・音源の識別子として使わない。パラメータを取らない。
- 何度開かれても結果が同じで、利用者の情報（曲名・パス・状態）をアプリの外へ返さない。
- `AppLinkTests`の一覧の検査を更新し、未知の値で何も起きないことを引き続き確かめる。
- ウィジェットのタイムラインは状態が変わるまで更新しない（`.never`）。App Groupがあるときだけ、`ControlSurfaceController`が状態を共有のUserDefaultsへ書いてウィジェットを再読み込みする。再生の状態の`ready`（曲の選択・切り替えの途中）は表示を変えず、停止は0.6秒続いたときだけ反映する。曲の自然な終わりから次の曲へ移る間に光が消えないようにし、再読み込みの回数も抑えるためである。App Groupがないときはウィジェットは状態を知らず、切り替えの記号を出す。
- ライブアクティビティ（ActivityKit）は使わない。iOSの仕様でロック画面への表示が必ず伴い、システムの「再生中」と二重になるためである。Dynamic Islandには、音声を再生しているアプリとしてシステムの「再生中」が出る。
- App Groupは、ビルド設定`LCMP_APP_GROUP_ENABLED`が`YES`のときだけ権利（`iOS/AppGroup.entitlements`）を付ける。既定は`NO`で、App Groupを使えない無料の個人チームでもそのまま署名できる。グループ名は`group.$(LCMP_BUNDLE_ID)`で、アプリと拡張のInfo.plistの`LCMPAppGroup`に入れる。

### 書類の選択

- ファイル・フォルダ・プレイリストの選択には、1つの`fileImporter`を使い、開く目的（ファイル・フォルダ・修復・プレイリスト）で受け付ける種類を変える。ファイルは対応する拡張子の種類、フォルダは`.folder`、プレイリストはM3U8とする。
- 選んだURLは、macOSと同じくLibraryControllerの登録・修復・読み込みに渡す。登録はアクセスを開始してから行い、フォルダの中の音源ごとにブックマークを作る。
- プレイリストの書き出しは、アプリの一時フォルダへM3U8を書き、`fileMover`で利用者の選んだ場所へ移す。一時フォルダの外にあるファイルは、書き込む前にアラートで書き方（ファイル名だけ・フルパス）を尋ねる（[M3U8交換](03_library-implementation.md#m3u8交換)）。キャンセルでは一時フォルダを消し、移動の画面を出さない。
- 選択画面は、閉じるときに表示のフラグを偽にしてから結果を渡す。開いた目的（登録・修復・読み込み）は表示のフラグとは別に持ち、結果を受け取るまで残す。

### 「ミュージック」のライブラリ

- 曲の選択は`MPMediaPickerController`で行い、複数選択を許し、iCloudだけの曲とDRM付きの曲を出さない。選んだ曲は、asset URLと曲名を`LibraryController.importMediaItems`に渡す。登録先のプレイリストを指定でき、同じ曲は同じ音源として扱う。
- Info.plistの`NSAppleMusicUsageDescription`で利用目的を示し、初めて選ぶときに許可を求める。許可がないときは、設定を開く案内を出す。
- 再生・測定はファイルと同じく`AudioFileDecoder`（AVAudioFile）で読む。asset URLの拡張子で形式を決める。
- M3U8へはasset URLのまま書き出し、読み込みでも受け付ける。macOSで読み込んだ場合は参照切れになる。
- 測定結果は、ファイルと同じく永続キャッシュに保存し、再起動後も再利用する。識別にはpersistent ID・asset URL・長さ・追加日時を使う（[永続キャッシュ](05_measurement-cache-implementation.md)）。アプリは`MeasurementCacheConfiguration.application`の音源識別のadapterを`MediaLibraryMeasurementSourceIdentity`に差し替える。
- 再生前処理の`SourceFingerprint`は、ファイルの属性を読まず、asset URLそのものを識別にする（asset URLは1つの曲を指す）。
- 音源一覧では、同じアルバムの曲が2曲以上あればアルバムのまとまりに入れる（同じアルバムのファイルとも1つにまとめる）。アルバムは登録の後に`MPMediaItem`のアルバム名・アルバムアーティスト・ディスク番号・トラック番号から判断し、ライブラリに保存する（[アルバムのタグ](03_library-implementation.md#アルバムのタグ)）。それ以外のライブラリの曲は、asset URLが曲ごとに異なっても、1つの「ミュージック」のまとまりに入れる。

### プレイリストの行の操作

- 行のタップ・ダブルタップ・長押しは、行に重ねたUIKitのviewのジェスチャー認識（`UITapGestureRecognizer`・`UILongPressGestureRecognizer`、長押しは0.35秒）で受ける。タップはダブルタップの失敗を待ってから選択として扱う。
- 長押しの成立前に指が動くと、タップと長押しは失敗し、一覧のスクロールが動く。成立した後の指の動きは行の移動として扱い、ウィンドウ座標の縦の移動量を並べ替えに渡す。
- SwiftUIのジェスチャー（長押しの後にドラッグを続ける形。`UIGestureRecognizerRepresentable`で付けた長押しを含む）は、行の上から始めたスクロールを妨げるため使わない。

### 常時表示

- `AlwaysOnDisplay`（PlayerUI）が、利用者の切替と電池の状態から自動ロックを止めるかを決める。止めるのは、オンで、かつ充電中（満充電を含む）か電池残量が30%を超えるときである。電池残量が分からないとき（シミュレータ）は止める。
- `AlwaysOnDisplay.device()`は、オンの間だけ電池の監視を要求し（`BatteryMonitoring`。`UIDevice.isBatteryMonitoringEnabled`はアプリ全体で1つなので、要求が1つでもあれば有効にする）、電池残量と充電状態の通知を受ける。判定が変わったときだけ`UIApplication.isIdleTimerDisabled`を設定する。
- `AppModel`が`PlayerPresentation(alwaysOnDisplay:)`へ渡す。macOS版は渡さないので、表示タブに切替が出ない。

### 画面の回転

- 縦置きと横置きは別のプレイヤーの画面を作るため、回転で画面が入れ替わる。新しい画面が出てから古い画面が消える順序でも描画を止めないよう、`PlayerPresentation`が可視化を表示している画面の数を数え、最後の1つが消えたときだけ描画を止める。

### ビルドの構成

- `iOS/Shared.xcconfig`（Git管理）に共通の設定を置き、Git管理外の`iOS/Local.xcconfig`を任意で読み込む。Team IDはLocal.xcconfigだけに置く。アプリの識別子は`LCMP_BUNDLE_ID`で、既定はmacOS版と同じ`io.github.boyaki-machine.LC-Music-Player`である。別のチームで署名するときは、Local.xcconfigで`LCMP_BUNDLE_ID`を上書きする。ウィジェット拡張・UIテスト・App Groupの識別子は`LCMP_BUNDLE_ID`から作る。
- アプリのソースはファイルシステムと同期するグループで参照し、ファイルの追加でプロジェクトを編集しない。
- Info.plistはビルド設定から生成し、`iOS/LCMPiOS-Info.plist`の項目（バックグラウンドの音声、URLスキーム`lcmp`、App Groupの名前）を合わせる。
- ウィジェット拡張のターゲットは`LCMPWidgets`（バンドルIDは`$(LCMP_BUNDLE_ID).widgets`）とし、アプリに埋め込む。拡張の最後の段では`scripts/ios_resources.py --version-only`がアプリと同じバージョンだけを書き込む。
- 最後のビルドの段で`scripts/ios_resources.py`を実行し、LICENSE/NOTICEを`LCMPLicense/`へ、空の依存の索引を`ThirdPartyLicenses/`へ入れ、Gitの履歴から決めたバージョンをInfo.plistへ書き込む。依存を加えたときは、この段で依存のnoticeも入れる必要があり、スクリプトはPackage.resolvedがあると失敗して知らせる。
- App Storeへの提出のため、アプリとウィジェット拡張のフォルダにプライバシーマニフェスト`PrivacyInfo.xcprivacy`を置く。トラッキングと収集するデータはない。理由の申告が必要なAPIは、アプリがUserDefaults（自身の設定`CA92.1`、App Groupの共有`1C8F.1`）・ファイルの日付（コンテナ内のライブラリのファイル`C617.1`、利用者が選んだ音源の識別`3B52.1`）・起動からの時刻（`mach_absolute_time`による経過時間`35F9.1`）、ウィジェットがUserDefaults（`1C8F.1`）である。アプリのInfo.plistの`ITSAppUsesNonExemptEncryption`は`NO`とする（CryptoKitはハッシュだけに使う）。
- App Store Connectへの書き出しは`iOS/ExportOptions.plist`（`app-store-connect`へのアップロード、自動署名）で行い、バージョンとビルド番号はXcodeに管理させない（`ios_resources.py`がGitから決めた値を使う）。
- パッケージにもmacOS版の実行ファイル`LCMP`があるため、iPhoneのターゲットとスキームの名前は`LCMPiOS`とする（アプリの名前は`LCMP.app`）。
- 指の操作のテストはUIテストのターゲット`LCMPiOSUITests`（`iOS/LCMPiOSUITests/`）に置き、共有のスキーム`LCMPiOS`のテストに含める。はじめての案内が操作を遮らないよう、案内以外のテストは`-firstRunGuide finished`を付けて起動する。

## 5. 検証

| 確かめること | 方法 |
| --- | --- |
| 共用モジュールのテストがiOSでも成功する（測定キャッシュの識別を含む） | `make ios-test` |
| macOSの寸法・テストが変わらない | `make test`（`PlayerFrameTests`がウィンドウの寸法を固定する） |
| 各枠の寸法・ボタンが枠に収まる | `PlayerFrameTests` |
| 項目の多いプレイリストを行の上から指でスクロールでき、タップ・ダブルタップ・長押しの並べ替えも動く | `make ios-uitest`（`PlaylistTouchTests`。シミュレータで40曲を登録し、指の操作を再現する。`-LCMPLibraryFile`で専用のライブラリを使う） |
| 回転で画面が入れ替わっても描画が止まらない | `VisualizationHostTests`（出る・消える順序の両方） |
| ライブラリの曲の参照・登録・解決・M3U8・音源のまとまり（アルバムを含む）・測定キャッシュの識別 | `MediaLibraryTests`・`TrackTagsTests`・`SourceGroupTests`・`MediaLibraryIdentityTests`（ライブラリを差し替えてmacOSでも実行する） |
| 提供元の識別で、別のprocessorでも測定結果を再利用し、revisionが変われば測り直す | `MeasurementCacheTests` |
| iPhoneのアイコンが不透明な1024pxの正方形である | `scripts/test_app_icon.py` |
| ビルドの段がライセンスとバージョンを入れる | `scripts/test_ios_resources.py` |
| プライバシーマニフェストがトラッキング・収集なしで、理由の申告が必要なAPIの区分がコードでの使用と一致する。暗号化の申告と書き出しの設定 | `scripts/test_ios_store.py`。アーカイブ（`make ios-archive`）のアプリとウィジェットに`PrivacyInfo.xcprivacy`が入り、Info.plistに`ITSAppUsesNonExemptEncryption`があることも確かめる |
| 再生の状態との対応、記号の点灯、App Groupがないときの状態 | `ControlSurfacesTests`（macOSとiOSで実行。記号は画面外に描いて緑の画素を数える） |
| 常時表示の判定（30%・充電中・残量不明）と、自動ロックの設定が判定の変化のときだけ行われること、表示タブの記号の緑・琥珀の点灯 | `AlwaysOnDisplayTests`、`VisualizationDesignCardTests`の`alwaysOnIconSitsAboveTheCardsAndLightsGreenOrAmber` |
| ☰のリンクで拡張画面が開く | `make ios-uitest`（`ControlSurfaceTests`） |
| URLスキームが一覧の値だけを受け付け、未知のホスト・パス・クエリ・別のスキームなどでは何もしない | `ControlSurfacesTests`の`AppLinkTests` |
| プレイリストの書き出しで、外のファイルの書き方を尋ねる（一時フォルダへ書くため、ライブラリの曲以外はすべて対象になる）。キャンセルで一時フォルダを残さない | シミュレータか実機で、ファイルを含むリストを書き出す |
| 音源タブの登録ボタン（ファイル・フォルダ・ミュージック）が1行に同じ高さで並び、名前が折り返さない | `make ios-uitest`（`SourceButtonsTests`。幅の狭い機種（iPhone SE、375pt）では、シミュレータの画面で目視する） |
| 音源タブの検索で一致した曲のまとまりが開き、曲のゴミ箱で1曲を、選択モードでまとまりを1回の確認で除外できる。曲のゴミ箱が画面の右端（スクロールのインジケータ）から離れている。一覧のスクロールやタップでキーボードが閉じ、検索語は残る（XCUITestのスワイプはタップとしても届くので、スクロールで閉じる指定だけを外した変異は検出できない。指でのスクロールは実機で確かめる） | `make ios-uitest`（`SourceSearchTouchTests`。`TEST_RUNNER_LCMP_UI_SNAPSHOTS=<フォルダ>`を付けると、検索中と選択中の画面を書き出す） |
| 経路の変更で出力遅延を読み直し、報告値をそのまま（足さずに）使う。不正な値を使わない。差し替えた遅延が以降の解析結果に届く | `OutputLatencyTrackerTests`、`AnalysisTests`の`updatedOutputLatencyReachesLaterFramesOnly`（オフラインのレンダリング） |
| 実機での可視化と音の同期 | DEBUG版をスピーカーとBluetoothのイヤホンで再生し、再生中に付け外しする。`lcmp-latency.jsonl`で、使っている遅延が経路ごとの報告値に変わることを確かめ、表示と音のずれが気にならないことを目視する |
| ウィジェットの見た目 | DEBUGの起動引数`-LCMPControlSurfaces YES`で各状態の見本を並べて撮影し、UI・UX設計と見比べる |
| はじめての案内が、示された場所を押すだけで最後まで進む。やり直しと、曲がないときの中断もできる | `make ios-uitest`（`GuideTouchTests`。縦置きと、拡張を閉じた横置きで通す。`-LCMPPickedPaths`でファイルの選択に答える） |
| 縦置き・横置き・拡張を閉じた全画面の配置 | シミュレータで起動引数（`-LCMPImportPaths`・`-LCMPAutoplay`・`-LCMPOrientation`・`-LCMPExtension`）を付けて撮影し、UI・UX設計と見比べる |
| バックグラウンドで再生が続く | 再生中に他のアプリへ切り替え、音が続くことと、アプリがMediaPlaybackの権利を持ち続けることを確かめる |
| バックグラウンドでの前処理のCPUの使用 | 下の「前処理のCPUの測り方」で、画面を消した間の使用率が1コアの約50%以下に収まることを確かめる。画面を消したまま数十分再生し、終了させられないこと、設定の「プライバシーとセキュリティ」→「解析と改善」→「解析データ」に`LCMP.cpu_resource`の記録が増えないことを確かめる |
| 実機での動作 | 実機で、ライブラリの曲の選択と再生（一度測った曲は、アプリの再起動後も測り直さずに鳴り始める）、再生中の回転、書類の選択（このiPhone内・iCloud Drive・OneDrive）、ロック中の再生、中断（電話・他のアプリの音声）からの一時停止、Bluetoothの切断・接続での一時停止と同じ位置からの再開、イヤホンとスピーカーで音量が別々に戻ること・つなぎ直して再生したときにいきなり大きくならないこと、ロック画面の表示がアプリ名だけであること、Dynamic Islandにシステムの「再生中」が出て長押しで操作できること、ウィジェット（小・中）のボタンで操作でき☰で拡張画面が開くこと、常時表示をオンにすると自動ロックの時間を過ぎても画面が消えず、充電していない30%以下では消えること、睡眠タイマーの長押しで曲数の一覧が出て、指定した曲数で止まること、同じアルバムの曲を2曲以上選ぶとアルバムのまとまりができ（以前に登録した曲も起動の後にまとまる）、ディスク・トラックの順に並ぶことを確かめる |

### 前処理のCPUの測り方

前処理の負荷はDebug構成では最適化されず重く出るので、Release構成で測る。測定の仕掛けは一時的なものとし、リポジトリに入れない。

1. アプリの起動処理に一時的な記録を足す。5秒ごとに、プロセスのCPU時間（`getrusage(RUSAGE_SELF)`）の増分を経過時間で割った値（1コア＝1.0）、`scenePhase`、再生の状態、`AudioPreprocessor.statistics()`（走査の数・キャッシュの当たり外れ）を、アプリのCachesの1行1件のJSONに追記する。
2. 測定キャッシュは、起動ごとに新しい場所（Caches内の一時フォルダ）を使うようにする。全曲が未測定の状態から始まり、利用者のキャッシュを変えない。
3. `make ios-device IOS_CONFIGURATION=Release`で実機に入れる。
4. 音量の自動調整をオンにし、20曲以上のプレイリストを再生する。画面を表示したまま3分、画面を消して10分以上置く。
5. `xcrun devicectl device copy from --device <機器> --domain-type appDataContainer --domain-identifier <bundle ID> --source Library/Caches/<記録のファイル> --destination <手元>`で記録を取り出し、前面・背面ごとに平均と、60秒の移動平均の最大を求める。直す前と後は、同じ曲・同じ手順で比べる。
6. 測った後は、記録のない版を入れ直す。一時フォルダの測定キャッシュは、アプリの入れ直しかCachesの削除で消える。

## 6. 参照

- [AVAudioSession](https://developer.apple.com/documentation/avfaudio/avaudiosession)
- [MPMediaPickerController](https://developer.apple.com/documentation/mediaplayer/mpmediapickercontroller)・[MPMediaQuery](https://developer.apple.com/documentation/mediaplayer/mpmediaquery)
- [MPRemoteCommandCenter](https://developer.apple.com/documentation/mediaplayer/mpremotecommandcenter)・[MPNowPlayingInfoCenter](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter)
- [WidgetKit](https://developer.apple.com/documentation/widgetkit)・[AudioPlaybackIntent](https://developer.apple.com/documentation/appintents/audioplaybackintent)
- [Providing access to directories](https://developer.apple.com/documentation/uikit/providing-access-to-directories)
