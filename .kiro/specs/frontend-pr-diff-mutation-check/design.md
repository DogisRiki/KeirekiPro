# 設計

## 概要

この設計は、frontend のコードを変えた PR ごとに、変えた行に重なる変異だけを Stryker で測る検査を、新しいワークフロー「Frontend Mutation Diff」として足す。検査は、変えたファイルだけを Stryker の変異の対象にし、変えた行に重ならない構文木のノードを、Stryker の Ignorer のプラグインで測る対象から外す。構文木のノードとは、Stryker が使う Babel がコードを読んで作る木の、式や文のような1つ1つの要素である。Ignorer のプラグインは、Stryker がノードごとに呼び、そのノードの変異を測らずに `Ignored` にするかを決める部品である。検査は、測った数と生き残った変異の一覧を、ジョブの要約(`$GITHUB_STEP_SUMMARY`)に書く。開発者と Claude は、PR の検査の画面から、その要約を読む。

生き残った変異のある PR が main に入ったときは、別のワークフロー「Frontend Mutation Issue」が、PR の最後のコミットを測った最新の実行の成果物を読み、テストを足す作業の Issue を1つ作る。このワークフローは、main への push と、検査の実行の終わり(`workflow_run`)の両方で動く。

試す期間の4週間が過ぎたあとの提案のために、3つ目のワークフロー「Frontend Mutation Trial Issue」が、検査が main に入ったときに、提案する作業の Issue を作る。提案する作業の Issue とは、Claude が、生き残った変異の割合の下限と、この検査を必須の検査にするかどうかの案を所有者に提案する作業の Issue である。Claude は、テストを足す作業の Issue と、提案する作業の Issue を、新しいスキル `frontend-mutation-diff` の手順で進める。週に1回の全体の測定(Mutation Report)と、必須の検査の一覧は変えない。

## 作るものと作らないもの

### 作るもの

- PR ごとの検査のワークフロー `frontend-mutation-diff.yaml` と、変えた行を求め、Stryker の設定を作り、結果を数えるスクリプト
- 変えた行に重ならないノードを外す Stryker の Ignorer のプラグイン `kp-changed-lines`
- 検査の結果のファイル(`result.json`)の形と、成果物の名前
- テストを足す作業の Issue を作るワークフローとスクリプト。Issue の題名と本文の形と、Issue を1つの PR に1つだけにするために本文の1行目に書く HTML のコメント
- 提案する作業の Issue を作るワークフロー
- ラベル `mutation-survivors`
- Claude がテストを足す作業の Issue と、提案する作業の Issue を進める手順を書いたスキル `frontend-mutation-diff`

### 作らないもの

- 週に1回の全体の測定(`mutation-report.yaml`)と、台帳の Issue への記録。この設計は、どちらも変えない
- frontend の Stryker の設定ファイル `frontend/stryker.config.json`。この検査は、このファイルを読んで別の設定を作るだけで、書き換えない
- 生き残った変異の割合の下限と、必須の検査の一覧(`.github/audit/required-checks.json`)への登録。どちらも、試す期間のあとで所有者が提案を受け入れたときに、別の変更で行う
- 開発者の PC で変異テストを動かす仕組み(frontend のコンテナに `ps` を入れることなど)
- backend の PR ごとの変異テスト
- 検査とその Issue のワークフローを、Claude Auto Fix(`claude-auto-fix.yaml`)の対象に入れること。Claude Auto Fix は名前で決めたワークフローの一覧だけを見るので、新しいワークフローは対象に入らない
- Issue を作ったあとに、同じコミットの検査を動かし直したときの Issue の書き換え。Issue を作ったあとの実行は、Issue を変えない

## 使う既存の仕組み

- 共通の手順 `.github/actions/frontend-setup`。この手順は、pnpm と、署名を確かめた Node.js 26.15.1 を入れ、`pnpm install --frozen-lockfile` で依存を入れる。ワークフローは、この手順を `uses: $/.github/actions/frontend-setup` の形で呼ぶ
- frontend の devDependencies にある `@stryker-mutator/core` と `@stryker-mutator/vitest-runner`(10.1.1)
- `frontend/stryker.config.json` の設定。検査のスクリプトの `config` は、このファイルの値を写し、変異の対象とプラグインと報告の形だけを差し替えて、検査の設定を作る
- actions/checkout(v7.0.1、`3d3c42e5aac5ba805825da76410c181273ba90b1`)と actions/upload-artifact(v7.0.2、`cf430e030ddbb5b0abf93d22962f4752f3646cd9`)。今のワークフローと同じコミットで固定する
- `gh` の CLI と、ワークフローの `github.token`。Issue と成果物の操作に使う。秘密の値は使わない
- ラベルの同期(`sync-labels.yaml`)。`.github/labels.json` に足したラベルを、main に入ったときに GitHub に作る
- lockfile の作り直し(Relock Actions)。新しいワークフローの `uses:` を、PR に push したときに `actions.lock` に記録する
- `.kiro/steering/tech.md` の「テストの完全性」の、作業フォルダの外の写しでコードを壊して確かめる方法。スキルは、この方法を名前で指す

依存の向き: 検査のワークフローは、Issue のワークフローを知らない。Issue のワークフローは、検査のワークフローの名前(`Frontend Mutation Diff`)と、ファイルの名前(`frontend-mutation-diff.yaml`)と、成果物の名前と `result.json` の形だけに頼る。

## 設計を見直すきっかけ

- Stryker か Babel の版を上げたとき。Ignorer は、公開の取り決めでない `path.hub.file.opts.filename` からファイルの名前を取る。そのため、版を上げる変更では、Ignorer のテストと、検査を最初から最後まで通して動かす確認をやり直す
- `frontend/stryker.config.json` の `mutate` を変えたとき。変えた行を求めるスクリプトの除外の一覧を合わせる。食い違いは、スクリプトのテストが見つける
- `result.json` の形か、成果物の名前を変えたとき。Issue のスクリプトと、スキルの数の求め方を合わせる
- 検査のワークフローの名前かファイルの名前を変えたとき。Issue のワークフローの `workflow_run` の名前と、Issue のスクリプトの実行の探し方と、試す期間の日の求め方を合わせる
- リポジトリのマージの方式を squash のマージから変えたとき。push のイベントから PR を引く方法を確かめ直す
- 所有者が提案を受け入れ、下限を足すか、必須の検査にするとき。この設計の、測り終えたら成功で終わる作りを変える

## プロジェクトの決まりを守っているか

- 新しいライブラリの追加: 足さない。検査は、frontend に入っている Stryker 10.1.1 と、ランナーの bash・jq・git・gh・GNU coreutils だけを使う
- 品質チェックの設定: この変更は、次の6つの点で品質チェックの設定に関わる
  - Claude は、`.github/` の下にワークフロー3つとスクリプトとテストを足し、`.github/labels.json` と `.github/scripts/run-script-tests.sh` を変え、`.claude/skills/` の下にスキルを足す。どれもゲート設定ファイルなので、Claude は、この変更を承認された spec のタスクとして作る。この変更は、CODEOWNERS と escape-hatch により、所有者が承認するまでマージされない
  - `.github/labels.json` は会話の設定とフックが読むファイルなので、Claude は、gate-work のスキルに従い、外の作業フォルダで書き換える
  - この変更は、`frontend/stryker.config.json` と必須の検査の一覧を変えない
  - ワークフローを足すので、Relock Actions が `actions.lock` を作り直す
  - Claude は、PR の前に zizmor を手元で流す
  - 実装の差分は200行を超える見込みなので、Claude は、PR の本文に `Spec: .kiro/specs/frontend-pr-diff-mutation-check` を書く
- 使う外部の機能がこのリポジトリで使えるか: リポジトリは個人の利用者(`owner.type` が User)の公開のリポジトリで、Issue を使える(`has_issues` が true)。`workflow_run` のイベント、ジョブの要約、成果物、`github.token` での Issue の作成は、この条件で使える。公開のリポジトリでは、成果物を最長90日保持できる
- 関係のない項目: この設計は、backend のコードを置く層、frontend の機能ごとの境界、frontend の状態の持ち方、データベースの表の形のどれにも触れない

## 全体の構成

```mermaid
flowchart LR
    PR[PR の push] --> Diff[Frontend Mutation Diff]
    Diff --> Lines[変えた行を求める]
    Lines --> Stryker[Stryker と Ignorer]
    Stryker --> Report[数えて要約と result.json を作る]
    Report --> Summary[ジョブの要約]
    Report --> Artifact[成果物]
    Merge[main への push] --> IssueWf[Frontend Mutation Issue]
    Diff -- 実行の終わり --> IssueWf
    Artifact --> IssueWf
    IssueWf --> SurvivorIssue[テストを足す作業の Issue]
    WfMerge[検査のワークフローが main に入る] --> TrialWf[Frontend Mutation Trial Issue]
    TrialWf --> TrialIssue[提案する作業の Issue]
    SurvivorIssue --> Skill[スキル frontend-mutation-diff]
    TrialIssue --> Skill
```

この設計は、検査と Issue の作成を別のワークフローに分ける。検査のワークフローは PR のコードを動かすので、この設計は、検査のワークフローの権限を `contents: read` だけにする。Issue を作るには `issues: write` が要るので、この設計は、Issue を作る処理を、PR のコードを取り出さない別のワークフローに置く。fork の PR の検査にも書き込みの権限が渡らない。

検査は、変えた行の絞り込みを、Stryker の `mutate` の範囲の指定ではなく、Ignorer のプラグインで行う。範囲の指定を使うと、Stryker は、範囲に丸ごと入るノードしか変異させず、変えた行を一部に含む複数行の式を測れないためである。Ignorer は、ノードの行の範囲が変えた行の範囲と1行でも重なれば、そのノードを外さない。そのため、式か文かによらず、変えた行を含む範囲を書き換える変異は、すべて測られる。Claude は、比べた案を research.md の「Architecture Pattern Evaluation」の節に書いた。

`config` のサブコマンドは、変えたファイルだけを `mutate` に入れる。そのため、Stryker は、変えたファイルだけを書き換える。Stryker は、変異を測る前に、書き換えていないコードでテストを1回流す。この設計は、これを初めの試しの実行と呼ぶ。vitest-runner の既定(`vitest.related: true`)により、Stryker は、初めの試しの実行でも、変えたファイルに関わるテストだけを流す。

**使う技術**:
- 実行環境: GitHub Actions の `ubuntu-latest`。検査は CI だけで動く
- 変異テスト: StrykerJS 10.1.1(`@stryker-mutator/core`、`@stryker-mutator/vitest-runner`)と Vitest。Node.js 26.15.1 と pnpm は frontend-setup が入れる
- プラグイン: ECMAScript のモジュール(`.mjs`)。Stryker のパッケージを import せず、Node.js の組み込みの `node:fs` と `node:path` だけを使う
- スクリプト: bash、jq、git、GNU coreutils の `timeout` と `date`、gh

## ファイルの構成

Claude が新しく作るファイル:

- `.github/workflows/frontend-mutation-diff.yaml`: PR ごとの検査のワークフロー
- `.github/workflows/frontend-mutation-issue.yaml`: テストを足す作業の Issue を作るワークフロー
- `.github/workflows/frontend-mutation-trial-issue.yaml`: 提案する作業の Issue を作るワークフロー
- `.github/scripts/frontend-mutation-diff.sh`: 検査のスクリプト。変えた行を求める `lines`、Stryker の設定を作る `config`、結果を数える `report` の3つのサブコマンドを持つ
- `.github/scripts/stryker-changed-lines-ignorer.mjs`: Ignorer のプラグイン `kp-changed-lines`
- `.github/scripts/lib-frontend-mutation-diff.sh`: 検査のスクリプトと Issue のスクリプトが読み込む関数。生き残った変異の一覧の Markdown を作る関数と、`result.json` を確かめる関数を持つ
- `.github/scripts/frontend-mutation-issue.sh`: Issue のスクリプト。`resolve-push` `resolve-run` `survivors` `trial` の4つのサブコマンドを持つ
- `.github/scripts/tests/test-frontend-mutation-diff.sh`: 検査のスクリプトと、読み込む関数のテスト
- `.github/scripts/tests/test-stryker-changed-lines-ignorer.sh`: Ignorer のテスト。node でプラグインを読み込み、偽のノードを渡す
- `.github/scripts/tests/test-frontend-mutation-issue.sh`: Issue のスクリプトのテスト。`gh` を偽物に差し替える
- `.claude/skills/frontend-mutation-diff/SKILL.md`: Claude がテストを足す作業の Issue と、提案する作業の Issue を進める手順

Claude が変えるファイル:

- `.github/labels.json`: ラベル `mutation-survivors` を足す
- `.github/scripts/run-script-tests.sh`: 配列 `ALWAYS` に、新しい3つのテストを足す。3つのスクリプトは PR を作ったあとかマージのあとに動くためである。加えて、`lines` のテストは、`.github/` を変えない PR でも、`frontend/stryker.config.json` の変更で結果が変わる
- `.github/workflows/actions.lock`: Relock Actions が PR に足すコミットで変わる。Claude は手で書き換えない
- `frontend/CLAUDE.md`: 62-63行の変異テストの箇条に、frontend のコードを変えた PR では検査「Frontend Mutation Diff」の要約で変えた行の結果を読めることを1文足す
- `.kiro/steering/tech.md`: 67行のミューテーションの行に、frontend も PR で変えた行の変異テストを CI で流すことを足す

## 処理の流れ

```mermaid
sequenceDiagram
    participant PR as PR の push
    participant Diff as Frontend Mutation Diff
    participant Main as main への push
    participant Iss as Frontend Mutation Issue
    participant GH as GitHub の API
    PR->>Diff: pull_request
    Diff->>Diff: 測って成果物を残す
    Diff-->>Iss: workflow_run completed
    Iss->>GH: 成果物の PR の番号と最後のコミットを確かめる
    Main->>Iss: push のマージのコミット
    Iss->>GH: マージのコミットから PR を引く
    Iss->>GH: PR がマージ済みかと Issue の HTML のコメントを見る
    Iss->>GH: 最後のコミットの最新の実行と成果物を読む
    Iss->>GH: 生き残った変異があれば Issue を作る
```

Issue のワークフローは、2つのイベントのどちらでも、同じ `survivors` の判定を通る。PR がマージ済みで、PR の最後のコミットを測った最新の実行が成功で終わっているときだけ、Issue を作る。検査がマージより先に終われば main への push で、マージより後に終われば `workflow_run` で、この条件がそろう。先に起きたイベントの回は、条件がそろわないので何もせずに終わる。

## 部品

### frontend-mutation-diff.yaml(PR ごとの検査のワークフロー)

対応する要件: 1.1, 1.4, 1.5, 1.6, 2.1, 2.3, 2.4, 2.5, 5.4

**役割**: このワークフロー(name は `Frontend Mutation Diff`、ジョブは `frontend-mutation-diff`)は、PR のマージのコミットで、検査のスクリプトと Stryker を順に呼び、要約と成果物を残す。変えた行の求め方と、数え方と、合否の判断はスクリプトが持ち、ワークフローは持たない。

**権限**: ワークフローとジョブの権限は `contents: read` だけにする。checkout は `persist-credentials: false` にする。秘密の値は使わない。

**いつ動くか**:
- 起動するイベント: main に向けた `pull_request` の `opened` `synchronize` `reopened`。`paths` は `frontend/**` だけにする
- 同時実行: `frontend-mutation-diff-pr-<PR の番号>` の組で、新しい push が来たら前の実行を取り消す(`cancel-in-progress: true`)
- ジョブの上限: `timeout-minutes: 120`

**手順**:
1. checkout: PR のマージのコミット(`pull_request` の既定)を `fetch-depth: 2` で取り出す。`HEAD^1` は、base のブランチの先頭のコミットになる
2. 変えた行を求める: `bash .github/scripts/frontend-mutation-diff.sh lines HEAD^1 HEAD "$RUNNER_TEMP/fmd/changed-lines.json"` を呼び、変えた行のあるファイルの数をステップの出力 `files` に書く
3. `files` が0でないときだけ、frontend-setup を呼ぶ
4. `files` が0でないときだけ、`bash .github/scripts/frontend-mutation-diff.sh config frontend/stryker.config.json "$RUNNER_TEMP/fmd/changed-lines.json" "$GITHUB_WORKSPACE/.github/scripts/stryker-changed-lines-ignorer.mjs" "$RUNNER_TEMP/fmd/stryker.config.json"` で設定を作る
5. `files` が0でないときだけ、`frontend/` で `timeout 105m pnpm exec stryker run "$RUNNER_TEMP/fmd/stryker.config.json"` を動かす。環境変数 `KP_CHANGED_LINES_FILE` に変えた行のファイルの絶対パスを渡す。このステップは Stryker の終了コードを出力 `exit` に書き、自分は成功で終える
6. `if: ${{ !cancelled() }}` で、`bash .github/scripts/frontend-mutation-diff.sh report` を呼ぶ。変えた行を求めるステップと、frontend-setup のステップと、設定を作るステップと、Stryker を動かすステップの結果(`steps.<id>.outcome` と `exit`)、PR の番号(`github.event.pull_request.number`)、PR の最後のコミット(`github.event.pull_request.head.sha`)、測ったコミット(`github.sha`)を環境変数で渡す。式は `run:` に直に書かない。スクリプトが書いた `summary.md` を `$GITHUB_STEP_SUMMARY` に足し、`result.json` の `status` を出力に書く
7. `if: ${{ !cancelled() }}` で、`$RUNNER_TEMP/fmd/out/` を成果物 `frontend-mutation-diff-result-<github.run_attempt>` として残す。保持は90日にする
8. `report` を呼んだ手順の出力の `status` が `failed` か空のときは、ジョブを失敗で終える

**失敗したとき**: 検査は、次の4つのときに失敗で終わる。Stryker がエラーで止まったとき、Stryker が105分の上限に達したとき、frontend の準備が失敗したとき、結果を確かめられなかったときである。このとき、`report` を呼ぶ手順が理由を要約に書き、`status` を見る最後の手順がジョブを失敗にする。新しい push で取り消された実行は、`cancelled` で終わり、要約と成果物を残さない。`always()` は取り消された実行でも手順を動かすので、`report` を呼ぶ手順6と、成果物を残す手順7は `!cancelled()` で動かす。Stryker が105分で先に止まり、そのあとの手順は数分で終わるので、この設計は、ジョブが上限の120分に達することを見込まない。再試行はしない。所有者か Claude は、失敗した実行を Actions の画面から動かし直せる。

### frontend-mutation-diff.sh(変えた行、設定、結果を扱うスクリプト)

対応する要件: 1.1, 1.2, 1.3, 1.4, 2.1, 2.2, 2.3, 2.4

**役割**: このスクリプトは、検査のワークフローから3つのサブコマンドで呼ばれる。GitHub の API は呼ばず、渡されたファイルだけを読み書きする。生き残った変異の一覧の Markdown は、`lib-frontend-mutation-diff.sh` の関数で作る。

**呼び出し方**:
- `lines <base> <head> <out>`: このサブコマンドは、変えた行の範囲を、次の5つの決まりで求める。hunk とは、git diff が出す、変えた箇所ごとのまとまりである
  - 求め方: `git -c core.quotePath=false diff --no-color --no-ext-diff -M -U0 <base> <head> -- frontend/src` の hunk の見出し `@@ -a,b +c,d @@` から、`d` が1以上の hunk の新しい側の行 `c` から `c+d-1` を、変えた行の範囲として集める。`,d` が無いときは `d` を1とする
  - 集めない行: `d` が0の hunk(消しただけの行)は集めない。`-M` を付けるので、名前だけを変えたファイルの行は変えた行に入らず、名前を変えて中身も変えたファイルは、中身を変えた行だけが入る
  - 対象のファイル: `frontend/src/` の下の `.ts` と `.tsx` のファイル。`frontend/stryker.config.json` の `mutate` の除外と同じく、`.test.ts` `.test.tsx` と、`__tests__/` と `src/test/` と `src/lib/api/generated/` の下のファイルを除く。除外の一覧は、`stryker.config.json` の `mutate` の文字列をそのまま並べた配列と、それぞれに当たる正規表現の組としてスクリプトに持つ
  - 失敗: git が引用符で囲んだパス(引用符、バックスラッシュ、制御文字を含む名前)が出たときは、終了コード1で終わる
  - 出力: `{"src/a.ts":[[3,5],[10,10]]}` の形の JSON。キーは `frontend/` からの相対のパスで、範囲は昇順に並べ、隣り合う範囲と重なる範囲をまとめる。変えた行が無ければ `{}` を書く
- `config <base-config> <changed-lines> <ignorer> <out>`: `<base-config>` を jq で読み、次の4つを差し替えた設定を `<out>` に書く。`mutate` は変えた行のファイルの一覧に、元の `mutate` の `!` で始まる文字列を足したもの。`plugins` は元の一覧に `<ignorer>` の絶対パスを足したもの。`ignorers` は `["kp-changed-lines"]`。`reporters` は `["clear-text", "json"]`。ほかの値(`testRunner` `coverageAnalysis` `ignoreStatic` `tsconfigFile` `thresholds` `tempDirName` `cleanTempDir`)は元のまま写す。`incremental` は書かない
- `report`: 環境変数 `FMD_LINES` `FMD_MUTATION` `FMD_OUT` `FMD_PR` `FMD_HEAD_SHA` `FMD_MEASURED_SHA` `FMD_LINES_OUTCOME` `FMD_SETUP_OUTCOME` `FMD_CONFIG_OUTCOME` `FMD_STRYKER_EXIT` を読み、`$FMD_OUT/result.json` と `$FMD_OUT/summary.md` を書き、`mutation.json` があれば `$FMD_OUT/` に写す。`report` は、`status` を、次の10の判断を上から順に当てはめて決め、最初に当たった判断の値にする
  1. 変えた行を求めるステップが失敗していれば `failed`
  2. 変えた行が無ければ `no-lines`
  3. 準備か設定のステップが失敗していれば `failed`
  4. Stryker の終了コードが124なら、理由を「時間の上限(105分)に達した」にして `failed`
  5. Stryker の終了コードが0でなければ、理由を「Stryker がエラーで止まった(終了コード N)」にして `failed`
  6. `mutation.json` が無いか読めなければ `failed`
  7. `Pending` の変異があれば `failed`
  8. `Ignored` でない変異の行の範囲が、そのファイルの変えた行の範囲に重ならなければ、絞り込みの誤りとして `failed`
  9. 変えた行の一覧に無いファイルが `mutation.json` にあれば `failed`
  10. どれにも当たらなければ `measured`。`measured` のときに生き残った変異があっても、`status` は `measured` のままにする

**状態の持ち方**: 状態は持たない。同じ入力からは同じ出力を書く。

**失敗したとき**: `report` は、判断の結果が `failed` でも、2つのファイルを書けたら終了コード0で終わる。合否は、検査のワークフローの最後の手順が、`status` を見て決める。引数の誤りでは終了コード2で終わる。

### stryker-changed-lines-ignorer.mjs(変えた行に重ならないノードを外す Ignorer)

対応する要件: 1.1, 1.3

**役割**: このモジュールは、`strykerPlugins = [{ kind: 'Ignore', name: 'kp-changed-lines', value: { shouldIgnore } }]` を書き出す。`shouldIgnore(path)` は、ノードの行の範囲(`path.node.loc.start.line` から `path.node.loc.end.line`)が、そのファイルの変えた行の範囲と1行も重ならないときに、理由の文字列 `kp-changed-lines: 変えた行に重ならない` を返す。重なるときは undefined を返す。外したノードの子孫のノードは Stryker が外すので、このモジュールは子孫をたどらない。位置を持たないノード(`loc` が無いノード)は外さない。

**使う部品**: このモジュールは、変えた行の JSON(環境変数 `KP_CHANGED_LINES_FILE` の絶対パス)を、最初の呼び出しのときに `node:fs` で1回だけ読む。ファイルの名前は `path.hub.file.opts.filename` から取り、`process.cwd()`(Stryker を動かす `frontend/`)からの相対パスに直して、変えた行の JSON のキーと比べる。

**失敗したとき**: 環境変数が無いとき、JSON を読めないとき、ファイルの名前を取れないとき、ファイルが変えた行の JSON に無いときは、例外を投げる。Stryker は例外で止まり、検査は「Stryker がエラーで止まった」で失敗する。全部の行を測ったり、何も測らなかったりする誤りを、成功として残さないためである。

### lib-frontend-mutation-diff.sh(一覧を書く関数と、結果を確かめる関数)

対応する要件: 2.2, 3.1

**役割**: このファイルは、検査のスクリプトと Issue のスクリプトの両方が読み込む関数を持つ。要約と Issue に同じ形の一覧を書くために、一覧を作る処理をここだけに置く。このファイルの関数は、`status` を決めず、Issue を作らない。`status` は検査のスクリプトの `report` が決め、Issue は Issue のスクリプトの `survivors` が作る。

**呼び出し方**:
- `fmd_survivor_markdown <result.json>`: 生き残った変異ごとに、見出し `### <番号>. frontend/<file>:<line>`、書き換えの種類(`mutator`)、生き残り方(`Survived` は「テストがすべて通った」、`NoCoverage` は「この行を通るテストが無い」)、書き換える前のコード、書き換えたあとのコードを書く。コードはフェンスで囲む。フェンスとは、Markdown でコードブロックの前後に置く、バッククォートを並べた行である。フェンスのバッククォートの数は、中身に続けて現れるバッククォートの最も長い数より1つ多くし、3つ以上にする
- `fmd_validate_result <result.json> <pr> <head_sha>`: `result.json` が下のデータの形に合うかを確かめ、合わなければ理由を標準エラーに書いて1で終わる

### frontend-mutation-issue.yaml(テストを足す作業の Issue を作るワークフロー)

対応する要件: 3.1, 3.2, 3.3, 3.4, 3.5

**役割**: このワークフロー(name は `Frontend Mutation Issue`)は、イベントから PR の番号を求め、PR ごとに Issue のスクリプトの `survivors` を1回呼ぶ。Issue を作るかどうかはスクリプトが判断し、ワークフローは判断しない。PR のコードは取り出さず、既定のブランチの `.github/scripts/` だけを動かす。

**いつ動くか**:
- `push`: `branches: [main]`、`paths: frontend/**`
- `workflow_run`: `workflows: [Frontend Mutation Diff]`、`types: [completed]`。zizmor の dangerous-triggers に、`# zizmor: ignore[dangerous-triggers] 既定のブランチのスクリプトだけを動かし、PR のコードを取り出さない。成果物は欄の形を確かめてから使う` の注釈を付ける
- ジョブ `resolve`: push のときは `frontend-mutation-issue.sh resolve-push <github.sha>`、`workflow_run` のときは `github.event.workflow_run.event` が `pull_request` の実行だけで `frontend-mutation-issue.sh resolve-run <github.event.workflow_run.id>` を呼び、出力 `pr` に PR の番号を書く。値は環境変数で渡す
- ジョブ `file`: `needs: resolve`、`if: needs.resolve.outputs.pr != ''`。同時実行は `frontend-mutation-issue-pr-<PR の番号>` の組で、前の実行を取り消さずに待つ(`cancel-in-progress: false`)。スクリプトのテスト `test-frontend-mutation-issue.sh` を流し、通ったら `frontend-mutation-issue.sh survivors <PR の番号>` を呼ぶ
- どちらのジョブも `timeout-minutes: 15`

**権限**: `resolve` は `contents: read` `actions: read` `pull-requests: read`。`file` は、それに `issues: write` を足す。どちらも既定のブランチを `persist-credentials: false` で checkout し、`GH_TOKEN` に `github.token` を渡す。

**失敗したとき**: スクリプトが失敗したら、ジョブは失敗で終わり、Actions の画面に残る。自動の再試行はしない。スクリプトは何度動いても Issue を1つしか作らないので、Actions の画面から動かし直せる。

### frontend-mutation-issue.sh(Issue のスクリプト)

対応する要件: 3.1, 3.2, 3.3, 3.4, 3.5, 5.1

**役割**: このスクリプトは、PR の番号を求めることと、テストを足す作業の Issue と、提案する作業の Issue を作ることを受け持つ。測ることと数えることはせず、成果物の `result.json` を使う。

**呼び出し方**:
- `resolve-push <sha>`: `gh api repos/{repo}/commits/<sha>/pulls` から、`merged_at` があり `merge_commit_sha` が `<sha>` と同じ PR の番号を標準出力に書く。無ければ何も書かずに0で終わる
- `resolve-run <run_id>`: 実行を読み、ワークフローのパスが `.github/workflows/frontend-mutation-diff.yaml` で、`event` が `pull_request` で、`conclusion` が `success` のときだけ続ける。その実行の `run_attempt` の成果物 `frontend-mutation-diff-result-<run_attempt>` を `gh run download` で取り出し、`result.json` の `pr` を読む。`gh api repos/{repo}/pulls/<pr>` の `head.sha` が実行の `head_sha` と同じときだけ、番号を書く。同じでなければ何も書かない
- `survivors <pr>`: 次の順に進め、どこかで条件に合わなければ、理由を標準出力に書いて0で終わる
  1. PR を読み、`merged_at` が無ければ終える
  2. `gh api "repos/{repo}/issues?labels=mutation-survivors&state=all" --paginate` で読んだ Issue のうち、`user.login` が `github-actions[bot]` の Issue の本文に、HTML のコメント `<!-- frontend-mutation-diff-issue: pr=<pr> -->` があれば終える。ラベルがまだ GitHub に無いときは、この API は失敗せずに空の一覧を返す。Claude は、2026-12-20 にこのリポジトリで、無いラベルの名前でこの API を呼んで、このことを確かめた
  3. `gh api repos/{repo}/actions/workflows/frontend-mutation-diff.yaml/runs?head_sha=<PR の head.sha>&event=pull_request` から、`run_started_at` が最も新しい実行を選ぶ。無ければ終える。`status` が `completed` でなければ終える。この PR について Issue を作るかどうかは、検査の実行が終わったときに Issue のワークフローが `workflow_run` で動かす `survivors` が、もう一度判定する。`conclusion` が `success` でなければ終える
  4. 選んだ実行の `run_attempt` の成果物を取り出し、`fmd_validate_result` で確かめる。加えて、生き残った変異のファイルが、`gh api repos/{repo}/pulls/<pr>/files` の一覧に入るかを確かめる。どちらかの確認に通らなければ、理由を書いて1で終わる
  5. `status` が `no-lines` か、生き残った変異が0なら終える
  6. 題名「変異テストで生き残った変異にテストを足す: PR #<pr>」、ラベル `mutation-survivors` で Issue を作る。本文が65536文字を超えるときは、変異ごとの区切りで分け、残りを Issue のコメントに順に書く
- `trial`: `github-actions[bot]` が作った Issue の本文に HTML のコメント `<!-- frontend-mutation-trial-issue -->` があれば終える。`trial` は、閉じた Issue も探す。無ければ、`gh api "repos/{repo}/commits?path=.github/workflows/frontend-mutation-diff.yaml&sha=main" --paginate` の最も古いコミットの日時を、日本の時刻(`TZ=Asia/Tokyo`)の日にし、その28日後の日を GNU の `date -d` で求める。題名「frontend の PR ごとの変異テストを4週間試した結果を提案する」、ラベル `kind/enhancement` と `area/dev-platform` で Issue を作る

**状態の持ち方**: このスクリプトは、状態を、GitHub の Issue の本文に書いた HTML のコメントだけに持つ。このスクリプトがその HTML のコメントを読むのは、`github-actions[bot]` が作った Issue に限る。ほかの利用者が同じ文字列を書いても、Issue を作ることを止められないようにするためである。

**失敗したとき**: `gh` の呼び出しは1回ごとに60秒で打ち切る。API の呼び出しが失敗したときと、成果物が確認に通らないときは、スクリプトは1で終わる。Issue を作ったあとにコメントが失敗したときも、スクリプトは1で終わる。Issue の本文には HTML のコメント `<!-- frontend-mutation-diff-issue: pr=<pr> -->` があるので、スクリプトを動かし直しても、Issue は増えない。ただし、スクリプトは、書けなかったコメントを自動では書き直さない。そのため、Claude は、Issue に着手したときに、スキルの手順で、成果物の `result.json` から生き残った変異の一覧を読み直す。

### frontend-mutation-trial-issue.yaml(提案する作業の Issue を作るワークフロー)

対応する要件: 5.1

**役割**: このワークフロー(name は `Frontend Mutation Trial Issue`)は、スクリプトのテストを流してから、`frontend-mutation-issue.sh trial` を1回呼ぶ。Issue を作るかどうかと4週間後の日はスクリプトが決め、ワークフローは決めない。

**いつ動くか**: main への `push` のうち、`paths` が `.github/workflows/frontend-mutation-diff.yaml` のものと、手での起動(`workflow_dispatch`)。同時実行は `frontend-mutation-trial-issue` の組で、前の実行を取り消さずに待つ。ジョブの上限は10分にする。

**権限**: `contents: read` と `issues: write`。既定のブランチを `persist-credentials: false` で checkout する。

### ラベル mutation-survivors(テストを足す作業の Issue に付けるラベル)

対応する要件: 3.1, 3.3

**役割**: Claude は、`.github/labels.json` に、名前 `mutation-survivors`、group `other`、説明「変異テストで生き残った変異にテストを足す作業」のラベルを足す。Issue のスクリプトは、このラベルで、前に作った Issue を探す。Claude は、このラベルで、テストを足す作業の Issue を見分ける。

### スキル frontend-mutation-diff(Claude が2種類の Issue を進める手順)

対応する要件: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 5.2, 5.3, 5.4, 5.5

**役割**: `.claude/skills/frontend-mutation-diff/SKILL.md` は、Claude がラベル `mutation-survivors` の Issue と、提案する作業の Issue に着手したときに読む手順である。Claude は、スキルの説明の文に、この2つの Issue に着手するときに必ず使うことを書く。Issue のスクリプトは、2つの Issue の本文にも、スキルの名前を書く。Claude は、スキルの手順を2つの節に分ける。

**テストを足す作業の Issue の節**:
- Claude は、Issue の変異ごとに、main の今のファイルの、Issue の行の近くに、書き換える前のコードがあるかを見る。無ければ、その変異を「main で行が書き換えられたか消えた」に入れる
- 残った変異ごとに、Claude は、tech.md の「テストの完全性」のとおり、`git worktree add --detach` で作業フォルダの外に写しを作り、写しのコードを Issue の「書き換えたあとのコード」に書き換え、今のテストを `run-check.sh frontend` で流す。今のテストが失敗すれば、その変異を「今のテストが気づいている」に入れる
- 今のテストが通る変異について、Claude は、アプリの動きが変わるかを判断する。変わらないと判断した変異は、「アプリの動きが変わらない」に入れる。それ以外の変異には、Claude はテストを足し、写しで足したテストだけを名前で選んで流し、失敗することを確かめる
- PR の本文に、節「## テストを足さなかった変異」を置き、変異ごとに1行 `- frontend/<file>:<line> <mutator>: <種類>。理由: <理由>` を書く。種類は「アプリの動きが変わらない」「今のテストが気づいている」「main で行が書き換えられたか消えた」のどれかの言い回しをそのまま使う。PR の本文には `Closes #<Issue の番号>` を書く
- 足すテストが1つも無いときは、Claude は PR を出さず、同じ節の行を Issue のコメントに書いて、Issue を閉じる
- Issue のスクリプトがコメントを書く途中で失敗し、Issue のコメントに本文の続きが無いときは、Claude は、Issue に書いた実行の成果物から `result.json` を取り出して一覧を読む

**提案する作業の Issue の節**:
- Claude は、今日の日(日本の時刻)が Issue に書いた4週間後の日より前なら、4週間後の日を会話に示して作業を終える。Issue には書かない
- 4週間後の日を過ぎていれば、Claude は、まず、Issue の節「## マージのあとに確かめること」の項目のうち、Issue のコメントに結果が書かれていない項目を確かめる。項目3は、マージのあとの frontend の PR で、検査の実行が終わったときに Issue のワークフローが `workflow_run` で動き、成功で終わることである。Claude は、項目3を、`gh run list --workflow frontend-mutation-issue.yaml --event workflow_run` の実行が1つ以上あり、最も新しい実行が成功で終わっていることで確かめる。Claude は、結果と実行の URL を Issue のコメントに書く。確かめられなかった項目があれば、Claude は、提案の前に、その項目と理由を会話で所有者に示す
- そのあと、Claude は、検査が main に入った日から4週間後の日までの数を次のとおりに求める
  - 検査が動いた回数: `gh run list --workflow frontend-mutation-diff.yaml --event pull_request --created <始めの日>..<終わりの日> --limit 1000 --json databaseId,conclusion` の実行のうち、`conclusion` が `success` か `failure` のものの数。新しい push で取り消された実行(`cancelled`)は、数に入れずに別に数を示す
  - 1回にかかった時間: 上の実行の、`gh api repos/{repo}/actions/runs/<id>/jobs` のジョブ `frontend-mutation-diff` の `started_at` から `completed_at` までの時間の、いちばん長いものと中央値。全部の実行についてと、成果物の `status` が `no-lines` の実行を除いたものについての、両方を示す
  - 測り終えられなかった回数: `conclusion` が `failure` の実行の数
  - 生き残った変異の数: 期間の中にマージされた PR ごとに、最後のコミットを測った最新の実行の成果物の、生き残った変異の数を足した数
  - 今のテストが気づいているのに生き残ったと記録された数: ラベル `mutation-survivors` の Issue を閉じた PR の本文と、PR を出さずに閉じた Issue のコメントの、「今のテストが気づいている」の行の数
  - 閉じていない Issue に載った生き残った変異の数: ラベル `mutation-survivors` の開いた Issue の本文とコメントの、変異の見出しの数
- Claude は、数と、下限の案と、必須の検査にするかの案を、それぞれの理由を添えて、提案する作業の Issue のコメントに書き、会話で所有者に示す。下限と必須の検査の一覧は、このスキルの中では変えない
- Issue のワークフローの失敗した実行が期間の中にあれば、Claude は、提案の前に、その実行を Actions の画面から動かし直すよう所有者に頼む。Issue が作られていない PR の生き残った変異が、数から漏れないようにするためである

## データの形

**変えた行のファイル(`changed-lines.json`)**: キーは `frontend/` からの相対のパス、値は `[開始の行, 終わりの行]`(どちらも1始まりで、両端を含む)の配列。変えた行が無いときは `{}`。

**結果のファイル(`result.json`)**: 成果物 `frontend-mutation-diff-result-<run_attempt>` に入れる。

```json
{
  "schema_version": 1,
  "pr": 1234,
  "head_sha": "<PR の最後のコミットの40桁>",
  "measured_sha": "<測ったマージのコミットの40桁>",
  "status": "measured | no-lines | failed",
  "failure_reason": "<failed のときだけ。理由の文>",
  "counts": { "measured": 12, "detected": 10, "survived": 2, "excluded": 1, "ignored": 40 },
  "survivors_omitted": 0,
  "survivors": [
    {
      "file": "src/features/x/y.ts",
      "line": 10,
      "end_line": 12,
      "mutator": "ConditionalExpression",
      "status": "Survived | NoCoverage",
      "original": "<書き換える前のコード>",
      "replacement": "<書き換えたあとのコード>"
    }
  ]
}
```

- 数え方は、週に1回の台帳(`record-mutation-metrics.sh`)と同じにする。`detected` は `Killed` と `Timeout` の数、`survived` は `Survived` と `NoCoverage` の数、`measured` は `detected` と `survived` の和。`excluded` は `CompileError` と `RuntimeError` の数で、`measured` に入れない。`ignored` は `Ignored` の数で、Ignorer が外した変異と、`ignoreStatic` などの設定が外した変異を含み、`measured` に入れない
- `original` は、`mutation.json` の `files.<file>.source` から、変異の `location` の範囲(1始まり、`start` を含み `end` を含まない)を切り出したもの。`report` は、`original` と `replacement` を、それぞれ次の順で切る。まず20行までにし、超えた分を「(以下 N 行を省いた)」の1行に置き換える。そのあと、3900文字を超えていれば3900文字までにし、超えた分を「(以下 N 文字を省いた)」の1行に置き換える。こうして、`fmd_validate_result` の4000文字の上限を必ず満たす
- `report` は、`survivors` に、ファイルの名前と行の順で並べた最初の5000件だけを書き、書かなかった件数を `survivors_omitted` に書く。全部の変異は、成果物の `mutation.json` に残る。こうして、`fmd_validate_result` の5000件の上限を必ず満たす
- `fmd_validate_result` が確かめる決まり: この関数は、次の10の決まりをすべて満たすときだけ、`result.json` を通す
  - `schema_version` が1
  - `pr` と `head_sha` が、渡された値と同じ
  - `status` が3つの値のどれか
  - `counts` の値が0以上の整数で、`measured` が `detected` と `survived` の和
  - `survivors_omitted` が0以上の整数で、`survivors` の数と `survivors_omitted` の和が `survived` と同じで、`survivors` の数が5000以下
  - `file` が `^src/[A-Za-z0-9._@()/\[\]+-]+\.tsx?$` に合う
  - `line` と `end_line` が1以上の整数で、`line` が `end_line` 以下
  - `mutator` が `^[A-Za-z]{1,64}$` に合う
  - `survivors` の各要素の `status` が `Survived` か `NoCoverage`
  - `original` と `replacement` がそれぞれ4000文字以下

**要約(`summary.md`)**: 見出し「Frontend Mutation Diff」、状態の1文、数の表(測った変異、テストが気づいた変異、生き残った変異、測った数に入れない変異)、`fmd_survivor_markdown` の一覧の順に書く。要約が900000バイトを超えるときは、超える前の変異で一覧を切り、残りの件数と、一覧の続きが成果物の `result.json` にあることを書く。`survivors_omitted` が1以上のときは、その件数と、書かなかった変異が成果物の `mutation.json` にあることを書く。`no-lines` のときは、測る行が無いことを書く。`failed` のときは、`failure_reason` を書く。

**テストを足す作業の Issue の本文**: Issue のスクリプトの `survivors` は、本文の1行目に HTML のコメント `<!-- frontend-mutation-diff-issue: pr=<pr> -->` を書き、続けて次の4つの節を書く。

- 節「## やりたいこと」: PR #<pr> で生き残った変異にテストを足すことと、スキル `frontend-mutation-diff` の手順で進めること
- 節「## どうなれば解決か」: 変異ごとに、テストを足すか、テストを足さなかった種類と理由が PR の本文か Issue のコメントに書かれること
- 節「## 測った結果」: 実行の URL、PR の最後のコミット、測ったマージのコミット、数
- 節「## 生き残った変異」: `fmd_survivor_markdown` の一覧。`survivors_omitted` が1以上のときは、その件数と、書かなかった変異が成果物の `mutation.json` にあること

**提案する作業の Issue の本文**: Issue のスクリプトの `trial` は、本文の1行目に HTML のコメント `<!-- frontend-mutation-trial-issue -->` を書き、続けて、検査が main に入った日と、4週間後の日と、次の3つの節を書く。

- 節「## やりたいこと」: 4週間の数を調べ、下限と必須の検査にするかの案を所有者に提案することと、スキル `frontend-mutation-diff` の手順で進めること
- 節「## どうなれば解決か」: 提案が Issue のコメントに書かれ、所有者が答えること
- 節「## マージのあとに確かめること」: テストの方針の「マージのあとの確認」の3つの項目

## 失敗したときの扱い

- 検査が失敗した実行: 検査のワークフローは失敗で終わり、理由を要約に書く。Issue のスクリプトは、その PR の最後のコミットの最新の実行が成功でないので、Issue を作らない。同じコミットの検査を動かし直して成功すれば、`workflow_run` の回で Issue が作られる
- Issue のワークフローの失敗: 扱いは、「frontend-mutation-issue.yaml」の節の「失敗したとき」と、スキル `frontend-mutation-diff` の提案する作業の Issue の節に書いた
- ラベルが GitHub に無い: `gh issue create` が失敗し、ジョブが失敗する。この spec の PR は `frontend/CLAUDE.md` を変えるので、そのマージの push で Issue のワークフローが動く。ただし、この PR の最後のコミットの検査は `no-lines` で終わるので、Issue のスクリプトは Issue を作らず、ラベルを付けない。ラベルで Issue を探す API は、ラベルが無いときも空の一覧を返す。ラベルの同期(Sync Labels)が失敗していたときは、同期を動かし直してから、Issue のワークフローの失敗した実行を動かし直す
- Stryker か Babel の版が上がり、Ignorer がファイルの名前を取れなくなった: 版を上げる PR が frontend の依存を変えれば、その PR の検査で気づける

## テストの方針

シェルのテストは、`lib-test.sh` の `KP_TEST_CASE` に場合の名前を入れると、その場合だけを流せる形にする。テストは `.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコンテナで流す。Ignorer のテストは node が要るので、コンテナの `apk add` に `nodejs` を足す。CI の `ubuntu-latest` には node が入っている。node が無いときは、テストは飛ばさずに失敗する。

- 単体テスト(`test-frontend-mutation-diff.sh`):
  - `lines`: 足した行、書き換えた行、消しただけの行、名前だけを変えたファイル、テストのファイルと生成したファイルと `src` の外のファイルの除外、範囲のまとめ、引用符で囲まれたパスでの失敗を、一時の git のリポジトリで確かめる。スクリプトの除外の一覧が `frontend/stryker.config.json` の `mutate` の `!` の文字列と同じかも確かめる(要件1の1、1の2、1の4)
  - `config`: `mutate` `plugins` `ignorers` `reporters` だけが変わり、ほかの値が元のまま写ることを確かめる
  - `report`: 状態ごとの数え方、`Pending` での失敗、変えた行に重ならない変異での失敗、終了コード124の理由、準備の失敗、`mutation.json` が無いとき、`no-lines`、生き残った変異があっても `measured` になることを確かめる。加えて、3900文字を超える `original` の変異と、5001件の生き残った変異を含む `mutation.json` から `report` が書いた `result.json` が、`fmd_validate_result` に通ることを確かめる(要件2の1、2の3、2の4、3の1)
  - `fmd_survivor_markdown`: バッククォートを含むコードのフェンスの長さ、20行での切り詰め、生き残り方の書き分けを確かめる(要件2の2)
- 単体テスト(`test-stryker-changed-lines-ignorer.sh`): 変えた行に重なるノードを外さないこと、重ならないノードを理由付きで外すこと、10行目から20行目のノードの15行目だけを変えたときに外さないこと、ファイルの名前が無いときと一覧に無いファイルと環境変数が無いときに例外を投げることを確かめる(要件1の3)
- 単体テスト(`test-frontend-mutation-issue.sh`、`gh` を偽物に差し替える):
  - `resolve-push` がマージのコミットから PR を選ぶこと、`resolve-run` が `head.sha` の違う成果物の番号を捨てること
  - `survivors`: マージされていない PR、HTML のコメント `<!-- frontend-mutation-diff-issue: pr=<pr> -->` のある Issue、終わっていない実行、成功でない最新の実行(前の実行は成功)、`run_started_at` で最新の実行を選ぶこと、生き残った変異が0、確認に通らない成果物、PR で変えていないファイルの変異、65536文字を超える本文の分け方を確かめる(要件3の1から3の5)
  - `trial`: HTML のコメント `<!-- frontend-mutation-trial-issue -->` のある Issue があれば作らないこと、最も古いコミットの日と28日後の日を日本の時刻で求めること(要件5の1)
- 手元の結合の確認: Claude は、実装を確認するときに、次の順で、検査のサブコマンドと Stryker を本物の frontend で通して動かす(要件1の1、1の3)
  1. `git archive HEAD` で、作業フォルダの中身を、作業フォルダの外の一時のフォルダに写す
  2. 写したフォルダを、`node:26.15.1-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214` のコンテナにつなぐ。このイメージの Node.js は、CI と同じ 26.15.1 である。Claude は、2026-12-20 に、`docker buildx imagetools inspect` でこのイメージのダイジェストを確かめた。Claude は、コンテナの中で動かす手順を、作業フォルダの外に置いたシェルのスクリプトに書き、`bash` で動かす
  3. コンテナの中で、`apt-get install` で `procps`(`ps`)と `git` と `jq` を入れる。Stryker は `ps` を使う
  4. 開発環境の frontend のイメージ(`docker/frontend/Dockerfile`)と同じく、`frontend/package.json` の `packageManager` の版の pnpm を `npm install -g --ignore-scripts` で入れ、写したフォルダの `frontend/` で `pnpm install --frozen-lockfile` を流す。依存は写したフォルダの `frontend/node_modules` に入り、開発環境の volume は使わない
  5. 写したフォルダで `git init` をし、全部のファイルを1つ目のコミットにする。frontend のファイル1つの複数行の式の1行を変え、2つ目のコミットにする。コミットの作者は `git -c user.name=… -c user.email=…` で渡す。こうして、`HEAD^1` を変える前のコミットにする
  6. ワークフローの手順と同じ引数で、`lines HEAD^1 HEAD`、`config`、環境変数 `KP_CHANGED_LINES_FILE` を渡した `pnpm exec stryker run`、`FMD_*` の環境変数を渡した `report` を順に流す
  7. 変えた行に重なる変異だけが `Ignored` でないこと、複数行の式の変異が測られること、`result.json` が `fmd_validate_result` に通ることを確かめる

  このコンテナは、Claude が実装を確認するために1回だけ動かすものである。Claude は、開発環境の frontend のイメージを変えない。このコンテナは、「作らないもの」の節に書いた、開発者の PC で変異テストを動かす仕組みには当たらない
- マージの前に CI で動かす確認: 検査のワークフローは、`pull_request` では PR の中のワークフローのファイルで動く。そのため、Claude は、この spec の PR に、`frontend/src` のファイル1つの1行を、動きと lint の結果が変わらない書き方に変える一時のコミットを足して push する。Claude は、検査の要約と成果物を読み、`measured` で終わること、変えた行に重なる変異だけが数に入ること、成果物の `result.json` の欄がデータの形のとおりであることを確かめる。確かめたら、Claude は、一時のコミットを戻すコミットを push し、確かめた実行の URL を PR の本文に書く。戻したあとの検査は、`frontend/src` を変えないので `no-lines` で終わる。Claude は、所有者に PR の承認を頼む前に、一時のコミットを戻す(要件1の1、1の5、1の6、2の1)
- マージのあとの確認: Issue のワークフローの `workflow_run` と、提案する作業の Issue のワークフローは、main にあるワークフローのファイルでしか動かない。そのため、次の3つの項目は、マージのあとでしか確かめられない
  1. 提案する作業の Issue が作られること
  2. この spec の PR のマージの push で Issue のワークフローが動き、成功で終わること
  3. マージのあとの frontend の PR で、検査の実行が終わったときに Issue のワークフローが `workflow_run` で動き、成功で終わること

  項目1の、提案する作業の Issue が作られることと、項目2の、この spec の PR のマージの push で Issue のワークフローが動き、成功で終わることは、この spec の PR のマージを見届けた Claude が確かめる。マージを見届けた Claude とは、`/ship-it` を動かした会話の Claude である。その Claude は、結果と実行の URL を、提案する作業の Issue のコメントに書く。項目3は、スキル `frontend-mutation-diff` の提案する作業の Issue の節で、Claude が提案の前に確かめる(要件3の1、5の1)

## 安全

- Issue のワークフローは `workflow_run` で動くが、既定のブランチのスクリプトだけを動かし、PR のコードを取り出さない。fork の PR を出した人は、成果物を書き換えられる。そのため、Issue のスクリプトは、`fmd_validate_result` で成果物の欄の形と長さを確かめ、生き残った変異のファイルが PR で変えたファイルに入るかを API で確かめ、PR の番号を実行のコミットと突き合わせる。成果物のコードは、Issue の本文のフェンスの中にだけ書く。成果物の値は、シェルの式として評価せず、jq の `--arg` と `--rawfile` で扱う

## 性能

- 検査にかかる時間は、変えた行に重なる変異の数で決まる。週に1回の全体の測定では、1変異あたり約1.7秒かかった。そのため、この設計は、200変異でおよそ6分に、frontend の準備と初めの試しの実行の数分を足した時間を見込む
- 検査のワークフローは、`timeout 105m` で Stryker を105分で打ち切る。上限に達した実行は、測り終えられなかった回数に入り、提案の材料になる
- 試す期間のあいだは必須の検査ではないので、検査の時間は PR のマージを待たせない
