# design のレビューの記録

## サイクル1 往復1(2026-12-16)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- design.md 使う既存の仕組み「`RequireLogin` は、ログインしていない要求を 401 で、`/api/admin` の下で役割 ADMIN の無い要求を 403 で断る」: backend/internal/auth/middleware.go 56-90行 / 合っていた
- design.md 使う既存の仕組み「`authctx.UserID` でログインしている利用者の ID を取り出す」: backend/internal/auth/middleware.go 65行 / 合っていた
- design.md 使う既存の仕組み「機能のパッケージは `internal/platform` と `internal/auth` だけを読み込める」: backend/.golangci.yml 38-52行 / 合っていた
- design.md 部品 httpapi「既定の上限は 64KB。`bodylimit.go` の一覧に足す」: backend/internal/httpapi/bodylimit.go 14-38行(`path.Match` の書き方で、`*` が経路の1つの区切りに当たる) / 合っていた
- design.md 部品 起動と設定「止めるときの今の待ち時間は90秒」: backend/cmd/keirekipro/main.go 48-50行、253-261行 / 合っていた
- design.md 使う既存の仕組み「`config` の `FrontendBaseURL` と `SESFromAddress`、本番の値は `defaultApp` で決める」: backend/internal/platform/config/config.go 36-48行、220-239行 / 合っていた
- design.md 使う既存の仕組み「`awsclient` の今の SES のクライアント」: backend/internal/platform/awsclient/awsclient.go 28-34行、66-68行 / 合っていた
- design.md 部品 Mailer「今ある自動のメールは SES の v1 の `SendEmail` で、configuration set を付けていない」: backend/internal/auth/mail.go 113-118行 / 合っていた
- design.md 使う技術「`service/ses` v1.44.0。`service/sqs` は新しく足す」: backend/go.mod 21行 / 合っていた
- design.md ファイルの構成「`backend/sqlc.yaml` に V8 を足す」: backend/sqlc.yaml 10-16行(V1〜V7 を1つずつ並べる) / 合っていた。ただし、このファイルがゲート設定ファイルであることが書かれていない(D1-1-5)
- design.md プロジェクトの決まり「backend の品質チェックの設定と `.github/` は変えない」: backend/CLAUDE.md 73行(`sqlc.yaml` はゲート設定ファイル)、.github/CODEOWNERS 81行 / 食い違っていた(D1-1-5)
- design.md 部品 Dispatcher「表の形の履歴が使う鍵は 4450700001」: backend/internal/platform/migrate/migrate.go 60行 / 合っていた
- design.md データの形「日時の列は、今の表と同じく `TIMESTAMP(6)` で、UTC の時刻を入れる」: backend/db/migrations/V1__create_tables.sql 2-10行(型は `TIMESTAMP(6)`)、backend/internal/platform/database/database.go 20-21行と69行(接続の時間帯は Asia/Tokyo)、backend/internal/auth/accesstoken.go 23-28行、backend/internal/users/provider.go 16-21行、backend/internal/resume/store.go 628-631行(今の表には日本の時刻の見た目で書く)、terraform/modules/rds/main.tf 18-21行(本番のデータベースの時間帯も Asia/Tokyo) / 食い違っていた(D1-1-1)
- design.md 部品 受信の設定「登録の途中の記録 `registrationRequest`。`createVerifiedUser` と `createOIDCUser` が利用者を作る」: backend/internal/auth/registration.go 16-36行、138行、backend/internal/auth/emailverification.go 317行、backend/internal/auth/oidccallback.go 559行 / 合っていた
- design.md ファイルの構成「`backend/db/queries/users.sql`: 利用者の情報を読む問い合わせと更新の問い合わせに `admin_mail_opt_in` を足す」: backend/db/queries/users.sql 1-50行(退会の11の `DELETE` だけ)、backend/db/queries/auth.sql 9行、35行、63行、97-120行 / 食い違っていた(D1-1-3)
- design.md ファイルの構成と部品 受信の設定「利用者を作る `INSERT`(`db/queries/auth.sql`)」: backend/db/queries/auth.sql 97-120行(`UpsertUser`。`ON CONFLICT (id) DO UPDATE SET` を持つ)、backend/internal/auth/emailverification.go 455-456行、backend/internal/auth/exported.go 46行、backend/internal/users/update.go 108行 / 食い違っていた(D1-1-3)
- design.md データの形「退会の手順は `db/queries/users.sql` の11の問い合わせ。先頭に決まりの文がある」: backend/db/queries/users.sql 1-50行 / 合っていた
- design.md 部品 受信の設定「`UpdateUserInfoRequest` は multipart。`UpdateInput` は送られた項目だけを同じトランザクションで変える」: backend/api/openapi.yaml 545-547行、1859-1871行、backend/internal/users/update.go 24-33行、65-109行 / 合っていた
- design.md ファイルの構成、部品 受信の設定、移行「`RegisterRequest` に `adminMailOptIn` を足す」: backend/api/openapi.yaml 220行(`/api/auth/register` の要求の型は `UserRegistrationRequest`。`RegisterRequest` の名前の型は無い) / 食い違っていた(D1-1-4)
- design.md 部品 terraform「今の configuration set は `aws_ses_configuration_set.main`。本番の名前は `keirekipro-config-set`」: terraform/modules/ses/main.tf 1-7行、terraform/variables.tf 10行 / 合っていた
- design.md 部品 Dispatcher「今の `ses:SendEmail` の権限は、条件 `ses:FromAddress` を持つ」: terraform/modules/iam/main.tf 132-156行 / 合っていた
- design.md 部品 terraform「`module.cloudwatch` の SNS の topic」: terraform/modules/cloudwatch/main.tf 2行、terraform/modules/cloudwatch/outputs.tf 1-3行 / 合っていた
- design.md 使う技術「AWS provider は `~> 6.41`」: terraform/modules/ses/versions.tf / 合っていた
- design.md 全体の構成「アプリが止まっている時間は、データベースも止まっている」: terraform/modules/scheduler/main.tf 78-175行 / 合っていた
- design.md 所有者への提案「今の lint は、auth、contact、resume、user の4つの組で、ほかの feature の名前を並べて禁じている」: frontend/.oxlintrc.json 173-245行 / 合っていた
- design.md 部品 MainMenu と AdminGuard「`useUserAuthStore` の利用者は `roles` を持つ。`NotFound` は `variant="content"` を持つ。ログインが要る経路は `ProtectedLayout` の下にある」: frontend/src/types/user.ts 12行、frontend/src/components/errors/NotFound.tsx 10-14行、frontend/src/routes/AppRouter.tsx 61-75行 / 合っていた
- design.md 部品 NoticeBell「上部の帯に題名と `ThemeSwitch` がある」: frontend/src/components/layouts/ProtectedLayout.tsx 55-73行 / 合っていた
- design.md 作らないもの、失敗したときの扱い「403 の答えを受けた画面は、ログアウトしてトップに移る」: frontend/src/lib/apiErrorHandler.ts 58-63行 / 合っていた
- design.md 失敗したときの扱い「今の `handleApiError` は、400 の文を置き場に入れる」: frontend/src/lib/apiErrorHandler.ts 39-56行 / 合っていた
- design.md 部品 PublicNoticeList と NoticeBell「取れなかったときは、何も出さない(鈴だけを出す)」: frontend/src/lib/apiClient.ts 197-200行、234-254行、frontend/src/lib/apiErrorHandler.ts 33-37行、65-74行(生成した関数は、失敗のたびに共通の扱いを通り、500 では知らせの帯を出し、502〜504 ではメンテナンスの画面に移る) / 食い違っていた(D1-1-10)
- design.md 部品 送る画面「今の `useDebounce`」: frontend/src/hooks/useDebounce.ts 13行、52行(ファイルの名前は合う。関数の名前は `useDebouncedCallback` と `useDebouncedValue`) / 合っていた
- design.md 使う既存の仕組み「`createStore`」: frontend/src/lib/store.ts 30行 / 合っていた
- design.md 性能「TanStack Query の既定の `staleTime` は1分」: frontend/src/lib/queryConfig.ts 10行 / 合っていた
- design.md 部品 新規登録のチェック「`UserRegisterContainer` は `registerMutation.mutate({ email })` で送る。`SettingUserContainer` は変わったときだけ送る」: frontend/src/features/auth/components/UserRegisterContainer.tsx 17行、frontend/src/features/user/components/SettingUserContainer.tsx 96-99行 / 合っていた
- design.md 部品 新規登録のチェックとユーザー設定の切り替え「`AdminMailOptInSwitch` は、2段階認証の切り替えの下に置く。変えるのは `SettingUserContainer.tsx`」: frontend/src/features/user/components/SettingUserForm.tsx 124-131行(2段階認証の切り替えは `SettingUserForm.tsx` にある)、frontend/src/types/user.ts 4-12行、frontend/src/utils/userUtils.ts 23行 / 食い違っていた(D1-1-6)
- design.md 部品 比べる E2E のテスト「予期しない要求と答えを決めていない要求で失敗する。基準は CI の報告に添えた記録から作る」: frontend/e2e/regression/regression.spec.ts 258-290行、318行、348行 / 合っていた
- design.md 部品 比べる E2E のテスト「今の E2E のテストは `smoke.spec.ts` と `email-verification.spec.ts`」: frontend/e2e/ の下の `*.spec.ts`(この2つと `regression/regression.spec.ts` だけ) / 合っていた
- design.md 使う既存の仕組み「`@mui/x-date-pickers` が入っている」: frontend/package.json 26行 / 合っていた
- design.md ファイルの構成「`README.md` の構成図と技術の表の SES の行、`doc/設計図/ER図.md` と `パッケージ図.md`」: README.md 17-33行、61行、doc/設計図/ の2つのファイル / 合っていた

### 受入基準ごとの確かめ方

「結合」は backend の結合テスト(testcontainers-go の Postgres と偽の `Mailer`)で、動かす場所は `run-check.sh backend` のコンテナと CI である。「単体」は backend の単体テスト、「画面の単体」は Vitest、「E2E」は Playwright と `page.route` の答えで、動かす場所は `run-check.sh frontend` のコンテナと CI である。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | E2E | コンテナと CI | 管理者と管理者でない利用者の `GET /api/users/me` の答え | テストの方針の E2E の3つ目 |
| 1.2 | E2E | コンテナと CI | 同上 | テストの方針の E2E の3つ目 |
| 1.3 | 結合 | コンテナと CI | 役割 ADMIN の無い利用者 | テストの方針の結合の5つ目 |
| 1.4 | 結合 | コンテナと CI | 管理者2人 | 部品 Service、Template、History(テストの方針に名前は無い) |
| 2.1 | E2E | コンテナと CI | 一覧の API の答え | テストの方針の E2E の1つ目 |
| 2.2 | 結合と画面の単体 | コンテナと CI | 用途を足した `Catalog` | 部品 Catalog、送る画面 |
| 2.3 | 単体と E2E | コンテナと CI | なし | 部品 Service の `validate.go` |
| 2.4 | 画面の単体 | コンテナと CI | なし | テストの方針の単体の5つ目 |
| 2.5 | 単体 | コンテナと CI | なし | テストの方針の単体の2つ目 |
| 2.6 | 単体 | コンテナと CI | 偽の SES の呼び出し先 | 部品 Mailer(文字だけの本文) |
| 2.7 | 単体と結合 | コンテナと CI | 日本時間の今日を決める時刻 | 無い(D1-1-8) |
| 2.8 | 結合 | コンテナと CI | なし | テストの方針の結合の1つ目 |
| 3.1 | E2E | コンテナと CI | 一覧の API の答え | テストの方針の E2E の1つ目 |
| 3.2 | 結合 | コンテナと CI | 利用者の行 | 部品 Audience の利用者を探す処理 |
| 3.3 | 結合 | コンテナと CI | 職務経歴書を持つ利用者と持たない利用者 | 無い(D1-1-7) |
| 3.4 | 結合 | コンテナと CI | 予約のあとに足した利用者、予約の日時を過ぎた状態 | 無い(D1-1-8) |
| 3.5 | 結合 | コンテナと CI | 予約のあとに消した利用者 | 部品 Dispatcher の送り始め |
| 3.6 | 結合 | コンテナと CI | 送ったあとに足した利用者 | 部品 Notice |
| 4.1 | 結合 | コンテナと CI | 確認前と設定待ちのメールアドレスの利用者 | テストの方針の結合の1つ目 |
| 4.2 | 結合 | コンテナと CI | 受信を止めた利用者 | テストの方針の結合の1つ目 |
| 4.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | `Bounce` のイベントを入れる手段。本番では SES から SQS までの実物 | 無い(D1-1-8、D1-1-9) |
| 4.4 | 結合 | コンテナと CI | 4つの理由に当たる利用者 | テストの方針の結合の1つ目 |
| 4.5 | 結合と E2E | コンテナと CI | メールを送れない利用者 | 部品 Audience、Notice |
| 5.1 | 画面の単体 | コンテナと CI | 一覧の API の答え | 部品 送る画面、テンプレートの画面 |
| 5.2 | 単体と結合 | コンテナと CI | なし | テストの方針の単体の1つ目 |
| 5.3 | 単体 | コンテナと CI | なし | テストの方針の単体の1つ目 |
| 5.4 | 単体 | コンテナと CI | なし | テストの方針の単体の1つ目 |
| 5.5 | 結合 | コンテナと CI | 「全員」宛てのお知らせの行 | テストの方針の結合の5つ目 |
| 6.1 | E2E | コンテナと CI | 一覧と人数の API の答え | テストの方針の E2E の1つ目 |
| 6.2 | 結合と E2E | コンテナと CI | 送らない理由ごとの利用者 | 部品 Preview |
| 6.3 | 結合 | コンテナと CI | 宛先の利用者 | 部品 Preview |
| 6.4 | 結合 | コンテナと CI | 管理者の利用者、偽の `Mailer` | 部品 TestMail |
| 6.5 | 結合 | コンテナと CI | 管理者の利用者とほかの利用者、偽の `Mailer` | テストの方針の結合の4つ目 |
| 6.6 | 結合 | コンテナと CI | 同上 | 部品 TestMail |
| 7.1 | 結合と E2E | コンテナと CI | なし | 部品 Service |
| 7.2 | 単体と画面の単体 | コンテナと CI | 今の時刻を決める手段 | テストの方針の単体の2つ目(時刻の決め方は無い。D1-1-8) |
| 7.3 | 結合 | コンテナと CI | 予約の日時をまだ過ぎていない状態と過ぎた状態、表示を終える日を過ぎた状態 | 無い(D1-1-1、D1-1-8) |
| 7.4 | 結合 | コンテナと CI | 2つの `Dispatcher` | テストの方針の結合の3つ目 |
| 7.5 | 画面の単体 | コンテナと CI | 取り消した送信の答え | テストの方針の単体の5つ目 |
| 7.6 | 結合 | コンテナと CI | 送っている途中の宛先の行 | 部品 History の進み具合 |
| 7.7 | 結合 | コンテナと CI | 2つの `Dispatcher`、`Delivery` のイベントを入れる手段、ロックの接続を切る手段 | テストの方針の結合の2つ目と3つ目(イベントを入れる手段とロックを失った場面は無い。D1-1-2、D1-1-8) |
| 7.8 | 結合 | コンテナと CI | なし | 部品 Mailer(自動のメールの送り方を変えない) |
| 8.1 | 結合 | コンテナと CI | なし | 部品 Template |
| 8.2 | 画面の単体 | コンテナと CI | テンプレートの答え | テストの方針の単体の5つ目 |
| 8.3 | E2E | コンテナと CI | テンプレートと送信の API の答え | テストの方針の E2E の2つ目 |
| 8.4 | 結合 | コンテナと CI | なし | 部品 Service(件名と本文を写す) |
| 8.5 | 画面の単体 | コンテナと CI | なし | 部品 テンプレートの画面 |
| 9.1 | 結合と画面の単体 | コンテナと CI | Redis の登録の途中の記録(testcontainers-go の Redis) | 部品 受信の設定(D1-1-3、D1-1-4 のとおり、変える問い合わせと型の名前が違う) |
| 9.2 | 結合 | コンテナと CI | 受信を止めた利用者 | 部品 Audience |
| 9.3 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter` |
| 9.4 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter` |
| 10.1 | E2E | コンテナと CI | 読んでいない数の答え | テストの方針の E2E の4つ目 |
| 10.2 | 結合と画面の単体 | コンテナと CI | お知らせの行 | 部品 Notice |
| 10.3 | E2E と結合 | コンテナと CI | お知らせの答え | テストの方針の E2E の4つ目 |
| 10.4 | E2E と画面の単体 | コンテナと CI | URL を含む本文 | テストの方針の E2E の4つ目 |
| 10.5 | 結合 | コンテナと CI | 取り下げた行、表示を終える日を過ぎた行 | テストの方針の結合の5つ目(日付の作り方は無い。D1-1-8) |
| 10.6 | 結合 | コンテナと CI | 送り始めた送信の行 | 部品 Service の `withdraw-notice` |
| 10.7 | 結合と E2E | コンテナと CI | 「全員」宛てと「全員」でないお知らせの行 | テストの方針の結合の5つ目、E2E の5つ目 |
| 11.1 | 結合 | コンテナと CI | 4つの状態の送信の行 | 部品 History |
| 11.2 | 結合 | コンテナと CI | 同上 | 部品 History、やり取りするデータ |
| 11.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | 状態ごとの宛先の行、イベントを入れる手段。本番では SES から SQS までの実物 | 部品 History(本番の確かめは無い。D1-1-9) |
| 11.4 | 結合 | コンテナと CI | 送ったあとに足した利用者 | 部品 History |
| 11.5 | 結合 | コンテナと CI | 宛先の行 | 部品 History |
| 11.6 | 結合 | コンテナと CI | 送ったあとに消した利用者 | テストの方針の結合の5つ目 |
| 11.7 | 結合 | コンテナと CI | なし(消す経路が無いこと) | 部品 History |
| 12.1 | 結合 | コンテナと CI | テストのための用途を足した `Catalog` | テストの方針の結合の6つ目 |
| 12.2 | 単体と結合 | コンテナと CI | テストのための項目を足した `Catalog` | テストの方針の単体の4つ目、結合の6つ目 |
| 12.3 | 結合 | コンテナと CI | 値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件を足した `Catalog` | テストの方針の結合の6つ目(選択肢の値を持つ条件は無い。D1-1-7) |

### 申告

1. 送る処理と結果の受け取りを、HTTP の受け口と同じアプリの中の goroutine で動かす
   - Issue の記載: 「送る日時を予約でき、予約を取り消せる」「アプリが止まっている時間の予約は、アプリが動き出してから送る」。動かし方は書かれていない
   - 決めたこと: 起動の直後と60秒ごとに見回り、PostgreSQL の勧告ロック `pg_try_advisory_lock(4450700002)` を取った1つのタスクだけが、毎秒2通で送る
   - 他にありえた選択肢: EventBridge Scheduler で予約ごとに別のタスクを動かす。送る処理だけの別の ECS のサービスを作る
   - 外れていた場合: アプリの入れ替えのたびに、送っている途中の送信が止まり、新しいタスクが続きを送る。ロックの接続が切れたときの扱いが書かれていないので、2つのタスクが同じ宛先に送りうる(D1-1-2)。宛先が1万人なら、送り終えるまで約83分かかり、アプリが止まる 20:00 をまたぐと、続きは次の朝になる
2. SES の結果を、configuration set の EventBridge の送り先と SQS で受ける
   - Issue の記載: 「いつ・誰が・誰に・何を送り、届いたかどうかを、管理者が画面であとから見られる」。受け取り方は書かれていない
   - 決めたこと: terraform に、SES の結果の送り先、EventBridge の規則、SQS のキュー2つ、アラーム、タスクの役割の `sqs:ReceiveMessage` `sqs:DeleteMessage` `sqs:GetQueueUrl` を足す。`terraform apply` は人間が行う。開発環境では結果を受け取らない
   - 他にありえた選択肢: SNS を経て HTTP の受け口で受ける。結果を受け取らず、SES が受け付けたことだけを記録する
   - 外れていた場合: 本番でしか動かない経路なので、イベントの形の読み方が違っていると、全員に送った最初の送信の結果が「結果待ち」のまま残り、読めなかったメッセージは消える(D1-1-9)。IAM の権限を広げる変更なので、PR 本文に理由を書く決まり(terraform/CLAUDE.md)に当たる
3. マイグレーション V8 で6つの表と `users.admin_mail_opt_in` を足し、退会のときに行を消さずに残す
   - Issue の記載: 表の形は書かれていない。「いつ・誰が・誰に・何を送り、届いたかどうか」を見られることだけが書かれている
   - 決めたこと: 宛先、読んだ記録、選んだ利用者の行は、退会のときに `ON DELETE SET NULL` で残す。日時の列には UTC の時刻を入れる。マイグレーションは所有者の承認が要る
   - 他にありえた選択肢: 退会のときに行を消し、数を送信の行に写しておく
   - 外れていた場合: 表は本番に1つで、あとから形を変えにくい。日時の入れ方は今の表と違うので、予約の日時の比べが9時間ずれる(D1-1-1)。退会の決まりの文(`users.sql` の先頭)に例外を足すことになる
4. 届かないと分かったメールアドレスを、SHA-256 の値だけで持ち、消す手段を作らない
   - Issue の記載: 書かれていない(requirements の要件4の受入基準3が「そのあとの送信で送らない」と決めた)
   - 決めたこと: `mail_suppressions` に、小文字にしたメールアドレスの SHA-256 の値だけを入れる。画面にも API にも、値を消す操作は無い
   - 他にありえた選択肢: 利用者の行に目印の列を持つ。管理者が値を消せる画面を作る
   - 外れていた場合: メールボックスが作り直されて届くようになった宛先にも、重要な連絡が届かないままになる。直すには、開発者がデータベースの行を手で消す
5. どの宛先にも送れない誤りと1日の上限のときの待ち方、結果の分からない宛先の扱い
   - Issue の記載: 書かれていない(requirements の要件7の受入基準7が、送れたかどうか分からない宛先に送り直さないと決めた)
   - 決めたこと: 時間切れ、通信の誤り、5xx は `unknown` にして送り直さない。1日の上限は1時間待つ。どの宛先にも送れない誤りは60秒ごとに試し直す。管理者に知らせる画面もアラームも無く、ERROR のログだけを出す
   - 他にありえた選択肢: 送信の状態に「止まっている」を足し、送った記録の画面に出す
   - 外れていた場合: SES の1日の上限を使い切ると、同じアカウントで送る確認のメールと2段階認証のコードのメールも、その日は送れなくなる(要件7の受入基準8)。管理者は2段階認証が要るので、ログインもできなくなる。送る前に残りの上限を見る処理は無く、「移行」の節の所有者の確かめだけに頼っている
6. ゲート設定ファイルの変更と新しいライブラリ
   - Issue の記載: 書かれていない
   - 決めたこと: `frontend/.oxlintrc.json` に feature `admin` と `notice` の組を足す(所有者への提案に書いてある)。`backend/sqlc.yaml` に V8 を足す(提案に書かれていない。D1-1-5)。`service/sqs` を足す
   - 他にありえた選択肢: 管理の画面とお知らせの画面を、今ある feature `user` に入れる
   - 外れていた場合: どちらのファイルも CODEOWNERS が守るので、所有者が承認するまで PR はマージされない
7. 登録の画面のチェックを、2回目の PR に分ける
   - Issue の記載: 「新規登録の最初の画面に…チェックを、チェックを入れた状態で置く」。出荷の回数は書かれていない
   - 決めたこと: 1回目の PR は記録の欄 `adminMailOptOut` を読むだけにし、2回目の PR で、画面のチェックと欄の書き込みを足す。2回目の PR は、人間が1回目を本番にデプロイしたあとに出す
   - 他にありえた選択肢: 1回の PR で読み書きを同時に入れる
   - 外れていた場合: 1回目のデプロイから2回目のデプロイまでのあいだは、要件9の受入基準1の登録の画面のチェックが無い。1つの spec が2つの PR に分かれるので、tasks でどのタスクがどちらの PR かを分けて書くことになる
8. ログイン無しで読める経路 `/api/public` を足す
   - Issue の記載: 「送り先が全ユーザーのお知らせに限り、ログインしていない人にも見える」
   - 決めたこと: `isPublic` に `/api/public` を足し、`GET /api/public/notices` が、ランディングページとログインの画面を開くたびにデータベースを読む。回数の上限は付けない
   - 他にありえた選択肢: `/api/auth` の下に置く。答えをアプリの中で短い時間だけ持つ
   - 外れていた場合: `/api/public` の下に、あとで足す経路は、どれもログイン無しで通る。ログインしていない人の要求がデータベースの問い合わせを増やす
9. 送る画面の書きかけを、`createStore` で作る置き場に持つ
   - Issue の記載: 書かれていない(要件2の受入基準1と要件3の受入基準1が、確認する画面から戻ったときに選んだものを残すと決めた)
   - 決めたこと: `features/admin/stores/announcementDraftStore.ts` に書きかけを置く。steering の「フォーム状態はコンポーネントローカル」とは違う持ち方である
   - 他にありえた選択肢: 送る画面と確認する画面を1つの経路にし、状態を部品の中に持つ
   - 外れていた場合: 画面を読み込み直すと書きかけが消える。design は、そのとき確認する画面から送る画面に移ると書いている
10. テストのメールは、configuration set もタグも付けずに送る
    - Issue の記載: 「自分宛てにテストで送れる」
    - 決めたこと: テストのメールの結果は受け取らず、送った記録にも残さない
    - 他にありえた選択肢: テストのメールにも configuration set を付け、結果を画面に出す
    - 外れていた場合: テストのメールでは、SES から SQS までの経路が動くことを確かめられない(D1-1-9)

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 高 | design.md データの形の表の1文目、処理の流れの決めごとの1つ目、部品 Service の `cancel` の `UPDATE`、部品 Dispatcher の送り始め | 「日時の列は、今の表と同じく `TIMESTAMP(6)` で、UTC の時刻を入れる」は、今の表と食い違う。今の表は、時差の無い `TIMESTAMP(6)` の列に、日本の時刻の見た目を書く(`backend/internal/auth/accesstoken.go` 25-28行、`backend/internal/users/provider.go` 18-21行、`backend/internal/resume/store.go` 628-631行)。接続の時間帯も Asia/Tokyo である(`backend/internal/platform/database/database.go` 20-21行、69行。本番は `terraform/modules/rds/main.tf` 18-21行)。この設計は、新しい表に UTC の時刻を入れると書きながら、`scheduled_at <= now()` と `cancelled_at = now()` を使う。時間帯が Asia/Tokyo の接続では、PostgreSQL は、時差の無い列の値を日本の時刻として `now()` と比べる。UTC の見た目で入れた予約の日時は、9時間早く過ぎたことになる。日本時間 10:00 の予約は、日本時間 1:00 に送り始める。送ったメールは取り消せない。`cancelled_at = now()` は日本の時刻の見た目で入るので、同じ表の中で UTC の列と日本の時刻の列が混ざる。画面に出す `users.created_at`(登録した日)は日本の時刻である。テストの方針には、予約の日時をまだ過ぎていない送信が送り始められないことの確かめが無いので、この食い違いは自動のテストで見つからない。今の問い合わせは、時刻を呼ぶ側が渡す決まりでもある(`backend/db/queries/auth.sql` 3行) | データの形の1文目を「日時の列は、今の表と同じく `TIMESTAMP(6)` で、日本の時刻の見た目を入れる」に直す。`scheduled_at` と比べる今の時刻と、`cancelled_at` `withdrawn_at` `started_at` `finished_at` `read_at` に入れる時刻を、今のコードと同じく、呼ぶ側が日本の時刻にして引数で渡すと書く(`now()` を使い続けるなら、接続の時間帯が Asia/Tokyo であることに頼ると書く)。API の `scheduledAt` を列に入れるときに日本の時刻に直すことと、読むときに時差を付け直すことを書く。テストの方針に、予約の日時の1分前には送り始めず、過ぎたら送り始めることの結合テストを足す |
| D1-1-2 | 高 | design.md 部品 Dispatcher の「いつ動くか」の2つ目と3つ目、「呼び出し方」の「1通ごと」、部品 Service の「状態の持ち方」、テストの方針の結合の3つ目 | ロックを持つタスクが、ロックの接続を失ったときの扱いが書かれていない。勧告ロックは接続に付くので、専用の接続が切れると、PostgreSQL はロックを放す。design は「取れたタスクは、止めるまでロックを持ち続ける」と書くので、接続を失ったタスクは、ロックを持っているつもりのまま、接続の束のほかの接続で `queued` の行を送り続ける。次の見回りで、別のタスクがロックを取り、同じ `queued` の行を送り始める。宛先の行を `queued` から `sending` にする更新が、今の状態を条件にするとは書かれていない(今の状態を条件にすると書いてあるのは、送信の行と、`pending` にする更新だけである)。そのため、2つのタスクが同じ行を取り、同じ宛先に同じメールを2通送りうる。要件7の受入基準7に反する。「ロックを持つタスクだけが `sending` にするので、ほかのタスクが送っている途中の行を変えることはない」も、この場面では成り立たない。テストの方針の「2つの `Dispatcher` を同時に動かしても…」は、ロックを失う場面を含まないので、通ってしまう | 3つを書く。1つ目: `Dispatcher` は、宛先の行を `sending` にする更新を、`WHERE id = $1 AND mail_status = 'queued'` を条件にし、変わった行が0件なら、その宛先に送らない。2つ目: `Dispatcher` は、1通を送る前に(または見回りごとに)、ロックの接続が生きていて、ロックを持っていることを、その接続で確かめる。確かめられなければ、送るのを止め、次の見回りでロックを取り直す。3つ目: テストの方針に、ロックの接続を切った `Dispatcher` と、ロックを取り直した別の `Dispatcher` を動かしても、宛先ごとに `Mailer` が1回だけ呼ばれることの結合テストを足す |
| D1-1-3 | 中 | design.md ファイルの構成の「変えるファイル」の `auth.sql` と `users.sql` の行、部品 受信の設定の「役割」と「呼び出し方」の4つ目 | 今の問い合わせについての文が、2か所で実ファイルと食い違う。1つ目: 「`backend/db/queries/users.sql`: 利用者の情報を読む問い合わせと更新の問い合わせに `admin_mail_opt_in` を足し」と書くが、`users.sql` にあるのは、退会の11の `DELETE` だけである。利用者を読む問い合わせは `auth.sql` の `GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider`(9行、35行、63行)で、書く問い合わせは `UpsertUser`(97-120行)だけである。2つ目: 「利用者を作る `INSERT`」と書くが、`UpsertUser` は `ON CONFLICT (id) DO UPDATE SET` を持ち、利用者の更新(`saveUser`。`emailverification.go` 455-456行。`users/update.go` 108行が `auth.SaveUser` で呼ぶ)にも使う。そのため、ユーザー設定の保存で受信の設定を変えるには、`DO UPDATE SET` にもこの列を入れる必要があるが、書かれていない。`UpsertUser` は列をすべて引数で渡すので、列の既定の値は効かない。利用者を作る箇所が値を入れ忘れると、Go の `bool` の初期値の偽が入り、受け取らない設定の利用者ができる。「役割」の「外部のアカウントで作る利用者…は、列の既定の値で受け取る設定になる」は、「呼び出し方」の「`createOIDCUser` は真を渡す」と合わない。3つの読む問い合わせの答えの型は、`GetUserRowsByEmailRow` に型を変えて使い回している(`emailverification.go` 411行、`login.go` 239行)ので、列は3つすべてに足さないとコンパイルできない | `auth.sql` の行を「利用者を読む3つの問い合わせ(`GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider`)と `UpsertUser` に `admin_mail_opt_in` を足す。`UpsertUser` は、`INSERT` の列と `DO UPDATE SET` の両方に足す」に直す。`users.sql` の行は、先頭の決まりの文の書き足しだけにする。「役割」の文を、「外部のアカウントで作る利用者は、`createOIDCUser` が真を渡す。今いる利用者は、列の既定の値で受け取る設定になる」に直す。利用者の行を作るテストの箇所(`backend/cmd/keirekipro/main_test.go` 1053行、1133行、`backend/internal/users/provider_integration_test.go` 58行)も、値を入れるように直すと書く |
| D1-1-4 | 中 | design.md ファイルの構成の `openapi.yaml` の行、部品 受信の設定の「呼び出し方」の3つ目、移行の3つ目 | 「`RegisterRequest` に任意の `adminMailOptIn` を足す」と3か所に書くが、`backend/api/openapi.yaml` に `RegisterRequest` の名前の型は無い。`/api/auth/register` の要求の型は `UserRegistrationRequest` である(220行) | 3か所の `RegisterRequest` を `UserRegistrationRequest` に直す |
| D1-1-5 | 中 | design.md プロジェクトの決まりの「品質チェックの設定」の項目、所有者への提案、ファイルの構成の `backend/sqlc.yaml` の行 | 「backend の品質チェックの設定と `.github/` は変えない」と書くが、ファイルの構成は `backend/sqlc.yaml` に V8 を足すと書く。`sqlc.yaml` は、backend の品質チェックとコード生成の設定のゲート設定ファイルで(`backend/CLAUDE.md` 73行)、CODEOWNERS が守る(`.github/CODEOWNERS` 81行)。ゲート設定ファイルの変更は、理由を添えて所有者に提案する決まりである(ルートの `CLAUDE.md` の「自律動作の境界」)。所有者は、design の承認のときに、この変更を見ないまま承認することになる | 「品質チェックの設定」の項目を、「`frontend/.oxlintrc.json` と `backend/sqlc.yaml` を変える必要がある」に直す。所有者への提案に、`sqlc.yaml` の `schema` の並びに `db/migrations/V8__create_announcement_tables.sql` を1行足すことと、理由(sqlc は、並べたマイグレーションだけから表の形を読むので、足さないと新しい表の問い合わせのコードを作れない)を足す |
| D1-1-6 | 中 | design.md ファイルの構成の「変えるファイル」、部品 新規登録のチェックとユーザー設定の切り替え | 変えることになるファイルが、ファイルの構成に載っていない。1つ目: `AdminMailOptInSwitch` を「2段階認証の切り替えの下に置く」と書くが、2段階認証の切り替えは `frontend/src/features/user/components/SettingUserForm.tsx`(124-131行)にあり、このファイルが載っていない。2つ目: `SettingUserContainer` は、今の値を `useUserAuthStore` の利用者から読む(38行、99行)。利用者の型 `frontend/src/types/user.ts`(4-12行)と、答えを利用者に詰め替える `frontend/src/utils/userUtils.ts`(23行)に `adminMailOptIn` を足さないと、今の受信の設定を画面に出せず、「変わったときだけ送る」も判定できない。3つ目: sqlc が作る `backend/internal/platform/database/sqlcgen/` と、oapi-codegen が作る `backend/internal/httpapi/gen/` が載っていない(frontend の生成したファイルは載っている)。`make check` の `generate-check` は、作り直したコードが食い違うと失敗する | 「変えるファイル」に、`frontend/src/features/user/components/SettingUserForm.tsx`、`frontend/src/types/user.ts`、`frontend/src/utils/userUtils.ts`、`backend/internal/platform/database/sqlcgen/`(sqlc が作る。手で書かない)、`backend/internal/httpapi/gen/`(oapi-codegen が作る。手で書かない)を足す |
| D1-1-7 | 中 | design.md 部品 Catalog の「呼び出し方」の4つ目、テストの方針の結合の6つ目 | requirements の審査の記録(requirements-response.md の R1-3-3)は、「design で書く: 確かめ方に、選択肢から選ぶ値を持つテストのための条件も入れること」と残している。design のテストの方針と Catalog の欄は、「値を持たない条件、日付の値を持つ条件」だけを足すと書き、選択肢の値を持つ条件が無い。既定の条件 `resume_count` は選択肢の値を持つが、テストの方針には、`resume_count` の `has` と `none` で送り先が絞られることの確かめも無い。そのため、要件3の受入基準3と、要件12の受入基準3の「値は、日付か、決まった選択肢から選ぶ項目である」の選択肢の側を確かめるテストが、どこにも決まっていない | Catalog の「呼び出し方」とテストの方針の結合の6つ目に、選択肢の値を持つテストのための条件を足す。あわせて、テストの方針の結合に、既定の `resume_count` の `has` と `none` で、人数と送り始めの宛先の行が絞られることと、選択肢に無い値を 400 で断ることを足す |
| D1-1-8 | 中 | design.md テストの方針の結合テスト、部品 EventConsumer、部品 Dispatcher、部品 Notice | 結合テストを動かすのに要るものが、2つ決まっていない。1つ目: テストの方針は「その後の `Delivery` のイベントで `delivered` になること」を確かめると書くが、テストの道具として挙げているのは、Postgres と偽の `Mailer` だけである。`EventConsumer` は SQS のクライアントで読み、dev と test ではキューの名前が空で動かない。テストでイベントをどう入れるか(SQS のクライアントを差し替えられる形にするのか、メッセージの本文を当てはめる関数を分けて直接呼ぶのか)が書かれていない。要件4の受入基準3の `Bounce` から `mail_suppressions` に入るまでの確かめも同じである。2つ目: 時刻に頼る動き(予約の日時を過ぎた送信を送り始める、今より前の予約を断る、表示を終える日を過ぎたお知らせを出さない、送り始めるときに表示を終える日を過ぎていたらお知らせを出さない)を、テストでどう作るかが書かれていない。design の SQL は `now()` を直接使うので、テストは時刻を動かせない。今の `Service` は、今の時刻を返す関数を組み立てのときに受け取る(`s.deps.Now()`。`backend/internal/auth/accesstoken.go` 27行) | 部品 EventConsumer に、メッセージの本文を受け取って宛先の行に当てはめる関数を、SQS を読む繰り返しと分けて置くと書き、テストの方針に、その関数に `Delivery` `Bounce` `Reject` の本文を渡して確かめると書く。`Service` と `Dispatcher` は、今の時刻を返す関数を組み立てのときに受け取り、SQL には時刻を引数で渡すと書く(D1-1-1 の直しと合わせる)。テストの方針に、時刻を決めた関数で、時刻に頼る4つの動きを確かめると書く |
| D1-1-9 | 中 | design.md プロジェクトの決まりの「使う外部の機能がこのリポジトリで使えるか」、部品 EventConsumer の「失敗したとき」の1つ目、部品 TestMail、移行の「確かめる点」 | SES から EventBridge と SQS を経て宛先の行に結果が入るまでの経路は、本番でしか動かない。開発環境と CI では結果を受け取らず、テストのメールは configuration set もタグも付けない。「確かめる点」は、SES の送る上限と試用の制限だけを挙げる。そのため、この経路がはじめて動くのは、管理者が本物の送信を送ったときである。イベントの形の読み方(`detail.eventType`、`detail.mail.tags.kp_recipient_id[0]`)や規則の `event_pattern` が実物と違っていると、宛先はすべて「結果待ち」のまま残る。`EventConsumer` は、読めないメッセージとタグの無いメッセージを WARN のログを出して消すので、あとから結果を当てはめ直すこともできない。今の用途はサービス終了の知らせで、全員に送るのは1回きりである | 移行の「確かめる点」に、手順を足す。たとえば「1回目のデプロイと `terraform apply` のあと、所有者は、送り先を『選んだ利用者』にして自分だけを選び、本物の送信を1件送る。送った記録の中身の画面で、自分の宛先が『届いた』になることを確かめてから、全員に送る」。あわせて、`EventConsumer` が読めないメッセージを消さずに、送り直しの尽きたメッセージを置くキューに移るのを待つ形にするかを決めて書く(消す形のままにするなら、消す理由を書く) |
| D1-1-10 | 低 | design.md 部品 PublicNoticeList の「役割」、部品 NoticeBell の「役割」 | 「取れなかったときは、何も出さない」「取れなかったときは、鈴だけを出す」は、今の共通の誤りの扱いと合わない。orval が作る関数は、`protectedFetch` か `publicFetch` で送り、どちらも失敗のたびに `handleApiError` を通る(`frontend/src/lib/apiClient.ts` 197-200行、234-254行)。`handleApiError` は、500 で知らせの帯を出し、答えが返らないときはサーバーのエラーの画面に、502〜504 ではメンテナンスの画面に移る(`frontend/src/lib/apiErrorHandler.ts` 33-37行、65-74行)。そのため、お知らせの要求だけが 500 を返したときも、ランディングページとログインが要るすべての画面に、エラーの帯が出る | 2つの文を、「取れなかったときは、お知らせの欄(鈴の数)を出さない。エラーの知らせと画面の移動は、今の共通の誤りの扱いのとおりにする」に直す。エラーの帯も出したくないなら、共通の誤りの扱いを通さない送り方を足すことと、変えるファイル(`frontend/orval.config.ts` か `frontend/src/lib/apiClient.ts`)を書く |
| D1-1-11 | 低 | design.md ファイルの構成の「変えるファイル」 | この設計のあとに誤りになる文を直すことが、書かれていない。`backend/api/openapi.yaml` 82-84行の説明は、backend が `/api/admin/**` を受け付けないと書いている。`.kiro/steering/product.md` 55行は「管理画面は存在しない」と書いている。`.kiro/steering/tech.md` 5-6行、`.kiro/steering/structure.md` 5行、`backend/CLAUDE.md` のパッケージの表は、機能のパッケージを `auth` `resume` `users` の3つと書いている | 「変えるファイル」の `openapi.yaml` の行に、82-84行の説明を直すことを足す。steering と `backend/CLAUDE.md` の文は、出荷のあとに `/kiro-steering` で直すか、この spec のタスクで直すかを書く |
| D1-1-12 | 低 | design.md 部品 Notice の `GET /api/public/notices`、部品 PublicNoticeList、部品 Dispatcher の「失敗したとき」の2つ目 | 書かれていない細かい点が2つある。1つ目: requirements の審査の記録(R1-1-7)は、ログインしていない人のお知らせの出し方を design で書くと残している。題名、送った日、本文の始めの100文字と「続きを読む」は書かれているが、お知らせが2つ以上あるときの並びの順が書かれていない(`GET /api/notices` には `started_at` の新しい順と書いてある)。2つ目: 「1日の上限」で1時間待つあいだに、60秒ごとの送り始めの処理を続けるかが書かれていない。待つあいだ送り始めの処理も止めると、その時間に予約の日時を過ぎたお知らせだけの送信が、要件7の受入基準3の5分以内に送り始められない | `GET /api/public/notices` に「`started_at` の新しい順に返す」と足す。「1日の上限」の文に、「待つあいだも、60秒ごとの送り始めの処理は続ける」と足す |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階(requirements)への指摘は無い。

- 往復: 1回目 / 高2 中7 低3

## サイクル1 往復2(2026-12-16)

### 審査の範囲

範囲: 差分

- design.md データの形の表の1文目、処理の流れの決めごとの1つ目、部品 Service の `cancel`、部品 Dispatcher の「今の時刻」と「送り始め」: D1-1-1 と D1-1-8 の直しで、日時の入れ方と今の時刻の渡し方が変わった。`now()` と `UTC` で design.md を検索し、古い書き方が残っていないことを確かめた(残りは412行の「`now()` を使わない」だけ)。日時の列に書くほかの部品(EventConsumer、Notice、Template)も、この直しの影響を受けるので読んだ
- design.md 部品 Dispatcher の「いつ動くか」「1通ごと」「失敗したとき」、テストの方針の結合テスト: D1-1-2 の直しで、ロックを取った接続だけで更新する形になった。接続が切れる場面ごとに、同じ宛先に2通送る道が残っていないかを、「失敗したとき」の各行と突き合わせた
- design.md ファイルの構成の `auth.sql` `users.sql` の行と足した行、部品 受信の設定: D1-1-3、D1-1-4、D1-1-6 の直し。`UpsertUser` と `UpsertUserParams` で backend を検索し、利用者の行を書く箇所と読む箇所がすべて「変えるファイル」に載っているかを確かめた
- design.md プロジェクトの決まりの「品質チェックの設定」と「所有者への提案: sqlc の設定」: D1-1-5 の直し。ファイルの構成に、ほかのゲート設定ファイルが無いことを読み直した
- design.md 部品 Catalog とテストの方針の結合テスト: D1-1-7 の直し。requirements-response.md の R1-3-3(design で書くと残した、選択肢の値を持つテストのための条件)が、そのとおりに書かれたことを確かめた
- design.md 部品 EventConsumer、部品 terraform の SQS とアラーム、失敗したときの扱い、安全、移行の「確かめる点」: D1-1-8 と D1-1-9 の直しで、読めないメッセージを消さない形に変わった。送り直しの尽きたメッセージを置くキューとアラームを書いたほかの節と合うかを確かめた
- design.md 部品 NoticeBell、PublicNoticeList、新規登録のチェックとユーザー設定の切り替え: D1-1-10 と D1-1-6 の直しと、書き方の点検の直し
- design.md の「2回目の出荷」を「2回目の PR」に、「比べる E2E のテスト」を「入れ替えの前とあとを比べる E2E のテスト」に直した箇所: 「出荷」と「比べる E2E」で design.md を検索し、古い言い方が残っていないことを確かめた
- 上のほかの差分の行(概要、全体の構成、部品 Catalog の「役割」、Audience、Mailer、Dispatcher の「権限」)は、主語を足した書き換えで、意味が変わっていない。影響を受ける箇所は無い

### 実ファイルで確かめた文

- design.md データの形「日時の列は、今の表と同じく `TIMESTAMP(6)` で、日本の時刻の見た目を入れる。今の時刻は、今のコードと同じく、呼ぶ側が日本の時刻にして引数で渡す」: backend/internal/auth/accesstoken.go 21-28行(`japanZone` と `dbNow`)、backend/internal/platform/database/database.go 20-21行、69行、backend/db/queries/auth.sql 3行 / 合っていた
- design.md 部品 Dispatcher「接続の束から1つの接続を借りて持ち続け」: backend/internal/platform/database/database.go 17-18行、68行(接続の最大は10。ロックを持つタスクは、そのうち1つを持ち続ける) / 合っていた
- design.md ファイルの構成と部品 受信の設定「利用者を読む3つの問い合わせ(`GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider`)と、利用者を作るか書き換える `UpsertUser`。`UpsertUser` は列をすべて引数で受け取る」: backend/db/queries/auth.sql 9行、35行、63行、97-120行 / 合っていた
- design.md 部品 受信の設定「`createVerifiedUser` は記録から決めた値を、`createOIDCUser` は真を渡し、利用者を書き換える箇所(`saveUser`)は今の値をそのまま渡す」: backend/internal/auth/emailverification.go 317-339行、399-452行(`loadStoredUserOr` が読んだ行を `UpsertUserParams` に写す)、455-456行、backend/internal/auth/oidccallback.go 576行、backend/internal/auth/exported.go 46行 / 合っていた。読んだ値を写す箇所も、利用者を作る箇所も、「変えるファイル」に載っている `emailverification.go` と `oidccallback.go` の中にある
- design.md ファイルの構成「`backend/cmd/keirekipro/main_test.go` と `backend/internal/users/provider_integration_test.go`: テストで利用者の行を作る `UpsertUser` の呼び出し」: backend/cmd/keirekipro/main_test.go 1053行、1133行、backend/internal/users/provider_integration_test.go 58行 / 合っていた。`backend/internal/auth/exported_integration_test.go` 86行と100行も `UpsertUserParams` を作るが、欄の名前を付けた書き方なので、直さなくてもコンパイルでき、テストの結果も変わらない
- design.md ファイルの構成、部品 受信の設定、移行「`UserRegistrationRequest` に `adminMailOptIn` を足す」: backend/api/openapi.yaml 220行、1757行 / 合っていた
- design.md 所有者への提案「`backend/sqlc.yaml` はゲート設定ファイルである。`schema` の並びの最後に1行足す。sqlc は `schema` に並べたファイルだけから表の形を読む」: backend/sqlc.yaml 3-16行、backend/CLAUDE.md の「完了前コマンド」、.github/CODEOWNERS 81行 / 合っていた
- design.md ファイルの構成「`SettingUserForm.tsx`: 2段階認証の切り替えの下に置く。`SettingUserContainer.tsx`: 今の受信の設定を利用者の情報から読み、変わったときだけ送る」: frontend/src/features/user/components/SettingUserForm.tsx 124-131行、frontend/src/features/user/components/SettingUserContainer.tsx 38行、99行 / 合っていた
- design.md ファイルの構成「`frontend/src/types/user.ts` と `frontend/src/utils/userUtils.ts`: 利用者の型と、利用者の情報の答えを型に詰め替える処理」: frontend/src/types/user.ts 4-17行、frontend/src/utils/userUtils.ts 18-29行 / 合っていた
- design.md 部品 NoticeBell と PublicNoticeList「エラーの知らせと画面の移動は、今の共通の誤りの扱い(`handleApiError`)のとおりにする」: frontend/src/lib/apiClient.ts 198行、216行、234行、253行、frontend/src/lib/apiErrorHandler.ts 27行 / 合っていた
- design.md 部品 PublicNoticeList「`LandingPage.tsx` は見出しの下に、`Login.tsx` はログインの欄の上に置く」: frontend/src/pages/LandingPage.tsx、frontend/src/pages/Login.tsx(どちらもある) / 合っていた

### 受入基準ごとの確かめ方

差分で影響を受ける受入基準だけを書く。「結合」「単体」「画面の単体」「E2E」の意味と動かす場所は、往復1の表と同じである。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.7 | 単体と結合 | コンテナと CI | 時刻を決めた関数(表示を終える日を過ぎた時刻) | 部品 Dispatcher の「今の時刻」、テストの方針の結合の1つ目 |
| 3.3 | 結合 | コンテナと CI | 職務経歴書を持つ利用者と持たない利用者 | テストの方針の結合の4つ目 |
| 3.4 | 結合 | コンテナと CI | 予約のあとに足した利用者、予約の日時を過ぎた時刻を返す関数 | 部品 Dispatcher の「今の時刻」と「送り始め」、テストの方針の結合の1つ目 |
| 4.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | `EventConsumer.Apply` に渡す `Bounce` の本文。本番では自分宛ての本物の送信 | 部品 EventConsumer の「呼び出し方」の5つ目、テストの方針の結合の3つ目、移行の「確かめる点」 |
| 7.2 | 単体と結合 | コンテナと CI | 時刻を決めた関数 | 部品 Dispatcher の「今の時刻」、テストの方針の結合の1つ目 |
| 7.3 | 結合 | コンテナと CI | 時刻を決めた関数(予約の日時の1分前と、過ぎた時刻と、表示を終える日を過ぎた時刻) | テストの方針の結合の1つ目 |
| 7.7 | 結合 | コンテナと CI | 2つの `Dispatcher`、`pg_terminate_backend` でロックの接続を切ること、`Apply` に渡す `Delivery` の本文 | 部品 Dispatcher の「いつ動くか」の3つ目、テストの方針の結合の2つ目と6つ目と7つ目 |
| 9.1 | 結合と画面の単体 | コンテナと CI | Redis の登録の途中の記録(testcontainers-go の Redis) | 部品 受信の設定の「呼び出し方」、ファイルの構成の `auth.sql` の行 |
| 10.1 | E2E と画面の単体 | コンテナと CI | 読んでいない数の答え、失敗の答え | 部品 NoticeBell、テストの方針の E2E の4つ目 |
| 10.5 | 結合 | コンテナと CI | 取り下げた行、時刻を決めた関数(表示を終える日を過ぎた時刻) | テストの方針の結合の1つ目と9つ目 |
| 10.7 | 結合と E2E | コンテナと CI | 「全員」宛てと「全員」でないお知らせの行 | 部品 PublicNoticeList、テストの方針の結合の9つ目、E2E の5つ目 |
| 11.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | 状態ごとの宛先の行、`Apply` に渡す本文。本番では自分宛ての本物の送信 | 部品 EventConsumer の「呼び出し方」の5つ目、移行の「確かめる点」 |
| 12.3 | 結合 | コンテナと CI | 値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件を足した `Catalog` | 部品 Catalog の「呼び出し方」の4つ目、テストの方針の結合の10個目 |

### 申告

往復1の申告のうち、この往復の直しで中身が変わったものだけを書く。

**1. 読めない SES の結果のメッセージを消さずに残す** — design.md 部品 EventConsumer の「失敗したとき」の1つ目

- Issue の記載: なし
- 決めたこと: JSON として読めないメッセージ、タグの無いメッセージ、知らない `eventType` のメッセージを消さない。5回受け取ったあと、送り直しの尽きたメッセージを置くキューに移り、14日間残り、アラームが知らせる
- 他にありえた選択肢: WARN のログを出して消す(往復1の形)
- 外れていた場合: 読み方が実物と違っていたとき、メッセージは残るが、宛先の行に当てはめ直すには、人間が AWS の画面で、残ったメッセージをもとのキューに戻す操作をすることになる(D1-2-2)

**2. 送る処理の更新を、ロックを取った1つの接続だけで行う** — design.md 部品 Dispatcher の「いつ動くか」の2つ目と3つ目

- Issue の記載: なし
- 決めたこと: ロックを持つタスクは、接続の束の10の接続のうち1つを、止めるまで持ち続ける。送信の行と宛先の行の更新は、すべてその接続で行う
- 他にありえた選択肢: 1通ごとに、ロックを持っていることを別の問い合わせで確かめる
- 外れていた場合: 1つの接続は同時に1つの問い合わせしか流せない。メールを送る繰り返しと、60秒ごとの送り始めの処理を、別々の goroutine で動かすと、接続の取り合いで更新が失敗する。1つの繰り返しの中で順に行う作りになる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 低 | design.md 部品 Dispatcher の「今の時刻」、部品 EventConsumer | 「`Dispatcher` と `Service` は、組み立てのときに今の時刻を返す関数を受け取り…SQL の中で `now()` を使わない」と書くが、`EventConsumer` が今の時刻をどこから受け取るかが書かれていない。`EventConsumer` も、宛先の行の `updated_at` と `mail_suppressions.created_at` に日時を書く。データの形の「今の時刻は…呼ぶ側が日本の時刻にして引数で渡す」は全体の決まりとして読めるので、作るものは変わらない | 「今の時刻」の文の主語を「`Dispatcher` と `Service` と `EventConsumer`」にする |
| D1-2-2 | 低 | design.md 部品 EventConsumer の「失敗したとき」の1つ目、移行の「確かめる点」の2つ目 | 「読み方を直してから当てはめ直せるようにする」と書くが、当てはめ直す手順が書かれていない。アプリの権限は結果を受けるキューだけなので(部品 EventConsumer の「権限」)、アプリは、送り直しの尽きたメッセージを置くキューを読めない。当てはめ直すには、人間が AWS の画面で、残ったメッセージをもとのキューに戻すことになる。コードは変わらない | 移行の「確かめる点」の2つ目に、「読み方を直した版をデプロイしたあと、所有者が AWS マネジメントコンソールで、残ったメッセージをもとのキューに戻す」と足す |

往復1の指摘 D1-1-1 から D1-1-10 は、design-response.md に書かれたとおりに本文に入っていた。D1-1-2 は、直し方の案の2つ目(1通ごとにロックを確かめる)の代わりに、更新をすべてロックを取った接続で行う形で直してある。接続が切れる場面(`sending` にする前、SES を呼んでいる途中、「速さの上限」で待っている途中、行を `queued` に戻す前)ごとに確かめ、どの場面でも同じ宛先に2通送る道は無かった。

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階(requirements)への指摘は無い。

- 往復: 2回で収束 / 未解決: 0件

## サイクル2 往復1(2026-12-17)

### 審査の範囲

範囲: 全体

起動の文には前回からの差分があったが、審査の途中で会話が要約され、差分の全文が会話に残らなかった。そのため、決まりのとおり範囲を全体にし、design.md と requirements.md と前回の記録をファイルから読み直して、design.md の全体を審査した。画面案の画像17枚(`screens/`)は、要約の前にすべて見て、本文と突き合わせた。

### 実ファイルで確かめた文

- design.md 使う既存の仕組み「`RequireLogin` は、ログインしていない要求を 401 で、`/api/admin` の下で役割 ADMIN の無い要求を 403 で断る。`authctx.UserID` で ID を取り出す」: backend/internal/auth/middleware.go 56-79行 / 合っていた
- design.md 部品 Notice と httpapi「`isPublic` に `/api/public` を足す」: backend/internal/auth/middleware.go 83-90行(今は `/api/auth` `/actuator` `/swagger-ui` `/v3/api-docs` などだけを通す。`under` で足せる) / 合っていた
- design.md 部品 httpapi「既定の上限は 64KB。`bodylimit.go` の一覧に足す」: backend/internal/httpapi/bodylimit.go 14-38行 / 合っていた
- design.md 部品 Template「`/api/admin/announcement-templates/options` と `/{id}` を並べて置く」: backend/internal/httpapi/server.go 60-72行(経路は `http.NewServeMux` に登録する。決まった文字の経路が `{id}` の経路より先に選ばれる) / 合っていた
- design.md 部品 起動と設定「今の待ち時間の90秒」: backend/cmd/keirekipro/main.go 50行、256行 / 合っていた
- design.md 使う既存の仕組みと部品 起動と設定「`FrontendBaseURL` と `SESFromAddress`。本番の値は `defaultApp` で決める」: backend/internal/platform/config/config.go 43行、46行、220-236行 / 合っていた
- design.md 部品 Renderer「`{FrontendBaseURL}/user` はユーザー設定の画面」: frontend/src/config/paths.ts 26行 / 合っていた
- design.md 使う技術「`service/ses`(v1.44.0)。`service/sqs` は新しく足す」: backend/go.mod 21行(`service/sqs` は無い) / 合っていた
- design.md 所有者への提案「`backend/sqlc.yaml` の `schema` の並びの最後に V8 を足す」とプロジェクトの決まり「マイグレーション `V8`」: backend/sqlc.yaml 10-16行、backend/db/migrations/(V1〜V7 がある) / 合っていた
- design.md 部品 Dispatcher「表の形の履歴が使う鍵は 4450700001」: backend/internal/platform/migrate/migrate.go 60行 / 合っていた
- design.md データの形「日時の列は日本の時刻の見た目を入れる」: backend/internal/platform/database/database.go 21行(`TimeZone = "Asia/Tokyo"`) / 合っていた
- design.md ファイルの構成「`auth.sql` の利用者を読む3つの問い合わせと `UpsertUser`。`users.sql` は退会の11の問い合わせ」: backend/db/queries/auth.sql 9行、35行、63行、97-112行、backend/db/queries/users.sql 7-49行 / 合っていた
- design.md 部品 受信の設定「登録の途中の記録 `registrationRequest`(Redis の `registration-request:<メールアドレス>`)、`createVerifiedUser`、`createOIDCUser`」: backend/internal/auth/registration.go 16-31行、backend/internal/auth/emailverification.go 317行、backend/internal/auth/oidccallback.go 559行 / 合っていた
- design.md ファイルの構成と部品 受信の設定「`UserRegistrationRequest` `UpdateUserInfoRequest` `UserInfoResponse`」: backend/api/openapi.yaml 220行、1757行、1859行、1872行 / 合っていた
- design.md 部品 terraform「今の configuration set は `aws_ses_configuration_set.main`。AWS provider は `~> 6.41`」: terraform/modules/ses/main.tf 2行、terraform/modules/ses/versions.tf 7行 / 合っていた
- design.md 所有者への提案「今の lint は、auth、contact、resume、user の4つの組で、ほかの feature の名前を並べて禁じている」: frontend/.oxlintrc.json 155-245行 / 合っていた
- design.md frontend の管理の画面「色と文字は `frontend/src/config/theme.ts` のとおり。必須の欄は `required` を付け、今の画面と同じ赤い『*』を出す」: frontend/src/config/theme.ts 61-80行(`MuiFormLabel` と `MuiFormControlLabel` の `asterisk` の色)、frontend/src/features/auth/components/UserRegisterForm.tsx 47行 / 合っていた
- design.md frontend の管理の画面「見出しは `Headline`、入力欄は `@/components/ui` の `TextField`」: frontend/src/components/ui/Headline.tsx 10行、frontend/src/components/ui/TextField.tsx 13-15行(MUI の `TextField` をそのまま包む) / 合っていた
- design.md 部品 送る画面「バックアップの画面と同じく灰色で『選択してください』を出す」: frontend/src/features/resume/components/backup/BackupSection.tsx 46-57行 / 合っていた
- design.md 部品 MainMenu と AdminGuard「項目の最後に『管理』を足す。`roles`、`NotFound` の `variant="content"`、`ProtectedLayout` の下の経路」: frontend/src/components/ui/MainMenu.tsx 12-17行(ホーム、職務経歴書作成、バックアップ、お問い合わせ)、frontend/src/types/user.ts 12行、frontend/src/components/errors/NotFound.tsx 10-14行、frontend/src/routes/AppRouter.tsx 62-73行 / 合っていた
- design.md 部品 NoticeBell「上部の帯の題名と `ThemeSwitch` の間」: frontend/src/components/layouts/ProtectedLayout.tsx 56-72行 / 合っていた
- design.md 部品 NoticeBell、PublicNoticeList、失敗したときの扱い「今の共通の誤りの扱い(`handleApiError`)。400 の文を置き場に入れる。403 はログアウトしてトップに移る」: frontend/src/lib/apiErrorHandler.ts 27-75行、frontend/src/lib/apiClient.ts 198行、216行、234行、253行 / 合っていた
- design.md 部品 PublicNoticeList「`LandingPage.tsx` は最初の見出しとボタンの下、`Login.tsx` はログインの欄の上」: frontend/src/pages/LandingPage.tsx 178-263行(見出しと2つのボタン)、frontend/src/pages/Login.tsx 12-15行(題名と `LoginContainer`) / 合っていた
- design.md 部品 新規登録のチェック「プライバシーポリシーのチェックの下。登録のボタンを押せるかどうかに関わらない」: frontend/src/features/auth/components/UserRegisterForm.tsx 79-95行、107行 / 合っていた
- design.md 部品 ユーザー設定の切り替え「2段階認証の切り替えの下」: frontend/src/features/user/components/SettingUserForm.tsx 124-133行 / 合っていた
- design.md 部品 送る画面「今の `useDebounce`」: frontend/src/hooks/useDebounce.ts 13行、52行(ファイルの名前は合う。関数は `useDebouncedCallback` と `useDebouncedValue`) / 合っていた
- design.md 性能「今の TanStack Query の既定の `staleTime` の1分」: frontend/src/lib/queryConfig.ts 10行 / 合っていた
- design.md 部品 入れ替えの前とあとを比べる E2E のテスト「`fixtures.ts` `operations.ts` `baseline/requests.json`、`smoke.spec.ts`、`email-verification.spec.ts`」: frontend/e2e/ の下のファイル(この5つと `regression/regression.spec.ts` がある) / 合っていた

食い違っていた文は無い。

### 受入基準ごとの確かめ方

「結合」は backend の結合テスト(testcontainers-go の Postgres、偽の `Mailer`、時刻を決めた関数、`EventConsumer.Apply`)、「単体」は backend の単体テストで、動かす場所は `run-check.sh backend` のコンテナと CI である。「画面の単体」は Vitest、「E2E」は Playwright と `page.route` の答えで、動かす場所は `run-check.sh frontend` のコンテナと CI である。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | E2E | コンテナと CI | 管理者と管理者でない利用者の答え | 部品 MainMenu、テストの方針の E2E の3つ目 |
| 1.2 | E2E | コンテナと CI | 同上 | 部品 AdminGuard、テストの方針の E2E の3つ目 |
| 1.3 | 結合 | コンテナと CI | 役割 ADMIN の無い利用者 | テストの方針の結合の9つ目 |
| 1.4 | 結合 | コンテナと CI | 管理者2人 | 部品 Service、Template、History |
| 2.1 | E2E | コンテナと CI | 一覧の API の答え | 部品 送る画面の「状態の持ち方」の2つ目、テストの方針の E2E の1つ目 |
| 2.2 | 結合と画面の単体 | コンテナと CI | 用途を足した `Catalog` | 部品 Catalog、送る画面の「役割」 |
| 2.3 | 単体と E2E | コンテナと CI | なし | 部品 Service の `validate.go` |
| 2.4 | 画面の単体 | コンテナと CI | なし | 部品 送る画面の「状態の持ち方」の3つ目、テストの方針の単体の5つ目(「メールの内容をコピー」は要件に無い動きである。D2-1-7) |
| 2.5 | 単体 | コンテナと CI | なし | テストの方針の単体の2つ目 |
| 2.6 | 単体 | コンテナと CI | 偽の SES の呼び出し先 | 部品 Mailer |
| 2.7 | 単体と結合 | コンテナと CI | 時刻を決めた関数 | 部品 Service の `validate.go`、テストの方針の結合の1つ目 |
| 2.8 | 結合 | コンテナと CI | なし | テストの方針の結合の5つ目 |
| 3.1 | E2E | コンテナと CI | 一覧の API の答え | テストの方針の E2E の1つ目 |
| 3.2 | 結合と画面の単体 | コンテナと CI | 利用者の行、探した結果の答え | backend は部品 Audience の利用者を探す処理。画面で探した結果に登録した日を出す箇所は無い(D2-1-4) |
| 3.3 | 結合 | コンテナと CI | 職務経歴書を持つ利用者と持たない利用者 | テストの方針の結合の4つ目 |
| 3.4 | 結合 | コンテナと CI | 予約のあとに足した利用者、時刻を決めた関数 | 部品 Dispatcher の「送り始め」 |
| 3.5 | 結合 | コンテナと CI | 予約のあとに消した利用者 | 部品 Dispatcher の「送り始め」と「1通ごと」 |
| 3.6 | 結合 | コンテナと CI | 送ったあとに足した利用者 | 部品 Notice |
| 4.1 | 結合 | コンテナと CI | 確認を済ませたメールアドレスの無い利用者 | テストの方針の結合の5つ目 |
| 4.2 | 結合 | コンテナと CI | 受信を止めた利用者 | テストの方針の結合の5つ目 |
| 4.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | `Apply` に渡す `Bounce` の本文。本番では自分宛ての本物の送信 | テストの方針の結合の3つ目、移行の「確かめる点」 |
| 4.4 | 結合 | コンテナと CI | 4つの理由に当たる利用者 | テストの方針の結合の5つ目 |
| 4.5 | 結合と画面の単体 | コンテナと CI | メールを送れない利用者、人数の答え | 部品 Audience、Notice、送る画面の「呼び出し方」の2つ目 |
| 5.1 | 画面の単体 | コンテナと CI | 一覧の API の答え | 部品 送る画面の「欄の出し方」の6つ目、テンプレートの画面 |
| 5.2 | 単体と結合 | コンテナと CI | なし | テストの方針の単体の1つ目 |
| 5.3 | 単体 | コンテナと CI | なし | テストの方針の単体の1つ目 |
| 5.4 | 単体と画面の単体 | コンテナと CI | 400 の答え | テストの方針の単体の1つ目、部品 送る画面の「呼び出し方」の3つ目 |
| 5.5 | 結合 | コンテナと CI | 「全員」宛てのお知らせの行 | テストの方針の結合の9つ目 |
| 6.1 | E2E | コンテナと CI | 一覧と人数の API の答え | テストの方針の E2E の1つ目 |
| 6.2 | 結合と E2E | コンテナと CI | 送らない理由ごとの利用者 | 部品 Preview、確認する画面の「役割」 |
| 6.3 | 結合 | コンテナと CI | 宛先の利用者 | 部品 Preview の `preview/render` |
| 6.4 | 結合 | コンテナと CI | 管理者の利用者、偽の `Mailer` | 部品 TestMail |
| 6.5 | 結合 | コンテナと CI | 管理者とほかの利用者、偽の `Mailer` | テストの方針の結合の8つ目 |
| 6.6 | 結合 | コンテナと CI | 同上 | 部品 TestMail |
| 7.1 | 結合と E2E | コンテナと CI | なし | 部品 Service、送る画面 |
| 7.2 | 単体と画面の単体 | コンテナと CI | 時刻を決めた関数 | テストの方針の単体の2つ目と結合の1つ目、部品 送る画面の「欄の出し方」の4つ目 |
| 7.3 | 結合 | コンテナと CI | 時刻を決めた関数 | テストの方針の結合の1つ目 |
| 7.4 | 結合 | コンテナと CI | 2つの `Dispatcher` | テストの方針の結合の7つ目 |
| 7.5 | 画面の単体 | コンテナと CI | 取り消した送信の答え | 部品 送る画面の「状態の持ち方」の5つ目、テストの方針の単体の5つ目 |
| 7.6 | 結合と画面の単体 | コンテナと CI | 送っている途中の宛先の行 | 部品 History の進み具合、送った記録の画面(一覧の「配信中 820/1,050」の数の出どころは無い。D2-1-2) |
| 7.7 | 結合 | コンテナと CI | 2つの `Dispatcher`、`pg_terminate_backend`、`Apply` に渡す `Delivery` の本文 | テストの方針の結合の2つ目と6つ目と7つ目 |
| 7.8 | 結合 | コンテナと CI | なし | 部品 Mailer |
| 8.1 | 結合と画面の単体 | コンテナと CI | 同じ名前のテンプレート | 部品 Template、テンプレートの画面 |
| 8.2 | 画面の単体 | コンテナと CI | テンプレートの答え | テストの方針の単体の5つ目 |
| 8.3 | E2E | コンテナと CI | テンプレートと送信の API の答え | 部品 `TemplateSaveDialog`、テストの方針の E2E の2つ目(同じ名前の文が画像と違う。D2-1-1) |
| 8.4 | 結合 | コンテナと CI | なし | 部品 Service の「役割」 |
| 8.5 | 画面の単体 | コンテナと CI | なし | 部品 テンプレートの画面 |
| 9.1 | 結合と画面の単体 | コンテナと CI | Redis の登録の途中の記録(testcontainers-go の Redis) | 部品 受信の設定、新規登録のチェックとユーザー設定の切り替え |
| 9.2 | 結合 | コンテナと CI | 受信を止めた利用者 | 部品 Audience |
| 9.3 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter` |
| 9.4 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter`(文が画像と違う。D2-1-1) |
| 10.1 | E2E | コンテナと CI | 読んでいない数の答え | 部品 NoticeBell、テストの方針の E2E の4つ目 |
| 10.2 | 結合と画面の単体 | コンテナと CI | お知らせの行 | 部品 Notice、お知らせの一覧 |
| 10.3 | E2E と結合 | コンテナと CI | お知らせの答え | テストの方針の E2E の4つ目 |
| 10.4 | E2E と画面の単体 | コンテナと CI | URL を含む本文 | 部品 `LinkifiedText`、テストの方針の E2E の4つ目 |
| 10.5 | 結合 | コンテナと CI | 取り下げた行、時刻を決めた関数 | テストの方針の結合の1つ目と9つ目 |
| 10.6 | 結合 | コンテナと CI | 送り始めた送信の行 | 部品 Service の `withdraw-notice` |
| 10.7 | 結合と E2E | コンテナと CI | 「全員」宛てと「全員」でないお知らせの行 | テストの方針の結合の9つ目、E2E の5つ目 |
| 11.1 | 結合と画面の単体 | コンテナと CI | 4つの状態の送信の行 | 部品 History、送った記録の画面 |
| 11.2 | 結合と画面の単体 | コンテナと CI | 同上 | backend は部品 History と `AnnouncementDetail`。画面で件名と本文、お知らせの題名と本文を出す箇所は無い(D2-1-3) |
| 11.3 | 結合。本番では所有者の確かめ | コンテナと CI、本番 | 状態ごとの宛先の行、`Apply` に渡す本文。本番では自分宛ての本物の送信 | 部品 History のメールの数、移行の「確かめる点」 |
| 11.4 | 結合 | コンテナと CI | 送ったあとに足した利用者 | 部品 History |
| 11.5 | 結合と画面の単体 | コンテナと CI | 宛先の行 | 部品 History、送った記録の画面の宛先の表 |
| 11.6 | 結合 | コンテナと CI | 送ったあとに消した利用者 | テストの方針の結合の9つ目 |
| 11.7 | 結合 | コンテナと CI | なし(消す経路が無いこと) | 部品 History |
| 12.1 | 結合 | コンテナと CI | テストのための用途を足した `Catalog` | テストの方針の結合の10個目 |
| 12.2 | 単体と結合 | コンテナと CI | テストのための項目を足した `Catalog` | テストの方針の単体の4つ目、結合の10個目 |
| 12.3 | 結合 | コンテナと CI | 値を持たない条件、日付の値を持つ条件、選択肢の値を持つ条件を足した `Catalog` | テストの方針の結合の10個目 |

### 申告

サイクル1の申告のうち、サイクル1のあとの直しで新しく決まったものだけを書く。ほかの申告は、サイクル1往復1と往復2の記録のとおりで、変わっていない。

**1. 「メールの内容をコピー」のボタンを足す** — design.md 部品 送る画面の「欄の出し方」の7つ目

- Issue の記載: 「『両方』を選んだとき…最初はメールと同じ文面が入っていて、書き換えられる」。書き換えたあとにメールと同じ文に戻す操作は書かれていない
- 決めたこと: 「メールとお知らせ」と、「メールのみ」でメールを送れない人にお知らせも出すときに、お知らせの枠にボタンを出す。押すと、メールの件名と本文をお知らせの欄に入れ、2つの `touched` を偽に戻す。画面案で所有者が承認した
- 他にありえた選択肢: ボタンを作らない。押しても欄に写すだけにし、`touched` は変えない
- 外れていた場合: 「メールとお知らせ」では、管理者が自分で書いたお知らせの欄が、ボタンを押したあと、メールを直すたびにふたたびメールと同じ文になる。要件2の受入基準4の文と合わない(D2-1-7)

**2. テンプレートの一覧とお知らせの一覧を20件ずつに分け、テンプレートの選択肢の経路を別に作る** — design.md 部品 Template の「呼び出し方」の1つ目と2つ目、部品 Notice の `GET /api/notices`

- Issue の記載: なし
- 決めたこと: `GET /api/admin/announcement-templates` と `GET /api/notices` は `page` と `size` を受け、`{ items, total }` を返す。送る画面のテンプレートの欄は、`GET /api/admin/announcement-templates/options` がすべてのテンプレートの ID と名前を返す。テンプレートの数に上限は付けない
- 他にありえた選択肢: 一覧をすべて返し、画面の中で分ける。テンプレートの数に上限を付ける
- 外れていた場合: 経路と答えの形は `openapi.yaml` と生成したコードに入るので、あとで変えると backend と frontend の両方を直すことになる

**3. 画面の文言を、要件と設計の呼び名と別にする** — design.md frontend の管理の画面の呼び名の表

- Issue の記載: なし(Issue は「送る手段」「送り先」「表示を終える日」の言葉を使う)
- 決めたこと: 画面は「配信方法」「配信対象」「掲載終了日」などの文言を出す。対応は表の25行で決める。画面案で所有者が承認した
- 他にありえた選択肢: 要件の呼び名をそのまま画面に出す
- 外れていた場合: backend が返して画面にそのまま出す文(400 の文、メールの末尾の文)は、表に入っていない。画像の文と backend の文が食い違う箇所が残っている(D2-1-1)

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-1-1 | 中 | design.md 部品 Template の「呼び出し方」の4つ目(392行)、部品 `TemplateSaveDialog`(649行)、画像 `screens/03-save-template.png`。部品 Renderer の `MailFooter`(307行)、画像 `screens/02-confirm.png` | backend が返す文と、承認された画像の文が、2か所で食い違う。1つ目: 392行は、同じ名前のときに「同じ名前のテンプレートがあります。」を返すと書き、649行は、その答えの文を名前の欄の下に出すと書く。画像 03 の名前の欄の下の文は「同じ名前のテンプレートが既に存在します。」である。2つ目: 307行は、重要な連絡のメールの末尾の文を「このメールは、サービスの終了のような重要な連絡のため、受信の設定にかかわらずお送りしています。」と書く。画像 02 のプレビューのメールの末尾の文は「このメールは重要なお知らせのため、メールの受信設定にかかわらずお送りしています。」である。プレビューは `preview/render` が末尾の文を足した本文を返して出すので、画像のとおりには出ない。どちらの文で作るかを、作る Claude は決められない。あわせて、378行のテストのメールの 400 の2つの文(「…テストのメールを送れません。」「…テストのメールを送りません。」)は、644行でそのまま画面に出るが、同じ画面の 204 の文は「テストメールを送信しました。」に直してあり、言い方がそろっていない | 392行の文を「同じ名前のテンプレートが既に存在します。」に、307行の重要な連絡の文を画像 02 の文に直す(画像の側を直すなら、所有者に画像を出し直す)。307行の重要な連絡でないときの文と378行の2つの文も、画面の文言の言い方(「テストメール」「メールの受信設定」)にそろえるかを決めて書く |
| D2-1-2 | 中 | design.md 部品 送った記録の画面の「役割」(655行)、やり取りするデータの `AnnouncementSummary`(856行)、画像 `screens/04-history-list.png` | 画像 04 の一覧は、送っている途中の送信のステータスを「配信中 820/1,050」と、送り終えた数と全体の数を付けて出す。655行の一覧の説明は「状態、日時、件名か題名、送る手段、用途、送った管理者」だけで、856行の `AnnouncementSummary` は `id` `status` `scheduledAt` `startedAt` `subject` `channel` `purpose` `createdBy` だけを持つ。一覧の答えに進み具合の数が無いので、画像のとおりに作れない。あわせて、655行は「件名か題名」を出すと書くが、`AnnouncementSummary` は `subject` だけを持つ。「お知らせのみ」の送信は件名を持たない(データの形の `mail_subject` は「メールを含むときだけ」)ので、題名をどの欄で返すかが決まっていない | `AnnouncementSummary` に `progress { done, remaining }`(送っている途中だけ)を足し、655行に、一覧のステータスに送り終えた数と全体の数を出すと書く。一覧で数を出さないなら、画像 04 を直して所有者に出し直す。`subject` は「メールを含む送信では件名、お知らせだけの送信では題名」と書くか、`title` を足す |
| D2-1-3 | 中 | design.md 部品 送った記録の画面の「役割」(655行)、画像 `screens/05-history-detail.png` | 要件11の受入基準2は、管理者が送信ごとに「件名と本文、お知らせの題名と本文」を見られると決める。画像 05 の配信詳細は、ステータス、作成者、作成日時、配信開始日時、配信方法、種別、配信対象、重要なお知らせ、掲載終了日、配信結果、配信先を出すが、件名と本文、お知らせのタイトルと本文を出していない。655行は「送信の内容」とだけ書き、何を出すかを挙げていない。画像のとおりに作ると、`AnnouncementDetail` は件名と本文を返すのに、画面に出ず、要件11の受入基準2を満たさない。テストの方針にも、中身の画面に件名と本文が出ることの確かめは無い | 655行の「送信の内容」を、要件11の受入基準2の項目(件名と本文、お知らせのタイトルと本文を含む)を並べた文に直し、画像 05 に件名と本文、お知らせのタイトルと本文の欄を足して所有者に出し直す |
| D2-1-4 | 中 | design.md 部品 送る画面の「欄の出し方」の3つ目と5つ目(602行、604行)、「呼び出し方」の1つ目(629行)、ファイルの構成の `UserSearchField.tsx`(161行)、画像 `screens/01c-compose-users.png` | 要件3の受入基準2は「アプリは、探した結果に、利用者の名前とメールアドレスと登録した日を出す」と決める。backend の `GET /api/admin/users` は登録した日を返す(355行)が、frontend の節には、探した結果の候補に何を出すかを書いた文が無い。604行の `SelectedUserTable` はユーザー名とメールアドレスだけを出す。画像 01c にも、探した結果の候補と登録した日は無い。画面で登録した日を出す箇所がどこにも決まっていないので、要件3の受入基準2の画面の側が作られない | 「欄の出し方」に、利用者を探す欄の候補に、ユーザー名、メールアドレス、登録した日を出すと書く(選んだ利用者の表にも出すなら、604行に足す)。候補の見た目を画像に足すかは所有者に尋ねる |
| D2-1-5 | 低 | design.md 部品 送る画面の「欄の出し方」の4つ目と6つ目(603行、605行)、「状態の持ち方」の2つ目(623行)、呼び名の表(557-583行)、部品 送った記録の画面の「呼び出し方」(661行) | 本文と画像の細かい食い違いと、書かれていない細かい点が5つある。1つ目: 603行は停止中の案内を欄の下に出すと書くが、画像では「日時を指定」を選んだ 01b にだけ出て、「今すぐ配信」の 01a、01c、01d には出ない。2つ目: 605行は、お知らせの枠の上に差し込みの案内を出すと書くが、画像 01a(送る手段を選んでいない)と 01e(メールのみで、メールを送れない人にお知らせも出す)のお知らせの枠には、差し込みの案内が無い。3つ目: 画像 01a は「今すぐ配信」を選んだ状態だが、新しい書きかけの配信日時の初期の値が本文に無い。4つ目: 送信の状態の文言(予約中、配信中、配信済み、キャンセル済み)と、対象外の理由の文言(メールアドレス未確認、メール受信停止中など)が、呼び名の表に無い。5つ目: 661行の取り消しの 409 の文「この配信は既に開始されているため、キャンセルできません。」は、ほかの管理者が先に取り消していた場面では、事実と合わない | 603行と605行を画像に合わせるか、画像を本文に合わせる。623行に「配信日時は『今すぐ配信』を選んだ状態にする」と足す。呼び名の表に、状態の4つの文言と、送らなかった理由の4つの文言を足す。661行の文を、取り消し済みの場面でも合う文にするか、読み直した状態で文を出し分けると書く |
| D2-1-6 | 低 | design.md ファイルの構成の「変えるファイル」 | 新しい部品と hook を外に出す今の索引のファイルが載っていない。`frontend/src/components/ui/index.ts`(`ProtectedLayout.tsx` 5行は `@/components/ui` から部品を読む)、`frontend/src/hooks/index.ts`、`frontend/src/features/user/index.ts`(`SettingUserForm.tsx` 6-13行は `@/features/user` から部品を読む)である。索引を通さずにファイルを直接読んでも作れるので、作るものは変わらない | 「変えるファイル」に、この3つの索引のファイルを足す |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|
| D2-1-7 | requirements | 中 | 変わる | requirements.md 要件2の受入基準4 | design.md の「メールの内容をコピー」のボタン(606行。画面案で所有者が承認した)は、押すと、メールの件名と本文をお知らせの欄に入れ、2つの `touched` を偽に戻す。「メールとお知らせ」では、そのあと、管理者がメールを直すたびに、お知らせの欄がふたたびメールと同じ文になる。要件2の受入基準4は「アプリは、次の2つの欄を、メールに合わせない」と決め、1つ目に管理者が自分で文を書いたあとの欄を、2つ目に取り消した予約から入れた欄を挙げる。テンプレートを選んだときの例外は要件8の受入基準2に書いてあるが、このボタンの例外はどこにも無い。取り消した予約を書きかけとして開いたとき(2つの `touched` が真)にボタンを押した場合も同じである。ボタンは外から見える動きで、受入基準の文と合わないので、作るものが変わる穴として記録する | 要件2の受入基準4に、管理者がメールの内容をお知らせの欄に写す操作をしたときは、アプリがお知らせの欄をメールの件名と本文で置き換え、「両方」ではふたたびメールに合わせる、という文を足す(要件8の受入基準2と同じ書き方)。ボタンを押しても合わせ直さない形にするなら、design.md の606行と874行の「`touched` を偽にする」を消す。どちらにするかは所有者が決める |

- 往復: 1回目 / 高0 中4 低2

## サイクル2 往復2(2026-12-17)

### 審査の範囲

範囲: 差分

- design.md 部品 Renderer の `MailFooter`(307行)と部品 Preview の `preview/render`(367行)、画像 `screens/02-confirm.png`、requirements.md 要件9の受入基準3と4: 末尾の文を直したので、プレビューが出す本文と、要件が決める末尾の文の中身に当たる
- design.md 部品 TestMail(378行)と確認する画面の「呼び出し方」(650行)、requirements.md 要件6の受入基準4: テストのメールの 400 の文を直したので、画面に出す箇所と、要件が決める案内の中身に当たる
- design.md 部品 Template(392行)と `TemplateSaveDialog`(655行)、画像 `screens/03-save-template.png`: 同じ名前の 400 の文を直したので、その文を出す箇所に当たる
- design.md 部品 送る画面の「欄の出し方」(601〜607行)と「状態の持ち方」(625〜627行)、テストの方針の単体の5つ目(891行)、requirements.md 要件2の受入基準4と要件8の受入基準2: 「メールの内容をコピー」が `touched` を変えない形に直ったので、`touched` を読む箇所と書く箇所のすべてに当たる
- design.md 部品 Audience の利用者を探す処理(355行)と「呼び出し方」(630行)、画像 `screens/01c-compose-users.png`、requirements.md 要件3の受入基準2: 候補に出す項目を足したので、答えの項目と画像に当たる
- design.md 部品 History(504〜510行)とやり取りするデータの `AnnouncementSummary` と `AnnouncementDetail`(873行)、画像 `screens/04-history-list.png` と `screens/05-history-detail.png`、requirements.md 要件7の受入基準3と6、要件11の受入基準1と2: 一覧の進み具合の数と、中身の画面に出す項目を並べ直したので、答えの欄と、送った記録に出すと要件が決めた項目に当たる
- design.md の節を名前で指す箇所(487行、522行): 部品の見出しを8つ直したので、見出しの名前で指す箇所に当たる。指している見出し(「httpapi(受け口と、本文の上限と、ログイン無しの経路)」「移行」)は直していないので、食い違いは無い
- 確認する画面とテンプレートの画面の「役割」(639〜644行、681〜684行): 1つの段落を箇条に分けただけで、文の中身は変わっていない。影響を受ける箇所は無い

却下された D2-1-7 は、所有者が要件2の受入基準4を変えないことを選び、design を直した指摘である。requirements.md の要件2の受入基準4は変わっておらず、design.md の607行と891行は、ボタンが `touched` を変えない形になっている。この形は要件2の受入基準4と食い違わないので、D2-1-7 をもう一度出さない。

### 実ファイルで確かめた文

- design.md 部品 Renderer の `MailFooter`「`{FrontendBaseURL}/user`(ユーザー設定の画面)」: frontend/src/config/paths.ts 26行 / 合っていた
- design.md 部品 送る画面の「呼び出し方」の1つ目「今の `useDebounce`」: frontend/src/hooks/useDebounce.ts 13行、52行(ファイルの名前は合う。関数は `useDebouncedCallback` と `useDebouncedValue`) / 合っていた
- design.md 見出し「`internal/users` と `internal/auth`」「main.go、config、awsclient」: backend/internal/users/update.go、backend/internal/users/userinfo.go、backend/internal/platform/config/config.go、backend/internal/platform/awsclient/awsclient.go(どれもある) / 合っていた

食い違っていた文は無い。

### 受入基準ごとの確かめ方

差分で影響を受ける受入基準だけを書く。道具の呼び名と動かす場所は、サイクル2往復1の表と同じである。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.4 | 画面の単体 | コンテナと CI | なし | 部品 送る画面の「欄の出し方」の8つ目と「状態の持ち方」の3つ目、テストの方針の単体の5つ目 |
| 3.2 | 結合と E2E | コンテナと CI | 利用者の行、`GET /api/admin/users` の答え | 部品 Audience の利用者を探す処理、送る画面の「欄の出し方」の5つ目、テストの方針の E2E の4つ目 |
| 6.3 | 結合 | コンテナと CI | 宛先の利用者 | 部品 Preview の `preview/render`、部品 Renderer の `MailFooter` |
| 6.4 | 結合 | コンテナと CI | 確認を済ませたメールアドレスの無い管理者、`mail_suppressions` の行、偽の `Mailer` | 部品 TestMail の「呼び出し方」の3つ目 |
| 7.3 | 結合 | コンテナと CI | 時刻を決めた関数 | backend はテストの方針の結合の1つ目と `AnnouncementDetail` の `noticeSkippedExpired`。画面でお知らせを出さなかったことを出す箇所は無い(D2-2-1) |
| 7.6 | 結合と E2E | コンテナと CI | 送っている途中の宛先の行、一覧の答え | 部品 History の進み具合、`AnnouncementSummary` の `progress`、送った記録の画面の「役割」の1つ目と4つ目、テストの方針の E2E の3つ目 |
| 8.1 | 結合と画面の単体 | コンテナと CI | 同じ名前のテンプレート | 部品 Template の「呼び出し方」の4つ目 |
| 8.3 | E2E | コンテナと CI | テンプレートと送信の API の答え | 部品 `TemplateSaveDialog`、テストの方針の E2E の2つ目 |
| 9.3 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter` |
| 9.4 | 単体 | コンテナと CI | なし | 部品 Renderer の `MailFooter` |
| 11.1 | 結合と E2E | コンテナと CI | 4つの状態の送信の行 | 部品 History、送った記録の画面の「役割」の1つ目 |
| 11.2 | 結合と E2E | コンテナと CI | 送信の答え | 部品 History と `AnnouncementDetail`、送った記録の画面の「役割」の2つ目、テストの方針の E2E の3つ目 |

### 申告

この往復の直しで新しく決まったものは無い。サイクル2往復1の申告1(「メールの内容をコピー」)は、「他にありえた選択肢」に挙げた、押しても欄に写すだけで `touched` を変えない形に変わった。所有者が選んだ形である。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-2-1 | 中 | design.md 部品 送った記録の画面の「役割」の2つ目(663〜667行)と「対応する要件」(659行)、画像 `screens/05-history-detail.png` | 要件7の受入基準3は「送り始めるときに、お知らせの表示を終える日をすでに過ぎていたら、アプリは、お知らせを出さず、出さなかったことを送った記録に示す」と決める。backend は `notice_skipped_expired` を持ち、`AnnouncementDetail` の `noticeSkippedExpired` で返す(416行、873行)。この往復の直しで、中身の画面は「上から次の4つの枠を出す」と、出す項目を1つずつ並べる形になった。並べた項目(状態、作成者、作成日時、予約の日時か配信開始日時、配信方法、種別、配信対象と条件の値、重要なお知らせかどうか、掲載終了日と取り下げた日時と管理者、配信内容、配信結果、配信先)に、お知らせを出さなかったことが無い。画像 05 にも無く、この部品の「対応する要件」にも 7.3 が無い。テストの方針で 7.3 を確かめるのは、結合テストの `notice_skipped_expired` が真になることだけである。並べたとおりに作ると、管理者は、お知らせが出なかったことを画面で知れず、要件7の受入基準3の「送った記録に示す」が画面で満たされない | 663〜667行の1つ目の枠の項目に、`noticeSkippedExpired` が真のときに出す文(たとえば、掲載終了日の横に「配信開始時に掲載終了日を過ぎていたため、お知らせは掲載されませんでした。」)を足し、「対応する要件」に 7.3 を足す。その送信では「掲載を終了する」のボタンと既読の数をどう出すかも書く。画像 05 に足すかは所有者に尋ねる |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階(requirements)への指摘は無い。

- 往復: 2回目 / 高0 中1 低0

## サイクル2 往復3(2026-12-17)

### 審査の範囲

範囲: 差分

- design.md 部品 送った記録の画面の「対応する要件」と「役割」(659〜668行)、テストの方針の画面を通しで操作するテスト(908行)、requirements.md 要件7の受入基準3: D2-2-1 の直しで、`noticeSkippedExpired` が真の送信の出し方を足したので、要件が決める「出さなかったことを送った記録に示す」に当たる
- design.md 部品 Dispatcher の送り始め(416行)、部品 Notice の出す条件(481行)、表の列 `notice_skipped_expired`(803行)、`AnnouncementDetail`(873行)、テストの方針の結合の1つ目(893行): 画面が読む `noticeSkippedExpired` を作る箇所と返す箇所なので、足した画面の文と合うかを見た。真の送信では `notice_target` がすべて偽になり、`Notice` も出さないので、画面の「利用者に出しているお知らせが無い」と合う
- design.md 部品 Service の `withdraw-notice`(322行)と、送った記録の画面の 409 の扱い(675行): 「掲載を終了する」を出さない送信を足したので、取り下げを受け付ける条件に当たる(D2-3-1)
- design.md 部品 History の読んだ数(509行): 「配信結果」の枠で既読の数の代わりに文を出すと足したので、数の求め方に当たる。真の送信では出す相手がいないので数は0で、代わりの文と食い違わない
- design.md 部品 Catalog(283〜294行)と部品の責任の段落(123行): 概要の文を「3つの一覧を `Catalog` にまとめる」に直したので、`Catalog` の役割の文に当たる。287行の「3つの一覧を持つ」と合う
- design.md terraform の SQS のキュー(747行)と部品 EventConsumer の「いつ動くか」(453行): 「可視性タイムアウトの30秒」「最大20秒待つ受け取り」に直したので、キューの設定の値に当たる。`visibility_timeout_seconds = 30`、`receive_wait_time_seconds = 20`、`maxReceiveCount` 5、待ち時間20秒と合う
- 「見回り」を「60秒ごとの処理」に直した箇所(部品 Service、Dispatcher、失敗したときの扱い): design.md に「見回り」の語は残っていない。research.md の23行と79行には残るが、research.md は審査する本文ではない
- そのほかの差分の行(主語を足した文、文を2つに分けた文、節の名前で指す形に直した文): 直す前と後で、だれが何をするかと値は変わっていない。影響を受ける箇所は無い

却下された D2-1-7 は、往復2で却下の理由が事実として正しいと確かめてある。この往復の差分は、「メールの内容をコピー」と `touched` の箇所(607行、891行)を変えていないので、もう一度出さない。

### 実ファイルで確かめた文

- design.md 部品 Dispatcher の「いつ動くか」の2つ目「表の形の履歴が使う 4450700001」: backend/internal/platform/migrate/migrate.go 60行(`lockKey int64 = 4_450_700_001`) / 合っていた
- design.md 部品 Service の「権限」「`RequireLogin`」「`authctx.UserID`」: backend/internal/auth/middleware.go 58行、backend/internal/platform/authctx/authctx.go 28行 / 合っていた
- design.md 部品 `internal/users` と `internal/auth` の「呼び出し方」「`UpdateUserInfoRequest`」「`UpdateInput`」「`registrationRequest`」「`UserRegistrationRequest`」「`UpsertUser`」「`createVerifiedUser`」「`createOIDCUser`」「`saveUser`」: backend/api/openapi.yaml 1757行と1859行、backend/internal/users/update.go 24行、backend/internal/auth/registration.go 31〜36行(今の欄は `ID` と `JTI` の2つで、`AdminMailOptOut` は足す欄)、backend/db/queries/auth.sql 97行、backend/internal/auth/emailverification.go 317行と455行、backend/internal/auth/oidccallback.go 559行 / 合っていた
- design.md 部品 EventConsumer の「失敗したとき」の2つ目「`module.cloudwatch` の SNS の topic」: terraform/main.tf 222行、terraform/modules/cloudwatch/main.tf 2行 / 合っていた
- design.md 部品 `PublicNoticeList`「今の共通の誤りの扱い(`handleApiError`)」: frontend/src/lib/apiErrorHandler.ts(ファイルがあり、`handleApiError` を持つ) / 合っていた

食い違っていた文は無い。

### 受入基準ごとの確かめ方

差分で影響を受ける受入基準だけを書く。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 7.3(お知らせを出さず、出さなかったことを送った記録に示す) | 結合テストと、画面を通しで操作するテスト | コンテナと CI | 結合テストは時刻を決めた関数。画面のテストは `page.route` で返す `noticeSkippedExpired` が真の `AnnouncementDetail` の答え | テストの方針の結合の1つ目(893行)、画面を通しで操作するテストの5つ目(908行)、送った記録の画面の「役割」の2つ目と3つ目(664〜668行)、`AnnouncementDetail`(873行) |
| 10.6(管理者は送ったあとのお知らせを取り下げられる) | 結合テストと画面の単体 | コンテナと CI | お知らせを含む送り始めた送信の行 | 部品 Service の `withdraw-notice`(322行)、送った記録の画面の「役割」の3つ目(668行) |
| 11.4(お知らせを読んだ利用者の数) | 結合テスト | コンテナと CI | `notice_reads` の行 | 部品 History(509行)、送った記録の画面の「配信結果」の枠(666行) |

### 申告

この往復の直しで新しく決まったものは、次の1つである。

**1. 表示を終える日を過ぎていた送信の、送った記録の画面での出し方** — design.md 部品 送った記録の画面の「役割」(664〜668行)

- Issue の記載: なし。要件7の受入基準3が「出さなかったことを送った記録に示す」と決めるだけで、出す場所と文は決めていない
- 決めたこと: 中身の画面の1つ目の枠の掲載終了日の下に「掲載終了日を過ぎていたため、お知らせは表示していません。」を出す。「配信結果」の枠は既読の数の代わりに「表示していません」を出す。「掲載を終了する」のボタンを出さない。一覧の画面には出さない。画像 05 には足していない
- 他にありえた選択肢: 一覧の画面の行にも出す。既読の数を0のまま出す。画像を1枚足して所有者が見られるようにする
- 外れていた場合: 画面の文と出す場所を直すだけで済む。backend の答えと表の形は変わらない

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-3-1 | 低 | design.md 部品 Service の `withdraw-notice`(322行)と、送った記録の画面の「役割」の3つ目(668行) | 画面は、`noticeSkippedExpired` が真の送信に「掲載を終了する」を出さない。一方、`withdraw-notice` が受け付ける条件は「お知らせを含み、状態が `sending` か `sent` で、まだ取り下げていない送信」で、`notice_skipped_expired` を見ない。管理者が画面を通さずに求めると、出していないお知らせに取り下げた日時と管理者が入る。求められるのは管理者だけで、利用者に出るものは変わらず、要件の判定も変わらない | tasks で、`withdraw-notice` が `notice_skipped_expired` が真の送信を 409 で断るかどうかを書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階(requirements)への指摘は無い。

この往復の件数は、高0、中0、低1である。

- 往復: 3回で収束 / 未解決: 0件
