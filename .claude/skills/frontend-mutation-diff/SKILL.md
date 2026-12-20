---
description: frontend の PR ごとの変異テスト(検査「Frontend Mutation Diff」)が残した2種類の Issue を Claude が進める手順。ラベル mutation-survivors の Issue(生き残った変異にテストを足す作業)と、本文の1行目に <!-- frontend-mutation-trial-issue --> のある Issue(4週間試した結果を提案する作業)に着手するときに必ず使う。
---

# frontend-mutation-diff

frontend の PR ごとの変異テストは、PR で変えた行に重なる変異だけを測る。検査のワークフローは `.github/workflows/frontend-mutation-diff.yaml`、Issue を作るのは `.github/workflows/frontend-mutation-issue.yaml` と `.github/workflows/frontend-mutation-trial-issue.yaml` である。仕様は `.kiro/specs/frontend-pr-diff-mutation-check/` にある。

このスキルは、次の2種類の Issue の進め方を決める。着手の入口は、ほかの Issue と同じく `/start` である。

- テストを足す作業の Issue: ラベル `mutation-survivors` が付き、本文の1行目に `<!-- frontend-mutation-diff-issue: pr=<PR の番号> -->` がある
- 提案する作業の Issue: 本文の1行目に `<!-- frontend-mutation-trial-issue -->` がある

## テストを足す作業の Issue

### 1. 生き残った変異の一覧を読む

- 一覧は、Issue の本文の節「## 生き残った変異」と、「生き残った変異の一覧の続きです。」で始まる Issue のコメントにある。変異ごとに、見出し `### <番号>. frontend/<file>:<line>`、書き換えの種類、生き残り方、書き換える前のコード、書き換えたあとのコードがある
- Issue のスクリプトがコメントを書く途中で失敗し、Issue のコメントに一覧の続きが無いときは、Claude は、Issue の節「## 測った結果」の実行の URL から実行の番号を読み、その実行の成果物から `result.json` を取り出して一覧を読む。成果物の名前は `frontend-mutation-diff-result-<試行の回数>` で、試行の回数は `gh run view <実行の番号> --json attempt` で読む

  ```bash
  gh run download <実行の番号> -n frontend-mutation-diff-result-<試行の回数> -D <scratchpad のフォルダ>
  ```

- 節「## 生き残った変異」に、書かなかった変異の件数が書いてあるときは、Claude は、同じ成果物の `mutation.json` から、`status` が `Survived` か `NoCoverage` の変異を読み、一覧に無い変異を足す。変えた行に重ならない変異は `Ignored` になっているので、この2つの `status` の変異は、どれも測った変異である
- 行の番号と書き換える前のコードだけでは、書き換える場所が1つに決まらない変異がある。たとえば、同じ行に同じコードが2回あるときや、変異が複数の行にまたがるときである。そのような変異では、Claude は、成果物の `mutation.json` の、その変異の `location` を読んで場所を決める。`location` の `start` と `end` は、`line` が1から数える行の番号で、`column` が1から数える列の番号である。`end` の列は、変異の最後の文字の次の列を指す

### 2. main で行が変わった変異を分ける

- Claude は、Issue の変異ごとに、main の今のファイルの、Issue の行の近くに、書き換える前のコードがあるかを見る
- 無ければ、Claude は、その変異を「main で行が書き換えられたか消えた」に入れ、テストを足さない

### 3. 今のテストが気づいているかを確かめる

- 残った変異ごとに、Claude は、`.kiro/steering/tech.md` の「テストの完全性」のとおり、`git worktree add --detach` で作業フォルダの外に写しを作る。Claude は、写しのコードを、Issue の「書き換える前のコード」から「書き換えたあとのコード」に書き換え、今のテストを、写しの最上位で `bash .claude/scripts/parallel/run-check.sh frontend pnpm test` で全部流す。変異に気づくテストが、変異のあるファイルのテストのほかにあることもあるためである
- 今のテストが失敗すれば、Claude は、その変異を「今のテストが気づいている」に入れ、テストを足さない。Claude は、写しで今のテストが失敗したことを確かめたときだけ、変異をこの種類に入れる
- 作業フォルダのファイルは書き換えない。写しは、終わったら `git worktree remove --force <写し>` で消す

### 4. テストを足す

- 今のテストが通る変異について、Claude は、書き換えによってアプリの動きが変わるかを判断する
- 変わらないと判断した変異は、Claude は「アプリの動きが変わらない」に入れ、テストを足さない
- それ以外の変異には、Claude は、その変異に気づくテストを足す
- Claude は、足したテストがその変異に気づくことを確かめてから PR を出す。Claude は、3の写しと同じように、作業フォルダの外の写しのコードを変異と同じように書き換え、写しで足したテストだけを名前で選んで流し、失敗することを確かめる

### 5. 結果を書く

- テストを1つ以上足したときは、Claude は PR を出す。PR の本文には `Closes #<Issue の番号>` を書く
- テストを足さなかった変異があれば、Claude は、PR の本文に節「## テストを足さなかった変異」を置き、変異ごとに1行を次の形で書く

  ```text
  - frontend/<file>:<line> <mutator>: <種類>。理由: <理由>
  ```

  - `<mutator>` は、Issue の「書き換えの種類」である
  - `<種類>` は、「アプリの動きが変わらない」「今のテストが気づいている」「main で行が書き換えられたか消えた」のどれかの言い回しを、そのまま使う
  - `<理由>` には、そう判断した理由を書く。「今のテストが気づいている」では、失敗したテストの名前を書く。「main で行が書き換えられたか消えた」では、main の今の行のようすを書く
- 足すテストが1つも無いときは、Claude は PR を出さない。Claude は、PR の本文に書くはずだった節「## テストを足さなかった変異」の行を、Issue のコメントに書き、Issue を閉じる

## 提案する作業の Issue

### 1. 4週間が過ぎたかを見る

- Issue の本文に、「検査が main に入った日」と「4週間後の日」がある
- 今日の日(日本の時刻。`TZ=Asia/Tokyo date +%F`)が4週間後の日より前なら、Claude は、提案せず、4週間後の日を会話に示して作業を終える。Issue には書かない

### 2. マージのあとの確認の残りを確かめる

- Claude は、Issue の節「## マージのあとに確かめること」の項目のうち、Issue のコメントに結果が書かれていない項目を確かめる
- 項目3は、マージのあとの frontend の PR で、検査の実行が終わったときに、Issue のワークフローが `workflow_run` で動き、成功で終わることである。Claude は、次のコマンドで読んだ実行が1つ以上あり、最も新しい実行が成功で終わっていることで確かめる

  ```bash
  gh run list --workflow frontend-mutation-issue.yaml --event workflow_run --json databaseId,conclusion,url,createdAt
  ```

- Claude は、結果と実行の URL を、Issue のコメントに書く
- 確かめられなかった項目があれば、Claude は、提案の前に、その項目と理由を会話で所有者に示す
- Issue のワークフロー(`frontend-mutation-issue.yaml`)の、失敗で終わった実行が期間の中にあれば、Claude は、提案の前に、その実行を Actions の画面から動かし直すよう所有者に頼む。Issue が作られていない PR の生き残った変異が、数から漏れないようにするためである

### 3. 4週間の数を求める

期間は、検査が main に入った日から4週間後の日までである。Claude は、次の数を求める。

- 検査が動いた回数: 次のコマンドで読んだ実行のうち、`conclusion` が `success` か `failure` の実行の数。新しい push で取り消された実行(`cancelled`)は、数に入れず、別に数を示す

  ```bash
  gh run list --workflow frontend-mutation-diff.yaml --event pull_request --created <始めの日>..<終わりの日> --limit 1000 --json databaseId,conclusion
  ```

- 検査1回にかかった時間の、いちばん長いものと中央値: 上の実行ごとに、`gh api repos/{owner}/{repo}/actions/runs/<実行の番号>/jobs` のジョブ `frontend-mutation-diff` の `started_at` から `completed_at` までの時間を求める。全部の実行についてと、成果物の `result.json` の `status` が `no-lines` の実行を除いたものについての、両方を示す
- 測り終えられなかった回数: `conclusion` が `failure` の実行の数
- 生き残った変異の数: 期間の中にマージされた PR ごとに、PR の最後のコミットを測った最新の実行の成果物の `result.json` の `counts.survived` を足した数
- 今のテストが気づいているのに生き残ったと記録された数: ラベル `mutation-survivors` の Issue を閉じた PR の本文と、PR を出さずに閉じた Issue のコメントの、節「## テストを足さなかった変異」の「今のテストが気づいている」の行の数
- 閉じていない Issue に載った生き残った変異の数: ラベル `mutation-survivors` の開いた Issue の本文とコメントの、変異の見出し(`### <番号>. frontend/<file>:<line>`)の数

### 4. 提案する

- Claude は、求めた数と、生き残った変異の割合の下限の案と、この検査を必須の検査にするかどうかの案を、それぞれの理由を添えて、Issue のコメントに書き、会話で所有者に示す
- 生き残った変異の割合の下限と、必須の検査の一覧(`.github/audit/required-checks.json` と ruleset)は、このスキルの中では変えない。所有者が提案を受け入れるまで、検査は、生き残った変異があっても測り終えたら成功で終わり、必須の検査に入らない
