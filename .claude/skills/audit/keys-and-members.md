# API キーや秘密鍵を取り替える、開発者を加える、外す

操作は、書いてある順に、SKILL.md の「守ること」のとおり1つずつ案内する。新しい API キーや秘密鍵が動くことを確かめるまで、古い API キーや秘密鍵を消すよう頼まない。漏れた疑いがあるときは、先にどの API キーや秘密鍵がどこに出たかを聞き、ほかに同じ場所に出た API キーや秘密鍵が無いかを調べる。

「リポジトリの Secrets」は <https://github.com/DogisRiki/KeirekiPro/settings/secrets/actions>、「Dependabot の Secrets」は <https://github.com/DogisRiki/KeirekiPro/settings/secrets/dependabot> である。どちらも所有者だけが開ける。

## bot の PAT(`gh` が使えない)

`gh auth status` に `The token in keyring is invalid` と出るか、`gh` と push が全部失敗するときに行う。このときは Claude も GitHub を読めないので、案内を先に書く。

1. bot のアカウントで <https://github.com/settings/tokens> を開き、使っているトークンの「Regenerate token」を押す。Expiration は `Custom` で1年後にする。作り直すと、前のトークンはその場で使えなくなる
2. その PC のターミナルで、リポジトリのフォルダから次を実行し、新しいトークンを貼り付けるよう依頼する。貼り付けた文字は画面に表示されない
   - Windows: `& "C:\Program Files\Git\bin\bash.exe" .claude/scripts/setup/setup.sh github`
   - macOS と Linux: `bash .claude/scripts/setup/setup.sh github`
3. Claude が `gh api user --jq .login` を実行し、`DogisRiki-bot` が返ることを確かめる。返らなければ、Claude Code を開き直すよう頼む
4. ほかの開発者がいれば、新しいトークンを、パスワード管理ツールの共有などほかの人が読めない方法で渡し、それぞれの PC で2と3を行うよう伝える
5. 新しい期限をカレンダーに入れるよう頼む

## 開発者が加わった

1. 所有者が、[KeirekiPro](https://github.com/DogisRiki/KeirekiPro/settings/access) と [KeirekiPro-vuln-findings](https://github.com/DogisRiki/KeirekiPro-vuln-findings/settings/access) の両方で、Add people からその人のアカウントを招待する。片方だけだと、脆弱性の Issue を読めない
2. 所有者が、bot の PAT を、パスワード管理ツールの共有など、ほかの人が読めない方法で渡す
3. その開発者が、2通のメールの招待を承諾し、`doc/開発フロー/参加者セットアップ手順.md` を行う。残りの設定は、その PC の Claude が `/setup` で案内する
4. Claude が `gh api repos/<リポジトリ>/collaborators --jq '.[].login'` で、両方に入ったことを確かめる。権限が無くて読めなければ、所有者に画面で見てもらう

## 開発者が抜けた、bot の PAT が漏れた疑いがある

bot の PAT は開発者全員が同じものを使い、公開のリポジトリへの書き込みと、直していない脆弱性の Issue の読み書きができる。すぐに行う。

1. 開発者が抜けたときは、所有者が、上の2つのリポジトリの画面で、その人の行の Remove を押す
2. 「bot の PAT」の1から5を行う
3. その人が Claude の契約のトークンを作っていたときは「Claude を動かす鍵」も、AWS か本番の値を知っていたときは、知っていた値の節も行う
4. 漏れた疑いがあるときは、所有者が bot のアカウントの [Security log](https://github.com/settings/security-log) に、覚えのない操作が無いかを見る。Claude は、bot の名前のコミット、PR、Issue、ワークフローの実行を、漏れた疑いの日から今まで調べ、会話の記録に無いものを挙げる。所有者には、2つのリポジトリの Collaborators に知らないアカウントが無いかも見てもらう

## GitHub App の秘密鍵

ワークフローの `Create app token` のステップが失敗するとき、漏れた疑いがあるときに行う。

1. 所有者のアカウントで [keirekipro-ci](https://github.com/settings/apps/keirekipro-ci) を開き、Credentials の Key pairs タブの New key で、秘密鍵のファイルをダウンロードする
2. リポジトリの Secrets と Dependabot の Secrets の**両方**で、`CI_APP_PRIVATE_KEY` をファイルの中身に更新する
3. Claude が `gh workflow run auto-merge.yaml --ref main` を動かし、成功で終わることを確かめる。Dependabot の側は、更新の日時で確かめてもらう
4. 所有者が、1の画面で古い API キーや秘密鍵を Delete で消し、ダウンロードしたファイルを PC から消す
5. Claude が、失敗していた実行を動かし直す

## Claude を動かす鍵

「Claude を動かす鍵を取り替えてください」の Issue が来たとき、Secret `CLAUDE_CODE_OAUTH_TOKEN` を作ってから1年がたつ前に行う。

1. Claude の契約を持つ開発者が、自分の PC のターミナルで `claude setup-token` を実行し、ブラウザで許可する。ターミナルに出たトークンをコピーする
2. 所有者が、リポジトリの Secrets の `CLAUDE_CODE_OAUTH_TOKEN` を、そのトークンに更新する。行が無ければ New repository secret で足す
3. Claude が、API キーや秘密鍵が無くて止まっていた実行を動かし直す。Claude が動けた実行のあとに、Issue は自動で閉じる

## Google と GitHub のログインのクライアントシークレット

平日の7:50から20:05の間に続けて行う。手順6が済むまで古いものを消さない。消すと、本番か開発環境でログインできなくなる。

1. 所有者が、新しいクライアントシークレットを作る
   - Google: [Google Auth Platform のクライアント](https://console.cloud.google.com/auth/clients)でプロジェクト `KeirekiPro` の `KeirekiPro Web Client` を開き、「Add secret」を押す
   - GitHub: [OAuth Apps](https://github.com/settings/developers) の `KeirekiPro` を開き、「Generate a new client secret」を押す
2. 所有者が、[Environments](https://github.com/DogisRiki/KeirekiPro/settings/environments) の `production` の Environment secrets を更新する。Google は `TF_VAR_google_oauth_client_secret`、GitHub は `TF_VAR_github_oauth_client_secret`
3. Claude が、`terraform/environments/prod/terraform.tfvars` の `secret_versions` の `oidc` を1つ上げる PR を作り、マージまで確認する
4. 所有者が [Terraform Apply](https://github.com/DogisRiki/KeirekiPro/actions/workflows/terraform-apply.yaml)、続けて [Production Release](https://github.com/DogisRiki/KeirekiPro/actions/workflows/release.yaml) を、`main` で動かす。Claude は `.claude/skills/ship-it/terraform-and-release.md` のとおりに確認する
5. 所有者が、本番の画面で、Google と GitHub のそれぞれでログインできることを確かめる。できなければ、2の値を入れ直してもらい、3からやり直す
6. 開発環境が本番と同じクライアントを使っていないかを、開発者それぞれが確かめる。`docker/localstack/.env.local` の `GOOGLE_CLIENT_ID` と `GITHUB_CLIENT_ID` を、1の画面のクライアントIDと見比べる。Claude はこのファイルを読まない。同じだったときは、`docker/README.md` のとおりに開発用の登録を作って値を差し替え、リポジトリの最上位で次を実行する

   ```powershell
   docker compose up -d --force-recreate localstack && docker compose restart backend
   ```

7. 所有者が、1の画面で古いものを消す。Google では先に「無効にする」を押す。もう一度ログインできることを確かめる
8. 開発者それぞれが `bash start-dev.sh` を実行する。`[oidc] 誤り` が出たら、下の行に書かれた場所を直す。`[oidc] 確かめられなかった` が出たら、通信できる状態にして実行し直す

## DB のユーザーのパスワード

漏れた疑いがあるときに行う。パスワードは Terraform が作って Secrets Manager に入れるので、人は決めず、見ない。平日の7:50から20:05の間に続けて行う。途中の数分は、画面の操作が失敗することがあると先に伝える。

| ユーザー | 使う場面 | `secret_versions` の行 |
|---|---|---|
| `keirekipro_app` | アプリが表のデータを読み書きする | `rds_app` |
| `keirekipro_master` | backend の起動の前に、マイグレーションを適用する | `rds` |

1. Claude が、`terraform/environments/prod/terraform.tfvars` の `secret_versions` の、替えるユーザーの番号を1つ上げる PR を作り、マージまで確認する
2. 上の「クライアントシークレット」の4と同じく、Terraform Apply と Production Release を行う
3. 所有者が、本番にログインし、職務経歴書の一覧が出ることを確かめる

## コンテナ監視が使う AWS のロールの権限

1. Claude が、`doc/インフラ設計/手順書/手動作業手順.md` の 4.5 の `scan-role-policy.json` を、変えたあとの権限に直す PR を作る
2. マージのあと、Claude が、`<AWSアカウントID>` を `aws sts get-caller-identity` の値で埋めたファイルを `.claude/.state/` に作り、`aws login && aws iam put-role-policy …` を1行で用意する。ファイルは絶対のパスで渡す。所有者が実行する
3. Claude が、4.5 の手順4のコマンドで、4つとも `implicitDeny` になることを確かめる。1つでも `allowed` なら、すぐに元の権限に戻すコマンドを用意する
