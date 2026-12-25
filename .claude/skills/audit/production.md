# 本番を調べる、変える

- 読むコマンドは Claude が実行する。`aws sts get-caller-identity` が失敗したら、開発者に `aws login` を実行し、ブラウザで「新しいセッションにサインイン」を押すよう頼む
- 本番を変えるコマンドは、Claude が値を全部埋めて1行で用意し、開発者が実行する。形は `aws login && aws … --region ap-northeast-1 --profile keirekipro-admin` にする。このプロファイルが無い PC では、`doc/インフラ設計/手順書/手動作業手順.md` の 1.2.3 を先に行う
- 変えるコマンドを渡す前に、何が変わり、何分止まり、失敗したらどう戻すかを書く
- 本番の DB とアプリは、平日の7:50から20:05の間だけ動いている

## 前に戻す

何が起きているかを先に調べる。backend は、リリースが失敗すると ECS が自動で前に戻すので、戻し終わっていれば何もしない。DB は戻さない。1つ前のリリースの backend は、今の DB のまま動く。2つ以上前に戻すときは、間のマイグレーションが古いコードで動くかを確かめる。

**frontend**

1. Claude が、今出ているバージョンの1つ前のバージョンを選ぶ。Production Release と Frontend Rollback の成功した実行の履歴から今のコミットを読み、戻す先のコミットの、`main` で成功した CI Workflow の実行の番号を `gh run list --workflow ci.yaml --branch main --status success --json databaseId,headSha,createdAt` で探す。成果物 `frontend-dist` が残っていることを `gh api repos/{owner}/{repo}/actions/runs/<番号>/artifacts` で確かめる
2. 所有者に、[Frontend Rollback](https://github.com/DogisRiki/KeirekiPro/actions/workflows/frontend-rollback.yaml) の Run workflow で、Branch を `main`、番号を1の番号にして動かし、Review deployments で `production` を承認するよう頼む
3. Claude が、実行が成功で終わることを確かめる

**backend**

1. Claude が、今のバージョンと、その前のバージョンを調べる

   ```bash
   aws ecs describe-services --cluster keirekipro-cluster --services keirekipro-backend-service --region ap-northeast-1 --query "services[0].deployments[*].[status,taskDefinition,rolloutState]" --output text
   aws ecs list-task-definitions --family-prefix keirekipro-backend-task --sort DESC --max-results 5 --no-paginate --region ap-northeast-1 --query taskDefinitionArns --output json
   aws ecs describe-task-definition --task-definition keirekipro-backend-task:<番号> --region ap-northeast-1 --query "taskDefinition.containerDefinitions[0].image" --output text
   ```

   戻す先は、今の番号の1つ前から順に見て、イメージの終わりが `:placeholder` でない最初の番号にする。`:placeholder` のバージョンは動かない
2. 所有者に、次の形のコマンドを頼む

   ```powershell
   aws login && aws ecs update-service --cluster keirekipro-cluster --service keirekipro-backend-service --task-definition keirekipro-backend-task:<番号> --region ap-northeast-1 --query service.taskDefinition --output text --profile keirekipro-admin
   ```

3. Claude が、1の最初のコマンドで、選んだ番号が `COMPLETED` になるまで確かめる

戻したあと、Claude は、原因を直す PR を作る。直るまで次のリリースを出さないよう伝える。

## 通信の記録を探す

日時、IPアドレス、ファイルの名前、使ったロールのどれかを聞き、Claude が次を実行する。日時は日本時間で渡す。

```bash
bash .claude/scripts/ops/access-logs.sh 2026-12-14 10:30 203.0.113.10
```

出た行を読み、いつ、どこから、何をして、通ったか断ったかを文で伝える。記録にはユーザーの IPアドレスが入るので、公開の場所に書かない。

| 種類 | 主に読む項目 |
|---|---|
| WAF | `action`(`ALLOW` は通した、`BLOCK` は断った)、`terminatingRuleId`(断ったルール)、`uri` |
| CloudFront | `cs-method`、`cs-uri-stem`、`sc-status` |
| VPC の中の通信 | 左から4つ目(送り元)、5つ目(送り先)、6つ目と7つ目(ポート)、後ろから2つ目(`ACCEPT` は通した、`REJECT` は断った) |
| ファイルの読み書き | `eventName`(`GetObject` は読んだ、`PutObject` は書いた)、`userIdentity` の `arn`(使ったロール)、`requestParameters` の `key`(ファイル) |

記録は90日以内に消えるので、それより前の日時は探せない。

## データベースのバージョンを上げる

1. Claude が、今のバージョンと上げられるバージョンを調べる

   ```bash
   aws rds describe-db-instances --db-instance-identifier keirekipro-db --region ap-northeast-1 --query "DBInstances[0].[DBInstanceStatus,EngineVersion,PendingModifiedValues]" --output json
   aws rds describe-db-engine-versions --engine postgres --engine-version <今のバージョン> --include-all --region ap-northeast-1 --query "DBEngineVersions[*].ValidUpgradeTarget[*].{AutoUpgrade:AutoUpgrade,EngineVersion:EngineVersion}" --output table
   ```

   `AutoUpgrade` が `True` の行があれば、AWS が水曜の8:30から9:00の間に自動で上げる。急ぐ理由が無ければ、何もしない
2. 所有者に、平日の7:50から20:05の間に、同じ17系の中で上げる先を埋めた次の形のコマンドを頼む。**実行するとすぐに始まり、本番がおよそ10分止まる**ことを先に伝える

   ```powershell
   aws login && aws rds modify-db-instance --db-instance-identifier keirekipro-db --engine-version <上げる先のバージョン> --apply-immediately --region ap-northeast-1 --profile keirekipro-admin
   ```

3. Claude が、1の最初のコマンドで `available`、上げた先のバージョン、空の `{}` が出るまで確かめる

17系から18系のようなメジャーバージョンは、この手順で上げない。`terraform/` と開発環境のバージョンも変わるので、Issue を起票する。

## 管理者を増やす

管理者が1人でも画面を使えるなら、管理の画面の「管理者を追加」で増やし、「管理者一覧」で一般のユーザーに戻す。1人目と、管理者が画面を使えないときは、次のとおりにする。

1. 管理者にする人が、本番で登録を済ませ、設定の画面でパスキーを登録しているかを尋ねる。登録していない人は管理者にできない
2. 本番を操作できる開発者に、自分のターミナルで、リポジトリの最上位で次を実行するよう頼む。メールアドレスはスクリプトが尋ねるので、会話に書かないよう伝える

   ```powershell
   bash .claude/scripts/ops/admin-role.sh grant
   ```

3. 結果は画面に日本語で出る。管理者にした人は、すべての端末でログアウトされる。本人がパスキーでログインし直すと、管理の画面を開ける
4. うまくいかないときは、画面に出たタスクの番号だけを聞き、Claude が `aws logs filter-log-events --log-group-name /ecs/keirekipro-backend --log-stream-names ecs/keirekipro-backend/<番号>` と `aws ecs describe-tasks` で原因を調べる。「利用者が居ない」は、メールアドレスの綴りか大文字と小文字の違いである

## 管理者がパスキーをすべて失くした

管理者は、メールだけでは戻れない。パスキーを登録する前にパスワードを忘れた管理者も、同じ手順で戻す。

1. 戻すよう頼んできた人が本人であることを、電話か対面で確かめたかを尋ねる。**確かめられないうちは、先へ進まない。** メールを乗っ取った人が頼んでいることがあるためである
2. 本番を操作できる開発者に、次を実行するよう頼む。ロールと失くしたパスキーが外れる

   ```powershell
   bash .claude/scripts/ops/admin-role.sh revoke
   ```

3. 本人が、本番のログインの画面の「パスキーを使えなくなった方はこちら」から申し込み、届いたメールのリンクでパスキーを登録し、ログインできることを確かめる
4. 「管理者を増やす」の2から行い、もう一度管理者にする
