# 設計

## 概要

この設計は、管理者がアプリの画面からメールとお知らせを送り、送った結果をあとから確かめる仕組みを作る。今のアプリには、管理の画面も、要求を受けていないときに動く処理も、SES に送ったメールが届いたかを知る仕組みも無い。この設計は、その3つを新しく足す。

この設計は、backend に、新しい機能のパッケージ `internal/announcement` を作る。このパッケージは、送信の受け付け、予約の日時に送り始める処理、宛先ごとにメールを1通ずつ送る処理、SES の結果を受け取る処理、お知らせを読む処理、送った記録を見せる処理を持つ。送る処理と結果を受け取る処理は、アプリの中の goroutine として動く。goroutine とは、Go の言語で、1つのプログラムの中でほかの処理と並んで動く処理の単位である。アプリを動かす ECS のタスクが複数同時に動いても、データベースの勧告ロックを取った1つのタスクだけがメールを送る。勧告ロックとは、PostgreSQL が、アプリの決めた番号の鍵を1つの接続にだけ持たせる仕組みである。SES は、configuration set の設定で、SES の結果を EventBridge の既定のイベントバスに送る。configuration set とは、SES で送るメールに付ける設定のまとまりで、送ったメールの結果をどこへ送るかを決める。EventBridge の規則は、その結果を SQS のキューに入れる。アプリは、キューを読み、結果を宛先の行に当てはめる。

この設計は、frontend に、管理者の画面の feature `admin` と、お知らせの画面の feature `notice` を作る。frontend は、`ProtectedLayout` の上部の帯に `NoticeBell` を置き、ランディングページとログインの画面に `PublicNoticeList` を置き、新規登録の画面とユーザー設定の画面に受信の設定の欄を足す。この設計は、用途、差し込みの項目、絞り込みの条件の3つの一覧を、backend の `Catalog` にまとめる。画面は、その一覧を API で受け取り、選択肢と案内を作る。そのため、開発者は一覧に1件足すだけで、送る機能と画面を作り直さずに済む。

## 作るものと作らないもの

### 作るもの

- backend のパッケージ `internal/announcement`: 用途と差し込みの項目と絞り込みの条件の一覧、差し込みの処理、送信とテンプレートの作成と取り消し、送る前の確認、テストのメール、送る処理、SES の結果の受け取り、お知らせ、送った記録
- データベースの表: `announcement_templates` `announcements` `announcement_selected_users` `announcement_recipients` `notice_reads` `mail_suppressions` と、`users` の列 `admin_mail_opt_in`
- API: 経路 `/api/admin/announcement-catalog` `/api/admin/users` `/api/admin/announcements` `/api/admin/announcement-templates` の下の管理者の操作と、`/api/notices` の下の利用者の操作と、ログイン無しで読める `/api/public/notices`
- 利用者の受信の設定: ユーザー設定の保存と利用者の情報の答えに受信の設定を足すことと、メールアドレスでの新規登録で受信の設定を受け取ること
- frontend の feature `admin` と `notice`、上部の帯のお知らせの入口、管理者だけに出すメニューの項目、管理の画面の経路を守る部品、日時の入力の部品、URL をリンクにする部品
- terraform: SES の結果を EventBridge に送る設定、EventBridge の規則、SQS のキューと送り直しの尽きたメッセージを置くキュー、キューに溜まったときのアラーム、ECS のタスクの役割にキューを読む権限
- README の構成図、ER図、パッケージ図の更新

### 作らないもの

- 利用者に管理者の役割を付ける画面と API。管理者の役割は、今と同じくデータベースで付ける
- 今ある自動のメール(登録完了、パスワードの再設定、2段階認証のコード、退会完了など)の送り方と文面の変更。アプリは、これらのメールに configuration set もタグも付けない。そのため、アプリは、これらのメールの SES の結果を受け取らない
- メールを開いたかどうかの記録、メールの HTML の本文
- 最後にログインした日、登録した日、ログインの方法の絞り込みの条件
- 送った記録と、お知らせを読んだ記録を消す処理
- 開発環境の localstack の変更。開発環境では、アプリは SES の結果を受け取らない
- `terraform apply` と本番のデプロイ。どちらも人間が行う
- 403 の答えを受けた画面がログアウトしてトップに移る今の動きの変更

## 使う既存の仕組み

- 認証の部品 `RequireLogin`: ログインしていない要求を 401 で断り、`/api/admin` の下の要求で役割 ADMIN の無いものを 403 で断る。この設計は、管理者の操作をすべて `/api/admin` の下に置き、この部品に役割の確認を任せる
- `internal/platform/authctx`: 認証の部品が要求の文脈に載せた、ログインしている利用者の ID と役割。`internal/httpapi` が `authctx.UserID` で ID を取り出し、`internal/announcement` の `Service` に渡す
- 機能のパッケージの依存の向き: 機能のパッケージは `internal/platform` と `internal/auth` だけを読み込める。`internal/announcement` は `internal/users` と `internal/resume` を読み込まず、利用者と職務経歴書の行を、sqlc で生成した問い合わせで直接読む
- `internal/platform/database/sqlcgen`: sqlc が `db/queries/` の SQL から生成する問い合わせのコード
- `internal/platform/awsclient`: AWS のクライアントの組み立て。今の SES のクライアントを使い、SQS のクライアントを足す
- `internal/platform/config`: 環境ごとの設定の既定の値。画面の URL `FrontendBaseURL` と送り主 `SESFromAddress` を使う
- 本文の大きさの上限の一覧(`internal/httpapi/bodylimit.go`)
- frontend の今ある仕組み: frontend は、要求を送る `protectedFetch` と orval が生成する要求の関数、共通の誤りの扱い `handleApiError`、`createStore` で作る状態の置き場、`components/ui/` の部品、日時の入力の `@mui/x-date-pickers` を使う
- 依存の向きの制約: `internal/announcement` から `internal/httpapi` を読まない。`components/` と `hooks/` から `features/` を読まない。feature `admin` と `notice` はほかの feature を読まない

## 設計を見直すきっかけ

- 用途、差し込みの項目、絞り込みの条件の一覧の形(`announcement.Catalog` と API `GET /api/admin/announcement-catalog` の答えの形)が変わったとき。送る画面と送った記録の画面は、この形に頼っている
- 宛先の行の状態の種類(`mail_status`)か、送らなかった理由の種類(`not_sent_reason`)が変わったとき。送った記録の数の集め方と画面の表示が変わる
- 退会の手順で、行を消すか外部キーを NULL にするかの決まりが変わったとき。この設計は、宛先、読んだ記録、選んだ利用者の行を、退会のときに `ON DELETE SET NULL` で残すことに頼っている
- ECS のタスクの数、止めるときの待ち時間、アプリが動く時間の決め方が変わったとき。送る処理の勧告ロックと、止めるときに送っている1通を終える扱いが、今の値に頼っている
- SES の configuration set の名前か、SES のイベントの形(`eventType`、`mail.tags`、`bounce.bounceType`)が変わったとき。`Mailer` は configuration set の名前を付けてメールを送り、`EventConsumer` はこれらの欄を読んで宛先の行に結果を当てはめるためである
- frontend-modernization の spec で作った、入れ替えの前とあとを比べる E2E のテストの基準のファイル `frontend/e2e/regression/baseline/requests.json` の作り方が変わったとき。frontend-modernization の spec の残りのタスクがこの基準のファイルを直すときは、Claude は、ログインした画面のお知らせの要求が基準に含まれることを確かめ直す
- 登録の途中の記録(Redis の `registration-request:<メールアドレス>`)の形が変わったとき。`internal/auth` は、この記録に足した欄 `adminMailOptOut` から受信の設定を決めるためである

## プロジェクトの決まりを守っているか

- backend のコードを置く層: 新しい処理は機能のパッケージ `internal/announcement` に置き、`internal/platform` と `internal/auth` だけを読む。HTTP の受け口は `internal/httpapi` に置き、`internal/announcement` を呼ぶ。`.golangci.yml` の依存の向きの検査を変えずに済む
- frontend の機能ごとの境界: 管理の画面は feature `admin`、お知らせの画面は feature `notice` に置き、どちらもほかの feature を読まない。上部の帯の部品は `components/ui/` と `hooks/` に置き、feature を読まない。ランディングページとログインの画面は `pages/` から feature `notice` の `PublicNoticeList` を読む
- frontend の状態の持ち方: サーバーから取るデータ(送った記録、テンプレート、お知らせ、読んでいない数)は TanStack Query に置く。送る画面の書きかけは、`createStore` で作る `announcementDraftStore` に置く
- データベースの表の形: マイグレーション `V8__create_announcement_tables.sql` を含む。新しい表を作り、`users` に既定の値を持つ列を足すだけなので、古い版のアプリも新しい表の形で動く。そのため、このマイグレーションは、表の形を2段階で変える決まりのうち、expand の段階だけで足りる。expand の段階とは、表と列を足すだけで、古い版のコードも新しい版のコードも動くように表の形を変える段階である。マイグレーションを含む PR は、所有者が承認するまでマージされない
- 新しいライブラリの追加: backend に `github.com/aws/aws-sdk-go-v2/service/sqs` を足す。このライブラリは、今使っている AWS SDK for Go v2 の一部である。SQS を読むほかの手段は、HTTP の要求を自分で組むことである。このライブラリを使うほうが、その手段より安全で短い。変えるファイルは `backend/go.mod` と `backend/go.sum` である。frontend には足さない。日時の入力は入っている `@mui/x-date-pickers` を使い、URL をリンクにする処理と差し込みの処理は自前で書く
- 品質チェックの設定: `frontend/.oxlintrc.json` と `backend/sqlc.yaml` を変える必要がある。どちらもゲート設定ファイルなので、下の「所有者への提案: lint の境界の設定」と「所有者への提案: sqlc の設定」に分けて書く。`.github/` は変えない
- 使う外部の機能がこのリポジトリで使えるか: SES の `SendEmail` の `ConfigurationSetName` と `Tags`、configuration set の EventBridge の送り先、EventBridge の規則から SQS への配送は、AWS の公式の文書で、アカウントの種類によらず使えることを確かめた。本番の地域で SES の EventBridge の送り先を作れることは、`terraform plan` と人間の `terraform apply` で確かめる
- 関係のない項目: なし

### 所有者への提案: lint の境界の設定

`frontend/.oxlintrc.json` はゲート設定ファイルである。feature `admin` と `notice` を足すには、次の2つの変更が要る。この spec が承認されれば、Claude は、承認された spec のタスクとして、`frontend/.oxlintrc.json` を書き換える。

- `overrides` に、`src/features/admin/**` と `src/features/notice/**` の2つの組を足す。それぞれ、ほかの feature(auth、contact、resume、user と、もう片方)を読み込むことを禁じる
- 今の auth、contact、resume、user の4つの組の禁じる名前の列挙に、`admin` と `notice` を足す

理由: 今の lint は、feature ごとにほかの feature の名前を並べて禁じている。名前を足さないと、新しい feature とほかの feature の間の読み込みを、lint が止めない。

### 所有者への提案: sqlc の設定

`backend/sqlc.yaml` は、backend のコード生成の設定のゲート設定ファイルである。この spec が承認されれば、Claude は、承認された spec のタスクとして、`backend/sqlc.yaml` を書き換える。

- `schema` の並びの最後に、`db/migrations/V8__create_announcement_tables.sql` を1行足す

理由: sqlc は、`schema` に並べたマイグレーションのファイルだけから表の形を読む。足さないと、新しい表を読み書きする問い合わせのコードを、sqlc が作れない。

## 全体の構成

```mermaid
flowchart LR
    subgraph Browser
        AdminUI[feature admin]
        NoticeUI[feature notice]
        Bell[NoticeBell]
    end
    subgraph App
        HttpApi[internal httpapi]
        Svc[announcement Service]
        Dispatcher[Dispatcher]
        Consumer[EventConsumer]
        Catalog[Catalog]
    end
    DB[PostgreSQL]
    SES[SES]
    EB[EventBridge default bus]
    SQS[SQS ses events]
    DLQ[SQS dlq]
    AdminUI --> HttpApi
    NoticeUI --> HttpApi
    Bell --> HttpApi
    HttpApi --> Svc
    Svc --> Catalog
    Svc --> DB
    Svc --> SES
    Dispatcher --> DB
    Dispatcher --> SES
    SES --> EB
    EB --> SQS
    SQS --> DLQ
    Consumer --> SQS
    Consumer --> DB
```

選んだ構成は、送る処理と結果を受け取る処理を、HTTP の受け口と同じアプリの中で動かす形である。アプリが止まっている時間は、データベースも止まっている。そのため、EventBridge Scheduler で予約ごとにタスクを動かす別の起動の仕組みを足しても、アプリが動き出すまで送れないことは変わらない。送る処理と結果を受け取る処理を HTTP の受け口と同じアプリの中に置けば、アプリは、すぐに送る送信の送り始めを、API の要求を受けたときに直接起こせる。この構成では、新しいインフラも要らない。

部品の責任は次のように分ける。`Service` は、管理者と利用者の要求を受けて、データベースの行を作り、読み、変える。`Service` はメールを送らない。ただし、テストのメールだけは例外で、`Service` が管理者に1通を直接送る。`Dispatcher` は、予約の日時を過ぎた送信を送り始め、宛先の行の状態を進めながら、メールを1通ずつ送る。`EventConsumer` は、SQS のメッセージを読み、宛先の行に届いたか届かなかったかを当てはめる。`Catalog` は、用途、差し込みの項目、絞り込みの条件の一覧を持つ。ほかの部品は、この一覧だけを見て選択肢と判定を決める。

**使う技術**:
- 画面: React 19、TypeScript、MUI と `@mui/x-date-pickers`(今の版)。管理の画面とお知らせの画面を作る
- サーバー: Go と `net/http`、oapi-codegen、sqlc(今の版)。API、送る処理、結果を受け取る処理を作る
- データの保存: PostgreSQL(今の版)。送信、宛先、テンプレート、読んだ記録、届かないと分かったメールアドレスを持つ
- イベントのやり取り: SES の configuration set の EventBridge の送り先、EventBridge の既定のバスの規則、SQS。メールが届いたかの結果をアプリに渡す。SQS のキューは SSE-SQS で暗号化する。SSE-SQS とは、SQS が管理する鍵で、キューに置いたメッセージを暗号化する仕組みである
- 外部のライブラリ: AWS SDK for Go v2 の `service/ses`(v1.44.0)と、新しく足す `service/sqs`
- 実行環境: ECS Fargate(今の構成)。terraform の AWS provider(`~> 6.41`)で SES、EventBridge、SQS、IAM を定める

## ファイルの構成

Claude が新しく作るファイル:

- `backend/internal/announcement/catalog.go`: 用途、差し込みの項目、絞り込みの条件の一覧の型と、既定の一覧 `DefaultCatalog()`
- `backend/internal/announcement/render.go`: 差し込みの文字列の読み取り、確認、入れ替えと、メールの末尾の文
- `backend/internal/announcement/validate.go`: 送信とテンプレートの入力の確認
- `backend/internal/announcement/compose.go`: 送信の作成、予約の取り消し、お知らせの取り下げ
- `backend/internal/announcement/audience.go`: 送り先の利用者の決定、宛先ごとのメールを送るかどうかの判定、利用者を探す処理
- `backend/internal/announcement/preview.go`: 送る前の人数と宛先の見本、差し込んだあとの形
- `backend/internal/announcement/testmail.go`: テストのメール
- `backend/internal/announcement/template.go`: テンプレートの作成、編集、削除、読み出し
- `backend/internal/announcement/dispatcher.go`: 送る処理
- `backend/internal/announcement/mailer.go`: SES に1通を送る処理と、SES の誤りの見分け
- `backend/internal/announcement/events.go`: SQS を読む繰り返しと、1つのメッセージの本文を宛先の行に当てはめる処理
- `backend/internal/announcement/notice.go`: 利用者のお知らせと、ログインしていない人のお知らせ
- `backend/internal/announcement/history.go`: 送った記録の一覧、中身、宛先の一覧
- `backend/internal/announcement/service.go`: `Service` の組み立てと、ほかのファイルが使う共通の型
- `backend/internal/announcement/errors.go`: このパッケージが返す誤り
- `backend/internal/announcement/*_test.go` と `*_integration_test.go`: 単体テストと結合テスト。これらのテストには、テストのための用途、項目、条件を足した一覧で `Service` を作るテストを含む
- `backend/internal/httpapi/announcements.go` と `backend/internal/httpapi/announcementresponses.go`: 管理者の操作の受け口と、答えの形への詰め替え
- `backend/internal/httpapi/notices.go`: 利用者のお知らせと、ログインしていない人のお知らせの受け口
- `backend/db/migrations/V8__create_announcement_tables.sql`: 新しい表と `users.admin_mail_opt_in`
- `backend/db/queries/announcements.sql`: このパッケージの問い合わせ
- `frontend/src/features/admin/components/`: 管理の画面の部品。このフォルダには、次のファイルを作る
  - `AnnouncementComposeContainer.tsx`: 送る画面
  - `SelectedUserTable.tsx`: 「選んだ利用者」で選んだ利用者の表
  - `AudienceSelector.tsx`: 送り先の決め方と条件の値
  - `UserSearchField.tsx`: 利用者を探す欄
  - `PlaceholderHint.tsx`: 差し込みの案内
  - `AnnouncementConfirmContainer.tsx`: 確認する画面
  - `TemplateSaveDialog.tsx`: 保存のしかたを尋ねる画面
  - `AnnouncementListContainer.tsx`: 送った記録の一覧
  - `AnnouncementDetailContainer.tsx` と `RecipientTable.tsx`: 送った記録の中身と宛先の表
  - `TemplateListContainer.tsx` と `TemplateEditContainer.tsx`: テンプレートの一覧と編集
- `frontend/src/features/admin/hooks/`: 生成した要求の関数を包む hook
- `frontend/src/features/admin/stores/announcementDraftStore.ts`: 送る画面の書きかけ
- `frontend/src/features/admin/utils/draftSync.ts`: お知らせの欄をメールに合わせる判定
- `frontend/src/features/admin/index.ts`: feature の外に出す部品
- `frontend/src/features/user/components/AdminMailOptInSwitch.tsx`: ユーザー設定の受信の設定の切り替え
- `frontend/src/features/notice/`: お知らせの画面。`components/NoticeListContainer.tsx` `NoticeDetailContainer.tsx` `PublicNoticeList.tsx`、`index.ts`
- `frontend/src/components/ui/NoticeBell.tsx`: 上部の帯の読んでいない数とお知らせの一覧への入口
- `frontend/src/components/ui/LinkifiedText.tsx`: 本文の URL をリンクにして出す部品
- `frontend/src/components/ui/DateTimePicker.tsx`: 日本時間の日付と時刻を分の単位で選ぶ部品
- `frontend/src/hooks/useGetUnreadNoticeCount.ts`: 読んでいない数を取る hook
- `frontend/src/routes/AdminGuard.tsx`: 管理の画面の経路を守る部品
- `frontend/src/pages/AdminAnnouncementList.tsx` `AdminAnnouncementNew.tsx` `AdminAnnouncementConfirm.tsx` `AdminAnnouncementDetail.tsx` `AdminTemplateList.tsx` `AdminTemplateEdit.tsx` `NoticeList.tsx` `NoticeDetail.tsx`: 経路ごとの画面
- 上のフォルダの `__tests__/`: frontend の単体テストと結合テスト
- `frontend/e2e/announcement.spec.ts`: 管理者の送る流れと利用者のお知らせの流れの E2E のテスト

Claude が変えるファイル:

- `backend/internal/auth/middleware.go`: `isPublic` に `/api/public` を足す
- `backend/internal/auth/registration.go`: 登録の途中の記録に欄 `adminMailOptOut` を足し、登録を終えるときに受信の設定を決める。欄 `adminMailOptOut` への書き込みは、2回目の PR で足す
- `backend/internal/auth/emailverification.go` と `backend/internal/auth/oidccallback.go`: 利用者を作るときに受信の設定を渡す
- `backend/db/queries/auth.sql`: 利用者を読む3つの問い合わせ(`GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider`)と、利用者を作るか書き換える `UpsertUser` に、`admin_mail_opt_in` を足す。`UpsertUser` は、`INSERT` の列と `DO UPDATE SET` の両方に足す
- `backend/db/queries/users.sql`: 先頭の退会の決まりの文に、`ON DELETE SET NULL` で行を残す表の例外を書き足す
- `backend/internal/platform/database/sqlcgen/`: sqlc が作るファイル(手で書かない)
- `backend/internal/httpapi/gen/`: oapi-codegen が作るファイル(手で書かない)
- `backend/cmd/keirekipro/main_test.go` と `backend/internal/users/provider_integration_test.go`: テストで利用者の行を作る `UpsertUser` の呼び出しに、受信の設定の値を渡す
- `backend/internal/users/update.go` と利用者の情報を読む処理(`userinfo.go`): 受信の設定を読み書きする
- `backend/internal/httpapi/` の次のファイル:
  - `server.go`: 経路の登録
  - `users.go` と `userresponses.go`: 受信の設定の受け渡し
  - `bodylimit.go`: 管理者の POST と PUT の本文の上限を 256KB にする
- `backend/api/openapi.yaml`: tag `admin` と `notices`、新しい経路と型、`UserInfoResponse` と `UpdateUserInfoRequest` の `adminMailOptIn`、2回目の PRで `UserRegistrationRequest` の `adminMailOptIn`
- `backend/internal/platform/config/config.go`: 送る処理と結果の受け取りの設定 `Announcement`
- `backend/internal/platform/awsclient/awsclient.go`: SQS のクライアント
- `backend/cmd/keirekipro/main.go`: `Dispatcher` と `EventConsumer` の起動と、止めるときの待ち合わせ
- `backend/sqlc.yaml`: `V8__create_announcement_tables.sql` を足す
- `backend/go.mod` と `backend/go.sum`: `service/sqs` を足す
- `frontend/src/components/ui/MainMenu.tsx`: 管理者だけに「管理」の項目を出す
- `frontend/src/components/layouts/ProtectedLayout.tsx`: 題名と `ThemeSwitch` の間に `NoticeBell` を置く
- `frontend/src/routes/AppRouter.tsx` と `frontend/src/config/paths.ts`: 管理の画面とお知らせの画面の経路
- `frontend/src/pages/LandingPage.tsx` と `frontend/src/pages/Login.tsx`: `PublicNoticeList` を置く
- `frontend/src/features/auth/components/UserRegisterForm.tsx` と `UserRegisterContainer.tsx`: 受信の設定のチェック(2回目の PR)
- `frontend/src/features/user/components/SettingUserContainer.tsx`: 今の受信の設定を利用者の情報から読み、変わったときだけ送る
- `frontend/src/features/user/components/SettingUserForm.tsx`: 2段階認証の切り替えの下に `AdminMailOptInSwitch` を置く
- `frontend/src/types/user.ts` と `frontend/src/utils/userUtils.ts`: 利用者の型と、利用者の情報の答えを型に詰め替える処理に `adminMailOptIn` を足す
- `frontend/src/lib/api/generated/`: orval が生成するファイル(手で書かない)
- `frontend/.oxlintrc.json`: 「所有者への提案: lint の境界の設定」のとおり
- `frontend/e2e/regression/fixtures.ts` `frontend/e2e/regression/operations.ts` `frontend/e2e/regression/baseline/requests.json`: お知らせの要求への既定の答えと、基準の作り直し
- `frontend/e2e/smoke.spec.ts` と `frontend/e2e/email-verification.spec.ts`: お知らせの要求への既定の答え
- `terraform/modules/ses/`(`main.tf` `variables.tf` `outputs.tf`): SES の結果の送り先、EventBridge の規則、SQS、アラーム
- `terraform/modules/iam/`(`main.tf` `variables.tf`): タスクの役割にキューを読む権限
- `terraform/main.tf`: モジュールをつなぐ
- `README.md`: 構成図の AWS のノードと、技術の表の SES の行
- `doc/設計図/ER図.md` と `doc/設計図/パッケージ図.md`: 新しい表と `announcement` のパッケージ

## 処理の流れ

### 送信を作ってから送り終えるまで

```mermaid
sequenceDiagram
    participant Admin as 管理者の画面
    participant Api as httpapi
    participant Svc as Service
    participant DB as PostgreSQL
    participant Disp as Dispatcher
    participant Ses as SES
    participant Q as SQS
    participant Cons as EventConsumer
    Admin->>Api: POST api admin announcements
    Api->>Svc: Create
    Svc->>DB: announcements に scheduled の行
    Svc-->>Disp: すぐに送る送信なら起こす
    Disp->>DB: 勧告ロックを取る
    Disp->>DB: scheduled で日時を過ぎた行を sending にし 宛先の行を作る
    loop 宛先ごと
        Disp->>DB: 宛先を sending にしてコミット
        Disp->>Ses: SendEmail にタグを付ける
        Disp->>DB: pending にしてメッセージの ID を記録
    end
    Disp->>DB: 残りが無ければ sent にする
    Ses->>Q: EventBridge の規則を経て結果のイベント
    Cons->>Q: 最大20秒待つ受け取りで読む
    Cons->>DB: delivered か failed を当てはめる
```

流れの上の決めごと:

- 送り始める処理は、1つのトランザクションで、送信の行の状態を `scheduled` から `sending` に変え、宛先の行をすべて作る。条件は `status = 'scheduled' AND scheduled_at <= $1` で、`$1` は `Dispatcher` が渡す今の時刻である。`Service` も、予約を取り消すときに `status = 'scheduled'` を条件に行を変える。そのため、取り消しと送り始めが同時に起きても、どちらか一方だけが成り立つ
- 宛先1人ごとに、`Dispatcher` は、SES を呼ぶ前に宛先の行を `sending` にしてコミットする。SES を呼んだあとにアプリが止まると、行は `sending` のまま残る。次にロックを取ったタスクは、`sending` のまま残った行を `unknown` に変え、送り直さない
- `Dispatcher` は、宛先の行を `pending` に変えるとき、`mail_status = 'sending'` のときだけ状態を変え、メッセージの ID は常に記録する。SES の結果が、`Dispatcher` が行を `pending` に変える前に届き、行がすでに `delivered` か `failed` になっていたときは、`Dispatcher` は、その行の状態を上書きしない

### 宛先の行のメールの状態

```mermaid
stateDiagram-v2
    [*] --> queued: 送り始めでメールを送る宛先
    [*] --> not_sent: 送り始めで送らない宛先
    queued --> sending: 送る直前にコミット
    sending --> pending: SES が受け取った
    sending --> failed: SES が受け取りを断った
    sending --> queued: SES が受け取っていないと確かな誤り
    sending --> unknown: 時間切れ 通信の誤り 5xx 送る途中で止まった
    queued --> not_sent: 送る直前に退会か確認済みのアドレスが無い
    sending --> delivered: 結果のイベント
    pending --> delivered: Delivery のイベント
    pending --> failed: Bounce か Reject のイベント
    unknown --> delivered: Delivery のイベント
    unknown --> failed: Bounce か Reject のイベント
    sending --> failed: Bounce か Reject のイベント
```

## 部品

### backend の一覧と差し込み

#### Catalog(用途、差し込みの項目、絞り込みの条件の一覧)

対応する要件: 2.2, 3.3, 5.1, 12.1, 12.2, 12.3

**役割**: `Catalog` は、用途、差し込みの項目、絞り込みの条件の3つの一覧を持つ。ほかの部品は、用途のコード、差し込みの項目の名前、条件のキーを、この一覧で引いて確かめ、一覧に無いものを受け付けない。`Catalog` はデータベースに置かず、コードの一覧として持つ。`Service` は、データベースに、用途のコードと、条件のキーと値だけを文字列で書く。

**呼び出し方**:
- `type Purpose struct { Code string; Label string }`。既定の一覧は `{Code: "service_end", Label: "サービス終了のお知らせ"}` の1件である
- `type Placeholder struct { Key string; Label string; Description string; Value func(Recipient) string; Fallback string }`。`Recipient` は宛先の利用者の ID と名前とメールアドレスを持つ。既定の一覧は、`Key` が「ユーザー名」、`Value` が利用者の名前、`Fallback` が「ご利用者」の1件である
- `type Filter struct { Key string; Label string; ValueType FilterValueType; Choices []Choice; Match func(ctx context.Context, q *sqlcgen.Queries, value string) ([]uuid.UUID, error) }`。`FilterValueType` は `none` `date` `choice` のどれかである。既定の一覧は、`Key` が `resume_count`、`Label` が「職務経歴書」、`ValueType` が `choice`、`Choices` が `has`(1件以上持っている)と `none`(1件も持っていない)の1件である。`Match` は、条件に合う利用者の ID を返す
- `func DefaultCatalog() Catalog`。`Service` は組み立てのときに `Catalog` を受け取る。テストは、テストのための用途、項目、値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件を足した `Catalog` で `Service` を作る
- API `GET /api/admin/announcement-catalog` は、`Catalog` から `Value` と `Match` を除いた形を返す

**失敗したとき**: `Match` がデータベースの誤りを返したら、呼んだ部品はその誤りを 500 として返す。日付の値が `YYYY-MM-DD` の形でないときと、選択肢に無い値のときは、`validate.go` が 400 で断る。

#### Renderer(差し込みの処理とメールの末尾の文)

対応する要件: 5.2, 5.3, 5.4, 5.5, 9.3, 9.4, 12.2

**役割**: `Renderer` は、件名、本文、題名の中の `{{項目の名前}}` の形の箇所を探し、`Catalog` の差し込みの項目に無い名前を誤りとして返す。宛先ごとに、項目の `Value` の値で箇所を入れ替え、値が空のときは `Fallback` の言葉を入れる。宛先の無いとき(ログインしていない人に出すお知らせ)は、すべての項目に `Fallback` を入れる。Go の `text/template` は使わない。管理者が書いた文を、`text/template` の書式として解釈しないためである。

**呼び出し方**:
- `func (r Renderer) Check(text string) (unknown []string)`: 使えない差し込みの文字列を、書かれた順に重ならずに返す。`{{` と `}}` の間の前後の空白は取り除いて名前を比べる。閉じていない `{{` は、ただの文字として扱う
- `func (r Renderer) Render(text string, rcpt *Recipient) string`
- `func MailFooter(important bool, frontendBaseURL string) string`: 本文の末尾に足す文を返す。重要な連絡でないときは「お知らせメールの受信は、ユーザー設定から停止できます。」と `{FrontendBaseURL}/user` を返す。重要な連絡のときは「このメールは重要なお知らせのため、メールの受信設定にかかわらずお送りしています。」を返す。画面のプレビューは、この文を足した本文を出す。末尾の文は、本文と区切りの線の行で分ける

### backend の送信の受け付け

#### Service と入力の確認(送信の作成、取り消し、取り下げ)

対応する要件: 1.3, 1.4, 2.1, 2.2, 2.3, 2.5, 2.6, 2.7, 2.8, 3.1, 3.2, 3.5, 4.5, 6.1, 7.1, 7.2, 7.4, 7.5, 8.4, 10.6, 11.7

**役割**: `Service` は、管理者の送信の作成と、予約の取り消しと、お知らせの取り下げを受け持つ。`Service` は、作成のときに件名と本文を送信の行に写し、テンプレートの ID を残さない。そのため、テンプレートをあとで直しても消しても、予約と送った記録は変わらない。`Service` は、どの管理者が作った送信でも、同じように取り消しと取り下げを受け付ける。`Service` は、送った記録を消す操作を持たない。メールを送るのは `Dispatcher` で、`Service` は送らない。

**権限**: 経路はすべて `/api/admin` の下に置く。役割 ADMIN の確認は `RequireLogin` が行い、`Service` は確認をくり返さない。`Service` は、作った管理者、取り消した管理者、取り下げた管理者を、`internal/httpapi` が `authctx.UserID` で取り出して渡す、ログインしている利用者の ID で決める。

**呼び出し方**:
- `POST /api/admin/announcements`(要求は `AnnouncementInput`、答えは 201 と `AnnouncementDetail`)。すぐに送るときは、要求は `scheduledAt` を省く。そのとき、`Service` は `scheduled_at` を今の時刻にして行を作り、`Dispatcher` を起こす
- `POST /api/admin/announcements/{id}/cancel`(答えは 200 と `AnnouncementDetail`)。`UPDATE announcements SET status = 'cancelled', cancelled_at = $3, cancelled_by = $2 WHERE id = $1 AND status = 'scheduled'` が0件なら 409 を返す。`$3` は `Service` が渡す今の時刻である
- `POST /api/admin/announcements/{id}/withdraw-notice`(答えは 200 と `AnnouncementDetail`)。お知らせを含み、状態が `sending` か `sent` で、まだ取り下げていない送信だけを受け付け、`withdrawn_at` と `withdrawn_by` を入れる。それ以外は 409 を返す
- `validate.go` の確認: `validate.go` は、送信の入力を次の決まりで確認する
  - 送る手段と送り先の決め方は必ず要る
  - 用途は `Catalog` にあるものに限る
  - 件名と題名は1〜100文字、本文は1〜10000文字とする。文字の数は Unicode の文字で数える
  - 差し込みの文字列は `Renderer.Check` で確認する
  - お知らせを含むときと、「メールだけ」で `notifyUndeliverable` が真のときは、題名と本文と表示を終える日が要る
  - 表示を終える日は、送る日より後の日とする。送る日は、予約の日時か今の時刻の、日本時間の日付である
  - 予約の日時は今より後で、秒が0とする
  - 「選んだ利用者」は1人以上で、選んだ利用者がすべて今いることとする
  - 「条件で絞った利用者」の条件のキーと値は `Catalog` にあるものに限る
  - `notifyUndeliverable` は「メールだけ」のときだけ真にできる
- 入力が確認の決まりに外れたら、`ErrorResponse` の `errors` に欄の名前ごとの文を入れて 400 を返す。欄の名前は `channel` `audience` `purpose` `mail.subject` `mail.body` `notice.title` `notice.body` `notice.displayUntil` `scheduledAt` `audience.userIds` `audience.filter` である

**状態の持ち方**: 送信の行の状態は `scheduled` `sending` `sent` `cancelled` の4つである。`scheduled` から `cancelled` へは `Service` が、`scheduled` から `sending` と `sending` から `sent` へは `Dispatcher` が変える。どちらも、今の状態を `WHERE` の条件に入れた1つの `UPDATE` で変える。

**失敗したとき**: 見つからない送信の ID には 404 を返す。データベースの誤りは 500 を返す。`Service` は、`Dispatcher` を起こす合図を、`Dispatcher` が受け取るのを待たずに送る。`Dispatcher` がまだ受け取っていない合図が溜まっていて、新しい合図を置けないときは、`Service` は新しい合図を捨てる。捨てても、`Dispatcher` は60秒ごとの処理で送り始める。

#### Audience(送り先の決定と、メールを送るかどうかの判定)

対応する要件: 3.2, 3.3, 3.4, 3.5, 3.6, 4.1, 4.2, 4.3, 4.4, 4.5, 9.2, 12.3

**役割**: `Audience` は、送り先の決め方から利用者の ID の一覧を求め、利用者ごとにメールを送るか、送らない理由を決める。送らない理由は、次の順に最初に当てはまったものにする。

1. `withdrawn`: 選んだ利用者が退会していた
2. `no_verified_email`: `users.email` が空か、`users.email_verified_at` が NULL
3. `suppressed`: メールアドレスを小文字にした SHA-256 の値が `mail_suppressions` にある
4. `opted_out`: 重要な連絡でなく、`users.admin_mail_opt_in` が偽

お知らせを出す相手(`notice_target`)は、お知らせを含む送信では退会していないすべての宛先、「メールだけ」で `notifyUndeliverable` が真の送信では理由が `no_verified_email` か `suppressed` の宛先である。`Audience` は、お知らせを出す相手を決めるときに、`users.admin_mail_opt_in` を見ない。

**呼び出し方**:
- `func (a Audience) Resolve(ctx context.Context, q *sqlcgen.Queries, spec AudienceSpec, important bool, channel Channel, notifyUndeliverable bool) ([]Classified, error)`。`AudienceSpec` は、決め方、選んだ利用者の ID、条件のキーと値を持つ。「全員」は `users` のすべての行、「選んだ利用者」は `announcement_selected_users` の行、「条件で絞った利用者」は `Catalog` の条件の `Match` で求める
- 利用者を探す処理: `GET /api/admin/users?query=<文字>`。`users.username` か `users.email` に、入れた文字を含む利用者を、`ILIKE` で探す。`%` と `_` と `\` は文字として扱うよう前に `\` を付ける。答えは最大50件で、ID、名前、メールアドレス、登録した日を、名前の順に返す。`query` が空のときは 400 を返す

**失敗したとき**: データベースの誤りはそのまま呼んだ部品に返す。

#### Preview(送る前の人数と見え方)

対応する要件: 4.5, 6.2, 6.3

**役割**: `Preview` は、送信を作らずに、`Audience.Resolve` で人数を数え、宛先の見本と、差し込んだあとの形を返す。`Preview` は行を作らない。

**呼び出し方**:
- `POST /api/admin/announcements/preview`(要求は `AnnouncementInput` と任意の `recipientQuery`)。答えは `{ total, mailSend, mailUndeliverable, mailOptedOut, mayChange, recipients: [{ userId, username, email }] }`。`mailUndeliverable` は理由が `no_verified_email` か `suppressed` の数、`mailOptedOut` は `opted_out` の数である。`mayChange` は、予約で、決め方が「全員」か「条件で絞った利用者」のときに真になる。`recipients` は、宛先のうち `recipientQuery` を名前かメールアドレスに含む者を、名前の順に最大20人返す。入力が確認の決まりに外れたときは、送信の作成と同じ 400 を返す
- `POST /api/admin/announcements/preview/render`(要求は `AnnouncementInput` と `userId`)。答えは `{ mail?: { subject, body }, notice?: { title, body } }`。`mail.body` は末尾の文を足した形である。`userId` の利用者が送り先にいないときは 400 を返す

#### TestMail(テストのメール)

対応する要件: 6.4, 6.5, 6.6

**役割**: `TestMail` は、ログインしている管理者自身の確認を済ませたメールアドレスに、テストのメールを1通送る。`TestMail` は、ログインしている管理者の ID で `users` を引いて宛先を決め、要求の本文からは宛先を決めない。`TestMail` は、送った記録にも宛先の行にも何も書かない。

**呼び出し方**:
- `POST /api/admin/announcements/test-mail`(要求は `{ purpose, mail: { subject, body, important } }`)。要求の型は、送り先の欄を持たない。要求の本文に知らない欄があっても、その欄は読み捨てられる。答えは 204
- `TestMail` は、件名の先頭に「【テスト】」を付け、管理者自身の名前で差し込みを行い、本文の末尾の文も足す。`TestMail` は、受信の設定を見ない。`TestMail` は、configuration set もタグも付けずに送るので、SES の結果は届かない
- 管理者が確認を済ませたメールアドレスを持たないときは、`TestMail` は、400 と `errors.testMail` に「メールアドレスが確認されていないため、テストメールを送信できません。」を返す。メールアドレスが `mail_suppressions` にあるときは、`TestMail` は、400 と「このメールアドレスにはメールが届かないため、テストメールを送信できません。」を返す

**失敗したとき**: SES の誤りは 500 を返し、送り直さない。管理者はボタンを押し直せる。

#### Template(テンプレート)

対応する要件: 1.4, 8.1, 8.4

**役割**: `Template` は、テンプレートの作成、編集、削除、読み出しを受け持つ。`Template` は、テンプレートを作った管理者が誰かを見ずに、どの管理者の編集と削除も受け付ける。テンプレートを直しても消しても、送信の行は変えない。

**呼び出し方**:
- `GET /api/admin/announcement-templates?page=<0から>&size=<1〜100、既定20>`: `{ items: [{ id, name, important, updatedAt }], total }` を名前の順に返す。テンプレートの数に上限は付けない
- `GET /api/admin/announcement-templates/options`: 送る画面のテンプレートの欄に出す `[{ id, name }]` を、名前の順にすべて返す
- `POST /api/admin/announcement-templates`(201)、`GET` `PUT` `DELETE /api/admin/announcement-templates/{id}`(`DELETE` は 204)
- 要求は `{ name, subject, body, important }`。名前は1〜50文字、件名と本文の長さと差し込みの文字列の確認は送信と同じである。同じ名前のテンプレートがあるときは、400 と `errors.name` に「同じ名前のテンプレートが既に存在します。」を返す。同じ名前の判定は、表の `UNIQUE` の制約の違反で行う

**失敗したとき**: 見つからない ID には 404 を返す。

### backend の送る処理と結果の受け取り

#### Dispatcher(送る処理)

対応する要件: 3.4, 3.5, 3.6, 4.4, 7.3, 7.6, 7.7, 7.8

**役割**: `Dispatcher` は、予約の日時を過ぎた送信を送り始め、宛先ごとにメールを1通ずつ送り、残りが無くなった送信を `sent` にする。`Dispatcher` は、宛先の行の状態を進める前に必ずコミットし、同じ宛先に同じメールを2回送らない。

**権限**: `Dispatcher` は、ECS のタスクの役割の `ses:SendEmail` で送る。`Dispatcher` は、今の `SESFromAddress` を送り主にする。そのため、この設計は、権限の条件 `ses:FromAddress` を変えずに済む。

**いつ動くか**:
- `Dispatcher` は、アプリの起動の直後と、そのあと60秒ごとに、送る処理を1回ずつ動かす。`Service` も、すぐに送る送信を作ったときに `Dispatcher` を起こす
- `Dispatcher` は、60秒ごとの処理のはじめに、接続の束から1つの接続を借りて持ち続け、その接続で `pg_try_advisory_lock(4450700002)` を取る。取れなかったタスクは、接続を返し、次の60秒ごとの処理を待つ。取れたタスクは、止めるまで、その接続とロックを持ち続ける。鍵の値は、表の形の履歴が使う 4450700001 と重ならないように選ぶ
- `Dispatcher` は、送信の行と宛先の行を変える更新を、すべてロックを取った接続で行う。勧告ロックは接続に付くので、接続が切れると PostgreSQL はロックを放す。そのとき、切れた接続での更新は失敗するので、ロックを失ったタスクは宛先の行を `sending` にできず、メールを送らない。更新が失敗したタスクは、接続を捨て、その60秒ごとの処理を終え、次の60秒ごとの処理でロックを取り直す
- `Dispatcher` は、ロックを取った直後に、`mail_status = 'sending'` の宛先の行をすべて `unknown` にする。`sending` にする更新はロックを取った接続でしか行わないので、ほかのタスクが送っている途中の行を変えることはない

**使う部品**: `Dispatcher` は、送り始めるときの宛先を `Audience` で決め、宛先ごとの件名と本文を `Renderer` で作り、SES への1通ずつの送信を `Mailer` で行う。

**呼び出し方**:
- 今の時刻: `Dispatcher` と `Service` は、組み立てのときに今の時刻を返す関数を受け取り、SQL に今の時刻を引数で渡す。SQL の中で `now()` を使わない。テストは、時刻を決めた関数を渡す
- 送り始め: 1つのトランザクションで、`status = 'scheduled' AND scheduled_at <= <今の時刻>` の送信を古い順に1件ずつ `sending` にし、`started_at` を入れ、`Audience.Resolve` の結果で宛先の行を作る。メールを含む送信では、送る宛先を `queued`、送らない宛先を `not_sent` と理由にする。お知らせを含む送信で、表示を終える日が日本時間の今日より前なら、`notice_skipped_expired` を真にし、`notice_target` をすべて偽にする。メールを含まない送信は、同じトランザクションで `sent` にし、`finished_at` を入れる
- 1通ごと: `queued` の行を ID の順に1件取り、宛先の利用者を引き直す。利用者が退会していたら `not_sent` と `withdrawn`、確認を済ませたメールアドレスが無くなっていたら `not_sent` と `no_verified_email` にする。そうでなければ、`WHERE id = $1 AND mail_status = 'queued'` を条件に行を `sending` にしてコミットし、`Mailer.Send` を呼び、結果で行を変える。変わった行が0件なら、その宛先に送らない
- `Dispatcher` は、送る速さが設定の `SendRatePerSecond`(既定は毎秒2通)を超えないように、1通ごとに `1 / SendRatePerSecond` 秒の間を空ける
- 送っている途中の送信が2つ以上あるときは、`Dispatcher` は、`started_at` の古い送信から順に送る。メールを送っているあいだも、`Dispatcher` は60秒ごとに送り始めの処理を行う。そのため、大勢に送っている途中でも、`Dispatcher` は、予約の日時を過ぎた送信を60秒以内に送り始め、その送信の宛先の行を作る。新しく送り始めた送信のメールは、前の送信のメールを送り終えてから送る
- `Dispatcher` は、`queued` と `sending` の行が無くなった送信を `sent` にし、`finished_at` を入れる

**状態の持ち方**: 進み具合は宛先の行の状態だけで決まり、`Dispatcher` はメモリに進み具合を持たない。そのため、どのタスクがロックを引き継いでも、残りの `queued` の行から続けられる。

**失敗したとき**:
- `Mailer` が「速さの上限」を返したら、`Dispatcher` は、1秒待って同じ宛先に送り直す。SES が受け取っていないことが確かなので、送り直しても2通にならない
- `Mailer` が「1日の上限」を返したら、`Dispatcher` は、行を `queued` に戻し、1時間待ってから続ける。待つあいだも、60秒ごとの送り始めの処理は続ける
- `Mailer` が「この宛先だけ断られた」を返したら、`Dispatcher` は、行を `failed` にする
- `Mailer` が「どの宛先にも送れない」を返したら、`Dispatcher` は、行を `queued` に戻し、ERROR のログを出し、この60秒ごとの処理を終える。`Mailer` が「どの宛先にも送れない」を返すのは、configuration set が無いとき、アカウントの送信が止まっているとき、権限が無いときなどである
- それ以外の誤り(10秒の時間切れ、通信の誤り、5xx)のときは、`Dispatcher` は、行を `unknown` にし、次の宛先に進む
- データベースの誤りのときは、`Dispatcher` は、ERROR のログを出し、この60秒ごとの処理を終える。`Dispatcher` は、次の60秒ごとの処理で続ける
- アプリが止まるときは、`Dispatcher` は、送っている1通の SES の呼び出しと行の更新を終えてから、ロックを返して止まる。`Dispatcher` は、SES の呼び出しを、止める合図とは別の、10秒の時間切れで打ち切る

#### Mailer(SES に1通を送る部品)

対応する要件: 7.7, 7.8

**役割**: `Mailer` は、SES の v1 の `SendEmail` で、文字だけの本文のメールを1通送り、SES の誤りを、`Dispatcher` が扱う5つの種類に分ける。`Mailer` は送り直さない。この設計は、今ある自動のメールの送り方(`internal/auth/mail.go`)を変えない。`internal/auth/mail.go` は、自動のメールを今と同じクライアントで送る。

**呼び出し方**:
- `type Mailer interface { Send(ctx context.Context, m Message) (messageID string, err error) }`。`Message` は、宛先、件名、本文、configuration set の名前、タグを持つ
- タグは `kp_announcement_id` と `kp_recipient_id` の2つで、値は UUID の文字列である。configuration set の名前が空のとき(dev と test)は、`Mailer` は、configuration set もタグも付けない
- `Mailer` は、SDK の自動の送り直しを切るため、呼び出しごとに `func(o *ses.Options) { o.RetryMaxAttempts = 1 }` を渡す
- 誤りの分け方: `Throttling` で文に `Maximum sending rate exceeded` を含むものは `ErrRateExceeded`。`Throttling` で `Daily message quota exceeded` を含むものは `ErrDailyQuotaExceeded`。`MessageRejected` と `InvalidParameterValue` は `ErrRecipientRejected`。`ConfigurationSetDoesNotExist` `MailFromDomainNotVerified` `AccountSendingPausedException` `ConfigurationSetSendingPausedException` と、ほかの 4xx は `ErrSendBlocked`。5xx と、答えの無い誤りは、結果の分からない誤りとして包んで返す

#### EventConsumer(SES の結果を受け取る部品)

対応する要件: 4.3, 7.7, 11.3

**役割**: `EventConsumer` は、SQS のキューから SES の結果のイベントを読み、タグ `kp_recipient_id` の宛先の行に結果を当てはめ、メッセージを消す。

**権限**: `EventConsumer` は、ECS のタスクの役割に許した `sqs:ReceiveMessage` `sqs:DeleteMessage` `sqs:GetQueueUrl` の3つの権限を使う。3つの権限の対象は、この機能のキューだけである。

**いつ動くか**: すべてのタスクで、アプリの起動の直後から動く。`EventConsumer` は、`ReceiveMessage` を、待ち時間20秒、1回に最大10件で呼び続ける。同じメッセージを2つのタスクが続けて受け取っても、当てはめは何度しても同じ結果になる。設定のキューの名前が空のとき(dev と test)は、`EventConsumer` は動かない。

**呼び出し方**:
- メッセージの本文は EventBridge のイベントの JSON で、`detail` が SES のイベントである。`EventConsumer` は、`detail.eventType` と `detail.mail.tags.kp_recipient_id[0]` を読む
- `EventConsumer` は、`Delivery` のイベントで宛先の行を `delivered` にし、`Bounce` と `Reject` のイベントで宛先の行を `failed` にする。当てはめは `mail_status IN ('sending', 'pending', 'unknown')` の行だけを変える
- `Bounce` で `detail.bounce.bounceType` が `Permanent` のときは、`EventConsumer` は、`detail.mail.destination` の各メールアドレスを小文字にした SHA-256 の値を `mail_suppressions` に足す。値がすでにあるときは、`EventConsumer` は何もしない
- `EventConsumer` は、当てはめた行の数にかかわらず、データベースへの書き込みに成功したらメッセージを消す
- 1つのメッセージを当てはめる処理は、`func (c *EventConsumer) Apply(ctx context.Context, body []byte) error` として、SQS を読む繰り返しと分けて置く。結合テストは、この関数に `Delivery` `Bounce` `Reject` の本文を渡して確かめる

**失敗したとき**:
- 次の3つのメッセージを受け取ったときは、`EventConsumer` は WARN のログを出し、メッセージを消さない。JSON として読めないメッセージ、タグが無いメッセージ、知らない `eventType` のメッセージである。データベースの誤りのときも、`EventConsumer` はメッセージを消さない
- 消さなかったメッセージは、SQS の可視性タイムアウトの30秒が過ぎるとキューに戻る。可視性タイムアウトとは、受け取られたメッセージを、SQS がほかの受け取り手に渡さない時間である。5回受け取っても消せなかったメッセージは、送り直しの尽きたメッセージを置くキューに移る。このキューは、メッセージを14日間残す。このキューにメッセージが入ると、CloudWatch のアラームが `module.cloudwatch` の SNS の topic に知らせる。メッセージを残して知らせるのは、イベントの形の読み方が実物と違っていたときに、読み方を直してから当てはめ直せるようにするためである
- EventBridge の規則はタグのあるイベントだけを入れ、configuration set は3つの種類のイベントだけを送るので、ふだんはこの扱いに当たらない
- キューの URL が取れないときは、`EventConsumer` は、ERROR のログを出し、5分ごとに取り直す。キューの URL が取れないのは、たとえば、人間がまだ `terraform apply` を実行していないときである。`EventConsumer` は、アプリのほかの処理を止めない
- アプリが止まるときは、`EventConsumer` は、受け取り待ちを打ち切り、受け取ったメッセージの当てはめを終えてから止まる

### backend のお知らせと送った記録

#### Notice(お知らせ)

対応する要件: 3.6, 4.5, 5.2, 5.5, 9.2, 10.1, 10.2, 10.3, 10.5, 10.7

**役割**: `Notice` は、ログインしている利用者に出すお知らせと、ログインしていない人に出すお知らせを選び、差し込んだあとの形で返す。利用者がお知らせを開いたときに、読んだ記録を残す。

利用者に出すお知らせは、次の条件をすべて満たす送信である。

- 状態が `sending` か `sent`
- お知らせを取り下げていない
- `notice_skipped_expired` が偽
- 表示を終える日が、日本時間の今日か今日より後
- 次のどちらか。送る手段がお知らせを含み、送り先の決め方が「全員」。または、その利用者の宛先の行の `notice_target` が真

ログインしていない人に出すお知らせは、上の条件のうち、送る手段がお知らせを含み、送り先の決め方が「全員」の送信だけである。「メールだけ」の送信のお知らせは、宛先の行でしか選ばれないので、ログインしていない人にも、送ったあとに登録した利用者にも出ない。

**権限**: `/api/notices` の下はログインが要る。`/api/public/notices` は、「httpapi(受け口と、本文の上限と、ログイン無しの経路)」の節で `isPublic` に足す `/api/public` の下にあるので、ログイン無しで通る。

**呼び出し方**:
- `GET /api/notices?page=<0から>&size=<1〜100、既定20>`: `{ items: [{ id, title, sentAt, purpose: { code, label }, read }], total }` を `started_at` の新しい順に返す
- `GET /api/notices/unread-count`: `{ count }`
- `GET /api/notices/{id}`: `{ id, title, body, sentAt, purpose }`。利用者に出せないお知らせには 404 を返す。この経路は読んだ記録を残さない
- `POST /api/notices/{id}/read`: 読んだ記録を `INSERT ... ON CONFLICT (announcement_id, user_id) DO NOTHING` で残し、204 を返す。画面は、本文を出したあとにこの経路を呼ぶ
- `GET /api/public/notices`: `[{ id, title, body, sentAt, purpose }]`。差し込みは `Fallback` の言葉で行う
- 題名と本文の差し込みは、出すときの利用者の名前で行う

#### History(送った記録)

対応する要件: 1.4, 7.6, 11.1, 11.2, 11.3, 11.4, 11.5, 11.6, 11.7

**役割**: `History` は、送信の一覧、送信ごとの中身と数、宛先の一覧を返す。`History` は、送信を作った管理者で絞らずに、すべての送信を返す。送った記録を消す経路は作らない。

**呼び出し方**:
- `GET /api/admin/announcements?page=<0から>&size=<1〜100、既定20>`: `{ items: [AnnouncementSummary], total }` を `created_at` の新しい順に返す
- `GET /api/admin/announcements/{id}`: `AnnouncementDetail` を返す
- `GET /api/admin/announcements/{id}/recipients?page=&size=`: `{ items: [{ username, email, withdrawn, mailStatus, notSentReason }], total }`。宛先の行の `user_id` が NULL なら、`withdrawn` を真にし、名前とメールアドレスを返さない。メールアドレスは、`users.email` の今の値を返す
- メールの数: 届いたは `delivered`、届かなかったは `failed`、結果待ちは `queued` と `sending` と `pending`、送れたかどうか分からないは `unknown`、送らなかったは `not_sent` の行の数である。宛先の行は退会しても消えないので、数は減らない
- 進み具合: 送り終えた宛先は `pending` `delivered` `failed` `unknown` `not_sent` の数、残りは `queued` と `sending` の数である
- お知らせを読んだ利用者の数は、`notice_reads` のその送信の行の数である。退会しても行は残るので、数は減らない
- `History` は、送った管理者、取り消した管理者、取り下げた管理者の列が NULL なら、その管理者を「退会した管理者」として返す

### backend の受信の設定と、HTTP の受け口と、起動の設定

#### `internal/users` と `internal/auth`(ユーザー設定と新規登録で受信の設定を読み書きする処理)

対応する要件: 9.1, 9.2

**役割**: `internal/users` は、利用者の情報の答えに `adminMailOptIn` を足し、ユーザー設定の保存で `adminMailOptIn` を受け取って `users.admin_mail_opt_in` を変える。`internal/auth` は、メールアドレスで登録を終えるときに、登録の途中の記録から受信の設定を決める。外部のアカウントで作る利用者は、`createOIDCUser` が真を渡して受け取る設定になる。今いる利用者は、列の既定の値で受け取る設定になる。

**呼び出し方**:
- `UpdateUserInfoRequest`(multipart)に任意の `adminMailOptIn` を足す。`UpdateInput.AdminMailOptIn` は `*bool` で、送られたときだけ変える。`internal/users` は、`users.admin_mail_opt_in` を、名前と画像と2段階認証の設定と同じトランザクションで変える
- 登録の途中の記録 `registrationRequest` に `AdminMailOptOut bool \`json:"adminMailOptOut,omitempty"\`` を足す。`internal/auth` は、欄が無い記録を、受け取る設定として読む。欄を書くのは2回目の PRからである。2回目の PRで何を変えるかは、「移行」の節に書いた
- 2回目の PR で、`UserRegistrationRequest` に任意の `adminMailOptIn` を足す。`internal/auth` は、`adminMailOptIn` が偽のときだけ、記録に `adminMailOptOut: true` を書く
- `UpsertUser` は列をすべて引数で受け取るので、列の既定の値は使われない。`createVerifiedUser` は記録から決めた値を、`createOIDCUser` は真を渡し、利用者を書き換える箇所(`saveUser`)は今の値をそのまま渡す

#### httpapi(受け口と、本文の上限と、ログイン無しの経路)

対応する要件: 1.3, 10.7

**役割**: `internal/httpapi` は、oapi-codegen で生成した受け口から `internal/announcement` の `Service` を呼び、答えの形に詰め替える。この設計は、`internal/auth` の `isPublic` に `/api/public` を足す。この設計は、`bodylimit.go` の一覧に、`/api/admin/announcements` `/api/admin/announcements/preview` `/api/admin/announcements/preview/render` `/api/admin/announcements/test-mail` の POST と、`/api/admin/announcement-templates` の POST と PUT を、上限 256KB で足す。件名と本文の最大の文字の数を UTF-8 で表すと、既定の上限の 64KB を超えるためである。

**権限**: 管理者でない利用者の `/api/admin` の下の要求は、`RequireLogin` が 403 と今の本文で断り、`Service` は呼ばれない。

#### main.go、config、awsclient(起動と設定)

対応する要件: 7.3, 7.7, 7.8

**役割**: `main.go` は、HTTP の受け口と同じ文脈で `Dispatcher` と `EventConsumer` を goroutine として起動し、止めるときは HTTP の受け口を止めたあとに、2つが終わるのを、今の待ち時間の90秒の中で待つ。

**呼び出し方**: `config.Announcement` は次の値を持つ。本番の値は `defaultApp` と同じく、コードの既定の値で決める。

| 値 | 本番 | dev と test |
|---|---|---|
| `ConfigurationSetName` | `keirekipro-config-set` | 空 |
| `EventsQueueName` | `keirekipro-ses-events` | 空 |
| `SendRatePerSecond` | 2 | 2 |
| `PollInterval` | 60秒 | 60秒 |

`awsclient.Clients` に `SQS *sqs.Client` を足す。

### frontend の管理の画面

Claude は、管理の画面を、今の画面と同じ見た目で作る。色と文字は `frontend/src/config/theme.ts` のとおりにし、画面の見出しは `Headline` を使い、入力欄は `@/components/ui` の `TextField` を使い、MUI の既定の枠の形で出す。必須の欄は `required` を付け、ラベルの後ろに今の画面と同じ赤い「*」を出す。「* は必須項目です」のような注意書きは出さない。下の画像の点線の枠は、今の画面に足す部分を示す目印で、画面には出さない。画像の下の帯の文は、画像の説明で、画面には出さない。

この設計と要件で使う呼び名と、画面に出す文言は、次のとおり違う。画面は、右の列の文言を出す。

| 設計と要件の呼び名 | 画面の文言 |
|---|---|
| 送る画面 | 新規配信 |
| 送る前に確認する画面 | 配信内容の確認 |
| 送った記録の一覧 | 配信履歴 |
| 送った記録の中身 | 配信詳細 |
| 送る手段 | 配信方法 |
| メールだけ | メールのみ |
| お知らせだけ | お知らせのみ |
| 両方 | メールとお知らせ |
| 用途 | 種別 |
| 送り先の決め方 | 配信対象 |
| 全員 | 全ユーザー |
| 選んだ利用者 | ユーザーを指定 |
| 条件で絞った利用者 | 条件で絞り込み |
| 送る日時 | 配信日時 |
| お知らせの題名 | タイトル |
| 表示を終える日 | 掲載終了日 |
| 重要な連絡 | 重要なお知らせ |
| 予約を取り消す | 予約をキャンセル |
| お知らせを取り下げる | 掲載を終了する |
| 送った管理者 | 作成者 |
| メールの数の届いた | 配信成功 |
| メールの数の届かなかった | 配信失敗 |
| メールの数の結果待ち | 確認中 |
| メールの数の送れたかどうか分からない | 不明 |
| メールの数の送らなかった | 対象外 |

#### MainMenu と AdminGuard(管理の画面の入口と経路を守る部品)

対応する要件: 1.1, 1.2

**役割**: `MainMenu` は、`useUserAuthStore` の利用者の `roles` に `ADMIN` があるときだけ、項目の最後に「管理」を足す。「管理」の行き先は、`/admin/announcements` の配信履歴である。`AdminGuard` は、`/admin` の下の経路を包み、利用者が `ADMIN` を持たないときは `NotFound` の `variant="content"` を出し、子の画面を描かない。`/admin` の下の経路は `ProtectedLayout` の下に置くので、ログインしていない人は今と同じくログインの画面に移る。

![メニュー](screens/08-menu.png)

#### AnnouncementComposeContainer と announcementDraftStore(送る画面)

対応する要件: 2.1, 2.2, 2.3, 2.4, 2.5, 2.7, 2.8, 3.1, 3.2, 3.3, 4.5, 5.1, 5.4, 7.1, 7.2, 7.5, 8.2, 12.1, 12.2, 12.3

**役割**: 送る画面は、テンプレート、送る手段、用途、送り先、送る日時、メール、お知らせの欄を出し、書きかけを `announcementDraftStore` に置く。選択肢と差し込みの案内は、`GET /api/admin/announcement-catalog` の答えから作る。送る画面は、条件の `valueType` に合わせて、条件の値の欄を出さないか、日付の入力として出すか、選択肢として出す。用途が1つしか無いときは、その用途を選んだ状態にする。

**欄の出し方**:
- 画面は、「テンプレート」「配信設定」「メール」「お知らせ」の4つの枠に欄を分けて出す。テンプレートの欄は、未選択のときに、バックアップの画面と同じく灰色で「選択してください」を出し、欄の下に「テンプレートを選択すると、件名・本文・重要なお知らせの設定が上書きされます。」を出す
- 送る画面は、送る手段に合わせて、メールの枠とお知らせの枠を出し分ける。送る手段が「メールだけ」のときはお知らせの枠を出さず、「お知らせだけ」のときはメールの枠を出さない。送る手段を選んでいないときは、両方の枠を出す
- 送る画面は、送り先の決め方のうち、選んだ決め方の欄だけを出す。「選んだ利用者」では利用者を探す欄と選んだ利用者の表を出し、「条件で絞った利用者」では絞り込みの条件の欄を出す。「全員」では欄を出さない
- 送る日時の欄は、いつも出す。「今すぐ配信」を選んでいるあいだは、欄を入力できない状態にする。欄の下に「※サービス停止中の日時を指定した場合は、再開後に配信されます。」を出す
- 利用者を探す欄は、入れた文字に合う利用者を、欄の下に候補として出す。候補は、1人ごとに、ユーザー名、メールアドレス、登録日を出す。管理者が候補を押すと、送る画面は、その利用者を選んだ利用者の表に足す。もう選んでいる利用者は、候補に出さない
- 選んだ利用者の表は、`SelectedUserTable` が、ユーザー名とメールアドレスを10人ずつ出す。表の上に「N 人を選択中」と「すべて外す」を出し、表の下に「全 N 人中 1〜10 人を表示」とページの切り替えを出す。管理者は、行の×で1人ずつ外せる。選んだ利用者は書きかけに持つので、ページの切り替えで API を呼ばない
- メールの枠とお知らせの枠の上には、差し込みの案内を出す。送る手段が「両方」のときは、お知らせの枠の上に、差し込みの案内の代わりに「配信方法が「メールとお知らせ」の場合、編集しない限り、メールと同じ件名・本文が入ります。」を出す
- 送る手段が「両方」のときと、「メールだけ」でメールを送れない人にお知らせも出すときは、送る画面は、お知らせの枠の右上に「メールの内容をコピー」のボタンを出す。管理者がこのボタンを押すと、送る画面は、メールの件名と本文をお知らせの題名と本文の欄に写す。送る画面は、このとき2つの `touched` を変えない。そのため、送る画面は、管理者がお知らせの欄を書き換えてからこのボタンを押したときは、そのあとに管理者がメールを直しても、お知らせの欄をメールに合わせない。要件2の受入基準4が、管理者が自分で文を書いたあとの欄をメールに合わせないと決めているためである。送る手段が「メールだけ」のときは、送る画面がお知らせの欄をメールに合わせないので、管理者は、このボタンでメールの件名と本文をお知らせの欄に入れる。送る手段が「両方」のときは、管理者は、お知らせの欄を書き換えたあとに、メールと同じ文に戻すためにこのボタンを使う
- 下の1枚目は開いたときの画面である。2枚目から6枚目は、送る手段と送り先の決め方を選んだときの画面である

![新規配信: 開いたとき](screens/01a-compose-initial.png)

![新規配信: メールとお知らせ、条件で絞り込み、日時を指定](screens/01b-compose-both.png)

![新規配信: ユーザーを指定](screens/01c-compose-users.png)

![新規配信: メールのみで、メールを送れない人がいるとき](screens/01d-compose-mail.png)

![新規配信: メールのみで、メールを送れない人にお知らせも出すとき](screens/01e-compose-mail-notice.png)

![新規配信: お知らせのみ](screens/01f-compose-notice.png)

**状態の持ち方**:
- `announcementDraftStore` は、送る手段、送り先の決め方、選んだ利用者、条件のキーと値、用途、件名、本文、重要な連絡、お知らせの題名と本文と表示を終える日、`notifyUndeliverable`、送る日時、選んだテンプレートの ID とその件名と本文と重要な連絡の写し、お知らせの題名と本文の欄ごとの `touched` を持つ
- 管理者は、配信履歴の「新規配信」で、送る画面の新しい書きかけを始める。送る画面は、新しい書きかけを、送る手段と送り先の決め方を選んでいない状態にする。確認する画面から戻ったときは、書きかけをそのまま出す。送信を作ったあとは書きかけを空にする
- お知らせの欄をメールに合わせる判定は `utils/draftSync.ts` に置く。送る手段が「両方」のとき、管理者がメールの件名を変えるたびに、送る画面は、お知らせの題名の欄を件名と同じ文にする。管理者がメールの本文を変えるたびに、送る画面は、お知らせの本文の欄を本文と同じ文にする。ただし、送る画面は、`touched` が真のお知らせの欄を、メールに合わせない。管理者がお知らせの欄に書くと、送る画面は、その欄の `touched` を真にする
- 管理者がテンプレートを選ぶと、送る画面は、件名、本文、重要な連絡を入れ、お知らせの題名と本文もテンプレートの件名と本文で置き換え、2つの `touched` を偽にする。送る画面は、送る手段をまだ選んでいないときも、この置き換えをする
- 取り消した予約を書きかけとして開く経路は `/admin/announcements/new?from=<送信の ID>` である。画面は `GET /api/admin/announcements/{id}` の答えから、用途、件名と本文、お知らせの題名と本文、表示を終える日、重要な連絡を入れ、2つの `touched` を真にする。送る手段、送り先の決め方、`notifyUndeliverable` は選んでいない状態にする。取り消した予約の送り先の決め方と、選んだ利用者か条件は、書きかけの別の欄に持ち、管理者が同じ決め方を選んだときに入れる。退会した利用者は選んだ状態から外し、「退会したユーザー N 人を選択から外しました。」と出す

**呼び出し方**:
- 「選んだ利用者」の利用者を探す欄は、入れた文字で `GET /api/admin/users?query=` を、入れ終えて300ミリ秒後に呼ぶ(今の `useDebounce`)
- 「メールだけ」で送り先の決め方を選んだら、`POST /api/admin/announcements/preview` を呼び、`mailUndeliverable` が1以上なら、「配信設定」の枠の最後に、注意の枠で「配信対象のうち N 人は、メールアドレスが未確認か、メールが届かないアドレスのため、メールを配信できません。」と、チェック「この N 人にはお知らせで配信する」を出す。チェックを入れると、お知らせの枠を出し、枠の上に「メールを配信できない N 人にだけ表示されます。」を出す
- 管理者が「確認画面へ」を押すと、送る画面は、画面の中で欄を確かめてから、`POST /api/admin/announcements/preview` を呼ぶ。400 の答えの欄の名前ごとの文は、欄の下に出す。誤りが無ければ確認する画面に移る
- 送る日時の欄は `DateTimePicker` を使う

#### AnnouncementConfirmContainer と TemplateSaveDialog(確認する画面と保存のしかたを尋ねる画面)

対応する要件: 4.5, 6.1, 6.2, 6.3, 6.4, 8.3

**役割**:
- 確認する画面は、人数と、宛先から見た見え方と、テストのメールのボタンと、送信の内容を出す。確認する画面は、管理者が「配信する」か「予約する」を押したときだけ、`POST /api/admin/announcements` を呼ぶ
- 書きかけが空のまま確認する画面の経路を開いたときは、確認する画面は送る画面に移る
- 確認する画面は、上から「配信対象数」「配信内容」「プレビュー」「テスト送信」の枠を出し、下に「戻る」と、今すぐ配信のときは「配信する」、予約のときは「予約する」のボタンを出す
- 「戻る」で送る画面に戻ると、送る画面は、選んだ設定と書いた文をそのまま出す
- 「配信対象数」の枠は、対象ユーザー、メール配信、配信不可、メール受信停止中の人数を並べ、予約のときは「予約配信のため、実際の配信数は配信開始時点で変わる場合があります。」を出す

![確認する画面](screens/02-confirm.png)

**呼び出し方**:
- 開いたときに `POST /api/admin/announcements/preview` を呼び、人数と宛先の見本を出す。宛先の見本の欄に文字を入れると、`recipientQuery` を付けて呼び直す。宛先を選ぶと `POST /api/admin/announcements/preview/render` を呼ぶ
- テストのメールのボタンは `POST /api/admin/announcements/test-mail` を呼び、204 なら「テストメールを送信しました。」、400 なら答えの文を出す
- 送信を作ったあと、テンプレートから入れた件名か本文か重要な連絡が写しと違うときは、`TemplateSaveDialog` を出す。違わないときは、送った記録の中身の画面に移る

![保存のしかたを尋ねる画面](screens/03-save-template.png)

- `TemplateSaveDialog` は、「上書き保存」と「新しいテンプレートとして保存」のどちらかを選ぶラジオボタンと、「保存しない」と「保存」のボタンを出す。「上書き保存」は `PUT /api/admin/announcement-templates/{id}` を使い、「新しいテンプレートとして保存」は `POST /api/admin/announcement-templates` を使う。「新しいテンプレートとして保存」の名前の欄の初期値は、元のテンプレートの名前である。ダイアログの文の下に、小さい灰色の文で「※配信は、保存するかどうかにかかわらず確定しています。」を出す。同じ名前の 400 の答えのときは、画面を閉じずに名前の欄の下に文を出す。そのほかの失敗のときは、「配信は確定しました。テンプレートは保存できませんでした: <理由>」を出して閉じる。どの場合も、送った記録の中身の画面に移る

#### AnnouncementListContainer と AnnouncementDetailContainer(送った記録の画面)

対応する要件: 7.3, 7.4, 7.5, 7.6, 10.6, 11.1, 11.2, 11.3, 11.4, 11.5, 11.6

**役割**:
- 一覧の画面は、送信を新しい順に20件ずつ、状態、日時、件名か題名、送る手段、用途、送った管理者で出す。送っている途中の送信の状態は、「配信中 820/1,050」の形で、送り終えた宛先の数と宛先の全体の数を付けて出す。長い件名は1行に収め、収まらない部分を「…」で省く。行を押すと中身の画面を開く。画面の右上に「テンプレート」と「新規配信」のボタンを出す
- 中身の画面は、上から次の4つの枠を出す
  1. 状態、作成者、作成日時、予約の日時か配信開始日時、配信方法、種別、配信対象と条件の値、重要なお知らせかどうか、掲載終了日と取り下げた日時と管理者を出す枠。この枠は、`noticeSkippedExpired` が真の送信では、掲載終了日の下に「掲載終了日を過ぎていたため、お知らせは表示していません。」を出す。`noticeSkippedExpired` が真の送信とは、送り始めるときに表示を終える日を過ぎていて、お知らせを出さなかった送信である
  2. 「配信内容」の枠。この枠は、メールの件名と本文と、お知らせのタイトルと本文を出し、送る手段に無いほうを出さない
  3. 「配信結果」の枠。この枠は、メールの数とお知らせを読んだ利用者の数を出す。`noticeSkippedExpired` が真の送信では、この枠は、お知らせを読んだ利用者の数の代わりに「表示していません」を出す
  4. 「配信先」の枠。この枠は、宛先の表を出す。宛先の表は、ユーザー名、メールアドレス、配信結果、対象外の理由を20件ずつ出す
- 中身の画面は、状態が予約中なら「予約をキャンセル」を、取り消したなら「この内容で新規作成」を、お知らせを含み取り下げていない送り始めた送信なら「掲載を終了する」を出す。中身の画面は、`noticeSkippedExpired` が真の送信には、利用者に出しているお知らせが無いので、「掲載を終了する」を出さない。取り消しと取り下げの前に、中身の画面は、してよいかを尋ねる
- 送っている途中の送信では、中身の画面は、「配信済み N / 残り N」の形で送り終えた宛先の数と残りの数を出し、開いているあいだ10秒ごとに `GET /api/admin/announcements/{id}` を呼び直す

![配信履歴](screens/04-history-list.png)

![配信詳細](screens/05-history-detail.png)

**呼び出し方**: 取り消しと取り下げが 409 を返したときは、「この配信は既に開始されているため、キャンセルできません。」か「このお知らせは既に掲載を終了しています。」を出し、中身を読み直す。

#### TemplateListContainer と TemplateEditContainer(テンプレートの画面)

対応する要件: 5.1, 8.1, 8.5

**役割**:
- テンプレートの一覧の画面は、名前、重要な連絡かどうか、直した日時を、名前の順に20件ずつ出す。長い名前は1行に収め、収まらない部分を「…」で省き、マウスを重ねると全文を出す。一覧の上に「新規作成」のボタンを出す
- 編集の画面は、名前、件名、本文、重要な連絡の欄と、差し込みの案内を出す。名前の欄は全文を出し、欄の下に文字数と上限の50を出す。一覧に無い差し込みの文字列があるときは、本文の欄の下に「使用できない差し込み項目があります: <文字列>」を出す。「削除」を押すと、削除してよいかを尋ねてから `DELETE` を呼ぶ
- 下の画像は、一覧の画面(左)と編集の画面(右)を並べたものである

![テンプレートの画面](screens/06-templates.png)

### frontend のお知らせの画面

#### NoticeBell と useGetUnreadNoticeCount(上部の帯の読んでいない数)

対応する要件: 10.1, 10.5

**役割**: `NoticeBell` は、`ProtectedLayout` の上部の帯の題名と `ThemeSwitch` の間に、鈴のボタンと読んでいない数を出す。数が0のときは鈴だけを出す。押すとお知らせの一覧(`/notices`)に移る。`useGetUnreadNoticeCount` は `GET /api/notices/unread-count` を TanStack Query で取り、お知らせを読んだときに無効にする。`useGetUnreadNoticeCount` が数を取れなかったときは、`NoticeBell` は鈴だけを出す。エラーの知らせと画面の移動は、今の共通の誤りの扱い(`handleApiError`)のとおりにする。

#### NoticeListContainer と NoticeDetailContainer(お知らせの一覧と開いた画面)

対応する要件: 10.2, 10.3, 10.4

**役割**: 一覧の画面は、`GET /api/notices` の答えを、新しい順に20件ずつ、未読か既読、題名、送った日、用途で出す。開いた画面は、`GET /api/notices/{id}` の本文を `LinkifiedText` で出し、本文を描いたあとに `POST /api/notices/{id}/read` を1回だけ呼び、一覧と読んでいない数の問い合わせを無効にする。下の画像は、一覧の画面(左)と開いた画面(右)を並べたものである。

![お知らせの画面](screens/07-notices.png)

#### PublicNoticeList(ログインしていない人に出すお知らせ)

対応する要件: 5.5, 10.4, 10.7

**役割**: `PublicNoticeList` は、`GET /api/public/notices` の答えを、題名、送った日、本文の始めの100文字で出し、「続きを読む」で本文の全体を `LinkifiedText` で出す。お知らせが無いときと、取れなかったときは、お知らせの欄を出さない。取れなかったときのエラーの知らせと画面の移動は、今の共通の誤りの扱い(`handleApiError`)のとおりにする。`LandingPage.tsx` は最初の見出しとボタンの下に、`Login.tsx` はログインの欄の上に、`PublicNoticeList` を置く。`PublicNoticeList` は、お知らせに「お知らせ」の見出しを付け、注意の枠で出す。`PublicNoticeList` は、読んだ記録を残さない。

![トップページ](screens/09a-top.png)

![ログイン画面](screens/09b-login.png)

#### LinkifiedText と DateTimePicker(共有の部品)

対応する要件: 7.2, 10.4

**役割**: `LinkifiedText` は、文字列の中の `http://` か `https://` で始まり空白か改行の前で終わる部分を、`target="_blank"` と `rel="noopener noreferrer"` を付けたリンクにし、ほかの部分は文字のまま出す。HTML として解釈しない。`DateTimePicker` は、`@mui/x-date-pickers` の日付と時刻の入力を包み、日本時間の日付と時刻を分の単位で選ばせ、ISO 8601 の文字列で返す。

### frontend の受信の設定

#### UserRegisterForm と AdminMailOptInSwitch(新規登録のチェックとユーザー設定の切り替え)

対応する要件: 9.1

**役割**: この節の部品は、新規登録の画面とユーザー設定の画面の2つに、受信の設定の欄を出す。

- 新規登録の画面: `UserRegisterForm` は、プライバシーポリシーのチェックの下に「運営からのお知らせメールを受け取る」のチェックを、チェックを入れた状態で出す。`UserRegisterForm` は、チェックの下に、小さい灰色の文で「※サービス終了などの重要なお知らせは、この設定にかかわらず送信されます。設定はユーザー設定からいつでも変更できます。」を出す。このチェックは登録のボタンを押せるかどうかに関わらない。`UserRegisterContainer` は、`registerMutation.mutate({ email, adminMailOptIn })` で送る。`UserRegisterForm` のチェックと、`UserRegisterContainer` が `adminMailOptIn` を送ることは、2回目の PR で行う
- ユーザー設定の画面: `SettingUserForm` は、2段階認証の切り替えの下に `AdminMailOptInSwitch` を置く。`AdminMailOptInSwitch` は、「お知らせメールの受信」のスイッチと、「受信しない設定にしても、サービス終了などの重要なお知らせは送信されます」の説明を出す。`SettingUserContainer` は、保存のときに値が変わったときだけ `adminMailOptIn` を送る

![新規登録の画面](screens/10-register.png)

![ユーザー設定の画面](screens/11-setting.png)

### terraform

#### terraform/modules/ses(SES の結果の送り先と SQS)

対応する要件: 4.3, 11.3

**役割**: SES のモジュールは、今の configuration set に、結果を EventBridge の既定のバスに送る設定を足し、EventBridge の規則で SQS のキューに入れる。`terraform apply` は人間が行う。

**呼び出し方**: 足す資源は次のとおりである。

- `data "aws_cloudwatch_event_bus" "default"`(名前は `default`)
- `aws_sesv2_configuration_set_event_destination`: `configuration_set_name` は `aws_ses_configuration_set.main.name`、`event_destination_name` は `eventbridge`、`matching_event_types` は `DELIVERY` `BOUNCE` `REJECT`、`event_bridge_destination.event_bus_arn` は既定のバスの ARN
- `aws_sqs_queue` の2つ: `${project_name}-ses-events` と `${project_name}-ses-events-dlq`。どちらも `sqs_managed_sse_enabled = true`、`message_retention_seconds = 1209600`。前者は `receive_wait_time_seconds = 20`、`visibility_timeout_seconds = 30`、`redrive_policy` の `maxReceiveCount` は 5
- `aws_cloudwatch_event_rule`: 既定のバスで、`event_pattern` は `{"source": ["aws.ses"], "detail": {"mail": {"tags": {"kp_recipient_id": [{"exists": true}]}}}}`
- `aws_cloudwatch_event_target`: 規則からキューへ
- `aws_sqs_queue_policy`: `events.amazonaws.com` に `sqs:SendMessage` を許し、条件を `aws:SourceArn` が規則の ARN であることにする
- `aws_cloudwatch_metric_alarm`: 送り直しの尽きたメッセージを置くキューの `ApproximateNumberOfMessagesVisible` が1以上で、`module.cloudwatch` の SNS の topic に知らせる
- 出力 `ses_events_queue_arn`

#### terraform/modules/iam(タスクの役割の権限)

対応する要件: 4.3, 11.3

**役割**: IAM のモジュールは、変数 `ses_events_queue_arn` を受け取り、ECS のタスクの役割に、そのキューへの `sqs:ReceiveMessage` `sqs:DeleteMessage` `sqs:GetQueueUrl` を許す方針を足す。今の `ses:SendEmail` の方針は変えない。

### テスト

#### frontend/e2e(入れ替えの前とあとを比べる E2E のテストと、今の E2E のテストの答え)

対応する要件: 10.1, 10.7

**役割**: 入れ替えの前とあとを比べる E2E のテストは、予期しない要求と答えを決めていない要求で失敗する。そのため、Claude は、`fixtures.ts` の答えに、`GET /api/notices/unread-count`(数は0)と `GET /api/public/notices`(空の一覧)の既定の答えを足す。`operations.ts` の行き先の数の書き方を、足した経路に合わせて直す。`baseline/requests.json` は、CI の報告に添えた記録から作り直す。`smoke.spec.ts` と `email-verification.spec.ts` にも、同じ2つの要求の答えを足す。

## データの形

### 表

Claude は、この節の表と `users` の列を、マイグレーション `V8__create_announcement_tables.sql` で作る。日時の列は、今の表と同じく `TIMESTAMP(6)` で、日本の時刻の見た目を入れる。今の時刻は、今のコードと同じく、呼ぶ側が日本の時刻にして引数で渡す。API の `scheduledAt` は、列に入れるときに日本の時刻に直し、答えに返すときに `+09:00` の時差を付ける。表示を終える日は日本時間の日付として `DATE` で持つ。

`users` に足す列:

- `admin_mail_opt_in BOOLEAN NOT NULL DEFAULT TRUE`

`announcement_templates`:

| 列 | 型と制約 |
|---|---|
| `id` | `UUID` 主キー |
| `name` | `VARCHAR(50) NOT NULL UNIQUE` |
| `subject` | `VARCHAR(100) NOT NULL` |
| `body` | `TEXT NOT NULL` |
| `important` | `BOOLEAN NOT NULL` |
| `created_by` `updated_by` | `UUID`、`users` を `ON DELETE SET NULL` で参照 |
| `created_at` `updated_at` | `TIMESTAMP(6) NOT NULL` |

`announcements`:

| 列 | 型と制約 |
|---|---|
| `id` | `UUID` 主キー |
| `status` | `VARCHAR(16) NOT NULL`、`scheduled` `sending` `sent` `cancelled` |
| `channel` | `VARCHAR(8) NOT NULL`、`mail` `notice` `both` |
| `purpose_code` | `VARCHAR(64) NOT NULL` |
| `audience` | `VARCHAR(16) NOT NULL`、`all` `selected` `filter` |
| `filter_key` `filter_value` | `VARCHAR(64)`、`TEXT`。`filter` のときだけ |
| `mail_subject` `mail_body` `important` | `VARCHAR(100)`、`TEXT`、`BOOLEAN`。メールを含むときだけ |
| `notice_title` `notice_body` `notice_display_until` | `VARCHAR(100)`、`TEXT`、`DATE`。お知らせを出すときだけ |
| `notify_undeliverable` | `BOOLEAN NOT NULL DEFAULT FALSE` |
| `notice_skipped_expired` | `BOOLEAN NOT NULL DEFAULT FALSE` |
| `scheduled_at` | `TIMESTAMP(6) NOT NULL` |
| `started_at` `finished_at` | `TIMESTAMP(6)` |
| `cancelled_at` `withdrawn_at` | `TIMESTAMP(6)` |
| `created_by` `cancelled_by` `withdrawn_by` | `UUID`、`users` を `ON DELETE SET NULL` で参照 |
| `created_at` | `TIMESTAMP(6) NOT NULL` |

索引: `(status, scheduled_at)`、`(created_at DESC)`。状態と送る手段と送り先の決め方は `CHECK` で値を限る。

`announcement_selected_users`:

| 列 | 型と制約 |
|---|---|
| `id` | `UUID` 主キー |
| `announcement_id` | `UUID NOT NULL`、`announcements` を参照 |
| `user_id` | `UUID`、`users` を `ON DELETE SET NULL` で参照 |

`announcement_recipients`:

| 列 | 型と制約 |
|---|---|
| `id` | `UUID` 主キー。タグ `kp_recipient_id` の値 |
| `announcement_id` | `UUID NOT NULL`、`announcements` を参照 |
| `user_id` | `UUID`、`users` を `ON DELETE SET NULL` で参照 |
| `mail_status` | `VARCHAR(16)`、`queued` `sending` `pending` `delivered` `failed` `unknown` `not_sent`。お知らせだけの送信では NULL |
| `not_sent_reason` | `VARCHAR(32)`、`withdrawn` `no_verified_email` `suppressed` `opted_out` |
| `ses_message_id` | `VARCHAR(255)` |
| `notice_target` | `BOOLEAN NOT NULL` |
| `updated_at` | `TIMESTAMP(6) NOT NULL` |

索引: `(announcement_id, mail_status)`、`(user_id) WHERE notice_target`。宛先の行はメールアドレスを写さない。

`notice_reads`:

| 列 | 型と制約 |
|---|---|
| `id` | `UUID` 主キー |
| `announcement_id` | `UUID NOT NULL`、`announcements` を参照 |
| `user_id` | `UUID`、`users` を `ON DELETE SET NULL` で参照 |
| `read_at` | `TIMESTAMP(6) NOT NULL` |

`UNIQUE (announcement_id, user_id)`。退会して `user_id` が NULL になった行は、この制約で重ならない。

`mail_suppressions`:

| 列 | 型と制約 |
|---|---|
| `email_sha256` | `BYTEA` 主キー。小文字にしたメールアドレスの SHA-256 の値 |
| `created_at` | `TIMESTAMP(6) NOT NULL` |

メールアドレスそのものは持たない。退会した利用者のメールアドレスを残さないためである。

退会の手順(`db/queries/users.sql` の11の問い合わせ)には、行を消す問い合わせを足さない。新しい表の `users` への参照は `ON DELETE SET NULL` で、`users` の行を消すと NULL になる。

### やり取りするデータ

`AnnouncementInput`:

```json
{
  "channel": "mail | notice | both",
  "purpose": "service_end",
  "audience": { "type": "all | selected | filter", "userIds": ["uuid"], "filterKey": "resume_count", "filterValue": "has" },
  "mail": { "subject": "...", "body": "...", "important": true },
  "notice": { "title": "...", "body": "...", "displayUntil": "2027-06-30" },
  "notifyUndeliverable": false,
  "scheduledAt": "2027-03-31T10:00:00+09:00"
}
```

`AnnouncementDetail` は、`AnnouncementInput` の内容に加えて、`id` `status` `createdAt` `startedAt` `finishedAt` `createdBy` `cancelledAt` `cancelledBy` `noticeWithdrawnAt` `noticeWithdrawnBy` `noticeSkippedExpired`、用途と条件と値の表示名、選んだ利用者の一覧と退会した人数、`mailCounts { delivered, failed, pending, unknown, notSent }`、`progress { done, remaining }`、`readCount` を持つ。管理者は `{ username, withdrawn }` の形で返す。`AnnouncementSummary` は、一覧に要る `id` `status` `scheduledAt` `startedAt` `title` `channel` `purpose` `createdBy` と、送っている途中の送信だけの `progress { done, remaining }` を持つ。`title` は、メールを含む送信ではメールの件名、「お知らせだけ」の送信ではお知らせの題名である。一覧の画面は、送り終えた宛先の数を `done`、宛先の全体の数を `done` と `remaining` の和で出す。

## 失敗したときの扱い

- 入力の誤り(400): 欄の名前ごとの文を `ErrorResponse` で返す。画面は、今の `handleApiError` が置き場に入れた文を、欄の下に出す
- 権限の無い要求(403): `RequireLogin` が断る。画面は今と同じくログアウトしてトップに移る。管理者でない利用者の画面は、`AdminGuard` で管理の画面を描かず、管理者の API を呼ばない
- 状態が食い違う操作(409): 取り消しと取り下げで、送信がもう `scheduled` でないとき。画面は文を出して読み直す
- SES の失敗: 「Dispatcher(送る処理)」の節と「Mailer(SES に1通を送る部品)」の節のとおり、宛先の行の状態で扱い、送り直しで2通にならないようにする。どの宛先にも送れない誤りは、ERROR のログを出して60秒ごとに試し直す
- SES の結果が届かないとき: 宛先は「結果待ち」のまま残る。キューが無いときは `EventConsumer` が5分ごとに探し直す。送り直しの尽きたメッセージはアラームで知らせる
- ログ: `Dispatcher` は、送り始めと送り終わりに送信の ID と数を INFO で出す。宛先ごとのログには、メールアドレスを出さず、宛先の行の ID だけを出す

## テストの方針

- 単体テスト:
  - `Renderer` が、`{{ユーザー名}}` を名前に入れ替え、名前が空なら「ご利用者」を入れ、一覧に無い名前を返し、閉じていない `{{` を文字として残すこと
  - 入力の確認が、送る手段か送り先の決め方の無い入力、101文字の件名、送る日と同じ表示を終える日、今より前の予約の日時、「メールだけ」でないときの `notifyUndeliverable` を断ること
  - `Mailer` の誤りの分け方が、速さの上限、1日の上限、`MessageRejected`、configuration set が無いこと、時間切れを、それぞれの種類に分けること
  - `Catalog` に、テストのための差し込みの項目を足すと、`Renderer.Check` がその項目を受け付け、`Render` がその項目の値を入れること
  - frontend の `draftSync` が、「両方」で `touched` が偽の欄だけをメールに合わせ、テンプレートを選ぶと置き換えて `touched` を偽に戻し、取り消した予約から開いた書きかけを合わせないこと。「メールの内容をコピー」で、メールの件名と本文をお知らせの欄に入れ、`touched` を変えないこと
- 結合テスト: 結合テストは、testcontainers-go の Postgres、偽の `Mailer`、時刻を決めた関数を使う。結合テストは、SES の結果を、`EventConsumer.Apply` に本文を渡して入れる。結合テストで確かめることは、次のとおりである。
  - 予約の日時の1分前の時刻では送り始めず、予約の日時を過ぎた時刻では送り始めること。今より前の予約を 400 で断ること。表示を終える日を過ぎた時刻では、お知らせを利用者にもログインしていない人にも出さないこと。送り始める時刻に表示を終える日を過ぎていた送信では、`notice_skipped_expired` が真になること
  - ロックを取った接続を `pg_terminate_backend` で切った `Dispatcher` と、ロックを取り直した別の `Dispatcher` を動かしても、宛先ごとに `Mailer` が1回だけ呼ばれること
  - `Bounce` の `Permanent` の本文で宛先が `failed` になり、メールアドレスの SHA-256 の値が `mail_suppressions` に入ること。`Reject` の本文で `failed` になること。読めない本文では、`Apply` が誤りを返し、行が変わらないこと
  - 既定の条件 `resume_count` の `has` と `none` で、人数と送り始めの宛先の行が絞られること。選択肢に無い値を 400 で断ること
  - 送り先が「全員」の重要でないメールで、確認を済ませたメールアドレスの無い利用者、届かないと分かったメールアドレスの利用者、受信を止めた利用者に、それぞれの理由で送らず、重要な連絡では受信を止めた利用者にも送ること
  - `sending` のまま残った宛先の行が、次にロックを取ったときに `unknown` になり、`Mailer` が呼ばれず、その後の `Delivery` のイベントで `delivered` になること
  - 2つの `Dispatcher` を同時に動かしても、ロックを取った1つだけが送り、宛先ごとに `Mailer` が1回だけ呼ばれること。予約の取り消しと送り始めが同時に起きても、どちらか一方だけが成り立つこと
  - テストのメールの要求に、ほかの利用者のメールアドレスと ID を載せても、偽の `Mailer` の宛先がログインしている管理者のメールアドレスだけであること
  - 管理者でない利用者が `/api/admin` の下の各経路を呼ぶと 403 になり、行が変わらないこと。`/api/public/notices` が「全員」宛てのお知らせだけを「ご利用者」で返し、取り下げたものと表示を終える日を過ぎたものを返さないこと。宛先が退会しても、メールの数と読んだ数が変わらないこと
  - テストのための用途、差し込みの項目、値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件を足した `Catalog` で `Service` を作ると、次のことが成り立つこと。用途が、一覧の答えと、お知らせの一覧の答えと、送った記録の答えに出る。差し込みの項目が、一覧の答えに出て、テンプレートと送信の件名と本文で受け付けられ、宛先ごとの値で届く。条件が、一覧の答えに出て、人数と送り始めの宛先の行の両方に効き、メールとお知らせの両方の宛先を絞り、条件と値が送信の行と送った記録の答えに残る
- 画面を通しで操作するテスト(Playwright と `page.route` の答え):
  - 管理者が送る画面を開くと、送る手段と送り先の決め方が選ばれていないこと。管理者が送る手段と送り先の決め方を選ぶまで、「確認画面へ」で確認する画面に進めないこと。管理者が選んで確認する画面に進むと人数が出て、確定で送った記録の中身の画面に移ること
  - テンプレートから入れた本文を書き換えて確定すると、保存のしかたを尋ねる画面が出ること
  - 送った記録の中身の画面に、メールの件名と本文と、お知らせのタイトルと本文が出ること。送っている途中の送信の一覧の行に、送り終えた数と全体の数が出ること
  - 利用者を探す欄の候補に、ユーザー名とメールアドレスと登録日が出て、候補を押すと選んだ利用者の表に足されること
  - `noticeSkippedExpired` が真の送信の中身の画面に「掲載終了日を過ぎていたため、お知らせは表示していません。」が出て、「掲載を終了する」のボタンが出ないこと
  - 管理者でない利用者のメニューに「管理」が出ず、管理の画面の URL を開くとページが見つからない画面が出ること
  - 読んでいないお知らせが1件ある利用者の上部の帯に数が出て、お知らせを開くと既読の要求が送られ、本文の URL がリンクになること
  - ランディングページとログインの画面に「全員」宛てのお知らせが出ること

## 安全

- テストのメールの宛先は、要求の本文から決めない。要求の型に送り先の欄を作らず、ログインしている利用者の ID だけで宛先を決める
- お知らせの本文は、HTML として解釈せずに文字として出す。リンクにするのは `http://` と `https://` で始まる部分だけで、`javascript:` などの形はリンクにしない。リンクには `rel="noopener noreferrer"` を付ける
- ログイン無しで読める `/api/public/notices` は、「全員」宛てのお知らせだけを、利用者の名前を入れずに返す。宛先ごとのお知らせと、管理者の情報は返さない
- 利用者を探す処理は、`ILIKE` の特別な文字を文字として扱い、問い合わせに値を引数で渡す
- 届かないと分かったメールアドレスは、SHA-256 の値だけを持つ
- SQS のキューは、規則の ARN を条件にして EventBridge だけに書き込ませる。アプリはメッセージの中のタグの UUID で宛先の行を探し、行の状態が `sending` `pending` `unknown` のときだけ変える。偽のメッセージが入っても、送ったメールの結果のほかは変わらない
- ログに宛先のメールアドレスと本文を出さない

## 性能

- 送る速さは毎秒2通を既定にする。宛先が1万人なら、送り終えるまで約83分かかる。SES の送る速さの上限を上げたあとは、`SendRatePerSecond` の値を変える
- 送り始めのトランザクションは、宛先の行を、利用者の ID の配列を `unnest` で渡す1つの `INSERT` で作る
- 読んでいない数の問い合わせは、ログインした画面を開くたびに呼ばれうる。`useGetUnreadNoticeCount` は、今の TanStack Query の既定の `staleTime` の1分のあいだ、同じ数を使い回す。問い合わせは、`announcement_recipients (user_id) WHERE notice_target` の索引と `notice_reads` の一意の制約の索引を使う
- 送った記録の中身の画面が読み直す数は、 `(announcement_id, mail_status)` の索引で数える

## 移行

```mermaid
flowchart TD
    PR1[1回目の PR 表と機能と記録の欄を読む処理] --> Apply[人間が terraform apply]
    PR1 --> Deploy1[人間が本番にデプロイ]
    Deploy1 --> PR2[2回目の PR 登録の画面のチェックと記録の欄を書く処理]
    PR2 --> Deploy2[人間が本番にデプロイ]
```

- 1回目の PR は、マイグレーション、`internal/announcement`、API、画面、terraform、入れ替えの前とあとを比べる E2E のテストの基準の作り直しを含む。1回目の PR の版のアプリは、登録の途中の記録の欄 `adminMailOptOut` を読むが、書かない
- `terraform apply` は、アプリのデプロイの前でも後でもよい。apply の前にアプリが動くと、`EventConsumer` はキューを見つけられずに5分ごとに探し直す。そのあいだ、送った宛先の行は「結果待ち」のまま残る。`EventConsumer` は、apply のあとに届いたイベントから、結果を宛先の行に当てはめる
- 2回目の PR は、人間が1回目の PR を本番にデプロイしたあとに出す。`UserRegistrationRequest` の `adminMailOptIn`、記録への欄の書き込み、登録の画面のチェックを含む。欄の無い記録は、チェックの無い画面から登録を始めた人の記録なので、受け取る設定として読むのが正しい。そのため、2回目の PR の前に、古い記録が期限切れになるのを待たなくてよい
- 元に戻すとき: マイグレーションは新しい表と列を足すだけなので、アプリを前の版に戻しても動く。表は残す。送っている途中でアプリを前の版に戻すと、送る処理が止まる。アプリを新しい版に戻すと、`Dispatcher` は残りの宛先から送り続ける
- 確かめる点: SES から EventBridge と SQS を経て結果が入る経路は、本番でしか動かない。そのため、所有者は、1回目のデプロイと `terraform apply` のあと、全員に送る前に次の2つを確かめる
  - SES の送る上限と試用の制限が外れていることを、AWS マネジメントコンソールで確かめる
  - 送り先を「選んだ利用者」にして自分だけを選び、本物の送信を1件送る。送った記録の中身の画面で、自分の宛先の配信結果が「配信成功」になることを確かめる。「確認中」のまま残ったら、送り直しの尽きたメッセージを置くキューのメッセージを見て、読み方を直す
