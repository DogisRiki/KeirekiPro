# backend ガイド(Go / 機能ごとのパッケージ)

backend配下を変更するとき常に適用する。backend は Go で書き、Go で標準的な、機能ごとのパッケージに分ける。
依存の向きは `.golangci.yml` の depguard が機械で止める。ここには機械で表現できない配置判断だけを書く。

## パッケージの分け方と依存の向き

| パッケージ | 置くもの |
|---|---|
| `cmd/keirekipro` | 起動の入口。設定を読み、部品をつなぎ、HTTP の受け口を開く。業務の処理は書かない |
| `internal/httpapi` | 経路の登録、まとまりの処理の束ね、共通の受け口の処理(`middleware/`)、生きているかの確認 |
| `internal/httpapi/gen` | `api/openapi.yaml` から生成したコード。手で直さない(`make generate` で作り直す) |
| `internal/<機能>` | 機能のまとまりごとの処理(`internal/announcement` `internal/auth` `internal/contact` `internal/resume` `internal/users`) |
| `internal/platform/<部品>` | 機能によらない部品(設定、データベース、表の形の履歴、Redis、AWS、ログ、PDF) |
| `internal/platform/database/sqlcgen` | `db/queries/*.sql` から sqlc で生成したコード。手で直さない |

- 依存の向きは、`cmd/keirekipro` → `internal/httpapi` → 機能のパッケージ → `internal/platform` の一方向とする。`.golangci.yml` の depguard が機械で止める
- 機能のパッケージどうしの依存は、depguard の許可に足したものだけを許す。`.golangci.yml` はゲート設定なので、足すときは理由を添えて所有者に提案する
- HTTP の受け口の型は、仕様書(`api/openapi.yaml`)から生成する。受け口を変えるときは、仕様書を直してから `make generate` を動かす
- データベースへの問い合わせは `db/queries/*.sql` に書き、`make generate` で sqlc にコードを作らせる
- 迷ったら: 業務の決まりは機能のパッケージ、HTTP の要求と応答の変換は `internal/httpapi`、外部の仕組みにつなぐ処理は `internal/platform`

## 依存のバージョン

依存の版は `go.mod` に書き、`go.sum` に検査の値を残す。道具(oapi-codegen、sqlc、go-test-coverage、Gremlins、govulncheck)も `go.mod` の `tool` に書き、`go tool <道具>` で動かす。
`go.mod` と `go.sum` の版の変更は人間の承認の対象外で、公開の時刻の検査と脆弱性の検査が代わりに止める。
`go.mod` に、部品を別の部品か手元のフォルダに差し替える `replace` を足すか、差し替え先を変えるときは、所有者の承認が要る。`escape-hatch` が、承認されるまで赤にする。

## DBスキーマ変更(expand-contract規約)

マイグレーションは `db/migrations/V<版>__<説明>.sql` に置く。`keirekipro migrate` が、アプリの起動の前に管理者の利用者で動き、`internal/platform/migrate` で、表の形の履歴(`flyway_schema_history`)と照らし、未適用のファイルを版の順に適用する。続けて、アプリ用の利用者に、すべての表の読み書きを許す。表を足すマイグレーションに、権限を付ける SQL は書かない。
適用済みのファイルを書き換えると、検査の値が合わずに起動が止まるので、適用済みのファイルは直さず、新しい版のファイルを足す。繰り返しのマイグレーションと元に戻すマイグレーションは使えない。

本番DBは1つだけでロールバックが困難なため、スキーマ変更は必ず後方互換を保つ2段階で行う:

1. **expand**: 追加のみのマイグレーション(列追加はNULL許可 or デフォルト付き)+新旧両対応のコード
2. **contract**: 旧コードの参照が消えた後のリリースで、削除・制約強化のマイグレーション

1つのPRでexpandとcontractを同時に行わない。マイグレーションを含むPRは人間承認ゲート
(CODEOWNERS)にかかり、承認前にローカルDBで適用が確認される。

## ログに出さない情報

次のものを、ログに出さない。

- パスワード
- JWT、リフレッシュトークン、認証コードなどの、漏れると悪用される値
- Cookie、`Authorization` ヘッダ、`Set-Cookie` ヘッダの値
- 要求と応答の本文
- メールアドレスなどの個人情報

## テスト方針

- 配置: テストは、対象のコードと同じパッケージに `<対象>_test.go` として置く
- データベースと Redis を使うテストは `<対象>_integration_test.go` に置き、testcontainers-go で Postgres と Redis を動かして確かめる。Docker は compose の `dind` を使う
- HTTP の受け口のテストは、`internal/httpapi` で `net/http/httptest` を使い、要求と応答の取り決めを確かめる
- テストのデータは、パッケージの `testdata/` と `backend/testdata/fixtures/` に置いて使い回す
- 新規テストは対象コードを一時的に壊して赤くなることを確認してから戻す(assertの実効性確認)。壊す箇所の数と、壊した写しの作り方と流し方は `.kiro/steering/tech.md` の「テストの完全性」に従う
- テストを飛ばす書き方(`t.Skip`)・静的な検査を外す注釈(`//nolint`)・アサーション削除・検査の設定を緩める変更で「見かけの合格」を作らない(escape-hatchチェックが検知)

## 完了前コマンド(この順で直列実行)

すべて作業フォルダの最上位から、`run-check.sh` の領域 `backend` で動かす。

```
bash .claude/scripts/parallel/run-check.sh backend make fmt
bash .claude/scripts/parallel/run-check.sh backend make check
```

- 1つ目の `make fmt` は書式を直すコマンド、2つ目の `make check` は品質チェックの全体のコマンドである。スキルと手順書の「backend の品質チェック」は `make check` を指す
- `make check` は、書式の検査(`fmt-check`)、生成したコードの食い違いの検査(`generate-check`)、静的な検査と依存の向きの検査(`lint`)、テスト(`test`。`-race` を付ける)、カバレッジの下限(`./internal/...` の文の93%)の検査(`coverage`)、ビルド(`build`)を順に動かす
- テストの全体だけを流すときは `make test` を動かす
- `make check` が失敗したら、直したあとに、落ちた検査だけを make のターゲットの名前(例 `bash .claude/scripts/parallel/run-check.sh backend make lint`)で流し直す
- 閾値と検査とコード生成の設定は `Makefile` `.golangci.yml` `.testcoverage.yml` `.gremlins.yaml` `api/oapi-codegen.yaml` `sqlc.yaml` にある。これらはゲート設定ファイルで、CODEOWNERS が保護する。変更が要るときは、Claude は、ルートの `CLAUDE.md` の「自律動作の境界」に従う
- 作業の途中は、変えたパッケージのテストだけを流す(例: `bash .claude/scripts/parallel/run-check.sh backend go test -race -count=1 ./internal/platform/pdf/...`)。1つのテストだけを流すときは `-run '<テスト関数の名前>'` を足す
- 結合テストは testcontainers-go で Postgres と Redis を動かすので、`make check` と結合テストを含むテストは時間がかかる
- `make vuln` は呼ばれる箇所のある脆弱性を調べる。`make mutation-diff BASE=<git の参照>` は変えた箇所の変異テスト(スキルと手順書の「backend の変異テスト」)で、git の履歴が要るので CI で動く
- 本番のイメージは、`docker build -f docker/backend/Dockerfile.prod backend` で組み立てる

## Redis と S3 の形を変えるとき(2回の出荷)

Redis のキーの名前と値の形、S3 のオブジェクトのキーの形を変えるときは、利用者がログアウトされず、途中の手順をまたぐ操作を最後まで終えられるように、変更を2回の出荷に分ける。

1. 1回目の出荷: backend は、古い形と新しい形の両方を読み、古い形で書く
2. 古い形で書いた値がすべて期限切れになるまで待つ。ログインを続けるためのトークンの有効な時間が7日なので、7日待つ
3. 2回目の出荷: backend は、新しい形で書く

1回の出荷で読み方と書き方を同時に変えない。ECS の入れ替えの途中では、古い版と新しい版の両方が同じ Redis と S3 を読み書きするためである。
