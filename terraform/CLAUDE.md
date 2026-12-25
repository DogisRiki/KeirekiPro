# terraform ガイド(AWS IaC)

terraform配下・CI/CD(`.github/workflows/`)に関わる変更のとき常に適用する。

## 構成

| パス | 内容 |
|---|---|
| `modules/` | 再利用モジュール(VPC / ALB / ECS / RDS / CloudFront / WAF / SES 等) |
| `main.tf` などの直下の `.tf` | ルートモジュール。`modules/` のモジュールを組み合わせる |
| `environments/` | 環境ごとの変数の値(本番の `prod/terraform.tfvars` のみ) |

## 安全不変条件(絶対に守る)

- **`terraform apply` をローカルで実行しない**。applyは人間が手動実行するワークフロー(terraform-apply.yaml)でのみ行う
- **PRで実行されるワークフローはAWSに接続しない**。PRで実行される `terraform-plan.yaml` は静的検査だけを行い、
  AWSの権限も本番のシークレットも持たない。本番の状態との差分(plan)は、人間が起動した
  `terraform-apply.yaml` が、本番のリソースを変更できないロールで作り、所有者が承認したときだけ適用する。
  差分は、所有者の代わりに Claude が読み、承認してよいかをチャットに書く(手順は `.claude/skills/ship-it/terraform-and-release.md`)。PRのジョブにAWSの認証や本番のシークレットを追加しない
- デプロイゲートを弱めない: release.yaml の手動トリガー構造、ブランチ保護のrequired checks、
  CI内の検証ステップを削除・緩和しない
- CIのbypass(`--no-verify`、requiredチェックのskip条件追加等)を仕込まない
- セキュリティ系リソース(WAF / IAM / SecurityGroup / Secrets)の権限を広げる変更は
  変更理由をPR本文に明記する
- ステートファイル・シークレット値をリポジトリに書かない
- **本番で実行されるプログラムを、Terraform の設定のファイル(`.tf` `.tfvars` など)の中に直接書かない。** 別のファイルに書き、`file()` で読み込む(例: `modules/cloudfront/spa-rewrite.js`)。
  `terraform/` の下で、Terraform の設定のファイルのほかのファイルは、必須の検査 `vuln-review` が脆弱性のレビューを求めるアプリのコードとして扱われる。設定のファイルの中に直接書いたプログラムは、レビューを求められないまま本番にリリースされる。
  コンテナを起動する命令(ECS のタスク定義の `command`)と、コンテナが正常に動作しているかを確認する1行の命令(`healthCheck` の `command`)は、本番で実行されるプログラムに含めず、今までどおり設定のファイルに書く。
- AWS の状態を確認するために `aws` を実行する前に、人間に `aws login` を依頼する(ブラウザで MFA 付きのログインをして一時的な認証情報を得る。AWS CLI 2.32.0 以上)。
  ログインしていなければログイン切れのエラーになるのが正しい。長く有効なアクセスキーを作る案や、`~/.aws/credentials` にアクセスキーを置く案を出さない。
  使用後は、人間が `aws logout` する
- 開発者の IAM ユーザーは AWS を読むことしかできない。そのため、AWS を変更する操作を人間に依頼するときは、Claude は、`aws login` だけでなく、管理者権限のロール `keirekipro-admin-role` への切り替えまでを、次の順で案内する。
  AWS を読むだけの操作では、Claude は今までどおり `aws login` だけを案内する。手順の詳しい内容は `doc/インフラ設計/手順書/手動作業手順.md` の「1.2.3 AWSを変更するときに切り替える」にある
  1. `~/.aws/config` に `keirekipro-admin` のプロファイルがまだ無ければ、人間が手動作業手順の 1.2.3 のとおりに追加する
  2. 人間が `aws login && aws sts get-caller-identity --profile keirekipro-admin` を実行する。ブラウザで「新しいセッションにサインイン」を押し、パスワードとパスキーでログインする。
     ロールは、多要素認証から60秒を過ぎた切り替えを拒否する。そのため、ログイン済みのユーザーを選ばず、2つのコマンドを続けて実行する。表示された `Arn` が `assumed-role/keirekipro-admin-role/` を含めば、切り替えは完了している
  3. 人間が、AWS を変更するコマンドに `--profile keirekipro-admin` を付けて実行する。コンソールで変更するときは、右上のアカウント名のメニューの「ロールの切り替え」で `keirekipro-admin-role` に切り替える

## 完了前コマンド(この順で直列実行)

```
bash .claude/scripts/parallel/run-check.sh terraform terraform fmt -check -recursive
bash .claude/scripts/parallel/run-check.sh terraform terraform validate
bash .claude/scripts/parallel/run-check.sh terraform tflint --recursive
bash .claude/scripts/parallel/run-check.sh terraform checkov -d .
```

fmtで差分が出た場合は `-check` を外して整形してから再実行する。
