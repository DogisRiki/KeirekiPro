# 設計

## 概要

この設計は、claude-auto-fix の仕組みが、Dependabot の PR の必須の検査が終わったときにも起動するようにする。今の仕組みは、止まった Dependabot の PR を、主に週次監査の終わりと所有者の手での起動のときにだけ探す。この設計では、ワークフロー `claude-auto-fix.yaml` が、必須の検査を持つ8つのワークフローの `workflow_run` の `completed` でも起動する。起動のきっかけが Dependabot のブランチの PR の検査の実行のときだけ、振り分けのスクリプト `claude-auto-fix-dispatch.sh` が、開いている Dependabot の PR をすべて調べ直す。

振り分けのスクリプトは、Claude を動かす前に、新しいスクリプト `claude-auto-fix-dependabot-rerun.sh` を呼ぶ。このスクリプトは、止まった Dependabot の PR ごとに、赤の必須の検査がもう一度動かし直されたかを GitHub の検査の記録から読み、まだなら GitHub の動かし直しの API で1回だけ動かし直す。

所有者は、GitHub の Actions の画面の実行のまとめで、次の2つを確かめられる。1つ目は、Dependabot の PR が通信の一時的な失敗で赤くなったときに、Claude が動かずに PR が緑になることである。2つ目は、Dependabot の PR が PR の変更が原因で赤くなったときに、赤くなってから長くても1時間ほどで Claude の変更の PR ができることである。

## 作るものと作らないもの

### 作るもの

- `claude-auto-fix.yaml` の新しいきっかけ: 必須の検査を持つ8つのワークフローの `workflow_run` の `completed` と、その実行が Dependabot のブランチの PR の実行かどうかの絞り込み
- 振り分けのスクリプトの新しい形 `dependabot`: 止まった Dependabot の PR を調べ、赤の検査を1回だけ動かし直し、動かし直してもまた赤の PR について Claude を動かす処理
- 赤の検査を1回だけ動かし直すスクリプト `claude-auto-fix-dependabot-rerun.sh` と、そのテスト
- Claude の変更の PR がマージされた Dependabot の PR の同じ head のコミットで、Claude をもう一度動かさないための、PR の本文の目印 `claude-auto-fix-dependabot-head` と、その目印を読む判定
- 共通のスクリプト `lib-claude-auto-fix.sh` の3つの定数と、3つの定数がワークフローのファイルと期待一覧に合っているかを確かめるテスト。1つ目の定数は、必須の検査を持つワークフローの名前の一覧である。2つ目の定数は、承認を待つ検査を一緒に動かし直さないと動かし直せない検査の一覧である。3つ目の定数は、必須の検査ごとの、その検査が結論を読む、必須の検査でないジョブの一覧である
- README のワークフローの一覧の表の行と、手順書 `doc/開発フロー/監査手順.md` の「Dependabot のPRが赤いとき」の節の書き直し

### 作らないもの

- Claude が止まった Dependabot の PR をどう直すか、直した変更をどう確かめて PR にするか、直せなかったときにどう知らせるか。これらは spec `claude-auto-fix-unresolved-alerts` で決めた、対象ごとの実行 `claude-auto-fix-target.yaml` と、その手順のスクリプトのとおりで、この設計は変えない。この設計が対象ごとの実行に足すのは、PR の本文の目印の1行と、その目印に要る値の受け渡しだけである
- 承認を待つ検査を動かし直すこと。承認を待つ検査の動かし直しは、今のワークフロー `rerun-approval-gated-checks.yaml` が受け持ち、この設計はそのワークフローを変えない
- 検査 `dependency-graph-generate` と `dependency-graph-submit` の動かし直し。この2つを動かし直すと、承認を待つ検査 `dependency-cooldown` も一緒に動くので、仕組みはこの2つが赤のときは動かし直さずに Claude を動かす。この2つが通信の一時的な失敗で赤くなったときも、Claude が動く。この扱いは、所有者が 2026-11-30 に決めたもので、Issue #1014 の本文の「決めた方式」に書いてある
- Dependabot の PR のほかの PR の赤の検査の扱い。ほかの PR とは、Claude の変更の PR と、利用者の PR である
- 緑のまま main より遅れた Dependabot の PR と、マージの衝突がある Dependabot の PR の扱い。前者は今のワークフロー `update-pr-branches.yaml` が受け持つ
- 週次監査の止まった Dependabot の PR の報告。この報告は、`check-audit-dependabot-stuck.sh` が監査の Issue に書く文である。この設計は、このスクリプトを、止まった PR を判定する部品として呼ぶだけで、変えない
- spec `claude-auto-fix-unresolved-alerts` の本文の書き直し。2つの spec が食い違うところは、requirements.md の範囲の節のとおり、この spec に従う

## 使う既存の仕組み

- `check-audit-dependabot-stuck.sh`: 振り分けのスクリプトは、このスクリプトを、止まった Dependabot の PR を判定する部品として、今と同じく環境変数 `STUCK_JSON_OUT` を付けて呼ぶ。週次監査と同じ決まりで PR を選ぶために、振り分けのスクリプトと新しいスクリプトは、止まった PR の判定をこのスクリプトだけに任せ、別の決まりで PR を選ばない
- `lib-claude-auto-fix.sh` の3つの関数。関数 `fixable_red_checks` は、直しても緑にならない検査を除く。関数 `target_names` は、対象ごとの実行の表示名とブランチ名を作る。関数 `marker_line` は、目印の行を作る
- 振り分けのスクリプトの関数 `consider` と、その中の今ある絞り込みの決まり。関数 `consider` は、絞り込みの決まりを掛けて、対象ごとの実行を起動する。今ある絞り込みの決まりは、Claude の変更の PR が開いていること、直せなかったことを知らせる Issue が開いていること、同じ表示名の実行が待っているか動いているか今日すでにあること、鍵の取り替えを求める Issue が開いていることである
- 対象ごとの実行 `claude-auto-fix-target.yaml` と、その中の `claude-auto-fix-prepare.sh` と `claude-auto-fix-ship.sh`
- GitHub Actions の REST API: 検査の記録(`GET repos/{repo}/commits/{sha}/check-runs?filter=all`)、ワークフローの実行(`GET repos/{repo}/actions/runs?head_sha=`、`GET repos/{repo}/actions/runs/{run_id}`、`GET repos/{repo}/actions/runs/{run_id}/jobs?filter=latest`)、動かし直し(`POST repos/{repo}/actions/runs/{run_id}/rerun-failed-jobs`、`POST repos/{repo}/actions/jobs/{job_id}/rerun`)
- 依存の向き: 新しいスクリプトは、振り分けのスクリプトから呼ばれるだけで、振り分けのスクリプトを呼ばない

## 設計を見直すきっかけ

- 必須の検査を持つワークフローを足すか、名前を変えるか、必須の検査を別のワークフローに移したとき。Claude は、`claude-auto-fix.yaml` の `workflow_run` の一覧と、定数 `CAF_CHECK_WORKFLOWS` を直す。ワークフローのテストが食い違いを見つける
- 期待一覧の承認を待つ検査か必須の検査を足すか減らしたとき、または必須の検査のジョブの `needs` を変えたとき。Claude は、定数 `CAF_RERUN_WITH_GATED` と `CAF_RERUN_NEEDS` を直す。ワークフローのテストが食い違いを見つける
- `check-audit-dependabot-stuck.sh` の `STUCK_JSON_OUT` の形か、止まった PR と数える決まりが変わったとき
- GitHub が、動かし直しの実行で動かし直さなかったジョブの写しを作る作りを変えたとき。新しいスクリプトは、検査が動かし直されたかを、この作りに頼って判定する
- GitHub が、`GITHUB_TOKEN` で頼んだ動かし直しの終わりで `workflow_run` を送らなくなったとき。そのときは、1時間ごとの定期実行だけが Claude を動かすので、Claude を動かすまでの時間が延びる
- Claude の変更の PR の本文の目印の形を変えたとき。Claude は、sweep のスクリプト `claude-auto-fix-sweep.sh` と、マージ済みの PR の判定の両方を確かめ直す

## プロジェクトの決まりを守っているか

- 品質チェックの設定: 変えるファイルのうち、`.github/` の下のファイル(ワークフロー、スクリプト、テスト)は、すべてゲート設定ファイルに当たる。Claude は、これらの変更を、所有者への提案として1つの PR にまとめ、CODEOWNERS と escape-hatch の承認を待つ。期待一覧 `required-checks.json` と、品質チェックの検査の中身は変えない。新しい必須の検査は足さない
- 使う外部の機能がこのリポジトリで使えるか: このリポジトリは、個人のアカウントの公開のリポジトリである。このリポジトリの `owner.type` は `User` である。Claude は、この2つを、`gh api repos/:owner/:repo` で確かめた。`workflow_run`、ワークフローの実行の動かし直しの API、検査の記録の API は、GitHub のどのプランでも、公開のリポジトリで使える。Dependabot が起こした実行をきっかけにした `workflow_run` の実行には、Dependabot の PR の実行に掛かる権限と秘密の値の制限が掛からない。Claude は、`GITHUB_TOKEN` で頼んだ動かし直しが終わったときにも `workflow_run` の `completed` が届くことを、このリポジトリの実行で確かめた。どれも、有効にする操作は要らない
- 関係のない項目: backend のコードを置く層、frontend の機能ごとの境界、frontend の状態の持ち方、データベースの表の形、新しいライブラリの追加

## 全体の構成

```mermaid
flowchart LR
    Checks[必須の検査の8つのワークフロー] -->|workflow_run completed| CAF[claude-auto-fix.yaml]
    Audit[週次監査] -->|workflow_run completed| CAF
    Cron[1時間ごとの定期実行] --> CAF
    Owner[所有者の手での起動] --> CAF
    CAF --> RunBranch[run-branch ジョブ]
    RunBranch --> Dispatch[dispatch ジョブ]
    Dispatch --> DispatchSh[claude-auto-fix-dispatch.sh]
    DispatchSh --> Stuck[check-audit-dependabot-stuck.sh]
    DispatchSh --> Rerun[claude-auto-fix-dependabot-rerun.sh]
    Rerun -->|rerun API| Checks
    DispatchSh -->|consider| Target[claude-auto-fix-target.yaml]
    Target --> Prepare[claude-auto-fix-prepare.sh]
    Target --> Ship[claude-auto-fix-ship.sh]
    Ship --> ClaudePR[Claude の変更の PR]
    DispatchSh -->|マージ済みの判定| ClaudePR
```

選んだ構成は、今の `claude-auto-fix.yaml` に `workflow_run` のきっかけを足し、振り分けのスクリプトに形を1つ足すものである。別のワークフローを作らないのは、鍵の取り替えを求める Issue、同じ表示名の実行、直せなかったことを知らせる Issue のような絞り込みの決まりを、振り分けのスクリプトの関数 `consider` が1か所で掛けているためである。別のワークフローにすると、この決まりを2か所に持つことになる。

赤の検査の動かし直しは、新しいスクリプトに分ける。動かし直しは、検査の記録とワークフローの実行を読んで GitHub に頼む処理で、対象ごとの実行の起動とは別の失敗の扱いを持つ。動かし直しを新しいスクリプトに分けると、テストは、偽の `gh` で動かし直しの処理だけを試せる。新しいスクリプトは、PR ごとに `wait`、`rerun`、`head-moved`、`ready` のどれかを返すだけである。Claude を動かすかどうかは、振り分けのスクリプトが決める。

GitHub は、動かし直しの実行で、動かし直さなかったジョブの写しを、元の開始時刻のまま作る。そのため、新しいスクリプトは、実行の回数(`run_attempt`)では、その検査が動かし直されたかを見分けられない。新しいスクリプトは、同じ実行の同じ名前の検査の記録が2つ以上の違う開始時刻を持てば、その検査は一度動かし直されたと数える。所有者やほかのワークフローが動かし直したときも、この記録は同じく残るので、新しいスクリプトは、誰が動かし直したかによらず同じに数えられる。

**使う技術**:
- 実行環境: GitHub Actions の `ubuntu-24.04` のランナー。ワークフローの起動と、振り分けのスクリプトの実行
- スクリプト: bash と、ランナーに入っている `gh`(GitHub CLI)と `jq`。新しいスクリプトも今のスクリプトと同じ道具だけを使う
- テスト: bash のテストのファイルと偽の `gh`。ワークフローのテストは、ランナーに入っている `yq` でワークフローのファイルを読む

## ファイルの構成

Claude が新しく作るファイル:

- `.github/scripts/claude-auto-fix-dependabot-rerun.sh`: 止まった Dependabot の PR ごとに、赤の検査の動かし直しの要否を判定し、要るときに動かし直して、PR ごとの結果を1行の JSON で出す
- `.github/scripts/tests/test-claude-auto-fix-dependabot-rerun.sh`: 新しいスクリプトのテスト。偽の `gh` が返す検査の記録と実行の組み合わせごとに、出す結果と、頼んだ動かし直しの API を確かめる

Claude が変えるファイル:

- `.github/workflows/claude-auto-fix.yaml`: `workflow_run` の一覧に8つのワークフローを足し、run-branch ジョブに絞り込みの `if` を足し、dispatch ジョブに形 `dependabot` の振り分けと同時実行の組を足し、テストの手順に新しいテストを足す。先頭の説明のコメントも直す
- `.github/scripts/claude-auto-fix-dispatch.sh`: 形 `dependabot` と関数 `pass_dependabot` と関数 `dependabot_merged` を足し、形 `trigger` の週次監査と形 `retry` で `collect_stuck` の代わりに `pass_dependabot` を呼ぶ。先頭の説明のコメントも直す
- `.github/scripts/lib-claude-auto-fix.sh`: 定数 `CAF_CHECK_WORKFLOWS` と `CAF_RERUN_WITH_GATED` と `CAF_RERUN_NEEDS` を足す
- `.github/scripts/claude-auto-fix-prepare.sh`: 出力に `merge_head=<SHA>` を足す
- `.github/workflows/claude-auto-fix-target.yaml`: prepare ジョブの出力に `merge_head` を足し、Ship の手順の環境変数に `CAF_MERGE_HEAD` を足す
- `.github/scripts/claude-auto-fix-ship.sh`: 種類 `dependabot` の PR の本文に、目印 `claude-auto-fix-dependabot-head` の行を足す
- `.github/scripts/tests/test-claude-auto-fix-workflows.sh`: `workflow_run` の一覧、run-branch ジョブの `if`、dispatch ジョブの形の振り分けと同時実行の組、3つの定数とワークフローのファイルの突き合わせを確かめる場合を足す。新しい決まりと食い違う今の4つの場合を直す。4つの場合は、「workflow_run は4つのワークフローの completed である」の場合、「同時実行の組が無い」の場合、きっかけのワークフローの名前を `W0` にした `workflow_run` で `trigger` を期待する場合、「run-branch ジョブが if を持たない」の場合である。`W0` は、今の4つのきっかけのワークフローのどれでもないので、新しい振り分けでは `dependabot` になる。ジョブの `if` を jq の式に直す関数 `runs` に、`contains` と `fromJSON` と `startsWith` を読む決まりを足す
- `.github/scripts/tests/test-claude-auto-fix-dispatch.sh`: 形 `dependabot` と、週次監査と1時間ごとの定期実行での動かし直し、マージ済みの PR の判定の場合を足す
- `.github/scripts/tests/test-lib-claude-auto-fix.sh`: 3つの定数の形を確かめる場合を足す
- `.github/scripts/tests/test-claude-auto-fix-prepare.sh`: 出力の `merge_head` を確かめる場合を足す
- `.github/scripts/tests/test-claude-auto-fix-ship.sh`: 本文の目印の行を確かめる場合を足す
- `README.md`: ワークフローの一覧の表の `claude-auto-fix.yaml` の行に、新しいきっかけと動かし直しを書く。Mermaid の図には、今の codeql-recheck のつながりと同じ形で、claude-auto-fix のノードと2本の点線の矢印を足す。1本目は、品質の検査とずるの検査と人間の関門の系統から claude-auto-fix への「Dependabotのプルリクエストで赤で終わったら起動」の矢印である。2本目は、claude-auto-fix から品質の検査とずるの検査の系統への「赤の検査を1回動かし直す」の矢印である。今の図では、claude-auto-fix はプルリクエストを作る者の名前としてだけ描かれ、検査の流れとのつながりが無いためである
- `doc/開発フロー/監査手順.md`: 「Dependabot のPRが赤いとき」の節を、仕組みが赤の検査を1回動かし直してから Claude を動かすことと、仕組みが何をしたかを読む場所に書き直す

## 処理の流れ

```mermaid
sequenceDiagram
    participant GH as GitHub
    participant CAF as claude-auto-fix.yaml
    participant D as dispatch.sh
    participant S as stuck.sh
    participant R as rerun.sh
    participant T as target.yaml
    GH->>CAF: 検査のワークフローの completed
    CAF->>CAF: Dependabot のブランチの PR の実行か
    CAF->>D: 形 dependabot
    D->>S: 止まった PR の一覧
    S-->>D: PR ごとの赤の検査
    D->>R: 止まった PR の一覧
    R->>GH: 検査の記録と実行を読む
    R->>GH: まだ動かし直していない赤の検査を動かし直す
    R-->>D: PR ごとに rerun
    GH->>CAF: 動かし直した実行の completed
    CAF->>D: 形 dependabot
    D->>R: 止まった PR の一覧
    R-->>D: PR ごとに ready
    D->>D: consider と マージ済みの判定
    D->>T: 対象ごとの実行を起動する
```

流れの上の決めごとは、次のとおりである。

- 仕組みは、きっかけのイベントの中身を、起動するかどうかの絞り込みにだけ使う。仕組みは、調べる PR を、毎回、開いている PR の一覧の中で `dependabot[bot]` が作った PR から選び直す。そのため、どの検査のワークフローの終わりで起動しても、どの PR の終わりで起動しても、同じ処理になる
- 1つの push で8つのワークフローが動くので、仕組みは1つの head のコミットにつき8回ほど起動する。必須の検査のどれかが動いている間は、新しいスクリプトが `wait` を返すので、仕組みは何もしない。最後のワークフローが終わったときの起動で、動かし直すか Claude を動かす
- 動かし直した実行が終わると、GitHub はもう一度 `workflow_run` の `completed` を送る。このときの起動で、新しいスクリプトは、その検査が一度動かし直されたと数えるので、まだ赤なら `ready` を返す
- `workflow_run` が届かなかったときは、振り分けのスクリプトが、1時間ごとの定期実行(毎時17分)の形 `retry` で、同じ処理 `pass_dependabot` を動かす。振り分けのスクリプトは、週次監査の終わりの形 `trigger` でも、同じ処理を動かす

## 部品

### claude-auto-fix.yaml(対象を見つけて対象ごとの実行を起こすワークフロー)

対応する要件: 1.1, 1.3, 3.2, 3.3, 5.4

**役割**: Claude は、このワークフローの今の4つのきっかけに、必須の検査を持つ8つのワークフローの終わりを足す。このワークフローは、きっかけごとに振り分けのスクリプトの形を決めるだけで、PR を選ばず、検査を動かし直さない。

**いつ動くか**:
- Claude は、`on.workflow_run.workflows` に、今の4つに加えて、次の8つを足す。今の4つは、Frontend Transitive Vulnerability Fix、Backend Vulnerability Fix、Audit Weekly、Scheduled Container Image Vulnerability Scan である。`types` は今と同じ `[completed]` である
  - CI Workflow、Guardrails、Dependency Gate、Pre-merge Check、Dependency Review、Terraform、Container Image Vulnerability Scan、CodeQL
- Claude は、run-branch ジョブに次の `if` を足す。run-branch ジョブは、今の4つのきっかけと、1時間ごとの定期実行と、所有者の手での起動では、今と同じく必ず動く。8つのワークフローの終わりでは、その実行が、このリポジトリのブランチから出された、名前が `dependabot/` で始まるブランチの、`pull_request` で始まるイベントの実行のときだけ動く。dispatch ジョブと sweep ジョブは run-branch ジョブを `needs` に持つので、run-branch ジョブが飛ばされると一緒に飛ばされる

  ```yaml
  if: >-
    github.event_name != 'workflow_run' ||
    contains(fromJSON('["Frontend Transitive Vulnerability Fix","Backend Vulnerability Fix","Audit Weekly","Scheduled Container Image Vulnerability Scan"]'), github.event.workflow_run.name) ||
    (github.event.workflow_run.head_repository.full_name == github.repository &&
     startsWith(github.event.workflow_run.head_branch, 'dependabot/') &&
     startsWith(github.event.workflow_run.event, 'pull_request'))
  ```

- この設計は、dispatch ジョブの今の `if` を変えない。今の `if` は、2つの vuln-fix のワークフローの終わりでは、結論が `failure` のときだけ dispatch ジョブを動かす
- Claude は、dispatch ジョブに同時実行の組を足す。GitHub は、形 `dependabot` の実行を、組 `claude-auto-fix-dependabot` で1つずつ動かす。GitHub は、組 `claude-auto-fix-dependabot` で動いている実行を止めない(`cancel-in-progress: false`)。GitHub は、同じ組で待っている実行を1つだけ残す。あとから来た実行が待ちに入ると、GitHub は、先に待っていた実行を取り消す。どの実行も開いている Dependabot の PR をすべて調べ直すので、取り消された実行の分は、あとから来た実行が受け持つ。ほかの形の実行では、ワークフローは、組を実行ごとに分け(`claude-auto-fix-dispatch-<run_id>`)、今と同じく実行を待たせない。週次監査の終わりの実行が、形 `dependabot` の実行に取り消されないようにするためである

  ```yaml
  concurrency:
    group: ${{ (github.event_name == 'workflow_run' && !contains(fromJSON('["Frontend Transitive Vulnerability Fix","Backend Vulnerability Fix","Audit Weekly","Scheduled Container Image Vulnerability Scan"]'), github.event.workflow_run.name)) && 'claude-auto-fix-dependabot' || format('claude-auto-fix-dispatch-{0}', github.run_id) }}
    cancel-in-progress: false
  ```

**権限**: この設計は、dispatch ジョブの今の権限(`contents: read`、`actions: write`、`issues: read`、`pull-requests: read`、`checks: read`、`security-events: read`、`vulnerability-alerts: read`)を変えない。動かし直しの API は `actions: write` で、検査の記録は `checks: read` で使える

**呼び出し方**: Claude は、Dispatch targets の手順の振り分けを、次のとおりにする。
- `workflow_run` で、きっかけのワークフローが今の4つのどれかなら `trigger`
- `workflow_run` で、きっかけのワークフローがそのほかなら `dependabot`
- `workflow_dispatch` なら `manual`、`schedule` なら `retry`

Claude は、Test dispatch script の手順に、`bash .github/scripts/tests/test-claude-auto-fix-dependabot-rerun.sh` を足す。

### claude-auto-fix-dependabot-rerun.sh(赤の検査を1回だけ動かし直すスクリプト)

対応する要件: 2.1, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 3.3, 5.1, 5.2, 5.3

**役割**: このスクリプトは、止まった Dependabot の PR ごとに、その head のコミットの赤の必須の検査を、まだ一度も動かし直されていなければ1回だけ動かし直す。このスクリプトは、Claude を動かさない。このスクリプトは、対象ごとの実行を起動しない。このスクリプトは、PR とコメントと Issue を書かない。このスクリプトが GitHub に頼む書き込みは、2つの動かし直しの API だけである。このスクリプトは、実行の取り消しの API、PR を閉じる API、PR へのコメントを使わない。

**権限**: このスクリプトは、振り分けのスクリプトから受け継いだ `GITHUB_TOKEN`(`actions: write`、`checks: read`、`pull-requests: read`)だけを使う。

**呼び出し方**: `claude-auto-fix-dependabot-rerun.sh <期待一覧のパス> <止まった PR の一覧のパス>`
- 止まった PR の一覧は、`check-audit-dependabot-stuck.sh` が `STUCK_JSON_OUT` に書いた形(`[{number, sha, red: [{name, conclusion}]}]`)である
- このスクリプトが要る環境変数は、`GH_TOKEN` と `GITHUB_REPOSITORY` である
- このスクリプトは、標準出力に、PR ごとに1行の JSON `{"number": <番号>, "sha": "<head の SHA>", "action": "<結果>", "notes": ["<記録の文>", …]}` を出す。結果は次の5つのどれかである
  - `wait`: その head のコミットの必須の検査のどれかが動いているか、動かし直しを頼めない状態で待つ
  - `rerun`: この呼び出しで、少なくとも1つの検査の動かし直しを頼んだ
  - `head-moved`: 動かし直しを頼む直前に PR の head のコミットが変わっていたので、何も頼まなかった
  - `ready`: 動かし直す検査が残っておらず、必須の検査がすべて終わっている。振り分けのスクリプトは、この PR について Claude を動かしてよい
  - `error`: その PR の検査の記録か実行を読めなかった
- このスクリプトは、`notes` に、動かし直した検査の名前と、動かし直さなかった検査の名前とその理由と、GitHub が断ったときの `gh` のエラーの文を入れる
- このスクリプトは、進み具合と警告を標準エラーに出す
- 終わり方は、どの PR も読めたら0、1つでも `error` の PR があれば1、引数と環境の誤りなら2である。このスクリプトは、1つの PR で読めなくても、ほかの PR の判定を続ける

**手順**: このスクリプトは、PR ごとに、次の順で判定する。
1. このスクリプトは、動かし直す検査を決める。止まった PR の一覧の赤の検査から、期待一覧の承認を待つ検査(`approval_gated` が `true` の検査)を名前で除く。`dependency-review` は除かない。`dependency-cooldown` は、72時間待たずに入れる版の記録のコメントが PR に無くて赤に数えられたときも、承認を待つ検査なので除く
2. このスクリプトは、動いている検査を探す。`GET repos/{repo}/commits/{sha}/check-runs?filter=all` をすべてのページで読み、期待一覧に載る名前の検査の記録のどれかの `status` が `completed` でなければ、結果を `wait` にする。また、スクリプトは、`GET repos/{repo}/actions/runs?head_sha={sha}` で、その head のコミットの実行を読む。名前が定数 `CAF_CHECK_WORKFLOWS` に載り、`head_repository.full_name` がこのリポジトリである実行のうち、どれかの `status` が `completed` でなければ、スクリプトは結果を `wait` にする。このスクリプトが検査の記録のほかに実行の `status` も読むのは、同時実行の組で待っていて、まだ検査の記録を作っていない実行を数えるためである。`wait` のときは、検査を動かし直さない
3. このスクリプトは、動かし直す検査ごとに、一度動かし直されたかを判定する。その名前の検査の記録のうち、開始時刻(`started_at`)と `id` が最も新しい記録を選び、その `details_url`(`…/actions/runs/<run_id>/job/<job_id>`)から実行の ID を読む。その実行の ID を持つ、同じ名前の検査の記録が、2つ以上の違う開始時刻を持てば、その検査は一度動かし直されたと数える
4. このスクリプトは、動かし直されていない検査のうち、名前が定数 `CAF_RERUN_WITH_GATED` に載る検査を、動かし直せない検査として扱い、`notes` に「承認を待つ検査を一緒に動かし直さないと動かし直せないので、動かし直さない」と書く
5. このスクリプトは、残った検査を、実行の ID ごとにまとめて、実行ごとに次のとおり動かし直す
   - このスクリプトは、頼む直前に `GET repos/{repo}/pulls/{number}` で PR の head のコミットを読み直す。止まった PR の一覧の SHA と違えば、何も頼まずに結果を `head-moved` にする
   - このスクリプトは、`GET repos/{repo}/actions/runs/{run_id}` で、その実行の `head_sha` が PR の head のコミットと同じことを確かめる。違えば動かし直さず、`notes` に書いてその検査を動かし直せない検査として扱う
   - このスクリプトは、`GET repos/{repo}/actions/runs/{run_id}/jobs?filter=latest` で、その実行の最新の回のジョブを読む。ここでの赤のジョブは、最新の回のジョブのうち、結論が `success` でも `skipped` でもないジョブである。このスクリプトは、赤のジョブが次の2つをどちらも満たすときだけ、`POST repos/{repo}/actions/runs/{run_id}/rerun-failed-jobs` で、その実行の赤のジョブをすべて動かし直す
     - 赤のジョブが、すべて、この呼び出しで動かし直す検査のジョブか、その検査が結論を読むジョブである。検査が結論を読むジョブは、定数 `CAF_RERUN_NEEDS` がその検査の名前に挙げるジョブである。このスクリプトがこの条件を置くのは、`rerun-failed-jobs` が実行の赤のジョブをすべて動かし直すためである。赤の承認を待つ検査のジョブ、一度動かし直されてまた赤で終わった検査のジョブ、`CAF_RERUN_WITH_GATED` に載る検査のジョブのどれかが赤で残っていると、GitHub は、`rerun-failed-jobs` でそのジョブも動かし直す
     - 赤のジョブの結論が、すべて `failure` か `cancelled` である。Claude は、`rerun-failed-jobs` が `timed_out` などのほかの結論のジョブを動かし直すかを確かめていない。このスクリプトがこの条件を置くのは、`rerun-failed-jobs` がそのジョブを動かし直さないと、その検査の開始時刻が1つのまま残るためである。開始時刻が1つのまま残ると、スクリプトは、呼ばれるたびに動かし直しを頼み続け、Claude を動かさない
   - そうでなければ、このスクリプトは、`POST repos/{repo}/actions/jobs/{job_id}/rerun` で、ジョブを1つだけ動かし直す。ジョブの ID は、最新の回のジョブの一覧から名前で選ぶ。ジョブを ID で指して動かし直せば、そのジョブは結論によらず動き直す
     - このスクリプトは、動かし直す検査が結論を読むジョブのどれかが赤なら、検査のジョブの代わりに、その赤のジョブを動かし直す。GitHub は、ID で指したジョブに `needs` で頼るジョブも動かし直すので、検査のジョブも動き直す。検査のジョブを ID で動かし直すと、GitHub は検査が結論を読むジョブを動かし直さないので、検査は前の回の結論を読んで、また赤で終わるためである
     - 検査が結論を読むジョブが赤でなければ、このスクリプトは、動かし直す検査のジョブを動かし直す
     - このスクリプトは、結論が `failure` でも `cancelled` でもないジョブを先に選ぶ
     - 検査が結論を読む赤のジョブが2つ以上あるときも、このスクリプトは1つだけを動かし直す。たとえば、CodeQL の言語ごとの `analyze` のジョブが2つ赤のときである。このとき、検査のジョブは1回の動かし直しで開始時刻が2つになる。残りのジョブが赤のままなら、検査はまた赤で終わり、このスクリプトは次の呼び出しでその PR の結果を `ready` にする。この場合は、同じ実行に、結論が `failure` でも `cancelled` でもないジョブか、一度動かし直されてまた赤で終わったジョブがあるときにだけ起きる。そのほかの場合は、このスクリプトは、上の、`rerun-failed-jobs` を呼ぶ手順で、赤のジョブをすべて動かし直す
     - 1回の呼び出しで動かし直すジョブを1つだけにするのは、GitHub が、動かし直しを頼んだ実行が終わるまで、その実行の次の動かし直しを受け付けないためである。スクリプトは、残りの検査を、その実行が終わったあとの呼び出しで動かし直す
6. 動かし直しの API が失敗したら、このスクリプトは、`GET repos/{repo}/actions/runs/{run_id}` を読み直す。実行が終わっていないか、回の数(`run_attempt`)が増えていれば、ほかの呼び出しが先に動かし直している。そのときは、このスクリプトは、結果を `wait` にする。そうでなければ GitHub が断ったと数え、`notes` に検査の名前と `gh` のエラーの文を書き、その検査を動かし直せない検査として扱う
7. 1つでも動かし直しを頼んだら、このスクリプトは、結果を `rerun` にする。動かし直す検査がすべて、一度動かし直された検査か、動かし直せない検査なら、結果を `ready` にする

**状態の持ち方**: このスクリプトは状態を持たない。一度動かし直されたかは、毎回 GitHub の検査の記録から読む。そのため、同じ状態で何度呼ばれても、同じ検査を2回動かし直さない。2つの呼び出しが同時に同じ実行を動かし直そうとしても、GitHub は動いている実行の動かし直しを断るので、あとの呼び出しは、動かし直しの API が失敗したあとに実行を読み直す手順6で `wait` になる。

### lib-claude-auto-fix.sh(仕組みのスクリプトが共有する定数と関数)

対応する要件: 2.1, 2.2, 2.8

**役割**: Claude は、このファイルに、3つの定数を足す。関数は足さない。
- `CAF_CHECK_WORKFLOWS`: 必須の検査を持つワークフローの名前の JSON の配列。`["CI Workflow","Guardrails","Dependency Gate","Pre-merge Check","Dependency Review","Terraform","Container Image Vulnerability Scan","CodeQL"]` である
- `CAF_RERUN_WITH_GATED`: 承認を待つ検査を一緒に動かし直さないと動かし直せない必須の検査の名前の JSON の配列。`["dependency-graph-generate","dependency-graph-submit"]` である。ジョブを1つ動かし直すと、GitHub はそのジョブに `needs` で頼るジョブもすべて動かし直す。この2つの検査には、承認を待つ検査 `dependency-cooldown` が `needs` で頼っている
- `CAF_RERUN_NEEDS`: 必須の検査の名前ごとに、その検査のジョブが結論を読む、必須の検査でないジョブの名前の配列を持つ JSON のオブジェクト。`{"backend-test":["backend-go"],"codeql-complete":["analyze","upload"]}` である。CI Workflow の `backend-test` は、`backend-go` に `needs` と `if: always()` で頼り、`backend-go` の結論で自分の結論を決める。CodeQL の `codeql-complete` は、`analyze` と `upload` に同じ形で頼る。`backend-go` と `analyze` と `upload` は、期待一覧に載っていない。`analyze` は言語ごとに分かれるジョブなので、最新の回のジョブの一覧では、`analyze` に「 (」と言語の値が続く名前になる。`claude-auto-fix-dependabot-rerun.sh` は、名前が配列の名前と同じジョブと、配列の名前に「 (」が続く名前のジョブを、検査が結論を読むジョブと数える

3つの定数は、ワークフローのテストが、ワークフローのファイルと期待一覧から作り直した値と突き合わせる。3つの定数を使うスクリプトは、実行のたびにワークフローのファイルを読まない。ランナーの `yq` に、振り分けの処理を頼らないためである。

### claude-auto-fix-dispatch.sh(対象を集めて絞り、対象ごとの実行を起動するスクリプト)

対応する要件: 1.1, 1.2, 1.3, 2.2, 2.3, 2.4, 2.6, 3.1, 3.3, 3.4, 4.1, 4.2, 4.3, 6.1, 6.2

**役割**: Claude は、このスクリプトに、形 `dependabot` と、2つの関数を足す。どの形でも、Claude を動かすかどうかの絞り込みは、今の関数 `consider` に任せる。

**呼び出し方**: `claude-auto-fix-dispatch.sh <trigger|manual|retry|dependabot>`。形 `dependabot` では、このスクリプトは、環境変数 `TRIGGER_WORKFLOW` と `TRIGGER_RUN_ID` を読まない。

**関数 `pass_dependabot <reason> <決まりの2を掛けるか>`**:
1. `check-audit-dependabot-stuck.sh` を、今の `collect_stuck` と同じく `STUCK_JSON_OUT` を付けて呼ぶ。終わり方が0か1でなければ、`::error::` の行を出して、この処理を終える
2. `claude-auto-fix-dependabot-rerun.sh` に、期待一覧と止まった PR の一覧を渡す
3. PR ごとの結果を、実行のまとめ(`GITHUB_STEP_SUMMARY`)に1行ずつ書く。書く文は、結果ごとに次のとおりである。`notes` の文は、行のあとに続けて書く
   - `rerun`: 「検査を動かし直した: dependabot <番号>(<検査の名前>)」
   - `ready`: 「動かし直しを終えた: dependabot <番号>」。`pass_dependabot` は、この行を、結果が `ready` の PR について `consider` を呼ぶ手順4より前に書く
   - `wait`: 「起動しなかった: dependabot <番号>(必須の検査が動いているので、終わるのを待つ)」
   - `head-moved`: 「起動しなかった: dependabot <番号>(head のコミットが変わったので、新しいコミットの検査を待つ)」
   - `error`: `::error::` の行を出し、まとめに「起動しなかった: dependabot <番号>(検査の記録を読めない)」と書く
4. 結果が `ready` の PR について、今の `collect_stuck` と同じく `fixable_red_checks` で直しても緑にならない検査を除く。残りが無ければ、今と同じく「赤の検査が、直しても緑にならない5つの検査だけ」と書いて起動しない。残りがあれば、`consider dependabot <番号> <検査> "" <reason> <決まりの2を掛けるか>` を呼ぶ。`consider` は、起動したときも起動しなかったときも、今と同じく理由をまとめに書く

動かし直した検査がすべて緑で終わり、承認を待つ検査のほかに赤の必須の検査が残っていない PR は、止まった PR の一覧に入らないので、`pass_dependabot` はその PR について何もしない。

`pass_dependabot` は、鍵の取り替えを求める Issue が開いていても、止まった PR を調べ、検査を動かし直し、結果をまとめに書く手順1から3を行う。`consider` の今の決まりが決めるのは、Claude を動かすかどうかだけである。鍵の取り替えを求める Issue が開いている間は、`consider` は、鍵を確かめる1つの対象のほかは起動しない。

**関数 `dependabot_merged <番号>`**: `consider` は、種類 `dependabot` で入力 `pr` を持たない対象を起動する前に、この関数を呼ぶ。この関数は、`GET repos/{repo}/pulls/{番号}` で Dependabot の PR の今の head のコミットを読み、`GET repos/{repo}/pulls?state=closed&head=<owner>:fix/claude-auto-fix-dependabot-pr-<番号>` で、閉じた Claude の変更の PR を読む。次の4つがすべて成り立つ PR があれば、`consider` は「同じ head のコミットの Claude の変更の PR がマージされている」と書いて起動しない。
- `merged_at` が空でない
- head のブランチがこのリポジトリのブランチである
- ラベル `claude-auto-fix` を持つ
- 本文に、行 `<!-- claude-auto-fix-dependabot-head sha=<Dependabot の PR の今の head の SHA> -->` がある

`consider` は、この判定を、形によらず掛ける。所有者の手での起動の形 `manual` でも掛ける。読めなかったときは、`::error::` の行を出して起動しない。

**形ごとの動き**:
- `dependabot`: `pass_dependabot trigger yes` を呼ぶ
- `trigger` の Audit Weekly: 今の `own_trigger_run` で実行を確かめたあと、今と同じく `collect_codeql trigger yes` を呼び、`collect_stuck trigger yes` の代わりに `pass_dependabot trigger yes` を呼ぶ
- `retry`: 今の動かし直しの処理のあとに、必ず `pass_dependabot retry yes` を呼ぶ。鍵の取り替えを求める Issue が閉じてから25時間のうちの集め直しからは `collect_stuck` を外す。`pass_dependabot` が毎回止まった PR を調べるので、集め直しで重ねて調べないためである。鍵の取り替えを求める Issue が開いているときは、次のとおりにする
  - 待っているか動いているか今日すでにある対象ごとの実行があるときは、今と同じく何も起動しないが、`pass_dependabot retry yes` を呼んで検査の動かし直しだけを行う
  - 結果が key の対象があるときは、今と同じくその中から鍵を確かめる1つを選ぶ。そのあと、鍵を確かめる1つの起動の枠を閉じて(`PROBE_SLOT=no`)、`pass_dependabot retry yes` を呼んで検査の動かし直しだけを行う
  - 結果が key の対象が無いときは、今の4つの集め方の `collect_stuck retry yes` を `pass_dependabot retry yes` に替える
- `manual`: 今と同じく `collect_stuck manual no` を呼ぶ。検査を動かし直さず、動いている検査を待たない
- 振り分けのスクリプトが、鍵の取り替えを求める Issue が開いているときに、今と同じく何も起動せずに終わるのは、形 `manual` と、週次監査のほかの形 `trigger` のときだけである。形 `dependabot` と週次監査の形 `trigger` では、早く終わらずに `pass_dependabot` で検査の動かし直しだけを行う。週次監査の形 `trigger` では、このとき `collect_codeql` を呼ばない

### claude-auto-fix-prepare.sh、claude-auto-fix-target.yaml、claude-auto-fix-ship.sh(対象ごとの実行のワークフローと、その中で動く準備のスクリプトと PR を作るスクリプト)

対応する要件: 3.4, 4.2

**役割**: この3つのファイルは、種類 `dependabot` の Claude の変更の PR の本文に、Claude が直した Dependabot の PR の head のコミットの SHA を残す。振り分けのスクリプトの関数 `dependabot_merged` が、本文に残した SHA の行を読む。Claude は、3つのファイルのほかの動きを変えない。
- `claude-auto-fix-prepare.sh`: 今の出力の行(`main_sha` など)のあとに、`MERGE_HEAD` が空でなければ `merge_head=<MERGE_HEAD>` を出す。`MERGE_HEAD` は、今と同じく、種類 `dependabot` で reason が `red-check` でないときに、止まった PR の一覧の SHA から決まる
- `claude-auto-fix-target.yaml`: prepare ジョブの `outputs` に `merge_head: ${{ steps.prepare.outputs.merge_head }}` を足し、Ship の手順の `env` に `CAF_MERGE_HEAD: ${{ needs.prepare.outputs.merge_head }}` を足す
- `claude-auto-fix-ship.sh`: 関数 `write_body` で、種類が `dependabot` で `CAF_MERGE_HEAD` が空でないとき、今の目印の行 `claude-auto-fix-pr` のあとに、`marker_line dependabot-head "sha=${CAF_MERGE_HEAD}"` の行を足す。`CAF_MERGE_HEAD` が SHA の形でなければ、PR を作らずに失敗する。sweep のスクリプトは目印の行を `^<!-- claude-auto-fix-pr kind=… key=… -->$` の形でだけ読むので、足した行の影響を受けない

### README.md と 監査手順.md(所有者が読む文書)

対応する要件: 6.2

**役割**: Claude は、README のワークフローの一覧の表の `claude-auto-fix.yaml` の行のきっかけの欄に、必須の検査の8つのワークフローの完了を足し、このきっかけで動くのは Dependabot のブランチのプルリクエストの実行のときだけであることを書く。Claude は、同じ行の説明の欄に、赤の検査を1回動かし直してから Claude を動かすことを足す。手順書 `doc/開発フロー/監査手順.md` の「Dependabot のPRが赤いとき」の節に、仕組みが赤の検査を1回動かし直し、また赤なら1時間ほどで Claude を動かすことと、仕組みが PR ごとに何をしたかを、Actions の画面の Claude Auto Fix の実行のまとめで読めることを書く。

## データの形

- 新しいスクリプトの出力: PR ごとに1行の JSON。形は、部品の節の「claude-auto-fix-dependabot-rerun.sh」の呼び出し方の欄のとおりである。振り分けのスクリプトは、`number` が正の整数、`sha` が40文字の16進数、`action` が5つのどれか、`notes` が文字列の配列であることを確かめてから使う。形が違う行は `error` と同じに扱う
- Claude の変更の PR の本文の新しい目印: `<!-- claude-auto-fix-dependabot-head sha=<40文字の16進数> -->`。目印は `marker_line` で作るので、名前と欄の形は今の目印の決まりに従う

## 失敗したときの扱い

- 検査の記録を読めないとき: 新しいスクリプトがその PR を `error` にする。振り分けのスクリプトは、`::error::` の行を出してジョブを失敗にする。その PR について Claude を動かさない。新しいスクリプトは、次の `workflow_run` か1時間ごとの定期実行で、その PR の検査の記録を読み直す
- GitHub が動かし直しを断ったとき: 新しいスクリプトが、断った理由を `notes` に書き、その検査を動かし直せない検査として扱う。ほかに動かし直す検査が無く、必須の検査がすべて終わっていれば、新しいスクリプトは、同じ呼び出しで `ready` を返す。そのときは、振り分けのスクリプトが Claude を動かす。GitHub が断る主な理由は、実行から30日を過ぎたことと、1つの実行の動かし直しが50回を超えたことである
- 同じ PR について Claude が2回起動されそうなとき: 1時間ごとの定期実行と `workflow_run` の実行が同時に `consider` に進むことがある。今の決まりのとおり、対象ごとの実行は、同じ PR の組 `claude-auto-fix-target-dependabot-<番号>` で1つずつ動く。2つ目の実行の準備のスクリプトは、1つ目が作った Claude の変更の PR を見つけて止まる(`claude-pr-open`)
- 古いコミットの実行の動かし直しが、今の head のコミットの実行を取り消すおそれ: 新しいスクリプトは、頼む直前に PR の head のコミットを読み直し、実行の `head_sha` も確かめる。それでも、読み直しと頼む間に Dependabot が head を変えたときは、同じ組で取り消しの設定を持つワークフロー(CI Workflow など)の新しい実行が取り消されることがある。取り消された実行は、次の `workflow_run` の起動で、新しい head のコミットの赤の検査として1回動かし直される

## テストの方針

- 単体テスト `test-claude-auto-fix-dependabot-rerun.sh` は、新しいスクリプトのテストである。このテストの偽の `gh` は、ファイルに置いた検査の記録と実行とジョブを返し、頼まれた書き込みの API を記録する。このテストは、新しいスクリプトが次のとおり動くことを確かめる
  - 動いている検査の記録か、終わっていない検査の実行があれば `wait` を返し、動かし直しの API を呼ばない(要件2の4)
  - 同じ実行の同じ名前の検査の記録が2つの違う開始時刻を持てば、その検査を動かし直さずに `ready` を返す。開始時刻が1つだけなら `rerun-failed-jobs` を呼んで `rerun` を返す(要件2の1、2の5)
  - 承認を待つ検査が赤の実行では、ジョブ1つの動かし直しを、最新の回のジョブの ID で1つだけ呼ぶ。赤の承認を待つ検査と `dependency-cooldown` を動かし直す検査に入れない(要件2の1、2の8)
  - 動かし直す検査のジョブの結論が `timed_out` の実行では、`rerun-failed-jobs` を呼ばずに、そのジョブの動かし直しを最新の回のジョブの ID で1つだけ呼ぶ(要件2の1、3の2)
  - `backend-go` と `backend-test` が `failure` で赤の実行では、`rerun-failed-jobs` を呼ぶ。`analyze (go)` と `codeql-complete` が `failure` で赤の実行でも、`rerun-failed-jobs` を呼ぶ(要件2の1、2の2)
  - 同じ実行で、`frontend-test` が `timed_out` で、`backend-go` と `backend-test` が `failure` の場合を、2回の呼び出しで確かめる。1回目の呼び出しは `frontend-test` を ID で動かし直す。`frontend-test` がまた赤で終わったあと、2回目の呼び出しは、`backend-test` ではなく `backend-go` を ID で動かし直す(要件2の1、2の2)
  - 同じ実行に赤のジョブ A と B がある場合を、2回の呼び出しで確かめる。1回目の呼び出しが A を ID で動かし直し、A がまた赤で終わったあと、2回目の呼び出しは、`rerun-failed-jobs` を呼ばずに、B の動かし直しを最新の回のジョブの ID で1つだけ呼ぶ。所有者が A だけを先に動かし直していたときも、同じく B だけを ID で動かし直す(要件2の1、2の5)
  - 名前が `CAF_RERUN_WITH_GATED` に載る検査は動かし直さず、`notes` に理由を書く(要件2の6)
  - 動かし直しの API が失敗し、実行が終わったままで回の数が増えていなければ、`notes` に `gh` のエラーの文を書いて `ready` を返す。実行が動いていれば `wait` を返す(要件2の6)
  - 頼む直前に読んだ PR の head のコミットが変わっていれば、何も呼ばずに `head-moved` を返す。実行の `head_sha` が PR の head と違えば、その実行を動かし直さない(要件2の7、5の3)
  - 偽の `gh` の記録に、取り消し(`cancel`)の API、PR を閉じる API、コメントの API が1つも無い(要件5の1、5の2)
- 結合テスト `test-claude-auto-fix-dispatch.sh` は、振り分けのスクリプトのテストである。このテストは、今と同じく、偽の `gh` と本物の `check-audit-dependabot-stuck.sh` を使う。このテストは、振り分けのスクリプトが次のとおり動くことを確かめる
  - 形 `dependabot` で、`ready` の PR だけ対象ごとの実行を起動し、`rerun` と `wait` の PR では起動しない。まとめに PR ごとの行がある(要件1の1、2の3、6の1)
  - 週次監査の形 `trigger` と1時間ごとの形 `retry` でも、一度も動かし直されていない検査を先に動かし直し、Claude を起動しない(要件1の3、4の1)
  - `ready` の PR のまとめの行に、`notes` の文がある。GitHub が断ったときの `gh` のエラーの文と、`CAF_RERUN_WITH_GATED` の検査を動かし直さない理由の両方の場合を確かめる(要件2の6、6の1)
  - 形 `manual` では、動かし直しの API を呼ばずに起動する(要件4の2)
  - 鍵の取り替えを求める Issue が開いているとき、形 `dependabot` で動かし直しの API を呼び、対象ごとの実行を起動しない(要件3の3、4の3)
  - マージされた Claude の変更の PR の本文の目印の SHA が今の head と同じなら、形 `dependabot` でも形 `manual` でも起動しない。SHA が違えば起動する(要件3の4)
  - 赤の検査が直しても緑にならない検査だけの `ready` の PR では起動しない(要件3の1)
- ワークフローのテスト `test-claude-auto-fix-workflows.sh`
  - `workflow_run` の一覧が、今の4つと `CAF_CHECK_WORKFLOWS` を合わせたものと同じである
  - `CAF_CHECK_WORKFLOWS` が、`on.pull_request` を持つワークフローのうち、期待一覧の `state` が `active` の検査をジョブの名前(名前が無ければジョブの ID)に持つワークフローの名前と同じである(要件1の1)
  - `CAF_RERUN_WITH_GATED` が、承認を待たない必須の検査のジョブのうち、`needs` をたどった先で承認を待つ検査のジョブに頼られるジョブの名前と同じである(要件2の8)
  - テストは、承認を待たない必須の検査のジョブのうち、`if` が `always()` を含むジョブを選ぶ。テストは、選んだジョブごとに、そのジョブの `needs` に挙げたジョブから、そのジョブの中で `needs.<ジョブの ID>.result` として結論を読まれ、期待一覧に名前(名前が無ければジョブの ID)が無いジョブを集める。`CAF_RERUN_NEEDS` は、テストが集めたものと同じである。当たるジョブが無い検査は、オブジェクトに載せない(要件2の1、2の2)
    - `container-scan` と `container-scan-script-tests` は、期待一覧に無いジョブ `detect-container-scan-changes` に頼るが、`if` が `always()` を含まず `!cancelled()` で動き、自分の検査の結果で結論を決めるので、オブジェクトに載らない
  - テストは、run-branch ジョブの `if` を、`workflow_run` の名前、`head_repository`、`head_branch`、`event` の組み合わせごとに評価し、fork のブランチと Dependabot でないブランチと `push` の実行で run-branch ジョブが飛ばされることを確かめる(要件5の4)
    - 評価には、今のジョブの `if` を jq の式に直す関数 `runs` を使う。`runs` に、`contains(fromJSON('<JSON の配列>'), <式>)` を、配列の要素のどれかが式の値と同じかを調べる jq の式に直す決まりと、`startsWith(<式>, '<文字列>')` を jq の `startswith` に直す決まりを足す
    - ほかの関数と、`=` の付かない `!` は、今と同じく読めないとして失敗にする
    - きっかけの文脈を作る関数 `wr` には、`head_repository.full_name` と `head_branch` と `event` と `github.repository` を足す
    - Claude は、今の「run-branch ジョブが if を持たない」の場合で確認していることを、「run-branch ジョブの `if` がこの設計の式と同じ」に替え、同じ場合で権限と checkout とテストの手順と打ち切りの時間と、ジョブの `env` に秘密の値が無いことを確認することは残す
  - dispatch ジョブの手順は、今の4つのきっかけのワークフローの終わりでは `trigger` を、ほかの `workflow_run` では `dependabot` を引数にする
  - 同時実行の組の `group` の式の文字列は、この設計の式と同じである。同時実行の組の `cancel-in-progress` は `false` である。同時実行の組の式は `!` と `format` を使い、関数 `runs` では読めない。そのため、テストは、この式を評価せずに文字列で確かめる。今の「同時実行の組が無い」の場合は、この場合に替える
- そのほかのテスト: 次の3つのテストのファイルが、それぞれ次のことを確かめる。`test-lib-claude-auto-fix.sh` は、`CAF_CHECK_WORKFLOWS` と `CAF_RERUN_WITH_GATED` が文字列の JSON の配列であり、`CAF_RERUN_NEEDS` の値がどれも文字列の JSON の配列であることを確かめる。`test-claude-auto-fix-prepare.sh` は、`merge_head` の出力を確かめる。`test-claude-auto-fix-ship.sh` は、本文の目印の行と、SHA の形が違うときに失敗することを確かめる
- 新しいスクリプトとテストは、`docker run` でフォルダをコンテナに見せず、CPU の種類で配布物を選ばない。そのため、`.github/CLAUDE.md` の「CI で動くスクリプトを手元で確かめる」の、ランナーの CPU の確認と、Linux のファイルの権限の確認は、どちらも当てはまらない。Claude は、テストを、実装する PC のシェル(Windows では Git Bash)と、ランナーと同じ x86_64 の Linux のコンテナ(`ubuntu-24.04` のランナーに合わせる)で流す
- どのテストのファイルも、環境変数 `KP_TEST_CASE` に場合の名前が入っていれば、その名前の場合だけを流す。Claude は、新しいテストのファイルも、今のテストのファイルと同じ形で作る
- 実機での確認: PR をマージしたあとに Dependabot の PR が赤くなったとき、所有者は Actions の画面で Claude Auto Fix の実行のまとめを読み、動かし直した行と、起動した行を確かめる。この確認は、テストでは代わりにできない、GitHub が実際に `workflow_run` を送るかどうかを見るためのものである

## 安全

- 公開のリポジトリなので、誰でも fork から PR を出せる。run-branch ジョブの `if` は、`head_repository.full_name` がこのリポジトリでない実行を飛ばす。fork の PR のブランチ名を `dependabot/` で始めても、仕組みは動かない
- 仕組みは、きっかけのイベントの中身(PR の番号、ブランチ名、題名)を、調べる PR を選ぶ材料にしない。調べる PR は、`check-audit-dependabot-stuck.sh` が、作成者が `dependabot[bot]` の開いている PR から選ぶ。そのため、利用者が書いた PR、Issue、コメントは、検査の動かし直しも Claude の起動も起こさない
- 動かし直した実行は、元の実行を起こした人の権限で動く。Dependabot の PR の実行を動かし直しても、その実行に秘密の値は渡らない
- dispatch ジョブは、今と同じく `GITHUB_TOKEN` だけを使い、Claude の鍵と bot の PAT を持たない
- 仕組みは、実行の取り消し、Dependabot の PR を閉じること、Dependabot へのコマンド、Dependabot の PR への push をしない。新しいスクリプトのテストが、偽の `gh` に頼まれた API の一覧でこれを確かめる
