# TestFlight 配布

## 初回の設定

1. 有料の Apple Developer Program チームで、iOS の明示的な Bundle ID `com.iy0306.yukimiru` を登録する。
2. App Store Connect の「アプリ」で iOS アプリ「ユキミル」を作成する。言語は日本語、SKU は `yukimiru-ios`、バンドル ID は手順 1 の ID を選ぶ。アプリの作成には Account Holder、Admin、App Manager のいずれかの権限が必要。
3. Xcode 26 以降と iOS 26 以降の SDK を使う。Xcode の「Settings → Accounts」に配布先のチームの Apple Account を追加し、チームに対する署名と App Store Connect へのビルドアップロード権限を確認する。

[Apple のアプリ登録手順](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) · [SDK 要件](https://developer.apple.com/support/upcoming-requirements/requirement-20260428a/)

## ビルドのアップロード

作業ツリーのルートで実行する。チーム ID と、当該バージョンで未使用のビルド番号を指定する。Xcode の自動署名でアーカイブし、App Store Connect へアップロードする。アーカイブと書き出し設定は `.build/testflight/` に作成される。

```sh
YUKIMIRU_TESTFLIGHT_TEAM_ID='XXXXXXXXXX' ./scripts/upload-testflight.sh 1
```

App Store Connect のチーム API キーで Xcode を認証する場合は、`APP_STORE_CONNECT_KEY_PATH`、`APP_STORE_CONNECT_KEY_ID`、`APP_STORE_CONNECT_ISSUER_ID` をすべて指定する。鍵ファイルはリポジトリの外で管理する。

Xcode から操作する場合は `Yukimiru.xcodeproj` を開き、Signing & Capabilities に配布先のチームを設定する。実機向けのビルド先を選び「Product → Archive」を実行し、Organizer の「Distribute App」で App Store Connect へのアップロードを選ぶ。

[Apple のアップロード手順](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)

## テスターへの配布

App Store Connect の「TestFlight」でビルド処理の完了を確認する。輸出コンプライアンスの質問が表示された場合は、ビルドの暗号化利用状況に沿って回答する。

- 内部テストでは、社内テストグループにビルドと App Store Connect ユーザーを追加する。
- 外部テストでは、テスト内容と連絡先を入力し、外部テストグループにビルドを追加する。初回は TestFlight の審査に提出し、承認後にテスターを招待する。

テスターは招待を開き、iPhone の TestFlight で「ユキミル」をインストールする。

[Apple の内部テスト手順](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) · [TestFlight の配布手順](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
