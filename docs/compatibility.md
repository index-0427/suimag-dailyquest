# 互換性と移行

## 対象

Qbox + ox_inventory を使用するFiveMサーバー向けです。ESXやqb-inventoryには対応していません。
次の版のソース/APIを参照して実装しています。実ゲームでの受入確認は別途必要です。

| リソース | 参照版 | 使用する機能 |
| --- | --- | --- |
| qbx_core | 1.23.0 | GetPlayer、AddMoney、サーバー内のPlayerLoaded / OnPlayerUnload |
| ox_inventory | 2.45.0 | usedItem、Items、CanCarryItem、AddItem |
| ox_lib | 3.32.3 | サーバーcallback、リロール確認ダイアログ、notify |
| oxmysql | 2.12.3 | query / single / update / transaction のawait |

Qboxの直接exportを使用し、qb-core互換ブリッジには依存しません。
クエストボード・抽選設定・カウントダウンは同梱のNUI、交換確認はox_libのダイアログを使用します。電話リソース・追加ビルドへの依存はありません。
カウントダウンはNUIフォーカスを取得せず、別リソースのUIを開き直しません。

## 連携上の前提

- プレイヤーの識別はcitizenidとサーバー内セッションで行います。
  FiveM exportは値をシリアライズするため、返されたPlayerテーブルの同一性には依存しません。
- `QBCore:Server:PlayerLoaded` はサーバー側のキャラクター生成通知です。
  クライアントが送れる `QBCore:Server:OnPlayerLoaded` と区別し、Qboxからの通知だけを受け付けます。
- ログアウト通知からプレイヤー削除までの間も、旧キャラクターの進捗・受取を拒否します。
- 飲食はox_inventoryのローカル使用完了イベントを受けます。使用前のフックでは加算しません。
- 飲食店の料理（mt_restaurantsの`restaurant_food`）はox_inventoryの使用処理を通らないため、qbx_coreの満腹度更新の直後に
  mt_restaurantsが本人の料理をちょうど1個削除したこと（satou_logging:inventory）で数えます。梱包・配達・移動による削除は数えません。
  商品名・効果はメタデータなので、ゲーム内で変更しても全品が対象です。
- 外部ジョブは、確認済みのサーバー内完了通知を発火元チェック付きで購読します。
  成功前の通知は進捗に使用しません。通知の契約は [連携仕様](integrations.md) を参照してください。

## 旧バトルパスとの併用

`noob_battlepass`、`sky_battlepass`、`skybp_events` の起動状態にかかわらず、当リソースの進行・手動受取・自動受取は動作します。
当リソースを利用するために、旧バトルパスやその連携用リソースを停止する必要はありません。

既存のすべてのクエストを移植するものではなく、日次24候補・週次24候補から3件・2件を抽選する機能を提供します。

サーバー固有の資材一覧・実配置・認証情報はこの公開リポジトリに含めません。
すべての購入リソースや独自改造との無競合を保証するものではないため、導入後は [受入確認](operations.md) を行ってください。
## 既存DBからの更新

現行の専用テーブルは10個です。旧版の完了ID管理テーブルやアイテム名の列は使用しません。
既存DBの余分なテーブル・列を自動削除する処理はありません。
コイン報酬用にprogressのreward_coinとreward_coin_amountを追加します。自動作成が有効なら起動時に追加し、無効ならschema.sqlを事前適用します。
金銭報酬はbank / cash、タグ別の追加報酬はblack_coin / white_coinです。旧版のアイテム単体報酬には対応しません。

## 48件カタログの追加要件

OneSyncのサーバーネイティブで5秒ごとに位置・運転席・車種を観測します。
既存資材で確認した17活動の通知を使うため、標準配布版に同じ通知があるとは限りません。
[連携仕様](integrations.md) と [全48件一覧](catalog.md) を参照してください。
ATM・コンビニは対応済みox_inventoryとsatou_loggingのサーバー内成功通知、Urideはfr-rideの精算通知とQbox入金を使います。
完了前の狩猟アイテム通知、クライアント申告のATM・救急・配車イベントは使用していません。
