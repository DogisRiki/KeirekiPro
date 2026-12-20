# 調べたこと

## 今あるものについて確かめた文

- requirements.md はじめに「今の frontend の変異テストは、週に1回、frontend の全体を測り、台帳の Issue に点数を書く」: .github/workflows/mutation-report.yaml 5行、16-18行、31行、52-61行(毎月最初の定期実行と手動の full のときは全件、それ以外は前回の結果を使う)
- requirements.md はじめに「backend は、PR ごとに、その PR で変えた箇所だけを変異テストで測っている」: .github/workflows/ci.yaml 349-353行、backend/Makefile 105-108行
- requirements.md 要件1の1「週に1回の測定が測るファイル。テストのファイルと、API の定義から作ったファイルは入らない」: frontend/stryker.config.json 5-11行
- requirements.md 範囲「週に1回の全体の測定は、6時間の上限より前に終わる」: PR #1232(2026-12-15 マージ)。その後の実行 49431967070(全件、frontend の測定 3時間37分)と 50438980110(定期、frontend の測定 4時間43分)が成功で終わった(gh run view で確かめた)
- requirements.md 範囲「開発者の PC の frontend のコンテナには `ps` のコマンドが入っていないので、そのままでは変異テストが動かない」: frontend/CLAUDE.md 62行、docker/frontend/Dockerfile 1-18行(procps を入れていない)
- requirements.md 範囲「台帳の Issue への点数の記録」: 台帳は Issue #374「メトリクス台帳: mutationスコア」(gh issue list で確かめた)、記録は .github/workflows/mutation-report.yaml 5行
- design.md 全体の構成「週に1回の測定の設定は、testRunner が vitest、mutate が src の .ts と .tsx からテストと生成したファイルを除いたもの、coverageAnalysis が perTest、ignoreStatic が true、thresholds.break が null」: frontend/stryker.config.json 2-22行
- design.md 全体の構成「週に1回の測定は、前回の結果を成果物 stryker-report(保持90日)から取り出し、`pnpm exec stryker run --incremental` で測る」: .github/workflows/mutation-report.yaml 30-33行、62-113行
- design.md 使う既存の仕組み「共通の手順 frontend-setup は、pnpm と署名を確かめた Node.js 26.15.1 を入れ、`pnpm install --frozen-lockfile` で依存を入れる」: .github/actions/frontend-setup/action.yml 1-29行
- design.md 使う既存の仕組み「同じリポジトリの共通の手順は `uses: $/.github/actions/<名前>` の形で呼ぶ」: .github/workflows/mutation-report.yaml 48-49行、.github/workflows/ci.yaml 207行
- design.md 部品「成果物は actions/upload-artifact の v7.0.2(cf430e030ddbb5b0abf93d22962f4752f3646cd9)で残す。checkout は actions/checkout の v7.0.1(3d3c42e5aac5ba805825da76410c181273ba90b1)」: .github/workflows/mutation-report.yaml 43行、107行
- design.md 部品「CI Workflow は、PR ごとの組で並走を取り消す」: .github/workflows/ci.yaml 16-21行
- design.md 作らないもの「Claude Auto Fix が見るワークフローは名前で決めた一覧で、新しいワークフローは入らない」: .github/workflows/claude-auto-fix.yaml 41-58行
- design.md 部品「run-script-tests.sh の ALWAYS は、PR を作ったあとかマージのあとに動くスクリプトのテストを並べた一覧」: .github/scripts/run-script-tests.sh 29-49行
- design.md 部品「スクリプトのテストは ubuntu-latest のジョブ script-tests で流れる」: .github/workflows/guardrails.yaml 139-162行
- design.md データの形「台帳の記録は、Killed と Timeout をテストが気づいた変異、Survived と NoCoverage を生き残った変異に数え、CompileError と RuntimeError と Ignored を除く」: .github/scripts/record-mutation-metrics.sh 62-63行、192-193行
- design.md 部品「仕組みが起票する Issue は、利用者 github-actions[bot] が書いた本文の印で前の Issue を見つける」: .github/scripts/container-scan-issue.sh 62-70行
- design.md 部品「ラベルの group は kind と area と other。other のラベルは area_required を持たない」: .github/labels.json 75-152行、.github/scripts/sync-labels.sh 26-27行
- design.md 部品「kind/enhancement と area/dev-platform のラベルがある」: .github/labels.json 18-24行、70-75行
- design.md 失敗したときの扱い「ラベルの同期は、main への push で labels.json を変えたときに動く」: .github/workflows/sync-labels.yaml 31-39行
- design.md 部品「足したテストが変異に気づくかは、作業フォルダの外の写し(`git worktree add --detach`)のコードを壊し、`run-check.sh` で流して確かめる」: .kiro/steering/tech.md 69-80行
- design.md ファイルの構成「frontend/CLAUDE.md は、変異テストで効果を測るときは Mutation Report を手動で動かすと書いている」: frontend/CLAUDE.md 62-63行
- design.md ファイルの構成「tech.md のミューテーションの行は、frontend を週次レポートだけと書いている」: .kiro/steering/tech.md 67行
- design.md 部品「必須の検査の一覧には、この検査を足さない」: .github/audit/required-checks.json(変えない)

## Summary

- **Feature**: `frontend-pr-diff-mutation-check`
- **Discovery Scope**: Extension(今ある CI と週に1回の変異テストの仕組みに、PR ごとの検査と、Issue を残す仕組みを足す)
- **Key Findings**:
  - Stryker の `mutate` に `file:開始行-終わりの行` の範囲を書く方法は、変異させる節が範囲に丸ごと入るときだけ変異を作る。変えた行を一部に含む複数行の式(要件1の3)を測れないので、範囲の指定は使わない。代わりに、変えたファイルを丸ごと `mutate` に入れ、Stryker の Ignorer のプラグインで、変えた行に重ならない節を外す
  - Ignorer の中で、節のファイルの絶対パスは `path.hub.file.opts.filename` から取れる(実際に動かして確かめた)。ただし公開の取り決めではないので、取れないときは Ignorer が例外を投げ、検査を失敗で止める
  - 要件3の Issue は、PR の検査の実行(`pull_request`)とマージ(main への push)のどちらが先に終わっても残るように、2つのイベントで同じスクリプトを動かす。どちらも、PR の最後のコミットを測った最新の実行の結果だけを使う

## Research Log

### Stryker の範囲の指定は、変えた行を一部に含む式を測れない

- **Context**: 要件1の3(変えた行を一部に含む複数行の式も測る)と、審査の指摘 R1-1-5(式か文かによらず、変えた行を含む範囲を書き換える変異を測る)
- **Sources Consulted**: https://stryker-mutator.io/docs/stryker-js/configuration/#mutate-string 、`@stryker-mutator/instrumenter` 10.1.1 の dist(`locationIncluded` で、範囲が節を丸ごと含むかを判定している)
- **Findings**:
  - `mutate` の `src/x.ts:10-12` の形は、変異させる節の開始と終わりが範囲に入るときだけ変異を作る
  - 10行目から20行目にわたる式の15行目だけを変えたとき、範囲 `15-15` はその式を丸ごとは含まないので、その式の変異は作られない
- **Implications**: 範囲の指定は使わない。ファイルを丸ごと変異の対象にし、変えた行と重ならない節を外す方式にする

### Stryker の Ignorer のプラグイン

- **Context**: 変えた行と重ならない節を外す方法
- **Sources Consulted**: https://stryker-mutator.io/docs/stryker-js/disable-mutants/#using-an-ignore-plugin 、https://stryker-mutator.io/docs/stryker-js/configuration/#ignorers-string 、https://stryker-mutator.io/docs/stryker-js/configuration/#plugins-string 、`@stryker-mutator/api` 10.1.1 の `PluginKind`
- **Findings**:
  - Ignorer は `shouldIgnore(path)` を持つ。文字列を返すと、その節と子孫の節の変異が `Ignored` になり、返した文字列が `statusReason` として mutation.json に載る。undefined を返すと外さない
  - プラグインのモジュールは `export const strykerPlugins = [{ kind: 'Ignore', name, value: { shouldIgnore } }]` を書き出せばよい。`@stryker-mutator/api` を import しなくてよい(`PluginKind.Ignore` の値は文字列 `'Ignore'`、`declareValuePlugin` は `{ kind, name, value }` を返すだけ)
  - `plugins` に絶対パスか `./` で始まるパスを書くと、Stryker は作業のフォルダ(cwd)を起点にモジュールを読み込む。読み込みに失敗しても警告で済むが、`ignorers` に書いた名前のプラグインが見つからないと、Stryker はエラーで止まる
- **Implications**: Ignorer を `.github/scripts/` に置き、生成した設定の `plugins` に絶対パスで足す。読み込みに失敗すれば Stryker がエラーで止まるので、全部の行を測ってしまう誤りは起きない

### Ignorer の中で節のファイルの名前を取る

- **Context**: Ignorer の `shouldIgnore` はファイルの名前を引数で受け取らない
- **Sources Consulted**: `@stryker-mutator/instrumenter` 10.1.1 の `parsers/ts-parser.js`(`parseTsx`)と `transformers/babel-transformer.js`、`@babel/core` 8.0.10 の `File`
- **Findings**:
  - instrumenter は、ファイルごとに Babel の `File` を `filename` 付きで作り、`traverse(file.ast)` で節をたどる。Ignorer に渡る `NodePath` の `path.hub.file.opts.filename` に、ファイルの絶対パスが入る
  - 開発環境の frontend のコンテナで、instrumenter の `parseTsx` と同じ形で `File` を作って節をたどり、`src/main.tsx` の38個の節のすべてで `filename` に `/home/node/app/src/main.tsx` が入ることを確かめた。`node.loc.filename` は undefined だった
  - この動きは Stryker の公開の取り決めではない
- **Implications**: Ignorer は `path.hub.file.opts.filename` を cwd からの相対パスに直して、変えた行の一覧を引く。取れないときと、一覧に無いファイルの節が来たときは例外を投げ、Stryker を止める。報告のスクリプトも、`Ignored` でない変異が変えた行に重なるかを確かめ直す

### mutation.json の形

- **Context**: 結果を数え、生き残った変異の一覧を作るため
- **Sources Consulted**: https://github.com/stryker-mutator/mutation-testing-elements/tree/master/packages/report-schema 、.github/scripts/record-mutation-metrics.sh
- **Findings**:
  - `files.<パス>.mutants[]` に `mutatorName` `replacement` `status` `statusReason` `location` がある。`files.<パス>.source` に元のソースの全文がある
  - `status` は `Killed` `Survived` `NoCoverage` `CompileError` `RuntimeError` `Timeout` `Ignored` `Pending` のどれか
  - `location` は `start` と `end` に `line` と `column` を持ち、どちらも1始まり。`start` は含み、`end` は含まない
- **Implications**: 書き換える前のコードは `source` の `location` の範囲から切り出す。`Pending` が残っていれば、測り終えていないものとして扱う

### vitest-runner の related

- **Context**: PR ごとの検査にかかる時間
- **Sources Consulted**: https://stryker-mutator.io/docs/stryker-js/vitest-runner/#vitestrelated-boolean
- **Findings**: `vitest.related` は既定で true で、初めの試しの実行は、変異させるファイルに関わるテストだけを流す
- **Implications**: 変えたファイルだけを `mutate` に入れれば、試しの実行も短くなる。設定で変える必要は無い

### GitHub Actions の起動と表示

- **Context**: 要件1の5と6、要件2、要件3
- **Sources Consulted**: https://docs.github.com/en/actions/writing-workflows/workflow-syntax-for-github-actions#onpushpull_requestpull_request_targetpathspaths-ignore 、https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run 、https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/workflow-commands-for-github-actions#adding-a-job-summary 、https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit 、https://docs.github.com/en/rest/actions/workflow-runs#list-workflow-runs-for-a-workflow 、https://docs.zizmor.sh/audits/#dangerous-triggers
- **Findings**:
  - `pull_request` の `paths` は、PR で変えたファイルで判定する。変えたファイルが300を超え、合うファイルが初めの300に無いと、ワークフローは動かない
  - `pull_request` の checkout は、PR を base に重ねたマージのコミットを取り出す。`HEAD^1` が base の先、`HEAD^2` が PR の最後のコミットである
  - ジョブの要約(`$GITHUB_STEP_SUMMARY`)は、ステップごとに 1MiB まで。PR の検査の画面から読める
  - `workflow_run` は、ほかのワークフローの実行が終わったときに、既定のブランチのワークフローで動く。zizmor の dangerous-triggers が指摘するので、理由を添えた ignore の注釈が要る
  - 「コミットに関わる PR の一覧」の API は、既定のブランチにあるコミットでは、そのコミットを入れた PR を返す。squash のマージのコミットは既定のブランチにあるので、マージした PR が分かる。PR の最後のコミットは既定のブランチに入らないので、マージしたあとにこの API がその PR を返すかは、文書から確かめられなかった
  - 実行の一覧の API は `head_sha` と `event` で絞れる。動かし直した実行は、同じ実行の番号のまま `run_attempt` が増え、`run_started_at` が新しくなる
  - Issue の本文は 65536 文字まで
- **Implications**: `workflow_run` からは、実行の成果物に書いた PR の番号を読み、その PR の最後のコミットが実行のコミットと同じかを API で確かめる。push からは、マージのコミットから PR を引く

## Architecture Pattern Evaluation

| Option | Description | Strengths | Risks / Limitations | Notes |
|--------|-------------|-----------|---------------------|-------|
| 範囲の指定 | `mutate` に `file:開始-終わり` を変えた行ごとに書く | Stryker の機能だけで済む | 変えた行を一部に含む複数行の式を測れない(要件1の3を満たさない) | 採らない |
| 全体を測ってから絞る | 変えたファイルを丸ごと測り、結果から変えた行に重なる変異だけを数える | Stryker の外の仕組みが要らない | 変えた行に重ならない変異にもテストを流すので、大きなファイルを1行変えただけで時間がかかる | 採らない |
| Ignorer | 変えたファイルを丸ごと対象にし、Ignorer で変えた行に重ならない節を外す | 重なる変異だけにテストを流す。複数行の式も測れる | ファイルの名前を公開の取り決めでない `hub` から取る | 採る |
| ファイルごとに動かす | 変えたファイルごとに Stryker を1回ずつ動かす | Ignorer がファイルの名前を要らない | 試しの実行がファイルの数だけ繰り返され、時間がかかる。行の絞り込みは結局要る | 採らない |

## Design Decisions

### Decision: 変えた行の絞り込みを Ignorer で行う

- **Context**: 要件1の1から3、R1-1-5
- **Alternatives Considered**:
  1. 範囲の指定 — 複数行の式を測れない
  2. 全体を測ってから絞る — 時間がかかる
- **Selected Approach**: 変えたファイルだけを `mutate` に入れ、Ignorer `kp-changed-lines` が、節の行の範囲が変えた行の範囲と1行も重ならないときに外す
- **Rationale**: 重なりで判定すると、式か文かによらず、変えた行を含む範囲を書き換える変異がすべて測られる
- **Trade-offs**: ブロックを空にする変異のように、大きな節を書き換える変異も、その節の中の1行を変えれば測られる。R1-1-5 のとおりなので受け入れる
- **Follow-up**: Stryker か Babel の版を上げたときに、Ignorer のテストと、報告のスクリプトの確かめ直しが通ることを見る

### Decision: Issue を残すのは2つのイベントで動く1つのスクリプトにする

- **Context**: 要件3の1(マージの前に測り終えたときも、マージのあとに測り終えたときも Issue が残る)
- **Alternatives Considered**:
  1. main への push だけで動かし、検査が終わるまで待つ — 長いと待つ時間がジョブの上限を超える
  2. 検査の実行の終わり(`workflow_run`)だけで動かす — マージの前に測り終えた PR は、マージのときに動くものが無い
- **Selected Approach**: main への push と、検査の実行の終わり(`workflow_run`)の両方で、同じスクリプトを動かす。スクリプトは、PR がマージ済みで、最後のコミットを測った最新の実行が成功で終わっているときだけ Issue を作る。Issue の本文の印で、2度目は何もしない
- **Rationale**: どちらが先に起きても、後に起きた方のイベントで条件がそろう
- **Trade-offs**: ワークフローが1つ増え、`workflow_run` の注釈が要る
- **Follow-up**: Issue を作ったあとで同じコミットの検査を動かし直しても、Issue は変えない(作らないものに書く)

### Decision: 試す期間の Issue は、検査のワークフローを足したコミットの日から求める

- **Context**: 要件5の1
- **Selected Approach**: 検査のワークフローのファイルを変えた main への push で動くワークフローが、コミットの一覧の API で、そのファイルを最初に main に入れたコミットの日を求め、28日後の日と一緒に Issue に書く
- **Rationale**: 起票に失敗して手で動かし直しても、日がずれない
- **Trade-offs**: ワークフローがもう1つ増える

## Risks & Mitigations

- `path.hub.file.opts.filename` は公開の取り決めではない — 取れないときは Ignorer が例外を投げて検査を失敗にする。報告のスクリプトは、`Ignored` でない変異がすべて変えた行に重なるかを確かめ、外れがあればエラーにする。Stryker か Babel を上げる PR で検査が失敗すれば、気づける
- PR で変えたファイルが300を超えると、`paths` の判定で検査が動かないことがある — 試す期間の数に入らない。受け入れる
- Issue を作るワークフローが失敗しても、自動では直らない — 失敗は Actions の画面に残る。要件5の2で Claude が数を調べるときに、失敗した実行を見つけて動かし直す手順をスキルに書く
- ラベル `mutation-survivors` が GitHub にまだ無いうちに Issue を作ろうとすると失敗する — ラベルを足す PR は frontend を変えないので、その PR では Issue を作らない。ラベルの同期が失敗していたときは、同期を動かし直してから Issue のワークフローを動かし直す
- fork の PR の成果物は、PR を出した人が書き換えられる — Issue のスクリプトは、成果物の欄の形と長さを厳しく確かめ、ファイルの名前が PR で変えたファイルに入るかを API で確かめる。コードはフェンスの中にだけ書く
- 1つの PR で生き残った変異がとても多いと、ジョブの要約の上限(1MiB)を超える — 要約に載せきれない分は件数だけを書き、全部の一覧は成果物に残す

## References

- [Stryker の設定](https://stryker-mutator.io/docs/stryker-js/configuration/) — `mutate` `plugins` `ignorers` `jsonReporter`
- [Stryker の変異の外し方](https://stryker-mutator.io/docs/stryker-js/disable-mutants/) — Ignorer のプラグイン
- [Stryker の vitest-runner](https://stryker-mutator.io/docs/stryker-js/vitest-runner/) — `vitest.related`
- [mutation-testing-report-schema](https://github.com/stryker-mutator/mutation-testing-elements/tree/master/packages/report-schema) — mutation.json の形
- [GitHub Actions のワークフローの書き方](https://docs.github.com/en/actions/writing-workflows/workflow-syntax-for-github-actions) — `paths` `concurrency`
- [workflow_run のイベント](https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run)
- [コミットに関わる PR の一覧の API](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit)
- [ワークフローの実行の一覧の API](https://docs.github.com/en/rest/actions/workflow-runs#list-workflow-runs-for-a-workflow)
- [zizmor の dangerous-triggers](https://docs.zizmor.sh/audits/#dangerous-triggers)
