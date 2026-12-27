# ユキミル for iOS

屋根の計測値、積雪深の3D表示、長岡市周辺の予報、除雪の見通しを確認するiPhoneアプリです。iOS 17以降に対応し、SwiftとUIKitで実装しています。

- **概要**では、屋根の3D表示をドラッグやピンチで操作し、最新のセンサー値と降雪の見通しを確認できます。
- **履歴**では、計測項目、期間、センサー状態を指定して、グラフ、集計、一覧を確認できます。
- **設定**では、積雪深の基準距離、5kg・10kgのロードセルの校正、データの出典を確認できます。

## 計測データ

アプリ起動時は実測を表示します。「デモ・再生」では、端末内のサンプルとサーバー上の再生データを切り替えられます。実測・再生・実際の気象予報には[ユキミルWeb](https://yukimiru.iy0306.com/)と同じ[公開API](https://api.yukimiru.iy0306.com/)を使用します。ログインは不要です。

実測・再生はSSEで更新通知を受け、通知が途切れた場合は30秒ごとに取得します。時刻は日本時間で表示します。積雪深・荷重の校正値はアプリ内に保存し、Webブラウザとは別に設定します。サンプルの計測・予報は端末内で生成し、除雪シミュレーションの提案は共有APIから取得します。

## ビルドとテスト

Xcodeで `Yukimiru.xcodeproj` を開き、`Yukimiru` スキームを使います。iPhoneへのインストールには、Signing & Capabilities で開発チームを指定してください。

```sh
swift test
xcodebuild -project Yukimiru.xcodeproj -scheme Yukimiru \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## CI

プルリクエストと `main` へのプッシュで、`macos-latest` 上のGitHub ActionsがSwiftのlint、整形チェック、iOS向けビルド、3種類のテストを実行します。単体・結合・E2Eの行カバレッジはそれぞれ独立に80%以上が必要です。

| テスト | カバレッジの対象 |
| --- | --- |
| 単体 | 校正、サンプル、センサーの表示値、降雪の見通し |
| 結合 | HTTP、SSE、履歴の取得と応答モデル |
| E2E | アプリと共有コアの全実行可能行 |

E2EはiPhoneシミュレーターで概要、履歴、設定を操作します。計測APIにはテスト用の応答を返します。テスト用コードを除いた、計測対象のアプリと共有コア全体のカバレッジを判定します。

```sh
./scripts/check-swift-style.sh check
./scripts/ci-verify.sh unit
./scripts/ci-verify.sh integration
./scripts/ci-verify.sh e2e
```

整形を適用するには `./scripts/check-swift-style.sh fix` を実行します。GitHub Actionsの各テストジョブからレポートを取得できます。

[TestFlight配布手順](docs/TestFlight.md)
