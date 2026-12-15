# Mission Control Extras

Mission Control の表示中に、ポインタを合わせたウインドウを閉じる・しまう・アプリを隠す・終了するといった操作を足す、メニューバー常駐アプリです。
インストール先: `/Applications/Mission Control Extras.app`

## 機能

Mission Control 表示中に、ポインタを合わせたウインドウに対して:

| 操作 | 動作 |
| --- | --- |
| ✕ ボタン（ウインドウ左上に表示）をクリック | ウインドウを閉じる |
| ⌘W | ウインドウを閉じる |
| ⌥⌘W | そのアプリのウインドウをすべて閉じる |
| ⌘M | ウインドウをしまう（最小化） |
| ⌘H | アプリを非表示 |
| ⌥⌘H | ほかのアプリを非表示 |
| ⌘Q | アプリを終了（Finder は対象外） |
| ← → ↑ ↓ | 隣のウインドウへ移動（ポインタが移動し ✕ も追従） |
| Return / Enter | 選択中のウインドウを開く（追加機能） |

- シートが出ているウインドウでは ✕ / ⌘W でシートをキャンセル、閉じるボタンのない保存・開くパネルやダイアログでは「キャンセル」を押します。
- タブ付きウインドウは ⌘W と同じく表示中のタブだけを閉じます。
- 閉じた後も Mission Control は開いたまま、再配置に ✕ が追従します。
- Mission Control が開いていないときはショートカットを横取りしません。

メニューバーのアイコンから:

- 環境設定 › 各ショートカットのオン/オフ
- 環境設定 › ウインドウの下にアプリのアイコンを表示（Mission Control で「ウインドウをアプリケーションごとにグループ化」がオフのときに、各ウインドウの下へアイコンとアプリ名を表示。初期値オフ）
- 環境設定 › ログイン時に開く（初回起動時にオン）
- 環境設定 › このメニュー項目を非表示（アプリをもう一度開くと再表示）
- セットアップガイド…（アクセシビリティ許可とログイン設定の画面）
- 設定の同期（iCloud Drive でほかの Mac と設定を同じにする・書き出す・読み込む。下の「設定の同期」）
- アップデートを確認…（GitHub の Release に新しい版がないかを確かめる。下の「入れ方と更新」）

同じアプリが複数起動している場合は、ほかのインスタンスを終了するか確認します。

## 入れ方と更新

### 新しい Mac に入れる

どちらかの方法で入れます。

- **ターミナルで入れる（おすすめ）**：このリポジトリを取ってきて（`git clone`）、そのフォルダーで次を実行します。いちばん新しい Release の zip を取ってきて、署名を確かめてから `/Applications` に入れて起動します

  ```bash
  ./scripts/install-release.sh
  ```

- **ブラウザで入れる**：[Releases](../../releases/latest) から `MissionControlExtras.zip` を落として開き、出てきた `Mission Control Extras.app` を「アプリケーション」フォルダーへ入れます。初めて開くときは「Apple は検証できませんでした」と出るので、システム設定の「プライバシーとセキュリティ」の下のほうにある「このまま開く」を押します（Apple の公証を受けていない、開発用の証明書で署名したアプリのため）

入れたあと、下の「必要な権限」のとおりアクセシビリティを許可します。

### 更新

起動したときと1日1回、GitHub の Release に新しい版がないかを確かめます。新しい版があれば画面の右上に知らせが出るので、「更新して再起動」を押します。すぐ確かめたいときは、メニューの「アップデートを確認…」を選びます。

- 取ってきた版は、zip の中身・アプリの種類（バンドル ID）・版の番号・署名（いま動いているアプリと同じ証明書か）を確かめてから入れ替えます。同じ証明書で署名した版なので、アクセシビリティの許可はそのまま使えます。前の版は `~/Library/Application Support/Mission Control Extras/MissionControlExtras-previous.zip` に1つだけ残します
- 版の番号（ビルド番号）は、もとにしたコミットの日時（UTC、例 `20261215.052730`）です
- GitHub のリポジトリは公開なので、トークンは要りません
- 新しい版を出すとき（作る人向け）：コミットしてプッシュしてから `./scripts/release.sh` を実行します（gh にログインしている必要があります）。タグ `mac-<版の番号>` の Release を作り、`MissionControlExtras.zip` を付けます。`DRY_RUN=1 ./scripts/release.sh` なら、Release を作らずに、組み立てと確かめまでを試せます
- アップデートと設定の同期の画面・メニューは日本語だけです

## 設定の同期（iCloud Drive）

各ショートカットのオン/オフと「ウインドウの下にアプリのアイコンを表示」を、iCloud Drive でほかの Mac と同じにします。iCloud Drive の「Mac アプリの設定」フォルダーに `MissionControlExtras.json` を置き、どの Mac で変えても、ほかの Mac に伝わります（iCloud が運ぶのを待って、そのあと遅くとも1分ほど）。

- 同期しないもの：ログイン時に開く・このメニュー項目を非表示（その Mac だけの設定）
- 初めて同期するとき、macOS が「“Mission Control Extras”が iCloud Drive のファイルにアクセスしようとしています」と聞いてくるので、「許可」を押します
- この Mac で初めて同期するとき、iCloud にほかの Mac の設定があって、この Mac の設定と違えば、どちらを使うかを聞きます。この Mac の設定が初期値のままなら、聞かずに iCloud の設定を使います。iCloud にまだ設定が無いときは、この Mac で設定を変えるまで書き出しません（新しい Mac で、iCloud のファイルが届く前に起動しても、ほかの Mac の設定を上書きしないため）
- 両方の Mac で変えたときは、あとで変えたほうを使います。この Mac の設定を上書きする前には、`~/Library/Application Support/Mission Control Extras/設定のバックアップ/` に残します（新しいものから 10 個）
- 同期をやめるときは、メニューの「設定の同期」で「iCloud Drive で同期する」を外します。「設定を書き出す…」「設定を読み込む…」で、ファイルにして渡すこともできます

## 必要な権限

システム設定 › プライバシーとセキュリティ › アクセシビリティ で「Mission Control Extras」をオンにしてください。
初回起動時のセットアップ画面の「許可…」から開けます。一覧に無い場合は、表示される小さなパネルのアイコンをリストへドラッグします。
画面収録の権限は不要です。

## ビルド

Xcode（コマンドラインツール）が必要です。

```bash
./build.sh            # build/Mission Control Extras.app を作成
./build.sh install    # ビルドして /Applications に上書きインストールし起動
```

キーチェーンに Apple Development / Developer ID 証明書があれば自動でそれで署名します（再ビルドしてもアクセシビリティ許可が維持され、アプリの中からの更新もできます）。無ければアドホック署名になり、再ビルドのたびに許可のやり直しが必要で、アプリの中から更新もできません。

ビルド番号はコミットの日時になり、更新を探しに行く GitHub のリポジトリは `origin` の URL から入ります（`scripts/app-version.sh`）。

開発時は `MCE_DEBUG=1 "/Applications/Mission Control Extras.app/Contents/MacOS/MissionControlExtras"` で詳細ログを標準エラーに出せます。

## 動作テスト

```bash
Tests/run_e2e.sh
```

起動中の Mission Control Extras に対して、テスト用アプリ（TestWin）のウインドウだけを使い、✕ボタン・各ショートカット・矢印キー・Return・Mission Control 外での ⌘W 素通し・アイコン表示を確認します（28項目）。約1分間 Mission Control の開閉とポインタ移動が自動で行われるので、その間は操作しないでください。実行するターミナルにもアクセシビリティ許可が必要です。⌥⌘H はほかのアプリを実際に隠してしまうため対象外です。

## 仕組み

- macOS 27 の Mission Control は WindowManager プロセスが描画しています。WindowManager がユーティリティレベル（19）に全画面の「シールド」ウインドウを出している間を Mission Control 表示中と判定します（ウインドウ一覧の所有者・レベル・位置のみ使用）。
- 各ウインドウのサムネイルは、アクセシビリティツリー上の `mc.display` グループの子（`wid` 属性に実ウインドウ番号）から取得します。
- ✕ ボタンとアイコン表示は `.stationary` の非アクティブパネルなので、Mission Control に縮小されず、クリックしても Mission Control が閉じません。Mission Control 表示中はウインドウの移動がアニメーションされるため、✕ は位置が変わるたびに新しいパネルとして表示します。
- 閉じる・最小化はアクセシビリティ API、非表示・終了は `NSRunningApplication` で行います。

## 構成

```
Sources/
  main.swift / AppDelegate.swift      起動、権限待ち、多重起動チェック
  MissionControlMonitor.swift         Mission Control 表示の検出とレイアウト変化の検出
  ThumbnailScanner.swift              サムネイル一覧の取得とヒットテスト
  MissionControlController.swift      ✕ 表示、ショートカット、矢印キー、アイコン表示の制御
  WindowActions.swift                 閉じる／すべて閉じる／しまう／非表示／終了
  CloseButton.swift                   ✕ ボタン
  AppIconOverlay.swift                ウインドウ下のアイコンとアプリ名
  StatusMenuController.swift          メニューバーのメニュー
  OnboardingWindowController.swift    セットアップ画面
  AccessibilityDragPanel.swift        アクセシビリティ一覧へドラッグする補助パネル
  LaunchAtLogin.swift                 ログイン項目（SMAppService）
  EventTap.swift / Support.swift      イベントタップ、AX・座標などの共通処理
  AppCommon/                          アップデートと設定の同期（ほかの自作アプリと共通の部品 app-common の写し。
                                      直すときは app-common の側を直してから写す）
scripts/                              Release を作る・Release から入れる（app-common の写し）。app.env にアプリごとの名前
Resources/                            Info.plist、アイコン、日本語・英語の文言
Tools/make_icon.swift                 アプリアイコンの生成
```

`Sources/AppCommon/` と `scripts/` の共通の部分は、ほかの自作アプリと共通の部品 [app-common](../../../app-common) の写しです。

## 制限

- macOS 27（WindowManager 版 Mission Control）で動作確認しています。Dock が Mission Control を描画していた古い macOS では動作しません。
