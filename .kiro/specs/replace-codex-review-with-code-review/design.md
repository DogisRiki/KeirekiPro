# 設計

## 概要

この設計は、2026-08-14 から止めている Codex の審査の仕組みを、リポジトリから取り除く。取り除くのは、PR ごとに Codex を動かすワークフローと、Codex CLI を確かめて CI に入れる処理と、指摘に対応するスキルと、Codex の審査だけが使っていた処理である。Claude は、CI の道具の版を上げる仕組みと、署名で版を確かめる仕組みと、部品の版の一覧と、脆弱性の見張りを、Node.js と Trivy と Terraform の3つの道具だけを扱う形にする。

あわせて、この設計は、`/ship-it` の手順1の最後に「出荷の前の審査」の段を足す。段の中身は「ship-it の SKILL.md」の部品の節に書く。spec 無しで進めた変更も、これで、テストと静的解析のほかに差分を見る段階を通ってから PR になる。

Claude は、文書と手順の記述のうち、消した仕組みを指す文を、消すか、残る仕組みの文に書き直す。GitHub の ruleset と変数と秘密は所有者が変えるので、Claude は、この変更の PR の出荷の途中とマージのあとに、手順を所有者に示す。Codex の審査に関わる Issue は、Claude がコメントを書き、閉じるか本文を書き換える。

## 作るものと作らないもの

### 作るもの

- `/ship-it` の手順1に足す「出荷の前の審査」の段と、PR の本文に置く `## /code-review の結果` の節の形
- Codex の審査の仕組みのファイルと、Codex の審査だけが使っていた処理のファイルの削除
- 期待一覧、ラベルの一覧、カナリアの PR の作成と判定、Issue ごとの作業の集計から、Codex の審査に関わる項目を外す変更
- CI の道具の版を上げる仕組み、署名で版を確かめる仕組み、部品の版の一覧、脆弱性の見張りから、Codex CLI を外す変更
- `.kiro/specs/` の外の、Codex の審査と Codex CLI を指す記述の削除と書き直し。書き方の決まりの例の題材の差し替えを含む
- この変更の PR の本文に書く、マージのあとに行う作業の一覧と、所有者に示す ruleset と変数と秘密の手順

### 作らないもの

- Claude は、`.kiro/specs/` の下のファイルを変えない
- Claude は、`REVIEW.md` を変えない。`REVIEW.md` は、`/code-review` の報告の言葉などを決めたファイルで、この変更の前から `/code-review` のためにある
- Claude は、`/code-review` を必須の検査にも CI のジョブにもしない。審査は `/ship-it` の中で Claude が1回呼ぶだけで、CI の検査の一覧は増えない
- Claude は、spec-review の審査役(Fable か Opus)を「別のAI」と書いた記述を変えない。この記述は、Codex の審査のことではないためである。この記述があるのは、README の367-369行と446行である
- Claude は、道具の名前を決め打ちにしない一般の処理を残す。`collect-inventory.sh` の npm の型の処理、`lib-ci-tool-versions.sh` の npx の行の読み取り、`check-ci-tool-release-age.sh` と `check-ci-tool-placement.sh` の `tools` の読み方、期待一覧の `paused` の扱い、カナリアの停止中の扱いがこれに当たる
- Claude は、過去の PR のコメントと、閉じた Issue と、git の履歴と、GitHub に出した過去の集計を書き換えない
- ruleset、リポジトリの変数と秘密、OpenAI の API キーを Claude が自分で変えることはしない
- Claude は、1回きりの作業を、スキルやスクリプトに入れない。この変更の1回きりの作業は、ruleset の手順の提示と、Issue の操作である

## 使う既存の仕組み

- Claude Code に組み込まれた `/code-review`。Claude は Skill の道具で `code-review` を呼ぶ。`/ship-it` を動かす開発者は、`/code-review` を別に入れる作業をしない
- `/ship-it` の手順1の `/verify-all` と、push の前の3つのスクリプト(`pre-push-ci-checks.sh` `pre-push-dependency-review.sh` `pre-push-dependency-cooldown.sh`)。Claude は、審査の指摘を直したあとの流し直しに、これらを使う
- Guardrails の、`.github/` か `.claude/` を変えた PR で2つのフォルダの下のシェルのテストをすべて流すステップ(#1068)。消したテストは流れなくなり、直したテストはこのステップで流れる
- ラベルを合わせるワークフロー `sync-labels.yaml`。`sync-labels.yaml` は、`labels.json` から外したラベルを GitHub から消す
- `/ship-it` の手順7の見届け(`wait-checks.sh` と `wait-approval.sh`)
- 依存の向きの制約: `/ship-it` は `/code-review` を呼ぶが、`/code-review` の設定(`REVIEW.md`)は `/ship-it` の手順を前提にしない

## 設計を見直すきっかけ

- `/code-review` の引数の形が Claude Code の更新で変わったとき。引数の形とは、重さの名前と、対象の書き方 `<リモート>/<ブランチ>...HEAD plus uncommitted changes` である
- `/code-review` が結果を返す形が変わったとき。結果を返す形とは、結果をその場で返すか、裏で動いて知らせるかである
- CI に npm のレジストリから配る道具を足すとき。この変更で、Claude は、版を上げる処理と、署名で版を確かめる処理から、npm のレジストリを読む処理を消す。そのため、その道具を足すときは、npm のレジストリを読む処理も足し直す必要がある
- 必須の検査の期待一覧か ruleset の検査を足すか外すとき。そのときは、`.github/CLAUDE.md` の「期待一覧を変えるとき」に挙げた、期待一覧を読む3本のテストの見本の値も合わせて直す
- Issue ごとの作業の集計の行を足すか外すとき。`report.pl` と `github.pl` の行の名前と形の検査をそろえる
- カナリアの種類を足すか外すとき。作成と判定の両方の種類の一覧と、「5件」の数を書いた文書をそろえる

## プロジェクトの決まりを守っているか

- 品質チェックの設定: この変更は、所有者が Issue #1080 で決めたとおり、ゲート設定ファイルの `.github/` と `.claude/` を変える。`.github/` で変えるのは、ワークフロー、スクリプト、期待一覧、ラベルの一覧、版の一覧である。`.claude/` で変えるのは、スキル、スクリプト、補助役の定義である。この変更の PR は、CODEOWNERS と escape-hatch が所有者の承認を求めるので、所有者の承認を受けるまでマージされない。テストのファイルを消し、テストの期待の値を替えるので、PR の本文に `Test-Change-Justification:` の行を書く。品質チェックが何を調べるかは、Codex の審査の検査を除いて変えない
- 使う外部の機能がこのリポジトリで使えるか: `/code-review` は Claude Code に組み込まれたスキルである。Claude は、2026-12-05 に、Claude Code 2.1.332 の実行ファイルの文字列で、`/code-review` の重さと対象の引数と、まだコミットしていない変更を含める書き方を確かめた。Claude は、同じ日に、この spec の作業フォルダで、Skill の道具から `code-review` を引数 `low origin/main...HEAD plus uncommitted changes` で呼んだ。Claude は、そのとき、`code-review` のスキルの手順が読み込まれ、`code-review` が差分を読み、`ReportFindings` で指摘を返すことを確かめた。`/code-review` の動きは、リポジトリの種類や GitHub のプランに左右されない
- 新しいライブラリの追加: 足さない
- 関係のない項目: backend のコードを置く層、frontend の機能ごとの境界、frontend の状態の持ち方、データベースの表の形

## 全体の構成

```mermaid
flowchart LR
    subgraph ship[出荷の手順]
        ship_it[ship-it の SKILL.md] --> code_review[code-review のスキル]
        ship_it --> verify_all[verify-all と push の前の3つのスクリプト]
    end
    subgraph tools[CI の道具の版]
        versions[ci-tool-versions.json の node trivy terraform] --> update[ci-tool-version-update.sh]
        update --> releases[lib-ci-tool-releases.sh]
        versions --> age[check-ci-tool-release-age.sh]
        age --> install[install-verified の3つのスクリプト]
        fast[ci-tool-fast-update のスキル] --> verify_tool[verify-ci-tool.sh]
        verify_tool --> signers[trusted-signers.json]
    end
    subgraph watch[部品の版の一覧と脆弱性の見張り]
        targets[inventory-targets.json] --> collect[collect-inventory.sh]
        inventory[inventory.pl] --> vuln[vuln-watch.pl]
    end
    subgraph gates[検査の一覧と監査]
        required[required-checks.json] --> skipped[check-audit-skipped-required.sh]
        required --> canary_check[check-canary-results.sh]
        canary_make[create-canary-prs.sh] --> canary_check
    end
```

図は、この変更のあとに残る仕組みだけを描く。Codex の審査のワークフロー、`verified-codex` のアクション、`install-verified-codex.sh`、`extract-decided-method.sh`、`review-loop` のスキルは図に無い。

この変更は、新しい部品を作らない。Claude は、審査に Claude Code の `/code-review` をそのまま使い、`/ship-it` の手順の中で呼ぶ。Claude は、手順の番号を変えない。フック `check-ship-watch-before-stop.sh` の文と、手順8の「手順1から出荷し直す」が、手順の番号を参照しているためである。

消す処理は、道具の名前と検査の名前で分かれた枝だけにする。Claude は、道具を並べた `case` と `for` の並びから `codex` を外し、Codex CLI のためだけにある処理(npm のレジストリの応答の写し、npm の tgz のハッシュ)を消す。

**使う技術**:
- 出荷の手順: Claude Code の組み込みのスキル `code-review`。Claude は Skill の道具で呼ぶ。Claude は、Claude Code 2.1.332 で、Skill の道具から `code-review` を呼べることを 2026-12-05 に確かめた
- CI: GitHub Actions のワークフロー、bash のスクリプト、perl(JSON::PP)のスクリプト、`gh`、`jq`。どれもこの変更の前から使っている
- テスト: bash のテストのファイルを、`.github/CLAUDE.md` の形の `alpine:3` のコンテナで流す。Claude は、shellcheck を `koalaman/shellcheck:v0.11.0` のイメージで流す

## ファイルの構成

Claude が新しく作るファイルは無い。

Claude が消すファイル:

- `.github/workflows/codex-review.yml`: PR ごとに Codex の審査を動かすワークフロー
- `.github/actions/verified-codex/action.yml`: Codex CLI を来歴を確かめてから入れるアクション
- `.github/scripts/install-verified-codex.sh` と `.github/scripts/tests/test-install-verified-codex.sh`: Codex CLI を確かめて入れる処理とそのテスト
- `.github/scripts/extract-decided-method.sh` と `.github/scripts/tests/test-extract-decided-method.sh`: Issue の本文から「決めた方式」の節を抜き出す処理とそのテスト
- `.claude/skills/review-loop/SKILL.md`: Codex の審査の指摘に対応するスキル

Claude が変えるファイル(出荷の手順):

- `.claude/skills/ship-it/SKILL.md`: 手順1に「出荷の前の審査」の段を足す。手順5に `## /code-review の結果` の節を足す。Codex の審査と `/review-loop` を指す文を書き直す。報告の形に審査の行を足す

Claude が変えるファイル(Codex の審査の仕組みの名残):

- `.github/workflows/guardrails.yaml`: Codex CLI を入れるスクリプトのテストのステップ(130-133行)を消し、71行のコメントから Codex CLI を外す
- `.github/scripts/tests/test-claude-auto-fix-workflows.sh`: 偽のスクリプトに替えるファイルの一覧(367-369行)から、369行の `install-verified-codex.sh` を外す
- `.github/audit/required-checks.json`: `codex-review` の項目(10-17行)を消す
- `.github/scripts/check-audit-skipped-required.sh`: 34行の説明の例を、検査の名前を挙げない文に替える
- `.github/scripts/tests/test-check-audit-skipped-required.sh`、`test-check-audit-dependabot-stuck.sh`、`test-claude-auto-fix-sweep.sh`、`test-lib-claude-auto-fix.sh`: 見本の値の `codex-review` を、実在しない一般の検査の名前に替える
- `.github/labels.json` と `.github/scripts/tests/test-sync-labels.sh`: `codex-overruled` のラベルを消す
- `.github/scripts/create-canary-prs.sh`、`.github/scripts/check-canary-results.sh`、`.github/scripts/tests/test-check-canary-results.sh`、`.github/workflows/canary.yaml`、`.github/workflows/canary-verify.yaml`: `known-bug` の種類を消し、6種を5種にする
- `.claude/scripts/usage/report.pl`、`.claude/scripts/usage/github.pl`、`.claude/scripts/usage/tests/test-report.sh`、`.claude/scripts/usage/tests/test-github.sh`: 集計の2つの行と、それを数える処理を消す
- `.claude/scripts/usage/usage-config.json`: スキルの分類から `review-loop` を消す

Claude が変えるファイル(CI の道具の版):

- `.github/ci-tool-versions.json`、`.github/scripts/lib-ci-tool-releases.sh`、`.github/scripts/ci-tool-version-update.sh`、`.github/workflows/ci-tool-version-update.yaml`、`.github/workflows/claude-auto-fix-target.yaml`、`.github/workflows/dependency-review.yaml`: 道具の一覧と分岐から Codex CLI を外す
- `.github/scripts/tests/test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh`、`test-lib-ci-tool-versions.sh`: Codex CLI だけを確かめる場合を消し、見本の道具を残る道具か一般の名前に替える
- `.github/scripts/check-ci-tool-release-age.sh`、`.github/scripts/check-ci-tool-placement.sh`、`.github/scripts/tests/test-check-ci-tool-release-age.sh`、`.github/scripts/tests/test-check-ci-tool-placement.sh`: 説明と出力の文と、テストの期待の文の「4つの道具」を「3つの道具」にする
- `.claude/scripts/ci-tool-signature/verify-ci-tool.sh`、`trusted-signers.json`、`test-verify-ci-tool.sh`: Codex CLI を確かめる処理と、その信頼する署名した者と、そのテストを消す
- `.claude/skills/ci-tool-fast-update/SKILL.md`: 道具の一覧から Codex CLI を外す
- `.github/audit/inventory-targets.json`、`.github/scripts/collect-inventory.sh`、`.github/scripts/tests/test-collect-inventory.sh`: Codex CLI の対象を消し、npm の型の見本を一般の部品に替える
- `.claude/scripts/vuln-watch/inventory.pl`、`vuln-watch.pl`、`tests/test-inventory.sh`、`tests/test-vuln-watch.sh`、`tests/fixtures/test-inventory/actions/setup-tool/action.yml`、`tests/fixtures/test-inventory/workflows/review.yml`、`tests/fixtures/test-vuln-watch/make-large.pl`: Codex CLI の版の読み取りと、材料に残す鍵と、見本を直す

Claude が変えるファイル(文書と手順の記述):

- `CLAUDE.md`、`README.md`、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md`、`doc/開発フロー/基盤構築手順.md`、`doc/開発フロー/監査手順.md`
- `.claude/agents/spec-reviewer.md`、`.claude/loop.md`、`.claude/skills/file-issue/SKILL.md`、`.claude/skills/kiro-spec-init/SKILL.md`、`.claude/skills/retrospective/SKILL.md`、`.claude/skills/spec-review/rules/requirements.md`
- `.kiro/settings/rules/owner-writing.md`、`.kiro/settings/rules/owner-writing-examples.md`

リポジトリの外に書くもの:

- この変更の PR の本文: マージのあとに行う作業の一覧と、`## /code-review の結果` の節
- Issue #161、#341、#696、#1080 のコメントと、#696 の本文

## 処理の流れ

```mermaid
flowchart TD
    start[手順1の verify と push の前の3つのスクリプトが通った] --> list_pr[開いた PR があるかを gh pr list で読む]
    list_pr -->|開いた PR がある| skip[審査を飛ばし 報告に書く]
    list_pr -->|開いた PR が無い| fetch[git fetch origin main]
    list_pr -->|3回続けて読めない| stop[PR を作らずに止まり 出力を所有者に示す]
    fetch --> review[code-review を low で呼ぶ]
    review -->|結果を返さずに終わった| stop
    review -->|結果が返った| decide[指摘ごとに直すかを決める]
    decide --> note[節の文を scratchpad に書く]
    note -->|直した指摘がある| rerun[verify と3つのスクリプトを流し直す]
    note -->|直した指摘が無い| next[手順2に進む]
    rerun --> next
    skip --> next
```

- 流し直しで FAIL が出たときは、Claude は、手順1の verify の決まりのとおりに直して流し直す
- 審査を飛ばしたときは、Claude は手順5で PR を作らない。開いた PR があるブランチでは、`/ship-it` はコミットと push だけを行い、PR の本文は変えない
- Claude が節の文を scratchpad に書くのは、流し直しの途中で会話が要約されても、Claude が手順5で節の文を PR の本文に写せるようにするためである

## 部品

### ship-it の SKILL.md(出荷の手順のスキル)

対応する要件: 1.3, 6.1, 6.2, 6.3, 6.4, 6.5, 6.6

**役割**: このスキルは、手順1の最後(`pre-push-dependency-cooldown.sh` の段のあと、手順2の前)に、「出荷の前の審査」の段を持つ。Claude は、この段で、PR がまだ無いときに `/code-review` を1回呼び、指摘の扱いを決め、結果を PR の本文の節にする。Claude は、この段で、PR を作ったあとのコミットと、`/ship-it` を通らない PR とコミットを審査しない。審査の指摘を Claude が直す範囲は、`/code-review` が審査した差分にある不具合に限る。

**いつ動くか**: Claude は、手順1の `/verify-all` と3つのスクリプトがすべて通ったあとに、この段を始める。

- Claude は、`git branch --show-current` を単独のコマンドとして実行し、ブランチ名を読む
- Claude は、`gh pr list --head <ブランチ名> --state open --json number --jq length` を単独のコマンドとして実行する。`0` なら審査を動かす。`1` 以上なら審査を飛ばし、報告の審査の行に「開いた PR があるので動かさなかった」と書く。マージされずに閉じた PR しか無いブランチでは、このコマンドが `0` を返すので、Claude は審査を動かす。手順5で新しい PR を作るためである
- `gh pr list` が失敗したときは、Claude は60秒待って読み直す。続けて3回失敗したら、Claude はコミットも push もせずに止まり、出力を所有者に示す。PR があるかを読めないまま進めると、審査を飛ばした PR を作るおそれがあるためである

**使う部品**: このスキルは、差分を審査するために、Claude Code の組み込みのスキル `code-review` を使う。このスキルは、指摘を直したあとの流し直しに、`/verify-all` と3つの push の前のスクリプトを使う。このスキルは、節の文の控えに、scratchpad のファイルを使う

**呼び出し方**:

- Claude は、`git fetch origin main` を単独のコマンドとして実行する。続けて、Skill の道具で `code-review` を、引数 `low origin/main...HEAD plus uncommitted changes` で呼ぶ。最初の `low` は重さである。Claude は、`low` を省かない。`origin/main...HEAD` は、作業のブランチが main から分かれたあとに変えた差分の全体を指す。最後の `plus uncommitted changes` は、まだコミットしていない変更を審査に含める。手順1の時点ではコミットしていないので、この3語が無いと審査は何も見ない
- Claude は、`--fix` と `--comment` と `--max-findings` を引数に付けない。`--fix` を付けると、`/code-review` は、指摘を確かめずに直しを作業フォルダに当てる。`--comment` は、PR のコメントに書く形なので、PR がまだ無い時点では使えない。`--max-findings` は、開発者が選んだ数を次からも使う設定として残すためである
- Skill の道具が結果をその場で返さず、裏で動いたことだけを返したときは、Claude は結果の知らせが届くまで待ち、その間に手順2へ進まない
- Claude は、指摘ごとに、指摘が挙げた不具合が起きる道筋を差分のコードで確かめ、その指摘を直すか直さないかを決める。直すのは、指摘が差分の不具合を正しく指しているときである。直さないのは、Claude がコードを読んで、指摘が挙げた不具合が起きないと確かめたときと、直すとゲート設定ファイルを変えることになり、所有者の承認が要るときである。Claude は、後者の指摘を、手順1の「残りがゲート設定ファイルにあるとき」と同じく所有者に示し、所有者の判断を受ける
- Claude は、直すと決めた指摘をすべて直してから、手順1の `/verify-all` と3つのスクリプトを流し直す。`/code-review` は呼び直さない
- Claude は、指摘の扱いを決めた直後に、PR の本文に置く節の文を scratchpad の `code-review-result.md` に Write で書く。手順5で、Claude はこのファイルの中身を PR の本文に写す。節の形は次のとおりにする

  ```markdown
  ## /code-review の結果

  - 重さ: low
  - 指摘の数: <N>件
  - 直した指摘の数: <M>件
  - 直さなかった指摘: <指摘ごとに、指摘の中身と、直さない理由>
  ```

  指摘が無かったときは、Claude は、「指摘の数」から下の3行の代わりに、「- 指摘は無かった」の1行を書く。直さなかった指摘が無いときは、「直さなかった指摘」の行に「無し」と書く

- Claude は、手順5の「PR本文に必ず含めるもの」に、`## /code-review の結果` の節を足す。報告の形には、「- /code-review: <重さ low で動かし、指摘 N 件のうち M 件を直した、または開いた PR があるので動かさなかった>」の行を足す

**失敗したとき**: Claude は、次の2つのときに、手順2に進まず、コミットも push もしない。1つ目は、Skill の道具がエラーを返したときで、たとえば `code-review` が見つからないときと、引数を受け付けないときである。2つ目は、審査が指摘の一覧も「指摘は無かった」の結果も返さずに終わったときである。Claude は、`/code-review` が動かなかったことと、Skill の道具が返した文をそのまま所有者に示して止まる。Claude は、審査を動かし直したり、重さを変えたりして、出荷の前の審査の段を通そうとしない。

**そのほかの直す箇所**:

- 1-3行目の description と、9行目の Job の流れに、verify のあとの「出荷の前の審査」を足す
- 69行目の「codex-review はサブIssueの本文を判定の基準にし、」を消し、close-linked-issues についての文を残す
- 188行目の「`/review-loop` で直そうとしないため」を「承認待ちのゲートの赤を、コードを直して通そうとしないため」に替える
- 189行目の「(以降のレビュー対応は `/review-loop` に従う)」を消す
- 320-322行目の Rules の、`Refs:` を消さない理由を、「Issue ごとの作業の集計(`report.pl` と `usage.sh`)と `close-linked-issues.sh` が、この行で PR と Issue を結ぶため」に替える

### Codex の審査の仕組みの削除(ワークフローとアクションとスクリプトとスキル)

対応する要件: 1.1, 1.2, 1.3, 1.4

**役割**: Claude は、「ファイルの構成」の「Claude が消すファイル」に挙げた7つのファイルを `git rm` で消す。消したファイルを呼んでいた箇所は、次のとおりに直す。

- `guardrails.yaml` の「Test verified Codex CLI install」のステップ(130-133行)を消す。ほかの3つの道具のテストのステップ(Node.js、Terraform、Trivy)は残す
- `test-claude-auto-fix-workflows.sh` の `judge_tree` の、偽のスクリプトに替えるファイルの一覧から `.github/scripts/install-verified-codex.sh` を外す。`claude-auto-fix-target.yaml` が `install-verified-<道具>.sh` を呼ぶ道具から `codex` が外れるためである
- `usage-config.json` の68行目の `"review-loop": "出荷とレビュー対応"` を消す。過去の会話の記録に `review-loop` のスキルが出ても、分類の無いスキルとして「その他」に数えられる

**失敗したとき**: 消したファイルをまだ呼ぶ箇所が残ると、そのワークフローかテストが「ファイルが無い」で落ちる。Claude は、消したファイルの名前ごとに `git grep -n` を実行し、`.kiro/specs/` の外に名前が残っていないことを確かめる。

### 必須の検査の期待一覧とその読み手(`required-checks.json` と、それを読むスクリプトとテスト)

対応する要件: 1.5, 1.9

**役割**: Claude は、`required-checks.json` から `codex-review` の項目(10-17行)を消す。ほかの検査の項目と、`paused` の項目を扱う処理は変えない。

- `check-audit-skipped-required.sh` の34行目の「実際に codex-review が全実行skippedのまま検知されなかった(2026-09-03 実測)」は、「実際に、止めた必須の検査が、すべての実行で skipped のまま検知されなかった(2026-09-03 実測)」に替える
- 期待一覧を読むテストのうち、見本の期待一覧と見本の検査の結果に `codex-review` を書いた場合は、検査の名前を `paused-check` に替える。対象は `test-check-audit-skipped-required.sh`(247行・258行・272行・277行・281行・337行・341行・369行・376行・381行)、`test-check-audit-dependabot-stuck.sh`(212行)、`test-claude-auto-fix-sweep.sh`(54行と316行)、`test-lib-claude-auto-fix.sh`(360行)である。テストが確かめる動き(止めた検査の名前が報告に出ること、止めた検査の失敗を直す対象にしないこと)と期待の値の形は変えず、名前だけを替える
- `test-check-audit-skipped-required.sh` の481行は、実物の期待一覧と同じ並びの ruleset の見本である。Claude は、この行から `codex-review` を、名前を替えずに消し、480行の説明の「現行22コンテキスト」を、消したあとの数にする。所有者が ruleset からも `codex-review` を外すためである

**失敗したとき**: 期待一覧と ruleset が食い違う間は、週次の監査が食い違いを報告する。この間を短くする手順は、「この変更の出荷とマージのあとの作業」の部品に書く。

### ラベルの一覧(`labels.json` と、そのテスト)

対応する要件: 1.6

**役割**: Claude は、`labels.json` の `codex-overruled` の項目(117-122行)を消し、`test-sync-labels.sh` の811行目の期待するラベルの一覧から `"codex-overruled"` を外す。マージのあとに `sync-labels.yaml` が GitHub からラベルを消し、PR #160 からもラベルが外れる。Claude は、ラベルを手で消さない。

### カナリアの PR の作成と判定(`create-canary-prs.sh` と `check-canary-results.sh` と、それを呼ぶワークフロー)

対応する要件: 1.7, 1.9

**役割**: Claude は、カナリアの種類から `known-bug` を消し、6種を5種にする。残る5種の期待する検査の対応は変えない。

- `create-canary-prs.sh`: 90-127行の `known-bug` の PR を作る処理を消す。1-30行の説明の一覧を5種にして番号を付け直し、「4〜6は1〜3と役割が違う」の文を新しい番号(3〜5と1〜2)に合わせる。5行と294行の「6種」「6件」を「5種」「5件」にする
- `check-canary-results.sh`: 89-99行の `CANARY_TYPES` と `expected_check_of` から `known-bug` を消す。4行、17行、22-28行、33行の説明と、5行・17行・22行・32行・89行・266行・289行の「6件」「6種」を5に合わせる。期待一覧で `paused` の検査を停止中として扱う処理は残す
- `canary.yaml` の3-4行と `canary-verify.yaml` の3行・37行・92行の説明を、5種と5件に合わせ、「Codexレビュー」を消す
- `test-check-canary-results.sh`: 次のとおりに直す
  - 種類の一覧: `TYPES`(212行)と `expected_of`(217行)から `known-bug` を消し、`reset_defaults` の説明の「6種」を「5種」にする
  - 見本の種類: `known-bug` を見本の種類に使っていた箇所(270行・302-309行・323-324行・339行・346-353行・374行・413行・421行・448行・477行)は、種類を `skipped-test` に、期待する検査を `codex-review` から `escape-hatch` に替える
  - 停止中の見本: `PAUSED_CHECKS`(240-250行)は、`codex-review` の項目を消し、`escape-hatch` を `state: "paused"` にした見本に替える。この見本で、`test-check-canary-results.sh` は、停止中の検査に対応する種類(`skipped-test`)を停止中として扱い、check-runs を読まないことを、引き続き確かめる
  - 件数の期待: 226行の説明の「期待チェック5件」は、稼働中の検査の件数なので「4件」にし、231行の `VALID_CHECKS` から `codex-review` の行を消す。252行と265行の「6種」を「5種」に、332行の「6件未満」を「5件未満」にする
  - 欠落の場合: 334-342行の欠落の場合は、`container-vuln` が欠けた場合の「PRが5件しか無ければ」と期待の「5件」を「4件」にし、`known-bug` と `container-vuln` の2件が欠けた場合を `skipped-test` と `container-vuln` の2件が欠けた場合に替えて、期待の「4件」を「3件」にする。346-354行の場合の `codex-review` は `escape-hatch` にする
  - 実物の期待一覧を読む場合: 400-404行の場合は、`paused` の項目が無くなるので、「実物の期待一覧はスキーマの検証を通り、5種がすべて正常なら 0 で終わる」を確かめる形にし、paused の記録が反映されることを確かめる行を消す

### Issue ごとの作業の集計(`report.pl` と `github.pl` と、そのテスト)

対応する要件: 1.8, 1.9

**役割**: Claude は、集計の表から「PR の Codex レビューとの往復」と「自動レビューが、Issue の決めた方式から外れたとして PR を止めた」の2つの行と、2つの値(`codex_rounds` と `decided_method_stops`)を数える処理を消す。ほかの行の数え方は変えない。

- `report.pl`: 定数 `CODEX_HEADING`(61行)、`NOT_FOLLOWED`(62行)、`CODEX_CHECK`(64行)と、60行の説明を消す。1246行の初期値から2つの値を消す。`count_pr_rework`(1330-1347行)から、PR のコメントを数える部分と、`%skip` の `CODEX_CHECK` を消し、1330-1331行の説明を残る数え方に合わせる。PR のコメントを読まなくなるので、`gh pr view` の `--json` は `commits` だけにする。1640行と1646行の表の行を消す
- `github.pl`: `rework_items` の行の名前(855-860行)から2つを消し、形の検査(940-941行)から2つの値を消す
- `test-report.sh`: 669-706行の場合を、コミットと検査の結果から数える部分だけを確かめる形にし、Codex のコメントの見本と2つの値の期待を消す。870行・876行・930行・936行の表の期待の行を消し、909行の期待を合わせる
- `test-github.sh`: 848行の `codex_rounds` と849行の `decided_method_stops` の見本の値と、910行と916行の表の期待の行を消す

**失敗したとき**: `github.pl` の `fits` はハッシュのキーの数が一致することを求めるので、この変更の前の `report.pl` が作った下書きは、変更のあとの `github.pl` で形が合わず、公開されない。下書きは、マージの見届けから60分以内に公開される。そのため、形が合わずに公開されないのは、マージの前に作られ、マージのあとに公開される下書きだけである。そうした下書きがあったときは、Claude は変更のあとの `report.pl` で下書きを作り直す。

### CI の道具の版の一覧と版を上げる仕組み(`ci-tool-versions.json` と `ci-tool-version-update.sh` と `lib-ci-tool-releases.sh`)

対応する要件: 2.1, 2.5

**役割**: Claude は、版の一覧と、版を上げる処理の道具の並びから Codex CLI を外す。Node.js と Trivy と Terraform の取り先、判定、PR の作り方は変えない。

- `ci-tool-versions.json`: `tools.node.ci` から `codex-review.yml` の行(11行)を消し、`tools.codex`(33-40行)を消す。57-59行の `reason` の文から Codex CLI を外す
- `lib-ci-tool-releases.sh`: 11行の取り先の説明と、35行の `CTR_NPM_REGISTRY` の説明を消す。160行の `_ctr_check_tool` の並びから `codex` を外す。185-189行の公開日時の `codex` の枝と、260-266行の版の一覧の `codex` の枝と、329行の `ctr_notes_url` の `codex` の枝を消す
- `ci-tool-version-update.sh`: 58-95行のうち、npm のレジストリの応答の写しのフォルダ `CACHE` と、`curl` を包む関数を消す。`ERRF` は残す。502行の `e="$CACHE/run-err"` は、`run` の始めに `mktemp` で作るファイルに替え、`trap` で `ERRF` と一緒に消す。5行と101行の道具の並び、339行の `codex` の取り先の枝、514行の `for` の並び、574行・582行・590行の `case` から `codex` を外す
- `ci-tool-version-update.yaml` の2行、`dependency-review.yaml` の226行、`guardrails.yaml` の71行のコメントから Codex CLI を外す。`claude-auto-fix-target.yaml` の867行の `case` から `codex` を外す
- `test-ci-tool-version-update.sh`: 次のとおりに直す
  - 見本のリポジトリを作る `new_repo`(215-290行)から、Codex CLI の版を書いたワークフロー `codex-review.yml` と、版の一覧の `codex` の項目を消す
  - Node.js の CI の版を2つのファイルに書く見本は残すため、Node.js の2つ目のファイルを `codex-review.yml` から `guardrails.yaml` に替える。269行の版の一覧と、545行の本文の表の期待と、794行の書き換えの期待も、同じ名前にする
  - 応答を足す `quiet` の `codex` の枝(719行)を消し、`quiet` を呼ぶ行の引数から `codex` を外す
  - Codex CLI の写しを1回だけ取ることを確かめる場合 `codex_once`(892-903行)を消す
- `test-lib-ci-tool-releases.sh`: 次のとおりに直す
  - Codex CLI の版の一覧だけを確かめる場合 `list_codex_cpu` と、取り先の `CODEX` の変数(178行)を消す
  - ほかの道具と一緒に確かめる場合(`list_no_prerelease`、`list_ts_format`、`list_other_major`、`notes_url`、`field_missing`)からは、Codex CLI の部分だけを消す。残る道具の部分が、同じ動き(試作の版を出さない、日時の形をそろえる、メジャー版の違う版を出さない、欄が無いときの理由)を確かめ続ける
  - `fetch_fail` の「応答が JSON として読めなければ、理由を出して 1 で終わる」は、Codex CLI のほかに確かめる場合が無いので、Terraform の取り先(`https://hc.test/v1/releases/terraform/1.16.0`)が JSON でない応答を返す見本に替えて残す
  - `_ctr_get` の JSON として読めないときの処理(122行)は道具によらない処理なので、確かめ続ける
- `test-lib-ci-tool-versions.sh`: npx の行を読む場合 `scan_npx`(193行と198行)の `@openai/codex` を一般のスコープ付きの部品の名前 `@example/tool` に替える。`dev_from_repo` の528行の `for t in trivy codex` を `for t in trivy` にする
- `check-ci-tool-release-age.sh` の5行・36行の説明と161行・165行の出力の文、`check-ci-tool-placement.sh` の11行・13行・24行・80行の説明の「4つの道具」を「3つの道具」にする。`test-check-ci-tool-release-age.sh` の313行・325行・326行と、`test-check-ci-tool-placement.sh` の200行・211行の期待の文と場合の名前も、同じく「3つの道具」にする。判定の処理は `tools` を読むので変えない

**失敗したとき**: Claude は、版を上げる処理が1つの道具で失敗しても止まらずに残りの道具を続ける、今の扱いを変えない。この変更の PR では、`check-ci-tool-release-age.sh` は head の `ci-tool-versions.json` の `tools` だけを読むので、消した `codex` は変わった版として扱われず、消した `install-verified-codex.sh` は呼ばれない。

### 配布元の署名で版を確かめる仕組みと ci-tool-fast-update(`verify-ci-tool.sh` と `trusted-signers.json` と、CI の道具を早く上げるスキル)

対応する要件: 2.2, 2.3, 2.5

**役割**: Claude は、`verify-ci-tool.sh` から Codex CLI を確かめる処理を消す。Node.js と Trivy と Terraform を確かめる処理は変えない。

- `verify-ci-tool.sh`: 16-17行と27行の説明、52行と65行の使い方の `codex`、72行の `case` の `codex`、80行の `NPM_REGISTRY`、130-138行の `integrity_of`(`check_codex` だけが呼ぶ)、351-421行の `check_codex`、428行の `codex) check_codex ;;` を消す
- `trusted-signers.json`: 18-21行の `codex` の項目を消す
- `test-verify-ci-tool.sh`: 次のとおりに直す
  - Codex CLI の場合(`codex_ok`、`codex_badprov`、`codex_noprov`、`codex_integrity`、`codex_fetch_fail`)を消す
  - Codex CLI の場合だけが使う見本の作り方も消す。対象は、`gh` の偽物の `attestation verify` の枝(131-133行の説明と147行からの枝)、`integrity`(272行)、`CODEX_REPO` と `CODEX_WORKFLOW`(199-200行)、`CV` と `REG` と `CODEX_SAN`(269-271行)、`codex_put`(274行から)である
  - 信頼する署名した者の見本(203-206行)から `codex` の項目を消す
  - `args` の場合の使い方の文の期待(864行)を `<node|trivy|terraform>` にする
  - 1-11行の説明から Codex CLI と npm のレジストリを外す
- `ci-tool-fast-update/SKILL.md`: 3行の description と9行の道具の一覧から Codex CLI を外し、23行の引数を `<node|trivy|terraform>` にし、40行の道具の名前の並びから `codex` を外す

### 部品の版の一覧と脆弱性の見張り(`collect-inventory.sh` と `inventory.pl` と `vuln-watch.pl`)

対応する要件: 2.4, 2.5

**役割**: Claude は、部品の版の一覧の対象と、脆弱性の見張りの材料から Codex CLI を外す。npm の型で版を読む処理と、npm の部品を見張る処理は残す。

- `inventory-targets.json`: Codex CLI の対象(47-57行)を消し、Node.js の対象の `files`(84行)から `codex-review.yml` を外す
- `collect-inventory.sh`: 349行の説明の例を `@openai/codex` から一般のスコープ付きの名前 `@scope/name` に替える。`test-collect-inventory.sh` は次のとおりに直す
  - 実物の対象の一覧を確かめる場合: 233行の対象の数の期待「14」を「13」にし、236行と243行の名前の一覧の期待から「Codex CLI」を消す。246-248行の、Codex CLI の対象があることを確かめる行を消す
  - 553行から後の npm の型の見本: 見本のワークフロー `wf/codex.yml` を `wf/tool.yml` に、鍵 `codex-version` を `tool-version` に、変数 `T_CODEX` を一般の名前に、部品の名前 `@openai/codex` を `@example/tool` に、表の行の名前 `Codex CLI` を `Example Tool` に替える。554行の、実物の対象の一覧から Codex CLI の正規表現を読む処理は、実物から対象を消すので、テストの中に正規表現 `(?m)^[ \t]*tool-version:[ \t]*['"]?(?<version>[0-9][0-9.]*)` を直に書く形にする。663-688行と881行の同じ名前も替える
  - 確かめる動き(スコープの `/` を `%2f` にすること、最新の版を読むこと、取れないときの扱い、既定の接続先)は変えない
- `.claude/scripts/vuln-watch/tests/test-inventory.sh`: 195行の部品を選ぶ正規表現から `|^npm:\@openai/` を消し、196行の期待の値から `npm:@openai/codex=0.166.0` を消す。198行の部品の並び `qw(…)` から `npm:@openai/codex` を消し、199行の場所の期待から、その部品の場所 `.github/workflows/review.yml` を消す。203行の `npm:(?!\@openai/)` を `npm:` にする
- `inventory.pl`: 209行の説明と、214行の `%tools` と、218行の正規表現から `codex-version` を外す
- `vuln-watch.pl`: 46行の `%VW_KEEP_KEYS` を `'npm:pnpm'` だけにし、122行の説明を合わせる
- 見本のファイル: `fixtures/test-inventory/actions/setup-tool/action.yml` の `codex-version` の入力と、`fixtures/test-inventory/workflows/review.yml` の `codex-version` の行を消す。`fixtures/test-vuln-watch/make-large.pl` の15行の説明と127行の `codex-version` の行を消す
- `test-vuln-watch.sh` の455行の期待から `npm:@openai/codex` を消して `npm:pnpm` だけにし、457行の部品の数の期待を `npm=705` から `npm=704` にし、456行の説明を合わせる。431行と453行の場合の名前の「npm:pnpm と npm:@openai/codex のほかの」を「npm:pnpm のほかの」にする

### 文書と手順の記述(`CLAUDE.md`、README、`doc/`、スキルと補助役の定義の文)

対応する要件: 3.1, 3.2, 3.4, 3.5

**役割**: Claude は、`.kiro/specs/` の外のファイルから、Codex の審査と Codex CLI と `/review-loop` を指す記述を消すか、残る仕組みの文に書き直す。書き直しの対象と中身は次のとおりである。

- `CLAUDE.md`: 6行の「Codexによるクロスレビュー」を「出荷の前に `/ship-it` が動かす `/code-review` による差分の審査」に替える。43行の道具の並びから Codex CLI を外す。106行を「spec-reviewer は本文だけを判定の基準にし、」で始まる文にする
- `README.md`: 次の13か所を直す
  - 54-97行の図から `s4` の系統と `A` のノードを消し、`Q & Z & H & A` を `Q & Z & H` に、`M` の「4系統」を「3系統」にする
  - 52行と99行の「4つの系統」を「3つの系統」にする
  - 101行の Node.js を使うワークフローの一覧から `codex-review.yml` を消す
  - 107行の Codex CLI の段落を消す
  - 117行・122行・133行から Codex CLI を外す
  - 126行の表の行を消す
  - 146行の「カナリアPR6件」を「5件」にする
  - 311行の「AIレビュー」を消す
  - 325行の、品質を担保する自動チェックの並びから「別のAIによるレビュー」を消す
  - 339行の「別AIのレビュー」を消す
  - 393行を、`/ship-it` が PR を作る前に `/code-review` で差分を見る文に替える
  - 423行の表の行を、出荷の前の `/code-review` の行に替える
  - 445行の `/review-loop` の行を消す
- `doc/インフラ設計/Github Actions設計/ワークフロー設計.md`: 17行と170行から Codex CLI を外し、176行の「6件」を「5件」にし、189行の別AIのレビューの行を消す
- `doc/開発フロー/基盤構築手順.md`: 75行の `OPENAI_API_KEY` の行、152行の注意、172行の必須の検査の `codex-review`、215-216行の確かめる項目、277行の確かめる項目を消す
- `doc/開発フロー/監査手順.md`: 23-24行の AIレビューのモデルの見直しの段落を消し、83行の「6件」を「5件」にする
- `.claude/agents/spec-reviewer.md` 14行と `.claude/skills/spec-review/rules/requirements.md` 25行: 「PR 段階の codex-review は spec を判定の基準として使うため」の部分を消し、「spec の誤りは、以降の工程で見つける仕組みが無い」の趣旨の文にする
- `.claude/skills/kiro-spec-init/SKILL.md` 22行: 「which spec-review and codex-review use」を「which spec-review uses」にする
- `.claude/skills/file-issue/SKILL.md`: 34行の codex-review を挙げた理由の文を、spec-reviewer だけの文にする。204行の「自動レビューの抜き出し」を消す。237行の「自動レビューが答えを守らせられない」を、「実装が答えに沿わないまま進む」の趣旨の文にする
- `.claude/skills/retrospective/SKILL.md`: 17行の「Codexレビューの誤検知が週の閾値(3件)を超えたとき」の項目と、27行の「Codexレビュープロンプト(codex-review.yml)への観点追加」の項目を消す
- `.claude/loop.md`: 14行の「codex-review が赤なら、Codex の指摘があること」の項目を消す
- ワークフローの説明のコメント(`guardrails.yaml`、`dependency-review.yaml`、`ci-tool-version-update.yaml`、`canary.yaml`、`canary-verify.yaml`)は、それぞれの部品の節に書いたとおりに直す

**失敗したとき**: Claude は、消し漏れを、「テストの方針」の節の「消した名前の残りを探す確認」で見つける。

### 書き方の決まりの例(`owner-writing.md` と `owner-writing-examples.md`)

対応する要件: 3.3

**役割**: Claude は、`owner-writing.md` と `owner-writing-examples.md` の、Codex の審査を題材にした組の題材を、今ある仕組みに替える。組が示す外れた書き方(長い条件を前に置く、主語が無い、など)と、その直し方は変えない。

- 題材を替える組: `owner-writing-examples.md` の8つの組と、`owner-writing.md` の2か所の引用である
  - `owner-writing-examples.md` の、別々のことを1つの行に詰め込んだ組1と、長い条件を文の前に置いた組2(19-43行)
  - `owner-writing-examples.md` の、監査手順の見出しの組と、矢印でつないだ組17(351行、364行、369行)
  - `owner-writing-examples.md` の、指すものを言い切っていない組23(478-486行)
  - `owner-writing-examples.md` の、別々のことを1つの行に詰め込んだ組34(712行と719行)
  - `owner-writing-examples.md` の、矢印でつないだ組53(1115-1121行)
  - `owner-writing-examples.md` の、括弧に補足を詰め込んだ組61(1260-1264行)
  - `owner-writing.md` の、組1と組2の引用(302-323行)
  - `owner-writing.md` の695行の引用
- 新しい題材は、主に `/ship-it` の出荷の前の `/code-review` にする。文の中の状態の語(止めている、再開する など)も、新しい題材の実際の動きと食い違わない語に替える
- 例のファイルは、差し戻された文を出どころのとおりに写す決まりである。Claude は、題材を替えた組の中に、「#1080 で題材を今ある仕組みに替えた」の1行を書く。Claude は、例のファイルの冒頭の決まりの段落に、「題材にした仕組みが無くなった組は、題材を今ある仕組みに替え、組の中にそのことを書く」の1行を足す
- `owner-writing.md` の引用は、例のファイルの同じ組と同じ文にする

### この変更の出荷とマージのあとの作業(PR の本文と Issue のコメントに残す1回きりの作業)

対応する要件: 4.1, 4.2, 5.1, 5.2, 5.3

**役割**: この部品は、この変更の PR で1回だけ行う作業である。Claude は、作業の手順を PR の本文と Issue のコメントに残す。

**いつ動くか**: 作業ごとの時点は次のとおりである。

- PR を作った直後: Claude は、Issue #161 と Issue #341 に、「この変更(PR #<番号>)が Codex の審査を消すので、直す対象が無くなる。マージのあとに閉じる」の趣旨のコメントを `gh issue comment` で書く。PR の本文には `Closes #161` と `Closes #341` を書かない
- `/ship-it` の手順7の4の5(所有者の承認を待っている)に当たったとき: この PR は、テストを消すので escape-hatch が承認待ちになり、ゲート設定ファイルを変えるので CODEOWNERS の承認も要る。ワークフローを消したので `codex-review` は報告されず、`gh pr checks --required` の一覧に出ない。そのため、`wait-checks.sh` は「結果がすべて出た」で終わり、判定は手順7の4の5に当たる。Claude は、手順7の4の5のとおりに承認を頼み、承認のあとに ruleset の手順を示すことを、承認の依頼の文に1行で書く。この時点では、承認待ちのゲートの検査がまだ赤なので、`codex-review` のほかの必須の検査がすべて通ってはいない
- 承認のあと、`codex-review` のほかの必須の検査がすべて通ったとき: `wait-approval.sh` が承認を知らせると、Claude は手順7の1(衝突の確かめ)から見届けを続ける。この PR が ruleset の `codex-review` だけを待っているのは、手順7の3(状態の読み取り)で読んだ状態が、次の3つをすべて満たすときである。1つ目は `reviewDecision` が `APPROVED` であること、2つ目は `gh pr checks <PR番号> --required` のすべての検査が通っていること、3つ目は `mergeStateStatus` が `BLOCKED` であることである。Claude は、この状態を手順7の4の7(所有者に提案して答えを待っている)として扱い、ruleset `main` の必須の検査から `codex-review` を外す手順を示して、見届けを終える。手順は、GitHub のリポジトリの Settings の Rules の Rulesets で `main` を開き、「Require status checks to pass」の一覧から `codex-review` を消して保存する、である。所有者が外したと返事をしたら、Claude は手順7の1(衝突の確かめ)から見届けを続ける。ほかの必須の検査がすべて通ってから手順を示すので、所有者が ruleset から外すと、この PR はすぐにマージされ、期待一覧と ruleset が食い違う間が短くなる
- マージを見届けたあと: Claude は、変数と秘密を消す手順と、API キーを無効にする手順を、所有者に示す。手順は次の2つである。1つ目に、所有者は、`gh variable delete CODEX_REVIEW_ENABLED` と `gh secret delete OPENAI_API_KEY` を打つか、Settings の Secrets and variables の Actions で同じ2つを消す。2つ目に、所有者は、そのキーをほかで使っていなければ、OpenAI の管理画面の API キーの一覧でキーを無効にする。続けて、Claude は、`gh issue close 161 --reason "not planned"` と `gh issue close 341 --reason "not planned"` で2つの Issue を閉じる
- マージを見届けたあと: Claude は、Issue #696 の本文を `gh issue view 696 --json body` で読み、Codex CLI について確かめる記述を書き換えて `gh issue edit 696 --body-file <scratchpad のファイル>` で書き戻す。書き換えるのは、未チェックの項目「- [ ] Codex CLI: …」と、未チェックの項目の中の「Codex CLI は PR #736 がマージ済みで、新しい版で動いた記録をまだ確かめていない。」の文である。前者はチェックの欄を外した「- Codex CLI: PR #<番号> で CI から外したので、確かめない」の形にし、後者は「Codex CLI は PR #<番号> で CI から外したので、確かめない。」に替える。「Codex CLI は PR #736 がマージ済みで、新しい版で動いた記録をまだ確かめていない。」の文を含む未チェックの項目には、Node.js と Trivy と Terraform の3つを確かめ終えた記録がすでにあり、確かめていないのは Codex CLI だけである。そのため、Claude は、この文を含む項目のチェックの欄を `- [x]` にし、チェックを付けたことを Issue #1080 のコメントに書く。チェック済みの項目の中の Codex CLI の記録(「Codex CLI は来歴で確かめた」)と、Node.js と Trivy と Terraform の記録は書き換えない

**PR の本文に置く節**: PR の本文には、`## マージのあとに行う作業` の節を置き、次の4行を書く。

```markdown
## マージのあとに行う作業

- [ ] 変数 `CODEX_REVIEW_ENABLED` と秘密 `OPENAI_API_KEY` を消す手順と、OpenAI の API キーを無効にする手順を、所有者に示す
- [ ] 所有者が、変数と秘密と API キーを消し終えたと返事をする
- [ ] Issue #161 と Issue #341 を閉じる
- [ ] Issue #696 の本文の Codex CLI について確かめる記述を書き換える
```

Claude は、1行の作業を終えるごとに、Issue #1080 に、終えた作業と、終えた日時を `gh issue comment 1080` で書く。Issue #1080 はマージで閉じるが、閉じた Issue にもコメントは書ける。Claude は、マージのあとに、PR の本文のチェックの欄にチェックを付けても付けなくてもよい。所有者と Claude は、PR の本文の一覧と Issue #1080 のコメントを比べて、残った作業を見つける。

**失敗したとき**: ruleset から `codex-review` を外すまで、この PR は承認のあとも `codex-review` を待ってマージされない。Claude は、`reviewDecision` が `APPROVED` で、`gh pr checks <PR番号> --required` のすべての検査が通り、`mergeStateStatus` が `BLOCKED` の状態を、手順7の4の9(マージの途中)として扱わない。扱うと、60秒ごとの読み直しが終わらないためである。所有者が外したと返事をしたあとも `mergeStateStatus` が `BLOCKED` のままなら、Claude は、所有者に、ruleset の画面の必須の検査の一覧をもう一度確かめるよう頼む。所有者が ruleset `main` の必須の検査から `codex-review` を外してから、この PR がマージされるまでの間に週次の監査が動くと、監査は期待一覧と ruleset の食い違いを報告する。この報告は、マージのあとの次の週次の監査で出なくなる。

## 失敗したときの扱い

- 消したファイルを呼ぶ箇所の残り: Claude は、「Codex の審査の仕組みの削除」の部品の「失敗したとき」のとおりに探す。Claude は、消した関数と消した設定の項目の名前も同じく探し、残りを同じ PR で消す(`/ship-it` の手順1の決まり)
- 審査が動かない: 「ship-it の SKILL.md」の部品の「失敗したとき」のとおり、PR を作らずに止まる
- ruleset と期待一覧の食い違い: 「この変更の出荷とマージのあとの作業」の部品のとおりに扱う

## テストの方針

Claude は、テストのファイルを、`.github/CLAUDE.md` のとおり、`alpine:3` のコンテナに写して流し、PR の前に CI の環境変数を入れた形でも流す。Claude は、場合の名前を環境変数 `KP_TEST_CASE` に入れて、直した場合だけを選んで流す。`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh`、`test-sync-labels.sh`、`test-report.sh`、`test-github.sh` の6つは、場合を選ぶ形を持たない。そのため、Claude は、この6つのファイルを全体で流す。

- 期待一覧から `codex-review` を消す要件1.5と、カナリアの PR の種類から Codex の審査の種類を外す要件1.7と、残る検査とテストが今と同じに通る要件1.9の単体テスト:
  - `test-check-canary-results.sh` で、5種のカナリアが期待する検査に対応し、`known-bug` の PR を探さないことと、止めた検査を停止中として扱う処理が `escape-hatch` を止めた見本で動き続けることを確かめる
  - `test-check-audit-skipped-required.sh`、`test-check-audit-dependabot-stuck.sh`、`test-claude-auto-fix-sweep.sh`、`test-lib-claude-auto-fix.sh` で、見本の名前を `paused-check` に替えたあとも、止めた検査の扱いが同じ期待の値で通ることを確かめる。期待一覧を変えるので、Claude は、`.github/CLAUDE.md` の「期待一覧を変えるとき」に挙げた、期待一覧を読む3本のテストを、PR の前に流す
- ラベルの一覧から `codex-overruled` を消す要件1.6の単体テスト: `test-sync-labels.sh` の期待するラベルの一覧の場合で、`codex-overruled` が一覧に無いことを確かめる
- Issue ごとの作業の集計から Codex の審査に関わる2つの行を消す要件1.8の単体テスト: `test-report.sh` で、PR のコミットと検査の結果から `ci_fix` と `size_check_stops` を数える場合が今と同じ値で通り、表に「PR の Codex レビューとの往復」と「自動レビューが、Issue の決めた方式から外れたとして PR を止めた」の2つの行が出ないことを確かめる。`test-github.sh` で、`codex_rounds` と `decided_method_stops` の2つの値の無い下書きが形の検査を通ることを確かめる
- CI の道具の版を上げる仕組みが3つの道具だけを扱う要件2.1と、署名の確認が Codex CLI を確かめない要件2.2と、3つの道具が今と同じに動く要件2.5の単体テスト:
  - `test-ci-tool-version-update.sh` で、`run` が node、trivy、terraform の3つの道具を順に扱うことを確かめる
  - `test-lib-ci-tool-releases.sh` で、残る3つの道具の版の一覧と公開日時と注記の URL が今と同じに返ることを確かめる。`codex` を渡す場合は足さない。足すと、消した名前の残りを探す確認が通らなくなるためである
  - `test-verify-ci-tool.sh` で、知らない道具(862-864行の `python` を渡す場合)が使い方の誤りで終わり、使い方の文が `<node|trivy|terraform>` になり、残る3つの道具の場合が今と同じに通ることを確かめる
  - `test-check-ci-tool-release-age.sh` と `test-check-ci-tool-placement.sh` で、「3つの道具」に替えた期待の文で今と同じに通ることを確かめる
  - `test-lib-ci-tool-versions.sh` で、npx の行の読み取りが一般の部品の名前で今と同じに動くことを確かめる
- 脆弱性の見張りと部品の版の一覧から Codex CLI を外す要件2.4と、3つの道具が今と同じに動く要件2.5の単体テスト: `test-collect-inventory.sh`、`test-inventory.sh`、`test-vuln-watch.sh` で、npm の型の版の読み取りと、材料の一覧に `npm:pnpm` を残す扱いが、今と同じに動くことを確かめる
- Codex の審査のワークフローと、Codex CLI を入れる処理と、Codex の審査だけが使う処理を消す要件1.1、1.2、1.4と、残る検査とテストが今と同じに通る要件1.9と、3つの道具が今と同じに動く要件2.5の結合テスト: Guardrails の「.github/ か .claude/ を変えた PR では、2つのフォルダの下のシェルのテストをすべて流す」ステップが、この PR で緑になることを確かめる。消したテストのファイルは流れず、残るテストはすべて通る
- 残る検査とテストが今と同じに通る要件1.9と、3つの道具が今と同じに動く要件2.5の静的解析: `git ls-files -z '*.sh'` のすべての `.sh` を `koalaman/shellcheck:v0.11.0` に渡し、警告が出ないことを確かめる。`/verify-all` の手順を通す
- Codex の審査と Codex CLI を指す記述を消す要件3.1と、「codex」などで探しても何も見つからない要件3.5の、消した名前の残りを探す確認: マージの前に、`git grep -n -i -E 'codex|review-loop|OPENAI_API_KEY' -- ':!.kiro/specs'` と、`git ls-files | grep -i -E 'codex|review-loop'` が何も出さないことを確かめる。ファイルの中身とファイルとフォルダの名前を、`.kiro/specs/` の外で探す。加えて、`git grep -n -i -P '自動レビュー|別のAI|別AI|AIレビュー|クロスレビュー|4つの道具|4つの系統|(?<![0-9])6件|(?<![0-9])6種|openai' -- .github .claude README.md CLAUDE.md doc` の出した行が、すべて残す一覧にあることを確かめる。残す一覧は、README の367-369行と446行、`test-render.sh` の162行、`test-lib-claude-auto-fix.sh` の53行と307行の「6種類」である。探す場所を、この変更が直すファイルのあるフォルダとファイルに限るのは、`.kiro/settings/rules/` の書き方の例と、backend のテストの見本が、Codex の審査と関係のない「別のAI」や「6件」を持つためである。数字の前に別の数字がある「16件」「76件」は、この探し方では出ない
- `/ship-it` で PR を作る前に `/code-review` を動かす要件6.1〜6.5の、出荷の手順の確認: この変更の PR を出荷する `/ship-it` で、足した段が初めて動く。Claude は、`gh pr list` が `0` を返し、`code-review` が引数 `low origin/main...HEAD plus uncommitted changes` で呼ばれ、PR の本文に `## /code-review の結果` の節が入ることを、この PR で確かめる
- 消すと意味が通らない文を書き直す要件3.2と、書き方の決まりの例の題材を替える要件3.3と、README の表と図から Codex の審査を消す要件3.4の、文書の確認: README の Mermaid の図が描けること(ノードの ID と系統の数がそろうこと)を、Markdown の表示で確かめる。書き方の例の組は、外れた書き方と直し方が替える前と同じであることを、差分で組ごとに確かめる
