# backend ガイド(Go / 機能ごとのパッケージ)

backend配下を変更するとき常に適用する。backend は Go で書き、Go で標準的な、機能ごとのパッケージに分ける。
依存の向きは `.golangci.yml` の depguard が機械的にブロックする。ここには機械で表現できない配置判断だけを書く。

## パッケージの分け方と依存の向き

| パッケージ | 置くもの |
|---|---|
| `cmd/keirekipro` | 起動処理。設定を読み、各パッケージを接続し、HTTP のエンドポイントを公開する。業務の処理は書かない |
| `internal/httpapi` | ルートの登録、まとまりの処理の束ね、共通のエンドポイントの処理(`middleware/`)、ヘルスチェック |
| `internal/httpapi/gen` | `api/openapi.yaml` から生成したコード。手動で修正しない(`make generate` で再作成する) |
| `internal/<機能>` | 機能のまとまりごとの処理(`internal/announcement` `internal/auth` `internal/contact` `internal/resume` `internal/users`) |
| `internal/platform/<パッケージ>` | 機能によらないパッケージ(設定、データベース、マイグレーションの履歴、Redis、AWS、ログ、PDF) |
| `internal/platform/database/sqlcgen` | `db/queries/*.sql` から sqlc で生成したコード。手動で修正しない |

- 依存の向きは、`cmd/keirekipro` → `internal/httpapi` → 機能のパッケージ → `internal/platform` の一方向とする。`.golangci.yml` の depguard が機械的にブロックする
- 機能のパッケージどうしの依存は、depguard の許可に追加したものだけを許可する。`.golangci.yml` はゲート設定なので、追加するときは理由を添えて所有者に提案する
- HTTP のエンドポイントの型は、仕様書(`api/openapi.yaml`)から生成する。エンドポイントを変更するときは、仕様書を修正してから `make generate` を実行する
- データベースへの問い合わせは `db/queries/*.sql` に書き、`make generate` で sqlc にコードを作らせる
- 迷ったら: 業務のルールは機能のパッケージ、HTTP のリクエストとレスポンスの変換は `internal/httpapi`、外部のサービスに接続する処理は `internal/platform`

## 依存のバージョン

依存のバージョンは `go.mod` に書き、`go.sum` に検査の値を残す。ツール(oapi-codegen、sqlc、go-test-coverage、Gremlins、govulncheck)も `go.mod` の `tool` に書き、`go tool <ツール>` で実行する。
`go.mod` と `go.sum` のバージョンの変更は人間の承認の対象外で、公開の時刻の検査と脆弱性の検査が代わりにブロックする。
`go.mod` に、ライブラリを別のライブラリかローカルのフォルダに差し替える `replace` を追加するか、差し替え先を変更するときは、所有者の承認が必要である。`go.mod` の、依存と Go のバージョンと `exclude` のほかの行(`tool` `ignore` `module` など)を変更するときも、所有者の承認が必要である。`escape-hatch` が、承認されるまで失敗にする。

## DBスキーマ変更(expand-contract規約)

マイグレーションは `db/migrations/V<バージョン>__<説明>.sql` に置く。`keirekipro migrate` が、アプリの起動の前に管理者のユーザーで実行され、`internal/platform/migrate` で、マイグレーションの履歴(`flyway_schema_history`)と照らし、未適用のファイルをバージョンの順に適用する。続けて、アプリ用のユーザーに、すべての表の読み書きを許可する。表を追加するマイグレーションに、権限を付ける SQL は書かない。
適用済みのファイルを書き換えると、検査の値が合わずに起動が中断されるので、適用済みのファイルは修正せず、新しいバージョンのファイルを追加する。繰り返しのマイグレーションと元に戻すマイグレーションは使えない。

本番DBは1つだけでロールバックが困難なため、スキーマ変更は必ず後方互換を保つ2段階で行う:

1. **expand**: 追加のみのマイグレーション(列追加はNULL許可 or デフォルト付き)+新旧両対応のコード
2. **contract**: 旧コードの参照が消えた後のリリースで、削除・制約強化のマイグレーション

1つのPRでexpandとcontractを同時に行わない。マイグレーションを含むPRは人間承認ゲート
(CODEOWNERS)の対象になり、承認前にローカルDBで適用が確認される。

## ログに出力しない情報

次のものを、ログに出力しない。

- パスワード
- JWT、リフレッシュトークン、認証コードなどの、漏れると悪用される値
- Cookie、`Authorization` ヘッダ、`Set-Cookie` ヘッダの値
- リクエストとレスポンスの本文
- メールアドレスなどの個人情報

## テスト方針

- 配置: テストは、対象のコードと同じパッケージに `<対象>_test.go` として置く
- データベースと Redis を使うテストは `<対象>_integration_test.go` に置き、testcontainers-go で Postgres と Redis を起動して確認する。Docker は compose の `dind` を使う
- HTTP のエンドポイントのテストは、`internal/httpapi` で `net/http/httptest` を使い、リクエストとレスポンスの取り決めを確認する
- テストのデータは、パッケージの `testdata/` と `backend/testdata/fixtures/` に置いて使い回す
- 新規テストは対象コードを一時的に壊して失敗することを確認してから元に戻す(assertの実効性確認)。壊す箇所の数と、壊したコピーの作成方法と実行のしかたは `.kiro/steering/tech.md` の「テストの完全性」に従う
- テストを飛ばす書き方(`t.Skip`)・静的な検査を除外する注釈(`//nolint`)・アサーション削除・検査の設定を緩める変更で「見かけの合格」を作らない(escape-hatchチェックが検知)

## 完了前コマンド(この順で直列実行)

すべて worktree の最上位から、`run-check.sh` の領域 `backend` で実行する。

```
bash .claude/scripts/parallel/run-check.sh backend make fmt
bash .claude/scripts/parallel/run-check.sh backend make check
```

- 1つ目の `make fmt` は書式を修正するコマンド、2つ目の `make check` は品質チェックの全体のコマンドである。スキルと手順書の「backend の品質チェック」は `make check` を指す
- `make check` は、書式の検査(`fmt-check`)、生成したコードの食い違いの検査(`generate-check`)、静的な検査と依存の向きの検査(`lint`)、テスト(`test`。`-race` を付ける)、カバレッジの下限(`./internal/...` の文の93%)の検査(`coverage`)、ビルド(`build`)を順に実行する
- すべてのテストだけを実行するときは `make test` を実行する
- `make check` が失敗したら、修正したあとに、失敗した検査だけを make のターゲットの名前(例 `bash .claude/scripts/parallel/run-check.sh backend make lint`)で再実行する
- 閾値と検査とコード生成の設定は `Makefile` `.golangci.yml` `.testcoverage.yml` `.gremlins.yaml` `api/oapi-codegen.yaml` `sqlc.yaml` にある。`make` と `go` がこれらや `go.mod` の代わりに読む `GNUmakefile` `makefile` `go.work` `go.work.sum` `vendor`(`go.work` と `go.work.sum` はリポジトリの最上位に置くものも含む)と、フォルダをテストの対象から除外する、下のフォルダの `go.mod` も、同じ扱いにする。これらはゲート設定ファイルで、CODEOWNERS が保護する。変更が必要なときは、Claude は、ルートの `CLAUDE.md` の「自律動作の境界」に従う
- 作業の途中は、変更したパッケージのテストだけを実行する(例: `bash .claude/scripts/parallel/run-check.sh backend go test -race -count=1 ./internal/platform/pdf/...`)。1つのテストだけを実行するときは `-run '<テスト関数の名前>'` を追加する
- 結合テストは testcontainers-go で Postgres と Redis を起動するので、`make check` と結合テストを含むテストは時間がかかる
- `make vuln` は、呼び出される箇所のある脆弱性を検出する。`make mutation-diff BASE=<git の参照>` は変更した箇所のミューテーションテスト(スキルと手順書の「backend のミューテーションテスト」)で、git の履歴が必要なので CI で実行する
- 本番のイメージは、`docker build -f docker/backend/Dockerfile.prod backend` でビルドする
- PDF のひな形(`internal/resume/templates/resume.html.tmpl`)か、トップページのサンプルの経歴(`internal/resume/toppagesample_test.go`)を変更したら、`bash backend/scripts/make-top-page-sample.sh` を実行し、`frontend/src/assets/sample/` の変わったファイルを同じ PR に含める。実行しないと、トップページのサンプルが、ユーザーが受け取る PDF と異なる見た目のまま残る
- PDF のひな形を変更したら、`bash backend/scripts/update-resume-html.sh` を実行し、編集画面のプレビュー(`frontend/src/features/resume/` の `components/preview/ResumeDocumentBody.tsx` と `utils/resumeDocumentCss.ts`)も同じ HTML と CSS に変更する。変更しないと、frontend のテストが失敗する

## Redis と S3 の形を変更するとき(2つの PR)

Redis のキーの名前と値の形、S3 のオブジェクトのキーの形を変更するときは、ユーザーがログアウトされず、途中の手順をまたぐ操作を最後まで完了できるように、変更を2つの PR に分ける。

1. 1つ目の PR: backend は、古い形と新しい形の両方を読み、古い形で書く
2. 古い形で書いた値がすべて期限切れになるまで待つ。ログインを続けるためのトークンの有効な時間が7日なので、7日待つ
3. 2つ目の PR: backend は、新しい形で書く

1つの PR で読み方と書き方を同時に変更しない。ECS の入れ替えの途中では、古いバージョンと新しいバージョンの両方が同じ Redis と S3 を読み書きするためである。
