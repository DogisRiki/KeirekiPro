# タスク

この spec のタスクは、design.md の「移行」の節の「段階ごとの PR」に合わせて、大タスク1つを PR 1つに当てる。大タスク1は PR 2-1、大タスク2は PR 2-2、大タスク3は PR 2-3、大タスク4は PR 2-4、大タスク5は PR 2-5、大タスク6は PR 4-1、大タスク7は PR 4-2、大タスク8は PR 4-3 である。大タスク9は段階5の確認と記録、大タスク10から14は段階6の PR 6-1 から 6-5 である。

大タスク15は PR 2-6 である。大タスク15は、大タスク4の PR が main に入ったあとに足したタスクなので、番号が最後になっている。Claude は、大タスク15を大タスク5より先に行う。そのため、大タスク15は、この一覧の大タスク4と大タスク5の間に置いてある。

大タスク16は、大タスク3の PR 2-3 が main に入ったあとに、所有者が、変えた動きの一覧を決める要件9と、PDF と Markdown の出力の見た目を決める要件10の直しを承認し、Claude が設計の「pdfcmp」と「changed-behaviors.yaml」の節を直したために足したタスクである。大タスク16の PR は、PR 2-3 で main に入れた PDF の比べ方と、比べるデータと、変えた動きの一覧を、直した要件と設計に合わせる。design.md の「段階ごとの PR」の表には、大タスク16の PR の行が無い。大タスク16の PR が変えるファイルは、`backend/compat/` の下のファイルと progress.md だけなので、所有者の承認は要らない。Claude は、大タスク16を、出力のまとまりの spec の実装と大タスク6より先に行う。出力のまとまりの spec は、大タスク16で直した PDF の比べ方と、足したデータを使うためである。そのため、大タスク16は、この一覧の大タスク5と大タスク6の間に置いてある。

段階3の機能のまとまりの Go 版は、まとまりの spec で作るので、この tasks.md には無い。

この spec の進め方は、末尾の「実装のメモ」に書いてある。

- [x] 1. ゲート設定を Go 版に対応させる(PR 2-1)
- [x] 1.1 run-check.sh に領域 backend-go を足す

  Claude は、`.claude/scripts/parallel/run-check.sh` に領域 `backend-go` を足す。`run-check.sh` は、領域が `backend-go` のときは、compose のサービス `backend-go` で1回きりのコンテナを作り、dind を起こし、リポジトリの最上位を読み取り専用で `/repo` に差し込み、環境変数 `KEIREKIPRO_REPO_ROOT=/repo` を渡す。この領域の最後の検査は `make check` である。`run-check.sh` は、`make check` が通ったときだけ、Go 版の品質チェックを動かした記録を書く。
  - 完了の確かめ方: `bash .claude/scripts/parallel/tests/test-run-check.sh` が、足した場合を含めて成功する
  - 受入基準とテストの対応: 要件3の受入基準2(どの OS でも1つのコマンドで Go 版の品質チェックを動かせる)は、`test-run-check.sh` の「backend-go の領域を受け付ける」「backend-go の make check が通ったときだけ記録を書く」「backend-go で dind を起こす」「backend-go に /repo を読み取り専用で差し込む」の場合で確かめる
  - _要件: 3.2_

- [x] 1.2 作業を終えるときの確認のフックで、Java 版と Go 版の記録を分ける

  Claude は、`.claude/hooks/check-verify-before-stop.sh` とそのテストの完成版を、置き場(実装のメモの「置き場」)に作る。このフックは、変わったファイルを、design.md の「CI の仕事」の見分け `backend_java` と `backend_go` と同じ形で分け、Java 版のファイルが変わったときは Java 版の記録を、Go 版のファイルが変わったときは Go 版の記録を求める。マイグレーションのファイルが変わったときは、両方の記録を求める。
  - 完了の確かめ方: 検査用の写しで、`.claude/hooks/tests/test-check-verify-before-stop.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準2(Go 版の品質チェックの記録)は、`test-check-verify-before-stop.sh` の「Go 版のファイルだけが変わったときは Go 版の記録で止めない」「Java 版のファイルだけが変わったときは Java 版の記録を求める」「マイグレーションのファイルが変わったときは両方の記録を求める」の場合で確かめる
  - _要件: 3.2_
  - _依存: 1.1_

- [x] 1.3 verify のスキルに Go 版の手順を足す

  Claude は、`.claude/skills/verify-backend/SKILL.md` と `verify-all` のスキルに、Go 版のファイルが変わったときに `bash .claude/scripts/parallel/run-check.sh backend-go make check` を動かす手順を足す。Java 版の手順は変えない。
  - 完了の確かめ方: 2つのスキルの本文に、Go 版のファイルの見分け方と、領域 `backend-go` で `make check` を動かす手順がある
  - 受入基準とテストの対応: 要件3の受入基準2(決まった1つのコマンド)は、スキルの本文を読み、領域 `backend-go` のコマンドが1つだけ書かれていることで確かめる。スキルは文書なので、テストは無い
  - _要件: 3.2_
  - _依存: 1.1_

- [x] 1.4 backend-test の判定のスクリプトを作る (並行可)

  Claude は、`.github/scripts/backend-test-verdict.sh` とそのテスト `.github/scripts/tests/test-backend-test-verdict.sh` を、置き場に作る。このスクリプトは、3つの見分け(`backend_java` `backend_go` `backend_compat`)と3つの仕事の結果を受け取り、見分けが当たった仕事の結果が `success` でないとき、または見分けが当たったのに飛ばされた仕事があるときに失敗する。テストは、環境変数 `KP_TEST_CASE` に場合の名前を入れれば、その場合だけを流せる。
  - 完了の確かめ方: 検査用の写しで、`test-backend-test-verdict.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準4(飛ばされたままマージされない)は「見分けが当たった仕事が skipped なら失敗する」の場合で、要件4の受入基準7と要件13の受入基準6(Java 版と Go 版を比べる検査が通らない PR は main に入らない)は「backend-compat が failure なら失敗する」の場合で、要件3の受入基準5(Go のファイルが無い間は Java 版の結果だけで決まる)は「backend_go と backend_compat が当たらず backend-java が success なら成功する」の場合で確かめる
  - _要件: 3.4, 3.5, 4.7, 13.6_
  - _対象の部品: CI の仕事_

- [x] 1.5 ci.yaml の backend の仕事を3つに分け、まとめの仕事で判定する

  Claude は、`.github/workflows/ci.yaml` の完成版を置き場に作る。完成版で変えるものは、次の4つである。

    - 見分け: `detect-changes` は見分け `backend_java` `backend_go` `backend_compat` を出す。`backend_java` と `backend_go` に当たるファイルの形は、design.md の「CI の仕事」の一覧のとおりにし、`backend_go` には `backend/assets/**` を含める。`backend_go` は、検査するコミットに `backend/go.mod` があるときだけ当たる。マイグレーションのファイルの変更は、3つの見分けのすべてに当たる。`backend_compat` は、検査するコミットに `backend/compat/` のフォルダがあり、変わったファイルが `backend_java` か `backend_go` か `backend/compat/**` に当たるときに当たる。
    - 4つの仕事の中身: 仕事は、`backend-java` と `backend-go` と `backend-compat` と `backend-test` の4つにする。`backend-java` は、今の `backend-test` の手順を動かす。`backend-go` は、`actions/setup-go` と版を固定した golangci-lint で `make check` を動かす。`backend-go` は、PR では、リポジトリの履歴のすべてを `fetch-depth: 0` で取得してから、`make mutation-diff BASE=origin/${{ github.base_ref }}` も動かす。`backend-compat` は、poppler-utils を入れて `make compat` と `make compat-cross` を動かし、違いの報告を成果物に残す。`backend-test` は、`if: always()` を付けて、タスク1.4の `backend-test-verdict.sh` を呼ぶ。
    - 権限と動く時: 4つの仕事に与える権限は、`contents: read` に限る。4つの仕事は、`pull_request` と、main への `push` で動く。
    - `docker-smoke`: `docker-smoke` には、`docker/backend-go/Dockerfile.prod` を組み立ての文脈 `./backend` で組み立てる分岐を足す。
  - 完了の確かめ方: 検査用の写しで、`docker run --rm -v "<写し>:/repo" -w /repo rhysd/actionlint:1.7.12 -color` と `bash .github/scripts/check-action-pinning.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準2(CI で Go 版の品質チェックが必ず動く)と要件4の受入基準7(main への push でも Java 版と Go 版を比べる検査が動く)は、actionlint が通る ci.yaml を読み、見分けと仕事の条件と `on:` の組を確かめる。判定の中身は、1.4 の `test-backend-test-verdict.sh` で確かめる
  - _要件: 3.1, 3.2, 3.4, 4.7, 13.6_
  - _依存: 1.4_

- [x] 1.6 CodeQL の Go の組み立て方を決める (並行可)

  Claude は、`.github/codeql/languages.tsv` の Go の行を、組み立て方 `manual`、組み立てのコマンド `cd backend && go build ./...` にした完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`.github/scripts/tests/test-detect-codeql-languages.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(ソースコードの脆弱性の診断)は、`test-detect-codeql-languages.sh` に足す「Go のファイルを含む変更で go の行を manual で選ぶ」の場合で確かめる
  - _要件: 3.1_
  - _対象の部品: CodeQL とイメージの検査と組み立てて動かす検査_

- [x] 1.7 index.golang.org から gomod の部品の公開の時刻を読む部品を作り、公開の時刻の検査につなぐ

  Claude は、`.github/scripts/lib-gomod-index.sh` とそのテストを置き場に作る。この部品は、index.golang.org の索引を、検査の時刻の73時間前から1度だけ読み、モジュールと版の組ごとに初めて取り込まれた時刻を返す。この部品は、design.md の「Dependabot と公開の時刻の検査と脆弱性の直し」のとおり、73時間を4時間ずつの区間に分けて区間を同時に読み、区間の中は `since` で順に読む。proxy.golang.org の `.info` の時刻は使わない。Claude は、`check-dependency-cooldown.sh` と、そこから呼ぶ `cooldown-check-*.sh` と `cooldown-match-alerts.sh` を、gomod の部品に対応させる。
  - 完了の確かめ方: 検査用の写しで、`test-lib-gomod-index.sh`、`test-check-dependency-cooldown.sh`、`test-cooldown-match-alerts.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(公開から72時間たっていない部品を止める)は、`test-lib-gomod-index.sh` の「72時間より新しい組を新しいと返す」「72時間より古い組を古いと返す」「索引を1度だけ読む」の場合と、`test-check-dependency-cooldown.sh` に足す「gomod の部品が新しければ止める」の場合で確かめる
  - _要件: 3.1_

- [x] 1.8 Dependabot の PR の公開の時刻の検査を gomod に対応させる

  Claude は、`.github/scripts/check-release-age.sh` を、タスク1.7で作る `lib-gomod-index.sh` で gomod の部品の公開の時刻を調べる形にした完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`test-check-release-age.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(公開から72時間たっていない部品を止める)は、`test-check-release-age.sh` に足す「gomod の版が72時間より新しければ止める」「gomod の版が古ければ通す」の場合で確かめる
  - _要件: 3.1_

- [x] 1.9 承認の対象と守る対象と escape-hatch の検知を Go に対応させる (並行可)

  Claude は、`.github/scripts/check-dependency-additions.sh` の承認の対象に `backend/Makefile` `backend/.golangci.yml` `backend/.testcoverage.yml` `backend/.gremlins.yaml` `backend/api/oapi-codegen.yaml` `backend/sqlc.yaml` を足す。Claude は、`.github/CODEOWNERS` に同じ6つのファイルを足す。Claude は、`.github/scripts/check-escape-hatches.sh` に、Go のテストの飛ばし(`t.Skip` `t.SkipNow` `t.Skipf`)と `//nolint` の追加を見つける形を足し、同じ6つのファイルを、所有者の承認があれば通るゲート隣接ファイルの一覧に足す。`check-escape-hatches.sh` は、`.testcoverage.yml` に除外を足す変更を、ゲート隣接ファイルの扱いで、所有者の承認が無ければ止める。Claude は、`check-dependency-additions.sh` と `CODEOWNERS` と `check-escape-hatches.sh` の完成版と、2つのスクリプトのテストを、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`test-check-dependency-additions.sh` と `test-check-escape-hatches.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準3(Go 版の合格の基準を緩くしない)は、`test-check-dependency-additions.sh` に足す「.testcoverage.yml の変更を承認の対象にする」の場合と、`test-check-escape-hatches.sh` に足す「t.Skip の追加を見つける」「nolint の追加を見つける」「.testcoverage.yml の変更は所有者の承認が無ければ失敗する」「.testcoverage.yml を新しく作る変更は所有者の承認があれば通る」の場合で確かめる
  - _要件: 3.3_
  - _対象の部品: Makefile、.golangci.yml と .testcoverage.yml と .gremlins.yaml_

- [x] 1.10 所有者に置いてもらい、ゲート設定のテストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、`.github/scripts/tests/` と `.claude/scripts/parallel/tests/` と `.claude/hooks/tests/` のテストを Linux のコンテナで流し、shellcheck v0.11.0 をすべての `.sh` に流す。この PR には、この spec の文書(spec.json、requirements.md、design.md、research.md、tasks.md、reviews/)を入れる。Claude は、作業フォルダの `backend/api/openapi.yaml` を `.kiro/specs/backend-go-replacement/openapi.yaml` に移し、この PR に入れる。Claude は、仕様書を `backend/api/` に置く変更を、仕様書からコードを生成する設定を作るタスク2.2と同じ PR に入れる。仕様書と、仕様書から生成したコードが、別々の PR に分かれて食い違わないようにするためである。Claude は、PR 2-2 を、main から作る新しいブランチで進める。そのため、git で管理していない仕様書は、今の作業フォルダが片付けられると失われる。
  - 完了の確かめ方: すべてのテストと shellcheck と actionlint が成功し、PR の本文に `Spec: .kiro/specs/backend-go-replacement` と `Refs: #445` と、「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄がある
  - 受入基準とテストの対応: 要件1の受入基準2(PR の本文の2つの行)と要件7の受入基準3(承認が要る理由と本番で起きること)は、テストでなく、`gh pr view` で読んだ PR の本文で確かめる。要件3の受入基準5(Go 版のコードは、Go 版の土台を入れる PR 2-2 から main に入る)は、`git diff --name-only origin/main` に `.go` のファイルが無いことで確かめる
  - _要件: 1.2, 3.5, 7.2, 7.3_

- [x] 2. Go 版の土台と品質チェックの設定と開発環境を入れる(PR 2-2)
- [x] 2.1 Go のモジュールと開発環境のイメージと compose のサービスを作る

  Claude は、`backend/go.mod` と `backend/go.sum` を作り、`toolchain go1.27.3` と、`tool` の指定で oapi-codegen と sqlc と go-test-coverage と gremlins と govulncheck の版を書く。Claude は、`docker/backend-go/Dockerfile` を作る。このイメージは、`golang:1.27.3-trixie` に、タスク1.5で `ci.yaml` に固定したのと同じ版の golangci-lint と、poppler-utils と、Docker の CLI と、Debian の `chromium` と、`fonts-noto-cjk` を入れる。Claude は、`compose.yaml` にサービス `backend-go` とボリューム `backend-go-cache` を足す。サービス `backend-go` は、ホストの 8081 をコンテナの 8080 につなぐ。
  - 完了の確かめ方: `docker compose build backend-go` が成功し、`bash .claude/scripts/parallel/run-check.sh backend-go go version` が `go1.27.3` を返す
  - 受入基準とテストの対応: 要件3の受入基準2(どの OS でも1つのコマンド)は、`run-check.sh backend-go` がこのイメージで動くことで確かめる。テストのコードは無い
  - _要件: 3.2_

- [x] 2.2 API の仕様書を入れ、HTTP の受け口のコードを生成する

  Claude は、タスク1.10で入れた `.kiro/specs/backend-go-replacement/openapi.yaml` を `git mv` で `backend/api/openapi.yaml` に移し、`backend/api/oapi-codegen.yaml`(`std-http-server` と `strict-server` と `models`)と `backend/sqlc.yaml`(マイグレーションのファイルを V1 から順に1つずつ並べる)を作る。Claude は、`backend/Makefile` に `generate` と `generate-check` を作る。`generate-check` は、一時のフォルダに生成し、リポジトリのファイルと `diff -r` で比べる。
  - 完了の確かめ方: `run-check.sh backend-go make generate` で `backend/internal/httpapi/gen/api.gen.go` ができ、`run-check.sh backend-go make generate-check` が成功し、生成したファイルを1行変えると `generate-check` が失敗する
  - 受入基準とテストの対応: 要件4の受入基準3(すべての API を仕様書に書く)は、`internal/httpapi/gen_test.go` の `TestGeneratedOperationsCount`(生成した `StrictServerInterface` が50の操作を持つ)で、要件14の受入基準2(仕様書と受け口の食い違いを品質チェックが止める)は、`make generate-check` が生成したコードの書き換えで失敗することで確かめる
  - _要件: 4.3, 14.2_

- [x] 2.3 静的な検査とカバレッジと変異テストの設定と、品質チェックの入口を作る

  Claude は、`backend/.golangci.yml` と `backend/.testcoverage.yml` と `backend/.gremlins.yaml` を作る。`.golangci.yml` には、`version: "2"` と、gofumpt と goimports と、標準の組と depguard と errcheck と gosec と bodyclose と sqlclosecheck と、`run.build-tags: [compat]` を書く。`.testcoverage.yml` には、`./internal/...` の文の割合の下限 93% を書き、数えないフォルダを `internal/httpapi/gen/` と sqlc の出力のフォルダだけにする。Claude は、`backend/Makefile` に `fmt` `fmt-check` `lint` `test` `coverage` `build` `check` `mutation-diff` `mutation-full` `vuln` `compat` `compat-cross` `compat-perf` を足す。`build` は `go build ./...` を動かし、`backend/compat/` があるときだけ `go build -tags compat ./compat/...` も動かす。depguard の規則は、`internal/platform/**` が `internal/httpapi` と機能のパッケージを読むことと、機能のパッケージが `internal/httpapi` と `cmd` を読むことを断る。
  - 完了の確かめ方: `run-check.sh backend-go make lint` が成功し、`internal/platform` の下に `internal/httpapi` を読む仮のファイルを置くと `make lint` が depguard で失敗する
  - 受入基準とテストの対応: 要件3の受入基準1(書式、静的な検査、依存の向き、カバレッジ、変異テスト、脆弱性)は、Makefile のタスクの一覧と、depguard の違反を置いたときの `make lint` の失敗で、要件3の受入基準3(下限 93% と分岐の割合の代わり)は、`.testcoverage.yml` の `threshold` と `make mutation-diff` の `--threshold-efficacy 80 --threshold-mcover 93` で確かめる。`.golangci.yml` に `run.build-tags: [compat]` を書くのは、design の審査の D3-1-6(Java 版と Go 版を比べる検査のコードを `make lint` が読むか)への答えである
  - _要件: 3.1, 3.2, 3.3_

- [x] 2.4 表の形の履歴の部品を作る

  Claude は、`backend/migrations.go`(`//go:embed src/main/resources/db/migration/*.sql`)と `backend/internal/platform/migrate/` を作る。この部品は、design.md の「migrate」のとおり、検査の値を計算し、`ValidateOnly` と `Apply` の2つの動かし方を持ち、`pg_advisory_lock` で1つずつ動く。この部品は、design.md の「migrate」のとおり、種類が `BASELINE` の行を受け付け、その版以下のファイルを適用済みとして扱う。`description` には、ファイル名から `V<版>__` と `.sql` を除き、`_` を空白にしたものを書く。この書き方は、design の審査で D3-3-2 として残った、`description` をどう書くかへの答えである。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/migrate/...` が成功する
  - 受入基準とテストの対応: 要件12の受入基準4(表の形の履歴を引き継ぐ)は、`migrate_test.go` の `TestChecksum_V1toV7`(research.md の7つの値と一致)、`TestRun_ValidateOnly_ChecksumMismatch`、`TestRun_ValidateOnly_FailedRow`、`TestRun_ValidateOnly_UnknownVersion`、`TestRun_ValidateOnly_BaselineRow`、`TestRun_ValidateOnly_WritesNothing`、`TestDescription_FromFileName` と、結合テスト `migrate_integration_test.go` の `TestValidateOnly_FlywayWrittenHistory`(testcontainers-go の Postgres に Flyway の形の表を作って通る)で、要件1の受入基準5(表の形を変えない)は、`TestRun_ValidateOnly_WritesNothing` で確かめる
  - _要件: 1.5, 12.4_

- [x] 2.5 データベースと Redis と AWS につなぐ部品を作る (並行可)

  Claude は、`backend/internal/platform/database/` と `redisstore/` と `awsclient/` を作る。database は、接続ごとに `TimeZone` を `Asia/Tokyo` にし、接続の最大を10にする。redisstore は、本番ではクラスタの形と TLS と利用者の名前でつなぎ、`dev` と `test` では1台の形でつなぎ、Java 版と同じ Lua のスクリプトの文字列を持つ。awsclient は、S3 と SES v1 と Secrets Manager につなぎ、`dev` と `test` では `KEIREKIPRO_AWS_ENDPOINT` とパスの形を使う。3つの部品は、つなぎ先の値を引数で受け取り、設定の部品を読まない。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/database/... ./internal/platform/redisstore/... ./internal/platform/awsclient/...` が成功する
  - 受入基準とテストの対応: 要件12の受入基準1(データベースをそのまま読み書き)は `database_integration_test.go` の `TestPool_TimeZoneTokyo` で、要件13の受入基準5(形を変えてもログアウトされない取り決め)の土台の Redis の形は `redisstore_integration_test.go` の `TestScripts_SameResultAsJava`(Java 版と同じ Lua のスクリプトが同じ結果を返す)で、要件12の受入基準3(画像が同じに表示される)の土台の S3 のつなぎ方は `awsclient_test.go` の `TestNew_DevUsesPathStyleEndpoint` で確かめる
  - _要件: 12.1, 12.3, 13.5_
  - _対象の部品: database と redisstore と awsclient_

- [x] 2.6 設定と秘密の値の読み込みを作る

  Claude は、`backend/internal/platform/config/` を作る。この部品は、`KEIREKIPRO_ENV` の値 `prod` `dev` `test` で環境を決める。`KEIREKIPRO_ENV` が無ければ、この部品は環境を `dev` にする。この部品は、Java 版の `application*.yaml` と同じ既定の値を持つ。`prod` では、タスク2.5の awsclient の Secrets Manager で design.md の表の5つの秘密の値を読み、`dev` と `test` では Java 版と同じ名前の環境変数と `KEIREKIPRO_OIDC_*` を読む。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/config/...` が成功する
  - 受入基準とテストの対応: 要件5の受入基準1(本番の設定を Java 版のままでも動く形で先に入れる)と要件12の受入基準2(同じアカウントでログインできる設定を読む)は、`config_test.go` の `TestLoad_ProdReadsSecretKeys`、`TestLoad_MissingKeyErrorHasNoValue`、`TestLoad_DevReadsJavaEnvNames`、`TestLoad_DefaultEnvIsDev`、`TestLoad_OIDCEndpointOverride` で確かめる
  - _要件: 5.1, 12.2_

- [x] 2.7 ログの形を作る (並行可)

  Claude は、`backend/internal/platform/logging/` を作る。この部品は、`slog` の JSON の書き手を標準出力に置き、項目の名前を、design.md の「logging」に書いた Elastic Common Schema の10の名前に合わせる。Elastic Common Schema は、ログの項目の名前の決まりである。この部品は、要求ごとのログに、Cookie と Authorization と要求の本文を書かない。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/logging/...` が成功する
  - 受入基準とテストの対応: 要件5の受入基準8(Java 版と同じ場所と形のログ)は、`logging_test.go` の `TestHandler_ECSFieldNames` と `TestHandler_ErrorFields` で確かめる
  - _要件: 5.8_
  - _対象の部品: logging_

- [x] 2.8 HTTP の受け口の共通部分を作る

  Claude は、`backend/internal/httpapi/server.go`、`middleware/`、`health.go` を作る。Claude は、中間処理を、パニックの受け止め、要求のログ、偽の送信の検査、ログインの状態の検査の差し込み口の順に並べる。パニックとは、Go のプログラムが、処理を続けられない誤りに当たって、その処理を途中で打ち切ることである。HTTP の受け口の共通部分は、まだ作っていない操作への要求に、501 と `{"message":"未実装です。"}` を返す。HTTP の受け口の共通部分は、仕様書に無い経路への要求に 404 を返す。HTTP の受け口の共通部分は、`/actuator/health` と `/healthz` への要求を受けると、データベースに `SELECT 1` を送り、200 と `{"status":"UP"}` か、503 と `{"status":"DOWN"}` を返す。HTTP の受け口の共通部分は、形の誤った要求に、Java 版と同じ `{message, errors}` の形の本文で 400 を返す。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/httpapi/...` が成功する
  - 受入基準とテストの対応: 要件9の受入基準4(偽の要求を断る)は `csrf_test.go` の `TestCSRF_MismatchReturns403WithNewCookie`、`TestCSRF_GetPasses`、`TestCSRF_RunsBeforeAuth` で、要件9の受入基準1と2(同じ URL とエラーの形)は `server_test.go` の `TestUnimplementedReturns501`、`TestBadJSONReturns400MessageErrors` で、要件9の受入基準5(Go の標準の形への変更を許す)の土台は `TestPanicReturns500JavaBody` で、要件14の受入基準3(本番で API の説明画面を開けない)は `TestUnknownRouteReturns404`(`/swagger-ui/index.html` と `/v3/api-docs` に 404)で、生きているかの確認は `health_test.go` の `TestHealth_UpAndDown` で確かめる
  - _要件: 9.1, 9.2, 9.4, 9.5, 14.2, 14.3_

- [x] 2.9 PDF を作る部品を作る (並行可)

  Claude は、`backend/internal/platform/pdf/` を作る。この部品は、Chromium を1つ起動したまま持ち、PDF ごとにタブを開いて閉じ、JavaScript を止め、`data:` のほかの通信を断り、`preferCSSPageSize: true` と `printBackground: true` で印刷する。この部品は、同時に作る PDF の数を2までにし、1つの PDF を作る処理を30秒で打ち切り、Chromium が異常で終わったら、次の要求の前に Chromium を起動し直す。この部品は、chromedp の既定の探し方で、本番のイメージの headless-shell と、開発環境のイメージの `chromium` と、CI の機械の Google Chrome のどれでも、ブラウザの実行ファイルとして見つける。見つからなければ、起動の失敗として誤りを返す。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/pdf/...` が成功する
  - 受入基準とテストの対応: 要件10の受入基準1(同じ見た目の PDF)の土台と要件13の受入基準1(PDF の出力がエラーにならない)は、`pdf_test.go` の `TestRender_A4`、`TestRender_ThirdWaitsForFirst`、`TestRender_TimeoutReturnsError`、`TestRender_RestartsAfterCrash`、`TestRender_BlocksNetwork`、`TestNew_NoBrowserReturnsError` で確かめる。CI の機械の Google Chrome で動くことは、タスク2.13の PR の CI の `backend-go` で確かめる。見た目が Java 版と同じことは、Claude が、出力のまとまりの spec で作る Java 版と Go 版を比べる検査で確かめる
  - _要件: 10.1, 13.1_
  - _対象の部品: pdf_

- [x] 2.10 起動の入口を作る

  Claude は、`backend/cmd/keirekipro/main.go` を作る。入口は、設定を読み、`ValidateOnly` で表の形の履歴を確かめ、データベースと Redis と AWS と PDF の部品をつなぎ、8080 を開く。入口は、`SIGTERM` を受けたら、最大90秒待ってから、8080 で開いた受け口を閉じる。最初の接続のどれかが失敗したら、理由をログに書き、終了コード1で終わる。
  - 完了の確かめ方: `run-check.sh backend-go go test ./cmd/keirekipro/...` が成功する
  - 受入基準とテストの対応: 要件5の受入基準7(出荷が途中で失敗したら Java 版のまま)の土台は `main_test.go` の `TestRun_ExitsWithCode1OnMigrateError`、`TestRun_ExitsWithCode1OnDBUnreachable` で、要件5の受入基準6(戻してもログアウトされない)の土台の止め方は `TestRun_GracefulShutdownWaits` で、要件5の受入基準8(ログ)は `TestRun_LogsStartupFailureReason` で、要件9の受入基準4(偽の要求を断る中間処理がつながる)は `TestRun_MiddlewareOrder` で確かめる
  - _要件: 5.6, 5.7, 5.8, 9.4_

- [x] 2.11 Go 版の本番のイメージを作る

  Claude は、`docker/backend-go/Dockerfile.prod` と `backend/assets/fonts.conf` を作る。1つ目の工程は `golang:1.27.3-trixie` で `CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH go build -trimpath` を動かす。2つ目の工程は、digest で固定した `chromedp/headless-shell` に、`backend/src/main/resources/fonts/` の Noto の4つのフォントを `/usr/share/fonts/keirekipro/` に置き、`fonts.conf` と `curl` を入れ、プログラムを動かす利用者を uid 10001 にし、`ENTRYPOINT` を `["/app/keirekipro"]` にする。
  - 完了の確かめ方: `docker build -f docker/backend-go/Dockerfile.prod backend` が成功し、できたイメージを接続先なしで起動すると終了コード1で終わり、`docker run --entrypoint fc-list` で4つのフォントが出る
  - 受入基準とテストの対応: 要件3の受入基準1(本番と同じ形のイメージを組み立てて動かす検査)と要件5の受入基準2(1回の出荷で切り替えられるイメージ)と要件10の受入基準1(同じフォント)は、`docker build` の成功と `fc-list` の出力で確かめる
  - _要件: 3.1, 5.2, 10.1_

- [x] 2.12 開発の手順と進み具合の表を書き、機能のまとまりの子の Issue を起票する

  Claude は、`start-dev.sh` に `backend-go` を足す。Claude は、`backend/CLAUDE.md` に、Go 版の作り方として、パッケージの分け方と依存の向きと、品質チェックのコマンドと、Redis と S3 の形を変えるときの2回の出荷の決まりを足す。Claude は、`.kiro/specs/backend-go-replacement/progress.md` を作り、次の5つを書く。

    - 段階の表。段階1の行は research.md の「段階1 試作の記録」を指す
    - まとまりの表。5つのまとまりと、それぞれの子の Issue と spec と状態を書く
    - 所有者がする6つの操作
    - PR の本文の決まり
    - 会話が途切れたときの読み直し方

  Claude は、`file-issue` のスキルの決まりで、5つのまとまりの子の Issue を起票し、`gh api` の sub-issues で Issue #445 につなぐ。
  - 完了の確かめ方: `gh api repos/{owner}/{repo}/issues/445/sub_issues` が5つの Issue を返し、progress.md のまとまりの表に5つの Issue の番号がある
  - 受入基準とテストの対応: この小タスクの受入基準は、Claude の進め方の決まりと文書であり、テストのコードは無い。要件1の受入基準1と2と6(6つの段階、PR の本文の2つの行、一方を直すときはもう一方も直す)、要件2の受入基準1から5(設計の前に試しに作って確かめる)、要件4の受入基準1と2(まとまりごとの子の Issue と spec、要件を書き写さない)、要件7の受入基準1と3から5(所有者がする6つの操作、承認が要る理由と本番で起きること、進み具合を1か所で見られる、会話が途切れても続ける)、要件8の受入基準1から3(決めた方式のとおりに作れないときなどに止まって報告する)は progress.md の本文で、要件4の受入基準1(子の Issue)は `gh api` の sub-issues の結果で、要件6の受入基準4(Go 版の説明を足す)と要件13の受入基準5(2回の出荷の決まり)は `backend/CLAUDE.md` の本文で確かめる
  - _要件: 1.1, 1.2, 1.6, 2.1, 2.2, 2.3, 2.4, 2.5, 4.1, 4.2, 6.4, 7.1, 7.3, 7.4, 7.5, 8.1, 8.2, 8.3, 13.5_

- [x] 2.13 Go 版の品質チェックを通し、PR を出す

  Claude は、`/verify-backend` を動かし、`bash .claude/scripts/parallel/run-check.sh backend-go make check` と `run-check.sh backend-go make vuln` を通す。Claude は、`docker build -f docker/backend-go/Dockerfile.prod backend` も通す。Claude は、PR の本文の「承認が要る理由」の欄に、Makefile などの品質チェックの設定が承認の対象であることを書き、「main に入れたときに本番で起きること」の欄に、本番で起きることは無いと書く。
  - 完了の確かめ方: `make check` が成功し、Go 版の品質チェックの記録が書かれ、PR の CI の `backend-go` と `backend-test` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1から3(9種類の品質チェックをそろえる、1つのコマンドで動かせる、合格の基準を緩くしない)は、`make check` と、CI の `backend-go` の仕事の `make mutation-diff` の結果で確かめる。要件7の受入基準3(承認が要る理由と、main に入れたときに本番で起きることを示す)は、`gh pr view` で読んだ PR の本文で確かめる
  - _要件: 3.1, 3.2, 3.3, 7.3_

- [x] 3. Java 版と Go 版を比べる検査を入れる(PR 2-3)
- [x] 3.1 Java 版と Go 版を比べる検査の土台を作る

  Claude は、`backend/compat/harness/`(ビルドタグ `compat`)に、次の3つの処理を作る。ビルドタグとは、組み立てるときに `-tags` でその名前を指定した場合だけ、そのファイルを組み立てに含める Go の指定である。1つ目は、`KEIREKIPRO_REPO_ROOT` から design.md の6つのイメージを testcontainers-go の Dockerfile からの組み立てで作る処理である。2つ目は、検査ごとに Docker のネットワークを1つ作り、`java` `go` `fakeaws` `fakeoidc` などの名前でコンテナを入れる処理である。3つ目は、筋書きのファイルを読む処理である。harness は、コンテナの起動を5分で、1つの要求を60秒で打ち切り、失敗したら両方の版のコンテナのログを残す。harness は、検査の始めに、各データベースに migrate の `Apply` で V1〜V7 を適用する。harness は、Go 版のコンテナを起動するときに、起動から `/healthz` が 200 を返すまでの時間を測り、10秒を超えたら検査を失敗にする。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/harness/...` が成功する
  - 受入基準とテストの対応: 要件4の受入基準5(同じ要求を送って Java 版と Go 版を比べる検査を作る)の土台は、`harness_test.go` の `TestLoadScenario_ParsesSteps`、`TestLoadScenario_RejectsUnknownMode`、`TestNetwork_ContainersResolveByName` で、Go 版の本番のイメージの起動の時間は `TestStartup_Over10sFails` と `TestStartup_Within10sPasses` で確かめる
  - _要件: 4.5_

- [x] 3.2 AWS の代わりを作る (並行可)

  Claude は、`backend/compat/fakeaws/`(ビルドタグ `compat`)と、その `Dockerfile`(`golang:1.27.3-trixie` で組み立て、digest で固定した `gcr.io/distroless/static-debian13:nonroot` に置く)を作る。fakeaws は、S3 のパスの形の `PutObject` `GetObject` `DeleteObject` と署名付きの URL の `GetObject`、SES v1 の `SendEmail`、Secrets Manager の `GetSecretValue` を受け、受けたものを版ごとに覚えて返す。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/fakeaws/...` が成功する
  - 受入基準とテストの対応: 要件9の受入基準3(メールの件名と本文を比べられる)は `fakeaws_test.go` の `TestSendEmail_RecordsPerVersion` で、要件12の受入基準3(画像を比べられる)は `TestS3_PutGetDelete` と `TestS3_PresignedGet` で、Java 版の起動に要る秘密の値は `TestSecretsManager_GetSecretValue` で確かめる
  - _要件: 9.3, 12.3_
  - _対象の部品: fakeaws と fakeoidc_

- [x] 3.3 外部のログインの代わりを作る (並行可)

  Claude は、`backend/compat/fakeoidc/`(ビルドタグ `compat`)とその `Dockerfile` を作る。fakeoidc は、Google の認可と token と userinfo と、GitHub の認可と `access_token` と `/user` と `/user/emails` に、筋書きが決めた利用者の値で応答を返す。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/fakeoidc/...` が成功する
  - 受入基準とテストの対応: 要件12の受入基準2(Google と GitHub のアカウントでログインできることを比べられる)は、`fakeoidc_test.go` の `TestGoogleFlow_ReturnsScenarioUser` と `TestGitHubFlow_ReturnsScenarioUserAndEmails` で確かめる
  - _要件: 12.2_
  - _対象の部品: fakeaws と fakeoidc_

- [x] 3.4 正規化と比べる処理と報告を作る

  Claude は、`backend/compat/harness/` に、design.md の「比べ方」の表の9つのものの正規化と比べ方と、違いの報告を作る。違いの報告には、筋書きの名前、段、比べたもの、Java 版の値、Go 版の値を書き、違いの見つかった最初の段を先頭に置く。Java 版と Go 版を比べる検査は、Java 版を `SPRING_PROFILES_ACTIVE=dev` と fakeaws に登録した秘密の値で、Go 版を `KEIREKIPRO_ENV=dev` で動かす。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/harness/...` が成功する
  - 受入基準とテストの対応: 要件4の受入基準4と5(実際の応答と保存したデータを正解にして比べる)と要件4の受入基準6(違いがあれば止める)は、`compare_test.go` の `TestCompareJSON_UUIDNumbering`、`TestCompareJSON_TokenClaims`、`TestCompareHeaders_OnlySelected`、`TestCompareDB_SortsAfterNormalize`、`TestCompareRedis_TTLTolerance5s`、`TestCompareMail_TokenInURL` と、`report_test.go` の `TestReport_FirstDiffStepFirst` で、要件9の受入基準1から3(画面が使う URL とデータの形、エラーの文言と条件、メールの件名と本文を同じにする)、要件10の受入基準2(Markdown が1文字も違わない)、要件11の受入基準1から3(バックアップを同じに戻し、同じ形で書き出し、誤ったものを同じに拒む)、要件12の受入基準1(データベースをそのまま読み書きする)は、同じテストの「ヘッダ」「本文」「Markdown は1文字も違わない」「S3」「メール」「データベース」の場合で確かめる
  - _要件: 4.4, 4.5, 4.6, 9.1, 9.2, 9.3, 10.2, 11.1, 11.2, 11.3, 12.1_

- [x] 3.5 変えた動きの一覧と違いを許す範囲を作る

  Claude は、`backend/compat/changed-behaviors.yaml` に、design.md の変えた動きの一覧の CB-001 から CB-009 の9つの項目を書き、Java 版と Go 版を比べる検査が、design.md の「変えた動きの一覧の形」のとおりに、違いを一覧の `match` と照らす処理を作る。Claude は、CB-005、CB-007、CB-008、CB-009 の4つの項目を、`match` を持たない記録だけの項目にする。CB-005 は JSON で文字を `\uXXXX` の形で書くかどうかの項目、CB-007 は `TRACE` の要求の偽の送信の検査の項目、CB-008 は `/actuator` の下の要求の偽の送信の検査の項目、CB-009 は API の説明画面の経路への要求の偽の送信の検査の項目である。Java 版と Go 版を比べる検査は、`operation` が `"*"` の項目をすべての操作に当て、`status` を書いた項目を両方の版のステータスがその値のときだけ当て、`target` が header の項目では `path` をヘッダの名前として読む。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/harness/...` が成功する
  - 受入基準とテストの対応: 要件4の受入基準6(一覧に載せた違いでは止めない)と要件9の受入基準5と6(変えた動きの一覧)は、`match_test.go` の `TestMatch_OrderOnlyAllowsReorder`、`TestMatch_OtherOperationNotAllowed`、`TestMatch_AnyOperation`、`TestMatch_StatusLimitsScope`(`status` を書いた項目が、ほかのステータスの違いを許さない)、`TestMatch_HeaderPath`、`TestLoadChangedBehaviors_RequiredFields`、`TestLoadChangedBehaviors_CB005HasNoMatch` で確かめる
  - _要件: 4.6, 9.5, 9.6_

- [x] 3.6 PDF の比べ方を作る (並行可)

  Claude は、`backend/compat/pdfcmp/`(ビルドタグ `compat`)を作る。pdfcmp は、design.md の「pdfcmp」の表の6つを poppler-utils で読んで比べ、語の位置は 2pt、文字の大きさは 0.5pt、表の色は RGB のそれぞれ 2 まで許す。Claude は、大タスク16で、文字の大きさ(語の箱の高さ)の違いとして許す大きさを 0.35pt に狭める。pdfcmp は、フォントの名前は先頭の6文字の付け足しを除き、ページの文字は「～」(U+FF5E)を「〜」(U+301C)に直してから比べる。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/pdfcmp/...` が成功する
  - 受入基準とテストの対応: 要件10の受入基準1と4(配置、フォント、文字の大きさ、表の色、改頁の位置を比べる方法と許す違い)は、`pdfcmp_test.go` の `TestCompare_Allows2ptShift`、`TestCompare_Rejects2_5ptShift`、`TestCompare_RejectsOneCharDiff`、`TestCompare_RejectsPageBreakDiff`、`TestCompare_FontSubsetPrefixIgnored`、`TestCompare_TableColorTolerance` で確かめる
  - _要件: 10.1, 10.3, 10.4_
  - _対象の部品: pdfcmp_

- [x] 3.7 比べる経歴書とバックアップと画像の初めのデータを置く

  Claude は、`backend/compat/fixtures/` に、利用者の初めのデータと、`resumes/` の4種類の経歴書と、バックアップと画像のファイルを置く。4種類の経歴書は、項目が空の経歴書、職歴と案件が多く3ページ以上になる経歴書、長い文と改行を含む経歴書、2つのフォントのそれぞれを選んだ経歴書である。5種類目の、文字の大きさと表の見出しの色を既定と違う値にした経歴書は、Claude が大タスク16で足す。どのデータを使うかは、Claude が、まとまりの spec で作る筋書きに書く。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/harness/...` の `TestFixtures_AllLoadable` が成功する
  - 受入基準とテストの対応: 要件10の受入基準3(いろいろな経歴書のデータで比べる)は、`fixtures_test.go` の `TestFixtures_AllLoadable` と `TestFixtures_ResumeKindsPresent` で確かめる
  - _要件: 10.3_

- [x] 3.8 版をまたぐ確認を作る

  Claude は、`backend/compat/cross_test.go` と harness の版をまたぐ動かし方を作る。harness は、版をまたぐ動かし方では、Java 版と Go 版を1つの Postgres と1つの Redis と1つの fakeaws につなぎ、筋書きごとに、Java 版から Go 版へ、Go 版から Java 版へ、2つの版へ交互に、の3つの送り先の組を試し、最後の段でもう一方の版から保存した内容を読む。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat -run Cross ./compat/...` が成功する
  - 受入基準とテストの対応: 要件13の受入基準1から4と6(切り替えの間と後も、利用者の操作が成功し、保存が残り、利用者がログインしたままでいられ、途中の手順をまたぐ操作を終えられることを、切り替えの前に版をまたいで確かめる)と要件5の受入基準6(戻してもログアウトされず保存が残る)の土台は、`cross_test.go` の `TestCross_SelfPairPasses`(同じイメージを両方の位置に置いた筋書きが通る)、`TestCross_WrongStatusFailsWithStepAndDirection`、`TestCross_ThreeDirectionsRun` で確かめる。10の操作の筋書きは、Claude が、まとまりの spec で足す
  - _要件: 5.6, 13.1, 13.2, 13.3, 13.4, 13.6_

- [x] 3.9 応答の時間の比べ方を作る

  Claude は、`backend/compat/perf_test.go` と harness の時間の動かし方を作る。harness は、時間の動かし方では、20回の測らない要求のあと200回ずつ順に送り、操作ごとに95パーセンタイルを「Go 版 ≤ Java 版 × 1.2 + 20ミリ秒」で比べ、PDF の出力では同時2件のときのメモリの最大が 1792MB 以内かを確かめる。95パーセンタイルとは、測った時間を短い順に並べたときに、短いほうから95%の位置にある時間である。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat ./compat/harness/...` の `TestPerfJudge_*` が成功する
  - 受入基準とテストの対応: 要件9の受入基準7(決めた幅で比べる)は、`perf_judge_test.go` の `TestPerfJudge_WithinTolerance`、`TestPerfJudge_ExceedsTolerance`、`TestPerfJudge_MemoryOver1792MBFails` で確かめる
  - _要件: 9.7_

- [x] 3.10 Java 版と Go 版を比べる検査の入口と自分を確かめる筋書きを作り、PR を出す

  Claude は、`backend/compat/compat_test.go` に、筋書きを読んで比べる入口と、筋書きに出てくる操作の確認 `TestCoverage_Operations` を作る。この確認は、定数 `requireAllOperations` が `false` の間は、`progress.md` で完了と記した操作がそのまとまりの筋書きに1回以上出てくることを確かめ、`true` のときは、仕様書の50の操作のすべてが筋書きに出てくることを確かめる。この確認は、どちらの値でも必ず動く。Claude は、Java 版と Go 版を比べる検査そのものが正しく動くかを確かめる3つの筋書きを作る。1つ目は、同じイメージを両方の位置に置き、違いが0件になる筋書きである。2つ目は、1文字変える偽物を置き、検査が失敗する筋書きである。3つ目は、`match` に当たる違いだけがあり、検査が通る筋書きである。Claude は、`Apply` で作った表を Java 版の Flyway の `validate` が通すことの確認も作る。最後に、Claude は `/verify-backend` と `run-check.sh backend-go make check` と `run-check.sh backend-go make compat` と `make compat-cross` を通して PR を出す。
  - 完了の確かめ方: `make check` と `make compat` と `make compat-cross` が成功し、PR の CI の `backend-compat` と `backend-test` が成功する
  - 受入基準とテストの対応: 要件4の受入基準5から7(Java 版と Go 版を比べる検査を作り、違いがあれば止め、一覧に載せた違いでは止めない)は `compat_test.go` の `TestSelf_SameImageNoDiff`、`TestSelf_OneCharFakeFails`、`TestSelf_MatchedDiffPasses` で、要件4の受入基準7(CI で動き続ける)は PR と main の CI の `backend-compat` の結果で、要件12の受入基準4(履歴の続きとして変える)は `TestApply_JavaFlywayValidatePasses` で、要件9の受入基準1(すべての操作を比べる)の土台は `TestCoverage_Operations` と、その判定の関数の単体テスト `TestCoverageJudge_CompletedOnly` と `TestCoverageJudge_All50` で確かめる
  - _要件: 4.5, 4.6, 4.7, 9.1, 12.4_

- [x] 4. API の説明画面と開発の手順の文書を入れる(PR 2-4)
- [x] 4.1 開発環境の API の説明画面を作る

  Claude は、digest で固定した `swaggerapi/swagger-ui` をもとにする `docker/api-docs/Dockerfile` を作る。Claude は、`compose.yaml` にサービス `api-docs` を作り、このサービスをホストの 8082 につなぎ、`backend/api/openapi.yaml` を読み取りだけで差し込み、`SWAGGER_JSON=/spec/openapi.yaml` を渡す。Claude は、`start-dev.sh` に `api-docs` を足す。仕様書の `servers` は `http://localhost:8081` にする。
  - 完了の確かめ方: `docker compose up -d api-docs` のあと、`curl -s http://localhost:8082/` が Swagger UI の HTML を返し、`curl -s http://localhost:8082/openapi.yaml` が仕様書を返す
  - 受入基準とテストの対応: 要件14の受入基準1(開発環境で開ける)は、`curl` の2つの応答で確かめる。要件14の受入基準3(本番で開けない)は、2.8 の `TestUnknownRouteReturns404` で確かめてある
  - _要件: 14.1, 14.3_

- [x] 4.2 開発の手順の文書に URL を書き、PR を出す

  Claude は、`doc/開発フロー/参加者セットアップ手順.md` に、API の説明画面の URL `http://localhost:8082` と、Go 版の開発サーバの URL `http://localhost:8081` を書く。最後に、Claude は、`start-dev.sh` で開発環境を起動し、`backend-go` の `/healthz` と `api-docs` が応答することを確かめて PR を出す。
  - 完了の確かめ方: 文書に2つの URL があり、`start-dev.sh` で起動した開発環境で `curl -s http://localhost:8081/healthz` が `{"status":"UP"}` を返す
  - 受入基準とテストの対応: 要件14の受入基準4(URL を文書に書く)は、テストでなく、文書の本文で確かめる
  - _要件: 14.4_

- [x] 15. CORS の処理と、API の説明画面から Go 版を呼ぶ設定を入れる(PR 2-6)
- [x] 15.1 Java 版の CORS の応答を確かめ、Go 版の CORS の処理を作る

  Claude は、実装の前に、開発環境の Java 版に `Origin` を付けた要求を `curl` で送り、応答のステータスと CORS のヘッダを記録する。CORS とは、画面と別の送り元で動く API に、ブラウザが要求を送ってよいかを、API が応答のヘッダで示す仕組みである。送る要求は、次の8つである。

  - 許す送り元からのプリフライト
  - `Access-Control-Request-Headers` の無いプリフライト
  - 許す6つのメソッドのほかのメソッドのプリフライト
  - 許さない送り元からの要求
  - 許す送り元からの `GET`
  - 許す送り元からの `HEAD`
  - 許す送り元からの、ヘッダ `X-XSRF-TOKEN` の無い `POST`
  - `Origin` の無い要求

  プリフライトとは、ブラウザが本当の要求を送る前に、送ってよいかを確かめるために送る `OPTIONS` の要求である。Claude は、記録した Java 版の応答を、Go 版のテストの期待にする。design.md の httpapi の節の CORS の処理の5つの箇条と記録が食い違うときは、Claude は、Java 版の応答に合わせ、食い違いを実装のメモに書く。design.md は、この処理が Java 版の CORS の設定と同じ応答を返すと決めているためである。
  Claude は、`backend/internal/httpapi/middleware/cors.go` を作り、`server.go` で、要求のログと偽の送信の検査の間に置く。Claude は、`backend/internal/platform/config/` の `dev` と `test` の CORS の許す送り元を、`http://localhost:5173` と `http://localhost:8082` の2つにする。`prod` の許す送り元は `https://app.keirekipro.click` だけのまま変えない。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/httpapi/... ./internal/platform/config/...` が成功する
  - 受入基準とテストの対応: 中間処理の順は、`server_test.go` の `TestCORS_RunsBeforeCSRF` で確かめる。このテストは、許す送り元からの、ヘッダ `X-XSRF-TOKEN` の無い `POST` に、偽の送信の検査が返す 403 の応答に `Access-Control-Allow-Origin` が付くことを確かめる。今の偽の送信の検査は、`OPTIONS` の要求を検査せずに次の処理に渡す。そのため、プリフライトが 200 になることを確かめても、テストは、CORS の処理が偽の送信の検査より前にあるかを見分けられない。環境ごとの許す送り元は、`config_test.go` の `TestLoad_CORSAllowedOriginsByEnv`(`prod` は1つ、`dev` と `test` は2つ)で確かめる。要件14の受入基準5(API の説明画面の「Try it out」の要求をブラウザが Go 版に送れる)の Go 版の側は、`cors_test.go` の次の8つのテストで確かめる。
    - `TestCORS_PreflightAllowed` は、許す送り元のプリフライトに、CORS の処理が 200 と4つのヘッダを返し、`Access-Control-Max-Age` を付けず、次の処理に渡さないことを確かめる
    - `TestCORS_PreflightWithoutRequestHeaders` は、CORS の処理が `Access-Control-Allow-Headers` を Java 版の記録のとおりに扱うことを確かめる
    - `TestCORS_PreflightMethodNotAllowed` は、許す6つのメソッドのほかのメソッドのプリフライトに、CORS の処理が 403 と `Invalid CORS request` を返すことを確かめる
    - `TestCORS_OriginNotAllowed` は、許さない送り元からの要求に、CORS の処理が 403 と `Invalid CORS request` を返すことを確かめる
    - `TestCORS_ActualRequestHeaders` は、CORS の処理が、プリフライトでない要求に3つのヘッダを付けて次の処理に渡すことを確かめる
    - `TestCORS_ActualRequestMethod` は、CORS の処理が、許す送り元からのプリフライトでない `HEAD` の要求に、Java 版と同じく 403 と本文 `Invalid CORS request` を返し、次の処理に渡さないことを確かめる。このテストは、許す送り元からの `GET` の要求には、CORS の処理が `Access-Control-Allow-Origin` を付けて次の処理に渡すことも確かめる
    - `TestCORS_NoOriginOnlyVary` は、CORS の処理が、`Origin` の無い要求に `Vary` だけを付けることを確かめる
    - `TestCORS_ProdWriteFromAppOrigin` は、`prod` の設定で、方式が `http` に見える書き込みの要求に `Origin: https://app.keirekipro.click` を付けると、CORS の処理がその要求を次の処理に渡すことを確かめる
  - _要件: 14.5_
  - _対象の部品: httpapi、config_

- [x] 15.2 API の説明画面に Cookie を付けて送らせ、変えた動きの一覧と手順の文書を直し、PR を出す

  Claude は、`compose.yaml` の `api-docs` に環境変数 `WITH_CREDENTIALS=true` を足す。Claude は、`backend/compat/changed-behaviors.yaml` に、開発環境の CORS の許す送り元の違いの項目 CB-010 を、`match` を持たない記録だけの項目として足す。Claude は、`doc/開発フロー/参加者セットアップ手順.md` に、design.md の api-docs の節の3つの手順を書き、Go 版のログインの API は認証のまとまりの spec で作るまで 501 を返すので、それまで手順1のログインは使えないことを書く。Claude は、`.kiro/specs/backend-go-replacement/progress.md` の認証のまとまりの決まりに、認証のまとまりの spec の確認で、API の説明画面の「Try it out」でログインし、ログインの要る API に要求を送って、ログインした開発者への応答が返ることを確かめると書く。
  最後に、Claude は、`start-dev.sh` で開発環境を起動し、Claude Code の中のブラウザで `http://localhost:8082` を開いて、次の2つを確かめ、PR を出す。Claude Code の中のブラウザが使えないときも、Claude は、次の2つの確認に使うブラウザを Playwright のブラウザに替えない。Playwright のブラウザに替えない理由は、次のとおりである。Playwright のブラウザは別のコンテナで動き、API の説明画面を `http://localhost:8082` でなく別の送り元で開く。その送り元は Go 版の CORS の処理が許す送り元に当たらないので、Claude は、Playwright のブラウザでは次の2つを確かめられない。Claude Code の中のブラウザが使えないときは、Claude は、次の2つの確認の手順を所有者に示して止まり、所有者が確かめた結果を受けてから PR を出す。
  1. 読み取りの操作の「Try it out」の要求が、CORS のエラーで止まらずに Go 版に届き、Go 版の応答が画面に出る。Go 版は、この要求の応答で `XSRF-TOKEN` の Cookie を付ける
  2. Claude は、書き込みの操作の「Try it out」で、ヘッダ `X-XSRF-TOKEN` の欄に、読み取りの操作の応答で Go 版が付けた `XSRF-TOKEN` の Cookie の値を入れて送る。ブラウザは、この要求に Cookie を付けて送る。画面には、偽の送信の検査の 403 でなく、まだ作っていない操作の 501 が出る
  - 完了の確かめ方: Claude Code の中のブラウザでの2つの確認が上のとおりになり、`/verify-backend` の Go 版の手順が成功し、`backend/compat/` の自分を確かめる筋書きが変えた動きの一覧を読んで成功する
  - 受入基準とテストの対応: 要件14の受入基準5(API の説明画面の「Try it out」の要求をブラウザが Go 版に送れる)は、上の1つ目の、読み取りの操作の「Try it out」の確認で確かめる。要件14の受入基準7(偽の送信を見分けるヘッダを付けて書き込みの要求を送れる)は、上の2つ目の、書き込みの操作の「Try it out」の確認で確かめる。要件14の受入基準6(ログインして、ログインの要る API の応答を受け取る)のうち、ブラウザがログインの状態の Cookie を要求に付けて送ることは、書き込みの操作の「Try it out」の確認で、要求に Cookie が付いて送られたことで確かめる。Go 版がログインした開発者への応答を返すことは、ログインの API が 501 を返す間は確かめられないので、progress.md に書いた決まりのとおり、認証のまとまりの spec の確認で確かめる
  - _要件: 14.5, 14.6, 14.7_
  - _依存: 15.1_

- [x] 5. Go のファイルがあることを前提にするゲート設定を Go 版に対応させる(PR 2-5)
- [x] 5.1 Dependabot に gomod と Java 版と Go 版を比べる検査の Dockerfile を足す

  Claude は、`.github/dependabot.yml` に gomod の項目(`/backend`)を足し、docker の項目の `directories` に `/backend/compat/fakeaws` と `/backend/compat/fakeoidc` を足した完成版を、置き場に作る。`docker/backend-go/` と `docker/api-docs/` は、今の `/docker/*` に当たるので足さない。Claude は、docker の項目の `open-pull-requests-limit` 10 で足りるかを、Dependabot の公式の文書で上限の意味を読んで決め、決めた結果と根拠の URL を PR の本文に書く。これは、design の審査で D3-2-2 として残った問いへの答えである。
  - 完了の確かめ方: 検査用の写しで、置き場の `dependabot.yml` を、版を固定した `mikefarah/yq` のイメージで読み、gomod の項目と docker の項目の `directories` の2つのフォルダが出る
  - 受入基準とテストの対応: 要件3の受入基準6(Go 版の部品の版を上げる PR を作る)と要件1の受入基準7(Java 版の項目を今のとおり続ける)は、テストでなく、置いたあとの `dependabot.yml` の項目と、Dependabot の画面で gomod の更新の確認が動いたことで確かめる
  - _要件: 1.7, 3.6_

- [x] 5.2 イメージの検査に Go 版の本番のイメージを足す (並行可)

  Claude は、`.github/workflows/container-scan.yaml` と `container-scan-scheduled.yaml` に、`docker/backend-go/Dockerfile.prod` から組み立てたイメージを Trivy で調べる仕事を足した完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、actionlint と `check-action-pinning.sh` と `test-check-container-scan.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(本番のイメージの脆弱性の検査)は、`test-check-container-scan.sh` に足す「backend-go のイメージの結果を読む」の場合で確かめる
  - _要件: 3.1_
  - _対象の部品: CodeQL とイメージの検査と組み立てて動かす検査_

- [x] 5.3 脆弱性を直す仕組みに Go の仕事を足す (並行可)

  Claude は、`.github/workflows/backend-vuln-fix.yaml` と `.github/scripts/backend-vuln-fix.sh` に、毎日 `make vuln` を動かし、呼ばれる箇所のある脆弱性を直す PR を作る Go の仕事を足した完成版を、置き場に作る。Go の仕事は、部品の脆弱性を、`go get <モジュール>@<直した版>` と `go mod tidy` で直す。Go の仕事は、標準ライブラリの脆弱性を、`go.mod` の `toolchain` と、`docker/backend-go/` と `backend/compat/fakeaws/` と `backend/compat/fakeoidc/` の `golang` のイメージの版を1つの PR で上げて直す。上げる Dockerfile は、`docker/backend-go/` の `Dockerfile` と `Dockerfile.prod` と、fakeaws と fakeoidc の `Dockerfile` の4つである。
  - 完了の確かめ方: 検査用の写しで、`test-backend-vuln-fix.sh` と actionlint が成功する
  - 受入基準とテストの対応: 要件3の受入基準6(Go 版の部品の脆弱性を直す PR を作る)は、`test-backend-vuln-fix.sh` に足す「Go の部品の脆弱性で go get の PR を作る」「標準ライブラリの脆弱性で toolchain と4つの Dockerfile を上げる」「呼ばれる箇所の無い脆弱性では PR を作らない」の場合で確かめる
  - _要件: 3.6_
  - _対象の部品: Dependabot と公開の時刻の検査と脆弱性の直し_

- [x] 5.4 週次の変異テストの報告に Go 版を足す (並行可)

  Claude は、`.github/workflows/mutation-report.yaml` と `.github/scripts/record-mutation-metrics.sh` に、`make mutation-full` の JSON の報告を週次で集める処理を足した完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`test-record-mutation-metrics.sh` と actionlint が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(変異テスト)は、`test-record-mutation-metrics.sh` に足す「gremlins の報告から割合を読む」の場合で確かめる
  - _要件: 3.1_

- [x] 5.5 週次のカバレッジの集計に Go 版を足す (並行可)

  Claude は、`.github/scripts/collect-coverage.sh` に、Go 版の `coverage.out` から文の割合を集める処理を足した完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`test-collect-coverage.sh` が成功する
  - 受入基準とテストの対応: 要件3の受入基準1(カバレッジ)は、`test-collect-coverage.sh` に足す「Go の coverage.out から文の割合を出す」の場合で確かめる
  - _要件: 3.1_

- [x] 5.6 所有者に置いてもらい、ゲート設定のテストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、`.github/scripts/tests/` のテストを Linux のコンテナで流し、shellcheck v0.11.0 と actionlint を流す。
  - 完了の確かめ方: すべてのテストと shellcheck と actionlint が成功し、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件7の受入基準3(承認が要る理由と、main に入れたときに本番で起きることを示す)は、`gh pr view` で読んだ PR の本文で確かめる
  - _要件: 7.3_

- [x] 16. PDF の比べ方と比べるデータと変えた動きの一覧を、直した要件と設計に合わせる
- [x] 16.1 PDF の比べ方が許す語の箱の高さの違いを 0.35pt に狭める (並行可)

  Claude は、先に `backend/compat/pdfcmp/pdfcmp_test.go` の語の箱の高さの2つの場合を直す。`TestCompare_Allows2ptShift` の場合は、違いが 0.35pt 以内の2つの PDF(文字の大きさが 12pt と 12.25pt で、語の箱の高さの違いが 0.325pt)を止めないことを確かめる。`TestCompare_Rejects2_5ptShift` の場合は、違いが 0.35pt を超えて 0.5pt 以内の2つの PDF(文字の大きさが 12pt と 12.3pt で、語の箱の高さの違いが 0.39pt)を止めることを確かめる。そのあと、Claude は、`backend/compat/pdfcmp/pdfcmp.go` の定数 `HeightTolerance` を 0.5 から 0.35 に変える。
  - 完了の確かめ方: 定数を変える前は `TestCompare_Rejects2_5ptShift` の語の箱の高さの場合が失敗し、変えたあとは `run-check.sh backend-go go test -tags compat ./compat/pdfcmp/...` が成功する
  - 受入基準とテストの対応: 要件10の受入基準1と4(文字の大きさの違いを 0.25pt 以内なら同じとみなし、設計の許す違いの大きさがこの範囲を超えない)は、`pdfcmp_test.go` の `TestCompare_Allows2ptShift` の場合「語の箱の高さの 0.35pt 以内の違いを止めない」と、`TestCompare_Rejects2_5ptShift` の場合「語の箱の高さが 0.35pt を超えて違う語を止める」で確かめる
  - _要件: 10.1, 10.4_
  - _対象の部品: pdfcmp_

- [x] 16.2 文字の大きさと表の見出しの色を既定と違う値にした書き出しの設定を置く (並行可)

  Claude は、先に `backend/compat/harness/fixtures_test.go` の `TestFixtures_ResumeKindsPresent` を直す。今の最後の場合は、`resumes/` のすべての JSON のファイルを、フォントだけを替えた設定として数えている。Claude は、この場合を、名前が `fonts-` で始まるファイルだけを数える形に直し、名前が `sizes-` で始まるファイルを確かめる場合を足す。足す場合は、次の3つを確かめる。1つ目は、`sizes-` で始まるファイルが2つのフォントに1つずつあることである。2つ目は、どちらのファイルも4つの文字の大きさが design.md の「pdfcmp」の節の値(タイトル 16.5、日付 10.5、氏名 9.5、見出し 12)であることである。3つ目は、どちらのファイルも表の見出しの色の赤と緑と青の少なくとも1つが、既定の色 `d9d9d9` の値と 2 を超えて違うことである。PDF の比べ方は表の色の違いを 2 まで許すので、違いが 2 以内の色では、Go 版が色の設定を読まなくても Java 版と Go 版を比べる検査が通るためである。

  そのあと、Claude は、`backend/compat/fixtures/resumes/` に、`sizes-NotoSansJP.json` と `sizes-NotoSerifJP.json` を置く。2つのファイルは、今ある `fonts-NotoSansJP.json` と同じ形の書き出しの要求の本文で、4つの文字の大きさを上の値にし、表の見出しの色を `b4c7e7` にする。経歴書の初めのデータは、今ある `resumes/fonts.sql` を使うので、Claude は SQL のファイルを足さない。

  Claude は、`fixtures_test.go` の `TestFixtures_ResumeKindsPresent` の前のコメントと、`backend/compat/harness/fixtures.go` の `FixturesDir` の注記に、文字の大きさと表の見出しの色を替えた設定の JSON があることを書き足す。SQL の経歴書は4種類のままなので、Claude は、経歴書の名前の定数のコメントと、場合「4種類の経歴書が1つずつある」を変えない。
  - 完了の確かめ方: 2つのファイルを置く前は `TestFixtures_ResumeKindsPresent` の足した場合が失敗し、置いたあとは `run-check.sh backend-go go test -tags compat -run 'TestFixtures_(AllLoadable|ResumeKindsPresent)' ./compat/harness/...` が成功する
  - 受入基準とテストの対応: 要件10の受入基準3(比べるデータに、文字の大きさと表の見出しの色を既定と違う値にした経歴書を含める)は、`fixtures_test.go` の `TestFixtures_AllLoadable` と、`TestFixtures_ResumeKindsPresent` の場合「文字の大きさと表の見出しの色を既定と違う値にした書き出しの設定が、2つのフォントに1つずつある」で確かめる。このデータで PDF を比べる筋書きは、Claude が、出力のまとまりの spec で足す
  - _要件: 10.3_
  - _対象の部品: compat harness_

- [x] 16.3 変えた動きの一覧の2つの項目の理由を直し、PR を出す

  Claude は、先に `backend/compat/harness/match_test.go` に、テスト `TestChangedBehaviors_OwnerDecidedItems` を足す。このテストは、`backend/compat/changed-behaviors.yaml` を読み、次の3つの場合を確かめる。場合「所有者が変えると決めた4つの動きの理由に、所有者が 2026-11-07 に受け入れたことが書いてある」は、CB-001 から CB-004 の「画面に影響が無い理由」を確かめる。場合「CB-001 と CB-004 の理由に、どこが変わるかが書いてある」は、CB-001 の理由が、並び順の変わる場所として画面、PDF、Markdown、バックアップの4つを書き、CB-004 の理由が、文字の位置のずれと、PDF から写した「〜」を書いていることを確かめる。場合「所有者が受け入れたと書いた理由は、どれも受け入れた日を持つ」は、理由に「所有者が」と書いたすべての項目が、受け入れた日を年月日で書いていることを確かめる。

  そのあと、Claude は、`changed-behaviors.yaml` の CB-001 と CB-004 の「画面に影響が無い理由」を直す。CB-001 の理由は、design.md の「変えた動きの一覧の形」の節の見本の CB-001 の文にする。この文は「(Issue #445 の決めた方式)」を含む。YAML は、引用符で囲んでいない値の中の、空白のあとの `#` から行末までを注記として読む。そのため、今の CB-001 の理由は「(Issue」で切れて読まれる。Claude は、CB-001 の理由の値を引用符で囲み、文の最後まで読まれるようにする。

  CB-004 の理由には、次の4つを書く。1つ目は、PDF の文字の位置が 1〜2pt ずれることである。2つ目は、PDF から写した文字が「～」(U+FF5E)でなく「〜」(U+301C)になることである。3つ目は、頁の数、フォント、文字の大きさ、表の色、改頁の位置、頁ごとの文字は、要件10の受入基準1に書いた範囲で Java 版と同じであることである。4つ目は、所有者が 2026-11-07 に受け入れたことである。今の CB-004 の理由は「配置」も同じと書いているが、文字の位置はずれるので、Claude は「配置」を外す。

  Claude は、`changed-behaviors.yaml` の頭の注記に、design.md の「changed-behaviors.yaml」の節の3種類の項目と、種類ごとに「画面に影響が無い理由」に書くことを足す。まとまりの spec で項目を足す Claude が、この注記を読んで理由を書くためである。Claude は、項目の数と `match` を変えない。

  Claude は、`.kiro/specs/backend-go-replacement/progress.md` の、段階2の PR の表の下に、大タスク16の PR で PDF の比べ方と比べるデータと変えた動きの一覧を直したことを1文で書く。

  このタスクは、16.2 と同じ Go のパッケージ `backend/compat/harness` のテストを変えるので、Claude は、このタスクを 16.2 のあとに行う。最後に、Claude は `/verify-backend` の Go 版の手順(`run-check.sh backend-go make check`)と `run-check.sh backend-go make compat` と `run-check.sh backend-go make compat-cross` を通して PR を出す。
  - 完了の確かめ方: 理由を直す前は `TestChangedBehaviors_OwnerDecidedItems` の場合「CB-001 と CB-004 の理由に、どこが変わるかが書いてある」が失敗し、直したあとは `make check` と `make compat` と `make compat-cross` が成功し、PR の CI の `backend-compat` と `backend-test` が成功する
  - 受入基準とテストの対応: 要件9の受入基準8(所有者が変えると決めた4つの動きを一覧に載せ、違いが出る動きでは、どこが変わるかと所有者が受け入れたことを書く)は、`match_test.go` の `TestChangedBehaviors_OwnerDecidedItems` の場合「所有者が変えると決めた4つの動きの理由に、所有者が 2026-11-07 に受け入れたことが書いてある」と「CB-001 と CB-004 の理由に、どこが変わるかが書いてある」で確かめる。要件9の受入基準9(所有者が受け入れた違いを、どこが変わるかと受け入れた日を添えて一覧に載せる)は、同じテストの場合「所有者が受け入れたと書いた理由は、どれも受け入れた日を持つ」と、`changed-behaviors.yaml` の頭の注記を読んで確かめる。まとまりの spec を進める途中で見つかった違いを所有者に示して決めてもらう手順は、Claude の進め方の決まりなので、Claude は、まとまりの spec の PR の本文と変えた動きの一覧を読んで確かめる
  - _要件: 9.8, 9.9_
  - _依存: 16.1, 16.2_

- [x] 6. 切り替えの出荷より前に入れる本番の設定の変更を入れる(PR 4-1)
- [x] 6.1 タスク定義と Redis の秘密の値に Go 版が読む値を足し、PR を出す

  Claude は、`terraform/modules/ecs/main.tf` のタスク定義に環境変数 `KEIREKIPRO_ENV=prod` を足し、`terraform/main.tf` の `keirekipro/redis` の秘密の値にキー `redis-username` を足す。Java 版が読む値は変えない。Claude は `/verify-terraform` を通して PR を出す。PR 4-1 は terraform のファイルだけを変えるので、所有者の承認を待たずに、品質チェックに通ると main に入る。本番の設定は、main に入っただけでは変わらない。

  PR の CI は `terraform plan` を動かさないので、Claude は、PR の本文と所有者への返事に、次の3つを書く。

    - 1つ目は、PR が main に入ったあと、所有者が `terraform-apply.yaml` を `plan_only` にチェックを付けて動かすことと、うまくいったときに実行の概要に「本番には適用していません」が出ることである
    - 2つ目は、その実行の plan の差分で変わるはずのリソースと値である。変わるはずのものは、タスク定義の環境変数 `KEIREKIPRO_ENV` の追加と、`keirekipro/redis` のキー `redis-username` の追加の2つである
    - 3つ目は、Claude がその実行の記録を確かめたあとに、所有者が `plan_only` を付けずに `terraform-apply.yaml` を動かすことと、本番に反映されたかの見分け方である。見分け方は、`keirekipro/redis` に `redis-username` があることである

  所有者が `plan_only` で動かしたあと、Claude は、`gh run view --log` でその実行の「Terraform Plan (差分の事前表示)」の記録を読み、plan の差分が PR の本文に書いたリソースと値だけであることを所有者に示す。
  - 完了の確かめ方: `/verify-terraform` が成功し、`git diff origin/main -- terraform/` の差分が、環境変数1つと秘密の値のキー1つの追加だけで、PR の本文に plan で変わるはずのリソースと値がある
  - 受入基準とテストの対応: 要件5の受入基準1(Java 版のままでも動く形で先に入れる)は、`git diff origin/main -- terraform/` の差分と、`plan_only` で動かした `terraform-apply.yaml` の plan の差分に、Java 版が読む値の変更と削除が無いことで確かめる
  - _要件: 5.1_

- [x] 7. 出荷の版の選び方と切り替えの手順書を入れる(PR 4-2)
- [x] 7.1 出荷する版を決めるスクリプトを作る

  Claude は、`.github/scripts/backend-deploy-impl.sh` とそのテストを、置き場に作る。このスクリプトは、入力 `current` `java` `go` と、今のタスク定義のイメージのタグを受け取り、版と、Dockerfile と、組み立ての文脈 `./backend` と、イメージのタグを返す。返すイメージのタグは、Java 版ではコミットの SHA、Go 版では `go-<SHA>` である。このスクリプトは、入力が `current` のときは、今のタスク定義のイメージのタグが `go-` で始まれば Go 版を、そうでなければ Java 版を選ぶ。
  - 完了の確かめ方: 検査用の写しで、`test-backend-deploy-impl.sh` が成功する
  - 受入基準とテストの対応: 要件5の受入基準2(1回の出荷で切り替えと戻し)は、`test-backend-deploy-impl.sh` の「go を選ぶと Go 版の Dockerfile と go- のタグ」「java を選ぶと Java 版の Dockerfile と SHA のタグ」の場合で、要件1の受入基準3と4(切り替えるまでは Java 版のまま出荷が成功する)と要件5の受入基準7(失敗したら Java 版のまま)は「current で今のタグが SHA なら Java 版」「current で今のタグが go- なら Go 版」の場合で確かめる
  - _要件: 1.3, 1.4, 5.2, 5.7_

- [x] 7.2 出荷のワークフローに入力 backend_impl を足す

  Claude は、`.github/workflows/release.yaml` と `backend-deploy.yaml` の完成版を、置き場に作る。`release.yaml` は、入力 `backend_impl` を受け取り、`backend-deploy.yaml` に渡す。`backend_impl` の既定の値は `current` である。`backend-deploy.yaml` は、最初のステップで `aws ecs describe-task-definition` を動かして今のタスク定義を読み、タスク7.1の `backend-deploy-impl.sh` で版を決め、決めた版をワークフローの要約に書く。Claude は、`backend-deploy.yaml` のそのあとの4つのステップを変えない。
  - 完了の確かめ方: 検査用の写しで、actionlint と `check-action-pinning.sh` と `node .github/scripts/tests/test-release-gate.mjs` が成功する
  - 受入基準とテストの対応: 要件5の受入基準2(1回の出荷で切り替えと戻しができる)と要件1の受入基準4(どの PR のあとでも出荷が成功する)は、actionlint が通る2つのワークフローで入力が渡ることと、タスク7.1の `test-backend-deploy-impl.sh` で確かめる
  - _要件: 1.3, 1.4, 5.2_

- [x] 7.3 切り替えの手順書を書く (並行可)

  Claude は、`.kiro/specs/backend-go-replacement/runbook.md` に、次の6つを書く。
  1. Claude は、切り替え、Java 版に戻す、もう一度切り替える、の3つの場面ごとに、design.md の「runbook.md」の6つの操作を、押す場所か打つコマンドと、うまくいったかの見分け方と一緒に書く
  2. Claude は、切り替えともう一度切り替えるの場面で、操作2(切り替えの前の手元での画面の確認)を操作3(切り替えの出荷)より前に置く
  3. Claude は、操作2で Claude がすることと、所有者が操作2で見分け方と違う操作か画面を見つけたら切り替えの出荷をしないことを書く
  4. Claude は、操作2に、design.md の「runbook.md」の節の操作2の段落に書いた、操作2が要る理由と、Claude が操作2を自分でできない理由を書く
  5. Claude は、要件5の受入基準3で決めた出荷の時間帯と、出荷を 20:00 の30分前までに終えることを書く
  6. Claude は、操作1(段階4の本番の設定の変更の反映)を、design.md の「段階ごとの PR」に書いた `terraform-apply.yaml` の2回の起動の手順のとおりに、`plan_only` にチェックを付けた1回目と、チェックを外した2回目に分けて書く
  - 完了の確かめ方: runbook.md に3つの場面と6つの操作があり、操作ごとに見分け方があり、操作1に1回目と2回目の起動があり、切り替えともう一度切り替えるの場面で操作2が操作3より前にあり、操作2に、操作2が要る理由と、Claude が操作2を自分でできない理由がある
  - 受入基準とテストの対応: 要件5の受入基準3と4(切り替えの手順書を作り、出荷の時刻を所有者が選ぶ)と要件7の受入基準1(所有者がする6つの操作)と受入基準2(6つのほかの操作を、理由を添えて所有者に頼む)は、テストでなく、runbook.md の本文で確かめる。手順書は文書なので、テストは無い
  - _要件: 5.3, 5.4, 7.1, 7.2_
  - _対象の部品: runbook.md_

- [x] 7.4 所有者に置いてもらい、テストを流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、`.github/scripts/tests/` のテストを Linux のコンテナで流し、shellcheck と actionlint を流して PR を出す。
  - 完了の確かめ方: すべてのテストと shellcheck と actionlint が成功し、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」(入力の既定が `current` なので、出荷しても今の版のまま)の欄がある
  - 受入基準とテストの対応: 要件7の受入基準3(承認が要る理由と、main に入れたときに本番で起きることを示す)は、`gh pr view` で読んだ PR の本文で確かめる
  - _要件: 7.3_

- [x] 8. 50の操作の確認を必須にし、応答の時間を測る(PR 4-3)
- [x] 8.1 50の操作がすべて筋書きに出てくることを必須にする

  Claude は、タスク3.10で作った定数 `requireAllOperations` を `true` にする。Claude は、`TestCoverage_Operations` に、design.md の「cross」の10の操作がそれぞれ `modes` に `cross` を持つ筋書きに出てくることと、design.md の「perf」の11の操作がそれぞれ `modes` に `perf` を持つ筋書きに出てくることの確認を足す。足りない筋書きがあれば、Claude は、その筋書きを足す。
  - 完了の確かめ方: `run-check.sh backend-go go test -tags compat -run TestCoverage ./compat/...` が成功する
  - 受入基準とテストの対応: 要件9の受入基準1(画面が使うすべての操作を同じにする)は `TestCoverage_Operations` で、要件13の受入基準6(切り替えの前に版をまたぐ確認がある)と要件9の受入基準7(決めた操作の時間を比べる)の筋書きがそろっていることは、判定の関数の単体テストに足す `TestCoverageJudge_CrossOperationsMissing` と `TestCoverageJudge_PerfOperationsMissing` で確かめる
  - _要件: 9.1, 9.7, 13.6_

- [x] 8.2 応答の時間を測り、幅を超えた操作を直す

  Claude は、`run-check.sh backend-go make compat-perf` を動かし、11の操作の95パーセンタイルと、PDF の同時2件のメモリの最大と、起動の時間を `progress.md` に書く。幅を超えた操作があれば、Claude は、要件9の受入基準7のとおりに Go 版を直して測り直し、直せなければ操作と測った値を所有者に報告する。メモリが 1792MB を超えたら、PDF の同時の数を1に下げて測り直し、それでも超えたら所有者に報告する。
  - 完了の確かめ方: `make compat-perf` が成功し、progress.md に測った値の表がある
  - 受入基準とテストの対応: 要件9の受入基準7(主な操作の応答の時間を Java 版と比べ、決めた幅に収める)は、`perf_test.go` の `TestPerf_AllOperationsWithinTolerance`、`TestPerf_PDFMemoryWithin1792MB` で確かめる
  - _要件: 9.7_

- [x] 8.3 品質チェックと Java 版と Go 版を比べる検査を通し、変えた動きの一覧と手順書を所有者に示して PR を出す

  Claude は、`/verify-backend` と `run-check.sh backend-go make check` と `make compat` と `make compat-cross` を通して PR を出す。Claude は、PR を出したときの返事で、`changed-behaviors.yaml` の全体と runbook.md を所有者に示す。
  - 完了の確かめ方: `make check` と `make compat` と `make compat-cross` が成功し、PR の CI の `backend-test` が成功する
  - 受入基準とテストの対応: 要件9の受入基準6(切り替えの前に一覧を見られる)は、テストでなく、所有者への返事に一覧の全体を載せたことで確かめる
  - _要件: 9.6_

- [x] 9. 本番の切り替えを確かめて記録する(段階5)
- [x] 9.1 切り替えの前に、手元で Go 版に繋いだ画面を所有者に確かめてもらう

  Claude は、design.md の「runbook.md」の「手元での画面の確認で Claude がすること」の9つの箇条のとおりに、次の順に進める。
  1. Claude は、本体のフォルダを main の最新にし、compose のプロジェクト名が `keirekipro` でないコンテナと `backend-go` のコンテナを消す
  2. Claude は、本体のフォルダで `bash start-dev.sh` を動かす
  3. Claude は、`backend-go` の差し込みの元が本体のフォルダの `backend` であることを確かめ、`react` のコンテナを止め、繋ぎ先を Go 版にした画面の開発サーバをホストの 5173 に起動する
  4. Claude は、runbook.md の操作2である切り替えの前の手元での画面の確認が要る理由と、Claude がその確認を自分でできない理由を添えて、所有者が開く URL `http://localhost:5173` と操作2を示す
  5. Claude は、所有者の「確かめた」を受けて、確認の間の `backend-go` のログに 5xx の行が無いかを読み、読んだ結果を所有者に示す
  6. Claude は、繋ぎ先を Go 版にした画面の開発サーバを動かしている1回きりのコンテナを止め、本体のフォルダで `bash start-dev.sh` を動かして、Java 版に繋いだ画面の開発サーバを起動し直す

  所有者が、runbook.md の操作2の見分け方と違った操作と画面に出た文を会話に書いたときは、Claude は、切り替えを進めず、その違いの原因を直す PR を出し、その PR が main に入ってからこのタスクをやり直す。
  - 完了の確かめ方: 所有者が会話で「確かめた」と書き、Claude の返事に Go 版のログの 5xx の行の有無があり、1回きりのコンテナが止まり、`react` のコンテナで Java 版に繋いだ画面が動いている
  - 受入基準とテストの対応: 要件7の受入基準2(6つのほかの操作を、理由を添えて所有者に頼む)は、テストでなく、所有者への返事で確かめる
  - _要件: 7.2_

- [x] 9.2 切り替えの出荷の結果を確かめて所有者に報告する

  Claude は、所有者が会話で「切り替えた」と書いたら、`gh run view` で出荷の結果を読み、`aws ecs describe-services` と `describe-task-definition` で動いているタスクのイメージのタグが `go-` で始まることを確かめ、CloudWatch Logs の `/ecs/keirekipro-backend` で出荷のあとの Go 版のログに 5xx の行が無いかを読む。Claude は、確かめた結果と、所有者が画面で確かめる操作(runbook.md の操作5)を、1つの返事で示す。AWS を読む権限が無いときは、所有者に打つコマンドを1つずつ示す。
  - 完了の確かめ方: 所有者への返事に、出荷の結果、タスクのイメージのタグ、5xx の行の有無、画面で確かめる操作がある
  - 受入基準とテストの対応: 要件5の受入基準5(切り替えの出荷の結果を確かめて所有者に報告する)は、テストでなく、所有者への返事で確かめる
  - _要件: 5.5_
  - _依存: 9.1_

- [x] 9.3 進み具合の表を「本番で動いている」にして PR を出す

  Claude は、所有者が画面での確認を終えたと書いたら、`progress.md` の5つのまとまりの状態を「本番で動いている」にし、段階5の終えた日を書いて PR を出す。
  - 完了の確かめ方: progress.md の5つのまとまりが「本番で動いている」で、PR が main に入る
  - 受入基準とテストの対応: 要件7の受入基準4(まとまりごとの進み具合を1か所で見られる)は、テストでなく、progress.md の本文で確かめる
  - _要件: 7.4_

- [x] 10. Java 版のコードと、Java 版と Go 版を比べる検査を消し、開発環境の名前を戻す(PR 6-1)
- [x] 10.1 Java 版を消してよいかを所有者に尋ねる

  Claude は、切り替えの出荷から7日以上たったら、要件6の受入基準1で決めた尋ね方のとおりに、Java 版を消してよいかを所有者に尋ね、Go 版で見つかった不具合を Issue の一覧で示す。所有者が「まだ」と答えたら、Claude は大タスク10を進めない。
  - 完了の確かめ方: 所有者が会話で「Java 版を消してよい」と答えている
  - 受入基準とテストの対応: 要件6の受入基準1(所有者が消してよいと答えるまで Java 版を消さない)は、テストでなく、所有者への問いと答えで確かめる
  - _要件: 6.1_

- [x] 10.2 マイグレーションとフォントを新しい場所に写し、Go 版の起動を Apply にする

  Claude は、マイグレーションのファイルを `backend/db/migrations/` に、フォントを `backend/assets/fonts/` に写し、`migrations.go` と `sqlc.yaml` と `docker/backend-go/Dockerfile.prod` が読む場所を直し、Go 版の起動を `Apply` にする。写す元の `backend/src/main/resources/` のファイルは、タスク10.3で Java 版のコードと一緒に消す。
  - 完了の確かめ方: `run-check.sh backend-go go test ./internal/platform/migrate/... ./cmd/keirekipro/...` と `docker build -f docker/backend-go/Dockerfile.prod backend` が成功する
  - 受入基準とテストの対応: 要件12の受入基準4(履歴の続きとして表の形を変える)は、`migrate_integration_test.go` に足す `TestApply_EmptyDBThenValidate` と、`main_test.go` の `TestRun_UsesApplyMode` で確かめる
  - _要件: 12.4_

- [x] 10.3 Java 版のコードと、Java 版と Go 版を比べる検査を消す

  Claude は、Java 版のコード、Gradle の設定と wrapper、`docker/backend/`、ArchUnit のテスト、`backend/compat/` を消す。Claude は、消す前に、`backend/compat/changed-behaviors.yaml` を `.kiro/specs/backend-go-replacement/changed-behaviors.yaml` に移す。Claude は、design.md の「消す一覧」の冒頭に書いた、Java 版と一緒に消えるものも消す。Java 版と一緒に消えるものは、`backend/.vscode/`、`backend/.gitignore` の Spring Initializr の行、Gradle の Flyway のプラグイン、PMD と OpenTelemetry の設定である。作業を終えるときの確認のフックが Java 版の品質チェックの記録を求めたら、Claude は、Java 版のコードを消したので Java 版の品質チェックを動かせないことを、報告に書く。
  - 完了の確かめ方: `git ls-files backend | grep -E '\.java$|gradle|compat/'` が何も返さず、changed-behaviors.yaml が spec のフォルダにあり、`run-check.sh backend-go make check` が成功する
  - 受入基準とテストの対応: 要件6の受入基準2(Java 版のコードを消す)は、`git ls-files` の結果で確かめる。ArchUnit のテストと Gradle の設定を消すのは所有者の承認が要る変更なので、Claude は、タスク10.9で、PR の本文の「承認が要る理由」にこのことを書く
  - _要件: 6.2_

- [x] 10.4 開発環境の名前と確認の経路を戻し、verify のスキルを Go 版だけにする

  Claude は、`docker/backend-go/` を `docker/backend/` に、compose の `backend-go` を `backend` に、`run-check.sh` の `backend-go` を `backend` に戻し、`run-check.sh` の `/repo` の差し込みを消す。Claude は、`start-dev.sh`、`.claude/scripts/parallel/ui.sh`、`tests/test-ui.sh`、`verify-ui` のスキルの確認の経路を `/healthz` に替える。Claude は、`verify-backend` と `verify-all` のスキルの backend の手順を、`bash .claude/scripts/parallel/run-check.sh backend make check` の1つだけにする。スキルを言語に依存しない書き方にするのは、大タスク13で行う。
  - 完了の確かめ方: `bash .claude/scripts/parallel/tests/test-run-check.sh` と `bash .claude/scripts/parallel/tests/test-ui.sh` と `run-check.sh backend make check` が成功し、2つのスキルの本文に Gradle のコマンドが無い
  - 受入基準とテストの対応: 要件6の受入基準3(Go 版だけで今のとおりに動く)は、`test-run-check.sh` の「backend の領域で make check を動かす」と `test-ui.sh` の「/healthz で起動を確かめる」の場合で確かめる
  - _要件: 6.3_

- [x] 10.5 CI の仕事と作業を終えるときの確認のフックを Go 版だけにする

  Claude は、次の完成版を置き場に作る。Claude は、`ci.yaml` から、見分け `backend_java` と `backend_compat` と、仕事 `backend-java` と `backend-compat` を消し、`backend-test` が見る仕事を `backend-go` だけにし、`docker-smoke` の分岐の Dockerfile と、見分け `backend_go` の `docker/backend-go/**` を、`docker/backend/` の下に替える。Claude は、見分け `backend_go` のマイグレーションのファイルの形を、タスク10.2で移した `backend/db/migrations/**` に替える。Claude は、見分け `backend_go` から、`backend/go.mod` があることの条件を消す。`backend-test-verdict.sh` とそのテストは、`backend-go` の結果だけで判定する形にする。`check-verify-before-stop.sh` とそのテストは、`backend/` の下の変更に Go 版の記録だけを求める形に戻す。
  - 完了の確かめ方: 検査用の写しで、actionlint と `check-action-pinning.sh` と `test-backend-test-verdict.sh` と `test-check-verify-before-stop.sh` が成功し、`ci.yaml` の見分け `backend_go` に `backend/db/migrations/**` と `docker/backend/**` と `backend/assets/**` がある
  - 受入基準とテストの対応: 要件6の受入基準2と3(Java 版だけが使っていた品質チェックと CI の設定を消し、Go 版だけで今のとおりに動く)は、`test-backend-test-verdict.sh` の「backend-go だけを見る」の場合と、`test-check-verify-before-stop.sh` の「backend の変更に Go 版の記録を求める」の場合で確かめる
  - _要件: 6.2, 6.3_

- [x] 10.6 依存のグラフと必須の検査を Go 版に替える

  Claude は、次の完成版を置き場に作る。`dependency-review.yaml` の仕事 `dependency-graph-generate` と `dependency-graph-submit` と、`dependency-graph.yaml` の main への push の送信を、次のように替える。`dependency-graph-generate` は `go mod verify` に、`dependency-graph-submit` と main への push の送信は `actions/go-dependency-submission` v2.0.3(`go-mod-path: backend/go.mod`、`go-build-target: backend/cmd/keirekipro/main.go`)に替える。`guardrails.yaml` から `gradle-wrapper` の仕事を消し、`check-gradle-wrapper.sh` とそのテストを消す。`.github/audit/required-checks.json` から `gradle-wrapper` の行を消す。
  - 完了の確かめ方: 検査用の写しで、actionlint と `check-action-pinning.sh` と `test-check-audit-skipped-required.sh` が成功し、`guardrails.yaml` に `gradle-wrapper` の仕事が無く、`required-checks.json` に `gradle-wrapper` の行が無く、`check-gradle-wrapper.sh` とそのテストが無い
  - 受入基準とテストの対応: 要件6の受入基準2(Java 版だけの品質チェックを消す)は、完了の確かめ方に書いた `guardrails.yaml` と `required-checks.json` と `check-gradle-wrapper.sh` の3つの確認の結果と、`test-check-audit-skipped-required.sh` が今の期待一覧で成功することで確かめる
  - _要件: 6.2_

- [x] 10.7 Dependabot と脆弱性の直しとイメージの検査と週次の報告から Java 版の分を消す

  Claude は、次の完成版を置き場に作る。`dependabot.yml` から、`gradle` の項目と、docker の項目の `backend/compat/` の2つのフォルダを消す。`backend-vuln-fix.yaml` と `backend-vuln-fix.sh` から Java 版の仕事を消し、Go の仕事が `golang` のイメージの版を上げる場所を `docker/backend/` の2つの Dockerfile だけにする。これは、design の審査で D3-3-1 として残った、`backend-vuln-fix` が版を上げる場所の一覧への答えである。`container-scan` の2つのワークフローと `mutation-report.yaml` と `record-mutation-metrics.sh` と `collect-coverage.sh` から、Java 版の分を消す。`container-scan` の2つのワークフローの Go 版の仕事が読む Dockerfile は、変更の見分けと組み立ての指定の両方で `docker/backend/Dockerfile.prod` に替える。
  - 完了の確かめ方: 検査用の写しで、actionlint と、`test-backend-vuln-fix.sh` と `test-check-container-scan.sh` と `test-record-mutation-metrics.sh` と `test-collect-coverage.sh` が成功し、`git grep -n compat/fake -- .github` が何も返さず、`dependabot.yml` に `gradle` の項目が無い
  - 受入基準とテストの対応: 要件6の受入基準2(Java 版だけが使っていた品質チェックと CI の設定を消す)は、`test-backend-vuln-fix.sh` の「標準ライブラリの脆弱性で docker/backend の2つの Dockerfile を上げる」の場合と、`git grep` の結果で確かめる
  - _要件: 6.2_

- [x] 10.8 出荷のワークフローから版の選び方を消す

  Claude は、`release.yaml` と `backend-deploy.yaml` から入力 `backend_impl` と版の見分けを消し、組み立てる Dockerfile を `docker/backend/Dockerfile.prod` にした完成版を、置き場に作る。Claude は、`backend-deploy-impl.sh` とそのテストを消す。
  - 完了の確かめ方: 検査用の写しで、actionlint と `check-action-pinning.sh` と `node .github/scripts/tests/test-release-gate.mjs` が成功し、`git grep -n backend_impl -- ':!.kiro/specs/'` が何も返さない
  - 受入基準とテストの対応: 要件6の受入基準2(出荷の設定から Java 版の分を消す)は、`git grep` の結果と actionlint で確かめる
  - _要件: 6.2_

- [x] 10.9 所有者に置いてもらい、品質チェックを通して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、`.github/scripts/tests/` と `.claude/` のテストを Linux のコンテナで流し、shellcheck と actionlint と `/verify-backend` と `run-check.sh backend make check` を通す。PR の本文の「承認が要る理由」に、GitHub の ruleset から `gradle-wrapper` を外す操作と、画面で押す場所と、外せたかの見分け方を書く。
  - 完了の確かめ方: すべてのテストと `make check` が成功し、`git grep -n docker/backend-go -- ':!.kiro/specs/'` が何も返さず、所有者が ruleset から `gradle-wrapper` を外したあと、PR の必須の検査がすべて成功する
  - 受入基準とテストの対応: 要件6の受入基準3(Java 版を消したあとも、Go 版だけで今のとおりに動く)は `make check` と PR の CI の結果で、要件7の受入基準2と3(所有者に頼む操作と理由)は `gh pr view` で読んだ PR の本文で確かめる
  - _要件: 6.3, 7.2, 7.3_

- [x] 11. 段階6の本番の設定の変更を入れる(PR 6-2)
- [x] 11.1 タスク定義と ALB と Redis の秘密の値から Java 版の値を消し、PR を出す

  Claude は、`terraform/modules/ecs/main.tf` から `SPRING_PROFILES_ACTIVE` と `JAVA_TOOL_OPTIONS` を消し、コンテナのヘルスチェックのパスを `/healthz` にする。Claude は、`terraform/modules/alb/` のターゲットグループのヘルスチェックのパスを `/healthz` にし、`terraform/main.tf` の `keirekipro/redis` から `spring.data.redis.*` のキーを消す。Claude は `/verify-terraform` を通して PR を出す。所有者が PR 6-2 の terraform の変更を本番に反映したかの見分け方は、`aws elbv2 describe-target-groups` で読んだターゲットグループのヘルスチェックのパスが `/healthz` であることである。PR 6-2 は、PR 4-1 と同じく terraform のファイルだけを変えるので、所有者の承認を待たずに、品質チェックに通ると main に入る。

  Claude は、PR の本文と所有者への返事に、タスク6.1と同じ形で、次の3つを書く。

    - 1つ目は、所有者が `terraform-apply.yaml` を `plan_only` で動かすことである
    - 2つ目は、plan で変わるはずのリソースと値であり、design.md の「本番の設定の値の変わり方」の表の段階6の列のとおりである
    - 3つ目は、Claude がその実行の記録を確かめたあとに、所有者が `plan_only` を付けずに `terraform-apply.yaml` を動かすことである

  所有者が `plan_only` で動かしたあと、Claude は、`gh run view --log` でその実行の plan の差分を読み、PR の本文に書いたリソースと値だけであることを所有者に示す。
  - 完了の確かめ方: `/verify-terraform` が成功し、`git diff origin/main -- terraform/` の差分が design.md の「本番の設定の値の変わり方」の表の段階6の列と一致し、PR の本文に plan で変わるはずのリソースと値がある
  - 受入基準とテストの対応: 要件6の受入基準2(本番の設定から Java 版の分を消し、所有者が反映する)は、`git diff origin/main -- terraform/` の差分と、`plan_only` で動かした `terraform-apply.yaml` の plan の差分で確かめる
  - _要件: 6.2_

- [x] 12. Go 版の /actuator/health を消す(PR 6-3)
- [x] 12.1 /actuator/health を呼ぶ設定が無いことを確かめてから消し、PR を出す

  Claude は、`git grep -n 'actuator/health' -- ':!.kiro/specs/'` を動かし、その経路を呼ぶ設定とスクリプトが残っていないことを確かめる。残ってよいのは、Java と Spring を前提にした記述を書き換える PR 6-4 で書き換える文書の行だけである。Claude は、`internal/httpapi/health.go` から `/actuator/health` を消し、`/healthz` だけにする。Claude は、`/verify-backend` と `run-check.sh backend make check` を通して PR を出す。
  - 完了の確かめ方: `git grep` の結果が文書の行だけで、`make check` が成功する
  - 受入基準とテストの対応: 要件6の受入基準3(Go 版だけで今のとおりに動く)は、`health_test.go` の `TestHealth_ActuatorPathRemoved`(`/actuator/health` に 404)と `TestHealth_UpAndDown` で確かめる
  - _要件: 6.3_

- [x] 13. Java と Spring を前提にした記述を書き換える(PR 6-4)
- [x] 13.1 言語を書いてよい文書を Go 版に合わせて書き直す (並行可)

  Claude は、`README.md`、`backend/CLAUDE.md` と `backend/` の中のほかの説明、`.kiro/steering/tech.md`、`doc/` の設計図(`DB設計/` `インフラ設計/` `クラス図/` `シーケンス図/` `モデル図/` `ログ設計/`)を、Go 版の作りに合わせて書き直す。Java 版のクラス図は、Go 版のパッケージの図に替える。
  - 完了の確かめ方: 書き直した文書に Java 版の作りの記述が残っていない
  - 受入基準とテストの対応: 要件15の受入基準1と2(Java と Spring を前提にした記述を書き換え、言語を書いてよい文書を限る)は、テストでなく、タスク13.4の語の検査の結果と文書の本文で確かめる
  - _要件: 15.1, 15.2_
  - _対象の部品: 段階6の削除と書き換え_

- [x] 13.2 言語に依存しない書き方にする文書を書き換える (並行可)

  Claude は、ルートの `CLAUDE.md` と `REVIEW.md`、スキル(`verify-backend` `verify-all` `verify-ui` `kiro-impl` `retrospective` `goal-fix-tests` `vuln-watch`)、`.kiro/settings/rules/spec-writing.md` と `owner-writing.md`、`.kiro/settings/templates/specs/design.md`、`.kiro/steering/structure.md` と `product.md`、`doc/開発フロー/` の4つの手順書から、言語と道具の名前を消し、「backend の品質チェック」「backend の変異テスト」のように書く。spec-writing.md の「`./gradlew check`」の例も、言語に依存しない例に替える。
  - 完了の確かめ方: 書き換えた文書に、語の一覧の語が残っていない
  - 受入基準とテストの対応: 要件15の受入基準3(ルートの CLAUDE.md、スキル、手順書を言語に依存しない書き方にする)は、テストでなく、タスク13.4の語の検査の結果で確かめる
  - _要件: 15.3_
  - _対象の部品: 段階6の削除と書き換え_

- [x] 13.3 設定とスクリプトを Go 版の道具に替える

  Claude は、`.claude/scripts/` の `session.sh` と vuln-watch のスクリプト、`docker/`、`compose.yaml`、`start-dev.sh`、`terraform/` の説明の行、`.gitignore` の Java 版の分を、Go 版の道具に替えるか消す。Claude は、`.claude/settings.json` と `.claude/hooks/check-encoding.sh`(`.go` を足し、`.java` を消す)と `.github/` のワークフローとスクリプトと設定の完成版を、置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`.claude/` と `.github/scripts/tests/` のテストと actionlint が成功する
  - 受入基準とテストの対応: 要件15の受入基準1(設定の記述を書き換える)は、`check-encoding.sh` のテストに足す「.go を対象にする」の場合と、13.4 の語の検査の結果で確かめる
  - _要件: 15.1_
  - _依存: 13.1_

- [x] 13.4 Java 版だけの名前が残っていないことを確かめ、PR を出す

  Claude は、Java 版のコードを消す PR 6-1 で消す前の `backend/gradle/libs.versions.toml` と `backend/build.gradle` と `docker/backend/` の Dockerfile を `git show` で読み、Go 版が使わない部品と道具と土台のイメージの名前を、design.md の語の一覧に足す。Claude は、`git grep -n -i -o -E '(^|[^[:alnum:]])(<語の一覧>)[[:alnum:]_]*'` を、言語を書いてよいファイルと `.kiro/specs/` を除いて動かし、`javascript` で始まる語を除く。残った語の行は、残す理由を添えて PR の本文に並べる。Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、すべてのテストと shellcheck と actionlint と `/verify-all` を通して PR を出す。
  - 完了の確かめ方: 語の検査で残った行が、`flyway_schema_history` のように Java 版を消したあとも使う名前の行だけで、PR の本文にその行と理由がある
  - 受入基準とテストの対応: 要件15の受入基準4(Java 版だけが使う言語と道具の名前が残っていない)は、語の検査の結果で確かめる
  - _要件: 15.1, 15.4, 7.3_

- [x] 14. 使っていないものを消す(PR 6-5)
- [x] 14.1 compose と .gitignore の使っていないものを消す (並行可)

  Claude は、`compose.yaml` のボリューム `vendor`(`named-vendor`)と frontend のポート `6006:6006` と、`.gitignore` の `output.sh` と `output_result.txt` を消す。
  - 完了の確かめ方: `docker compose config` が成功し、`start-dev.sh` で開発環境が起動する
  - 受入基準とテストの対応: 要件16の受入基準1と3(使っていないものを、所有者が消してよいとしたものに限って消す)は、`docker compose config` の成功と、消したものが所有者の消してよいとした一覧にあることで確かめる
  - _要件: 16.1, 16.3_

- [x] 14.2 frontend の使っていない部品を消す (並行可)

  Claude は、frontend の `package.json` と `pnpm-lock.yaml` から `@react-router/node` と `@react-router/dev` を消す。
  - 完了の確かめ方: frontend のテストが成功する
  - 受入基準とテストの対応: 要件16の受入基準1と3(使っていないものを、所有者が消してよいとしたものに限って消す)は、部品を消したあとの frontend の型の検査とテストの成功で確かめる
  - _要件: 16.1, 16.3_

- [x] 14.3 ui.sh の dind と、使わない3つのスキルを消す (並行可)

  Claude は、`.claude/scripts/parallel/ui.sh` の `KP_UI_SERVICES` から `dind` を消し、`tests/test-ui.sh` を合わせる。Claude は、スキル `kiro-discovery` と `kiro-validate-design` と `kiro-spec-batch` を消し、ルートの `CLAUDE.md` と、スキル `kiro-spec-design` と `kiro-spec-init` の `SKILL.md` の、この3つを名指す行を、消したことに合わせて直す。
  - 完了の確かめ方: `bash .claude/scripts/parallel/tests/test-ui.sh` が成功し、`git grep -n -E 'kiro-discovery|kiro-validate-design|kiro-spec-batch' -- ':!.kiro/specs/'` が何も返さない
  - 受入基準とテストの対応: 要件16の受入基準1と3(使っていないものを、所有者が消してよいとしたものに限って消す)は、`test-ui.sh` の「起動するサービスに dind を含まない」の場合と、`git grep` の結果で確かめる
  - _要件: 16.1, 16.3_

- [x] 14.4 品質チェックを通し、Issue #445 を閉じる PR を出す

  Claude は、`/verify-frontend` と、`.claude/scripts/parallel/tests/` のテストを通し、PR の本文に `Closes #445` を書いて PR を出す。この PR はスキルを消すゲート設定の変更を含むので、Claude は、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄を書く。
  - 完了の確かめ方: `/verify-frontend` とテストが成功し、PR の本文に `Closes #445` と、「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄がある
  - 受入基準とテストの対応: 要件1の受入基準8(すべてを終えた PR でだけ Issue #445 を閉じる)は、`gh pr view` で読んだ PR の本文と、大タスク10から13の PR が main に入っていることで確かめる。要件7の受入基準3(承認が要る理由と、main に入れたときに本番で起きることを示す)は、`gh pr view` で読んだ PR の本文で確かめる。要件16の受入基準2(消す一覧を設計に書く)は、design.md の「消す一覧」で満たしてある
  - _要件: 1.8, 7.3, 16.2_

## 実装のメモ

- PR の分け方と進め方: 次の5つのとおりに進める。
  - 1回の起動で進める範囲: `/kiro-impl` は、1回の起動で、`_保留:_` の無い大タスクだけを進め、最後の `/kiro-validate-impl` と `/ship` で1つの PR を出す
  - 保留の条件の確かめ方: 所有者が次の PR のために `/kiro-impl backend-go-replacement` を打ったら、親の会話の Claude は、Step 3 でタスクを1つずつ実装する繰り返しを始める前に、`gh pr list` と `gh pr view` で、次の大タスクの `_保留:_` の条件が満たされたかを確かめる
  - 条件を満たしたときと満たしていないとき: 満たされていれば、親の会話の Claude は、main から新しいブランチを作り、次の大タスクの小タスクの `_保留:_` の行だけを消してコミットしてから進める。満たされていなければ、何が足りないかを所有者に示して止まる
  - `terraform-apply.yaml` の実行の確かめ方: `_保留:_` の条件が `terraform-apply.yaml` の実行のときは、親の会話の Claude は、`gh run list --workflow terraform-apply.yaml` と `gh run view --json jobs` で、PR が main に入った時刻より後の実行のうち、ステップ「Terraform Apply」が飛ばされずに成功した実行があることを確かめる
  - 大タスク1のブランチ: 大タスク1は、今のブランチ `refactor/replace-backend-with-go` で進める
- `/kiro-validate-impl` の範囲: `/kiro-validate-impl` は、その PR で進めた大タスクだけを判定する。`_保留:_` のまま残した大タスクは、未完了として扱わない
- 受入基準の確かめ方: 要件の受入基準のうち、Claude の進め方の決まり(要件1の受入基準1と2と6、要件2、要件7、要件8)と、文書と PR の本文と所有者への返事で満たすものは、テストのコードでなく、「受入基準とテストの対応」の行に書いた文書か記録を読んで確かめる。要件2の受入基準1から4(設計を書く前に、今と同じにできるかが分からない動きを洗い出し、試しに作って確かめる)の結果は、Claude が段階1の記録として research.md に書き終えてある
- 置き場: Claude は、`.github/` と `.claude/hooks/` と `.claude/settings.json` の下のファイルの完成版を、作業フォルダの中の `.claude/.state/backend-go-replacement/place-<大タスクの番号>/` に、本来のパスと同じフォルダの形で作る。`.claude/.state/` は git の管理外である。`.claude/scripts/` と `.claude/skills/` は Claude が直接書ける
- 所有者に置いてもらう: Claude は、所有者に、置き場から本来の場所への `cp -r <置き場>/. <本来の場所>/` を、絶対パスで書き、置き場ごとの `cp` を `&&` でつないだ1つのコマンドで示し、置く理由を添える。タスク1.10で、ファイルごとに `cp` を並べると打ち漏らすと、所有者に指摘されたためである。所有者が置いたあと、Claude は `cmp` で置き場と本来の場所を比べる。`cmp` が止められたら、Read で両方を読んで比べる
- `.github/` の置き場(タスク1.4で分かったこと): 許可の設定の `Write(.github/**)` は、作業フォルダの中の置き場の下の `.github/` にも当たり、Claude は書けない。そのため、Claude は `.github/` の下のファイルの完成版を、`.github/CLAUDE.md` のとおり、会話の scratchpad の `place-<大タスクの番号>/` に、本来のパスと同じフォルダの形で作る。scratchpad は会話ごとのフォルダなので、Claude は、大タスクの最後の小タスクで所有者に置いてもらうまで、同じ会話で進める
- 検査用の写し: Claude は、作業フォルダを `git archive HEAD` で scratchpad の一時フォルダに写し、まだコミットしていないファイルと置き場のファイルを本来のパスで重ねた写しで、置き場のファイルのテストを流す。まだリポジトリに無いファイルを `docker -v` で作業フォルダに重ねると、作業フォルダに0バイトのファイルが残るので、Claude はそうしない
- テストを流す環境: 大きなまとまりの途中の小タスクでは、Claude は、そのタスクで変えたファイルのテストだけを、この PC の Git Bash で流す。大きなまとまりの最後の小タスクでは、Claude は、`docker run --rm -v "<フォルダ>:/src:ro" alpine:3` で写しを読むだけの形で渡し、コンテナの中で別のフォルダに写してから、`apk add --no-cache bash perl git curl jq` のあとですべてのテストを流す。shellcheck は、CI の `guardrails.yaml` と同じく `koalaman/shellcheck:v0.11.0` に対象の `.sh` をまとめて渡し、actionlint は `rhysd/actionlint:1.7.12` で流す
- CI で動くスクリプト: CI のワークフローが呼ぶスクリプトを作るか直すときは、`.github/CLAUDE.md` の「CI で動くスクリプトを手元で確かめる」に従い、ランナーの CPU とファイルの権限を確かめる
- Go の品質チェックの動かし方: PR 2-1 が main に入ったあと、Claude は、Go 版のコードのテストを `bash .claude/scripts/parallel/run-check.sh backend-go <コマンド>` で動かす。途中の小タスクでは、そのタスクのパッケージの `go test` だけを動かし、`make check` と `make compat` は大きなまとまりの最後の小タスクで動かす。`make mutation-diff` は git の履歴が要るので CI でだけ動く
- Go のテストの飛ばしと検査の外し: Claude は、Go のコードに `t.Skip` と `//nolint` を書かない。タスク1.9で、escape-hatch の検査がこの2つを機械で見つけて PR を止めるためである。Claude は、Docker が要る結合テストを、Docker が無ければ失敗するように書く。`run-check.sh backend-go` と CI の `backend-go` の仕事は、どちらも Docker を使える
- 部品と道具の版: Claude は、design.md の「使う技術」の版が公開から72時間たっていればその版を、たっていなければ1つ前の版を使う。版は `backend/go.mod` に書き、`tool` の指定で道具の版も `go.mod` に集める
- 必須の検査の期待一覧: Claude は、`.github/audit/required-checks.json` を、大タスク10(PR 6-1)まで変えない
- ワークフローを変える PR: ワークフローを追加・変更・削除した PR では、Claude は、README のワークフローの一覧の表と Mermaid の図も直す
- Java 版と Go 版を比べる検査の報告の置き場(タスク1.5で決めたこと): `ci.yaml` の `backend-compat` は、`backend/compat/report/` の下のファイルを成果物 `backend-compat-report` に残す。Claude は、Java 版と Go 版を比べる検査を作るタスクで、違いの報告と、失敗したときの両方の版のコンテナのログを、このフォルダに書くように作り、このフォルダを `backend/.gitignore` に足す
- golangci-lint の版(タスク1.5で決めたこと): Claude は、`ci.yaml` の `backend-go` で golangci-lint の版を v2.15.0 に固定し、その版を `.github/ci-tool-versions.json` の excluded に載せた。週1回の自動の更新はこの版を上げない。Claude は、`docker/backend-go/Dockerfile` に同じ版を書き、版を上げるときは2か所を同じ PR で上げる
- CodeQL の Go の解析(タスク1.6で分かったこと): `codeql.yaml` には `actions/setup-go` の手順が無く、Go の行の組み立ては、GitHub Actions の機械に入っている Go と、`go.mod` の `toolchain` の指定による Go の自動の入手に頼る。Claude は、`backend/go.mod` を足す PR 2-2 で、CodeQL の `go` の仕事が成功したことを `gh run view` で確かめ、失敗したときは `setup-go` の手順を足す提案を所有者に出す
- PR の本文: この spec の PR の本文には、`Spec: .kiro/specs/backend-go-replacement` と `Refs: #445` を書く。所有者の承認が要る PR では、「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄を書き、PR を作ったときの所有者への返事に、この2つの欄をそのまま写す
- 公開のリポジトリ: Claude は、まだ直していないセキュリティの穴を、Issue、PR、コミット、spec の本文に書かない
- 公開の時刻の検査のテストの環境(タスク1.7で分かったこと): `test-check-dependency-cooldown.sh` は openssl と gnupg を使う。Linux のコンテナで流すときは、`apk add` に `openssl gnupg` を足す
- Go のモジュールの索引の読み方(タスク1.8で分かったこと): index.golang.org は1回の問い合わせに約4秒かかり、73時間分を順に読むと約10分かかって、判定の手順の5分の上限に収まらない。そのため `lib-gomod-index.sh` は、73時間を4時間ずつの区間(`GOMOD_INDEX_SEGMENT_HOURS`)に分け、約19本を同時に読む。design.md の「Dependabot と公開の時刻の検査と脆弱性の直し」にも、この読み方を書いた。`lib-gomod-index.sh` は、区間の中で、最後の行の時刻を秒に切り上げた値が区間の終わりと同じときも、次のページを読む(`-le`)。check-release-age.sh は、go.mod の go・toolchain・module・exclude・retract・tool・godebug・ignore の行を照らさない。Claude は、Dependabot が toolchain の行を変えるかを確かめていない
- Go の検査の外しの検知(タスク1.9で決めたこと): `check-escape-hatches.sh` は、`backend/` の下のすべての `.go` で、足した `.Skip(` `.SkipNow(` `.Skipf(` と `//nolint` と `// coverage-ignore`(go-test-coverage がカバレッジから外すコメント)を見つける。受け手の名前は `t` に限らない。gosec の `// #nosec` は見つけない。そのため、Claude は、タスク2.3で `.golangci.yml` を作るとき、gosec が `#nosec` のコメントに従わない設定にする。Claude は、タスク2.3で `Makefile` から golangci-lint と gremlins を呼ぶとき、設定のファイルを名前で指定する。承認の対象の6つのファイルと別の名前の設定のファイルを、道具が読まないようにするためである
- design の審査で残った記録: 次の5つを、それぞれ次のタスクで扱う。
  - D3-3-1: Java 版のコードを消す PR 6-1 の `backend-vuln-fix` が版を上げる場所の一覧である。design.md の「Dependabot と公開の時刻の検査と脆弱性の直し」に書き足したとおりに、タスク10.7で扱う
  - D5-1-1: Java 版のコードを消す PR 6-1 での `backend-vuln-fix.yaml` の Java 版の仕事の扱いである。タスク10.7で扱う
  - D3-3-2: 表の形の履歴の `description` の書き方である。タスク2.4で扱う
  - D3-2-2: Dependabot の docker の項目の `open-pull-requests-limit` である。タスク5.1で扱う
  - D3-1-6: Java 版と Go 版を比べる検査のコードを `make lint` が読むかである。タスク2.3で扱う
- コードの生成(タスク2.2で分かったこと): oapi-codegen は、設定のファイルに `output` があると `-o` を使わない。そのため `api/oapi-codegen.yaml` には `output` を書かず、Makefile が `-o` で出力の場所を渡す。sqlc は、問い合わせのファイルが1つも無いと失敗するので、Makefile は `db/queries/*.sql` があるときだけ sqlc を動かす。sqlc は設定のファイルのフォルダから相対のパスを読むので、`generate-check` は設定とマイグレーションと問い合わせを `cp --parents` で一時のフォルダに写して生成する。問い合わせを作るタスク(2.5 以降)で、Claude は `db/queries/` に SQL を置き、`make generate` で `internal/platform/database/sqlcgen/` を作る
- Java 版と Go 版を比べる検査の3つの入口(タスク2.3で決めたこと): Makefile の `compat` `compat-cross` `compat-perf` は、テストの関数の名前で分ける。Claude は、タスク3で、`cross_test.go` のテストを `TestCross`、`perf_test.go` のテストを `TestPerf` で始まる名前にし、`compat_test.go` のテストをそれ以外の名前にする
- カバレッジの測り方(タスク2.3で決めたこと): `make coverage` は、`coverage.out` から1行目と `internal/` の下のファイルの行だけを `coverage.internal.out` に写し、go-test-coverage にそのファイルを読ませる。go-test-coverage は、除外の規則を、モジュールの名前を除いた `internal/...` の形のパスと比べる
- 表の形の履歴の BASELINE の行(タスク2.4で決めたこと): Java 版は `baseline-on-migrate: true` と `baseline-version: 0` で動くので、本番の履歴に種類 `BASELINE` の行があるかもしれない。migrate は、`BASELINE` の行を受け付け、その版以下のファイルを適用済みとして扱う。design.md の「migrate」にも、この扱いを書いた。開発環境の履歴には `BASELINE` の行は無い
- Go のテストの BOM と検査の値(タスク2.4で分かったこと): Go のソースの文字列に BOM のバイトをそのまま書くと、コンパイラが「illegal byte order mark」で止まるので、`"\xEF\xBB\xBF"` と書く。CRC32 は `hash.Write` でなく `crc32.Update` で計算する。`hash.Write` の誤りを捨てると gosec の G104 が止めるためである
- testcontainers-go の Postgres(タスク2.4で決めたこと): テストの Postgres のイメージは、`docker/db/Dockerfile` と同じ版の `postgres:17.11-alpine` にする。パッケージの `TestMain` で1つのコンテナを動かし、テストごとに `CREATE DATABASE` で空のデータベースを作る
- testcontainers-go の使い方(タスク2.5で分かったこと): v0.45.0 の `MappedPort` は moby の `network.Port` を返し、`Int()` が無い。つなぎ先は `PortEndpoint(ctx, "5432/tcp", "")` で「ホスト:ポート」を読む。Redis のテストは、`docker/redis/Dockerfile` と同じ版の `valkey/valkey:8.0.12-alpine` のイメージを `testcontainers.Run` で動かす
- S3 のパスの形のテスト(タスク2.5で分かったこと): S3 の部品は、接続先が IP アドレスのとき、`UsePathStyle` の設定によらずパスの形で送る。`httptest` のサーバの宛先は IP アドレスなので、パスの形を確かめるテストは、受けた要求のパスに加えて `Options().UsePathStyle` も見る
- AWS の部品の版(タスク2.5で決めたこと): aws-sdk-go-v2 の 2026-11-06 の版は、タスク2.5の時点で公開から72時間たっていなかったので、1つ前の 2026-11-05 の版(本体 v1.47.7、config v1.33.15、s3 v1.114.8、ses v1.42.8、secretsmanager v1.50.10)を使った
- depguard の機能のパッケージの規則(タスク2.3で分かったこと): `.golangci.yml` の depguard の規則 `feature` は、機能のパッケージが自分の下のパッケージを読むこと(例: `internal/auth` から `internal/auth/x`)も断る。機能のパッケージを作るまとまりの spec で、Claude は、その読み込みの許可を `allow` に足す
- 外部のログインの秘密の値の読み方(タスク2.6で決めたこと): config は、`keirekipro/oidc/google` と `keirekipro/oidc/github` を、`prod` に限らず `dev` と `test` でも Secrets Manager から読む。Java 版も `dev` でこの2つを localstack から読み、Java 版と Go 版を比べる検査も fakeaws に登録するためである。`KEIREKIPRO_AWS_ENDPOINT` が無いときの接続先は、`dev` と `test` では Java 版の application-dev.yaml と同じ `http://localstack:4566`、`prod` では空(本当の AWS)にした
- gosec の G101(タスク2.6で分かったこと): gosec は、名前に secret や password や token を含む定数と、その名前のキーや項目にじかに書いた文字列を、秘密の値の書き込みとみなす。テストのコードも対象である。Claude は、検査を外すコメントを書かず、定数の名前を中身を表す別の名前(例: 秘密の値の名前なら `nameRDS`)にするか、テストの値を名前付きの定数に移す
- ログの形(タスク2.7で決めたこと): Java 版の Spring Boot 4.1.2 の Elastic Common Schema のログは、`log.level` のような点を含む名前を、平らなキーでなく入れ子のオブジェクト(`{"log":{"level":...}}`)で書く。`slog.JSONHandler` は最上位の level と msg と time を入れ子に移せないので、logging は自作の `slog.Handler` にした。`logging.ErrorAttr` は nil の誤りを受け付けないので、呼び出し元は nil でない誤りだけを渡す
- HTTP の受け口の共通部分(タスク2.8で決めたこと): 次の9つを決めた。
  - 作り方の方針: Claude は、偽の送信の検査を、design.md の「httpapi」の節の文のとおりに作り、Java と Spring の内部の動きには合わせない。要件9が Java 版と同じにするのは画面から見える動きだけであり、要件9の受入基準5は、利用者が目にしない動きを Go の作り方に変えてよいとしているためである
  - 検査するメソッドと経路: Go 版が偽の送信の検査をしないメソッドは、GET と HEAD と OPTIONS だけである。そのため、Go 版は TRACE の要求も検査する。Go 版は、/actuator の下への要求も検査から外さない。Go 版が /actuator の下で受け付ける要求は、GET だけである。Go 版は、design.md の文に無い除外として、/api/auth の下への要求だけを検査から外す。画面がログインに使う通信の部品である frontend の publicApiClient は、トークンをヘッダに写さない。Go 版が /api/auth の下を検査すると、利用者は今の画面からログインできなくなる。Go 版が /api/auth の下を検査から外すのは、利用者がログインできなくなると、今の画面を直さずにそのまま動かすとした要件9の受入基準1を満たせないためである。Claude は、/api/auth の下を検査から外すことも、design.md の「httpapi」の節に書き足した
  - Cookie の性質とトークンの作り方: design.md の「安全」の節は、Cookie XSRF-TOKEN の性質を Java 版と同じにすると決めている。そのため、Go 版は、Cookie XSRF-TOKEN に Path=/ だけを付け、SameSite と Secure を足さない。Go 版は、トークンを、Spring の UUID の形を写さずに、Go の標準の crypto/rand.Text で作る
  - Cookie を付ける場面: Go 版は、トークンが合わない要求に 403 を返すとき、毎回新しい Cookie XSRF-TOKEN を付ける。Go 版は、OPTIONS のほかの要求で Cookie が無いか値が空なら、検査を通った要求と検査しない要求にも新しい Cookie を付け、OPTIONS には Cookie を付けない。Cookie を持たない利用者の最初の書き込みを 403 にしないためである
  - 変えた動きの一覧への記録: Java 版と変えた動きは、403 のときの Cookie の作り直し、TRACE の検査、/actuator の POST の検査の3つである。所有者は、この3つを 2026-11-09 に受け入れた。Claude は、この3つを、design.md の変えた動きの一覧の CB-006 から CB-008 に足した。Java 版は、API の説明画面の経路への要求を検査から外す。Go 版は、要件14の受入基準3のとおりにこの経路を受け付けないので、Claude は、この違いを CB-009 として記録だけの項目に足した
  - Set-Cookie の行の書き方とテストの Cookie の送り方: gosec の G124 は、`http.Cookie` に Secure と HttpOnly と SameSite のすべてを求める。一方、Cookie XSRF-TOKEN は画面の JavaScript が読むので、Go 版は XSRF-TOKEN に HttpOnly を付けられない。そのため、csrf.go は `http.Cookie` を使わずに Set-Cookie の行をじかに書く。Claude は、テストの要求の Cookie を、`req.AddCookie` でなく Cookie のヘッダで送る
  - 誤りの応答: 生成したコードが経路と問い合わせと Cookie とヘッダの値の形の誤りで呼ぶ受け口は、Java 版と同じ 500 を返し、ログには誤りの型だけを書く。誤りの文が Cookie の値を含みうるためである。4xx に変えるかは、まとまりの spec が決める。許していないメソッドの要求には、net/http の ServeMux が 405 を返す。Java 版は、この要求に 500 を返す。この違いは、design.md の「変えた動きの一覧に項目を足す候補」の表にある
  - 要求のログの経路の型: RecordRoute は、ServeMux が要求の `r.Pattern` に書いた値を読み、要求のログの経路の型にする
  - カバレッジの数え方: カバレッジは、パッケージごとに、そのパッケージのテストだけで数えられる。そのため、Claude は、middleware の部品を、middleware のパッケージのテストでも確かめる
- PDF を作る部品(タスク2.9で決めたこと): 次の8つを決めた。
  - chromedp の版と書き方: chromedp は v0.23.0 で、総称型の新しい書き方(`chromedp.Run[T]`、`chromedp.Action[T]`、`cdp.Call`、`cdp.Events`)を使う
  - 印刷までの手順: 部品は、HTML を `Page.setDocumentContent` で空のタブに置き、`Page.loadEventFired` を待ってから印刷する
  - 外への通信の止め方: 外への通信は `Fetch.enable` の型 `*` で止め、止めた要求をすべて `Fetch.failRequest` で断る。`data:` の読み込みは通信ではないので、Chromium は Fetch で止めずに通す。Claude は、このことをテストで確かめた
  - 紙の大きさ: 紙の大きさは、CSS の `@page` が無いページのために A4 を既定にし、`preferCSSPageSize` で CSS の大きさを優先する
  - Chromium が異常で終わったことの見分け方: Chromium が異常で終わったかは、ブラウザの context の終わりと `Browser.LostConnection` で見る
  - DOM の追跡の知らせの扱い: chromedp の DOM の追跡は、`setDocumentContent` のたびに「top-level frame が無い」という知らせを誤りとして書く。部品は DOM の追跡を使わないので、chromedp の知らせを DEBUG のログに回す。同じ理由で、テストで DOM を読むときは `chromedp.Text` でなく `Runtime.evaluate` を使う(`chromedp.Text` は終わらない)
  - ブラウザが無いことの確かめ方: CI の機械には `/usr/bin/google-chrome` があり、PATH を空にしても、このブラウザは見つかる。そのため、ブラウザが無いことを確かめるテストは、実行ファイルの場所を存在しない場所に替えて確かめる
  - 要求の期限切れの見分け方: 要求の context が部品の打ち切りより先に期限で終わったときは、`Render` は chromedp の Canceled を包んで返すので、呼び出し側は要求の期限切れを `ctx.Err()` で見分ける
- 起動の入口(タスク2.10で分かったこと): 次の5つが分かった。
  - gremlins の制約: gremlins v0.6.0 は、パッケージの名前が main でフォルダの名前と違うと、最上位のパッケージのテストを流すので、`cmd/keirekipro/main.go` の変異は、すべて LIVED か NOT COVERED になる。この動きは https://github.com/go-gremlins/gremlins/issues/268 に書かれていて、直す PR はまだマージされていない。Claude は、入口を design のとおり `cmd/keirekipro` に置き、PR の CI の `make mutation-diff` が赤になったら所有者の判断を受ける
  - 入口のテストの HTTP のクライアントの期限: 入口のテストは、受け口を先に開いてから入口を動かすので、テストの HTTP のクライアントには期限を付ける。期限が無いと、入口が受け口を使わずに終わったとき、要求が終わらずにテストが止まるためである。
  - Redis のクライアントを閉じたかの確かめ方: Redis のクライアントを閉じたかは、接続の数でなく、閉じたクライアントへの命令が `redis.ErrClosed` を返すかで確かめる。使われなくなった接続は、Go のメモリの片付けが閉じるためである。
  - Chromium の処理の数え方: Chromium の処理は、名前でなく、テストの処理の子孫を `/proc/<pid>/status` の PPid でたどって数える。同時に流れる pdf のテストの Chromium を数えないためである。
  - ReadHeaderTimeout の扱い: ReadHeaderTimeout はテストせず、gosec の G112 が守る
- 本番のイメージ(タスク2.11で決めたこと): 次の5つを決めた。
  - 土台のイメージの版: Claude は、土台の `chromedp/headless-shell` を、1つ前の 157.0.8103.27 にした。2026-11-08 公開の 158.0.8127.18 は、72時間たっていなかったためである。157.0.8103.27 の index の digest は `7bee2014…` で、この版は amd64 と arm64 の両方を持つ。research.md の digest `830fa77…` は 158 のものである
  - Chromium の場所: Chromium は `/headless-shell` にあり、土台の PATH に入っているので、chromedp の既定の探し方で見つかる
  - フォントの設定: fontconfig のパッケージは依存として DejaVu のフォントを入れるので、`backend/assets/fonts.conf` の `<rejectfont>` で `/usr/share/fonts/truetype/*` を使わせず、sans-serif と serif と monospace を Noto に向けた
  - `run-check.sh` のコンテナで書ける場所: `run-check.sh` のコンテナでは `/repo` は読むだけで、`/app`(backend)には書ける
  - 本番のイメージでの PDF の部品の確かめ方: PDF の部品を本番のイメージで確かめるときは、`CGO_ENABLED=0 go test -c -o /app/<名前>` でテストのプログラムを作り、`docker run --entrypoint` でイメージの中で流す

- Java 版と Go 版を比べる検査の土台(タスク3.1で分かったこと): 次の3つが分かった。
  - gremlins の読むファイル: gremlins v0.6.0 は、ビルドタグを見ずに、テストでないすべての .go のファイルを変異の対象にするので、`backend/compat/` のファイルの変異は NOT COVERED になり、CI の `make mutation-diff` の下限を割る。Java 版と Go 版を比べる検査は `make check` のテストに入らないためである。直すには `.gremlins.yaml` の `exclude-files` に `^compat/` を足す。`.gremlins.yaml` は承認の対象のゲート設定なので、Claude は、タスク3.10で PR を出すときに、理由を添えて所有者に提案する
  - Dockerfile が組み立ての文脈の外にあるときの組み立て方: testcontainers-go の FromDockerfile は Dockerfile が文脈の中にあることを求めるので、harness は、`.dockerignore` を当てた文脈の tar を自分で作り、Dockerfile を `.compat-dockerfile` の名前で tar に足して組み立てる
  - イメージの名前: 同じ dind を使う検査どうしでイメージを取り違えないように、harness は、組み立てるたびに乱数のタグを付け、検査の終わりにタグだけを消す。層は消さずに、次の組み立てのキャッシュに使う
- AWS の代わり(タスク3.2で分かったこと): 次の4つが分かった。
  - 版の分け方: fakeaws は、要求の宛先のホスト名で版を分ける。`fakeaws-java` なら java、`fakeaws-go` なら go で、そのほかの名前(版をまたぐ確認で両方がつなぐ `fakeaws` など)は共有の版 `shared` になる。harness の `ContainerSpec` は名前を1つしか持たないので、Java 版と Go 版を比べる検査では、fakeaws のコンテナに `fakeaws-java` と `fakeaws-go` の2つの名前を付けられるようにする
  - Java 版と Go 版を比べる検査の口: 秘密の値の登録は `PUT /_compat/<版>/secrets/<名前>`、覚えたものの読み出しは `GET /_compat/<版>/objects` と `GET /_compat/<版>/emails`、記録を空にするのは `DELETE /_compat/records`(秘密の値は残す)。S3 と SES と Secrets Manager の受けると決めていない操作と、どの口にも当たらないパスは、501 で断り、`fakeaws_unexpected_request` をログに出す。ログの `operation` に、断った操作の名前が入る。ただし、`/_compat/` の下の決めていないパスへの GET と PUT と DELETE は、S3 のオブジェクトの操作として扱われるので、harness は `/_compat/` の口の名前を書き誤らないようにする
  - Java 版の署名付きの URL: Java 版の開発の設定(`LocalstackPresignedUrlTransformer`)は、署名付きの URL のホストを localhost に置き換えるので、harness がその URL を読むときは、宛先と Host を fakeaws の版の名前に直して読む
  - 本文の形: AWS の SDK が aws-chunked の形で送る本文は、fakeaws が中身を取り出して覚える。fakeaws は、ETag を本文の SHA-256 の先頭から作る。AWS の SDK は、ETag でなく CRC32 で本文を確かめる。Java 版の SDK がこの形で読み書きできるかは、タスク3.10で Java 版を動かすまで確かめられない
- ログインの代わり(タスク3.3で分かったこと): 次の4つが分かった。
  - 口のパス: fakeoidc は、本物と同じパスで受ける。Google は `/o/oauth2/v2/auth` と `/token` と `/v1/userinfo`、GitHub は `/login/oauth/authorize` と `/login/oauth/access_token` と `/user` と `/user/emails` である。どの口にも当たらないパスは、501 で断り、`fakeoidc_unexpected_request` をログに出す
  - クライアントと利用者の登録: fakeoidc は、クライアントの値を固定で持たない。harness は、筋書きの前に、`PUT /_compat/clients/<google|github>` に `Client.Form()` の本文で、クライアントの ID と秘密の値と転送先の一覧を登録し、同じ ID と秘密の値を fakeaws の `keirekipro/oidc/google` と `keirekipro/oidc/github` にも登録する。登録の本文を JSON でなく URL の形にしたのは、gosec の G117 が、秘密の値の項目を JSON にすることを止めるためである。利用者は `PUT /_compat/users/<google|github>` に JSON で登録する。認可の口は、登録した転送先と同じ redirect_uri にだけ転送する
  - fakeoidc が確かめること: 認可のコードは1回だけ使える。token の口は、クライアントの値と redirect_uri と PKCE の code_verifier を確かめる。GitHub の token の口は、誤りを 200 と本文の error で返し、Accept が JSON を求めないときは URL の形の本文で返す。GitHub の文書は、誤りの HTTP のステータスを書いていないためである
  - GitHub のメールアドレスの口: Java 版の `GithubOidcProvider` は、`https://api.github.com/user/emails` をコードに書いていて、設定で替えられない。そのため、Java 版と Go 版を比べる検査で Java 版の GitHub のログインを fakeoidc に向けるには、URL の設定のほかの手立てが要る(例: fakeoidc のコンテナに api.github.com の名前と TLS の証明書を持たせ、Java 版にその証明書を信じさせる)。Claude は、タスク3.10で手立てを決め、手立てが spec と合わないときは所有者に尋ねる。Go 版の config にも、メールアドレスの口の URL の設定は無い
- 比べる処理(タスク3.4で分かったこと): design.md の「比べ方」の表に書いていない値を、次のように読んで正規化した。どれも「版ごとに違って当然の値を記号に置き換える」の読み方である。
  - 乱数のトークン: Java 版は、ログインを続けるためのトークン、パスワードの再設定のトークン、外部のログインの state と code_verifier を、32バイトの乱数を base64url にした43文字で作り、URL と Redis のキーに書く。Java 版と Go 版を比べる検査は、base64url の文字だけでできたちょうど43文字の語を `<token:N>` に置き換える。置き換えるのは、URL(`Location` のヘッダとメールの本文)のパスの区切りと問い合わせの値の中と、Redis のキーと値の中だけである。問い合わせの名前は置き換えない。N は版ごとに現れた順の番号で、メールに出たトークンと Redis のキーのトークンは同じ番号になる。長さを43文字に絞るのは、`error=unverified_email` のような画面が読む値と、`code_challenge_method` のような問い合わせの名前を置き換えると、版の本当の違いを見逃すためである。Go 版が43文字でないトークンを作ると、Java 版と Go 版を比べる検査はその違いを報告する
  - パスワードのハッシュ: bcrypt のハッシュは塩が乱数なので、`<bcrypt:$2a$10$>` のように版と強さだけを残す
  - S3 のキーと Redis のキー: 表は S3 を「正規化なし」としているが、キーに UUID が入るので、S3 のキーの中の UUID だけは番号に置き換えてから、キーの形として比べる。S3 のキーのほかの部分と中身のバイトは置き換えない。正規化したあとのキーが重なったとき(例: 日時だけが違う Redis のキー)、Java 版と Go 版を比べる検査は、2つ目からのキーに「同じ形の N 個目」を付けて、記録を捨てずに比べる
  - 日時: Java 版と Go 版を比べる検査は、日時の小数の秒の桁を形に入れない。Java 版の ISO 8601 の書き方は末尾の0を書かないので、同じ形の日時でも、値によって小数の秒の桁の数が変わるためである。日付だけの値(例: 生年月日や職歴の年月)は置き換えずにそのまま比べる。暦に無い日時は形が誤っているので置き換えない
  - メール: 表の「送り元と宛先と件名と本文」に加えて、Cc と Bcc と返信先と HTML の本文も比べる
  - 行の並び: データベースの行は、応答に現れない UUID を仮の記号にして並べ、その順に番号を付けてから、もう一度並べる。UUID だけが違ってほかの列がすべて同じ行どうしは、番号の付く順が決まらないので、そうした行を作る筋書きでは、行のほかの列で区別できるようにする
  - 2段階の認証のコード: Java 版の `TwoFactorAuthIssueUseCase` は、2段階の認証のコードを6桁の乱数で作り、Redis に置き、メールにも書く。Java 版と Go 版を比べる検査は6桁の数を置き換えないので、2段階の認証の筋書きでは、メールの本文と Redis の値に毎回違いが出る。Claude は、タスク3.10で筋書きを組むときに扱いを決める。6桁の数を一律に置き換えると、本当の違いを隠すおそれがあるので、置き換えるのはコードが入る場所だけに絞る
- 変えた動きの一覧(タスク3.5で決めたこと): 次の5つを決めた。
  - match のある項目: match を書いたのは CB-001 と CB-006 の2つだけである。タスク3.5の本文は、match の無い項目を CB-005 と CB-007 から CB-009 の4つとしているが、Claude は、CB-002 から CB-004 の3つにも match を書かなかった。match の形(操作、比べるもの、場所、ステータス)では、この3つの違いを狭く書けず、書くとほかの違いも許してしまうためである。CB-002 は、PNG を送ったときのステータスの違いも許してしまう。CB-003 は、ほかの理由で 401 や 400 になる違いも許してしまう。CB-004 は、PDF の比べ方が位置のずれと「～」をすでに許すので、match で PDF の違いを許すと、ほかの PDF の違いも許してしまう。Claude は、タスク3.10で筋書きを組むとき、Java 版と Go 版を比べる検査が PNG、JPEG、GIF のほかのファイルを送らないことと、画面と同じ Accept を付けて送ることを守る。タスクの本文との食い違いは、所有者に報告して合否を決めてもらう
  - match の書き方: 1つの項目の match は、1つの形と並びの形の両方で書ける。CB-001 は、経歴書の JSON の3つの並びと、バックアップの JSON の `resume` の下の3つの並びの、6つの match を持つ
  - 順だけの違いの許し方: `order_only` の項目に当たる並びは、比べる前に、両方の版で、番号の無い UUID を仮の記号にした値の順に並べ替える。並べ替えたあとに UUID の番号を付けるので、番号は両方の版で同じ中身の要素にそろう。並べ替えたあとに残った違いは許さない
  - 同じ名前の要素の順: Java 版の並べ替えは、名前が同じ要素を UUID の順に並べる。UUID は版ごとに違うので、名前が同じ要素が並ぶと、CB-001 によらず順が版ごとに変わる。順だけの項目で並べ替えるので、経歴書の JSON ではこの違いは出ない。経歴、プロジェクト、資格は期間か日付が同じなら UUID の順になり、一覧に項目が無いので、Claude は、筋書きで期間と日付を重ねない
  - 許した違いの報告: 一覧の match に当たった違いは、止める違いにせず、報告の末尾に項目の番号と一緒に書く。Markdown と PDF の本文の並び順の違い(CB-001)は、Markdown を行で比べ、PDF を pdfcmp で比べるので、順だけの項目では許せない。Claude は、筋書きで、並べ替えの規則によらず順が決まる名前を使う
- PDF の比べ方(タスク3.6で決めたこと): 次の5つを決めた。
  - 画像の作り方: `pdftoppm` に、縁を滑らかにする処理を切る指定(`-aa no -aaVector no`)を付ける。縁の画素の色が位置のわずかなずれで変わり、表の色の箱を割ってしまうためである。72dpi なので、1画素が 1pt になる。本物の経歴書の PDF の細い罫線が、この画像で消えたり割れたりして、組にならない箱が出ないかを、Claude は、タスク3.10の Java 版と Go 版を比べる検査で確かめる
  - 表の色の箱: 語の箱を1画素広げて除いたあと、白でない同じ色の画素が上下左右でつながった広がりを、1つの箱とする。9画素より小さい広がりは数えない。Java 版の箱のそれぞれに、中心が最も近い Go 版の箱を組にして色を比べ、組にならない箱は違いにする
  - ページの文字: `pdftotext -layout` の行の中の空白の続きを1つの空白にし、行の前後の空白と空の行を除いてから比べる。-layout は文字の位置から空白と空の行の数を決めるので、許す幅の中のずれでも数が変わるためである。位置の違いは語の位置で比べる
  - フォント: `pdffonts` の名前だけを、付け足しを除き、重ならないように並べて比べる。種類、文字コード、埋め込みの有無の欄は比べない。design.md が、名前で比べると決めているためである。Java 版と Go 版を比べる検査で、名前が同じで種類などが違うことが見つかったら、所有者に報告する
  - 道具の動かし方: poppler-utils の道具は、版ごとの作業のフォルダで、引数をすべて決まった文字にして動かす。静的な検査(gosec)が、変数の文字を引数にして外の道具を動かすことを止めるためである。pdfcmp は、`pdfinfo` の最後のページの番号に、どの PDF のページの数よりも大きい 1000000 を渡す。`pdfinfo` は、渡された番号を、その PDF のページの数に縮めて扱う
- 初めのデータ(タスク3.7で決めたこと): 次の5つを決めた。
  - フォントの経歴書: フォントは経歴書に保存されず、書き出しの要求の `pdfSettings.fontFamily` で選ぶ。そのため、4種類目の経歴書は、`resumes/fonts.sql` の1つの経歴書と、画面の初めの設定にフォントだけを替えた2つの書き出しの設定 `resumes/fonts-NotoSansJP.json` と `resumes/fonts-NotoSerifJP.json` で表す。筋書きは、同じ経歴書を2つの設定で書き出して比べる
  - 3ページ以上: `resumes/many-pages.sql` は、職歴12件と案件24件と資格8件を持つ。実際に3ページ以上になるかは、Java 版を動かすタスク3.10で確かめ、足りなければ件数を増やす
  - 利用者と ID: `users/basic.sql` は、`user1@example.com` と `user2@example.com` の2人を作る。パスワードはどちらも `Passw0rd!` である。user2 は権限の無い操作を確かめるための、経歴書を持たない利用者である。ID は `00000000-0000-4000-8000-` に続く12桁で決めて書き、経歴書は `…0101`(空)、`…0201`(多い)、`…0301`(長い文)、`…0401`(フォント)で、どれも user1 のものである
  - バックアップ: `backups/` は、正しいもの(`basic.json`)、版が 0.9 のもの(`wrong-version.json`)、`resume` を含まないもの(`no-resume.json`)、途中で切れて JSON として読めないもの(`broken.json`)の4つを置く。筋書きの「形の誤ったバックアップ」と「版の違うバックアップ」に使う
  - パスワードの確認の部品: テストが、初めのデータのパスワードの暗号の値を `golang.org/x/crypto/bcrypt` で確かめるので、`go.mod` で x/crypto が直接の依存になった。同じ整理で、タスク3.2から直接使っている `github.com/aws/smithy-go` も直接の依存に移った
- 版をまたぐ確認(タスク3.8で決めたこと): 次の6つを決めた。
  - 送り先の組: Java 版から Go 版へ、Go 版から Java 版へ、の2つは、最初の段をその向きの元の版に送り、`to: other` の段で送り先を替える。交互は、段ごとに送り先を替える。どの組でも、最後の段は、その前の段と違う版に送る。こうして、最後の段でもう一方の版から保存した内容を読む
  - 確かめる応答: 筋書きの `expect` に、ステータスに加えて、応答の本文の JSON に無ければならない項目の場所 `fields` を足した。版をまたぐ筋書きは、2つ以上の段を持ち、どの段にも `status` を書く。読み込みのときに、この形を確かめる
  - 利用者の Cookie: 1つの利用者の Cookie は、2つの版で共有する。`csrf: true` の段は、Cookie `XSRF-TOKEN` の値をヘッダ `X-XSRF-TOKEN` に写す
  - 筋書きの間の片付け: 送り先の組ごとに、マイグレーションのすぐあとに行のある表(今は、権限と、技術・資格・SNS の一覧)を残し、それ以外の表を空にし、Redis を空にし、fakeaws の記録を消す。そのあと、筋書きの初めのデータを入れ直す
  - fakeaws と fakeoidc: 2つの版は、1つの fakeaws の同じ版の秘密の値を読む。fakeoidc には、2つの版の戻り先(`/api/auth/oidc/callback`)を両方登録する
  - 筋書きの置き場: 版をまたぐ筋書きは `backend/compat/scenarios/` の下にまとまりごとに置く。まだ1つも無いので、`TestCross_Scenarios` は、無いことを書き残して成功する。筋書きは、まとまりの spec で足す
- 応答の時間の比べ方(タスク3.9で決めたこと): 次の5つを決めた。
  - 測る段: `modes` に `perf` を書いた筋書きは、1つの操作を測る。最後の段が測る操作で、それより前の段は、ログインのような準備として1回ずつ送る。最後の段には `expect` の `status` を書く。失敗の応答の時間を測っても、操作の時間を比べたことにならないためである。測る途中で期待と違う応答があれば、測るのを止めて誤りにする
  - メモリを測る筋書き: PDF の出力の筋書きには `measure_memory: true` を書く。時間を測ったあと、最後の段を同じ利用者として同時に2件 Go 版に送り、Go 版のコンテナのメモリの最大を読む
  - メモリの最大の読み方: コンテナの中の `/sys/fs/cgroup/memory.peak` を読む。これはコンテナを起動してからの最大なので、同時に送ったときの最大より小さくならない。上限を超えたと出たときは、ほかの操作で増えた分も含むことに気をつけて調べる
  - 環境: 版ごとに別の Docker のネットワークに、その版だけの Postgres・Redis・fakeaws・fakeoidc を起動する。筋書きごとに、Java 版、Go 版の順に、保存された内容を空にして初めのデータを読み込んでから測る。Postgres などを起動する部分は、版をまたぐ確認と共通にした
  - テストの名前: Makefile の `compat` は `TestCross_` と `TestPerf_` で始まるテストを飛ばし、`compat-cross` と `compat-perf` はそれぞれ `TestCross_` と `TestPerf_` で始まるテストだけを動かす。tasks.md が名前を決めた `TestPerfJudge_*` と、harness の `TestCrossReport_*` は、下線が付かないので、PR の検査(`make compat`)で動く。初めの Makefile は、下線の無い `TestPerf` でテストを見分けていたので、`TestPerfJudge_*` は PR の検査で動かなかった。そのため、所有者は、spec 全体の確認のあとに Makefile を置き換えた
- Java 版と Go 版を比べる検査の入口(タスク3.10で決めたこと): 次の8つを決めた。
  - 環境: 1つの Docker のネットワークに、版ごとの Postgres と Redis と、共有の fakeaws と fakeoidc を起動する。fakeaws には別名 `fakeaws-java` と `fakeaws-go` を付け、版ごとの別名で呼ばせて、オブジェクトとメールの記録を版ごとに分ける。Postgres と Redis を起動する部分(`Store`)と fakeaws と fakeoidc を起動する部分(`fakes`)は、版をまたぐ確認と応答の時間の比べ方と共通にした
  - 段の操作の名前: 仕様書の `paths` から操作を読み、段の `method` と `path` で操作の名前を引く。筋書きの `{名前}` は、前の段で取り出す値なので、仕様書の `{名前}` の部分にだけ当たる。当たる形が2つ以上あれば、決まった文字の部分の多い形を選ぶ
  - まとまりの分け方: design.md の表のとおり、`/api/auth/` の下を認証、`/api/users/` の下を利用者、`exportResume` と `exportResumeWithSettings` を出力、`backupResume` と `restoreResume` をバックアップ、残りをマスタと経歴書とする(13、7、26、2、2)
  - 保存された内容の違い: データベースなどの違いは後の段にも残るので、前の段と同じ違いは重ねて報告しない。後の段の操作の違いとして報告すると、変えた動きの一覧の `match` が、違いを生んだ段の操作で当たらなくなるためである。Redis の違いは、残りの有効な時間が段ごとに減るので、時間の長さを除き、時間の有無と値だけで同じ違いかを見分ける
  - Go 版の起動の時間: Java 版と Go 版を比べる検査と版をまたぐ確認と応答の時間の比べ方は、Go 版のイメージを置く位置の backend を、起動から `/healthz` が 200 を返すまでの時間を測って起動し、10秒を超えたら失敗にする。タスク3.1 で作った測り方を、spec 全体の確認で、すべての環境の起動につないだ
  - 筋書きに出てくる操作の確認: `progress.md` のまとまりの表の状態が「作り終えた」「比べる検査に通った」「本番で動いている」のどれかなら、完了と読む。知らないまとまりと知らない状態と、表に無いまとまりは、誤りにする。書き誤りで確かめる操作が減らないようにするためである
  - Java 版の Flyway の validate の確かめ方: `Apply` で表を作ったデータベースに Java 版を起動する。Java 版は起動のときに validate を動かすので、起動の確認が 200 を返せば validate が通っている。加えて、起動のあとも履歴が7行のままで、BASELINE の行が無く、Go 版の確かめるだけの動かし方が7つをすべて適用済みと読むことを確かめる
  - まとまりの spec に残すこと: 外部のログインの筋書きで、応答が fakeoidc を指す URL を返したときの送り直し方、GitHub のメールの取り方の違い、2段階の確認の6桁の数の扱いは、認証のまとまりの spec で決める。`resumes/many-pages.sql` の経歴書が PDF で3ページ以上になるかは、PDF の筋書きがまだ無いので確かめていない。出力のまとまりの spec で確かめる。筋書きから fakeoidc の利用者を決める欄と、筋書きごとに fakeoidc の利用者と認可の状態を消す処理は、まだ無い。外部のログインの筋書きを足す認証のまとまりの spec で作る。Java 版の署名付きの URL の宛先と Host を fakeaws の版の名前に直す処理と、署名の値の正規化も、まだ無い。署名付きの URL を返す操作の筋書きを足すまとまりの spec で作る
- spec 全体の確認で見つけた、spec の約束に届いていない3つのこと: 所有者は、2026-11-10 に、このまま出荷してよいと決めた。どれも、その操作の筋書きをまだ1つも書いていないので、今の Java 版と Go 版を比べる検査の結果は変わらない。筋書きを足すまとまりの spec で作る
  - 変えた動きの一覧のうち、プロフィール画像の形式の違い、作りかけの経歴書を出力したときの誤りの違い、PDF の文字の位置の違いの3つを、Java 版と Go 版を比べる検査は許してよい違いとして扱えない。Java 版と Go 版を比べる検査が、これらの違いを見分ける比べ方をまだ持たないためである
  - 日本語の氏名の並びの違いを、Markdown と PDF の出力の比べ方では許せない
  - Google と GitHub のログインで、応答が示すログインの画面へ進む動き(送り直し)は作っていない。認証のまとまりの spec で作る
- 作業フォルダで開発環境を起動するとき(タスク4.2で分かったこと): compose.yaml のコンテナの名前は固定で、compose のプロジェクトの名前は既定でフォルダの名前になる。そのため、git worktree の作業フォルダでそのまま `bash start-dev.sh` を打つと、本体フォルダのプロジェクト `keirekipro` の動いているコンテナと名前がぶつかり、起動に失敗する。Claude は、作業フォルダでは `COMPOSE_PROJECT_NAME=keirekipro bash start-dev.sh` で、本体フォルダと同じ開発環境を起動する。このとき、止まっていたコンテナは作業フォルダのファイルを読む形で作り直される
- Java 版の CORS の応答と design の CORS の処理の5つの箇条の食い違い(タスク15.1で分かったこと): Claude は、次の4つを Java 版の応答に合わせた。
  - 1つ目に、Java 版は、`Vary` の3つの値を、1行でなく値ごとに別の行で返す
  - 2つ目に、Java 版は、許したプリフライトの応答にも `Access-Control-Expose-Headers` を付けるので、プリフライトの応答のヘッダは4つでなく5つになる
  - 3つ目に、Java 版は、`Invalid CORS request` の 403 に `Content-Type` を付けない。Go の標準の受け口は、本文から推し量った `Content-Type` を応答に付ける。そのため、Go 版は、`Content-Type` のヘッダの値を空にして、`Content-Type` が付かないようにする。テストの記録用の応答の部品は、本文から `Content-Type` を推し量らない。そのため、Claude は、`Content-Type` が付かないことを、本物の受け口を立てて確かめる
  - 4つ目に、Java 版は、`Access-Control-Allow-Headers` を、要求の名前を「, 」でつなぎ直した値で返す
  - このほかに、許す送り元からのプリフライトでない `TRACE` に、Java 版は 401 を返し、Go 版は design のとおり 403 を返す。Java 版の 401 の応答には `Vary` が無いので、この 401 は Java 版の CORS の処理より前で返っている。Go 版の CORS の処理ではこの 401 を作れない
  - 8つの要求でメソッドを確かめる代表は `HEAD` で、`HEAD` では両方の版が 403 を返す
  - Java 版の応答の記録の取り方: 作業フォルダからは本体フォルダの開発環境の Java 版を動かせないので、Claude は、`run-check.sh backend sh -c './gradlew bootRun --args=--spring.profiles.active=dev & ... curl ...'` で、1回きりのコンテナの中で Java 版を起動して `curl` を送った。`curl -X HEAD` は本文を待って止まるので、`HEAD` は `curl -I` で送る
- Dependabot の docker の項目の上限(タスク5.1で決めたこと): 公式の文書(https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference#open-pull-requests-limit-)は、上限を、その項目で開いている version update の PR の数に掛け、security update の PR は別の固定の上限10で数え、上限に達すると開いている PR がマージか close されるまで新しい PR を作らないと書く。docker の項目のフォルダは、`docker/` の下の9つと `backend/compat/` の2つで11になる。digest の更新はフォルダごとに別の PR になり、docker の PR は close できないので、Claude は、今と同じ1つの余裕を足して上限を12にした。Claude は、この判断と根拠の URL を、タスク5.6で PR の本文に書く。フォルダの数が変わる PR 6-1 で、上限を見直す
- 週次のイメージの検査の Go 版(タスク5.2で決めたこと): Go 版はまだ本番で動いておらず ECR に稼働中のイメージが無いので、`container-scan-scheduled.yaml` の新しい仕事 `scheduled-go-image-scan` が、main の `docker/backend-go/Dockerfile.prod` から arm64 のイメージを組み立てて report モードで調べ、結果を成果物で今の仕事に渡す。今の仕事は、稼働中のイメージの結果と Go 版の結果を `jq -s 'add'` で1つにまとめてから、`container-scan-issue.sh` を1回だけ呼ぶ。イメージごとに呼ぶと、Issue を ID だけで突き合わせるため、片方にだけある脆弱性の Issue を、もう片方の呼び出しが閉じてしまう。PR の検査は、必須の検査の名前を変えないよう、同じ `container-scan` の仕事の中で2つのイメージを組み立てて調べ、両方を判定してから失敗にする
- `test-check-container-scan.sh` の場合の選び方(タスク5.2で足したこと): 今の確認を、区切りの見出しごとに16の場合に分け、`if want <名前>; then` で囲んだ。囲むために字下げを足したので、差分の行数は大きいが、確認の中身は変えていない。分ける前と後で、ok の行が同じことを Linux のコンテナで確かめた
- タスク5.2の確認役が残した、止めない指摘(タスク5.6で PR の本文に書く): `container-scan-issue.sh` が起票する Issue の本文は「稼働中の本番イメージから」で始まるので、main の Go 版のイメージにだけある脆弱性でもこの文で起票する。対象イメージの欄に2つのイメージを並べるので見分けられる。このスクリプトはタスク5.2で変えていない。週次の検査を手で動かすときに main 以外のブランチを選ぶと、組み立てるのはそのブランチなのに、Summary と Issue の対象イメージの欄には「main の Go 版」と出る
- govulncheck の出力(タスク5.3で実物を流して確かめた): `-format json` は、整形した複数行の JSON を並べて出し、脆弱性があっても0で終わる。finding は部品・package・関数の3つの深さで出て、呼ばれる箇所のある finding だけが `trace[0].function` を持つ。`make vuln` のテキストの形は、呼ばれる箇所のある脆弱性があれば3で終わり、呼ばれない脆弱性だけなら0で終わる。`GOTOOLCHAIN=auto` にすると、go のコマンドは go.mod の toolchain の行の Go に切り替わり、govulncheck もその Go の標準ライブラリを調べる。そのため、Go の仕事は、直したあとの調べ直しを `GOTOOLCHAIN=auto` で動かす
- タスク5.3の確認役が残した、止めない指摘(タスク5.6で PR の本文に書く): ブランチがあるかを読む `git ls-remote` が通信の誤りで失敗すると、Go の仕事はブランチが無いと扱う。そのあとの push の失敗で仕事は失敗になるので、誤りは隠れない。Java の仕事と同じ作りである。呼ばれる箇所があっても直した版の無い脆弱性だけのときは、Go の仕事は warning を出して成功で終わるので、誰にも知らされない。design は、この場合を決めていない。Java の仕事も、修正版の無い警告を黙って除く
- gremlins v0.6.0 の JSON の報告(タスク5.4でソースの `internal/report` を読んで確かめた): 1行の JSON で、最上位に `mutants_killed` `mutants_lived` `mutants_not_covered` `mutants_not_viable` などの数を持つ。test efficacy は KILLED/(KILLED+LIVED)、変異のカバーは (KILLED+LIVED)/(KILLED+LIVED+NOT COVERED) で、TIMED OUT と NOT VIABLE はどちらにも数えない。変異が0件のときは報告のファイルを書かない。週次の台帳は、この2つの割合を Go 版の欄に書き、前回との差は test efficacy で比べる
- 変異テストの台帳の表(タスク5.4): 既存の5列の表「記録(測定方式つき)」に6列の行を足すと、GitHub の表示が表の頭より多い欄を捨てて「実行」の欄が消える。そこで、見出し「記録(Go 版つき)」の6列の表を別に作って追記し、前回の全件の行は5列と6列の両方の表から探す。段階6で Java 版の欄を消すときは、この6列の表から PIT の列を消す形になる
- Go 版の文の割合の数え方(タスク5.5で go-test-coverage v2.22.0 のソースを読んで確かめた): 週次の集計は、`make coverage` が下限と比べる値と同じ範囲で数える。数えるのは go.mod の module の名前に /internal/ を続けたパスの下だけで、`.testcoverage.yml` の exclude: の paths: の正規表現にモジュールの名前を除いたパスが当たるファイルは数えない。同じ箇所は1つとして数え、小数第1位に四捨五入する。go-test-coverage と違うのは、ソースのコメントで外す指定(coverage-ignore)を読まないことと、パッケージの最上位の関数リテラルの中の箇所も数えることの2つで、今のコードはどちらも使っていない
- Claude は、ci.yaml の backend-go の仕事に、成果物 backend-go-coverage(coverage.out)を残すステップを足した(タスク5.5)。週次の集計が Go 版の値を読む元が、ほかに無いためである。design の「PR 2-5 で変えるファイル」の一覧は collect-coverage.sh だけで、ci.yaml はその外にある。Claude は、このことを、タスク5.6で所有者にファイルを置いてもらうときと PR の本文に書く
- 出荷の版を決めるスクリプトのテスト(タスク7.1で分かったこと): `test-backend-deploy-impl.sh` を CI で流すステップが、タスク7.1から7.4に無かった。テストが CI で流れないと、版の決め方を壊す変更が PR で止まらないため、Claude は、タスク7.2で `guardrails.yaml` の「Test backend-test verdict」の次にステップを足し、タスク7.4で所有者にファイルを置いてもらうときと PR の本文にこのことを書く
- 出荷の版を決めるときに読むタスク定義(タスク7.2の確認役の指摘で分かったこと): terraform はタスク定義を変えるたびにイメージを `:placeholder` にしたリビジョンを登録し、サービスは前のリビジョンのまま動く(`terraform/modules/ecs/main.tf` の `ignore_changes`)。そのため、`backend-deploy.yaml` はファミリーの最新のリビジョンでなく、`aws ecs describe-services` で得たサービスが動かしているタスク定義を読む。tasks.md のタスク7.2の本文の「最初のステップで `aws ecs describe-task-definition` を動かして今のタスク定義を読み」とは、ステップの位置(「Set variables」のあと)と読むタスク定義が違うので、タスク7.4で PR の本文にこの食い違いと理由を書く
- README.md は改行が CRLF で入っている。`sed -i` で書き換えると全部の行の改行が LF に変わり、README の全部の行が差分に出る(タスク7.2で起きた)。README は Edit で書き換える

- 本番の切り替えで分かったこと(大タスク9): CI の `docker-smoke` は本番のイメージを組み立てるだけで動かさないので、Go 版の本番イメージに認証局の証明書の束が無いことは本番の起動で初めて分かった(#951 で直し、PR の検査で見つける仕組みは #953)。Production Release は、frontend の組み立ての結果を、全部のワークフローの直近100件の成功した実行からしか探さないので、frontend を2日ほど変えていないと止まる(#952)。#952 が直るまでは、Claude が成果物 frontend-dist のある main の CI Workflow の実行の番号を所有者に渡し、所有者が出荷の画面の一番上の欄に入れる(runbook.md の操作3と操作6)
- Java 版を消してよいかを尋ねた時期(タスク10.1): Claude は、切り替えの出荷(2026-11-26 15:56)から3日の 2026-11-29 に尋ね、所有者が「消してよい」と答えた。design.md の「段階6の作業」は7日たってから尋ねるとしているが、7日はログインの状態が期限切れになるのを待つための日数であり、所有者はログインが切れてもよいと決めたので、7日を待たずに尋ねた。Claude は、この食い違いを PR 6-1 の本文に書く
- マイグレーションの古い場所を指す箇所(タスク10.2で分かったこと): タスク10.2で、Claude は、マイグレーションを `backend/db/migrations/` に写し、`migrations.go` と `sqlc.yaml` と `Dockerfile.prod` に加えて、`sqlc.yaml` と同じファイルを読む `backend/Makefile` の `SQLC_SCHEMA` と、フォントを写す開発環境の `docker/backend-go/Dockerfile` も直した。古い場所 `backend/src/main/resources/db/migration` を指す箇所は、ほかに `.github/CODEOWNERS`、`guardrails.yaml` のマイグレーションの承認の判定、`claude-auto-fix-verify.sh`、`ci.yaml` の見分け `backend_go`、`check-verify-before-stop.sh` とそのテスト、`verify-all` と `verify-backend` のスキル、`.kiro/steering/structure.md`、`doc/インフラ設計/AWS設計/RDS設計.md` に残る。`.github/` の3つのファイルはタスク10.5の置き場の完成版で、`check-verify-before-stop.sh` はタスク10.5で、2つのスキルはタスク10.4で、Claude は新しい場所に替える。`CODEOWNERS` と `guardrails.yaml` を替えないと、マイグレーションを変える PR が所有者の承認を待たずに main に入るためである。2つの文書は大タスク13で書き換える
- `backend/compat/` に頼っていた Go 版のテスト(タスク10.3で分かったこと): `make check` のテストのうち、次の3つが `backend/compat/` の下のファイルを読んでいた。Claude は、`backend/compat/` を消す前に、次のとおりに替えた。1つ目は、出力とバックアップと起動の結合テストが入れる SQL と、Java 版が書き出したバックアップの JSON である。Claude は、使う12のファイルだけを、中身を変えずに `backend/testdata/fixtures/` に移した。2つ目は、`internal/users` の結合テストがコンテナで動かしていた fakeaws である。Claude は、S3 の画像の操作だけを受ける偽の受け口 `memoryS3` を `internal/users/memorys3_test.go` に作り、テストの中の HTTP のサーバで動かす形にした。3つ目は、`internal/resume` と `internal/httpapi` のテストの表の番号(`cb`)が `changed-behaviors.yaml` にあるかを確かめる検査である。一覧は spec のフォルダに移り、タスク10.4のあとは `make check` のコンテナから読めなくなる。この検査は Java 版と比べる仕組みの一部なので、Claude は、検査の関数と、それを呼ぶ箇所を消し、表の `cb` の欄は、違いの記録として残した。あわせて、`internal/auth` の結合テストは、Java 版が Redis に置いた値の見本(`backend/src/test/resources/baseline-samples/redis/` の6つの `.bin`)を読んでいた。Claude は、この6つを中身を変えずに `backend/testdata/fixtures/redis/` に移し、テストの読み先を直した。Java 版を消したあとも、すでに Redis に残っている値を Go 版が読めることを確かめるためである。escape-hatch の検査がテストの削除として見つけるので、Claude は、タスク10.9で、PR の本文の「承認が要る理由」にこのことを書く
- タスク10.5から10.8の一覧に無い、消したファイルを指す `.github/` の箇所(タスク10.3で分かったこと): `.github/audit/inventory-targets.json` の `docker/backend/` の2つの Dockerfile と `backend/build.gradle`、`create-canary-prs.sh` の `backend/gradle/libs.versions.toml` と `docker/backend/Dockerfile.prod`、`claude-auto-fix-target.yaml` の `docker/backend/Dockerfile.prod` と Gradle の依存の送信が、タスク10.3で消した Java 版のファイルを指す。Claude は、これらの完成版も、タスク10.5から10.8の置き場に作る
- 画面確認の backend の設定の替え方(タスク10.4で決めたこと): 画面確認の開発サーバ(`ui.sh`)は、枠ごとに別のポートで画面を開くので、backend の画面の URL と CORS の許す送り元を枠ごとに替える必要がある。Java 版は `SPRING_APPLICATION_JSON` で替えていたが、Go 版の設定には替える手段が無かった。Claude は、`internal/platform/config` に、dev と test のときだけ読む環境変数 `KEIREKIPRO_FRONTEND_BASE_URL` と `KEIREKIPRO_CORS_ALLOWED_ORIGINS`(「,」で区切った一覧)を足した。本番では読まないので、本番の値は変わらない。DB は `DB_NAME` で替える。表の形は、起動のときに backend が変える(タスク10.2)ので、新しく作った枠の DB にも表ができる
- 開発環境の backend のホストのポート(タスク10.4で決めたこと): Claude は、compose の `backend` のホストのポートを、Go 版の 8081 から、Java 版が使っていた 8080 に戻した。画面の `frontend/.env.development` の `VITE_API_URL` と、Google と GitHub に登録したログインの戻り先が 8080 を指すためである。`backend/api/openapi.yaml` の `servers` と、`docker/README.md` と `doc/開発フロー/参加者セットアップ手順.md` の 8081 の箇所も 8080 に直した
- 開発のイメージから消した poppler-utils(タスク10.4で分かったこと): `docker/backend/Dockerfile` の poppler-utils は、Java 版と Go 版の PDF を比べる検査(タスク10.3で消した)だけが使っていたので、Claude は消した
- マージのあとの開発環境のコンテナ(タスク10.4で分かったこと): 所有者の手元には、Java 版の `backend` のサービスのコンテナ `spring` と、`backend-go` のサービスのコンテナが残る。`spring` は compose のサービスの名前が `backend` のままなので、`start-dev.sh` の `docker compose ps --status running -q backend` は、`spring` が動いていると backend が動いていると見なし、Go 版のコンテナを作らない。また、compose が `backend` のサービスに付けるイメージの名前 `keirekipro-backend` は Java 版のイメージと同じなので、compose は、残っている Java 版のイメージを組み立て直さずに使う。タスク10.4の確かめでは、`run-check.sh backend make check` が Java 版のイメージで動き、make が無くて失敗した。Claude は、確かめのために、この作業フォルダから `docker compose -p keirekipro -f compose.yaml build backend` でイメージを組み立て直した。マージのあと、Claude は、本体のフォルダで `docker rm -f spring backend-go` と `docker compose build backend` を打ってから `bash start-dev.sh` を動かし、コンテナを作り直す。PR の本文にもこの手順を書く
- backend の品質チェックを動かすファイルの一覧(タスク10.4で分かったこと): `verify-backend` のスキルは、品質チェックを動かすファイルに `backend/testdata/**` を挙げ、この一覧が `ci.yaml` の見分け `backend_go` と同じだと書いている。タスク10.3で、Go 版のテストが読むファイルを `backend/testdata/fixtures/` に移したためである。Claude は、タスク10.5で、`ci.yaml` の見分けと `check-verify-before-stop.sh` の一覧にも `backend/testdata/**` を足す。足さないと、テストが読むファイルだけを変えた PR で、CI が backend の品質チェックを飛ばすためである
- タスク10.5の置き場のファイル(タスク10.5で作ったもの): `.github/` の置き場には、`workflows/ci.yaml`、`workflows/guardrails.yaml`、`workflows/claude-auto-fix-target.yaml`、`CODEOWNERS`、`ci-tool-versions.json`、`scripts/backend-test-verdict.sh`、`scripts/claude-auto-fix-verify.sh` と、`scripts/tests/` の `test-backend-test-verdict.sh`、`test-claude-auto-fix-verify.sh`、`test-lib-claude-auto-fix.sh` を置いた。`.claude/hooks/` の置き場には、`check-verify-before-stop.sh` と `tests/test-check-verify-before-stop.sh` を置いた
- 自動の直しの見分け(タスク10.5で分かったこと): `claude-auto-fix-verify.sh` は `ci.yaml` の見分けと同じ形を持ち、そのテストが `ci.yaml` を読んで比べる。そのため、Claude は、タスク10.5で、`claude-auto-fix-verify.sh` の領域を `frontend` `backend_go` `dockerfile` の3つにし、`claude-auto-fix-target.yaml` の領域の道具の手順から JDK と poppler-utils を消した。`claude-auto-fix-target.yaml` のうち、イメージの組み立てと Trivy の検査の分(`docker/backend-go/Dockerfile.prod` と Java 版のイメージ)はタスク10.7で、Gradle の依存の送信の分はタスク10.6で直す。CodeQL の Java の手順(`codeql_java` と `codeql.yaml` の Gradle のキャッシュの注記)と、種類 `maven` の扱いは、Java のファイルが無ければ動かないので、大タスク13で言葉と合わせて直す
- 道具の版の一覧の対象外の組(タスク10.5で分かったこと): `check-ci-tool-placement.sh` は、`ci-tool-versions.json` の `excluded` の組が指す行がファイルに無いと失敗する。Claude は、ワークフローから `java-version` の行を消すタスクで、同じ組を `excluded` から消す。タスク10.5では `ci.yaml` の組を消した。`dependency-graph.yaml` と `claude-auto-fix-target.yaml` の組はタスク10.6で、`backend-vuln-fix.yaml` の組はタスク10.7で、`codeql.yaml` の組は大タスク13で消す
- タスク10.5で残した `docker/backend-go` の箇所(タスク10.5で分かったこと): Go の版の検査のテスト `test-check-go-release-age.sh` と `test-lib-go-release.sh` は、例のパスに `docker/backend-go/Dockerfile` を使う。Claude は、タスク10.7で、Go の版を上げる場所を直すときに、2つのテストの例のパスも `docker/backend/` に替える。タスク10.9の `git grep -n docker/backend-go` が何も返さないようにするためである
- actionlint の既知の外れ(タスク10.5で分かったこと): actionlint 1.7.12 は、GITHUB_TOKEN の権限 `vulnerability-alerts` を知らず、6か所で外れを出す。Claude は、検査用の写しで、`-ignore 'unknown permission scope "vulnerability-alerts"'` を付けて流す。`actionlint` は git のリポジトリの中でしか探さないので、写しではワークフローのファイルを引数で渡す
- README のワークフローの一覧(タスク10.5の確認役の審査で分かったこと): README の全体の書き直しは大タスク13のタスク13.1が受け持つが、ルートの CLAUDE.md は、ワークフローを変える PR で README のワークフローの一覧の表と Mermaid の図も直すとしている。そのため、Claude は、タスク10.9で PR を出す前に、タスク10.5〜10.8で変えたワークフロー(`ci.yaml` の Java 版の検査と比べる検査と Gradle の検査の記述、Gradle 本体の検証、`docker/backend-go/` の場所など)の README の行と Mermaid の図を、Go 版の今の動きに直す。README は改行が CRLF なので Edit で書き換える
- タスク10.6の置き場のファイル(タスク10.6で作ったもの): `.github/` の置き場に、`workflows/dependency-review.yaml`、`workflows/dependency-graph.yaml`、`workflows/canary.yaml`、`audit/required-checks.json`、`scripts/claude-auto-fix-report.sh`、`scripts/create-canary-prs.sh` と、`scripts/tests/` の `test-claude-auto-fix-report.sh`、`test-claude-auto-fix-workflows.sh`、`test-check-audit-skipped-required.sh` を足し、タスク10.5の `workflows/guardrails.yaml`、`workflows/claude-auto-fix-target.yaml`、`ci-tool-versions.json` を直した。所有者は、タスク10.9で、置き場を写したあと、`git rm` で `.github/scripts/check-gradle-wrapper.sh`、`.github/scripts/tests/test-check-gradle-wrapper.sh`、`.github/scripts/check-dependency-snapshot.sh`、`.github/scripts/tests/test-check-dependency-snapshot.sh` の4つを消す。後の2つは、Gradle の依存の送信の結果だけを確かめるスクリプトとそのテストで、タスク10.6で送信を Go 版に替えると使われなくなる
- Go の依存の送信(タスク10.6で調べたこと): `actions/go-dependency-submission` v2.0.3 は、`go-mod-path` の go.mod のフォルダで `go mod graph` と、`go-build-target` を渡したときは `go list -deps` を動かし、一覧を作って送る。リポジトリのコードを組み立てたり動かしたりしない。送る一覧に結び付けるコミットは、きっかけが pull_request のときは `pull_request.head.sha`、それ以外は `github.sha` で、入力で替えられない。`go-build-target` に本番の実行ファイルの main を渡すのは、go.mod の `tool` に書いた開発の道具の部品を一覧に入れないためである(参照: https://github.com/actions/go-dependency-submission)
- 自動の直しのクールダウンの仕事(タスク10.6で決めたこと): `claude-auto-fix-target.yaml` の `cooldown-generate` と `cooldown-submit` は、一時のブランチのコミットに Gradle の依存の一覧を送り、`cooldown-judge` が送ったことを確かめていた。Go の依存の送信は送る先のコミットを替えられず、一時のブランチのコミットに送れない。また、クールダウンの判定は、npm の分を GitHub が pnpm-lock.yaml を自分で読んだ差分から、Go の分を go.mod を読む `check-go-release-age.sh` から得るので、送信が無くても判定は変わらない。そのため、Claude は、2つの仕事と「Check snapshot submitted」の手順を消し、`cooldown-judge` が待つ仕事を `prepare` と `cooldown-push` にした。`claude-auto-fix-report.sh` の仕事の並びとテストも同じく替えた
- カナリアの PR(タスク10.6で替えたこと): `create-canary-prs.sh` の4つ目の「意図的に失敗するテスト」は、Java のテストの代わりに、`backend/internal/platform/config/canary_test.go` に `t.Fatal` を呼ぶ Go のテストを置く。5つ目の「脆弱な依存の追加」は、`libs.versions.toml` の代わりに、`go get` で `github.com/dgrijalva/jwt-go` の `v3.2.0+incompatible`(GHSA-w73w-5m7g-f7qc、深刻度 high、直した版が無い。2026-11-29 に確かめた)を `backend/go.mod` に足す。go.mod と go.sum は dependency-gate の対象でなく、2018年の版なのでクールダウンも通る。`go get` を動かすため、`canary.yaml` に Go を入れる手順を足した
- 必須の検査からの gradle-wrapper の削除(タスク10.6で分かったこと): `guardrails.yaml` から `gradle-wrapper` の仕事を消すと、ruleset の必須の検査に `gradle-wrapper` が残っている間、PR 6-1 の検査が待ちのまま終わらない。Claude は、PR 6-1 の本文に、マージの前に所有者が ruleset の必須の検査から `gradle-wrapper` を外す手順を書く。また、Go の依存の最初の送信では、すべての Go の部品が足したものとして dependency-review に出ることがあるので、Claude は、PR 6-1 の検査の結果でこのことを確かめる
- タスク10.6で残した Java 版の箇所(タスク10.6で分かったこと): `lib-claude-auto-fix.sh` の `CAF_COOLDOWN_DEP_FILES` の `libs.versions.toml`、`check-dependency-additions.sh` とそのテストの Gradle の文と種類 `maven`、`claude-auto-fix-target.yaml` の `codeql_java`、`guardrails.yaml` の `:(exclude)backend/gradlew` と jscpd の `backend/src/main/java`、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` の `check-dependency-snapshot` の行と注2の Gradle の差分の記述は、大タスク13で言葉と合わせて直す。`ci-tool-versions.json` の `claude-auto-fix-target.yaml` の `java-version` の組は、`codeql_java` の行が残るので消していない
- タスク10.7の置き場のファイル(タスク10.7で作ったもの): `.github/` の置き場に、`dependabot.yml`、`audit/inventory-targets.json`、`workflows/backend-vuln-fix.yaml`、`workflows/container-scan.yaml`、`workflows/container-scan-scheduled.yaml`、`workflows/mutation-report.yaml`、`scripts/backend-vuln-fix.sh`、`scripts/claude-auto-fix-dispatch.sh`、`scripts/claude-auto-fix-prepare.sh`、`scripts/claude-auto-fix-materials.sh`、`scripts/record-mutation-metrics.sh`、`scripts/collect-coverage.sh` と、`scripts/tests/` の `test-backend-vuln-fix.sh`、`test-check-container-scan.sh`、`test-record-mutation-metrics.sh`、`test-collect-coverage.sh`、`test-claude-auto-fix-dispatch.sh`、`test-claude-auto-fix-prepare.sh`、`test-claude-auto-fix-materials.sh`、`test-check-go-release-age.sh`、`test-lib-go-release.sh`、`test-collect-inventory.sh` を足し、タスク10.5と10.6の `workflows/claude-auto-fix-target.yaml`、`ci-tool-versions.json`、`scripts/create-canary-prs.sh`、`scripts/tests/test-claude-auto-fix-workflows.sh`、`test-claude-auto-fix-verify.sh`、`test-lib-claude-auto-fix.sh` を直した
- 本番のイメージの検査(タスク10.7で決めたこと): 本番のイメージは `docker/backend/Dockerfile.prod` の1つになるので、Claude は、`container-scan.yaml` と `claude-auto-fix-target.yaml` の組み立てと Trivy の検査を1つのイメージにし、自動の直しの `claude-auto-fix-prepare.sh` と `claude-auto-fix-materials.sh` が読む結果を `trivy.json` の1つにした。材料の行からは、どのイメージかを示す `image` の欄を消した。`container-scan-scheduled.yaml` は、タスク10.7の本文のとおり、main の `docker/backend/Dockerfile.prod` から Go 版のイメージを組み立てて調べる仕事と、稼働中のイメージを調べる仕事の両方を残した。稼働中のイメージは2026-11-26 の切り替えの出荷から Go 版だが、main から組み立てる仕事は、main へのマージで消えた脆弱性や入った脆弱性を、次の本番のリリースを待たずに Issue に反映する。冒頭の説明の「Go 版はまだ本番で動いていない」は事実と違ったので、この理由に書き直した
- 脆弱性のカナリア(タスク10.7で替えたこと): `create-canary-prs.sh` の「脆弱なイメージ」のカナリアは、本番の Dockerfile の `COPY --from=builder /out/keirekipro /app/keirekipro` の行のあとに古い jar を置く。本番のイメージは Go のプログラムだけを持つが、Trivy はイメージの中の jar も調べる(参照: https://trivy.dev/latest/docs/coverage/language/java/)。`backend/.dockerignore` は jar を外さない
- 棚卸しの対象(タスク10.7で替えたこと): `inventory-targets.json` の `Java` の対象を、`docker/backend/` の2つの Dockerfile の `FROM golang:` と `backend/go.mod` の `toolchain` を読み、endoflife の `go` から最新の版とサポート期限を引く `Go` の対象に替えた。週次の報告で backend の言語の版とサポート期限を見続けるためである。`Valkey(開発)` の対象は、消した Java のテストの代わりに、`valkey/valkey:` を書いた Go の4つのテストを読む。`audit-inventory-metrics` の design.md の対象の一覧の `Java` の行は、大タスク13で書き直す
- そのほか、タスク10.7で決めたこと: `backend-vuln-fix.sh` の Maven の確かめの関数は、種類 `maven` の扱いと合わせて大タスク13で消す。`claude-auto-fix-dispatch.sh` の Java 版の成果物の対応は消した。`record-mutation-metrics.sh` は、台帳に「## 記録(Java 版の削除後)」の5列の表を新しく作って書く。`collect-coverage.sh` は frontend と backend(Go 版)だけを出し、成果物の名前 `backend-go-coverage` は変えていない。CodeQL の `java-kotlin` は大タスク13まで残す
- タスク10.8の置き場のファイルと消すファイル(タスク10.8で作ったもの): `.github/` の置き場に `workflows/release.yaml` と `workflows/backend-deploy.yaml` を足し、タスク10.5と10.6の `workflows/guardrails.yaml` から `test-backend-deploy-impl.sh` を流す手順を消した。タスク10.9で、所有者が `.github/scripts/backend-deploy-impl.sh` と `.github/scripts/tests/test-backend-deploy-impl.sh` を `git rm` する
- 出荷のイメージのタグ(タスク10.8で決めたこと): `backend-deploy.yaml` は、`backend/` を文脈にして `docker/backend/Dockerfile.prod` を組み立て、イメージのタグを、Go 版に切り替えた出荷と同じ `go-<コミットの SHA>` の形のままにする。ECR のリポジトリは同じタグを書き換えない設定(`terraform/main.tf` の `image_tag_mutability = "IMMUTABLE"`)で、形を変える理由が無いためである。版を決める手順だけが使っていたタスク定義の読み出しは、手順ごと消した。新しいタスク定義を作る手順は、今のタスク定義を自分で読む
- escape-hatch の Gradle の節(機能全体の検証で直したこと): `check-escape-hatches.sh` の第1節は、差分に関係なく `backend/build.gradle` を読んでいたので、タスク10.3で Gradle を消すと、どの PR でも「品質ゲート配線の改変」を出して落ちた。design.md の「6-1 で Gradle を消すと失敗する必須の検査」の一覧に載っていなかった。第1節と、テストの偽の `build.gradle` と第1節の場合を消した。テストの準備が偽の Gradle のファイルを作っていたので、テストはこの失敗を見つけられなかった
- Go と SQL のコメントに残る Java 版の記述(タスク13.1の確認役の審査で分かったこと): `backend/db/queries/auth.sql` と `resumes.sql`、そこから生成した `sqlcgen` のコード、`internal/auth` と `internal/resume` の Go のコメント、`internal/resume/templates/resume.html.tmpl` の CSS のコメントに、「本番で動く Java 版も同じ表を読み書きする」のような、もう正しくない記述が残る。どれも文書ではないので、タスク13.1から13.3のどれも受け持たない。Claude は、タスク13.4の PR の本文の、残した行の一覧に、理由と一緒に書く
- 語の一覧の検査で見つからない形(タスク13.3の確認役の審査で分かったこと): `NOPMD` のように、一覧の語が別の語の中に埋まった形は、語の前に区切りを求める `git grep` の形では見つからない。Claude は、タスク13.4で、語の前の区切りを外した `[[:alnum:]]+(<語の一覧>)` の形でも検索する。タスク13.3で作った置き場のファイルは、`.claude/` と `.gitleaksignore` の4個が `.claude/.state/backend-go-replacement/place-13/` に、`.github/` の55個が会話の scratchpad の `place-13/` にある
- 語の検査の完了の確かめ方との食い違い(タスク13.4の確認役の審査で分かったこと): 語の検査で残った行には、Java 版を消したあとも使う名前の行のほかに、「本番で動く Java 版も同じ表を読み書きする」のような、もう正しくないコメントの行と、Java 版の応答の形に合わせたことを示すテストの名前(`javaUnexpected` など)の行がある。13.4 の完了の確かめ方の字面には届かないので、Claude は、PR の本文に合格と書かず、残る行と理由を食い違いとして並べる。合否は所有者が決める。所有者は、2026-11-29 に、もう正しくないコメントを書き直してから出荷すると決めた。Claude は、機能全体の確かめのあとに、Java 版が今も本番で動いていると書いた backend のコメント14か所を、Java 版が読み書きした形と同じであるという文に書き直し、SQL から生成したコードを作り直した。Java 版の応答の形に合わせたことを示すテストの名前は、Go 版が今も同じ形の応答を返すので残した
- 開発環境の起動の確かめ方(タスク14.1で分かったこと): `start-dev.sh` は、動いているコンテナを作り直さない。そのため、`compose.yaml` の `frontend` `backend` `api-docs` を変えたタスクでは、Claude は、worktree で `COMPOSE_PROJECT_NAME=keirekipro docker compose rm -s -f frontend backend api-docs` を打ってから `COMPOSE_PROJECT_NAME=keirekipro bash start-dev.sh` を動かす。確かめたあと、Claude は、本体のフォルダを指して `docker compose -p keirekipro --project-directory <本体> -f <本体>/compose.yaml up -d --force-recreate --no-deps backend api-docs frontend` と `bash <本体>/start-dev.sh` を動かし、コンテナを本体のフォルダのファイルを読む形に戻す

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
