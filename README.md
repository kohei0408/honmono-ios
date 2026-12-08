# Honmono（本物）— インバウンド向け飲食店リサーチアプリ

訪日観光客が「この店、本当に行く価値ある？」を **100点満点** で判断できる iOS アプリ（Swift / SwiftUI）。

店を選ぶと Google の口コミ・YouTube・Instagram・TikTok・公式HP・食べログを横断リサーチし、
**日本人に愛されているか／口コミ／価格の妥当性／メニューの質** を採点します。観光客向けの「ぼったくり店」は減点。

## 採点ルール（合計100点）

| 項目 | 配点 | 主な根拠 |
|---|---|---|
| 日本人人気 (Loved by locals) | 30 | 食べログ点数、Google口コミのうち日本語の割合、日本語YouTube動画数、Instagram/TikTokでの日本人の投稿（AI調査） |
| 口コミ評価 (Review quality) | 25 | Google評価（件数が少ないと平均3.9に寄せるベイズ補正）＋各SNSの評判（AI調査） |
| 価格の妥当性 (Fair price) | 20 | HP・投稿から拾ったメニュー価格と質・量・エリア相場の比較（観光客価格は減点） |
| メニューの質 (Menu quality) | 25 | 名物・食材・こだわり（HP/SNS）＋食べログ点数 |
| 観光地トラップ減点 | 最大 −10 | AIの判定＋「高価格なのに日本語口コミがゼロ」などのデータ上の赤信号 |

判定：85点以上「Must visit」、70点以上「Worth the trip」、50点以上「Okay if nearby」、それ未満「Skip it」。
データ量から「信頼度（High/Medium/Low）」も表示します。

食べログは日本の点数分布が独特（3.5でかなり高評価）なので、Googleとは別の換算カーブを使っています（`ScoringEngine.swift`）。

## リサーチの仕組み

```
検索 (Google Places API New: Text Search)
  └─ 店を選択
      ├─ 1. Google Place Details …… 評価・件数・価格帯・口コミ5件（原文の言語で日本人比率を判定）
      ├─ 2. YouTube Data API v3 …… 関連動画・再生数・日本語動画の数
      ├─ 3. Claude API + Web検索ツール …… Instagram / TikTok / 公式HP / 食べログ を検索して
      │                                   日本人人気・価格・メニュー・トラップ度をJSONで返す
      └─ 4. ScoringEngine …… 実データとAI評価を重み付けして100点に
```

Instagram と TikTok には一般公開の検索APIがないため、Claude の Web 検索ツールで公開投稿を調べています。
結果には出典リンクが付くので、ユーザーが自分で確認できます。理由やコツは英語・日本語・中国語（簡/繁）・韓国語・フランス語・スペイン語で出力できます。

## 必要なAPIキー（アプリの Settings で入力、Keychain に保存）

- **Google Places API (New)** — 必須。Google Cloud で有効化
- **YouTube Data API v3** — 任意。同じ Google Cloud プロジェクトで有効化すれば Places のキーを流用
- **Anthropic API key** — 必須。モデルは既定で `claude-sonnet-5-5`（設定で変更可）

> 現状はMVPなので、キーを端末に保存してアプリから直接APIを呼びます。App Store で一般公開する場合は、
> キーを隠すために API を中継するバックエンド（Cloudflare Workers / Vercel など）を挟んでください。

## ビルド方法（Mac + Xcode 16 以降）

```bash
brew install xcodegen
xcodegen generate          # Honmono.xcodeproj を生成
open Honmono.xcodeproj     # Honmono スキームを選んで実行
```

ロジック部分（`HonmonoCore`）は単体テスト付き：

```bash
swift test
```

Windows では iOS アプリはビルドできません。GitHub Actions（`.github/workflows/ci.yml`）が push のたびに
macOS ランナーでテストと iOS シミュレータ向けビルドを実行します。

## フォルダ構成

```
Package.swift                 HonmonoCore（Linux/macOS/iOS 共通のロジック）
Sources/HonmonoCore/
  Models.swift                店・口コミ・評価のデータ型
  GooglePlacesClient.swift    Places API (New)
  YouTubeClient.swift         YouTube Data API v3
  ClaudeResearchClient.swift  Claude + Web検索で Instagram/TikTok/HP/食べログ を調査
  ScoringEngine.swift         100点採点ロジック
  ResearchCoordinator.swift   一連のリサーチの実行
Tests/HonmonoCoreTests/       モックHTTPを使った単体テスト
App/Sources/                  SwiftUI 画面（検索・店詳細・スコア・履歴・設定）
project.yml                   XcodeGen 設定
```
