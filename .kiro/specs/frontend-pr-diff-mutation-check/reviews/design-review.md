## サイクル1 往復1(2026-12-20)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- 使う既存の仕組み「frontend-setup は pnpm と署名を確かめた Node.js 26.15.1 を入れ、`pnpm install --frozen-lockfile` で依存を入れる」: .github/actions/frontend-setup/action.yml 9-29行 / 合っていた
- 使う既存の仕組み「この手順を `uses: $/.github/actions/frontend-setup` の形で呼ぶ」: .github/workflows/mutation-report.yaml 48-49行、.github/CLAUDE.md「lockfile を作り直す」 / 合っていた
- 使う既存の仕組み「devDependencies の `@stryker-mutator/core` と `@stryker-mutator/vitest-runner`(10.1.1)」: frontend/package.json 36-37行、frontend/pnpm-lock.yaml 1907行・1919行 / 合っていた
- frontend-mutation-diff.sh の `config`「元の `plugins` に足す。写す値は testRunner coverageAnalysis ignoreStatic tsconfigFile thresholds tempDirName cleanTempDir。incremental は書かない」: frontend/stryker.config.json 1-23行(plugins は `["@stryker-mutator/vitest-runner"]`、incremental の欄は無い) / 合っていた
- frontend-mutation-diff.sh の `lines`「除外は `.test.ts` `.test.tsx`、`__tests__/`、`src/test/`、`src/lib/api/generated/`」: frontend/stryker.config.json 5-11行 / 合っていた
- 使う既存の仕組み「actions/checkout v7.0.1 `3d3c42e5…`、actions/upload-artifact v7.0.2 `cf430e03…`」: .github/workflows/mutation-report.yaml 43行・107行 / 合っていた
- 作らないもの「Claude Auto Fix は名前で決めたワークフローの一覧だけを見る」: .github/workflows/claude-auto-fix.yaml 41-57行、.github/scripts/claude-auto-fix-sweep.sh 15-18行(sweep も期待一覧の検査だけを見る) / 合っていた
- 使う既存の仕組み「ラベルの同期は labels.json を足したときに main で GitHub に作る」: .github/workflows/sync-labels.yaml 31-39行 / 合っていた
- 使う既存の仕組み「Relock Actions が actions.lock を作り直す」: .github/CLAUDE.md「lockfile を作り直す」 / 合っていた
- プロジェクトの決まり「`.github/labels.json` は会話の設定とフックが読むので gate-work で書き換える」: .claude/scripts/gate-guard/protected.json 17行、.github/CLAUDE.md「書き込みと push」 / 合っていた
- プロジェクトの決まり(暗に)「`.claude/skills/` の下のスキルは gate-work を使わずに書ける」: .claude/scripts/gate-guard/protected.json 3-19行(skills は protected に無い) / 合っていた
- ファイルの構成「run-script-tests.sh の配列 ALWAYS は、PR を作ったあとかマージのあとに動くスクリプトのテストの一覧」: .github/scripts/run-script-tests.sh 29-49行 / 合っていた
- ファイルの構成「frontend/CLAUDE.md 62-63行の変異テストの箇条」: frontend/CLAUDE.md 62-63行 / 合っていた
- ファイルの構成「tech.md 67行のミューテーションの行」「テストの完全性の、作業フォルダの外の写しで壊す方法(`git worktree add --detach`)」: .kiro/steering/tech.md 67行、69-80行 / 合っていた
- データの形「数え方は record-mutation-metrics.sh と同じ(Killed+Timeout、Survived+NoCoverage、CompileError・RuntimeError・Ignored を除く)」: .github/scripts/record-mutation-metrics.sh 62-63行、192-193行 / 合っていた
- ラベル「group が other のラベルを足す」「kind/enhancement と area/dev-platform がある」: .github/labels.json 18-25行、69-74行、75-152行 / 合っていた
- Issue のスクリプト「仕組みが作る Issue は github-actions[bot] が作ったものに限って印を読む」(今ある仕組みと同じ形): .github/scripts/container-scan-issue.sh 26行、65行 / 合っていた
- テストの方針「lib-test.sh の KP_TEST_CASE で場合を選べる」: .github/scripts/tests/test-vuln-review-app-tree.sh 7行・17-18行 / 合っていた
- テストの方針「テストは .github/CLAUDE.md の『シェルのスクリプトのテスト』のコンテナで流す」「CI の ubuntu-latest には node が入っている」: .github/CLAUDE.md「シェルのスクリプトのテスト」、.github/workflows/guardrails.yaml 68行(`node .github/scripts/tests/test-release-gate.mjs`)・139-162行 / 合っていた
- 性能「週に1回の全体の測定では、1変異あたり約1.7秒かかった」: Issue #374 の 2026-12-15 の全件の行(7606変異)と research.md 8行(3時間37分)。13020秒÷7606=約1.71秒 / 合っていた
- 2.5 の裏付け「必須の検査でなければ PR のマージを待たせない」: .claude/scripts/ship/wait-checks.sh 66行、.claude/hooks/check-ship-watch-before-stop.sh 87行(どちらも `--required` の検査だけを待つ) / 合っていた
- 処理の流れ・テストを足す作業の Issue の節「PR の本文に `Closes #<番号>` を書く」: .github/scripts/close-linked-issues.sh 5-9行 / 合っていた
- テストの方針「結合の確認は ps の入った Node.js 26.15.1 の Debian のコンテナで流す」: docker/frontend/Dockerfile 1行(開発環境の frontend のイメージは `node:26.15.0-bookworm-slim` で、Node.js は 26.15.0、ps は無い) / 食い違っていた(D1-1-2。今あるコンテナを使うとは書いていないが、使えるコンテナが無いことを design が扱っていない)
- テストの方針「検査のワークフロー自体は、この spec の PR が frontend を変えないので、PR では動かない」・失敗したときの扱い「ラベルを足す PR は frontend を変えないので、その PR のマージでは Issue のワークフローが動かない」: design.md の「ファイルの構成」の `frontend/CLAUDE.md` の行(この PR は `frontend/**` に当たる) / 食い違っていた(D1-1-4)

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | test-frontend-mutation-diff.sh の `lines`(除外の一覧と stryker.config.json の一致を含む)、結合の確認 | alpine のコンテナと CI の script-tests、結合の確認は Debian のコンテナ | 一時の git のリポジトリ、frontend の1ファイルを変えたコミット、ps と Node.js 26.15.1 と依存の入ったコンテナ | テストの方針の単体テストと結合の確認。結合の確認のコンテナの作り方は無い(D1-1-2) |
| 1.2 | `lines` のテスト(足した行、書き換えた行、消しただけの行、名前だけを変えたファイル) | alpine のコンテナと CI の script-tests | 一時の git のリポジトリ | テストの方針の単体テスト |
| 1.3 | test-stryker-changed-lines-ignorer.sh(10-20行のノードの15行目)、report の判断8、結合の確認 | alpine に nodejs を足したコンテナと CI、Debian のコンテナ | 偽のノード、複数行の式の1行を変えたコミット | テストの方針。結合の確認のコンテナは無い(D1-1-2) |
| 1.4 | `report` の `no-lines` のテスト、`lines` の除外のテスト。ワークフローの `files` が0の分岐は、実際の PR の実行 | alpine と CI。実際の実行は GitHub Actions | テストのファイルだけを変えた PR | テストの方針。実際の実行をいつ誰が確かめ、どこに残すかは無い(D1-1-3) |
| 1.5 | ワークフローの `paths` を読む。actionlint | escape-hatch | なし | 部品 frontend-mutation-diff.yaml の「いつ動くか」 |
| 1.6 | 同時実行の組と `cancel-in-progress` を読む。実際の動きは PR への2回の push | GitHub Actions | 2回 push する PR | 部品の「いつ動くか」。実際の動きの確かめは無い(D1-1-3) |
| 2.1 | `report` の数え方のテスト、要約の形 | alpine と CI | 状態ごとの変異を並べた偽の mutation.json | テストの方針、データの形の要約 |
| 2.2 | `fmd_survivor_markdown` のテスト | alpine と CI | バッククォートと21行以上のコードを含む偽の result.json | テストの方針 |
| 2.3 | `report` の「生き残った変異があっても measured」のテスト | alpine と CI | 生き残った変異を含む偽の mutation.json | テストの方針 |
| 2.4 | `report` の終了コード124、準備の失敗、mutation.json が無いときのテスト | alpine と CI | 環境変数 `FMD_*` の値 | テストの方針。`FMD_LINES` `FMD_MUTATION` `FMD_OUT` にワークフローが渡す値は無い(D1-1-6) |
| 2.5 | 必須の検査の一覧を変えないことを差分で読む | PR の差分 | なし | 作らないもの、部品の役割 |
| 3.1 | test-frontend-mutation-issue.sh の `survivors`、`resolve-push`、`resolve-run`。ワークフローの2つのイベントの配線は、マージのあとの実際の実行 | alpine と CI。実際の実行は main | 偽の gh、生き残った変異のある PR のマージ | テストの方針。長い行の変異で Issue が作られない食い違いは D1-1-1。配線の確かめは無い(D1-1-3) |
| 3.2 | `survivors` の「run_started_at で最新の実行を選ぶ」のテスト | alpine と CI | 偽の gh の実行の一覧 | テストの方針 |
| 3.3 | `survivors` の HTML のコメントのある Issue のテスト | alpine と CI | 偽の gh の Issue の一覧 | テストの方針 |
| 3.4 | マージされていない PR、生き残った変異が0のテスト | alpine と CI | 偽の gh | テストの方針 |
| 3.5 | 成功でない最新の実行(前の実行は成功)のテスト | alpine と CI | 偽の gh | テストの方針 |
| 4.1 | スキルの文書を読む | なし | なし | 部品 スキル frontend-mutation-diff の「テストを足す作業の Issue の節」 |
| 4.2 | スキルの文書を読む(写しで足したテストを流して失敗を見る手順) | なし | なし | 同上。変異の列の位置が result.json に無い点は D1-1-8 |
| 4.3 | スキルの文書を読む | なし | なし | 同上 |
| 4.4 | スキルの文書を読む(PR の本文の節と行の形) | なし | なし | 同上 |
| 4.5 | スキルの文書を読む | なし | なし | 同上 |
| 4.6 | スキルの文書を読む | なし | なし | 同上 |
| 5.1 | test-frontend-mutation-issue.sh の `trial`。実際の起票はこの spec の PR のマージ | alpine と CI。実際の起票は main | 偽の gh、GNU の date | テストの方針。マージのあとの起票の確かめは無い(D1-1-3) |
| 5.2 | スキルの文書を読む(6つの数の求め方) | なし | なし | 部品 スキルの「提案する作業の Issue の節」 |
| 5.3 | スキルの文書を読む | なし | なし | 同上 |
| 5.4 | ワークフローの最後の手順と `report` の判断を読む。必須の検査の一覧を変えない | PR の差分 | なし | 部品 frontend-mutation-diff.yaml の手順8、作らないもの |
| 5.5 | スキルの文書を読む | なし | なし | 部品 スキルの「提案する作業の Issue の節」 |

### 申告

**1. テストを足す作業の Issue を、`workflow_run` と main への push の2つで動くワークフローで作る** — 全体の構成、部品 frontend-mutation-issue.yaml

- Issue の記載: なし(Issue はテストを足す作業を残す仕組みを求めていない。requirements の要件3が Issue に残すことを決めた)
- 決めたこと: 書き込みの権限を持つ別のワークフローを `workflow_run` で動かし、fork の PR の成果物を形の確認と API の突き合わせを通してから使う。zizmor の dangerous-triggers を注釈で外す
- 他にありえた選択肢: main への push だけで動かし、検査の終わりを待つ。週に1回の定期実行で、その週にマージされた PR をまとめて調べる(`workflow_run` を使わない)
- 外れていた場合: `workflow_run` は fork の PR を出した人が書いた成果物を、書き込みの権限のある実行に読み込む。確認に漏れがあれば、所有者のリポジトリに任意の本文の Issue が作られる。定期実行にすれば、危険な起動の形と注釈が要らない

**2. 変えた行の絞り込みを、公開の取り決めでない `path.hub.file.opts.filename` に頼る Ignorer で行う** — 全体の構成、部品 stryker-changed-lines-ignorer.mjs

- Issue の記載: Issue の「調べた事実」に、行の範囲で絞ると複数行の式が漏れることが書いてある(要望ではない)
- 決めたこと: 変えたファイルを丸ごと対象にし、Ignorer で変えた行に重ならないノードを外す
- 他にありえた選択肢: 変えたファイルを丸ごと測ってから結果を絞る(Stryker の外の仕組みが要らないが遅い)
- 外れていた場合: Stryker か Babel の版を上げると、検査がいつも「Stryker がエラーで止まった」で失敗するようになる。版を上げる PR の検査で気づけるが、試す期間の数(測り終えられなかった回数)が増え、提案の材料がゆがむ

**3. 絞り込みの確かめ(判断7から9)に当たったときも、検査を失敗にし「測り終えられなかった」に数える** — 部品 frontend-mutation-diff.sh の `report`

- Issue の記載: なし。要件2の4は、途中のエラーと時間の上限を挙げる
- 決めたこと: Pending の変異、変えた行に重ならない変異、一覧に無いファイルのどれかがあれば `failed` にする
- 他にありえた選択肢: 重ならない変異を数から外して `measured` にし、警告だけを要約に書く
- 外れていた場合: Stryker の位置の扱いの違いで判断8に当たる変異が出ると、その PR は毎回失敗し、Issue も作られない

**4. 試す期間の始めの日を、検査のワークフローのファイルを main に入れた最も古いコミットの日(日本の時刻)にする** — 部品 frontend-mutation-issue.sh の `trial`

- Issue の記載: 数週間とだけある。requirements が4週間と決めた
- 決めたこと: コミットの一覧の API の最も古いコミットの日から28日後を求める
- 他にありえた選択肢: Issue のワークフローが動いた日にする。所有者が日を決める
- 外れていた場合: 日がずれても、提案の時期が数日ずれるだけである

**5. 検査の時間の上限を、Stryker 105分、ジョブ120分にする** — 部品 frontend-mutation-diff.yaml

- Issue の記載: なし
- 決めたこと: 105分で打ち切り、`failed` にする
- 他にありえた選択肢: もっと短くし(30分など)、長い PR は測らない扱いにする
- 外れていた場合: 大きな PR で GitHub Actions の分が長く使われる。公開のリポジトリなので料金は増えないが、同時に動かせるジョブの枠をふさぐ

**6. テストを足す作業の Issue に、種類と場所のラベルを付けず、`mutation-survivors` だけを付ける** — 部品 ラベル mutation-survivors

- Issue の記載: なし
- 決めたこと: other の組のラベル1つだけにする
- 他にありえた選択肢: `kind/enhancement` と `area/app` か `area/dev-platform` も付ける
- 外れていた場合: 種類と場所のラベルで Issue を探す所有者の一覧から漏れる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 中 | データの形の `original` の20行の決まりと、`fmd_validate_result` の決まり | 結果のファイルを書く側と読む側で、長さの上限が合っていない。`report` は `original` と `replacement` を20行で切るが、文字の数では切らない。一方、`fmd_validate_result` は4000文字を超えると通さない。行の長い JSX などで、20行が4000文字を超える変異(ブロックを空にする変異など)が出ると、Issue のスクリプトが `survivors` の4で1で終わる。動かし直しても結果のファイルは変わらないので、その PR の Issue はいつまでも作られず、要件3の1を満たせない。生き残った変異の数も同じで、`report` は数を5000で切らないが、`fmd_validate_result` は5001以上を通さない。単体テストは書く側と読む側を別々に確かめるので、この食い違いを見つけられない | `report` が、20行に加えて4000文字でも切ることと、生き残った変異が5000を超えたときの扱い(5000で切り、残りの数を書くなど)を決める。あわせて、`report` の結果を `fmd_validate_result` に通すテストを、テストの方針に足す |
| D1-1-2 | 中 | テストの方針の「結合の確認」 | 結合の確認を「CI のランナーと同じく `ps` の入った Node.js 26.15.1 の Debian のコンテナ」で流すとしているが、そのコンテナが無い。開発環境の frontend のイメージは `node:26.15.0-bookworm-slim` で、Node.js が 26.15.0 であり、`ps` も入っていない(docker/frontend/Dockerfile 1行、frontend/CLAUDE.md 62行)。どのイメージを使うか、`ps` と pnpm と依存をどう入れるか(写しの `node_modules` は開発環境のボリュームにある)、写しをどうつなぐか、`HEAD^1` が要る `lines` のために git の履歴をどう見せるか、`KP_CHANGED_LINES_FILE` をどう渡すかが書かれていない。要件1の1と1の3を本物の Stryker で確かめる唯一の道具なので、tasks か実装で必ず止まる | 使うイメージ(版とダイジェストまで)と、そのイメージに `procps` と pnpm を入れて `pnpm install --frozen-lockfile` を流す手順と、写しのつなぎ方を決めて書く。開発環境の frontend のイメージに `procps` を入れることは「作らないもの」に挙げているので、それとの関係も書く |
| D1-1-3 | 中 | テストの方針の「結合の確認」の最後の文、部品 frontend-mutation-issue.yaml、frontend-mutation-trial-issue.yaml | ワークフローの配線(`files` が0の分岐、同時実行の取り消し、`report` への環境変数の渡し方、Issue のワークフローの `push` と `workflow_run` の2つの起動、成果物の別のワークフローからの取り出し、提案する作業の Issue の起票)を確かめる道具が、マージのあとの実際の実行しか無い。しかも、検査のワークフローを「main に入ったあとの最初の frontend の PR で Claude が確かめる」とだけあり、誰がいつ着手するか、確かめる項目、確かめたことをどこに残すかが無い。spec の PR を出した会話が終わると、その確かめは誰も覚えておらず、Issue のワークフローと試す期間の Issue の配線は一度も確かめられないまま試す期間が過ぎるおそれがある | マージのあとに確かめる項目(検査の要約と成果物、Issue のワークフローの2つの起動、提案する作業の Issue の起票)を一覧にし、それを残す場所(提案する作業の Issue の本文か、別の Issue)と、確かめるきっかけを design に書く。あわせて、spec の PR に `frontend/src` の1行を変える一時のコミットを足して検査を CI で動かし、確かめたあとに戻す、のように、マージの前に検査のワークフローを動かす手順を入れるかを決める |
| D1-1-4 | 低 | テストの方針の「この spec の PR が frontend を変えないので、PR では動かない」、失敗したときの扱いの「ラベルを足す PR は frontend を変えないので、その PR のマージでは Issue のワークフローが動かない」 | 「ファイルの構成」で `frontend/CLAUDE.md` を変えるので、この spec の PR は `frontend/**` に当たる。検査のワークフローは PR で動き(`no-lines` で成功する)、マージのときは Issue のワークフローも動く。そのときラベル `mutation-survivors` がまだ GitHub に無いことがあり、`survivors` の2でそのラベルの Issue を探す呼び出しが、ラベルが無いときにどう返るかが書かれていない。`no-lines` で終わるので Issue は作られないが、2つの文は本文の別の箇所と食い違う | 2つの文を直す。`survivors` の2の探し方が、ラベルが無いときにも失敗しないこと(空の一覧を返すこと)を書く |
| D1-1-5 | 低 | 部品 frontend-mutation-diff.yaml の「失敗したとき」の「新しい push で取り消された実行は、`cancelled` で終わり、要約を書かない」 | 手順6と7は `if: always()` で動く。`always()` は取り消された実行でも動くので、取り消された実行も `report` を呼び、Stryker の終了コードが空のため「Stryker がエラーで止まった」の要約と成果物を残す。文と手順が食い違う | 手順6と7を `if: ${{ !cancelled() }}` にするか、文を「取り消された実行も要約を書く」に直す。ジョブの上限に達したときの扱いも合わせて書く |
| D1-1-6 | 低 | 部品 frontend-mutation-diff.yaml の手順6、`report` の呼び出し方 | `report` が読む `FMD_LINES` `FMD_MUTATION` `FMD_OUT` にワークフローが渡す値が無い。とくに `mutation.json` の場所は、生成した設定で `jsonReporter` を決めていないので、Stryker の既定(`frontend/reports/mutation/mutation.json`)に頼ることになるが、それが書かれていない | 手順6に、3つの環境変数の値を書く |
| D1-1-7 | 低 | テストの方針の「コンテナの `apk add` に `nodejs` を足す」 | どのファイルを変えるのかが読めない。`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドを変えるなら、`.github/CLAUDE.md` が「ファイルの構成」に無い。変えないなら、ほかの開発者と Claude が書いてあるコマンドで Ignorer のテストを流すと、node が無いので失敗する | `.github/CLAUDE.md` を変えるかを決め、変えるなら「ファイルの構成」に足す。変えないなら、テストのファイルの冒頭に流し方を書くと決める |
| D1-1-8 | 低 | データの形の `survivors`、スキルの「テストを足す作業の Issue の節」 | `survivors` の要素は行の番号だけを持ち、列の位置を持たない。同じ行に同じ書き換え前のコードが2つあるとき(`a && b && c` など)と、20行で切ったコードの変異は、Issue の一覧だけでは写しを同じように書き換えられない(要件4の2と3)。成果物には `mutation.json` が入るが、スキルはそれを読むと書いていない | `survivors` に列の位置を足すか、スキルに、行だけで決まらない変異は成果物の `mutation.json` の `location` を読むと書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階の review と response を design で検索し、後ろの段階で書くと記録された R1-1-5(式か文かによらず、変えた行を含む範囲を書き換える変異を測る)、R1-2-1(同じコミットの検査を動かし直したときは、最後に動かした回の結果で判断する)、R1-2-2(Stryker の Ignored を測った変異に数えない)を確かめた。R1-1-5 は「全体の構成」の Ignorer の重なりの判定、R1-2-1 は `survivors` の3と4(`run_started_at` が最も新しい実行と、その `run_attempt` の成果物)、R1-2-2 は「データの形」の数え方に、そのとおりに書かれていた。requirements の新しい穴は見つからなかった。

- 往復: 1回目 / 高0 中3 低5

## サイクル1 往復2(2026-12-20)

### 審査の範囲

範囲: 差分

- 概要、使う既存の仕組み、全体の構成の2段落目、ラベル mutation-survivors、安全、性能の書き換え: 書き方の点検による直しで、中身が変わっていないかを読んだ。変わっていなかった
- 使う既存の仕組みと frontend-mutation-diff.yaml の役割から消えた文(「新しいライブラリは足さない」「下限は持たず、必須の検査の一覧にも登録しない」「Ignorer が例外を投げ…」): 消えた中身が本文のほかの箇所に残っているかを確かめた。「プロジェクトの決まりを守っているか」の新しいライブラリの追加、「作らないもの」の3つ目、stryker-changed-lines-ignorer.mjs の「失敗したとき」に残っていた。要件2の3、2の5、5の4の裏付けは消えていない
- frontend-mutation-diff.yaml の手順6・7と「失敗したとき」(D1-1-5): `!cancelled()` に変えたので、手順8と要件2の4(理由の表示)とのつながりと、ジョブの上限の扱いを読んだ
- frontend-mutation-issue.sh の `survivors` の2と3、「失敗したときの扱い」のラベルの行(D1-1-4): ラベルで探す API に変えたので、`survivors` の2と、テストの方針の `survivors` の単体テストと、ラベルの節を読んだ。この spec の PR のマージの push で `survivors` が通る道筋を、`survivors` の1から6でたどった
- データの形の `survivors_omitted`、切り方、`fmd_validate_result`、要約、Issue の本文(D1-1-1): 書く側(`report`)と読む側(`fmd_validate_result`)の上限と件数の決まりが合うかと、テストの方針の `report` のテストを読んだ
- テストの方針の手元の結合の確認(D1-1-2): docker/frontend/Dockerfile、frontend/package.json、.github/actions/frontend-setup/action.yml、compose.yaml、.claude/scripts/parallel/run-check.sh の node_modules の扱いと突き合わせた
- テストの方針のマージの前に CI で動かす確認とマージのあとの確認、提案する作業の Issue の本文、スキルの提案する作業の Issue の節(D1-1-3): `/ship-it` の見届けの手順(.claude/skills/ship-it/SKILL.md)、画面のファイルの判定(.github/scripts/check-screen-files.sh)、Relock Actions が足すコミットの起動(.github/workflows/relock-actions.yaml)と突き合わせた
- 前の段階の記録で design に回した R1-1-5、R1-2-1、R1-2-2: 差分が `survivors` の3と数え方の近くを直したので、そのとおりに書かれたままかを確かめた。全体の構成の2段落目、`survivors` の3と4、データの形の数え方に残っていた

### 実ファイルで確かめた文

- 手元の結合の確認の4「開発環境の frontend のイメージと同じく、`packageManager` の版の pnpm を `npm install -g --ignore-scripts` で入れる」: docker/frontend/Dockerfile 3-13行 / 合っていた
- 手元の結合の確認の4「`frontend/package.json` の `packageManager`」: frontend/package.json 5行(`pnpm@11.29.0`) / 合っていた
- 手元の結合の確認の2「このイメージの Node.js は、CI と同じ 26.15.1」: .github/actions/frontend-setup/action.yml 18行(`node-version: '26.15.1'`)、docker/frontend/Dockerfile 1行(開発環境は 26.15.0) / 合っていた(CI の版と同じ。開発環境のイメージと別のイメージにしたことも本文に書かれている)
- 手元の結合の確認の4「依存は写したフォルダの `frontend/node_modules` に入り、開発環境の volume は使わない」: compose.yaml 89-92行、.claude/scripts/parallel/run-check.sh 80-82行(開発環境と品質チェックは node_modules をボリュームに置く) / 合っていた(今の仕組みと別の置き方をすると書いてあり、今の仕組みについての誤りは無い)
- 手元の結合の確認の2「イメージのダイジェスト `sha256:91800df0…`(2026-12-20 に `docker buildx imagetools inspect` で確かめた)」: リポジトリの外のイメージの登録で、審査役は Bash で `gh issue view` しか動かせないので開けなかった。リポジトリのファイルには、このダイジェストを書いたものは無い
- `survivors` の2「ラベルがまだ GitHub に無いときは、この API は空の一覧を返す(2026-12-20 に確かめた)」: GitHub の API の動きで、審査役は開けなかった。いつ何をどう確かめたかは書かれている
- `survivors` の2「`user.login` が `github-actions[bot]` の Issue」: .github/scripts/container-scan-issue.sh 26行・65行(前の往復で確かめた、同じ形の今ある仕組み) / 合っていた
- 手順6・7と「失敗したとき」「`always()` は取り消された実行でも手順を動かす」: GitHub Actions の式の関数の動き(`always()` は取り消されたときも真、`cancelled()` は取り消されたときに真) / 合っていた
- マージの前に CI で動かす確認「検査のワークフローは、`pull_request` では PR の中のワークフローのファイルで動く」と「失敗したときの扱い」の「この PR の最後のコミットの検査は `no-lines` で終わる」: .github/workflows/relock-actions.yaml 57行・88-91行(Relock Actions は GitHub App のトークンで PR にコミットするので、そのコミットにも `pull_request` の検査が動く。最後のコミットが Relock のコミットでも、`frontend/src` の差分は無く `no-lines` になる) / 合っていた
- マージの前に CI で動かす確認「一時のコミットを、承認を頼む前に戻す」と画面のファイルの判定: .github/scripts/check-screen-files.sh 1-31行(PR のファイルの一覧で判定するので、戻したあとは数えない) / 合っていた
- マージのあとの確認「マージを見届けた Claude とは、`/ship-it` を動かした会話の Claude である」: .claude/skills/ship-it/SKILL.md 187行・242-254行(承認を待つコマンドを裏で動かし、マージされるまで見届ける)、454-470行(マージのあとに tasks.md に `- [ ]` が残れば続きを案内する) / 合っていた
- 失敗したときの扱い「この spec の PR は `frontend/CLAUDE.md` を変える」: design.md の「ファイルの構成」の `frontend/CLAUDE.md` の行 / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | 手元の結合の確認、マージの前に CI で動かす確認 | `node:26.15.1-bookworm-slim` のコンテナ、CI の検査「Frontend Mutation Diff」 | 作業フォルダの外の写し、procps・git・jq・pnpm、2つのコミット、`KP_CHANGED_LINES_FILE`、`frontend/src` の1行を変える一時のコミット | テストの方針の「手元の結合の確認」の1から7、「マージの前に CI で動かす確認」 |
| 1.3 | 手元の結合の確認(複数行の式の1行を変える) | 同上のコンテナ | 複数行の式の1行を変えたコミット | テストの方針の「手元の結合の確認」の5と7 |
| 1.5 | ワークフローの `paths` を読む。この spec の PR は `frontend/CLAUDE.md` を変えるので、CI の確認では動かない場合を作れない | PR の差分 | なし | 部品 frontend-mutation-diff.yaml の「いつ動くか」。「マージの前に CI で動かす確認」が1の5を挙げる点は D1-2-1 |
| 1.6 | 一時のコミットと戻すコミットの2回の push で、検査が2回動くこと | CI の検査 | 2回の push | テストの方針の「マージの前に CI で動かす確認」 |
| 2.1 | `report` の単体テストと、CI の検査の要約と成果物を読む | alpine のコンテナと CI | 偽の mutation.json、一時のコミット | テストの方針の `report` と「マージの前に CI で動かす確認」 |
| 2.2 | `fmd_survivor_markdown` の単体テスト、要約の `survivors_omitted` の書き方 | alpine のコンテナと CI | 5001件の変異を含む偽の mutation.json | テストの方針の `report` と `fmd_survivor_markdown`、データの形の要約 |
| 2.4 | `report` の単体テスト。取り消された実行は要約を残さない | alpine のコンテナと CI | 環境変数 `FMD_*`(値は D1-1-6 で tasks に回した) | 部品 frontend-mutation-diff.yaml の手順6・8と「失敗したとき」 |
| 3.1 | `report` が書いた result.json を `fmd_validate_result` に通すテスト、`survivors` の単体テスト、マージのあとの確認の項目2と3 | alpine のコンテナと CI、main | 3900文字を超える `original`、5001件の変異、偽の gh | テストの方針の `report`、`survivors`、「マージのあとの確認」、スキルの提案する作業の Issue の節 |
| 3.3 | `survivors` の HTML のコメントのある Issue のテスト。ラベルが無いときの API の動き | alpine のコンテナと CI | 偽の gh のラベルで探した Issue の一覧 | `survivors` の2、テストの方針の `survivors` |
| 5.1 | `trial` の単体テスト、マージのあとの確認の項目1 | alpine のコンテナと CI、main | 偽の gh、GNU の date | テストの方針の `trial` と「マージのあとの確認」 |

### 申告

差分で新しく決めたことのうち、他にありえた選択肢があり、外れていたときの手戻りが大きいもの。

**1. ワークフローの配線を、この spec の PR に一時のコミットを足して CI で動かし、承認を頼む前に戻して確かめる** — テストの方針の「マージの前に CI で動かす確認」

- Issue の記載: なし
- 決めたこと: この spec の PR に `frontend/src` の1行を変える一時のコミットを足して検査を `measured` で動かし、確かめたら戻すコミットを push する
- 他にありえた選択肢: 別の下書きの PR で確かめる。マージのあとの最初の frontend の PR で確かめる
- 外れていた場合: 戻す前に所有者が承認すると、一時のコミットが main に入る。動きの変わらない書き方の変更なので、アプリの動きは変わらない

**2. 生き残った変異が5000件を超えた PR では、`result.json` と要約と Issue に最初の5000件だけを書き、残りは成果物の `mutation.json` に置く** — データの形

- Issue の記載: なし
- 決めたこと: 5000件で切り、書かなかった件数を `survivors_omitted` に書く
- 他にありえた選択肢: 5000件を超えたら `failed` にする。上限を上げる
- 外れていた場合: 5000件を超える PR はまれで、超えた分は成果物の保持の90日のあとに読めなくなる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 低 | テストの方針の「マージの前に CI で動かす確認」の末尾の「(要件1の1、1の5、1の6、2の1)」 | この spec の PR は `frontend/CLAUDE.md` を変えるので、いつも `paths: frontend/**` に当たる。そのため、この確認では、`frontend/` を変えない PR で検査が動かないこと(要件1の5)を確かめられない。1の5を確かめるのは、ワークフローの `paths` を読むことだけである | 括弧の中から1の5を外す |
| D1-2-2 | 低 | テストの方針の「手元の結合の確認」の1 | `git archive HEAD` は HEAD のコミットの中身を写すので、作業フォルダのまだコミットしていない変更は写らない。`/kiro-impl` は確認役が通したあとにコミットするので、タスクの確かめの中で結合の確認を流すと、写しに新しいスクリプトが無く、確認がすぐに失敗する(気づけるので手戻りは小さい) | 「作業フォルダの中身」を「HEAD のコミットの中身」に直し、結合の確認を、スクリプトをコミットしたあとのタスクで流すと tasks で決める |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階の review と response を design で検索し、後ろの段階で書くと記録された R1-1-5、R1-2-1、R1-2-2 が、差分のあとも全体の構成の2段落目、`survivors` の3と4、データの形の数え方にそのとおりに書かれていることを確かめた。requirements の新しい穴は見つからなかった。

前の往復の指摘の直しの確かめ: D1-1-1 は、`report` が20行と3900文字で切り、5000件で切って `survivors_omitted` に残りの件数を書くので、`fmd_validate_result` の4000文字と5000件と件数の和の決まりを必ず満たす。書いた結果を読む側に通すテストも足された。D1-1-2 は、イメージ、入れる道具、pnpm の入れ方、写しとコミットの作り方、環境変数の渡し方が書かれた。D1-1-3 は、マージの前の CI の確認と、マージのあとの3つの項目と、確かめる人と、結果を書く場所と、取りこぼしたときのスキルの手順が書かれた。D1-1-4 と D1-1-5 は、本文の食い違いが消えた。

- 往復: 2回で収束 / 未解決: 0件
