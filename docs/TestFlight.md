# TestFlight 配布

## 初回の設定

1. 有料の Apple Developer Program チームで、iOS の明示的な Bundle ID `com.iy0306.yukimiru` を登録する。
2. App Store Connect の「アプリ」で iOS アプリ「ユキミル」を作成する。言語は日本語、SKU は `yukimiru-ios`、バンドル ID は手順 1 の ID を選ぶ。アプリの作成には Account Holder、Admin、App Manager のいずれかの権限が必要。
3. Xcode 26 以降と iOS 26 以降の SDK を使う。Xcode の「Settings → Accounts」に配布先のチームの Apple Account を追加し、チームに対する署名と App Store Connect へのビルドアップロード権限を確認する。

[Apple のアプリ登録手順](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) · [SDK 要件](https://developer.apple.com/support/upcoming-requirements/requirement-20260428a/)

## GitHub Releasesからの配布

配布対象のコミットを `main` にマージし、そのコミットでCIが成功したことを確認する。署名がGitHubで検証済みのコミットを `v0.2.0` のような `vX.Y.Z` タグに指定して、GitHub Releasesでリリースを公開する。公開時にGitHub Actionsの `TestFlight` が起動し、タグのバージョンでアーカイブする。

ビルド番号は `(4 + ワークフロー実行番号).実行試行番号`。初回は `5.1` で、同じワークフローを再実行すると `5.2` になる。App Store Connect側で処理完了を待ち、設定済みの内部グループへ割り当てる。グループの割り当てと内部テストの開始をAPIで確認してからワークフローが成功する。

### GitHubの配布環境

リポジトリの `testflight` 環境に以下を設定する。Environmentのデプロイ対象はリリース用の `v*` タグに絞る。App Store ConnectのチームAPIキーにはApp Managerの権限を付ける。GitHub Actionsでは一時キーチェーンとApp Storeプロファイルで手動署名し、TestFlightの内部テスト用として書き出す。

| 種別 | 名前 | 値 |
| --- | --- | --- |
| Secret | `APP_STORE_CONNECT_API_KEY` | App Store Connectで発行した `.p8` ファイルの内容 |
| Secret | `APP_STORE_CONNECT_KEY_ID` | チームAPIキーのKey ID |
| Secret | `APP_STORE_CONNECT_ISSUER_ID` | チームAPIキーのIssuer ID |
| Secret | `IOS_DISTRIBUTION_P12` | Apple Distribution証明書と秘密鍵を入れたPKCS#12のbase64 |
| Secret | `IOS_DISTRIBUTION_P12_PASSWORD` | PKCS#12をエクスポートしたときのパスワード |
| Secret | `IOS_APP_STORE_PROFILE` | `com.iy0306.yukimiru` 用App Storeプロビジョニングプロファイルのbase64 |
| Variable | `YUKIMIRU_TESTFLIGHT_TEAM_ID` | Apple Developer ProgramのTeam ID |
| Variable | `YUKIMIRU_TESTFLIGHT_GROUP_ID` | ユキミルの既存内部テストグループのUUID |

[AppleのチームAPIキーの手順](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api) · [AppleのApp Storeプロファイルの作成手順](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile) · [Appleのビルド割り当て権限](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-testers-to-builds) · [GitHub Actionsの環境設定](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)

手元で証明書とプロファイルの組み合わせを確認する場合は、上の署名用の3つのSecretとTeam IDを環境変数に設定し、`bash scripts/publish-testflight-ci.sh --validate-signing` を実行する。署名したアーカイブの生成まで確認する場合は、`bash scripts/publish-testflight-ci.sh --archive-only 0.2.0 5.1` を実行する。内部グループとAPIキーの確認には、`.p8` のパスを `APP_STORE_CONNECT_KEY_PATH` に設定し、Key ID、Issuer ID、グループUUIDと共に `xcrun swift scripts/publish-testflight.swift --check-group` を実行する。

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
