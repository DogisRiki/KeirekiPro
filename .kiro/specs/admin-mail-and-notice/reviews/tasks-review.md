# tasks の審査の記録

## サイクル1 往復1(2026-12-17)

### 審査の範囲

範囲: 全体

design の記録(`design-review.md` `design-response.md`)で「tasks で書く」とされた項目(D1-1-11、D1-1-12、D1-2-1、D1-2-2、D2-1-5、D2-1-6、D2-3-1)は、タスク2.6、2.12、2.13、3.2、5.2、5.3、7.2、7.5、7.6、8.1、9.2、10.2 に書かれていたので、記録しない。

### 実ファイルで確かめた文

- タスク1.1「`backend/sqlc.yaml` の `schema` の並びの最後に足す」「マイグレーションは V7 まで」: `backend/sqlc.yaml` 9-16行、`backend/db/migrations/` の V1〜V7 / 合っていた
- タスク1.1「`auth.sql` の `GetUserRowsByID` `GetUserRowsByEmail` `GetUserRowsByProvider` と `UpsertUser`(`DO UPDATE SET`)」: `backend/db/queries/auth.sql` 9、35、63、97、112行 / 合っていた
- タスク1.1「`users.sql` の先頭の退会の決まりの文」: `backend/db/queries/users.sql` 1-5行 / 合っていた
- タスク1.1「`UpsertUserParams` を作る箇所」: `backend/internal/auth/emailverification.go` 317、404、455行、`oidccallback.go` 559行、`backend/cmd/keirekipro/main_test.go` 1053行、`backend/internal/auth/exported_integration_test.go` 86行、`backend/internal/users/provider_integration_test.go` 58行 / 合っていた
- タスク1.1「埋め込んだマイグレーションを V1〜V7 と決めている期待(`TestChecksum_V1toV7` のファイルの数、`allVersions`、`withNextMigration`、`TestMigrate_PreparesDatabaseForApp`)」: `backend/internal/platform/migrate/migrate_test.go` 15-24行、100-101行、129-137行、`migrate_integration_test.go` 49-100行、`backend/cmd/keirekipro/main_test.go` 436行 / 挙げた4つは合っていた。挙げていない期待がほかにある(T1-1-9)
- タスク2.1「`users` の `main_integration_test.go` と同じ形の `TestMain`(`backend.Migrations()`)」: `backend/internal/users/main_integration_test.go` 41-84行 / 合っていた
- タスク1.2「`awsclient.go` の `Clients`」「`config.go`」「`config_test.go`」: `backend/internal/platform/awsclient/awsclient.go` 28-30行、`backend/internal/platform/config/config.go` 83行、`config_test.go` がある / 合っていた
- タスク3.1「`UserInfoResponse` `UpdateUserInfoRequest`」「`update.go` `userinfo.go` `users.go` `userresponses.go` `registration.go`」「`update_integration_test.go` `userinfo_integration_test.go`」: `backend/api/openapi.yaml` 1859、1872行、各ファイルがある / 合っていた
- タスク3.2「`openapi.yaml` 82〜84行の『`/api/admin/**` を受け付けない』」: `backend/api/openapi.yaml` 82-84行 / 合っていた
- タスク3.2「`server.go` の `Options` と `routes`」「`bodylimit.go`」「役割 ADMIN の無い利用者は 403」: `backend/internal/httpapi/server.go` 15-24行、`bodylimit.go` `bodylimit_test.go` がある、`backend/internal/auth/middleware.go` 56-79行(`/api/admin` の下を 403 で断るのは `auth.RequireLogin`) / 合っていた
- タスク3.4「`middleware.go` の `isPublic`」: `backend/internal/auth/middleware.go` 83-90行 / 合っていた
- タスク3.5「今の待ち時間の90秒」: `backend/cmd/keirekipro/main.go` 50行 / 合っていた
- タスク4.1「`terraform/modules/ses/` の `main.tf` `variables.tf` `outputs.tf`」「`module "ses"` に `module.cloudwatch.sns_topic_arn` を渡す」: `terraform/main.tf` 222-235行、297-301行、`terraform/modules/cloudwatch/outputs.tf` 1行。cloudwatch のモジュールは ses と iam の出力を受け取っていないので、循環しない / 合っていた
- タスク4.2「`terraform/modules/iam/`」: `terraform/main.tf` 186-199行、`terraform/modules/iam/variables.tf` がある / 合っていた
- タスク5.1「`frontend/.oxlintrc.json`」「`MainMenu.tsx` `AppRouter.tsx` と `AppRouter` のテスト」: `frontend/.oxlintrc.json` 164-245行(feature ごとの組)、`frontend/src/routes/__tests__/AppRouter.test.tsx` / 合っていた
- タスク5.1「`operations.ts` と `regression.spec.ts` の行き先の数の書き方」: `frontend/e2e/regression/operations.ts` 825行、`regression.spec.ts` 29行(どちらもコメントの「19の行き先」) / 合っていた
- タスク5.3「`ProtectedLayout` を描く今のテスト」: `frontend/src/components/__tests__/layouts.integration.test.tsx` 44-119行、`frontend/src/features/resume/components/__tests__/resumeEditor.integration.test.tsx` 117-124行 / 合っていた
- タスク5.3、6.2「`fixtures.ts` `smoke.spec.ts` `email-verification.spec.ts` の既定の答え」: `frontend/e2e/smoke.spec.ts` 12行、`email-verification.spec.ts` 13-29行(`page.route`) / 合っていた
- タスク6.2「今の2つの画面のテストに、ログインしていない人のお知らせの要求の答えを足す」: `frontend/src/pages/__tests__/` は `Maintenance.test.tsx` だけ。`frontend/src/routes/__tests__/AppRouter.test.tsx` 43-46行と `frontend/src/hooks/__tests__/useGoogleAnalytics.dataLayer.test.tsx` 20-29行は、2つの画面を代わりの部品に差し替えている / 食い違っていた(T1-1-1)
- タスク8.1、11.2 のファイル(`SettingUserForm.tsx` `SettingUserContainer.tsx` `types/user.ts` `utils/userUtils.ts` `UserRegisterForm.tsx` `UserRegisterContainer.tsx`、`UserRegistrationRequest`): 各ファイルがある、`backend/api/openapi.yaml` 1757行 / 合っていた
- タスク9.1「`doc/CLAUDE.md` の『書き終えたら読み直すこと』」: `doc/CLAUDE.md` 9行 / 合っていた
- タスク9.2「`product.md` 55行『管理画面は存在しない』」「`tech.md` `structure.md` `backend/CLAUDE.md` のパッケージの一覧」: `.kiro/steering/product.md` 55行、`tech.md` 6行、`structure.md` 21行、`backend/CLAUDE.md` 13行 / 合っていた
- タスク10.2「`/ship-it` で PR を出し、本文に `Refs: #444` がある」: `.claude/skills/ship-it/SKILL.md` 119-122行(`Closes #<Issue番号>` は例外なく必須)、440-456行、`.claude/skills/start/SKILL.md` 37行 / 食い違っていた(T1-1-2)
- タスク10.3「CI の成果物 `e2e-smoke-report`」: `.github/workflows/ci.yaml` 253-286行 / 合っていた
- タスク5.3、6.2、10.3「比べる E2E のテストは、基準と違う要求で失敗する」: `frontend/e2e/regression/regression.spec.ts` 264-267、318-325、345-350行 / 合っていた
- タスク11「`release.yaml`(Production Release)」: `.github/workflows/release.yaml` 1行 / 合っていた
- メモ「`/kiro-impl` は `_保留:_` のあるタスクを飛ばす」「`(並行可)` は順に進める」: `.claude/skills/kiro-impl/SKILL.md` 72行、184行 / 合っていた
- メモ「frontend のコンテナには Playwright のブラウザが無い」: `docker/frontend/` に playwright の行が無い、`.github/workflows/ci.yaml` 271-272行 / 合っていた
- 完了条件4「`.kiro/steering/tech.md` の『テストの完全性』」: `.kiro/steering/tech.md` 69行 / 合っていた
- タスク9.1「`README.md` の構成図と技術の表の SES の行」「`doc/設計図/ER図.md` `パッケージ図.md`」: 開いていない / 確かめていない

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| testcontainers の `TestMain`、偽の `Mailer`、時刻を決めた関数、テストのための `Catalog`、利用者を作る関数 | 2.1 | 2.2、2.4〜2.14 | 前 |
| `migrate_integration_test.go`、`internal/auth` と `internal/users` の結合テスト | 今ある(1.1 と 3.1 で場合を足す) | 1.1、3.1 | 前 |
| SES の答えを返す `httptest` の受け口 | 2.3 | 2.3 | 同じタスク |
| SQS を読む繰り返しのテストの偽の受け口 | 2.12 | 2.12 | 同じタスク |
| 偽の `Service`(httpapi) | 3.2 | 3.2、3.3、3.4 | 前 |
| `main_test.go` | 今ある | 3.5 | 前 |
| `terraform fmt` `terraform validate` `/verify-terraform` | 今ある | 4.1、4.2 | 前 |
| vitest の各テスト | それぞれのタスク | 5.1〜8.1、11.2 | 同じタスク |
| `playwright test --list` | 今ある | 5.1、5.3、6.2、10.1 | 前 |
| `announcement.spec.ts` の8つの場合 | 10.1 | 5.1〜7.7 | 後ろ。ただし、5.1〜7.7 の完了は、それぞれのタスクの vitest で確かめる。E2E は CI でだけ流れ、8つの場合の成功は 10.3 で確かめる。5.1〜7.7 の完了を止める道具ではないので、指摘にしない |
| 作り直した `baseline/requests.json` と CI の E2E | 10.3 | 5.3、6.2 | 後ろ。基準は成果物の記録から作るので、前に置けない。申告2に書く |
| 所有者が本番で送る本物の送信 | 10.2(手順を PR に書く) | 2.12、3.5、4.1、4.2 | 後ろ。本番でしか動かない。申告1に書く |
| CI の `regression.spec.ts` と登録の操作の基準 | 11.3 | 11.1、11.2 | 後ろ。基準は成果物の記録から作るので、前に置けない |

### 申告

省略可のテスト(`- [ ]*`)は無い。

**1. SES の結果がアプリに届く経路を、自動のテストでなく、所有者が本番で確かめる** — タスク3.5、4.1、4.2、10.2

- Issue の記載: 配信の結果を配信履歴で見られることを求めている。確かめ方は書いていない
- 決めたこと: SES から EventBridge と SQS を経て結果が届くこと(要件4.3、11.3、7.7 の一部)と、本番の設定で `EventConsumer` が動くことは、所有者が、マージと `terraform apply` とデプロイのあとに、自分宛ての本物の送信で確かめる
- 他にありえた選択肢: 開発環境に SQS の代わりを置いて結合テストで流す
- 外れていた場合: 資源か権限の誤りは、本番に出たあとに「確認中」のまま残ることで初めて分かる。それまでに送った送信の結果は、送り直しの尽きたメッセージのキューから戻すまで出ない

**2. E2E のテストを CI でだけ流し、1回目の PR を CI が失敗する見込みのまま出す** — タスク10.2、10.3、実装のメモ

- Issue の記載: 無い
- 決めたこと: タスク5.3 と 6.2 で足した要求で今の画面が変わらないことと、`announcement.spec.ts` の成功と、完了条件4(壊して失敗すること)を、タスク10.3 で、一時のコミットを PR に push して CI で確かめる
- 他にありえた選択肢: frontend のコンテナに Playwright のブラウザを入れて手元で流す
- 外れていた場合: 画面のタスク(5〜7)の誤りが、すべての実装のあとの CI で初めて分かり、戻って直す。一時のコミットが PR の履歴に残る

**3. 新規登録の画面のチェックを、本番のデプロイのあとの2回目の PR に回す** — 大タスク11

- Issue の記載: 登録の画面で受信の設定を選べることは、requirements の要件9.1 に入っている
- 決めたこと: 1回目の PR は登録の途中の記録の読み方だけを入れ、書く側と画面は、1回目の PR が本番に出たあとに2回目の PR で入れる
- 他にありえた選択肢: 1つの PR に入れる
- 外れていた場合: 2回目の PR が出されないと、要件9.1 のうち登録の画面のチェックが実装されないまま残る(T1-1-2)

**4. `/kiro-validate-impl` を、`/ship-it`(タスク10.2)と基準の作り直し(タスク10.3)のあとに流す** — 実装のメモ

- Issue の記載: 無い
- 決めたこと: PR を先に出し、最後の判定をそのあとに流す。直すところがあれば同じ PR に push する
- 他にありえた選択肢: 判定のあとに PR を出し、基準の作り直しだけを PR のあとにする
- 外れていた場合: 判定で直すところが見つかると、所有者が承認する前の PR に直しが足される

**5. 管理者でない利用者の 403 を、結合テストでなく、偽の `Service` を使う httpapi のテストで確かめる** — タスク3.2、3.3

- Issue の記載: 管理者だけが使えることを求めている
- 決めたこと: 「403 で、偽の `Service` が呼ばれない」で確かめる。design の「テストの方針」は、結合テストで「403 になり、行が変わらない」と書く
- 他にありえた選択肢: 本物の `Service` と Postgres をつないだ結合テストで、行が変わらないことを確かめる
- 外れていた場合: `Service` が呼ばれないことは確かめられるので、行は変わらない。食い違いは確かめ方だけである

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-1-1 | 中 | タスク6.2 | 「今の2つの画面のテストに、ログインしていない人のお知らせの要求の答えを足す」と書くが、`LandingPage` と `Login` の画面を描く今のテストは無い(`frontend/src/pages/__tests__/` は `Maintenance.test.tsx` だけで、ほかのテストは2つの画面を代わりの部品に差し替えている)。同じタスクの「受入基準とテストの対応」は `LandingPage.test.tsx` と `Login.test.tsx` を挙げており、これは新しく作るファイルになる。実装するときに、足す先のテストが見つからない | 「`frontend/src/pages/__tests__/LandingPage.test.tsx` と `Login.test.tsx` を新しく作る」と書き直す。画面を描く今のテストに答えを足す必要が別にあるなら、そのファイル名を書く |
| T1-1-2 | 中 | タスク10.2、11.3、実装のメモ「PR の本文」 | 2つの PR のどちらが Issue #444 を閉じるかが決まっていない。tasks は PR の本文に `Refs: #444` を書くとだけ書く。`/ship-it` は `Closes #<Issue番号>` を例外なく必須としている(`.claude/skills/ship-it/SKILL.md` 121行)。`/ship-it` に従うと、1回目の PR のマージで #444 が閉じ、大タスク11(要件9.1 の登録の画面のチェック)が残ったまま、マージの報告は続きのコマンドを案内せず(同 453行)、`/start #444` は閉じた Issue に着手しない(`.claude/skills/start/SKILL.md` 37行)。2回目の PR が出されないまま終わりうる。tasks に従って `Closes` を書かないなら、`/ship-it` の決まりと食い違う | 実装のメモに、1回目の PR と2回目の PR のそれぞれで `Closes #444` を書くかどうかと、1回目の PR のあとに所有者が2回目の PR を始める手順を書く。たとえば、大タスク11のための Issue を分けて起票し2回目の PR はその番号で出す、または1回目の PR は `Refs:` だけにして2回目の PR で閉じる。どちらにするかは所有者が決める |
| T1-1-3 | 中 | タスク2.11 | design の Dispatcher の「失敗したとき」(design.md 424-431行)と 257行の動きのうち、テストの名前があるのは「1日の上限で行を queued に戻す」と「間を空ける」だけである。次の動きにテストが無い。速さの上限で1秒待って同じ宛先に送り直す。「この宛先だけ断られた」で行を `failed` にする。「どの宛先にも送れない」で行を `queued` に戻して処理を終える。時間切れと 5xx で行を `unknown` にして次の宛先に進む(要件7.7、11.3)。行を `pending` に変えるときに、すでに `delivered` か `failed` の行を上書きしない。送る直前に確認済みのメールアドレスが無くなった宛先を送らない。タスク2.3 のテストは `Mailer` の誤りの分け方だけを確かめ、`Dispatcher` が行をどう変えるかは確かめない。実装が抜けても、どのテストも失敗しない | タスク2.11 の「受入基準とテストの対応」に、偽の `Mailer` に誤りの種類を返させる `dispatcher_integration_test.go` の場合を、上の動きごとに足す |
| T1-1-4 | 中 | タスク2.13、3.4 | design は `GET /api/notices/{id}` が「利用者に出せないお知らせには 404 を返す」と書く(design.md 492行)。ほかの利用者宛てのお知らせ、取り下げたお知らせ、表示を終える日を過ぎたお知らせを、ID で開けないことを確かめるテストが無い。タスク2.13 のテストは、一覧と数とログインしていない人のお知らせから外すことだけを確かめる(要件10.2、10.5) | タスク2.13 に `notice_integration_test.go` の「自分宛てでないお知らせと、取り下げたお知らせと、表示を終える日を過ぎたお知らせの中身は見つからない誤りを返す」を、タスク3.4 に `notices_test.go` の「見つからない誤りを 404 にする」を足す |
| T1-1-5 | 中 | タスク3.2 | 取り消しと取り下げの受け口が、`Service` の誤りを 409 と 404 にして返すことを確かめるテストが無い。タスク7.6 の画面は 409 を受けて文を出し分けるが、そのテストは答えを決めた代わりで流すので、受け口が 409 を返さなくても失敗しない(要件7.4、10.6)。`scheduledAt` を日本時間に直し、答えで `+09:00` を付け直すこと(design の「データの形」、要件7.2)のテストも無い | タスク3.2 の「受入基準とテストの対応」に `announcements_test.go` の「取り消しと取り下げの、状態が合わない誤りを 409、見つからない誤りを 404 にする」と「`scheduledAt` を `+09:00` で返す」を足す |
| T1-1-6 | 低 | タスク2.5 | design の入力の確認の決まり「『選んだ利用者』は1人以上」(design.md 331行、要件3.2)を確かめるテストが無い | `validate_test.go` に「選んだ利用者が0人の入力を断る」を足す |
| T1-1-7 | 低 | タスク2.4 | `_要件:_` に 3.4 と 4.4 があるが、「受入基準とテストの対応」にこの2つを確かめるテストが無い(どちらもタスク2.10 が確かめる)。完了条件1と合わない | `_要件:_` から 3.4 と 4.4 を外すか、タスク2.4 で確かめるテストの名前を書く |
| T1-1-8 | 低 | タスク5.1 | `frontend/e2e/regression/regression.spec.ts` を直すと書くが、design の「Claude が変えるファイル」には無い(design は `fixtures.ts` `operations.ts` `baseline/requests.json` だけを挙げる)。直すのは 29行のコメントの「19の行き先」だけである | 直すのがコメントの数だけであることをタスクに書く |
| T1-1-9 | 低 | タスク1.1、実装のメモ「マイグレーションのテストの期待」 | V8 を足すと変わる期待の一覧が足りない。`TestChecksum_V1toV7` は、埋め込んだファイルの数を `flywayHistory` の長さと比べる(`migrate_test.go` 23-24行)。メモは `flywayHistory` を変えないと書くので、期待の値でなく比べ方を直すことになる。同じファイルの 100-101行(`V8__unknown.sql`)と 129-137行(`flywayHistory[:6]`、`Pending [7]`)と、`migrate_integration_test.go` の `V8__create_next_table.sql` `assertAppliesOnlyV8` `rows[7]` も、V8 を足すと変わる。実装のときにテストの失敗で分かる | 一覧にこれらを足し、`TestChecksum_V1toV7` は V1〜V7 の分だけを `flywayHistory` と比べる形に直すと書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|
| T1-1-10 | design | 低 | 変わる | design.md 493行(`POST /api/notices/{id}/read`)、509行 | 既読の記録の経路が、その利用者に出せるお知らせかを確かめるかどうかと、無い ID のときの答えが書かれていない。`GET /api/notices/{id}` は出せないお知らせに 404 を返すと書くが、既読の経路は 204 を返すとだけ書く。読んだ数は `notice_reads` の行の数なので(509行)、自分宛てでない送信の ID で呼ぶと、その送信の読んだ数が増える(要件11.4)。ID は UUID で、自分宛てでない送信の ID は利用者に渡らない | 既読の経路も、出せないお知らせと無い ID に 404 を返すと書くか、確かめないと決めた理由を書く |

- 往復: 1回目 / 高0 中5 低4

## サイクル1 往復2(2026-12-17)

### 審査の範囲

範囲: 差分

- タスク1.1 と実装のメモ「マイグレーションのテストの期待」: 差分で、直す期待の一覧を書き直した。一覧が挙げるテスト(`migrate_test.go` `migrate_integration_test.go` `backend/cmd/keirekipro/main_test.go`)を開き、`allVersions` と `flywayHistory` を使うほかの期待も見た
- タスク2.11: 差分でテストと `_要件:_`(4.1、11.3)を足した。design.md の Dispatcher の節(257行、417行、425-429行)と requirements.md の要件4.1、7.7、7.8、11.3 を見た。偽の `Mailer` を作るタスク2.1 との並びも見た
- タスク2.13、3.4: 差分で「見つからない誤り」のテストと `_要件:_` の 10.2 を足した。design.md 492行と requirements.md の要件10.2 を見た
- タスク3.2: 差分でテストと `_要件:_`(7.2、7.4、10.6)を足した。design.md 321-322行、772行、879行と requirements.md の要件7.2、7.4、10.6 を見た
- タスク6.2: 差分で、テストを新しく作ると書き直した。`frontend/src/pages/__tests__/` と、同じタスクの「完了の確かめ方」と「受入基準とテストの対応」を見た
- タスク10.2、11.3、実装のメモ「PR の本文」: 差分で `Closes #444` の扱いを足した。`/ship-it` と `close-linked-issues.yaml` と、止まる前のフックと、先例の PR #1116 を見た。実装のメモの「2回目の PR の保留の条件の確かめ方」との食い違いが無いかも見た
- タスク2.1、3.5、7.6、10.3、実装のメモの「大きなまとまり」: 差分は言い回しの直しだけで、作るものと確かめ方は変わっていない。影響を受ける箇所は無い
- 却下された T1-1-10: 所有者が決めたことで、理由に事実の誤りは無い。もう一度出さない

### 実ファイルで確かめた文

- タスク1.1 の3「直す期待は、`migrate_test.go` の `allVersions`、`TestRun_ValidateOnly_UnknownVersion` が足す知らない版、『V7 が未適用のとき』の履歴と `Pending` と、`migrate_integration_test.go` の `withNextMigration` が仮に足す版と `assertAppliesOnlyV8` と、`main_test.go` の `TestMigrate_PreparesDatabaseForApp` の版の一覧である」: `backend/internal/platform/migrate/migrate_test.go` 15行、98-109行、127-145行、150-168行、171-215行、`migrate_integration_test.go` 15-26行、49-57行、60-103行、`backend/cmd/keirekipro/main_test.go` 422-431行、444行、457行 / 挙げた期待はどれもあった。V8 を足すと失敗する期待が、挙げたもののほかに5つあり、食い違っていた(T1-2-1)
- タスク1.1 の4「`TestChecksum_V1toV7` は、埋め込んだファイルの数を `flywayHistory` の長さと比べている」: `migrate_test.go` 23-24行 / 合っていた
- タスク6.2「今は2つの画面を描くテストが無い」: `frontend/src/pages/__tests__/` は `Maintenance.test.tsx` だけ / 合っていた
- 実装のメモ「`/ship-it` は、PR の本文に `Closes` を必ず書くと決めている」: `.claude/skills/ship-it/SKILL.md` 121行 / 合っていた
- 実装のメモ「frontend-modernization の途中の PR #1116 と同じく、途中の PR の本文に `Closes` を書かない」: PR #1116 の本文(`Spec:` と `Refs: #1110` があり、`Closes` が無く、「Issue を閉じる行を書いていません」と書く)、`.kiro/specs/frontend-modernization/tasks.md` 551行 / 合っていた
- 実装のメモ「`close-linked-issues.yaml` は、`Refs:` だけに書いた Issue を閉じずに、開いたままであることを知らせる」: `.github/workflows/close-linked-issues.yaml` 8-11行 / 合っていた
- 実装のメモ「1回目の PR のマージのあと、`/ship-it` は、tasks.md にタスクが残り Issue #444 が開いているので、`/start #444` を案内する」: `.claude/skills/ship-it/SKILL.md` 440-451行。`Closes` の行が無い PR をマージのあとに止めないことは `.claude/hooks/check-ship-watch-before-stop.sh` 105行と、そのテストの「Closes の行が無いPRは、マージ後に通す」 / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `internal/platform/migrate` と `cmd/keirekipro` の今あるテスト(期待を直す) | 今ある(1.1 で直す) | 1.1 | 同じタスク |
| 答えを決められる偽の `Mailer`、時刻を決めた関数、利用者を作る関数 | 2.1 | 2.11(足した6つのテスト) | 前 |
| `notice_integration_test.go` の「見つからない誤りを返す」 | 2.13 | 2.13 | 同じタスク |
| 偽の `Service`(httpapi)と `announcements_test.go` の足した2つのテスト | 3.2 | 3.2 | 同じタスク |
| `notices_test.go` の「見つからない誤りを 404 にする」 | 3.4(偽の `Service` は 3.2) | 3.4 | 前 |
| `LandingPage.test.tsx` と `Login.test.tsx` | 6.2 | 6.2 | 同じタスク |
| PR の本文の `Closes #444` の有無の確かめ | 10.2、11.3(本文を読むだけ) | 10.2、11.3 | 同じタスク |

### 申告

**1. 1回目の PR の本文に `Closes #444` を書かず、Issue #444 を2回目の PR で閉じる** — タスク10.2、11.3、実装のメモ「PR の本文」

- Issue の記載: 無い
- 決めたこと: `/ship-it` は `Closes` を例外なく必須としているが、この spec の1回目の PR では書かない。Issue #444 は、2回目の PR(大きなまとまり11)のマージで閉じる
- 他にありえた選択肢: 大きなまとまり11のための Issue を分けて起票し、1回目の PR で #444 を閉じる
- 外れていた場合: 1回目の PR のマージのあと、`close-linked-issues.yaml` が #444 に「開いたまま」の知らせのコメントを付ける。2回目の PR が出るまで、#444 は開いたまま残り、Issue ごとの集計も出ない

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-2-1 | 中 | タスク1.1 の3と4 | 「直す期待は、…である」の一覧が、今あるテストと食い違う(T1-1-9 の直しの残り)。V8 を足し `flywayHistory` を7行のままにすると、一覧に無い次の期待も失敗する。(a) `migrate_test.go` 165行の `TestRun_ValidateOnly_BaselineRow` は、`flywayHistory` の7行の履歴で `Validated` が `allVersions` と同じで `Pending` が空であることを待つ。V8 のあとは `Validated` が V1〜V7、`Pending` が V8 になる。(b) `migrate_integration_test.go` 23行の `TestValidateOnly_FlywayWrittenHistory` も同じ。(c) `migrate_test.go` 203-209行の `TestRun_Apply_EmptyDatabase` は、適用のあとの履歴の行を `flywayHistory` から作った7行と比べる。V8 のあとは8行になる。(d) `migrate_integration_test.go` 53-57行の「Flyway が書いた履歴の続きとして V8 を適用する」は、`flywayHistory` の7行の履歴に仮の次の版を足したファイルを適用する。V8 のあとは V8 と V9 の2つが適用されるので、`assertAppliesOnlyV8` の版と行の数を直すだけでは通らない。(e) `backend/cmd/keirekipro/main_test.go` 430行の `assertMigrationLog(t, h, 7, 0)` と 444行の `assertMigrationLog(t, h, 0, 7)` は、確かめた版と適用した版の数を7と待つ。(a)(b)(d) は「V8 を含む形に直す」では通らず、`flywayHistory` の履歴では V8 が未適用になる形に直すことになる | 一覧に (a)〜(e) を足す。`flywayHistory` を履歴に書くテスト((a)(b)(d))は、`Validated` を始めの7つ、未適用か適用を V8(と仮の V9)にする形に直すと書く。(c) は始めの7行を `flywayHistory` と比べ、8行目が V8 であることを確かめる形に直すと書く。一覧を「`allVersions` か `flywayHistory` か版の数の7を使う期待のすべて」として、挙げたものを例にする書き方でもよい |
| T1-2-2 | 低 | タスク2.13 の「受入基準とテストの対応」 | 足した文「受入基準2のうち出せないお知らせを開けないことは」が、「要件9の受入基準2は…で確かめる。」の直後にあり、どの要件の受入基準2かが書かれていない。`_要件:_` と往復1の対応からは要件10の受入基準2である | 「要件10の受入基準2のうち」と書く |

### 前の段階への指摘

無し。

- 往復: 2回目 / 高0 中1 低1

## サイクル1 往復3(2026-12-17)

### 審査の範囲

範囲: 差分

- タスク1.1 の3と4、実装のメモ「マイグレーションのテストの期待」: 差分で、直す期待を4つの種類に分けて書き直した。`allVersions` と `flywayHistory` と `V1〜V7` で `backend/` の Go のファイルを検索し、使っているテストを1つずつ、4つの種類の文と照らした。実装のメモの「`flywayHistory` は変えない」と食い違わないことも見た
- タスク2.14: 差分は、括弧の中の説明を1つの文に出しただけで、テストと `_要件:_` は変わっていない。影響を受ける箇所は無い
- タスク9.1: 差分で「3つのファイルを」を足した。同じタスクが挙げるファイルの数と、`doc/CLAUDE.md` の読み直しの対象を見た
- タスク10.2、11.3、実装のメモ「入れ替えの前とあとを比べる E2E のテストの基準」: 差分は、テストの呼び名を design.md(53行、762行、766行、940行)と同じ呼び名にそろえただけで、作るものと確かめ方は変わっていない。tasks.md に古い呼び名の残りが無いことを検索で確かめた
- 却下された T1-1-10: 所有者が決めたことで、理由に事実の誤りは無い。もう一度出さない

### 実ファイルで確かめた文

- タスク1.1 の3「直す期待は、`allVersions` か `flywayHistory` を使う期待と、版の数の7を使う期待のすべてである」: `backend/internal/platform/migrate/migrate_test.go` 15行、23-26行、74行、87行、100行、120行、129-137行、155-166行、178行、204-213行、241-245行、`migrate_integration_test.go` 17-24行、38-46行、55行、86-100行、`backend/cmd/keirekipro/main_test.go` 430行、444行、457行 / 合っていた。4つの種類に名前の出ない `TestRun_ValidateOnly_WritesNothing` の「履歴の表が無いとき」(120行)と `TestRun_Apply_Concurrent`(241-245行)は、`allVersions` を使うので「すべて」に入る。`TestRun_ValidateOnly_ChecksumMismatch` と `TestRun_ValidateOnly_FailedRow` は、V8 が未適用でも同じ誤りを返すので、直さなくても通る
- タスク1.1 の3の1つ目「`TestRun_Apply_EmptyDatabase` と `TestApply_EmptyDBThenValidate` の始めと `TestMigrate_PreparesDatabaseForApp` の `assertMigrationLog(t, h, 0, 7)` と版の一覧は、空のデータベースに埋め込んだファイルを適用する」: `migrate_test.go` 171-215行、`migrate_integration_test.go` 31-47行、`main_test.go` 436-459行 / 合っていた
- タスク1.1 の3の2つ目「`TestRun_ValidateOnly_BaselineRow` と『V7 が未適用のとき』と `TestValidateOnly_FlywayWrittenHistory` は、Flyway が書いた V1〜V7 の履歴で `ValidateOnly` を動かす」: `migrate_test.go` 150-168行、`migrate_integration_test.go` 15-26行は合っていた。`migrate_test.go` 127-145行の「V7 が未適用のとき」は、129行で `flywayHistory[:6]`(V1〜V6)だけを履歴に書き、136行で `Pending` が `["7"]` であることを待つ / 食い違っていた(T1-3-1)
- タスク1.1 の3の3つ目「`TestRun_ValidateOnly_UnknownVersion` が知らない版を足し、`withNextMigration` が仮の版を足し、`assertAppliesOnlyV8` を Go 版の履歴の続きと Flyway が書いた履歴の続きの2つで使う」: `migrate_test.go` 98-109行、`migrate_integration_test.go` 49-57行、60-103行 / 合っていた
- タスク1.1 の3の4つ目「『履歴が合えば、表を変えずに0で終わる』の `assertMigrationLog(t, h, 7, 0)` は、起動のあとに履歴を確かめる」: `main_test.go` 409行、422-431行。データベースは 153-161行の `newDatabase` が入口の migrate の動きで作るので、V8 のあとは確かめた版が8になる / 合っていた
- タスク9.1「3つのファイルを `doc/CLAUDE.md` の『書き終えたら読み直すこと』で読み直す」: `doc/CLAUDE.md` 3行、9-11行(README と `doc/` の文書が対象) / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `internal/platform/migrate` と `cmd/keirekipro` の今あるテスト(期待を直す) | 今ある(1.1 で直す) | 1.1 | 同じタスク |
| `history_integration_test.go` の「送った記録を消す操作が Service に無い」 | 2.14 | 2.14 | 同じタスク |
| タスク9.1 の読み直し(`doc/CLAUDE.md` の決まり) | 今ある | 9.1 | 前 |
| 入れ替えの前とあとを比べる E2E のテスト(`regression.spec.ts`)と基準 `baseline/requests.json` | 今ある(基準は 10.3 と 11.3 で作り直す) | 10.2、11.3 | 前 |

### 申告

差分で新しく決めたことは無い。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-3-1 | 中 | タスク1.1 の3の2つ目の項目 | 「Flyway が書いた V1〜V7 の履歴で `ValidateOnly` を動かす期待」に `migrate_test.go` の「V7 が未適用のとき」を入れているが、このテストは V1〜V7 の履歴を書かない。`migrate_test.go` 129行は `flywayHistory[:6]`(V1〜V6)だけを書き、136行は `Validated` が V1〜V6、`Pending` が `["7"]` であることを待つ。V8 を足したあと、このテストの `Pending` は V7 と V8 の2つになる。本文の「履歴にある版を確かめ、V8 を未適用の版として返す形にする」のとおりに `Pending` を V8 だけにすると、テストは失敗する。履歴を V1〜V7 に変えて通す直し方をすると、未適用の版が2つあるときの確かめが `TestRun_ValidateOnly_BaselineRow` と同じ場面に変わる | 「V7 が未適用のとき」を2つ目の項目から外し、別の文にする。例: 「`migrate_test.go` の『V7 が未適用のとき』は、V1〜V6 の履歴のまま、`Pending` を V7 と V8 の2つにする」 |

### 前の段階への指摘

無し。

- 往復: 3回 / 未解決: 1件

## サイクル2 往復1(2026-12-17)

### 審査の範囲

範囲: 差分

- タスク1.1 の3の2つ目と3つ目の項目、実装のメモ「マイグレーションのテストの期待」: 差分で、「V7 が未適用のとき」を V1〜V7 の履歴の項目から外し、V1〜V6 の履歴の項目として足した(T1-3-1 の直し)。`flywayHistory[` と `[:6]` で `backend/` のテストを検索し、V1〜V6 の履歴を書くテストがほかに無いことを見た。3の始めの「すべてである」と、実装のメモの「`flywayHistory` は変えない」と食い違わないことも見た
- タスク3.5、4.1、10.2: 差分で、「マージのあとにすること」を Claude が PR の本文に書き、所有者が確かめる、と主語を分けた。タスク10.2 の本文と「受入基準とテストの対応」と照らした。確かめ方は変わっていない
- タスク5.3、6.2、10.3: 差分で「基準を作り直すタスク10.3の push で動く CI」と書き直した。タスク10.3 と実装のメモ「新しく書いた E2E のテストの完了条件4」と照らした。確かめる場所は変わっていない
- タスク7.2: 差分で、停止中の案内の文を書き直した。design.md 603行と画面案 `screens/01a-compose-initial.png` `01b-compose-both.png` と、design-response.md の D2-1-5(tasks で書くと記録した点)と照らした
- タスク10.2: 差分で、E2E のテストが失敗する理由を書き直した。`frontend/e2e/` を足す要求の経路で検索した
- 実装のメモ「PR の本文」: 差分で、`close-linked-issues.yaml` がコメントを付けると書き直した。ワークフローの冒頭の説明を見た
- タスク2.2、2.3(`_対象の部品:_` と `_依存:_` の並びの入れ替え)、2.6、2.13、4.2(言い回しの直し): 作るものと確かめ方と依存は変わっていない。影響を受ける箇所は無い
- 前のサイクルで却下された T1-1-10: 所有者が決めたことで、理由に事実の誤りは無い。もう一度出さない

### 実ファイルで確かめた文

- タスク1.1 の3の3つ目「`migrate_test.go` の『V7 が未適用のとき』は、Flyway が書いた V1〜V6 の履歴で `ValidateOnly` を動かす」: `backend/internal/platform/migrate/migrate_test.go` 127-145行(129行が `flywayHistory[:6]` を書き、136行が `Validated` を `allVersions[:6]`、`Pending` を `["7"]` と待つ) / 合っていた。V8 を足したあとは `Pending` が V7 と V8 の2つになるので、本文の直し方で通る
- タスク1.1 の3の2つ目「`TestRun_ValidateOnly_BaselineRow` と `TestValidateOnly_FlywayWrittenHistory` は、Flyway が書いた V1〜V7 の履歴で `ValidateOnly` を動かす」: `migrate_test.go` 150-168行(155行が `flywayHistory` の7行を書く)。`migrate_integration_test.go` は前の往復で 15-26行を確かめており、差分で変わっていない / 合っていた
- タスク7.2「サービス停止中の日時を指定すると再開後に配信されることの案内を、『日時を指定』のときだけ出す」: design.md 603行は出す条件を書かないが、画面案 `01a-compose-initial.png`(今すぐ配信。案内が無い)と `01b-compose-both.png`(日時を指定。案内がある)と、design-response.md 47行の D2-1-5(tasks で書く)のとおり / 合っていた
- タスク10.2「`baseline/requests.json` の基準には、読んでいない数の要求とお知らせの要求が無い」: `frontend/e2e/` を `unread-count` と `notices` で検索し、0件(`frontend/e2e/regression/baseline/requests.json` を含む) / 合っていた
- 実装のメモ「`close-linked-issues.yaml` は、`Refs:` だけに書いた Issue を閉じずに、その Issue に、開いたままであることを知らせるコメントを付ける」: `.github/workflows/close-linked-issues.yaml` 8-11行 / 合っていた
- タスク4.2「`sqs:ReceiveMessage` `sqs:DeleteMessage` `sqs:GetQueueUrl` を許す IAM のポリシーを足す」: design.md 451行、758行(今あるものの文ではないが、design と同じ3つの権限であることを見た) / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `internal/platform/migrate` と `cmd/keirekipro` の今あるテスト(期待を直す) | 今ある(1.1 で直す) | 1.1 | 同じタスク |
| 送り始めの処理(タスク2.13 のテストで使うお知らせを作る) | 2.10 | 2.13 | 前 |
| PR の本文の「マージのあとにすること」の手順 | 10.2 | 2.12、3.5、4.1、4.2(本番で所有者が確かめる) | 後ろ。ただし、手順は本番で動かす手の確かめで、どのタスクの「完了の確かめ方」にも入っていない。前のサイクルから変わっておらず、指摘にしない |
| 入れ替えの前とあとを比べる E2E のテストと、作り直した基準 `baseline/requests.json` | 今ある(基準は 10.3 で作り直す) | 5.3、6.2 | 後ろ。ただし、5.3 と 6.2 の「完了の確かめ方」は `playwright test --list` と vitest で、E2E のテストは CI でしか流れない(実装のメモ「E2E のテスト」)。前のサイクルから変わっておらず、指摘にしない |

### 申告

差分で新しく決めたことは無い。

### 指摘

無し。

### 前の段階への指摘

無し。

- 往復: 1回で収束 / 未解決: 0件
