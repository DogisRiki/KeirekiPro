# 調査と設計の決めごと

## 概要

- **機能**: `admin-mail-and-notice`(Issue #444)
- **調査の種類**: 新しい機能(調べ方は full)。backend に新しいパッケージと裏で動く処理、frontend に新しい2つの feature、terraform に SES の結果を受け取る仕組みを足す
- **重要な発見**:
  - 今の backend は、HTTP の受け口のほかに裏で動く処理を持たない。予約の送信と、SES の結果を読む処理を、アプリの中の goroutine として足す必要がある
  - 今の SES の構成には、メールが届いたかの結果を受け取る仕組みが無い。SES の configuration set に EventBridge の送り先を付け、EventBridge の規則で SQS に入れ、アプリが SQS を読む形にする。リポジトリには、EventBridge の規則で SQS に入れる例が既にある
  - 新しい feature を足すと、frontend の feature の境界を機械で守る lint の設定 `frontend/.oxlintrc.json` を変える必要がある。これはゲート設定ファイルである
  - ログインした画面と、ランディングページとログインの画面に、お知らせを読む要求が増える。比べる E2E のテストは、記録した要求を基準のファイルと比べるので、答えの決め方と基準のファイルを直す必要がある

## 調べた記録

### 裏で動く処理を置ける場所

- **きっかけ**: 予約の日時に送り始めること(要件7)と、SES の結果を受け取ること(要件11)には、要求を受けていないときにも動く処理が要る
- **調べたもの**: `backend/cmd/keirekipro/main.go`、`terraform/modules/ecs/main.tf`、`terraform/modules/scheduler/`
- **分かったこと**:
  - `main.go` の `run` は HTTP の受け口だけを動かし、SIGTERM を受けると、受けている要求が終わるのを最大90秒待つ
  - ECS のサービスは最小1台、最大2台で、入れ替えの間は古いタスクと新しいタスクが同時に動く
  - アプリは平日の日本時間 8:00 から 20:00 だけ動く。止まっている間は何も動かない
- **設計への影響**: 送る処理は、アプリの中の goroutine にし、データベースの勧告ロックで、同時に動く複数のタスクのうち1つだけが送るようにする。定期の起動の仕組み(EventBridge Scheduler でタスクを動かす形)は採らない。アプリが止まっている時間の予約は、アプリが動き出したあとの最初の見回りで送り始めるので、要件7の受入基準3を満たす

### SES の送り方と結果の受け取り方

- **きっかけ**: 要件11の受入基準3は、届いた数と届かなかった数を求める。要件4の受入基準3は、恒久的に断られたメールアドレスの記録を求める
- **調べたもの**:
  - https://docs.aws.amazon.com/ses/latest/APIReference/API_SendEmail.html
  - https://docs.aws.amazon.com/ses/latest/APIReference/API_MessageTag.html
  - https://docs.aws.amazon.com/ses/latest/dg/event-publishing-add-event-destination-eventbridge.html
  - https://docs.aws.amazon.com/ses/latest/dg/monitoring-eventbridge.html
  - https://docs.aws.amazon.com/ses/latest/dg/event-publishing-retrieving-sns-examples.html
  - https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/main/website/docs/r/sesv2_configuration_set_event_destination.html.markdown
- **分かったこと**:
  - 今のアプリが使う SES の API(v1 の `SendEmail`)は、`ConfigurationSetName` と `Tags` を受け取る。タグの名前と値は、英数字と `_` と `-` だけで、256文字以下である。UUID はそのまま値にできる
  - configuration set の送り先に EventBridge を選ぶと、SES は既定のイベントバスにイベントを送る。既定のバスのほかは使えない
  - EventBridge のイベントの `source` は `aws.ses` で、`detail-type` は `Email Delivered` `Email Bounced` `Email Rejected` などである。`detail` には、SES のイベントの JSON(`eventType`、`mail.messageId`、`mail.tags`)が入る
  - `mail.tags` は、タグの名前ごとに文字列の配列を持つ形である
  - 断られたときのイベントは `eventType` が `Bounce` で、`bounce.bounceType` に `Permanent` などが入る
  - terraform の `aws_sesv2_configuration_set_event_destination` は、`event_bridge_destination` の `event_bus_arn` と、`matching_event_types`(`DELIVERY` `BOUNCE` `REJECT` など)を受け取る
- **設計への影響**:
  - メールに、送信の識別子と宛先の識別子をタグで付けて送る。結果のイベントは、タグで宛先と突き合わせる。こうすると、送れたかどうか分からない宛先にも、あとで届いた結果を当てはめられる
  - SNS を経る形は採らない。SNS の topic を暗号化すると、SES が書き込むために鍵の設定が要るためである。EventBridge から SQS に入れる形は、`terraform/modules/cloudwatch/main.tf` に例がある
- **実装で確かめること**: `bounce.bounceType` の値の一覧(Permanent のほかの値)と、v1 の資源で作った configuration set に v2 の資源で送り先を付けられること。terraform の validate と、本番に当てる前の plan で確かめる

### SDK の送り直しと、同じメールを2回送らないこと

- **きっかけ**: 要件7の受入基準7は、同じ宛先に同じメールを2回送らないことを求める
- **分かったこと**: AWS SDK for Go v2 は、既定で、時間切れや 5xx の失敗を自動で送り直す。SES が受け取ったあとに答えが失われると、自動の送り直しで同じメールが2回届く
- **設計への影響**: 管理者のメールを送るときだけ、SDK の自動の送り直しを1回に限る(`RetryMaxAttempts = 1`)。速さの上限で断られたときは、SES が受け取っていないことが確かなので、アプリが自分で待って送り直す

### frontend の境界と画面の経路

- **きっかけ**: 管理の画面とお知らせの画面を、どの層に置くかを決める
- **分かったこと**:
  - `frontend/.oxlintrc.json` は、feature ごとに、ほかの feature の名前を並べて読み込みを禁じる
  - `components/` の層は feature を読み込めない。上部の帯(`ProtectedLayout`)は `components/layouts/` にある
  - どの 403 の答えでも、画面はログアウトしてトップに移る
  - orval は、tag が `auth` の要求だけを `publicFetch` で送り、ほかを `protectedFetch` で送る。`protectedFetch` は 401 のときだけトークンを取り直すので、401 を返さない公開の要求にも使える
- **設計への影響**: feature `admin` と `notice` を足し、`.oxlintrc.json` に2つの override を足し、今の4つの override の禁じる名前に2つを足す。上部の帯の読んでいない数は、`components/ui/` と `hooks/` に置く。公開のお知らせの要求も既定の `protectedFetch` で送り、orval の設定を変えない

### 比べる E2E のテスト

- **きっかけ**: 上部の帯と、ランディングページとログインの画面で、要求が増える
- **分かったこと**: `frontend/e2e/regression/` のテストは、操作ごとに backend への要求を記録し、基準のファイル `baseline/requests.json` と同じかを確かめる。答えを決めていない要求があると失敗する。写真は報告に添えるだけで、写真が違っても失敗しない。このテストは CI の `e2e-smoke` のジョブで動く
- **設計への影響**: `fixtures.ts` に、お知らせの要求への既定の答えを足し、`baseline/requests.json` を CI の報告に添えた記録から作り直す

### 登録の途中の記録の形

- **きっかけ**: 新規登録の最初の画面のチェック(要件9の受入基準1)を、登録を終えるときまで持ち越す
- **分かったこと**: 登録の途中の記録は Redis に JSON で置き、`json.Unmarshal` で読む。知らない欄は無視される。`backend/CLAUDE.md` は、Redis の値の形を変えるときに2回に分けて出荷することを求める
- **設計への影響**: 1回目の出荷で、欄を読めるようにし、欄が無ければ受け取る設定にする。2回目の出荷で、欄を書き、画面にチェックを出す。2回目の出荷のあとも、欄の無い記録は「受け取る」と読む。欄の無い記録は、チェックの無い画面から登録を始めた人の記録なので、受け取る設定で正しい。そのため、2回目の出荷の前に、古い記録が期限切れになるのを待たなくてよい。待つのは、1回目の出荷が本番に入ることだけである

## 比べた案

| 案 | 中身 | よい点 | 弱い点 | 結論 |
|---|---|---|---|---|
| アプリの中の goroutine で送る | 見回りを60秒ごとに動かし、勧告ロックで1台だけが送る | 新しいインフラが要らない。即時の送信をすぐ始められる | 入れ替えの間に2台が動くので、ロックが要る | 採る |
| EventBridge Scheduler で1回きりのタスクを動かす | 予約ごとに ECS のタスクを起動する | 送る処理がアプリの入れ替えと分かれる | アプリが止まっている時間はデータベースも止まっている。terraform と権限が大きく増える | 採らない |
| SES の結果を SNS から SQS に入れる | configuration set の送り先を SNS にする | よく使われる形 | SNS の暗号化に鍵の設定が要る。checkov の指摘が増える | 採らない |
| SES の結果を EventBridge から SQS に入れる | configuration set の送り先を既定のイベントバスにし、規則で SQS に入れる | リポジトリに同じ形の例がある | v2 の資源を使う | 採る |
| SES の結果を受け取らない | 送れたらすべて「届いた」とする | 作るものが少ない | 要件11の受入基準3と要件4の受入基準3を満たせない | 採らない |

## 設計の決めごと

### 決めごと: 用途、差し込みの項目、絞り込みの条件を、1つの一覧にまとめる

- **きっかけ**: 要件12は、3種類のものを、送る機能と画面を作り直さずに足せることを求める
- **選んだ形**: backend の `announcement.Catalog` に、用途、差し込みの項目、絞り込みの条件の3つの一覧を持たせ、API で画面に渡す。画面は、受け取った一覧から選択肢と案内を作る。テストは、テストのための項目を足した一覧で `Service` を作って確かめる
- **一般化したこと**: 絞り込みの条件の値は、「なし」「日付」「選択肢」の3つの型にまとめる。職務経歴書の条件は、「持っている」「持っていない」の選択肢を持つ1つの条件にする。こうすると、今の条件が、選択肢の型の例を兼ねる
- **しなかったこと**: 一覧をデータベースの表にしない。足すときに判定のコードが要るので、コードの一覧で足りる

### 決めごと: 宛先の行を、送り始めるときに1つのトランザクションで作る

- **きっかけ**: 要件3の受入基準4と5、要件7の受入基準7
- **選んだ形**: 送り始めるときに、送り先を決め、宛先ごとにメールを送るか、送らない理由、お知らせを出す相手かを決めて、宛先の行をすべて作る。メールは、宛先の行の状態を1件ずつ進めて送る
- **よい点**: 途中で止まっても、残りの宛先が表に残る。送った記録の数は、宛先の行を数えれば出る

### 決めごと: 退会した利用者を、行を消さずに外部キーを NULL にして扱う

- **きっかけ**: 要件11の受入基準6は、退会で数を減らさず、名前とメールアドレスを消すことを求める
- **選んだ形**: 宛先の行、読んだ記録、選んだ利用者の行、送信とテンプレートを作った人の列は、users を `ON DELETE SET NULL` で参照する。退会の手順(`db/queries/users.sql`)に DELETE を足さない
- **影響**: `users.sql` の先頭の決まり「参照する表が足されたら、その表の行を消す問い合わせを足す」に、行を残す表の例外を書き足す

### 決めごと: 送る処理の更新は、ロックを取った接続で行う

- **きっかけ**: 勧告ロックは接続に付くので、接続が切れると PostgreSQL はロックを放す。ロックを失ったタスクが、接続の束のほかの接続で送り続けると、ロックを取り直した別のタスクと同じ宛先に2通送りうる
- **選んだ形**: `Dispatcher` は、送信の行と宛先の行を変える更新を、すべてロックを取った接続で行う。宛先の行を `sending` にする更新は `mail_status = 'queued'` を条件にする
- **しなかったこと**: 1通ごとにロックを持っているかを問い合わせる形は採らない。問い合わせと更新の間に接続が切れる場面が残るためである

### 決めごと: 送っている途中でも、予約の日時を過ぎた送信を送り始める

- **きっかけ**: 要件7の受入基準3は、予約の日時から5分以内に送り始めることを求める。毎秒2通で1万人に送ると約83分かかり、その間に別の予約の日時が来ることがある
- **選んだ形**: `Dispatcher` は、メールを送っているあいだも60秒ごとに送り始めの処理を行い、宛先の行を作る。メールは、先に送り始めた送信から順に送る
- **しなかったこと**: 複数の送信のメールを交互に送る形は採らない。後から送り始めた送信を急ぐ理由が要件に無く、進み具合の数が分かりにくくなるためである

### 決めごと: 送った記録の宛先の一覧には、今のメールアドレスを出す

- **きっかけ**: 要件11の受入基準5は宛先ごとのメールアドレスを、受入基準6は退会した宛先のメールアドレスを消すことを求める
- **選んだ形**: 宛先の行にメールアドレスを写さず、`users` と結んで今のメールアドレスを出す。退会すると結ぶ行が無くなるので、何もしなくても消える
- **引き換えにしたこと**: 送ったあとに利用者がメールアドレスを変えると、一覧には変えたあとのメールアドレスが出る。写す形では、退会の手順に消す問い合わせを足す必要がある

### 決めごと: 届かないと分かったメールアドレスは SHA-256 の値で持つ

- **選んだ形**: `mail_suppressions` は、小文字にしたメールアドレスの SHA-256 の値だけを持つ。照合は同じ値を求めて行う
- **理由**: 退会した利用者のメールアドレスをデータベースに残さないためである

### 決めごと: 作るか、ライブラリを使うか

- 予約の日時の入力: 入っている `@mui/x-date-pickers` の `DateTimePicker` を使う。新しいライブラリは足さない
- URL を押せるリンクにする処理: 自前で書く。http と https で始まる文字列だけを対象にする短い処理で足り、ライブラリを足すほどではない
- 差し込みの文字列の置き換え: Go の `text/template` は使わない。管理者が書いた文を template として読むと、`{{` を含む文や template の命令が解釈されるためである。`{{名前}}` の形だけを探して置き換える処理を自前で書く
- SQS のクライアント: `github.com/aws/aws-sdk-go-v2/service/sqs` を足す。今使っている AWS SDK for Go v2 の一部である

## 危険と対策

- SES の1日の上限と速さの上限が、全員に送るのに足りないおそれがある。SES の試用の制限を外す申請の文は「1日あたり10通以下」である。対策: 送る速さを設定の値にし、1日の上限で断られたら1時間待って続ける。所有者は、本番で全員に送る前に、AWS の画面で上限を確かめる
- terraform を本番に当てる前にアプリを出すと、SQS が無いので結果を受け取れない。対策: アプリは、キューが見つからないときに5分ごとに探し直し、送る処理は止めない。結果は「結果待ち」のまま残り、terraform を当てたあとのイベントから反映される
- EventBridge のイベントが、宛先の行を「結果待ち」にする前に届くことがある。対策: 「送っている」状態の行にも結果を当てはめる
- 比べる E2E のテストの基準を作り直すと、frontend-modernization の spec の残りの作業と重なる。対策: 基準のファイルは、この spec の PR で、要求が増えた操作の記録だけを差し替える

## 参考

- [SendEmail(SES API v1)](https://docs.aws.amazon.com/ses/latest/APIReference/API_SendEmail.html) — `ConfigurationSetName` と `Tags`
- [MessageTag](https://docs.aws.amazon.com/ses/latest/APIReference/API_MessageTag.html) — タグに使える文字
- [EventBridge の送り先を足す](https://docs.aws.amazon.com/ses/latest/dg/event-publishing-add-event-destination-eventbridge.html) — 既定のバスだけ
- [SES のイベントを EventBridge で受け取る](https://docs.aws.amazon.com/ses/latest/dg/monitoring-eventbridge.html) — `source` と `detail-type`
- [SES のイベントの例](https://docs.aws.amazon.com/ses/latest/dg/event-publishing-retrieving-sns-examples.html) — `eventType` と `mail.tags` の形
- [aws_sesv2_configuration_set_event_destination](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/main/website/docs/r/sesv2_configuration_set_event_destination.html.markdown) — terraform の資源

## 今あるものについて確かめた文

- design.md 使う既存の仕組み「`RequireLogin` は、ログインしていない要求を 401 で、`/api/admin` の下で役割 ADMIN の無い要求を 403 で断る」: backend/internal/auth/middleware.go 56-79行
- design.md 部品 httpapi「`isPublic` は `/api/auth` などの下の要求だけをログイン無しで通す」: backend/internal/auth/middleware.go 81-90行
- design.md 部品 登録の途中の記録「記録は `registrationRequest` の JSON で、知らない欄は読むときに無視される」: backend/internal/auth/registration.go 31-50行
- design.md 移行「Redis の値の形を変えるときは2回に分けて出荷する」: backend/CLAUDE.md 79-87行
- design.md プロジェクトの決まり「マイグレーションは expand の形で足す」: backend/CLAUDE.md 28-38行
- design.md データの形「退会の問い合わせの決まり」: backend/db/queries/users.sql 1-5行
- design.md 部品 メールを送る役「今のメールは、送り主を `SESFromAddress` にし、宛先1つ、本文は文字だけで送り、configuration set もタグも付けない」: backend/internal/auth/mail.go 111-132行
- design.md プロジェクトの決まり「機能のパッケージは `internal/platform` と `internal/auth` だけを読み込める」: backend/.golangci.yml 38-52行
- design.md 部品 設定「送り主は dev で no-reply、prod で info、画面の URL は prod で https://app.keirekipro.click」: backend/internal/platform/config/config.go 35-48行、220-240行
- design.md 部品 設定「AWS のクライアントは S3、SES、Secrets Manager の3つ」: backend/internal/platform/awsclient/awsclient.go 30行、43-70行
- design.md 新しいライブラリ「SES は v1 のクライアント v1.44.0 で、SQS のクライアントは無い」: backend/go.mod 19-21行
- design.md ファイルの構成「sqlc はマイグレーションのファイルを1つずつ並べて読む。最新は V7」: backend/sqlc.yaml 1-17行、backend/db/migrations/ の一覧
- design.md 部品 送る役「勧告ロックの鍵 4_450_700_001 は表の形の履歴が使っている」: backend/internal/platform/migrate/migrate.go 59-60行
- design.md 部品 起動「止めるときは、受けている要求を最大90秒待つ」: backend/cmd/keirekipro/main.go 48-50行、244-258行
- design.md 部品 httpapi「本文の上限は既定で 64KB で、経路ごとに上限を変える一覧がある」: backend/internal/httpapi/bodylimit.go 13-37行
- design.md 部品 受信の設定「ユーザー設定の保存は multipart で、2段階認証の設定は変えたときだけ送る」: backend/api/openapi.yaml 1859-1871行、frontend/src/features/user/components/SettingUserContainer.tsx 93-101行
- design.md 部品 受信の設定「利用者の情報の答えの形」: backend/api/openapi.yaml 1872-1910行
- design.md 部品 受信の設定「名前と画像と2段階認証の設定を1つのトランザクションで変える」: backend/internal/users/update.go 30-48行
- design.md 部品 登録「メールアドレスで登録した利用者は `createVerifiedUser` が、外部のアカウントの利用者は `createOIDCUser` が作る」: backend/internal/auth/emailverification.go 317行、backend/internal/auth/oidccallback.go 559行
- design.md データの形「users の列」: backend/db/migrations/V1__create_tables.sql 2-11行、backend/db/migrations/V7__add_email_verification_columns.sql 1-3行
- design.md データの形「user_roles は users を ON DELETE CASCADE で参照する」: backend/db/migrations/V1__create_tables.sql 56-60行
- design.md データの形「退会は1つのトランザクションで行を順に消す」: backend/internal/users/delete.go 28-43行
- design.md 部品 上部の帯「上部の帯に MainMenu、題名、ThemeSwitch、UserMenu が並ぶ」: frontend/src/components/layouts/ProtectedLayout.tsx 55-74行
- design.md 部品 メニュー「メニューの項目は役割を見ない固定の配列である」: frontend/src/components/ui/MainMenu.tsx 12-17行
- design.md 失敗したときの扱い「どの 403 でもログアウトしてトップに移る」: frontend/src/lib/apiErrorHandler.ts 58-63行
- design.md 部品 経路「トップ、PublicLayout、ProtectedLayout、一致しない経路の NotFound」: frontend/src/routes/AppRouter.tsx 42-83行
- design.md 部品 経路「paths.ts に管理とお知らせの経路は無い」: frontend/src/config/paths.ts 1-32行
- design.md 品質チェックの設定「orval は tag auth だけを publicFetch で送る」: frontend/orval.config.ts 20-43行
- design.md 品質チェックの設定「protectedFetch は 401 のときだけトークンを取り直す」: frontend/src/lib/apiClient.ts 232-254行
- design.md 品質チェックの設定「lint は feature ごとにほかの feature の名前を並べて禁じる」: frontend/.oxlintrc.json 155-265行
- design.md 部品 登録の画面「利用規約とプライバシーポリシーのチェックと、2つにチェックしないと押せない登録のボタン」: frontend/src/features/auth/components/UserRegisterForm.tsx 62-110行、UserRegisterContainer.tsx 17行
- design.md 部品 受信の設定「2段階認証の切り替えの部品」: frontend/src/features/user/components/TwoFactorSwitch.tsx 1-33行
- design.md 部品 日時の入力「共有の部品に DatePicker はあるが DateTimePicker は無い」: frontend/src/components/ui/ の一覧
- design.md テストの方針「比べる E2E のテストは要求を基準のファイルと比べ、写真は比べない」: frontend/e2e/regression/regression.spec.ts 308-353行、364-389行
- design.md テストの方針「ログインしていない人の答えと、ログインした人の答えは GET /api/users/me だけに答える」: frontend/e2e/regression/fixtures.ts 76行、frontend/e2e/regression/operations.ts 822-823行
- design.md テストの方針「比べる E2E のテストは CI の e2e-smoke で動く」: .github/workflows/ci.yaml 253-285行、frontend/playwright.config.ts 10行
- design.md 部品 terraform「SES のモジュールは configuration set だけを持つ」: terraform/modules/ses/main.tf 1-7行
- design.md 部品 terraform「タスクの役割は ses:SendEmail だけを、送り主 info@keirekipro.click の条件で許す」: terraform/modules/iam/main.tf 132-161行
- design.md 性能「ECS は最小1台、最大2台、入れ替えの間は最大200%、止めるときの待ちは120秒」: terraform/modules/ecs/main.tf 148行、162-167行、198-199行
- design.md 部品 terraform「EventBridge の規則で SQS に入れる例」: terraform/modules/cloudwatch/main.tf 241-304行
- design.md テストの方針「開発環境の localstack は s3、secretsmanager、ses を動かす」: compose.yaml 158行
- design.md ファイルの構成「README の構成図と、ER図とパッケージ図」: README.md 16-49行、61行、149行、doc/設計図/ER図.md、doc/設計図/パッケージ図.md
- design.md 使う既存の仕組み「ログインしている利用者の ID と役割は `authctx` から取る」: backend/internal/platform/authctx/authctx.go 28-40行、backend/internal/auth/middleware.go 65-70行
- design.md 失敗したときの扱い「失敗の本文は `message` と、欄の名前ごとの文の一覧 `errors` を持つ」: backend/api/openapi.yaml 1691-1710行
- design.md 失敗したときの扱い「400 と 404 の本文は、画面の共通の誤りの扱いが置き場に入れる。500 はトーストを出す」: frontend/src/lib/apiErrorHandler.ts 37-74行
- design.md 部品 Catalog「sqlc が生成するコードは `internal/platform/database/sqlcgen` に置かれる」: backend/sqlc.yaml 17-21行
- design.md プロジェクトの決まり「機能のパッケージは internal/httpapi とほかの機能のパッケージを読まない」: backend/.golangci.yml 38-52行
- design.md 部品 メールの末尾の文「ユーザー設定の画面の経路は `/user`」: frontend/src/config/paths.ts 26行
- design.md 部品 AdminGuard「`NotFound` は `variant` に `page` と `content` を持つ」: frontend/src/components/errors/NotFound.tsx 10-14行
- design.md 部品 MainMenu「利用者の情報の答えは `roles` を持つ」: frontend/src/lib/api/generated/keirekiProAPI.schemas.ts 268行
- design.md 部品 送る画面「入れ終えるのを待つ hook がある」: frontend/src/hooks/useDebounce.ts 13行、52行
- design.md 性能「TanStack Query の既定の `staleTime` は1分」: frontend/src/lib/queryConfig.ts 6-12行
- design.md 部品 E2E のテスト「E2E のテストはバックエンドを動かさず、`page.route` で答えを作る」: frontend/playwright.config.ts 3-8行、frontend/e2e/email-verification.spec.ts 3-20行、frontend/e2e/smoke.spec.ts 12行
- design.md 部品 起動と設定「本番の設定の値はコードの既定の値で決める」: backend/internal/platform/config/config.go 218-237行
- design.md 部品 terraform「configuration set の名前は `${project_name}-config-set`、SES のモジュールは出力 `configuration_set_name` を持つ」: terraform/modules/ses/main.tf 2-3行、terraform/modules/ses/outputs.tf 1行
- design.md 部品 terraform「cloudwatch のモジュールは SNS の topic の ARN を出力する」: terraform/modules/cloudwatch/outputs.tf 1行
- design.md データの形「日時の列は日本の時刻の見た目を入れ、今の時刻は呼ぶ側が渡す。接続の時間帯は Asia/Tokyo」: backend/internal/platform/database/database.go 20-21行、69行、backend/internal/auth/accesstoken.go 22-28行、backend/db/queries/auth.sql 3行
- design.md ファイルの構成「利用者を書く問い合わせは `UpsertUser` だけで、`ON CONFLICT (id) DO UPDATE SET` を持つ。`users.sql` は退会の DELETE だけ」: backend/db/queries/auth.sql 95-120行、backend/db/queries/users.sql 7-20行
- design.md 部品 受信の設定「新規登録の要求の型は `UserRegistrationRequest`」: backend/api/openapi.yaml 1757行
- design.md ファイルの構成「2段階認証の切り替えは `SettingUserForm.tsx` にあり、利用者の型と詰め替えは `types/user.ts` と `utils/userUtils.ts`」: frontend/src/features/user/components/SettingUserForm.tsx 124-131行、frontend/src/types/user.ts 4-12行、frontend/src/utils/userUtils.ts 20-25行
- design.md ファイルの構成「テストで利用者の行を作る `UpsertUser` の呼び出し」: backend/cmd/keirekipro/main_test.go 1053行、1133行、backend/internal/users/provider_integration_test.go 58行
- design.md frontend の管理の画面「色と文字は `theme.ts` のとおりにし、必須の欄のラベルの後ろに赤い「*」を出す」: frontend/src/config/theme.ts 6行、10行、61-80行
- design.md frontend の管理の画面「画面の見出しは `Headline` を使う」: frontend/src/components/ui/Headline.tsx 10-13行
- design.md frontend の管理の画面「入力欄は `@/components/ui` の `TextField` を使い、必須の欄に `required` を付ける」: frontend/src/features/auth/components/UserRegisterForm.tsx 4行、43-47行
- design.md 送る画面「バックアップの画面と同じく灰色で「選択してください」を出す」: frontend/src/features/resume/components/backup/BackupSection.tsx 55行
- design.md MainMenu「項目の最後に「管理」を足す」: frontend/src/components/ui/MainMenu.tsx 13-16行
