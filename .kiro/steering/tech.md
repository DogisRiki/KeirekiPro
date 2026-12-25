# 技術スタック

## アーキテクチャ

- **backend**: Go。Go で標準的な、機能のまとまりごとのパッケージ
  (`internal/announcement` / `internal/auth` / `internal/contact` / `internal/resume` / `internal/users` と、機能によらない部品の `internal/platform`)に分ける。
  依存の向きは golangci-lint の depguard で機械強制される
- **frontend**: React SPA(TypeScript / Vite)。bulletproof-react型のfeature-first構成。
  境界(feature間参照の禁止等)はoxlintで機械強制される
- **インフラ**: AWS。Terraformで管理(`terraform/modules/` + `terraform/environments/prod/`)。
  `terraform apply` は人間がGitHub Actions経由でのみ実行する

## コア技術

| 領域 | 技術 |
|---|---|
| backend | Go / net/http / make |
| frontend | React 19 / TypeScript 7系 / Vite / Node 26 / pnpm(`package.json` の `packageManager` で版を固定) |
| DB | PostgreSQL 17系(マイグレーションは、アプリの起動の前に `keirekipro migrate` が管理者の利用者で適用し、アプリは表の読み書きだけができる利用者でつなぐ) |
| キャッシュ | Redis(トークン失効管理等) |
| オブジェクトストレージ | S3(開発環境はLocalStackでS3/SES/Secrets Managerをエミュレート。MinIOではない) |

正確なバージョンは `backend/go.mod` と `frontend/package.json` が正。
steeringには転記しない(更新のたびに乖離するため)。

## パターンを規定する主要ライブラリ

### backend

- **oapi-codegen**: HTTP の受け口の型と経路を、仕様書 `backend/api/openapi.yaml` から生成する。
  受け口を変えるときは仕様書を先に直す
- **pgx + sqlc**(ORMではない): 問い合わせは `backend/db/queries/*.sql` に SQL で書き、sqlc が Go のコードを生成する
- **表の形の履歴**: 自前の部品 `internal/platform/migrate` が、起動のときに `backend/db/migrations/` の
  SQL を版の順に適用する。履歴の表は `flyway_schema_history` の形を引き継いでいる
- **go-webauthn**: パスキーの登録とログインの応答を確かめる。RP ID は画面の URL(`App.FrontendBaseURL`)のホスト名で、
  変えると登録済みのパスキーがすべて使えなくなる
- **golang-jwt + bcrypt**: 認証はステートレスJWT(セッションではない)。
  アクセストークン10分・リフレッシュトークン7日。CSRFはCookieベースで併用
- **html/template + chromedp**: PDF出力は、HTML のひな形を Headless Chromium で PDF にする
  (Noto Sans JP / Noto Serif JP埋め込み)。Markdown とメールのひな形は text/template
- **AWS SDK for Go v2**: S3 / SES / Secrets Manager
- **go-redis**: Redis
- **log/slog**: JSON のログ

### frontend

- **MUI + Emotion**: UIキット
- **TanStack Query**(サーバー状態)と、`src/lib/store.ts` の `createStore` で作る自前の状態の置き場(クライアント状態)の分離が規約。
  サーバー状態をストアに写さない。フォーム状態はコンポーネントローカル
  (zod・フォームライブラリは不使用)
- **orval**(開発のときだけ使う道具): backend とやり取りするデータの型と、要求を送る関数と TanStack Query の関数を、
  仕様書 `backend/api/openapi.yaml` から `frontend/src/lib/api/generated/` に生成する。
  仕様書を変えたら `pnpm run generate:api` で作り直し、作り直したファイルを同じ PR に入れる。
  生成したファイルに手でコードを書かない。仕様書が backend の実際の答えと食い違うと分かったら、
  仕様書を直さずに止まって所有者に報告する(手順の詳細は `frontend/CLAUDE.md`)
- **apiClient**(`frontend/src/lib/apiClient.ts`): fetch を包んだ自前の共通の部品。生成した関数はこれを通して要求を送る。
  CSRF の対策のヘッダの付与と、401 のときのトークンの取り直しを受け持つ
- **dayjs**

## テスト

| 対象 | ツール | 方針 |
|---|---|---|
| backend単体 | go test(`-race`) | 対象と同じパッケージの `<対象>_test.go` に置く |
| backend結合 | testcontainers-go(Postgres / Redis)+ dind | `<対象>_integration_test.go` で実物のPostgres/Redisに対して検証 |
| backendアーキテクチャ | golangci-lint の depguard | パッケージの依存の向きを `make check` で強制 |
| frontend単体 | Vitest + Testing Library + happy-dom | `__tests__/` にコロケーション |
| E2E | Playwright | ビルド成果物を `vite preview` で配信。バックエンド無しで検証できる範囲に限定 |
| ミューテーション | Gremlins(backend)/ Stryker(frontend) | 週次レポート。backend は、PR で変えた箇所の変異テストも CI で流す。frontend は、週次の測定の結果から Claude が週に1回、多くても20か所を選んでテストを足す(ワークフロー `weekly-mutation-tests.yaml`) |
| CI の速さ | GitHub Actions の実行時間 | 週に1回、PR か main への push で動く検査の時間を読み、遅い検査があれば Claude が原因を1つ直す PR を作る(ワークフロー `weekly-ci-speedup.yaml`)。時間と、直せなかった理由は、Issue「週1回の、遅い検査の直しの記録」に残す |

テストの完全性: 新規テストは対象コードを一時的に壊して赤くなることを確認してから戻す。
Claude は、壊して確かめるときに、次のとおりにする。

- Claude は、新しいテスト1件につき、テストの対象のコードを1か所だけ壊す。Claude は、Issue が求めていないテストを足して、壊す箇所を増やさない
- Claude は、壊すたびに、そのテストだけを名前で選んで流す。テストのファイルの全部の場合は流さない
- テストのファイルが場合を名前で選んで流せないときは、Claude は、壊して確かめる前に、場合の名前で選んで流せる仕組みをそのファイルに足す。シェルのテストでは、環境変数 `KP_TEST_CASE` に場合の名前が入っているときに、その名前の場合だけを流す形にする。選べないまま流すと、Claude は1件を確かめるたびに全部の場合を流すことになる。Issue #465 では、147件で1回に約5分半かかる全部の場合を、足したテストの確かめのたびに流した
- Claude は、壊したコードを、壊し方ごとに作業フォルダの外の別の写しに作り、作業フォルダの実装のファイルを書き換えない。止めたつもりの実行が裏で残ると、作業フォルダの実装を書き換え続けるためである(Issue #465 で起きた)
  - シェルのスクリプト: Claude は、スクリプトとそのテストのフォルダを scratchpad に写し、写しを壊して、写しのテストを `perl .claude/scripts/parallel/run-copies.pl` で流す。このスクリプトは、写しごとに時間の上限(既定300秒)を付け、標準入力を空にし、上限に達した写しを子と孫のプロセスまで止める。Issue #465 では、標準入力を待つコマンドを足した写しが止まり、Claude は約2時間待ち続けた。使い方はスクリプトの先頭に書いてある
  - コンテナで流すテスト(backend と frontend): `run-check.sh` は git の作業フォルダの最上位を読み込むので、Claude は scratchpad に `git worktree add --detach <写し> HEAD` で写しを作り、まだコミットしていない変更を写しに写してから壊し、写しの最上位で `run-check.sh` を呼ぶ。終わったら `git worktree remove --force <写し>` で消す
- Claude は、写しごとの実行を同時に流す。同時に流す数は10までにする。31本を同時に流したときは PC が重くなり、時間切れを確かめる別のテストまで落ちた。コンテナで流すテストは、`run-check.sh` が同時に動かす数を `keirekipro.parallelSlots` までに抑える
- Claude は、`run-copies.pl` を前面の Bash で、Bash の `timeout` を 600000 にして流す。写しは全部が同時に流れるので、`run-copies.pl` は写しごとの上限と止めるまでの数秒で必ず終わり、Claude は結果を受け取るまで止まらずに済む
- Claude は、そのほかの2分を超えそうな実行を Bash の `run_in_background` で流す。前面の Bash は10分で打ち切られ、それまでの時間が無駄になるためである。前面で流すテストには、Bash の `timeout` を付ける
- Claude は、裏の実行の終わりを、期限の無いループ(`until ...; do sleep ...; done`)で待たない。裏の実行は終わったときにしか Claude を起こさないので、止まった実行を期限の無いループで待つと、Claude は所有者が声をかけるまで待ち続ける。待つときは、`timeout <秒>` か Monitor の `timeout_ms` で期限を付け、期限に達したら止まったものとして調べる
- Claude は、裏の実行の進み具合を、終わった数ではなく、まだ動いているプロセスがいつ始まったか(`ps` の開始の時刻)で見る。Issue #465 では、終わった数だけを見て、2時間前から止まっている写しに気づかなかった
- Claude は、流す前に作業フォルダの実装のファイルの中身を控え、流したあとに控えと同じかを比べる。裏で流した実行を止めたときは、本当に止まったことを `ps` で確かめてから進む。Windows では、止めたつもりの実行の子のプロセスが残ることがあるためである

`t.Skip` / `.skip` / `.only` / `@ts-ignore` / インラインlint無効化(`//nolint` など)は禁止(escape-hatchチェックが検知)。

## 品質基準

- カバレッジ閾値は「一度上げたら下げない」ラチェット運用。現在値は
  `backend/.testcoverage.yml`(go-test-coverage)と `frontend/vite.config.ts`(v8)が正
- backend: gofumpt と goimports(フォーマット)・golangci-lint(静的解析と依存の向き)・テスト・カバレッジの下限を `make check` で一括実行
- frontend: oxlint(lint。型を使う決まりも動かす)+ oxfmt(書式と読み込みの行の並べ替え)。アサーションの無いテストはlintで拒否される

## 開発環境

すべてDocker Compose(`compose.yaml`)のコンテナ内で実行する。
サービス: `backend` / `api-docs`(APIの説明画面)/ `frontend` / `terraform` / `db`(PostgreSQL)/ `redis` /
`localstack` / `dind`(testcontainers-go用のDockerデーモン)。起動は `bash start-dev.sh`。
backend は、コードが変わると `docker/backend/dev-server.sh` が組み立て直し、マイグレーションを適用してから起動し直す。

品質ゲートのコマンドは `/verify-frontend` `/verify-backend` `/verify-terraform` の
各スキルの「Steps」が正。

## 主要な技術的意思決定

1. **認証はステートレスJWT**: セッションを持たず、失効管理はRedisで行う
2. **問い合わせはSQLで書く**: ORMを使わず、`backend/db/queries/` の SQL から sqlc で
   Go のコードを生成する。HTTP の受け口も仕様書から生成し、手書きの変換を減らす
3. **PDFはサーバーサイド生成**: クライアント生成にせず、テンプレートで出力品質を管理する
4. **依存の版の宣言を承認の対象から外す**: backendの依存の版は `go.mod` に書き、
   `go.sum` に検査の値を残す。どちらも純粋な宣言なので機械検査(脆弱性・クールダウン)で
   代替でき、品質チェックとコード生成の設定(`backend/Makefile` など)の変更だけを人間承認に残せる。
   例外として、本番で動く部品の深刻度が high か critical の脆弱性の警告が示す最初の修正版は、
   公開から72時間待たずに入れられる。そのときは `dependency-cooldown` が、悪意のある部品の
   一覧と署名した者を確かめ、PRに記録のコメントを残したうえで、所有者の承認を求める。
   入れた版は週次監査が一覧にして所有者に届ける
5. **DBマイグレーションはexpand-contract**: 後方互換を保つ2段階変更。expandとcontractを
   同一PRに入れない。マイグレーションPRは人間承認ゲートを通る
6. **チェックツールのバージョン固定**: checkov等は無断更新で新ルールが有効になり
   全PRが赤くなるため、明示的な版で固定する(tflint は digest も)。更新は Dependabot の
   PRで届き(checkov は `docker/terraform/requirements.txt` の pip レーン、tflint は docker
   レーンのまとめPRから外した個別のPR)、増えた指摘はそのPRの terraform-static が赤で示す。
   tflint は ghcr.io にあり Dependabot の既定の待ち期間(公開から3日)が効かないため、
   GitHub のリリースの公開から72時間経つまで自動マージを予約しない(`dependabot-auto-merge.yaml`)
7. **アプリのコードの脆弱性の審査は、必須の検査の中で CI の Claude が行う**: アプリのコードを
   変えた PR では、必須の検査 `vuln-review` の中で、CI の Claude が審査役(`vuln-reviewer`)の
   指示で、変更が関わる API の処理の全体を読んで審査する。その PR が作った脆弱性か、前からあったかを
   決められない脆弱性が残っていれば赤にし、前からあった脆弱性だけなら通す。
   API の仕様書から生成したコードで型の名前か並び順だけが変わった箇所では、その型を使う API を読まない。
   大きい差分は受け持ちに分けて審査し、審査が済まなかった受け持ちだけを、同じ検査の中で2回まで審査し直す。
   PR のコードは git の中身として読むだけで動かさず、Claude には読む道具だけを渡し、GitHub の
   トークンを渡さない。指摘は、非公開のリポジトリ `KeirekiPro-vuln-findings` にだけ、1件につき1つの
   Issue で書く。開発者は、その Issue を閉じて誤りの指摘を取り下げるか、ラベルを付けて「前からあった」に
   直す。CI は、Claude を動かさずに、操作と突き合わせて判定し直す。取り下げは、指摘の場所と根拠の場所の
   コードが変わるまで効く。
   PR が非公開の Issue の脆弱性を直すときは、同じ審査で、その脆弱性が残っていないかも判定する。
   Claude が作業の途中で見つけた脆弱性と、週1回のテスト足しが見つけた脆弱性も、同じリポジトリの
   Issue にする。直した PR がマージされると、ワークフロー Close Vulnerability Issues が、審査の結果を読んで
   Issue を閉じる。
   審査の要否と結果の照合は、PR の今のアプリのコード(`vuln-review-app-tree.pl` が作る木)で決める。
   秘密の値が渡らないほかのリポジトリのブランチの PR と Dependabot の PR は、検査の中では審査せず
   赤にし、所有者がワークフロー Vulnerability Review CI を PR の番号で動かして審査する
