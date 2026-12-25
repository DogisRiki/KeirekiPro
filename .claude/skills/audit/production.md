# 本番の調査と変更

- 読み取りのコマンドは Claude が実行する。`aws sts get-caller-identity` が失敗したら、開発者に `aws login` を実行し、ブラウザで「新しいセッションにサインイン」を押すよう依頼する
- 本番を変更するコマンドは、Claude が値をすべて埋めて1行で用意し、開発者が実行する。形は `aws login && aws … --region ap-northeast-1 --profile keirekipro-admin` にする。このプロファイルが無い PC では、`doc/インフラ設計/手順書/手動作業手順.md` の 1.2.3 を先に行う
- 変更するコマンドを提示する前に、変更される内容、停止する時間(分)、失敗したときに元に戻す方法を書く
- 本番の DB とアプリは、平日の7:50から20:05の間だけ動作している

## 前のバージョンに戻す

発生している問題を先に確認する。backend は、リリースが失敗すると ECS が自動で前のバージョンに戻すので、戻っていれば何もしない。DB は戻さない。1つ前のリリースの backend は、現在の DB のまま動作する。2つ以上前に戻すときは、間のマイグレーションが古いコードで動作するかを確認する。

**frontend**

1. Claude が、現在リリースされているバージョンの1つ前のバージョンを選ぶ。Production Release と Frontend Rollback の成功した実行の履歴から現在のコミットを読み、戻す先のコミットの、`main` で成功した CI Workflow の実行の番号を `gh run list --workflow ci.yaml --branch main --status success --json databaseId,headSha,createdAt` で探す。成果物 `frontend-dist` が残っていることを `gh api repos/{owner}/{repo}/actions/runs/<番号>/artifacts` で確認する
2. 所有者に、[Frontend Rollback](https://github.com/DogisRiki/KeirekiPro/actions/workflows/frontend-rollback.yaml) の Run workflow で、Branch を `main`、番号を1の番号にして実行し、Review deployments で `production` を承認するよう依頼する
3. Claude が、実行が成功で終了することを確認する

**backend**

1. Claude が、現在のバージョンと、その前のバージョンを確認する

   ```bash
   aws ecs describe-services --cluster keirekipro-cluster --services keirekipro-backend-service --region ap-northeast-1 --query "services[0].deployments[*].[status,taskDefinition,rolloutState]" --output text
   aws ecs list-task-definitions --family-prefix keirekipro-backend-task --sort DESC --max-results 5 --no-paginate --region ap-northeast-1 --query taskDefinitionArns --output json
   aws ecs describe-task-definition --task-definition keirekipro-backend-task:<番号> --region ap-northeast-1 --query "taskDefinition.containerDefinitions[0].image" --output text
   ```

   戻す先は、現在の番号の1つ前から順に確認し、イメージの末尾が `:placeholder` でない最初の番号にする。`:placeholder` のバージョンは動作しない
2. 所有者に、次の形のコマンドの実行を依頼する

   ```powershell
   aws login && aws ecs update-service --cluster keirekipro-cluster --service keirekipro-backend-service --task-definition keirekipro-backend-task:<番号> --region ap-northeast-1 --query service.taskDefinition --output text --profile keirekipro-admin
   ```

3. Claude が、1の最初のコマンドで、選んだ番号が `COMPLETED` になるまで確認する

戻したあと、Claude は、原因を修正する PR を作る。修正が完了するまで次のリリースを行わないよう伝える。

## 通信の記録を検索する

日時、IPアドレス、ファイルの名前、使われたロールのどれかを質問し、Claude が次を実行する。日時は日本時間で指定する。

```bash
bash .claude/scripts/ops/access-logs.sh 2026-12-14 10:30 203.0.113.10
```

表示された行を読み、日時、送信元、操作の内容、許可されたか拒否されたかを文で伝える。記録にはユーザーの IPアドレスが含まれるので、公開の場所に書かない。

| 種類 | 主に確認する項目 |
|---|---|
| WAF | `action`(`ALLOW` は許可、`BLOCK` は拒否)、`terminatingRuleId`(拒否したルール)、`uri` |
| CloudFront | `cs-method`、`cs-uri-stem`、`sc-status` |
| VPC の中の通信 | 左から4つ目(送信元)、5つ目(送信先)、6つ目と7つ目(ポート)、後ろから2つ目(`ACCEPT` は許可、`REJECT` は拒否) |
| ファイルの読み書き | `eventName`(`GetObject` は読み取り、`PutObject` は書き込み)、`userIdentity` の `arn`(使われたロール)、`requestParameters` の `key`(ファイル) |

記録は90日以内に削除されるので、それより前の日時は検索できない。

## データベースのバージョンを上げる

1. Claude が、現在のバージョンと上げられるバージョンを確認する

   ```bash
   aws rds describe-db-instances --db-instance-identifier keirekipro-db --region ap-northeast-1 --query "DBInstances[0].[DBInstanceStatus,EngineVersion,PendingModifiedValues]" --output json
   aws rds describe-db-engine-versions --engine postgres --engine-version <今のバージョン> --include-all --region ap-northeast-1 --query "DBEngineVersions[*].ValidUpgradeTarget[*].{AutoUpgrade:AutoUpgrade,EngineVersion:EngineVersion}" --output table
   ```

   `AutoUpgrade` が `True` の行があれば、AWS が水曜の8:30から9:00の間に自動で上げる。急ぐ理由が無ければ、何もしない
2. 所有者に、平日の7:50から20:05の間に、同じ17系の中で上げる先を埋めた次の形のコマンドの実行を依頼する。**実行するとすぐに更新が始まり、本番がおよそ10分停止する**ことを先に伝える

   ```powershell
   aws login && aws rds modify-db-instance --db-instance-identifier keirekipro-db --engine-version <上げる先のバージョン> --apply-immediately --region ap-northeast-1 --profile keirekipro-admin
   ```

3. Claude が、1の最初のコマンドで `available`、上げた先のバージョン、空の `{}` が表示されるまで確認する

17系から18系のようなメジャーバージョンは、この手順で上げない。`terraform/` と開発環境のバージョンも変更が必要なので、Issue を起票する。

## 管理者を増やす

管理者が1人でも管理の画面を使えるなら、「管理者を追加」で増やし、「管理者一覧」で一般のユーザーに戻す。1人目と、管理者が管理の画面を使えないときは、次の手順で行う。

1. 管理者にする人が、本番で登録を完了し、設定の画面でパスキーを登録しているかを質問する。登録していない人は管理者にできない
2. 本番を操作できる開発者に、自分のターミナルで、リポジトリの最上位で次を実行するよう依頼する。メールアドレスはスクリプトが入力を求めるので、会話に書かないよう伝える

   ```powershell
   bash .claude/scripts/ops/admin-role.sh grant
   ```

3. 結果は画面に日本語で表示される。管理者にした人は、すべての端末でログアウトされる。本人がパスキーで再度ログインすると、管理の画面を開ける
4. 失敗した場合は、画面に表示されたタスクの番号だけを質問し、Claude が `aws logs filter-log-events --log-group-name /ecs/keirekipro-backend --log-stream-names ecs/keirekipro-backend/<番号>` と `aws ecs describe-tasks` で原因を調査する。「利用者が居ない」は、メールアドレスの綴りか大文字と小文字の違いである

## 管理者がパスキーをすべて紛失した

管理者は、メールだけではログインを復旧できない。パスキーを登録する前にパスワードを忘れた管理者も、同じ手順で復旧する。

1. 復旧を依頼した人が本人であることを、電話か対面で確認したかを質問する。**確認できるまで、次の手順に進まない。** メールを乗っ取った第三者が依頼している可能性があるためである
2. 本番を操作できる開発者に、次を実行するよう依頼する。管理者のロールと、紛失したパスキーの登録が解除される

   ```powershell
   bash .claude/scripts/ops/admin-role.sh revoke
   ```

3. 本人が、本番のログインの画面の「パスキーを使えなくなった方はこちら」から申し込み、届いたメールのリンクでパスキーを登録し、ログインできることを確認する
4. 「管理者を増やす」の手順2から行い、再度管理者にする
