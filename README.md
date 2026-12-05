# KeirekiPro

エンジニア向け職務経歴書作成Webアプリケーション

## 概要

エンジニアが職務経歴書を効率的に作成・管理するためのWebアプリケーションです。
プロジェクトごとの技術スタックや実績を詳細に記録し、職務経歴書のプレビュー確認、PDF／Markdown形式での出力、バックアップ／リストアができます。

**URL**: https://app.keirekipro.click

## アーキテクチャ

### 本番環境構成

![Architecture](doc/インフラ設計/構成図/本番環境構成/本番環境構成図.drawio.svg)

| レイヤー | サービス | 用途 |
|---------|---------|------|
| CDN/WAF | CloudFront, WAF | コンテンツ配信、DDoS対策、SQLインジェクション対策 |
| フロントエンド | S3 | React SPAホスティング |
| ロードバランサー | ALB | HTTPS終端、リクエスト振り分け |
| コンピューティング | ECS Fargate | バックエンドAPIコンテナ実行 |
| データベース | RDS PostgreSQL | データ永続化 |
| キャッシュ | ElastiCache for Valkey | 2FAコード・パスワードリセットトークン・OIDCセッション等の一時保存 |
| ストレージ | S3 | プロフィール画像等の保存 |
| メール | SES | メール認証、パスワードリセット、各種通知 |
| DNS/証明書 | Route 53, ACM | ドメイン管理、SSL/TLS証明書 |
| シークレット管理 | Secrets Manager | 認証情報の安全な管理 |
| 監視 | CloudWatch | ログ収集、メトリクス監視 |

### 開発環境構成

Docker Composeで8コンテナを起動し、DevContainerで開発を行います。

![Development Environment](doc/インフラ設計/構成図/開発環境構成/開発環境構成図.drawio.svg)

| コンテナ | 用途 |
|---------|------|
| backend (Go) | バックエンドAPI開発 |
| api-docs (Swagger UI) | 開発環境のAPIの説明画面 |
| frontend (React) | フロントエンド開発 |
| terraform | IaC開発 |
| db (PostgreSQL) | データベース |
| redis (Valkey) | キャッシュ |
| localstack | AWS サービスエミュレーション（S3, Secrets Manager, SES） |
| dind | testcontainers-go用Docker-in-Docker |

### CI/CDパイプライン

GitHub ActionsとAWS OIDCを組み合わせた、セキュアで効率的なCI/CDパイプラインを構築しています。
プルリクエストは4つの系統で並列に検査され、流れの骨格は次のとおりです。

```mermaid
flowchart LR
    PR[プルリクエスト<br>Claude Code・Dependabot・<br>frontend-vuln-fix・backend-vuln-fix・<br>ci-tool-version-update・<br>claude-auto-fix]

    subgraph s1[系統1: 品質の検査]
        Q[テスト・Lint・カバレッジ・<br>ビルド・E2Eスモーク・<br>依存の脆弱性検査・<br>コンテナイメージの<br>脆弱性検査・<br>ソースコードの脆弱性の診断・<br>公開直後のライブラリとGoの版の遮断]
    end
    subgraph s2[系統2: ずるの検査]
        Z[検査回避の検知・差分サイズ・<br>シークレットスキャン・<br>ワークフローの静的検証・<br>CIの道具の版の書き場所・<br>読み込まれる文書の量]
    end
    subgraph s3[系統3: 人間の関門]
        H[ビルド設定・ライブラリの入手先・<br>開発環境のNode.jsとTerraformの版・<br>72時間待たずに入れる脆弱性の修正版・<br>pre-merge-checkラベル・保護パスの変更は<br>所有者がApproveするまで赤]
    end
    subgraph s4[系統4: AIレビュー]
        A[Codexがコード品質と仕様適合を審査<br>指摘の修正往復は最大5回<br>Dependabotのプルリクエストは対象外<br>Issueの決めた方式からの外れも止める]
    end

    PR --> Q
    PR --> Z
    PR --> H
    PR --> A

    Q & Z & H & A --> M[4系統すべて成功したら<br>auto-mergeでmainブランチへ<br>予約はワークフローが行い、外れたら付け直す<br>マージ後は対応するIssueを閉じる]

    M -->|人間が Production Release を実行| App[本番環境<br>アプリケーション]
    M -->|人間が Terraform Apply を実行<br>plan_onlyでは差分の表示だけ| Infra[本番環境<br>インフラ]
    M -->|ラベルの一覧のファイルが変わったとき| Labels[sync-labels<br>GitHubのラベルを<br>ラベルの一覧のファイルのとおりに合わせる]

    subgraph s5[定期の監査]
        AW[audit-weekly<br>週次で定期スキャンと棚卸しと<br>mainのソースコードの診断と<br>変異テストの鮮度・<br>Dependabotの滞留・<br>必須チェックのすり抜け・<br>PRと定期検査のTrivyの版の食い違いを判定し<br>mainに残ったCodeQLの警告の数と<br>72時間待たずに入れた版の一覧とともに<br>結果をIssueで通知]
        CV[canary-verify<br>月次でカナリアPRが<br>期待どおり赤になったかを照合し<br>結果をIssueで通知]
        AI[audit-inventory<br>月次で版とサポート期限を集め<br>判定せずに台帳のIssueへ報告]
        CR[codeql-recheck<br>診断の判定が赤のPRがあるあいだ<br>10分ごとに、所有者が警告を<br>却下したPRの診断の判定を<br>動かし直す]
    end

    CAF[claude-auto-fix<br>DependabotのPRの赤の検査を<br>1回動かし直し、また赤なら<br>Claudeに直させる]

    AW & CV -.検査の仕組みを監視.-> M
    AW -.止まっていないかを確認.-> AI
    Q -.ソースコードの診断が赤で終わったら起動.-> CR
    CR -.赤のままの判定を動かし直す.-> Q
    Q & Z & H -.Dependabotのプルリクエストで赤で終わったら起動.-> CAF
    CAF -.赤の検査を1回動かし直す.-> Q & Z
```

4つの系統がすべて緑になるまで、プルリクエストはマージされません。プルリクエストのブランチは、承認のほかの必須の検査が通ったあとに、自動でmainの最新に合わせられ、検査が再実行されます。出したときにmainより古いプルリクエストは、検査を待たずに合わせられます。マージされても本番への反映は行われず、人間による手動実行だけが本番を更新できます。

Node.jsを使うワークフロー(ci.yaml・guardrails.yaml・codex-review.yml・mutation-report.yaml・frontend-vuln-fix.yaml・claude-auto-fix-target.yaml)は、Node.jsをnodejs.orgから取り、配布元の署名を確かめてから使います。確かめられなければ、Node.jsを使う前に失敗します。

terraform-apply.yamlは、Terraformをreleases.hashicorp.comから取り、配布元の署名を確かめてから使います。確かめられなければ、Terraformを使う前に失敗します。

Trivyを使うワークフロー(container-scan.yaml・container-scan-scheduled.yaml・claude-auto-fix-target.yaml)は、TrivyをGitHubのリリースから取り、aquasecurity/trivyのリリースのワークフローが指定の版のタグで署名したことを確かめてから使います。確かめられなければ、Trivyを使う前に失敗します。

codex-review.ymlは、Codex CLIをnpmのregistryから取り、配布元のリリースのワークフローが作ったことを示す来歴を確かめてから使います。確かめられなければ、Codex CLIを使う前に失敗します。

claude-auto-fix-target.yamlは、Claude CodeのCLIをdownloads.claude.aiから取り、配布元の鍵で署名された一覧と照らして、実行ファイルのSHA-256が合うことを確かめてから使います。確かめられなければ、CLIを使う前に失敗します。

各ワークフローの詳細は次のとおりです。

| 系統 | ワークフロー名 | 発火条件 | 役割 |
|---|---|---|---|
| 品質の検査 | ci.yaml | push (main) / pull_request | paths-filterによる変更検知。Frontendはフォーマット・Lint・カバレッジを測りながら1回だけ流すテスト・ビルドとPlaywrightによるスモークテスト、Backendは、Goのコードと設定と、backendが読むファイル(SQL・マイグレーション・埋め込むひな形とフォント・テストのデータ)とdocker/backend/が変わったときにbackendの検査を動かし、必須の検査backend-testがその結果を判定する。backendの検査はmake checkを実行し、プルリクエストでは変えた箇所の変異テストも動かす。backendの検査は、週次のmutation-report.yamlがbackendのカバレッジを読むために、カバレッジの計測結果(coverage.out)を成果物に残す。Dockerfileが変わった場合はそのイメージをビルドして確認し、backendの本番イメージは、ビルドしたあとに本番の設定で起動して、Secrets ManagerとHTTPSでやり取りできるところまで動くかを確かめる。Frontendの検査とビルドは、プルリクエストではfrontend/が変わったときだけ動き、mainへのpushでは、release.yamlが直近の実行からデプロイ用成果物を見つけられるよう、frontend/が変わっていなくても毎回動いてデプロイ用成果物を保存する。テスト結果とカバレッジの成果物は、mainへのpushでは90日、プルリクエストでは7日保持する |
| 品質の検査 | terraform-plan.yaml | pull_request | paths-filterによる変更検知。フォーマット・Validate・tflint・checkovによる静的検査。本番のAWSには接続しない(本番との差分は terraform-apply.yaml が適用の直前に出す)。terraform関連の変更が無いPRでは各ジョブをスキップする |
| 品質の検査 | dependency-review.yaml | pull_request | 依存の検査。backendのGoの部品が検査の値と合うことを確かめるジョブと、本番の実行ファイルが使う部品の一覧を送信するジョブを権限を分けて実行し、baseとheadの依存グラフを比較して、そのPRで新しく増えた脆弱性と、公開から72時間を経過していないライブラリを落とす。ただし、本番で動く部品の深刻度がhighかcriticalの脆弱性の警告が示す最初の修正版は、そのPRで追加されたすべての部品が悪意のある部品の一覧に載っておらず、最初の修正版の署名した者が前の版と変わっていなければ、PRに記録のコメントを残したうえで、所有者のApproveで72時間待たずに入れる。前の版に署名が無いときは、署名した者を比べない。DependabotのPRも同じ判定を受ける。CIの道具(Node.js・Trivy・Codex CLI・Terraform)の版を変えたPRでは、公開から72時間を経過していない版を落とし、変わったCIの版を配布元の署名で確かめる。backendのGoの版を変えたPRでは、Goの配布元が公開してから72時間を経過していない版と、版を読めない書き方を落とす。Goの版を読む場所は、go.modのgoの行とtoolchainの行と、DockerfileのFROM golangの行である。Goの版には、72時間待たずに入れる例外は無い。フォークPRでは送信ジョブをスキップし、frontendのみを検査する |
| 品質の検査 | dependency-graph.yaml | push (main) | mainの依存グラフをGitHubへ送信。dependency-review.yamlが比較する基準側のスナップショットを用意し、あわせてbackendのDependabotアラートを有効にする。送る一覧は、本番の実行ファイル(backend/cmd/keirekipro/main.go)が使う部品だけにする。go.modに書いた部品は、GitHubがgo.modを読んで依存グラフに載せる |
| 品質の検査 | container-scan.yaml | pull_request | paths-filterによる変更検知。backendの本番用のイメージ(docker/backend/Dockerfile.prod)をarm64で組み立ててTrivyで検査し、修正版が公開されているCRITICALとHIGHの脆弱性を検出する。検出した脆弱性は抑制の状態と判定をあわせて全件を実行結果に表示する。判定スクリプトの単体テストも同じワークフローで実行する |
| 品質の検査 | codeql.yaml | pull_request / push (main) / 週次 (schedule) / 手動 | CodeQLでソースコードの脆弱性を診断し、結果をGitHubのコードスキャンに送る。診断する言語は、`.github/codeql/languages.tsv`と照らして実行のたびに見つける。プルリクエストでは、言語ごとの診断がすべて成功し、そのプルリクエストが持ち込んだ重さが中以上の警告が無いときだけ、`codeql-complete`が緑になる。所有者が却下した警告は数えない。診断の対象からファイルやクエリを外す設定は置かない。mainへのpushと週1回の実行で、mainに残った警告を見つける |
| 品質の検査 | codeql-recheck.yaml | codeql.yamlが赤で終わったとき (workflow_run) / 10分ごと (schedule) / 手動 | 所有者がCodeQLの警告を却下したあとに、赤のままの`codeql-complete`を動かし直す。GitHub Actionsは警告の却下で起動できないため、`codeql-complete`が赤か動いている途中のプルリクエストがあるあいだ、10分ごとに確かめ、所有者が却下し、却下の時刻が判定の終わった時刻よりあとの警告があるプルリクエストだけを動かし直す。GitHubの定期実行は混んでいると数時間遅れるので、codeql.yamlが赤で終わったときに動き始め、確かめたあとに実行の中で10分待ってから、次の実行を自分で起動する。10分ごとの定期実行は、起動を取りこぼしたときの予備である。プルリクエストのコードは取り出さない |
| ずるの検査 | guardrails.yaml | pull_request / pull_request_review | テスト無効化や検査回避にあたる変更の検知、差分サイズの検査(上限超過時は、specのあるPRではspecの実在・必須ファイル・承認状態を検証し、specの無いPRでは所有者の承認を待つ)、ワークフローの静的検証(actionlint)とアクション参照のSHA固定の検査、CIの道具の版を決まった書き場所に書いているかの検査、リリースゲートのテスト、backend-testの判定のスクリプトのテスト、Node.jsとTerraformとTrivyの署名とCodex CLIの来歴を確かめて入れるスクリプトのテスト、.github/と.claude/を変えたPRでの、2つのフォルダの下のシェルのテストすべての実行、DBマイグレーションのラベル付け、シークレットスキャン、品質レポート(未使用コード・重複)の生成、どの会話の始めにも読み込まれる文書の量の検査 |
| 人間の関門 | dependency-gate.yaml | pull_request / pull_request_review | `.npmrc`・`.pnpmfile.cjs`・`pnpm-workspace.yaml` の変更と、backendの品質チェックとコード生成の設定(`backend/Makefile`・`.golangci.yml`・`.testcoverage.yml`・`.gremlins.yaml`・`api/oapi-codegen.yaml`・`sqlc.yaml`)の変更と、開発環境のNode.jsとTerraformのイメージの版の変更を検知し、リポジトリ所有者が承認するまでマージを保留。ライブラリのバージョンを上げるだけの変更と、イメージの版を変えずに中身(digest)だけを変える変更は対象外 |
| 人間の関門 | pre-merge-check.yaml | pull_request / pull_request_review | pre-merge-checkラベルの付いたPRを、所有者がローカル確認して承認するまでマージ保留 |
| 人間の関門 | rerun-approval-gated-checks.yaml | pull_request_review (approved) | PRの最新のコミットで、承認前に失敗したままか取り消されたゲートチェックを再実行し、承認結果を反映させる |
| AIレビュー | codex-review.yml | pull_request | Codexによる自動コードレビュー。Codex CLIは配布元の来歴を確かめてから使う。コード品質と仕様への適合を審査し、問題があればマージをブロック。Issue本文の『決めた方式』の見出しがあるときは、その方式から外れたPRも、理由の有無に関わらずブロック |
| マージ | auto-merge.yaml | pull_request (opened / reopened / ready_for_review / synchronize / auto_merge_disabled) / 30分ごと (schedule) / 手動 | main向けのプルリクエストにauto-mergeを予約する。作成者がAIか所有者かに依らず予約し、下書きの間は予約しない。予約が外れたときは、所有者が手で外した場合も含めて理由を問わず付け直し、30分ごとの見直しで予約の無いプルリクエストにも予約する。マージを保留するときはpre-merge-checkラベルを付けるか下書きにする。DependabotのPR・カナリアPR・forkのPRは対象外で、DependabotのPRはdependabot-auto-merge.yamlが予約する。予約に失敗したときと、同じコミットで3回を超えて外れて付け直しを止めたときは、プルリクエストへのコメントで所有者に知らせる |
| マージ | close-linked-issues.yaml | pull_request (closed) / 毎時 (schedule) / 手動 | mainへマージされたプルリクエストの本文に`Closes #番号`で書かれたIssueが開いたままなら閉じ、どのプルリクエストのマージで閉じたかをIssueにコメントで記録する。マージされずに閉じたプルリクエストでは動かない。閉じられなかったときと、`Refs: #番号`にだけ書かれたIssueが開いたままのときは、Issueへのコメントで所有者に知らせる。閉じたIssueが、あるIssueから分けた部分のIssue(サブIssue)で、分けた部分がすべて閉じたときは、元のIssueも閉じて記録をコメントする。元のIssueが別のリポジトリにあるときは扱わない。分けた部分がすべて閉じたかを確かめられなかったときと、元のIssueを閉じられなかったときは、元のIssueへのコメントで所有者に知らせる。毎時の見直しで、マージから7日以内のプルリクエストの閉じ漏れを拾う |
| 依存の更新 | dependabot-auto-merge.yaml | pull_request / 日次 (schedule) / 手動 | Dependabotが作成したプルリクエストにauto-mergeを予約する。tflintの更新は、GitHubのリリースの公開から72時間経つまで予約を保留し、毎日の見直しで予約する。Goのモジュール(gomod)の更新は、Goのモジュールの索引(index.golang.org)に取り込まれてから72時間経つまで予約を保留し、毎日の見直しで予約する。公開日時を取れない更新と、版が同じで中身だけが変わった更新は予約せず、プルリクエストへのコメントで所有者に知らせる |
| 依存の更新 | update-pr-branches.yaml | push (main) / workflow_run (プルリクエストの検査の完了) / pull_request (opened / reopened / ready_for_review) | 開いているプルリクエストのうち、承認のほかの必須の検査が通ったもののブランチをmainの最新に合わせる。出したときに古いプルリクエストは、検査を待たずに合わせる。マージしないカナリアPRは対象外 |
| 依存の更新 | frontend-vuln-fix.yaml | 日次 (schedule) / 手動 | Dependabotが修正のプルリクエストを作らないfrontendの間接依存の脆弱性の警告を読み、部品と最初の修正版の組ごとに、警告が消える版に上げるプルリクエストを作る。まずlockfileだけを直し、それでも脆弱な版が残るときは`pnpm-workspace.yaml`のoverridesに版の指定を足す(所有者の承認が要る)。修正版が公開から72時間経っていないときは、本番で動く部品のhighかcriticalの警告なら`minimumReleaseAgeExclude`に足して作り、それ以外は72時間経ってからの実行で作る。修正版の無い警告と、同じ組のブランチがすでにある警告では作らない。プルリクエストを作る前にci.yamlのfrontend-testと同じ検査を流し、通らなければ作らない。上げられなかったときと、上げると検査が通らないときは、消せなかった警告を実行の記録に出して、実行が失敗で終わる |
| 依存の更新 | backend-vuln-fix.yaml | 日次 (schedule) / 手動 | Dependabotが修正のプルリクエストを作らないbackendのGoの部品と標準ライブラリの脆弱性のうち、govulncheck(make vuln)が呼ばれる箇所を見つけたものを、部品ごとと標準ライブラリごとに直すプルリクエストを作る。部品はgo getとgo mod tidyで上げ、標準ライブラリはgo.modのtoolchainの行と、docker/backend/の2つのDockerfileのgolangのイメージの版を1つのプルリクエストで上げる。同じ組のブランチかDependabotのプルリクエストがあるときと、直した版の無い脆弱性では作らない |
| 依存の更新 | ci-tool-version-update.yaml | 週次 (schedule) / 手動 | CIの道具(Node.js・Trivy・Codex CLI・Terraform)の版を上げるプルリクエストを、道具ごとに作る。上げる先は、今の版と同じメジャー版で公開から72時間経った版のうち、最も新しい版とする。Node.jsとTerraformでは、その版を入れた配布元のイメージも公開から72時間経っている版に限り、開発環境の版も同じ版にそろえる。同じ道具の更新のプルリクエストが開いていれば、それを書き換える。更新のプルリクエストは、検査がすべて通っても所有者が承認するまでマージされない。プルリクエストを作る前にスクリプトのテストを流し、テストが失敗したときか、版を上げられなかった道具があるときは、Issue「CI の道具の版の更新: 判定不能」で所有者に知らせ、次に成功した実行でIssueを自動でクローズする |
| 自動の修正 | claude-auto-fix.yaml | workflow_run (frontend-vuln-fix.yaml・backend-vuln-fix.yaml・audit-weekly.yaml・container-scan-scheduled.yamlの完了。必須の検査を持つ8つのワークフロー(ci.yaml・guardrails.yaml・dependency-gate.yaml・pre-merge-check.yaml・dependency-review.yaml・terraform-plan.yaml・container-scan.yaml・codeql.yaml)の完了。8つのワークフローの完了で動くのは、Dependabotのブランチのプルリクエストの実行のときだけ) / 1時間ごと (schedule) / 手動 | 対象ごとの実行を起動する専用のブランチ`claude-auto-fix/run`を、mainの最新のコミットに合わせる。合わせられなかった実行では、対象ごとの実行を起動しない。今ある検査とワークフローが自分では直せずに残した警告と脆弱性と、止まったDependabotのプルリクエストから、Claudeに直させる対象を選び、対象ごとにclaude-auto-fix-target.yamlを起動する。止まったDependabotのプルリクエストは、赤の必須の検査を1回だけ動かし直し、動かし直した検査がまた赤で終わったときだけClaudeに直させる。プルリクエストごとに、検査を動かし直したか、Claudeを動かしたか、どちらもしなかった理由を、実行のまとめに書く。1時間ごとの実行では、Claudeが動けなかった対象を動かし直す実行と、Claudeの変更のプルリクエストの赤の検査を直させる実行も起動し、対象が消えたClaudeの変更のプルリクエストと、直せなかったことを知らせるIssueを閉じる。このワークフローはClaudeを動かさない |
| 自動の修正 | claude-auto-fix-target.yaml | claude-auto-fix.yamlからの起動 (workflow_dispatch。専用のブランチ`claude-auto-fix/run`の上で起動する) | 1つの対象について材料を集め、Claude CodeのCLIに直させる。Claude CodeのCLIは配布元の署名を確かめてから使い、ClaudeにはGitHubの中身を変える権限を渡さない。警告か脆弱性を直す新しいプルリクエストは、その警告か脆弱性が残らないことと、変えた領域の品質チェックに通ることを確かめた変更だけで作る。新しいプルリクエストには、ラベル`claude-auto-fix`を付ける。Claudeの変更に、ゲートの設定のファイルの変更か検査を弱める変更が含まれるときは、その変更をプルリクエストに出さない。直せなかった対象と、Claudeを動かす鍵が無いか切れていることは、Issueかコメントで所有者に知らせる。専用のブランチのほかで起動された実行は、対象を扱わずに失敗で終わる |
| ラベル | sync-labels.yaml | push (main、`.github/labels.json` などの変更) / 手動 | ラベルの一覧のファイル`.github/labels.json`のとおりに、GitHubのラベルを作り・直し・名前を変え・消す。ファイルに前の名前が書かれたラベルは、消さずに名前だけを変える。先に合わせ込みのスクリプトのテストを流し、ファイルが検証に通らなければラベルを1つも変えずに失敗で終わる |
| リリース | release.yaml | 手動 (workflow_dispatch) | アプリの本番リリース。mainブランチからの起動に限り、CIが成功したコミットを対象にbackend、frontendの順に配布 |
| リリース | terraform-apply.yaml | 手動 (workflow_dispatch) | インフラの本番反映。Terraformは配布元の署名を確かめてから使う。apply直前にplanで差分を表示し、そのplanをそのまま適用。plan_onlyを選んで動かすと、差分を表示したところで止まり、適用しない |
| リリース | backend-deploy.yaml | 呼び出し専用 (workflow_call) | ECSへのバックエンドデプロイ(release.yamlから呼び出し)。サービスが今動かしているタスク定義を読んで配布する版を決め、その版のDockerfileでイメージを組み立てる。組み立てのときに、出荷するコミットのSHAを、ログの版の欄(`service.version`)に書く版として渡す。イメージのタグには`go-`を付ける。決めた版はワークフローの要約に書く。本番用のイメージは、arm64のランナーでGitHubのキャッシュを使わずに組み立てる。最後に、ECSの最新のデプロイが、このワークフローで登録したタスク定義で完了したかを確かめる。ECSが失敗したデプロイを元の版に戻したときは、タスクの数がそろっていても失敗で終わる |
| リリース | frontend-deploy.yaml | 呼び出し専用 (workflow_call) | S3配布とCloudFrontキャッシュ無効化(release.yaml / frontend-rollback.yamlから呼び出し) |
| リリース | frontend-rollback.yaml | 手動 (workflow_dispatch) | 成功済みmain CI runの`frontend-dist`を検証して再配布 |
| 定期 | mutation-report.yaml | 週次 (schedule) / 手動 | Stryker(frontend)とgremlins(backend)によるテスト有効性の測定レポート。frontendは前回の結果を使い回して変わった箇所だけを測り直し、毎月最初の定期実行で全件を測り直す。backendは毎回全件を測る。レポートは90日間保持する。実行のたびにスコアと測定方式(全件か差分か)をIssue「メトリクス台帳: mutationスコア」に1行追記する。backendのスコアは、test efficacyと変異のカバーの2つを同じ行に書く。全件を測り直した回は、前回の全件の回との差と、mainで最後にテストを実行したCIのカバレッジ(実測と基準値。backendの文の割合を含む)を同じIssueにコメントして所有者に知らせる。良し悪しの判定はしない。backendかfrontendを測れなかったときは、その欄に「取得できず」と書いたあと、実行が失敗で終わり、週次監査(audit-weekly.yaml)が所有者に知らせる |
| 定期 | container-scan-scheduled.yaml | 日次 (schedule) / workflow_run (Production Releaseの完了) / push (main、`backend/` `docker/backend/` の変更) / 手動 | 稼働中の本番イメージをECSのサービス定義から特定してTrivyで再検査し、検出した脆弱性をIssueに反映する。あわせて、mainへのマージで消えた脆弱性と入った脆弱性を次の本番のリリースを待たずに反映するため、mainのdocker/backend/Dockerfile.prodから本番用のイメージを組み立てて検査し、結果を稼働中のイメージの結果に合わせてIssueに反映する。mainから組み立てたイメージの検査が失敗したときは、Issueに触らない。イメージから検出されなくなった脆弱性のIssueは自動でクローズする。開いているIssueへの追記は、深刻度か修正版の有無が前回の記録から変わったときだけ行う |
| 定期 | canary.yaml | 月次 (schedule) / 手動 | 検査の仕組み自体が機能しているかを確かめるための、意図的に問題を含むPRの自動生成 |
| 定期 | audit-weekly.yaml | 週次 (schedule) / 手動 | 人間が行っていた定期監査のうち機械判定できる9項目を自動判定する。定期スキャンの直近成功が2日未満か、棚卸し(audit-inventory.yaml)の直近成功が35日未満か、mainでのソースコードの診断(codeql.yaml)の直近成功が8日未満か、mainでの変異テスト(mutation-report.yaml)の最新の実行が成功していて、その成功から8日未満か、必須チェックの失敗で止まっているDependabot PRが無いか、必須チェックがスキップのままマージされたPRが無いか、PRの検査と定期検査でTrivyの版が揃っているかを確認し、前の回から公開後72時間待たずに入れたライブラリとCIの道具の版の一覧を作る。mainに残ったCodeQLの警告の数を重さごとに数え、所有者のほかの人が却下した警告の番号と却下した人を報告する。警告の場所と中身は書かない。dependency-cooldownの赤のDependabot PRは、72時間待たずに入れる版の記録のコメントがあるときだけ承認待ちとみなし、無ければ滞留に数える。逸脱があればIssue「週次監査: 逸脱あり」、判定できなければIssue「週次監査: 判定不能」で所有者に知らせ(72時間待たずに入れた版の一覧は「週次監査: 逸脱あり」に載せる)、解消したIssueは自動でクローズする。実行が失敗で終わるのは、判定不能のときとIssueへの反映に失敗したときに限る |
| 定期 | canary-verify.yaml | 月次 (schedule) / 手動 | canary.yamlが生成したカナリアPR6件が期待どおりのチェックで赤になっているかを照合する。実行の長いチェックの結論が出揃うよう生成の3日後に発火する。逸脱があればIssue「カナリア照合: 逸脱あり」、判定できなければIssue「カナリア照合: 判定不能」で所有者に知らせ、解消したIssueは自動でクローズする。実行が失敗で終わるのは、判定不能のときとIssueへの反映に失敗したときに限る |
| 定期 | audit-inventory.yaml | 月次 (schedule) / 手動 | 開発環境・本番・検査ツールの版とサポート期限を集め、使っている版・最新のリリース・サポート期限の表をIssue「棚卸し台帳: 版とサポート期限」にコメントして所有者に知らせる。良し悪しの判定はせず、取得できなかった欄は理由を添えて表に残す。実行が失敗で終わるのは、スクリプトの自己テストに失敗したときと、Issueへの書き込みに失敗したときに限る |

依存パッケージの更新はDependabotが担当します。設定は`.github/dependabot.yml`にあります。backend(Goのモジュール)・frontend(npm)・Dockerのベースイメージ・terraformの検査ツール(tflintとcheckov)は週次でメジャー更新を除いたバージョン更新、GitHub Actionsのアクションは月次でメジャー更新も含めたバージョン更新のプルリクエストを作成します。ただし、開発環境のNode.jsとTerraformのイメージの版は、Dependabotが上げず、ci-tool-version-update.yamlがCIの道具の版と同じ版に上げます。脆弱性が検知された場合は、スケジュールに関係なく修正のプルリクエストの作成が試みられます。Dependabotのプルリクエストにもauto-mergeが予約され、検査がすべて緑になった時点でマージされます(`.github/workflows/`を変更するGitHub Actionsの更新のみ、CODEOWNERSにより所有者の承認後にマージされます。tflintとGoのモジュールの更新は、公開から72時間経つまでauto-mergeが予約されません)。Dependabotが修正のプルリクエストを作らないfrontendの間接依存の脆弱性の警告は、frontend-vuln-fix.yamlが毎日読み、警告が消える版に上げるプルリクエストを作ります。backendのGoの部品と標準ライブラリの脆弱性は、backend-vuln-fix.yamlが毎日govulncheckで調べ、直すプルリクエストを作ります。Dependabotが扱わないメジャー更新とサポート期限は、audit-inventory.yamlが月1回まとめて所有者に報告します。

本番リリースは、release.yamlを人間が手動で実行したときにのみ行われます。対象はmainブランチのCIが成功したコミットに限られ、featureブランチからは起動できません。frontendとbackendの両方をリリースする場合はbackend、frontendの順にデプロイし、backendのデプロイに失敗した場合はfrontendを公開しません。frontendの公開に失敗した場合は、成功済みのartifactを再配布して復旧します。

| 特徴 | 説明 |
|------|------|
| OIDC認証 | GitHub ActionsからAWSへのアクセスキーレス認証 |
| 変更検知 | paths-filterによる変更ファイルに応じた条件付き実行 |
| 検証済みリリース | 本番デプロイの対象は、CIがすべて成功したmainブランチの成果物に限定される |
| Build once / Deploy same artifact | Frontendのproduction buildをCIで行い、検証済みartifactを配布・rollbackに再利用 |
| ローリングアップデート | ECSサービスの無停止デプロイと回路ブレーカーによるbackend自動rollback |
| キャッシュ無効化 | フロントエンド配布・rollback時のCloudFrontキャッシュ自動無効化 |
| State管理 | Terraform StateのS3保存と、同じS3に置く鍵のファイルによるロック制御 |

### セキュリティ対策

- CloudFront → ALB間のオリジン検証（カスタムヘッダー）
- WAFによるAWSマネージドルール適用（SQLi、XSS、悪意あるBot対策）
- プライベートサブネットへのバックエンド配置
- Secrets Managerによる認証情報の一元管理
- HTTPS強制、HttpOnly/Secure Cookie設定
- CSRF対策（トークンベース）
- 認証トークンのサーバー側失効制御

## 技術スタック

### フロントエンド

| カテゴリ | 技術 |
|---------|------|
| 言語 | TypeScript |
| フレームワーク | React 19 |
| ビルドツール | Vite |
| パッケージマネージャー | pnpm |
| 状態管理 | Zustand, TanStack Query |
| UIライブラリ | MUI (Material-UI) |
| ルーティング | React Router v8 |
| テスト | Vitest, Testing Library |
| カバレッジ | Vitest Coverage V8 |
| リンター | ESLint |
| フォーマッター | Prettier, prettier-plugin-organize-imports |
| アナリティクス | Google Analytics 4 |

### バックエンド

| カテゴリ | 技術 |
|---------|------|
| 言語 | Go 1.27 |
| HTTP | net/http, oapi-codegen (OpenAPIの仕様書から受け口のコードを生成) |
| データアクセス | pgx, sqlc (SQLから問い合わせのコードを生成) |
| マイグレーション | 起動時に埋め込んだSQLを適用する自前の部品 (履歴の表 flyway_schema_history の形を引き継ぐ) |
| 認証 | JWT (golang-jwt), bcrypt (golang.org/x/crypto), OIDC |
| PDF生成 | chromedp (Headless Chromium) |
| テンプレートエンジン | html/template, text/template |
| AWS連携 | AWS SDK for Go v2 (S3, SES, Secrets Manager) |
| Redis | go-redis |
| API仕様 | OpenAPI 3 (開発環境のSwagger UIで表示) |
| ログ | log/slog (JSON) |
| テスト | go test, testcontainers-go |
| アーキテクチャテスト | depguard (golangci-lint) |
| カバレッジ | go-test-coverage |
| 変異テスト | Gremlins |
| ビルドツール | make, go build |
| 静的解析 | golangci-lint, govulncheck |
| フォーマッター | gofumpt, goimports |

### インフラ/DevOps

| カテゴリ | 技術 |
|---------|------|
| クラウド | AWS |
| IaC | Terraform |
| CI/CD | GitHub Actions |
| コンテナ | Docker, ECR, ECS Fargate |
| 監視 | CloudWatch Logs |
| 静的解析 | tflint, Checkov |

## 設計

### バックエンド: 機能ごとのパッケージ

Goで標準的な、機能のまとまりごとのパッケージに分けています。依存の向きは、起動の入口からHTTPの受け口、機能のパッケージ、機能によらない部品への一方向とし、golangci-lintのdepguardが機械的に検査します。

```
backend/
├── cmd/keirekipro/           # 起動の入口(設定を読み、部品をつなぎ、HTTPの受け口を開く)
├── internal/
│   ├── httpapi/              # 経路の登録、受け口の処理、生きているかの確認
│   │   ├── gen/              #   OpenAPIの仕様書から生成したコード
│   │   └── middleware/       #   共通の受け口の処理(CORS、CSRF、セキュリティヘッダー等)
│   ├── auth/                 # 認証(ログイン、2段階認証、OIDC連携、メールの確認、パスワードの再設定)
│   ├── resume/               # 職務経歴書(編集、PDF/Markdownの書き出し、バックアップ・リストア)
│   │   └── templates/        #   書き出しのひな形
│   ├── users/                # ユーザー(利用者の情報、プロフィール画像、パスワード、退会)
│   └── platform/             # 機能によらない部品
│       ├── authctx/          #   ログイン中の利用者の受け渡し
│       ├── awsclient/        #   S3・SES・Secrets Manager
│       ├── config/           #   設定と秘密の値の読み込み
│       ├── database/         #   データベースへの接続
│       │   └── sqlcgen/      #     SQLから生成した問い合わせのコード
│       ├── logging/          #   ログの形
│       ├── migrate/          #   表の形の履歴の確かめと適用
│       ├── pdf/              #   PDFの組み立て
│       └── redisstore/       #   Redisへの接続
├── api/openapi.yaml          # APIの仕様書
├── db/
│   ├── migrations/           # マイグレーションのSQL
│   └── queries/              # 問い合わせのSQL
└── assets/                   # 本番のイメージに入れるフォントとメールのひな形
```

### フロントエンド: Bulletproof React

機能ベースのモジュール設計を採用し、関心の分離とスケーラビリティを確保しています。

```
frontend/src/
├── features/              # 機能モジュール
│   ├── auth/              #   認証
│   ├── resume/            #   職務経歴書
│   ├── user/              #   ユーザー設定
│   └── contact/           #   お問い合わせ
│       （各featureは以下のサブディレクトリを持つ）
│         ├── api/         #     API通信
│         ├── components/  #     コンポーネント
│         ├── hooks/       #     カスタムフック
│         ├── stores/      #     状態管理
│         ├── types/       #     型定義
│         └── utils/       #     ユーティリティ
├── components/            # 共通コンポーネント
│   ├── ui/                #   ボタン、テキストフィールド等
│   ├── dnd/               #   ドラッグ&ドロップ
│   ├── layouts/           #   レイアウト
│   └── errors/            #   エラー表示
├── config/                # 設定（環境変数、テーマ、パス定義）
├── hooks/                 # 共通フック
├── stores/                # グローバルストア
├── lib/                   # クライアント設定
├── pages/                 # ページコンポーネント
├── routes/                # ルーティング定義
├── providers/             # プロバイダー
├── types/                 # 共通型定義
└── utils/                 # ユーティリティ
```

## 規模

| 項目 | 数量 |
|------|------|
| APIエンドポイント | 48 |
| データベーステーブル | 17 |

## ディレクトリ構成

```
keirekipro/
├── frontend/                 # フロントエンド (React/TypeScript)
├── backend/                  # バックエンド (Go)
│   ├── Makefile              #   品質チェックの入口(CODEOWNERS保護)
│   └── .golangci.yml         #   静的解析と依存の向きの検査の設定(CODEOWNERS保護)
├── terraform/                # インフラ定義
├── .github/                  # CI/CDと品質検査のワークフロー(CODEOWNERS保護)
│   ├── workflows/            #   CI・品質検査・AIレビュー・リリース・定期実行の各定義
│   ├── scripts/              #   ワークフローから呼び出す検査スクリプト
│   └── CODEOWNERS            #   保護対象ファイルの定義
├── .claude/                  # Claude Codeの設定(スキル・フック)
├── .kiro/                    # spec駆動開発の仕様書とプロジェクト知識
├── docker/                   # Docker設定
├── doc/                      # 設計ドキュメント・開発フロー・監査手順
├── CLAUDE.md                 # AIエージェント向けプロジェクトガイド
├── REVIEW.md                 # /code-review のカスタマイズ
└── compose.yaml
```

## 開発スタイル(AI駆動開発)

本プロジェクトでは、AIコーディングエージェントのClaude Codeが実装からマージまでを担う、自動化された開発パイプラインを採用しています。人間はコードそのものをレビューせず、仕様の判断とリリースの判断に専念します。コードの品質は、テスト・静的解析・カバレッジ基準・別のAIによるレビューといった自動チェックの積み重ねで担保します。

開発の流れは次のとおりです。人間が手を動かすのは青の6箇所だけで、それ以外はAIと自動チェックが進めます。

```mermaid
flowchart LR
    H1["👤 人間<br/>/request で壁打ちして<br/>作るものを決める"]
    A0["🤖 AI<br/>要望をIssueに起票"]
    H5["👤 人間<br/>/start を打って<br/>着手させる"]
    A3["🤖 AI<br/>進め方を決める"]
    H6["👤 人間<br/>判断を読んで<br/>返事をする"]
    A1["🤖 AI<br/>仕様書を作成"]
    H2["👤 人間<br/>要件・設計・タスクを<br/>3段階で承認"]
    A2["🤖 AI<br/>実装・テスト・PR作成"]
    C1["⚙️ 自動チェック<br/>品質・検査回避・脆弱性・<br/>別AIのレビュー"]
    H4["👤 人間<br/>承認"]
    M["✅ 自動マージ"]
    H3["👤 人間<br/>動作確認して<br/>リリース実行"]

    H1 --> A0 --> H5 --> A3
    A3 -->|仕様書が要る| A1 --> H2 --> A2
    A3 -->|仕様書が要らない| H6 --> A2
    A2 --> C1 --> M --> H3
    C1 -->|影響の大きい変更のみ| H4 --> M

    classDef human fill:#dbeafe,stroke:#1d4ed8
    classDef ai fill:#f3e8ff,stroke:#7c3aed
    classDef auto fill:#dcfce7,stroke:#15803d
    class H1,H2,H3,H4,H5,H6 human
    class A0,A1,A2,A3 ai
    class C1,M auto
```

青 = 人間、紫 = AI、緑 = 自動。マージまでのコード作業に人間は一切関与せず、本番反映は人間の手動実行だけが行えます。

人間はチャットのコマンドで進めます。Issueへの着手は、仕様書が要るかどうかに依らず `/start` だけで始めます。仕様書が要るとAIが判断したときは、AIに頼まれてから仕様づくりのコマンドを打ちます。仕様づくりでは、AIが書いた文書を確認しながらコマンドを打ち進め、コマンドの実行がそのまま前段階の承認になります。

| 順 | 操作 | 起きること |
|---|---|---|
| 0 | `/request` | 要望の壁打ちを始める。AIが調べたうえで、決めることが尽きるまで推奨を添えて聞き、決まったことを記録する。最後に要望のIssue案を見せ、了承すると起票する |
| 1 | `/start #Issue番号` | Issueに着手させる。AIがIssueの本文とその時点のコードを調べて進め方を決め、判断と理由を知らせる。仕様書が要らなければ、AIは判断と理由を示したところで止まる。人間が判断を読んで「進めて」と返事をすると、AIは実装し、プルリクエストを出す。AIが決められないことがあれば、推奨を付けた問いを1回出し、答えを待つ。答えはAIがIssueの本文の「決めた方式」に書き足し、そのあと実装する |
| 2 | `/kiro-spec-init #Issue番号` | AIに頼まれたときに打つ。AIがIssueを読んで説明文を組み立て、`.kiro/specs/{feature名}/` を用意してfeature名を知らせる。すでにある仕様書を新しいIssueのために直すときは、AIに頼まれた `/kiro-spec-init #Issue番号 {既存のfeature名}` を打つ。その仕様書の承認は取り消され、要件から作り直す。ほかのセッションが同じ仕様書を直しているときは、AIは仕様書を書き換えずに止まり、そのセッションをやめたかを尋ねる |
| 3 | `/kiro-spec-requirements {feature名}` | AIが要件(requirements.md)を書き、別のAIがレビューする → 要件とレビュー結果を確認する |
| 4 | `/kiro-spec-design {feature名}` | 要件を承認したことになり、AIが設計(design.md)を書き、別のAIがレビューする → 設計とレビュー結果を確認する |
| 5 | `/kiro-spec-tasks {feature名}` | 設計を承認したことになり、AIがタスク(tasks.md)を書き、別のAIがレビューする → タスクとレビュー結果を確認する |
| 6 | `/kiro-impl {feature名}` | タスクを承認したことになり、AIが実装を始める。以降マージまで自動で進む |

仕様書を書くAIと、それをレビューするAIは別のモデルです。書いた本人が見直すと同じ勘違いを繰り返すため、レビューは独立したAIが行い、指摘と対応が `.kiro/specs/{feature名}/reviews/` に残ります。

運用の詳細は次のドキュメントにまとめています。

- [監査手順](doc/開発フロー/監査手順.md)
- [基盤構築手順](doc/開発フロー/基盤構築手順.md)
- [参加者セットアップ手順](doc/開発フロー/参加者セットアップ手順.md)

### 人間とAIの分担

人間が行うのは次の6つです。

| 人間の作業 | 内容 |
|---|---|
| 作るものを決める | `/request` で壁打ちを始め、何を作るか・何を直すかを決める。AIが起票する前に、Issueの案を確認する |
| 着手の判断を確かめる | `/start` のあとにAIが示す判断と理由を読み、よければ「進めて」と返事をする。判断がおかしいと思ったら、どう進めるかを返事に書く |
| 仕様を承認する | spec駆動開発で作成される要件・設計・タスクのドキュメントを読んで承認する(コードではなく仕様を判断する) |
| 仕組みを監査する | 自動チェックが正しく機能し続けているかを、監査の通知Issueと週次・月次・半期の点検で確認し、すり抜けた問題はチェックの追加・強化につなげる([監査手順](doc/開発フロー/監査手順.md)) |
| 影響の大きい変更を承認する | DBマイグレーション・ビルド設定・ライブラリの入手先・チェック設定の変更を含むプルリクエストに限り、承認ボタンを押す |
| リリースを判断する | 本番デプロイの前にローカル環境で動作を確かめ、問題がなければデプロイを手動で実行する |

それ以外の作業(実装・テスト・コミット・プルリクエストの作成・レビュー指摘への対応)はClaude Codeが行います。プルリクエストは、Codexによる自動レビューがコード品質と仕様適合の両方を問題なしと判定し、CIの必須チェックがすべて成功すると、自動的にマージされます。

### 開発の進め方

進め方は、人間が `/start` で着手させたときにAIが決めます。AIはIssueの本文とその時点のコードを調べ、次の4つの観点を当てはめます。1つでも当たれば仕様書を作り、どれにも当たらなければ仕様書を作らずに実装します。変更の行数の見込みは、この判断に使いません。

1. 新しい機能か
2. 作り方を選ぶ必要があるか
3. Issueの本文だけで完成の形が決まらないか
4. マージを取り消しても元に戻らないか

観点ごとの「当たる」「当たらない」の定義は、[.claude/skills/start/SKILL.md](.claude/skills/start/SKILL.md) の「観点の定義」にあります。

| 場面 | 進め方 |
|---|---|
| 観点に1つでも当たる | cc-sddによるspec駆動開発。AIに頼まれて人間が仕様づくりのコマンドを打ち、要件定義・設計・タスク分解の各ドキュメントを承認したうえで、Claude Codeが自律的に実装する |
| どの観点にも当たらない | AIが判断と理由を知らせて止まる。人間が判断を読み、よければ「進めて」と返事をし、おかしいと思ったらどう進めるかを返事に書く。AIは「進めて」の返事を受けてからIssueをもとに実装する。AIが決められないことがあれば、推奨を付けた問いを1回出し、答えを待つ。答えはAIがIssueの本文の「決めた方式」に書き足し、そのあと実装する |
| 1つの仕様書に収まらない | AIが分け方を示して止まる。人間が了承すると、AIが部分ごとのIssueを元のIssueに紐づけて起票し、部分ごとに進める |
| 200行の検査 | 仕様書の無いプルリクエストのコード差分が200行を超えると、人間がそのプルリクエストの最新のコミットを承認するまでCIが止める。承認のあとにコミットが足されたら、承認し直すまで止める。これは仕様書の無い大きな変更を人間に見せるためのもので、着手時の判断の基準ではない |
| 定常メンテナンス | 定期実行の仕組みが、品質チェック・依存パッケージの更新・プルリクエストの監視などを自動で行う |

### 品質を担保する仕組み

人間がコードをレビューしない代わりに、次の自動チェックを何層にも重ねています。

| 仕組み | 内容 |
|---|------|
| テストとカバレッジ基準 | Vitestとgo test(testcontainers-go)によるテストに加え、カバレッジが基準値を下回るとCIが失敗する |
| 静的解析 | ESLint・TypeScript・golangci-lint(depguardによる依存の向きの検査を含む)・tflint・Checkovで、アーキテクチャ境界の違反やコードの問題を機械的に検査する |
| 検査回避の検知 | テストのスキップ化・アサーションの削除・型チェックの抑止コメントなど、チェックを形だけ通すための変更をCIが検知して失敗させる |
| 別のAIによるレビュー | 実装したClaude Codeとは別系統のAIであるCodexが、すべてのプルリクエストをレビューする。レビュアーには過去の指摘を渡さず、毎回まっさらな状態で審査させる。指摘への対応は自動で行い、5往復で機械的に打ち切って人間が判断する |
| 影響の大きい変更の承認 | DBマイグレーション・ビルド設定・ライブラリの入手先・品質チェック設定の変更は、人間が承認しなければマージされない |
| チェック設定自体の保護 | 品質チェックの設定ファイルはCODEOWNERSで保護されており、AIエージェントが自分の判断で変更することはできない |
| リリースの分離 | mainブランチへのマージだけでは本番に反映されず、デプロイは人間が手動で実行する |
| 定期的な健全性確認 | 問題のある変更をわざと含めたプルリクエストを毎月自動生成し、チェックの仕組みが正しく検知できることを確かめる |

### 利用しているMCP

| MCP | 用途 |
|-----|------|
| Context7 MCP | ライブラリ・フレームワークの公式ドキュメント参照 |
| Playwright MCP | ブラウザを実際に操作しての画面確認 |

### 主なカスタムスキル

| Skill | 用途 |
|------|------|
| `/request` | 要望の壁打ちを始め、決まったことを記録して要望のIssueを起票する |
| `/start` | Issueへの着手の入口。Issueの本文とその時点のコードを調べ、4つの観点で仕様書が要るかどうかと進め方を決める |
| `/verify-frontend` `/verify-backend` `/verify-terraform` `/verify-all` | 品質チェック一式の実行と結果報告 |
| `/verify-ui` | 開発サーバを起動して実際の画面を確認 |
| `/ship-it` | 検証からコミット・プルリクエスト作成までの一連の出荷作業。自動マージの予約はワークフローが行い、予約が付いたことを確かめる |
| `/review-loop` | Codexレビューの指摘への対応 |
| `/spec-review` | 仕様書を別のAIにレビューさせ、指摘と対応を記録に残す |
| `/memory-inspect-now` | Claude のメモリファイルを順に示して消すかどうかを会話の中で尋ね、開発者が消すと答えたメモリファイルを消す |
| `/retrospective` | チェックをすり抜けた問題を仕組みの改善につなげる振り返り |
| `/kiro-*` | spec駆動開発(cc-sdd)の各工程 |
