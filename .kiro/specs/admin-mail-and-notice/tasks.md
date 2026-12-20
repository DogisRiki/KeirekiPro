# タスク

- [x] 1. 表と問い合わせと設定の土台を作る
- [x] 1.1 V8 のマイグレーションと sqlc の設定を足し、利用者の行の受信の設定を読み書きできるようにする

  Claude は、`backend/db/migrations/V8__create_announcement_tables.sql` を design.md の「データの形」の表のとおりに書き、`backend/sqlc.yaml` の `schema` の並びの最後に足す。Claude は、次の4つを行う。

  1. Claude は、`backend/db/queries/auth.sql` の `GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider` と `UpsertUser`(`INSERT` の列と `DO UPDATE SET` の両方)に `admin_mail_opt_in` を足し、`backend/db/queries/users.sql` の先頭の退会の決まりの文に `ON DELETE SET NULL` で行を残す表の例外を書き足し、`make generate` で sqlc のコードを作り直す。
  2. Claude は、`UpsertUserParams` を作る箇所に受信の設定の値を渡してビルドを保つ。このタスクでは、`internal/auth` の `emailverification.go` の `createVerifiedUser` と `oidccallback.go` の外部のアカウントで利用者を作る処理は真を渡し、`emailverification.go` の `loadStoredUserOr` は読んだ行の値を写す。`backend/cmd/keirekipro/main_test.go` と `backend/internal/auth/exported_integration_test.go` と `backend/internal/users/provider_integration_test.go` は真を渡す。Claude は、登録の途中の記録から値を決める処理を、タスク3.1で足す。
  3. Claude は、`internal/platform/migrate` と `cmd/keirekipro` のテストのうち、埋め込んだマイグレーションを V1〜V7 と決めている期待を、V8 を含む形に直す。直す期待は、`allVersions` か `flywayHistory` を使う期待と、版の数の7を使う期待のすべてである。Claude は、期待の種類ごとに、次のとおりに直す。
     - 空のデータベースに埋め込んだファイルを適用する期待: `migrate_test.go` の `TestRun_Apply_EmptyDatabase` と、`migrate_integration_test.go` の `TestApply_EmptyDBThenValidate` の始めと、`main_test.go` の `TestMigrate_PreparesDatabaseForApp` の `assertMigrationLog(t, h, 0, 7)` と版の一覧は、V1〜V8 の8つを適用する形にする。`TestRun_Apply_EmptyDatabase` の履歴の行は、始めの7行を `flywayHistory` と比べ、8行目を V8 の行と比べる
     - Flyway が書いた V1〜V7 の履歴で `ValidateOnly` を動かす期待: `migrate_test.go` の `TestRun_ValidateOnly_BaselineRow` と、`migrate_integration_test.go` の `TestValidateOnly_FlywayWrittenHistory` は、履歴にある版を確かめ、V8 を未適用の版として返す形にする
     - Flyway が書いた V1〜V6 の履歴で `ValidateOnly` を動かす期待: `migrate_test.go` の「V7 が未適用のとき」は、V1〜V6 の履歴のまま、V1〜V6 を確かめ、V7 と V8 の2つを未適用の版として返す形にする
     - 履歴の続きに次の版を足す期待: `migrate_test.go` の `TestRun_ValidateOnly_UnknownVersion` が足す知らない版と、`migrate_integration_test.go` の `withNextMigration` が仮に足す版を V9 にする。`assertAppliesOnlyV8` は、V1〜V8 の履歴の続きに V9 だけを適用する形にする。Flyway が書いた V1〜V7 の履歴の続きでは、Claude は、V8 と V9 の2つを適用する形にする
     - 起動のあとに履歴を確かめる期待: `main_test.go` の「履歴が合えば、表を変えずに0で終わる」の `assertMigrationLog(t, h, 7, 0)` は、確かめた版を8にする
  4. `TestChecksum_V1toV7` は、埋め込んだファイルの数を `flywayHistory` の長さと比べているので、Claude は、`flywayHistory` を変えずに、埋め込んだファイルの始めの7つだけを `flywayHistory` と比べる形に直す。Claude は、期待を直すだけにし、アサーションを消さない

  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/platform/migrate/... ./internal/auth/... ./internal/users/... ./cmd/keirekipro/...` が通り、`run-check.sh backend make generate-check` が差分を出さない
  - 受入基準とテストの対応: 要件9の受入基準1のうち、今いる利用者が受け取る設定になることは、`migrate_integration_test.go` の「V7 までで作った利用者の admin_mail_opt_in が V8 のあとに真になる」で確かめる。受信を止めた設定が auth の書き込みで消えないことは、`internal/auth` の `emailverification` の結合テストの「admin_mail_opt_in が偽の利用者のメールアドレスを変えても偽のまま」で確かめる。要件11の受入基準6と7の土台(利用者を消しても宛先の行と送信の行が残る)は、`migrate_integration_test.go` の「利用者を消すと宛先の行と送信の行の利用者の欄が NULL になり、行が残る」で確かめる
  - _要件: 9.1, 11.6, 11.7_

- [x] 1.2 送る処理と結果の受け取りの設定と SQS のクライアントを足す

  Claude は、`backend/internal/platform/config/config.go` に `Announcement`(`ConfigurationSetName` `EventsQueueName` `SendRatePerSecond` `PollInterval`)を design.md の「main.go、config、awsclient」の節の表の値で足し、`backend/go.mod` に `github.com/aws/aws-sdk-go-v2/service/sqs` を足し、`backend/internal/platform/awsclient/awsclient.go` の `Clients` に `SQS *sqs.Client` を足す。このタスクは、大きなまとまり1の最後のタスクである
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/platform/config/... ./internal/platform/awsclient/...` が通り、`/verify-backend` が成功する
  - 受入基準とテストの対応: 要件7の受入基準3の土台(本番は60秒ごとに動き、送る速さは毎秒2通)は、`config_test.go` の「本番の Announcement の既定の値」と「dev と test では configuration set とキューの名前が空」で確かめる
  - _要件: 7.3_

- [x] 2. 送る機能の中心を `internal/announcement` に作る
- [x] 2.1 `internal/announcement` の共通の型と結合テストの道具を作る

  Claude は、`backend/internal/announcement/service.go` に、`Service` の組み立てと、宛先の `Recipient` などの共通の型と、`Dispatcher` を起こす合図を作る。`Service` の組み立ては、`Catalog`、`Mailer`、今の時刻を返す関数、設定を受け取る。Claude は、`Dispatcher` を起こす合図を、容量1のチャネルにする。Claude は、`errors.go` にこのパッケージの誤りを、`catalog.go` に `Purpose` `Placeholder` `Filter` `Catalog` の型と `DefaultCatalog()` を、`mailer.go` に `Mailer` のインターフェースと `Message` を作る。`errors.go` の誤りには、`Mailer` の誤りの5つの種類を含める。既定の条件 `resume_count` の `Match` が使う問い合わせを `backend/db/queries/announcements.sql` に足し、`make generate` を流す。Claude は、`main_integration_test.go` に、testcontainers-go の Postgres に `backend.Migrations()` を流す `TestMain`(アプリの利用者と管理者の2つの接続の束)を、`users` の `main_integration_test.go` と同じ形で作る。Claude は、同じパッケージのテストのファイルに、時刻を決めた関数、呼ばれた宛先と件名と本文を記録し答えを決められる偽の `Mailer`、テストのための用途と差し込みの項目と3種類の条件を `DefaultCatalog()` に足した `Catalog` を作る関数、利用者を作る関数を作る。3種類の条件は、値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件である。利用者を作る関数は、確認を済ませたか、受信を止めたか、届かないと分かったメールアドレスか、職務経歴書の数、役割 ADMIN かを指定して利用者を作る。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/...` が通り、道具の自分のテスト(「偽の Mailer が呼ばれた宛先を記録する」「利用者を作る関数が指定の状態の行を作る」「テストのための Catalog が既定の一覧に足した項目を持つ」)が通る
  - 受入基準とテストの対応: このタスクは、確認に使う道具と共通の型を作る。受入基準は、この道具を使うタスク2.2からあとで確かめる

- [x] 2.2 差し込みの処理とメールの末尾の文を作る (並行可)

  Claude は、`backend/internal/announcement/render.go` に `Renderer` の `Check` と `Render` と `MailFooter` を作る
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Render|Check|MailFooter'` が通る
  - 受入基準とテストの対応: 要件5の受入基準2は `render_test.go` の「{{ユーザー名}} を宛先の名前に入れ替える」、受入基準3は「名前が空なら「ご利用者」を入れる」、受入基準4は「一覧に無い名前を書かれた順に重ならずに返す」と「閉じていない {{ を文字として残す」、受入基準5は「宛先の無いときはすべての項目に Fallback を入れる」で確かめる。要件9の受入基準3と4は「重要でないメールの末尾に受信を止める文とユーザー設定の URL を足す」と「重要なメールの末尾に受信の設定にかかわらず届く文を足す」で確かめる。要件12の受入基準2のうち、項目を足すと受け付けて値を入れることは、「テストのための差し込みの項目を足すと Check が受け付け、Render が値を入れる」で確かめる
  - _要件: 5.2, 5.3, 5.4, 5.5, 9.3, 9.4, 12.2_
  - _対象の部品: Renderer_
  - _依存: 2.1_

- [x] 2.3 SES に1通を送る `Mailer` を作る (並行可)

  Claude は、`backend/internal/announcement/mailer.go` に、SES の v1 の `SendEmail` で送る `Mailer` の実装を作る。実装は、文字だけの本文で送り、呼び出しごとに `RetryMaxAttempts = 1` を渡し、configuration set の名前が空のときは configuration set もタグも付けず、SES の誤りを `errors.go` の5つの種類に分ける。Claude は、テストを、SES の答えを返す `httptest` の受け口に向けたクライアントで流す。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Mailer'` が通る
  - 受入基準とテストの対応: 要件2の受入基準6は `mailer_test.go` の「本文を Text だけで送る」、要件7の受入基準7の土台は「SES を1回だけ呼び、送り直さない」と「時間切れと 5xx を結果の分からない誤りとして返す」、要件7の受入基準8の土台は「速さの上限と1日の上限と MessageRejected と configuration set が無いことをそれぞれの種類に分ける」と「configuration set の名前が空ならタグを付けない」で確かめる
  - _要件: 2.6, 7.7, 7.8_
  - _対象の部品: Mailer_
  - _依存: 2.1_

- [x] 2.4 送り先の決定と、メールを送るかどうかの判定と、利用者を探す処理を作る

  Claude は、`backend/internal/announcement/audience.go` に、送り先の決め方ごとに宛先の利用者を決め、宛先ごとにメールを送るか、送らない理由を決める処理と、`GET /api/admin/users` の利用者を探す処理を作り、使う問い合わせを `announcements.sql` に足す
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Audience|SearchUsers'` が通る
  - 受入基準とテストの対応: 要件4の受入基準1は `audience_integration_test.go` の「確認を済ませたメールアドレスの無い利用者は no_verified_email」、受入基準2と要件9の受入基準2は「受信を止めた利用者は重要でないメールで opted_out、重要なメールで送る」と「受信を止めた利用者もお知らせの宛先にする」、受入基準3は「届かないと分かったメールアドレスは重要なメールでも suppressed」、受入基準5は「notifyUndeliverable では no_verified_email と suppressed の宛先だけがお知らせの宛先になり、opted_out は入らない」で確かめる。要件3の受入基準2は「名前かメールアドレスで探し、名前とメールアドレスと登録日を名前の順に最大50件返す」と「% と _ と \ を文字として探す」、受入基準3は「resume_count の has と none で宛先が絞られる」で確かめる。要件12の受入基準3のうち、条件が宛先に効くことは「テストのための3種類の条件が宛先を絞る」で確かめる
  - _要件: 3.2, 3.3, 3.4, 4.1, 4.2, 4.3, 4.4, 4.5, 9.2, 12.3_
  - _依存: 2.1_

- [x] 2.5 送信の入力の確認を作る

  Claude は、`backend/internal/announcement/validate.go` に、送信の入力を欄の名前ごとに確かめる処理を作る
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Validate'` が通る
  - 受入基準とテストの対応: 要件2の受入基準1と要件3の受入基準1は `validate_test.go` の「送る手段か送り先の決め方の無い入力を断る」、要件2の受入基準2は「カタログに無い用途を断る」、受入基準5は「101文字の件名、空の本文、10001文字の本文を欄の名前ごとに断る」、受入基準7は「送る日と同じ表示を終える日を断る」、受入基準8は「お知らせだけの送信の重要の印を断る」、要件5の受入基準4は「一覧に無い差し込みの文字列を断り、文字列を返す」、要件4の受入基準5は「メールだけでないときの notifyUndeliverable を断る」、要件7の受入基準2は「今より前の予約の日時を断る」と「秒が0でない予約の日時を断る」、要件12の受入基準3のうち値を確かめることは「日付でない値と選択肢に無い値を断る」で確かめる
  - _要件: 2.1, 2.2, 2.5, 2.7, 2.8, 3.1, 4.5, 5.4, 7.2, 12.3_
  - _依存: 2.2_

- [x] 2.6 送信の作成と予約の取り消しとお知らせの取り下げを作る

  Claude は、`backend/internal/announcement/compose.go` に、送信の作成と取り消しと取り下げを作り、使う問い合わせを `announcements.sql` に足す。Claude は、送信を作る処理を、すぐに送るときは `Dispatcher` を起こす合図を置き、合図を置けなければその合図を捨てる形に作る。Claude は、お知らせを取り下げる処理を、`notice_skipped_expired` が真の送信を 409 で断る形に作る。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Create|Cancel|Withdraw'` が通る
  - 受入基準とテストの対応: 要件3の受入基準5のうち選んだときに決まることは `compose_integration_test.go` の「選んだ利用者に居ない利用者を含む入力を断る」、要件7の受入基準1は「scheduledAt を省くと今の時刻で作り、合図を置く」、受入基準4と要件1の受入基準4は「別の管理者が作った予約を取り消せる」と「sending の送信の取り消しは 409」、要件7の受入基準5は「取り消した予約を読み出すと件名と本文と送り先の決め方が残っている」、要件8の受入基準4の土台は「作った送信の行にテンプレートの ID を残さない」、要件10の受入基準6は「送った送信のお知らせを取り下げ、取り下げ済みと notice_skipped_expired が真の送信は 409」、要件12の受入基準3のうち値が残ることは「条件と値が送信の行に残る」で確かめる
  - _要件: 1.4, 3.5, 7.1, 7.4, 7.5, 8.4, 10.6, 12.3_
  - _依存: 2.4, 2.5_

- [x] 2.7 送る前の人数と見え方を作る

  Claude は、`backend/internal/announcement/preview.go` に、`POST /api/admin/announcements/preview` の人数と宛先の見本と、`POST /api/admin/announcements/preview/render` の差し込んだあとの形を作る
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Preview'` が通る
  - 受入基準とテストの対応: 要件6の受入基準2は `preview_integration_test.go` の「total と mailSend と mailUndeliverable と mailOptedOut を数える」と「全員と条件の予約で mayChange が真」、受入基準3は「選んだ宛先の名前を入れたメールとお知らせを返し、メールの本文に末尾の文を足す」と「送り先にいない userId を断る」、要件4の受入基準5は「メールだけで mailUndeliverable を数える」で確かめる。要件12の受入基準3のうち人数に効くことは「テストのための条件で人数が絞られる」で確かめる
  - _要件: 4.5, 6.2, 6.3, 12.3_
  - _依存: 2.4, 2.5_

- [x] 2.8 テストのメールを作る

  Claude は、`backend/internal/announcement/testmail.go` に、ログインしている管理者の ID だけで宛先を決め、`Mailer` で送る処理を作る。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'TestMail'` が通る
  - 受入基準とテストの対応: 要件6の受入基準4は `testmail_integration_test.go` の「管理者の名前を入れ、件名の先頭に【テスト】を付けて管理者に送る」と「確認を済ませたメールアドレスの無い管理者と、届かないと分かったメールアドレスの管理者を、それぞれの誤りで断る」と「受信を止めた管理者にも送り、本文の末尾に送信と同じ末尾の文を付ける」、受入基準5は「要求にほかの利用者のメールアドレスと ID を載せても偽の Mailer の宛先が管理者だけ」、受入基準6は「送っても送信の行と宛先の行が増えない」で確かめる
  - _要件: 6.4, 6.5, 6.6, 9.3, 9.4_
  - _依存: 2.5_

- [x] 2.9 テンプレートの作成と編集と削除と読み出しを作る

  Claude は、`backend/internal/announcement/template.go` に、テンプレートの一覧(ページ分け)、送る画面の選択肢、作成、読み出し、編集、削除と、テンプレートの入力の確認を作り、使う問い合わせを `announcements.sql` に足す
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Template'` が通る
  - 受入基準とテストの対応: 要件8の受入基準1は `template_integration_test.go` の「作り、直し、消せる」と「51文字の名前と同じ名前を断る」と「一覧に無い差し込みの文字列を断る」、受入基準4は「テンプレートを直しても消しても送信の件名と本文が変わらない」、要件1の受入基準4は「別の管理者が作ったテンプレートを読み、直せる」で確かめる。要件12の受入基準2のうちテンプレートに書けることは「テストのための差し込みの項目を受け付ける」で確かめる
  - _要件: 1.4, 8.1, 8.4, 12.2_
  - _依存: 2.6_

- [x] 2.10 予約の日時を過ぎた送信を送り始める `Dispatcher` の処理を作る

  Claude は、`backend/internal/announcement/dispatcher.go` に、接続を1つ借りて `pg_try_advisory_lock(4450700002)` を持ち続ける処理と、ロックを取った直後に `sending` の宛先の行を `unknown` にする処理と、送り始めのトランザクションと、60秒ごとの繰り返しと、タスク2.1で作った `Dispatcher` を起こす合図での起動を作る。送り始めのトランザクションは、宛先の行を `unnest` の1つの `INSERT` で作り、表示を終える日を過ぎていれば `notice_skipped_expired` を真にし、メールを含まない送信を `sent` にする。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Dispatcher'` が通る
  - 受入基準とテストの対応: 要件7の受入基準3は `dispatcher_integration_test.go` の「予約の日時の1分前では送り始めず、過ぎたら送り始める」と「送り始めに表示を終える日を過ぎていたら notice_skipped_expired が真になり、お知らせの宛先を作らない」、要件7の受入基準4は「予約の取り消しと送り始めが同時に起きても、どちらか一方だけが成り立つ」、要件7の受入基準7のうち送れたかどうか分からない行を送り直さないことは「ロックを取る前から sending の宛先の行は、ロックを取ると unknown になり、Mailer が呼ばれない」、要件3の受入基準4は「予約のあとに登録した利用者も送り始めの宛先に入る」、要件3の受入基準6のうちメールは送り始めの利用者だけに送ることは「送り始めのあとに登録した利用者の宛先の行を作らない」、要件4の受入基準4は「送らない宛先を理由付きの not_sent で作る」で確かめる。要件12の受入基準3のうち送り始めの宛先に効くことは「テストのための条件で送り始めの宛先が絞られ、メールとお知らせの両方に効く」で確かめる
  - _要件: 3.4, 3.6, 4.4, 7.3, 7.4, 7.7, 12.3_
  - _依存: 2.6_

- [x] 2.11 宛先ごとに1通ずつ送る `Dispatcher` の処理を作る

  Claude は、`dispatcher.go` に、`queued` の行を1件ずつ取り、退会と確認済みのメールアドレスを引き直し、`sending` にしてコミットしてから `Mailer` を呼び、結果と誤りの種類で行を変え、`SendRatePerSecond` の間を空け、残りの無い送信を `sent` にする処理と、止めるときに1通を終えてからロックを返す処理を作る
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Dispatcher'` が通る
  - 受入基準とテストの対応: 要件5の受入基準2と3は `dispatcher_integration_test.go` の「宛先ごとに名前を入れた件名と本文で送る」、要件3の受入基準5は「選んだ利用者が送る前に退会していたら withdrawn の not_sent」、要件7の受入基準7は「ロックを取った接続を pg_terminate_backend で切り、別の Dispatcher がロックを取り直しても、宛先ごとに Mailer が1回だけ呼ばれる」と「2つの Dispatcher を同時に動かしても、宛先ごとに Mailer が1回だけ呼ばれる」、要件7の受入基準8は「SendRatePerSecond を超えない間を空ける」と「1日の上限で行を queued に戻す」と「速さの上限を返されたら1秒待って同じ宛先に送り直す」と「どの宛先にも送れないを返されたら行を queued に戻し、その回の処理を終える」と、`internal/auth` のメールのテストを変えずに通すことで確かめる。要件7の受入基準6の土台は「残りの無い送信を sent にし finished_at を入れる」で確かめる。要件7の受入基準7のうち結果の分からない宛先を示すことは「時間切れと 5xx を返されたら行を unknown にして次の宛先に進む」、要件11の受入基準3は「この宛先だけ断られたを返されたら行を failed にする」と「行を pending にする前に結果が届いて delivered か failed になった行を上書きしない」、要件4の受入基準1は「送る直前に確認を済ませたメールアドレスが無くなった宛先を no_verified_email の not_sent にし、Mailer を呼ばない」で確かめる。要件9の受入基準3と4のうち送るメールに末尾の文が付くことは「重要でない送信では受信を止める文と URL を、重要な送信では受信の設定にかかわらず届く文を、本文の末尾に付けて Mailer に渡す」で確かめる
  - _要件: 3.5, 4.1, 5.2, 5.3, 7.6, 7.7, 7.8, 9.3, 9.4, 11.3_
  - _依存: 2.10_

- [x] 2.12 SES の結果を宛先の行に当てはめる `EventConsumer` を作る

  Claude は、`backend/internal/announcement/events.go` に、1つのメッセージを当てはめる `Apply(ctx, body)` と、SQS を待ち時間20秒・最大10件で読む繰り返しと、キューの URL を5分ごとに取り直す処理を作る。`EventConsumer` は、組み立てのときに今の時刻を返す関数を受け取り、行に書く時刻をその関数から取る。キューの名前が空のときは動かない
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'EventConsumer|Apply'` が通る
  - 受入基準とテストの対応: 要件4の受入基準3は `events_integration_test.go` の「Permanent の Bounce で failed になり、小文字にしたメールアドレスの SHA-256 の値が mail_suppressions に入る」、要件11の受入基準3は「Delivery で delivered」と「Reject で failed」と「sending と pending と unknown の行だけを変える」、要件7の受入基準7のうち結果が届いたら示すことは「unknown の行が Delivery で delivered になる」で確かめる。読めない本文の扱いは「読めない本文とタグの無い本文と知らない eventType で Apply が誤りを返し、行が変わらない」、SQS を読む繰り返しは `events_test.go` の「キューの名前が空なら動かない」と「書き込みに成功したメッセージだけを消す」で確かめる
  - _要件: 4.3, 7.7, 11.3_
  - _依存: 2.11_

- [x] 2.13 利用者のお知らせとログインしていない人のお知らせを作る

  Claude は、`backend/internal/announcement/notice.go` に、利用者のお知らせの一覧と読んでいない数と開いた中身と既読の記録と、ログインしていない人のお知らせ(`started_at` の新しい順)を作り、使う問い合わせを `announcements.sql` に足す。Claude は、このタスクのテストで使うお知らせを、タスク2.10で作る送り始めの処理で作る。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'Notice'` が通る
  - 受入基準とテストの対応: 要件10の受入基準1は `notice_integration_test.go` の「読んでいない数を数える」、受入基準2は「自分宛てのお知らせを新しい順に、題名と送った日と用途と既読で返す」、受入基準3は「中身を読んでも既読にならず、既読の記録で既読になる」、受入基準5は「表示を終える日を過ぎたものと取り下げたものを一覧と数とログインしていない人のお知らせから外す」、受入基準7は「ログインしていない人のお知らせは全員宛てだけを started_at の新しい順に返す」、要件3の受入基準6は「全員宛てのお知らせを送ったあとに登録した利用者にも出し、notifyUndeliverable のお知らせは出さない」、要件4の受入基準5は「notifyUndeliverable のお知らせをログインしていない人に出さない」、要件5の受入基準2と5は「利用者には名前を入れ、ログインしていない人には「ご利用者」を入れる」、要件9の受入基準2は「受信を止めた利用者にもお知らせを出す」で確かめる。受入基準2のうち出せないお知らせを開けないことは「自分宛てでないお知らせと、取り下げたお知らせと、表示を終える日を過ぎたお知らせの中身は、見つからない誤りを返す」で確かめる。要件12の受入基準1のうちお知らせの一覧に出ることは「テストのための用途がお知らせの一覧に出る」で確かめる
  - _要件: 3.6, 4.5, 5.2, 5.5, 9.2, 10.1, 10.2, 10.3, 10.5, 10.7, 12.1_
  - _依存: 2.10_

- [x] 2.14 送った記録の一覧と中身と宛先の一覧を作る

  Claude は、`backend/internal/announcement/history.go` に、送信の一覧(`created_at` の新しい順)と中身(メールの数、送れたかどうか分からない数、読んだ数、進み具合)と宛先の一覧を作り、使う問い合わせを `announcements.sql` に足す。このタスクは、大きなまとまり2の最後のタスクである
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/announcement/ -run 'History'` が通り、`/verify-backend` が成功する
  - 受入基準とテストの対応: 要件11の受入基準1は `history_integration_test.go` の「予約中、送っている途中、送り終えた、取り消した送信を新しい順に返す」、受入基準2は「中身に作成者と日時と状態と送る手段と用途と送り先の決め方と文と取り下げた日時を返す」、受入基準3は「届いた数、届かなかった数、結果待ちの数、送らなかった数、送れたかどうか分からない数を分けて数える」、受入基準4は「全員宛てでは送ったあとに登録して読んだ利用者も数える」、受入基準5は「宛先の一覧に名前とメールアドレスと結果と理由を返す」、受入基準6は「宛先と作成者が退会しても数が変わらず、宛先の一覧に withdrawn を返す」、受入基準7は「送った記録を消す操作が Service に無い」、要件7の受入基準6は「送り終えた数と残りの数を返す」、要件1の受入基準4は「別の管理者が作った送信も一覧に出る」で確かめる。テストの「送った記録を消す操作が Service に無い」は、`Service` の公開の関数の一覧を確かめる。要件12の受入基準1と3のうち送った記録に出ることは「テストのための用途と条件と値が中身に出る」で確かめる
  - _要件: 1.4, 7.6, 11.1, 11.2, 11.3, 11.4, 11.5, 11.6, 11.7, 12.1, 12.3_
  - _依存: 2.12, 2.13_

- [x] 3. 受信の設定と HTTP の受け口と起動をつなぐ
- [x] 3.1 ユーザー設定と登録で受信の設定を読み書きする

  Claude は、`backend/api/openapi.yaml` の `UserInfoResponse` と `UpdateUserInfoRequest` に `adminMailOptIn` を足し、`run-check.sh backend make generate` と `run-check.sh frontend pnpm run generate:api` で生成し直す。Claude は、`internal/users` の `update.go` と `userinfo.go` で受信の設定を読み書きし、`internal/httpapi` の `users.go` と `userresponses.go` で受け渡す。Claude は、`internal/auth` の `registration.go` の登録の途中の記録に `AdminMailOptOut` を足し、`createVerifiedUser` が記録から値を決めるようにする。記録に欄を書く処理は足さない
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/users/... ./internal/auth/... ./internal/httpapi/...` が通り、`run-check.sh frontend pnpm run typecheck` が通る
  - 受入基準とテストの対応: 要件9の受入基準1は `update_integration_test.go` の「adminMailOptIn を送ったときだけ受信の設定を変える」、`userinfo_integration_test.go` の「利用者の情報に adminMailOptIn を返す」、`internal/auth` の `emailverification` の結合テストの「欄の無い記録で登録を終えると受け取る設定になり、adminMailOptOut が真の記録では止める設定になる」と、`oidccallback` の結合テストの「外部のアカウントで作った利用者は受け取る設定になる」で確かめる
  - _要件: 9.1_

- [x] 3.2 管理者の送信の受け口を作る

  Claude は、`backend/api/openapi.yaml` に tag `admin` と、`/api/admin/announcement-catalog` `/api/admin/users` `/api/admin/announcements` の下の経路と型を足し、82〜84行の「`/api/admin/**` を受け付けない」の説明を、この spec の経路に合わせて直す。Claude は、`run-check.sh backend make generate` と `run-check.sh frontend pnpm run generate:api` で生成し直し、`backend/internal/httpapi/announcements.go` と `announcementresponses.go` で `Service` を呼んで答えに詰め替え、`server.go` の `Options` と `routes` に受け口を足し、`bodylimit.go` に `/api/admin/announcements` `/api/admin/announcements/preview` `/api/admin/announcements/preview/render` `/api/admin/announcements/test-mail` の POST の上限 256KB を足す
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/httpapi/...` が通る
  - 受入基準とテストの対応: 要件1の受入基準3は `announcements_test.go` の「役割 ADMIN の無い利用者の、このタスクで足した各経路は 403 で、偽の Service が呼ばれない」、要件11の受入基準7は「送った記録を消す経路が無い」、要件2の受入基準5は「入力の誤りを欄の名前ごとの文で 400 にする」、要件6の受入基準5は「テストのメールの要求の知らない欄を読み捨て、Service にログインしている利用者の ID だけを渡す」で確かめる。要件7の受入基準4と要件10の受入基準6は「取り消しと取り下げの、状態が合わない誤りを 409 に、見つからない誤りを 404 にする」、要件7の受入基準2は「scheduledAt を日本の時刻に直して Service に渡し、答えの scheduledAt に +09:00 を付ける」で確かめる。要件12の受入基準1から3は「テストのための用途と差し込みの項目と条件を足した Catalog の答えに、それらの名前と説明と選択肢が出て、Value と Match を返さない」で確かめる。本文の上限は `bodylimit_test.go` の「送信の4つの経路は 256KB まで受け付ける」で確かめる
  - _要件: 1.3, 2.5, 6.5, 7.2, 7.4, 10.6, 11.7, 12.1, 12.2, 12.3_

- [x] 3.3 管理者のテンプレートの受け口を作る

  Claude は、`backend/api/openapi.yaml` に `/api/admin/announcement-templates` の下の経路と型を足して生成し直し、`backend/internal/httpapi/announcements.go` と `announcementresponses.go` に、`Service` を呼んで答えに詰め替える処理を足し、`server.go` の `routes` に受け口を足し、`bodylimit.go` に `/api/admin/announcement-templates` の POST と PUT の上限 256KB を足す。
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/httpapi/...` が通る
  - 受入基準とテストの対応: 要件1の受入基準3は `announcements_test.go` の「役割 ADMIN の無い利用者のテンプレートの各経路は 403 で、偽の Service が呼ばれない」、要件8の受入基準1は「同じ名前と長すぎる名前を欄の名前ごとの文で 400 にする」、受入基準5は「DELETE で偽の Service の削除が呼ばれ、204 を返す」で確かめる。本文の上限は `bodylimit_test.go` の「テンプレートの POST と PUT は 256KB まで受け付ける」で確かめる
  - _要件: 1.3, 8.1, 8.5_
  - _依存: 3.2_

- [x] 3.4 お知らせの受け口とログイン無しの経路を作る

  Claude は、`backend/api/openapi.yaml` に tag `notices` と `/api/notices` と `/api/public/notices` の経路と型を足して生成し直し、`backend/internal/httpapi/notices.go` で `Service` を呼び、`internal/auth/middleware.go` の `isPublic` に `/api/public` を足す
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/httpapi/... ./internal/auth/ -run 'Notice|IsPublic|RequireLogin'` が通り、`run-check.sh frontend pnpm run typecheck` が通る
  - 受入基準とテストの対応: 要件10の受入基準7は `middleware_test.go` の「/api/public の下はログイン無しで通る」と `notices_test.go` の「/api/public/notices はログイン無しで答え、既読を記録しない」、受入基準3は「GET /api/notices/{id} は既読の処理を呼ばない」、受入基準2は「GET /api/notices/{id} は見つからない誤りを 404 にする」で確かめる
  - _要件: 10.2, 10.3, 10.7_

- [x] 3.5 `Dispatcher` と `EventConsumer` を起動し、止めるときに待つ

  Claude は、`backend/cmd/keirekipro/main.go` で、`announcement.Service` を `DefaultCatalog()` と SES のクライアントと SQS のクライアントと `config.Announcement` で組み立てて `httpapi.Options` に渡し、`Dispatcher` と `EventConsumer` を HTTP の受け口と同じ文脈の goroutine で起動する。Claude は、`main.go` が、止めるときに、HTTP の受け口を止めたあとに、`Dispatcher` と `EventConsumer` が終わるのを、今の待ち時間の90秒の中で待つようにする。このタスクは、大きなまとまり3の最後のタスクである
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./cmd/keirekipro/...` が通り、`/verify-backend` と `/verify-frontend` が成功する
  - 受入基準とテストの対応: 要件7の受入基準3のうち起動のときに動くことは `main_test.go` の「起動すると Dispatcher が動き、止めるときに終わりを待つ」と「キューの名前が空の test の設定では EventConsumer を動かさずに起動と停止ができる」、要件7の受入基準8のうち自動のメールが同じ受け口で動き続けることは「Dispatcher が動いていても認証のメールの受け口が答える」で確かめる。キューの名前がある本番の設定で `EventConsumer` が動くことは、Claude がタスク10.2で PR の本文に書く「マージのあとにすること」の手順で、所有者が本物の送信を送って確かめる。
  - _要件: 7.3, 7.8_

- [x] 4. SES の結果を受け取る AWS の資源を足す
- [x] 4.1 SES の結果の送り先と SQS とアラームを足す

  Claude は、`terraform/modules/ses/` の `main.tf` `variables.tf` `outputs.tf` に、design.md の「terraform/modules/ses」の節の資源と、アラームが知らせる SNS の topic の変数と、出力 `ses_events_queue_arn` を足す。Claude は、`terraform/main.tf` の `module "ses"` に `module.cloudwatch.sns_topic_arn` を渡す
  - 完了の確かめ方: `run-check.sh terraform terraform fmt -check -recursive` と `run-check.sh terraform terraform validate` が通る
  - 受入基準とテストの対応: 要件4の受入基準3と要件11の受入基準3の、結果がアプリに届く経路は、Claude がタスク10.2で PR の本文に書く「マージのあとにすること」の手順に従って、所有者が本番で確かめる。
  - _要件: 4.3, 11.3_

- [x] 4.2 タスクの役割にキューを読む権限を足し、モジュールをつなぐ

  Claude は、`terraform/modules/iam/` に変数 `ses_events_queue_arn` と、`sqs:ReceiveMessage` `sqs:DeleteMessage` `sqs:GetQueueUrl` を許す IAM のポリシーを足し、`terraform/main.tf` で ses のモジュールの出力を iam のモジュールに渡す。このタスクは、大きなまとまり4の最後のタスクである
  - 完了の確かめ方: `/verify-terraform` が成功する
  - 受入基準とテストの対応: 要件4の受入基準3と要件11の受入基準3は、タスク4.1と同じく、所有者が本番で確かめる
  - _要件: 4.3, 11.3_
  - _依存: 4.1_

- [x] 5. frontend の入口と共有の部品を作る
- [x] 5.1 lint の境界と、管理の画面の入口と経路を守る部品を作る

  Claude は、`frontend/.oxlintrc.json` を design.md の「所有者への提案: lint の境界の設定」のとおりに書き換える。Claude は、`frontend/src/config/paths.ts` に管理の画面とお知らせの画面の経路を、`frontend/src/routes/AdminGuard.tsx` を、`frontend/src/routes/AppRouter.tsx` に `ProtectedLayout` の下で `AdminGuard` が包む `/admin` の経路を作り、`frontend/src/components/ui/MainMenu.tsx` に役割 ADMIN の利用者だけに「管理」の項目を足す。Claude は、`frontend/e2e/regression/operations.ts` と `regression.spec.ts` の行き先の数の書き方を、足した経路に合わせて直す
  - 完了の確かめ方: `run-check.sh frontend pnpm run lint` と `run-check.sh frontend pnpm exec vitest run src/routes src/components/ui/__tests__/MainMenu.test.tsx` が通る。`run-check.sh frontend pnpm exec playwright test --list` が通る
  - 受入基準とテストの対応: 要件1の受入基準1は `MainMenu.test.tsx` の「ADMIN の利用者にだけ「管理」を出し、/admin/announcements に移る」、受入基準2は `AdminGuard.test.tsx` の「ADMIN の無い利用者には NotFound を出し、子の画面を描かない」と `AppRouter` のテストの「ログインしていない人が /admin を開くとログインの画面に移る」で確かめる
  - _要件: 1.1, 1.2_

- [x] 5.2 本文の URL をリンクにする部品と日時を選ぶ部品を作る (並行可)

  Claude は、`frontend/src/components/ui/LinkifiedText.tsx` と `DateTimePicker.tsx` を作り、`frontend/src/components/ui/index.ts` に足す
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/ui/__tests__/LinkifiedText.test.tsx src/components/ui/__tests__/DateTimePicker.test.tsx` が通る
  - 受入基準とテストの対応: 要件10の受入基準4は `LinkifiedText.test.tsx` の「http と https で始まる部分を rel="noopener noreferrer" のリンクにする」と「javascript: をリンクにしない」、要件2の受入基準6は「HTML を文字として出す」、要件7の受入基準2のうち分の単位で選ぶことは `DateTimePicker.test.tsx` の「日本時間の日付と時刻を分の単位で選び、ISO 8601 で返す」で確かめる
  - _要件: 2.6, 7.2, 10.4_
  - _対象の部品: LinkifiedText, DateTimePicker_

- [x] 5.3 上部の帯に読んでいないお知らせの数を出す

  Claude は、`frontend/src/hooks/useGetUnreadNoticeCount.ts` と `frontend/src/components/ui/NoticeBell.tsx` を作り、`frontend/src/hooks/index.ts` と `frontend/src/components/ui/index.ts` に足し、`frontend/src/components/layouts/ProtectedLayout.tsx` の題名と `ThemeSwitch` の間に `NoticeBell` を置く。Claude は、`ProtectedLayout` を描く今のテストに、読んでいない数の要求の答えを足す。Claude は、`frontend/e2e/regression/fixtures.ts` と `frontend/e2e/smoke.spec.ts` と `frontend/e2e/email-verification.spec.ts` に `GET /api/notices/unread-count`(数は0)の既定の答えを足す。このタスクは、大きなまとまり5の最後のタスクである
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components` と `run-check.sh frontend pnpm exec playwright test --list` が通り、`/verify-frontend` が成功する
  - 受入基準とテストの対応: 要件10の受入基準1は `NoticeBell.test.tsx` の「数が1以上なら数を出し、0なら鈴だけを出す」と「押すと /notices に移る」と「数を取れないときは鈴だけを出す」と、`ProtectedLayout.test.tsx` の「上部の帯に NoticeBell を出す」で確かめる。足した要求で今の画面の動きが変わらないことは、基準を作り直すタスク10.3の push で動く CI の `regression.spec.ts` と `smoke.spec.ts` と `email-verification.spec.ts` で確かめる
  - _要件: 10.1_
  - _依存: 3.4_

- [x] 6. お知らせの画面を作る
- [x] 6.1 お知らせの一覧と開いた画面を作る

  Claude は、`frontend/src/features/notice/` に `NoticeListContainer.tsx` と `NoticeDetailContainer.tsx` と hook と `index.ts` を、`frontend/src/pages/NoticeList.tsx` と `NoticeDetail.tsx` を作り、`AppRouter.tsx` に経路を足す
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/notice` が通る
  - 受入基準とテストの対応: 要件10の受入基準2は `NoticeListContainer.test.tsx` の「新しい順に20件ずつ、未読か既読と題名と送った日と用途を出す」、受入基準3は `NoticeDetailContainer.test.tsx` の「本文を描いたあとに既読の要求を1回だけ送り、一覧と数を無効にする」と一覧のテストの「一覧を出しても既読の要求を送らない」、受入基準4は「本文の URL をリンクにする」で確かめる
  - _要件: 10.2, 10.3, 10.4_

- [x] 6.2 ランディングページとログインの画面にお知らせを出す

  Claude は、`frontend/src/features/notice/components/PublicNoticeList.tsx` を作り、`LandingPage.tsx` の最初の見出しとボタンの下と、`Login.tsx` のログインの欄の上に置く。今は2つの画面を描くテストが無いので、Claude は、`frontend/src/pages/__tests__/LandingPage.test.tsx` と `Login.test.tsx` を新しく作る。Claude は、`frontend/e2e/regression/fixtures.ts` と `smoke.spec.ts` と `email-verification.spec.ts` に `GET /api/public/notices`(空の一覧)の既定の答えを足す。このタスクは、大きなまとまり6の最後のタスクである
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/notice src/pages` と `run-check.sh frontend pnpm exec playwright test --list` が通り、`/verify-frontend` が成功する
  - 受入基準とテストの対応: 要件10の受入基準7は `PublicNoticeList.test.tsx` の「題名と送った日と本文の始めの100文字を出し、続きを読むで全体を出す」と「お知らせが無いときと取れないときは欄を出さない」と「既読の要求を送らない」と、`LandingPage.test.tsx` と `Login.test.tsx` の「お知らせの欄を置く」で確かめる。要件5の受入基準5は「答えの「ご利用者」をそのまま出す」で確かめる。足した要求で今の画面の動きが変わらないことは、基準を作り直すタスク10.3の push で動く CI の E2E のテストで確かめる
  - _要件: 5.5, 10.4, 10.7_

- [x] 7. 管理の画面を作る
- [x] 7.1 送る画面の書きかけと、お知らせの欄をメールに合わせる判定を作る

  Claude は、`frontend/src/features/admin/stores/announcementDraftStore.ts` を `createStore` で、`frontend/src/features/admin/utils/draftSync.ts` を作る
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/stores src/features/admin/utils` が通る
  - 受入基準とテストの対応: 要件2の受入基準4は `draftSync.test.ts` の「両方で touched が偽の欄だけをメールに合わせる」と「取り消した予約から開いた書きかけを合わせない」、要件8の受入基準2は「テンプレートを選ぶと置き換えて touched を偽に戻す」、要件4の受入基準5は「メールの内容をコピーでお知らせの欄に入れ、touched を変えない」で確かめる
  - _要件: 2.4, 4.5, 8.2_

- [x] 7.2 送る画面の送る手段と用途と日時と文の欄を作る

  Claude は、`frontend/src/features/admin/components/AnnouncementComposeContainer.tsx` と `PlaceholderHint.tsx` と管理の画面の hook と `frontend/src/features/admin/index.ts` と `frontend/src/pages/AdminAnnouncementNew.tsx` を作り、`AppRouter.tsx` に経路を足す。送る画面は、配信方法とテンプレートと種別と配信日時とメールとお知らせの欄を出す。配信日時の初期の値は「今すぐ配信」にする。送る画面は、サービス停止中の日時を指定すると再開後に配信されることの案内を、「日時を指定」のときだけ出す。送る画面は、お知らせの枠の差し込みの案内を、「お知らせのみ」のときだけ出す。送る画面は、「メールとお知らせ」のときは、メールに合わせることの案内を出す。送る手段を選んでいないときは、送る画面は、どちらの案内も出さない。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/components/__tests__/AnnouncementComposeContainer.test.tsx src/features/admin/components/__tests__/PlaceholderHint.test.tsx` が通る
  - 受入基準とテストの対応: 要件2の受入基準1は `AnnouncementComposeContainer.test.tsx` の「開いたときに配信方法を選んでいない」と「配信方法を選ぶまで確認画面へ進めない」、受入基準2は「種別が1つなら選んだ状態で出す」、受入基準3と7は「お知らせを含むとタイトルと本文と掲載終了日の欄を出す」、受入基準5は「長すぎる件名と 400 の欄の名前ごとの文を欄の下に出す」、受入基準8は「メールを含むと重要なお知らせの欄を出す」、要件5の受入基準1は `PlaceholderHint.test.tsx` の「カタログの差し込みの項目と書き方を出す」、受入基準4は「使えない差し込みの文字列の 400 の文を出す」、要件7の受入基準1と2は「今すぐ配信を初期の値にし、日時を指定で日時の欄と停止中の案内を出す」と「今より前の日時の文を出す」、要件8の受入基準2は「テンプレートを選ぶと件名と本文と重要なお知らせが入る」、要件2の受入基準4は「メールとお知らせで件名を直すとタイトルも同じ文になり、タイトルを書き換えたあとは合わせない」で確かめる。要件12の受入基準1と2は「カタログの答えにテストのための種別と差し込みの項目を足すと、選択肢と案内に出る」で確かめる
  - _要件: 2.1, 2.2, 2.3, 2.4, 2.5, 2.7, 2.8, 5.1, 5.4, 7.1, 7.2, 8.2, 12.1, 12.2_
  - _依存: 3.2, 3.3, 5.2, 7.1_

- [x] 7.3 送る画面の送り先の欄と、メールを送れない人へのお知らせの欄を作る

  Claude は、`AudienceSelector.tsx` と `UserSearchField.tsx` と `SelectedUserTable.tsx` を作り、送る画面に配信対象の欄と、メールのみのときの「配信設定」の注意の枠とチェックと「メールの内容をコピー」を足す。Claude は、`/admin/announcements/new?from=<送信の ID>` で取り消した予約を書きかけとして開く処理を足す
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/components` が通る
  - 受入基準とテストの対応: 要件3の受入基準1は `AudienceSelector.test.tsx` の「開いたときに配信対象を選んでいない」と「配信対象を選ぶまで確認画面へ進めない」と「確認画面から戻ると選んだ配信方法と配信対象と利用者と条件を残す」、受入基準2は `UserSearchField.test.tsx` の「入れ終えて300ミリ秒後に探し、候補にユーザー名とメールアドレスと登録日を出し、押すと表に足す」、受入基準3は「カタログの条件を選択肢に出す」、要件4の受入基準5は `AnnouncementComposeContainer.test.tsx` の「メールのみで mailUndeliverable が1以上なら注意の枠とチェックを出し、チェックでお知らせの枠と N 人の案内を出す」、要件7の受入基準5は「from で開くと文と掲載終了日と重要なお知らせを入れ、配信方法と配信対象とチェックを選ばず、同じ配信対象を選ぶと利用者か条件を入れ、退会した利用者を外して知らせる」で確かめる。要件12の受入基準3は「テストのための日付の条件と選択肢の条件の値の欄を出し、値のない条件では欄を出さない」で確かめる
  - _要件: 2.1, 3.1, 3.2, 3.3, 4.5, 7.5, 12.3_

- [x] 7.4 確認する画面と保存のしかたを尋ねる画面を作る

  Claude は、`AnnouncementConfirmContainer.tsx` と `TemplateSaveDialog.tsx` と `frontend/src/pages/AdminAnnouncementConfirm.tsx` を作り、`AppRouter.tsx` に経路を足す
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/components/__tests__/AnnouncementConfirmContainer.test.tsx src/features/admin/components/__tests__/TemplateSaveDialog.test.tsx` が通る
  - 受入基準とテストの対応: 要件6の受入基準1は `AnnouncementConfirmContainer.test.tsx` の「配信するか予約するを押したときだけ送信の要求を送る」、受入基準2は「人数とメールを送れない人数と受信停止の人数を出し、予約の全員と条件では変わりうることを添える」、受入基準3は「宛先を選ぶと差し込んだあとのメールとお知らせを出す」、受入基準4は「テストメールの 204 と 400 の文を出す」、要件4の受入基準5は「メールを送れない人数を出す」、要件8の受入基準3は `TemplateSaveDialog.test.tsx` の「テンプレートから入れた文を書き換えて確定すると尋ね、上書きと新しい名前と保存しないを選べ、どれでも配信詳細に移る」と「同じ名前の 400 では閉じずに欄の下に文を出す」で確かめる
  - _要件: 4.5, 6.1, 6.2, 6.3, 6.4, 8.3_

- [x] 7.5 送った記録の一覧と宛先の表を作る

  Claude は、`AnnouncementListContainer.tsx` と `RecipientTable.tsx` と `frontend/src/pages/AdminAnnouncementList.tsx` を作り、`AppRouter.tsx` に経路を足す。状態の文言は「予約中」「配信中」「配信済み」「キャンセル済み」、対象外の理由の文言は「メールアドレス未確認」「メール受信停止中」「配信不可アドレス」「退会済み」にする
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/components/__tests__/AnnouncementListContainer.test.tsx src/features/admin/components/__tests__/RecipientTable.test.tsx` が通る
  - 受入基準とテストの対応: 要件11の受入基準1は `AnnouncementListContainer.test.tsx` の「新しい順に20件ずつ状態と日時と件名と配信方法と種別と作成者を出す」、受入基準5と6は `RecipientTable.test.tsx` の「ユーザー名とメールアドレスと配信結果と対象外の理由を20件ずつ出し、退会した宛先は(退会済み)と - を出す」、要件7の受入基準6のうち一覧に出すことは一覧のテストの「配信中の行に送り終えた数と全体の数を出す」で確かめる
  - _要件: 7.6, 11.1, 11.5, 11.6_

- [x] 7.6 送った記録の中身の画面を作る

  Claude は、`AnnouncementDetailContainer.tsx` と `frontend/src/pages/AdminAnnouncementDetail.tsx` を作り、`AppRouter.tsx` に経路を足す。`AnnouncementDetailContainer` は、取り消しが 409 を返したら中身を読み直し、状態がキャンセル済みなら「この予約は既にキャンセルされています。」を、配信中か配信済みなら「この配信は既に開始されているため、キャンセルできません。」を出す。取り下げが 409 を返したら「このお知らせは既に掲載を終了しています。」を出して読み直す
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin/components/__tests__/AnnouncementDetailContainer.test.tsx` が通る
  - 受入基準とテストの対応: 要件11の受入基準2は `AnnouncementDetailContainer.test.tsx` の「中身の枠に作成者と日時と状態と配信対象と条件の値と掲載終了日と取り下げた日時と管理者を出す」と「配信内容の枠に送る手段にある文だけを出す」、受入基準3は「配信成功と配信失敗と確認中と不明と対象外を出す」、受入基準4は「既読の数を出す」、要件7の受入基準3は「noticeSkippedExpired が真なら案内を出し、掲載を終了するを出さない」、受入基準4は「予約中に予約をキャンセルを出し、尋ねてから取り消し、409 では読み直した状態で文を出し分ける」、受入基準5は「キャンセル済みにこの内容で新規作成を出し、from 付きの経路に移る」、受入基準6は「配信中は配信済み N / 残り N を出し、10秒ごとに読み直す」、要件10の受入基準6は「尋ねてから掲載を終了し、409 で文を出して読み直す」で確かめる
  - _要件: 7.3, 7.4, 7.5, 7.6, 10.6, 11.2, 11.3, 11.4_
  - _依存: 7.5_

- [x] 7.7 テンプレートの一覧と編集の画面を作る

  Claude は、`TemplateListContainer.tsx` と `TemplateEditContainer.tsx` と `frontend/src/pages/AdminTemplateList.tsx` と `AdminTemplateEdit.tsx` を作り、`AppRouter.tsx` に経路を足す。このタスクは、大きなまとまり7の最後のタスクである
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/admin` が通り、`/verify-frontend` が成功する
  - 受入基準とテストの対応: 要件8の受入基準1は `TemplateEditContainer.test.tsx` の「作り、直し、名前の文字数と上限の50を出す」と「同じ名前の 400 の文を名前の欄の下に出す」と `TemplateListContainer.test.tsx` の「名前の順に20件ずつ出し、長い名前を省いてマウスを重ねると全文を出す」、受入基準5は「削除を押すと尋ね、はいのときだけ削除の要求を送る」、要件5の受入基準1は「差し込みの案内を出す」で確かめる
  - _要件: 5.1, 8.1, 8.5_

- [x] 8. ユーザー設定に受信の設定を足す
- [x] 8.1 ユーザー設定の画面に受信の設定の切り替えを置く

  Claude は、`frontend/src/features/user/components/AdminMailOptInSwitch.tsx` を作り、`frontend/src/features/user/index.ts` に足し、`SettingUserForm.tsx` の2段階認証の切り替えの下に置き、`SettingUserContainer.tsx` が値の変わったときだけ `adminMailOptIn` を送るようにし、`frontend/src/types/user.ts` と `frontend/src/utils/userUtils.ts` に `adminMailOptIn` を足す。このタスクは、大きなまとまり8の最後のタスクである
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/user src/utils` が通り、`/verify-frontend` が成功する
  - 受入基準とテストの対応: 要件9の受入基準1は `AdminMailOptInSwitch.test.tsx` の「スイッチと重要なお知らせは届く説明を出す」と `SettingUserContainer.test.tsx` の「値が変わったときだけ adminMailOptIn を送る」と `userUtils.test.ts` の「adminMailOptIn を詰め替える」で確かめる
  - _要件: 9.1_
  - _依存: 3.1_

- [x] 9. 図と文書を新しい機能に合わせる
- [x] 9.1 README と設計図を直す

  Claude は、`README.md` の構成図の AWS のノード(SQS と EventBridge)と技術の表の SES の行を、`doc/設計図/ER図.md` に V8 の表と `users.admin_mail_opt_in` を、`doc/設計図/パッケージ図.md` に `internal/announcement` と依存の向きを足す。Claude は、書き終えたあとに、3つのファイルを `doc/CLAUDE.md` の「書き終えたら読み直すこと」で読み直す
  - 完了の確かめ方: 3つのファイルの図が、`V8__create_announcement_tables.sql` の表と列と、`internal/announcement` の読み込みと食い違わない
  - 受入基準とテストの対応: このタスクが確かめる受入基準は無い

- [x] 9.2 steering と backend のガイドを直す

  Claude は、`.kiro/steering/product.md` 55行の「管理画面は存在しない」を、この spec の管理の画面に合わせて直す。Claude は、`.kiro/steering/tech.md` と `.kiro/steering/structure.md` の機能のパッケージの一覧と、`backend/CLAUDE.md` のパッケージの表に `internal/announcement` を足す
  - 完了の確かめ方: 4つのファイルで、機能のパッケージの一覧が `backend/internal/` の下のフォルダと同じになり、管理の画面が無いと書いた文が残っていない
  - 受入基準とテストの対応: このタスクが確かめる受入基準は無い

- [x] 10. E2E のテストを足し、1回目の PR を出す
- [x] 10.1 管理者の送る流れと利用者のお知らせの流れの E2E のテストを書く

  Claude は、`frontend/e2e/announcement.spec.ts` に、design.md の「テストの方針」の「画面を通しで操作するテスト」の8つの場合を、`page.route` の答えで書く
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、8つの場合を一覧に出す。CI での成功と、壊して失敗することはタスク10.3で確かめる
  - 受入基準とテストの対応: 要件1の受入基準1と2は `announcement.spec.ts` の「管理者でない利用者のメニューに管理が出ず、管理の画面の URL でページが見つからない画面が出る」、要件2の受入基準1と要件3の受入基準1と要件6の受入基準1と2は「送る手段と配信対象を選ぶまで確認画面に進めず、選ぶと人数が出て、確定で配信詳細に移る」、要件8の受入基準3は「テンプレートから入れた本文を書き換えて確定すると保存のしかたを尋ねる」、要件11の受入基準2と要件7の受入基準6は「配信詳細にメールとお知らせの文が出て、配信中の一覧の行に送り終えた数と全体の数が出る」、要件3の受入基準2は「候補にユーザー名とメールアドレスと登録日が出て、押すと表に足す」、要件7の受入基準3は「noticeSkippedExpired の配信詳細に案内が出て、掲載を終了するが出ない」、要件10の受入基準1と3と4は「読んでいないお知らせの数が出て、開くと既読の要求が送られ、URL がリンクになる」、受入基準7は「ランディングページとログインの画面に全員宛てのお知らせが出る」で確かめる
  - _要件: 1.1, 1.2, 2.1, 3.1, 3.2, 6.1, 6.2, 7.3, 7.6, 8.3, 10.1, 10.3, 10.4, 10.7, 11.2_
  - _依存: 5.3, 6.2, 7.7_

- [x] 10.2 `/ship-it` で1回目の PR を出す

  Claude は、`/ship-it` で、この spec の文書を入れて1回目の PR を出す。`baseline/requests.json` の基準には、この spec の画面が足した読んでいない数の要求とお知らせの要求が無いので、CI の入れ替えの前とあとを比べる E2E のテストは失敗する。この失敗は見込みどおりなので、Claude は、`/ship-it` の CI の見届けでこの失敗を同じ失敗の回数に数えず、タスク10.3で直す。Claude は、PR の本文の「マージのあとにすること」に、所有者がする次の手順を書く。所有者は、`terraform apply` を打ち、本番へデプロイする。所有者は、SES の送る上限と試用の制限が外れていることを確認する。所有者は、送り先を「ユーザーを指定」にして自分だけに本物の送信を1件送り、配信詳細で「配信成功」になることを確認する。「確認中」のまま残ったときは、所有者は、送り直しの尽きたメッセージを置くキューのメッセージを見る。Claude が読み方を直したあとに、所有者は、AWS マネジメントコンソールの SQS の「DLQ の再処理の開始」で、そのメッセージをもとのキューに戻す。
  - 完了の確かめ方: PR が作られ、PR の本文に `Spec: .kiro/specs/admin-mail-and-notice` と `Refs: #444` と「承認が要る理由」と「main に入れたときに本番で起きること」と「マージのあとにすること」がある。PR の本文に `Closes #444` が無い。CI の検査のうち、入れ替えの前とあとを比べる E2E のテストのほかが成功する
  - 受入基準とテストの対応: 要件4の受入基準3と要件11の受入基準3の本番の経路と、要件7の受入基準7のうち本番で結果を受け取ることは、「マージのあとにすること」の本物の送信で所有者が確かめる
  - _要件: 4.3, 7.7, 11.3_
  - _依存: 10.1_

- [x] 10.3 基準を作り直し、新しい E2E のテストを壊して確かめる

  Claude は、`gh run download` で CI の成果物 `e2e-smoke-report` を取り出し、記録から `frontend/e2e/regression/baseline/requests.json` を作り直してコミットし、実装のメモの「新しく書いた E2E のテストの完了条件4」の順で、一時のコミットと一緒にタスク10.2の PR に push する
  - 完了の確かめ方: 実装のメモの3つの push で、1つ目と2つ目の push の CI の E2E のテストがメモに書いた場合だけ失敗し、3つ目の push の CI の E2E のテストを含むすべての検査が成功する
  - 受入基準とテストの対応: 要件10の受入基準1と7で足した要求で今の画面の動きが変わらないことは、作り直した基準での CI の `regression.spec.ts` と `smoke.spec.ts` と `email-verification.spec.ts` の成功で確かめる。タスク10.1で `announcement.spec.ts` の場合に対応させた受入基準は、3つ目の push の CI の `announcement.spec.ts` の成功で確かめる
  - _要件: 10.1, 10.7_
  - _依存: 10.2_

- [ ] 11. 2回目の PR で、新規登録の画面に受信の設定のチェックを足す
- [ ] 11.1 登録の要求の受信の設定を、登録の途中の記録に書く

  Claude は、`backend/api/openapi.yaml` の `UserRegistrationRequest` に任意の `adminMailOptIn` を足して生成し直し、`internal/auth` の登録の受け付けで、`adminMailOptIn` が偽のときだけ記録に `adminMailOptOut: true` を書く
  - 完了の確かめ方: `run-check.sh backend go test -race -count=1 ./internal/auth/... ./internal/httpapi/...` が通る
  - 受入基準とテストの対応: 要件9の受入基準1は `registration` の結合テストの「adminMailOptIn が偽なら記録に adminMailOptOut を書き、真か無いときは書かない」と「偽で登録を終えると止める設定の利用者になる」で確かめる
  - _要件: 9.1_
  - _保留: 1回目の PR が main に入り、そのあとの `release.yaml`(Production Release)の実行が成功したあとに、Claude がタスク11.1を行う_

- [ ] 11.2 新規登録の画面に受信の設定のチェックを置く

  Claude は、`UserRegisterForm.tsx` のプライバシーポリシーのチェックの下に、チェックを入れた状態の「運営からのお知らせメールを受け取る」と注意の文を置き、`UserRegisterContainer.tsx` が `adminMailOptIn` を送るようにする
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/auth` が通る
  - 受入基準とテストの対応: 要件9の受入基準1は `UserRegisterForm.test.tsx` の「チェックを入れた状態で出し、注意の文を出し、登録のボタンを押せるかに関わらない」と `UserRegisterContainer.test.tsx` の「チェックを外すと adminMailOptIn に偽を送る」で確かめる
  - _要件: 9.1_
  - _依存: 11.1_
  - _保留: 1回目の PR が main に入り、そのあとの `release.yaml`(Production Release)の実行が成功したあとに、Claude がタスク11.2を行う_

- [ ] 11.3 `/ship-it` で2回目の PR を出し、登録の操作の基準を作り直す

  Claude は、`/ship-it` で2回目の PR を出す。登録の要求の本文が変わるので、CI の入れ替えの前とあとを比べる E2E のテストは失敗する。この失敗は見込みどおりなので、Claude は、この失敗を同じ失敗の回数に数えない。Claude は、CI の成果物の記録から `baseline/requests.json` の登録の操作の基準を作り直して push する。このタスクは、大きなまとまり11の最後のタスクである
  - 完了の確かめ方: `/verify-backend` と `/verify-frontend` が成功し、基準を作り直した push の CI のすべての検査が成功する。PR の本文に `Spec: .kiro/specs/admin-mail-and-notice` と `Refs: #444` と `Closes #444` がある
  - 受入基準とテストの対応: 要件9の受入基準1のうち登録の要求に受信の設定が載ることは、作り直した基準での CI の `regression.spec.ts` の成功と、基準の違いが登録の要求の `adminMailOptIn` だけであることで確かめる
  - _要件: 9.1_
  - _依存: 11.2_
  - _保留: 1回目の PR が main に入り、そのあとの `release.yaml`(Production Release)の実行が成功したあとに、Claude がタスク11.3を行う_

## 実装のメモ

- PR の分け方と進め方: 次の5つのとおりに進める
  - 1回目の PR: 大きなまとまり1から10を、今のブランチ `feat/admin-mail-and-notice` で進める。`/kiro-impl` は、`_保留:_` のある大きなまとまり11を飛ばす
  - 1回目の PR の出し方: PR は、タスク10.2の `/ship-it` で出す。`/kiro-impl` の最後の `/kiro-validate-impl` は、タスク10.3のあとに流す。直すところがあれば、Claude は、直したあとに `/ship-it` で同じ PR に push する
  - 2回目の PR の保留の条件の確かめ方: 所有者が2回目の PR のために `/kiro-impl admin-mail-and-notice` を打ったら、親の会話の Claude は、Step 3 でタスクを1つずつ実装する繰り返しを始める前に、`gh pr list --state merged` で1回目の PR が main に入ったことを、`gh run list --workflow release.yaml` でそのあとの実行が成功したことを確かめる
  - 条件を満たしたときと満たしていないとき: 満たされていれば、親の会話の Claude は、main から新しいブランチを作り、タスク11.1から11.3の `_保留:_` の行だけを消してコミットしてから進める。満たされていなければ、何が足りないかを所有者に示して止まる
  - `/kiro-validate-impl` の範囲: `/kiro-validate-impl` は、その PR で進めた大きなまとまりだけを判定する。1回目の PR では、`_保留:_` のまま残した大きなまとまり11を未完了として扱わない
- 承認の要る PR: 1回目の PR は、マイグレーションとゲート設定ファイル(`backend/sqlc.yaml` `frontend/.oxlintrc.json`)を含むので、所有者が承認するまで自動でマージされない。この2つのゲート設定ファイルは、承認された spec のタスクとして Claude が書き換える。PR の本文には、「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄を書き、PR を作ったときの所有者への返事に、この2つの欄をそのまま写す
- PR の本文: この spec の PR の本文には、`Spec: .kiro/specs/admin-mail-and-notice` と `Refs: #444` を書く。1回目の PR の本文には `Closes #444` を書かず、2回目の PR の本文に書く。1回目の PR のマージで Issue #444 が閉じると、大きなまとまり11が残っているのに `/start #444` で着手できなくなるためである。`/ship-it` は、PR の本文に `Closes` を必ず書くと決めている。それでも、Claude は、この spec では、frontend-modernization の途中の PR #1116 と同じく、途中の PR の本文に `Closes` を書かない。`close-linked-issues.yaml` は、`Refs:` だけに書いた Issue を閉じずに、その Issue に、開いたままであることを知らせるコメントを付ける。1回目の PR のマージのあと、`/ship-it` は、tasks.md にタスクが残り Issue #444 が開いているので、`/start #444` を案内する
- コマンドの書き方: タスクの `run-check.sh backend` と `run-check.sh frontend` と `run-check.sh terraform` は、作業フォルダの最上位で打つ `bash .claude/scripts/parallel/run-check.sh <領域>` を指す。結合テストを含むテストは時間がかかるので、2分を超えそうなときは、Claude は、Bash の `run_in_background` で流す
- 生成したコード: 仕様書を直したタスクでは、Claude は、`make generate` と `pnpm run generate:api` の両方を流し、`internal/httpapi/gen` と `frontend/src/lib/api/generated` を手で直さない。`announcements.sql` を直したタスクでは、Claude は `make generate` を流す
- マイグレーションのテストの期待: タスク1.1で V8 を足すと、埋め込んだマイグレーションの数と版の一覧が変わる。Claude は、タスク1.1に挙げた期待を V8 を含む形に直し、Flyway が書いた V1〜V7 の検査の値の一覧(`flywayHistory`)は変えない
- frontend の部品の公開: Claude は、feature の外から使う部品と hook を、その feature の `index.ts` と、`frontend/src/components/ui/index.ts` と `frontend/src/hooks/index.ts` の索引から出す
- E2E のテスト: frontend のコンテナには Playwright のブラウザが無いので、E2E のテストは CI でだけ流れる。途中の小タスクでは、Claude は `run-check.sh frontend pnpm exec playwright test --list` で、テストのファイルが読めて場合が一覧に出ることを確かめる
- 新しく書いた E2E のテストの完了条件4: E2E のテストは CI でだけ流れるので、Claude は、新しく書いた E2E のテストを、作業フォルダの外の写しでなく、一時のコミットを push して CI で失敗させて確かめる。1回目の PR は、所有者が承認するまで自動でマージされない。それでも、Claude は、CI が成功する push を、最後に一時のコミットを戻した push だけにする。Claude は、タスク10.3で次の順に push する
  1. Claude は、作り直した基準のコミットと、1つ目の一時のコミットを一緒に push する。1つ目の一時のコミットは、`announcement.spec.ts` の8つの場合ごとに、テストの期待の値を1つ変える。Claude は、CI の E2E のテストの報告で、期待の値を変えた8つの場合がすべて失敗し、ほかの場合が成功したことを確かめる
  2. Claude は、1つ目の一時のコミットを `git revert` で戻したコミットと、2つ目の一時のコミットを一緒に push する。2つ目の一時のコミットは、作り直した `baseline/requests.json` の、読んでいない数の要求かお知らせの要求を含む操作ごとに、値を1つずつ変える。Claude は、CI の E2E のテストの報告で、値を変えた操作の `regression.spec.ts` の場合がすべて失敗し、`smoke.spec.ts` と `email-verification.spec.ts` と `announcement.spec.ts` の場合が成功したことを確かめる
  3. Claude は、2つ目の一時のコミットを `git revert` で戻して push し、CI のすべての検査が成功することを確かめる
- 入れ替えの前とあとを比べる E2E のテストの基準: この spec の画面は、ログインした画面で読んでいない数の要求を、ランディングページとログインの画面でお知らせの要求を足すので、`baseline/requests.json` の記録が変わる。Claude は、タスク10.3と11.3のほかで基準を書き換えない。作り直すときは、Claude は、作り直す前とあとの記録の違いが、足した2つの要求と、11.3では登録の要求の `adminMailOptIn` だけであることを確かめる。ほかの違いがあれば、コードを直す
- 公開のリポジトリ: Claude は、まだ直していないセキュリティの穴を、Issue、PR、コミット、spec の本文に書かない
- 入力の誤りの欄の名前: design.md の欄の名前の一覧に名前の無い2つの誤りは、要求の `AnnouncementInput` の場所の名前で返す。お知らせだけの送信の重要の指定は `mail.important`、メールだけでないときの `notifyUndeliverable` は `notifyUndeliverable` である(タスク2.5)
- テンプレートの一覧のページ: `Service.ListTemplates` は、page と size の範囲(0以上と1〜100)を確かめない。テンプレートの一覧の受け口を作るタスクで、HTTP の受け口が design.md の「Template」の範囲を確かめ、size を省いたときは20にする
- 送る処理のログ: `announcement.Deps.Logger` は、渡さないと何も書かないログになる。タスク3.5で `main.go` が `Service` を組み立てるときは、HTTP の受け口と同じロガーを渡し、`Dispatcher` の ERROR のログが本番で出るようにする
- SES の結果のキュー: `EventConsumer` は、`announcement.Deps.Queue` の SQS のクライアントでキューを読む(タスク2.12)。タスク3.5で `main.go` が `Service` を組み立てるときは、`Deps.Queue` に `clients.SQS` を渡す。渡さないと、`EventConsumer` は動かない
- お知らせの一覧のページ: `Service.ListNotices` も、page と size の範囲を確かめない(タスク2.13)。お知らせの受け口を作るタスク3.4で、HTTP の受け口が page(0以上)と size(1〜100、省いたら20)を確かめる
- 送った記録のページ: `Service.ListAnnouncements` と `Service.ListRecipients` も、page と size の範囲を確かめない(タスク2.14)。送った記録の受け口を作るタスク3.2で、HTTP の受け口が page(0以上)と size(1〜100、省いたら20)を確かめる。答えの `AnnouncementDetail` と `AnnouncementSummary` の欄は、`history.go` の同じ名前の型の欄から作る
- 受信の設定の frontend の型: タスク3.1で `UserInfoResponse` に `adminMailOptIn` が増えたが、`User` の型と `toUser` に足すのはタスク8.1である。それまで `toUser` は `adminMailOptIn` を写さないので、`useUpdateUserInfo.test.ts` の外部認証の一覧が null の場合は、ストアに渡す値を `User` の型の値で書いた。タスク8.1で `User` に欄を足すと、この値に欄を足すよう型の検査が求める
- ログインしていない人のお知らせの frontend の呼び出し: orval が生成した `listPublicNotices`(タスク3.4)は、ほかの操作と同じく `protectedFetch` を使う。`GET /api/public/notices` は 401 を返さないので今は困らないが、`PublicNoticeList` を作るタスクでは、ログインしていない画面で呼んでも、401 のときの画面の移動やトークンの作り直しが起きないことを確かめる
- 起動の入口のテスト: `/api/users/me` などの答えに欄を足すタスクは、`backend/cmd/keirekipro/main_test.go` の `TestRun_PassesUserHandlers` の期待の本文も合わせる。タスク3.1 は `./cmd/keirekipro/...` を流さず、タスク3.5 で期待の本文に `adminMailOptIn` を足した
- 上部の帯を描くテスト: 上部の帯(`ProtectedLayout`)は、読んでいないお知らせの数を取り、メニューが利用者の役割(`roles`)とパスの一覧の `paths.admin` を読む。上部の帯を描くテストと `@/components/ui` を読み込むテストは、読んでいない数の要求に答え、仮の利用者に `roles` を持たせ、`@/config/paths` を差し替えるときは `importOriginal` で元の一覧を広げる(タスク5.3)。タスク6.2で `GET /api/public/notices` を足すときも、同じく、公開の画面を描く今のテストに答えを足す
- admin の index の並び: `frontend/src/features/admin/stores/announcementDraftStore.ts` は、初めの状態を作るときに `initialAnnouncementDraft` を index から読む。index を通した読み込みは循環になるので、Claude は、`frontend/src/features/admin/index.ts` で `utils/draftSync` を `stores/announcementDraftStore` より前に並べ、部品と hook を足すときもこの順を崩さない(タスク7.1)

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
- 掲載を終了したあとのボタン: 画面案05は、取り下げたあとの「掲載を終了する」を押せない灰色で描くが、design.md の本文は取り下げていない送り始めた送信にだけボタンを出すと書く。タスク7.6は本文に従ってボタンを出さない。タスク10.2の PR の本文に、画面案との違いとして書く
- テンプレートの一覧の最後の列: 画面案06は「更新日」で日付だけを描くが、design.md の本文は「直した日時」を出すと書く。タスク7.7は本文に従い「更新日時」を YYYY/MM/DD HH:mm(日本の時刻)で出す。タスク10.2の PR の本文に、画面案との違いとして書く
- README.md の改行: README.md は、リポジトリの Markdown で1つだけ改行が CRLF のファイルである。スクリプトで書き換えるときは改行の形を保ち、`git ls-files --eol README.md` が `w/crlf` のままであることを確かめる
- 回帰テストの仮の利用者: `frontend/e2e/regression/fixtures.ts` の仮の利用者には、backend の利用者の情報の答えと同じく `adminMailOptIn` を入れる。欄が無いと、ユーザー設定の保存が、変えていない受信の設定まで送り、基準の記録に本来は送らない値が入る(タスク10.3で直した)
