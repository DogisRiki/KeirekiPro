## サイクル1 往復1(2026-12-20)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- タスク1.1「`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドの `apk add` に `git` を足し、`stryker.config.json` を `/t/frontend/` に写す形にする」: .github/CLAUDE.md 44-50行(元のコマンドは `bash jq coreutils` だけを入れ、`/w/.github` だけを写す) / 合っていた
- タスク1.1「テストを `lib-test.sh` の形で作り、`KP_TEST_CASE` で場合を選ぶ」: .github/scripts/tests/lib-test.sh 1-54行 / 合っていた
- タスク1.1・1.2「`frontend/stryker.config.json` の `mutate` と、写すほかの値」: frontend/stryker.config.json 1-23行 / 合っていた
- タスク1.3「CI の `ubuntu-latest` には node がある」: .github/workflows/guardrails.yaml 67-68行(`node .github/scripts/tests/test-release-gate.mjs`) / 合っていた
- タスク4「`FMD_MUTATION` は Stryker の既定の出力 `frontend/reports/mutation/mutation.json`」: frontend/stryker.config.json 1-23行(`jsonReporter` の出力先を変える設定が無い) / 合っていた
- タスク4「actionlint は `guardrails.yaml` の「Lint workflows (actionlint)」と同じコマンド」: .github/workflows/guardrails.yaml 50-54行 / 合っていた(コマンドが `$PWD` を使う点は T1-1-3)
- タスク4「zizmor は `.github/CLAUDE.md` の「zizmor の指摘を直す」のコマンド」: .github/CLAUDE.md 30-37行 / 合っていた
- タスク4・実装のメモ「`check-action-pinning.sh` と shellcheck のコマンドは `git ls-files` で検査するファイルを集める」: .github/scripts/check-action-pinning.sh 40行、.github/CLAUDE.md 75行 / 合っていた
- タスク4「Relock Actions が `actions.lock` を作り直す」: .github/CLAUDE.md 15-28行 / 合っていた
- タスク4「`.github/audit/required-checks.json`」: ファイルがある(Glob) / 合っていた
- タスク6.3「`ALWAYS` に名前の順の位置に足す」「`test-run-script-tests.sh` の場合 `workflow` が `ALWAYS` の一覧のファイルがすべてあることを確かめる」: .github/scripts/run-script-tests.sh 31-49行、.github/scripts/tests/test-run-script-tests.sh 155-164行 / 合っていた
- タスク6.3「新しい3つのテストを足しても、ほかの場合が崩れない」: test-run-script-tests.sh 36-45行・104-117行(偽のテストの大きさは n×10 で、extra の500より小さいまま) / 合っていた
- タスク8「`gate-work.sh open` は、コミットしていない変更や追跡されていないファイルがあると止まる」: .claude/scripts/gate-work/gate-work.sh 315-318行(`git status --porcelain`) / 合っていた
- タスク8「`labels.json` は外の作業フォルダで書き換える」: .claude/scripts/gate-guard/protected.json 17行、.github/CLAUDE.md 7行 / 合っていた
- タスク8「`test-sync-labels.sh` を `gate-work.sh container` で、`test-check-issue-labels.sh` を `gate-work.sh run` で流す」: .claude/skills/gate-work/SKILL.md 101-102行、.github/scripts/tests/test-sync-labels.sh と .claude/hooks/tests/test-check-issue-labels.sh がある(Glob) / 合っていた
- タスク8「group `other` のラベルを足しても `test-sync-labels.sh` が通る」: test-sync-labels.sh 806-831行(group `other` のラベルは GitHub の今の状態に先に入れてあり、作るラベルの数に入らない) / 合っていた
- タスク8「色 `fbca04` はほかのラベルと重ならない」: .github/labels.json 1-154行 / 合っていた
- タスク7「`frontend/CLAUDE.md` の変異テストの箇条」「`tech.md` のミューテーションの行」: frontend/CLAUDE.md 62-63行、.kiro/steering/tech.md 67行 / 合っていた
- 完了条件4「`tech.md` の「テストの完全性」」: .kiro/steering/tech.md 69-74行 / 合っていた
- 実装のメモ「kiro-impl はタスクの確認のあとにコミットする」: .claude/skills/kiro-impl/SKILL.md 128行 / 合っていた
- 実装のメモ「GitHub Actions の環境変数を入れた形」: .github/CLAUDE.md 59-70行 / 合っていた
- 実装のメモ「Relock Actions のコミットを取り込まないと、次の push が拒まれる」: .github/CLAUDE.md 23-24行 / 合っていた
- 実装のメモ「`/ship-it` の「外の作業フォルダで作業しているときの手順」」: .claude/skills/ship-it/SKILL.md 484行 / 合っていた
- 実装のメモ「画面のファイルを変えると所有者の画面確認を求める。`frontend/src/lib/` と `frontend/src/utils/` は画面のファイルでない」: .github/scripts/check-screen-files.sh 9-15行・52-53行、.claude/skills/ship-it/SKILL.md 165行 / 合っていた
- 実装のメモ「`frontend/src/lib/` か `frontend/src/utils/` の下に、テストのある `.ts` のファイルがある」: frontend/src/lib/csrf.ts と __tests__/csrf.test.ts など(Glob) / 合っていた
- 実装のメモ「push が止まったら vuln-review のスキルに従う」: .claude/skills/vuln-review/SKILL.md がある、ship-it SKILL.md 97-107行 / 合っていた
- タスク5.1「alpine の元のコマンドには時間帯の情報が無い」: .github/CLAUDE.md 49行・64行(`apk add` に `tzdata` が無い) / 合っていた(musl が UTC に戻る動きは、リポジトリのファイルでは確かめられない)

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| テスト `test-frontend-mutation-diff.sh`(`lines:` の場合と引数の誤りの場合) | 1.1 | 1.1 | 前 |
| テスト `test-frontend-mutation-diff.sh`(`config:` の場合) | 1.1(ファイル)、1.2(場合) | 1.2 | 前 |
| テスト `test-frontend-mutation-diff.sh`(`markdown:` `validate:` の場合) | 1.1(ファイル)、2.1(場合) | 2.1 | 前 |
| テスト `test-frontend-mutation-diff.sh`(`report:` の場合)と、jq で作る偽の `mutation.json` | 1.1(ファイル)、2.2(場合) | 2.2 | 前 |
| テスト `test-frontend-mutation-diff.sh`(`summary:` の場合) | 1.1(ファイル)、2.3(場合) | 2.3 | 前 |
| 関数 `fmd_validate_result`(`report:` の validate に通る場合と、タスク3の確かめ) | 2.1 | 2.2、3 | 前 |
| テスト `test-stryker-changed-lines-ignorer.sh` | 1.3 | 1.3 | 前 |
| 手元の結合の確認のスクリプト(作業フォルダの外)とイメージ | 3 | 1.1-1.3、2.1-2.3 | 前(3はそれらのコミットのあと) |
| actionlint、zizmor、`check-action-pinning.sh` | 既にある | 4、6.1、6.2 | 前 |
| `git diff origin/main -- .github/audit/required-checks.json` | 既にある | 4 | 前 |
| テスト `test-frontend-mutation-issue.sh` と偽の `gh` | 5.1 | 5.1-5.4、6.1、6.2 | 前 |
| テスト `test-run-script-tests.sh` の場合 `workflow` | 既にある | 6.3 | 前 |
| 確認役が SKILL.md の手順の文を読むこと | 7 | 7 | 前 |
| テスト `test-sync-labels.sh` と `test-check-issue-labels.sh` | 既にある | 8 | 前 |
| 一時のコミットで検査を動かす確認(実装のメモ「出荷のときの確認」) | 実装のメモ(PR を出したあと) | 4 | 後ろ。ただし `pull_request` の検査は PR の中でしか動かないので、design のテストの方針の決めのとおりで、外れではない |

### 申告

**1. スキル `frontend-mutation-diff` に自動のテストを作らない** — タスク7

- Issue の記載: 「生き残った変異の一覧を、Claude がテストを足すときの材料に使う」「実測のあとで、Claude が…所有者に提案する」。スキルの確かめ方の記載は無い
- 決めたこと: SKILL.md の確かめを、確認役が受入基準ごとに対応する文を読むことと、2種類の Issue に初めて着手した会話で確かめることにした
- 他にありえた選択肢: SKILL.md の節と決まった言い回し(「アプリの動きが変わらない」「今のテストが気づいている」「main で行が書き換えられたか消えた」、`gh run list` の数の求め方など)があるかを grep で確かめるシェルのテストを足す
- 外れていた場合: スキルの手順に要件4・5の受入基準の抜けがあっても、最初のテストを足す作業の Issue か、4週間後の提案の Issue に着手するまで気づかない。提案の Issue は4週間後なので、要件5の2から5の抜けが分かるのは最も遅い

**2. 新しいテストを流すコマンドを、`.github/CLAUDE.md` ではなく、テストのファイルの冒頭に書く** — タスク1.1、1.3、5.1

- Issue の記載: なし
- 決めたこと: `git` と `nodejs` と `tzdata` を足したコンテナのコマンドを、各テストのファイルの冒頭に書き、`.github/CLAUDE.md` を変えない(design の記録 D1-1-7 で tasks に回した決め)
- 他にありえた選択肢: `.github/CLAUDE.md` の「シェルのスクリプトのテスト」に、道具を足す場合の書き方を1つ足す
- 外れていた場合: あとでこのテストを直す Claude が冒頭のコマンドを読まずに `.github/CLAUDE.md` の元のコマンドで流すと、`git` か `nodejs` か `tzdata` が無いことで落ちるか、日の計算が UTC のまま通る。冒頭のコマンドを読めば避けられる

**3. ラベルの色を `fbca04` に決めた** — タスク8

- Issue の記載: なし。design にも色の決めが無い
- 決めたこと: ほかのラベルと重ならない `fbca04`
- 他にありえた選択肢: ほかの色
- 外れていた場合: 色を変える小さな変更が要るだけで、動きは変わらない

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-1-1 | 低 | tasks.md タスク1.2、2.1-2.3、3、5.2-5.4、6.1-6.3 | `.kiro/settings/rules/spec-writing.md` 178行は「道具を使うタスクの `_依存:_` に、道具を作るタスクの番号を書く」と決めているが、`_依存:_` があるのは5.1(2.1)だけである。たとえば、5.2-5.4 は5.1が作るテストと偽の `gh` を使い、3は2.1の `fmd_validate_result` と1.x・2.xのコミットを使い、6.3の場合 `workflow` は1.1・1.3・5.1が作るファイルがあることを確かめる。並びは正しく、kiro-impl はタスクを順に1つずつ進める(kiro-impl SKILL.md 184行)ので、実装の手戻りにはならない。点検の記録(tasks-style.md)は、目印を足すと決めごとが変わるとして直さなかった | 各タスクに `_依存:_` を足す(1.2・2.1→1.1、2.2→1.1, 2.1、2.3→2.2、3→1.2, 1.3, 2.3、5.2→5.1、5.3→5.2、5.4→5.1、6.1→5.3、6.2→5.4、6.3→1.1, 1.3, 5.1) |
| T1-1-2 | 低 | tasks.md タスク2.2、5.1、5.2、5.4 | design の部品に書いた動きのうち、テストの場合が無いものがある。(1) `trial` が `github-actions[bot]` の作った Issue の HTML のコメントだけを見ること(design.md 256行・258行。`survivors` には場合「github-actions[bot] でない利用者が書いた HTML のコメントでは止まらない」があるが、`trial` には無い)、(2) `gh` の呼び出しを1回ごとに60秒で打ち切ること(design.md 260行)、(3) `survivors` の手順3の、実行が1つも無ければ終えること、(4) `report` の判断6の、`mutation.json` が読めなければ `failed` にすること。design のテストの方針はこれらを求めていないので欠落ではないが、実装で抜けても確認役しか気づけない | 5.4に「trial: github-actions[bot] でない利用者が書いた HTML のコメントでは止まらない」、5.1に「gh の呼び出しを60秒で打ち切る」(`test-sync-labels.sh` 766-788行に同じ形の場合がある)、5.2に「survivors: 実行が無ければ作らない」、2.2に「report: 読めない mutation.json で failed にする」を足す |
| T1-1-3 | 低 | tasks.md タスク4の完了の確かめ方 | 「actionlint(`guardrails.yaml` の「Lint workflows (actionlint)」と同じコマンド)」は、guardrails.yaml 54行の `docker run --rm -v "$PWD:/repo" …` を指す。Windows の Claude の Bash では `$PWD` が `/c/…` の形になり、ルートの CLAUDE.md の Git規約は `docker` に `/c/…` の形を渡さないと決めている。そのまま打つと、手元で失敗するか、Claude が形を直すことになる | 手元のコマンドを `docker run --rm -v "$(pwd -W):/repo:ro" -w /repo rhysd/actionlint:1.7.12 -color` と書く(版は guardrails.yaml と同じにする) |

### 前の段階への指摘

前の段階の記録で tasks に回した D1-1-6(`FMD_LINES` `FMD_MUTATION` `FMD_OUT` の値)はタスク4に、D1-1-7(Ignorer のテストを流すコマンド)はタスク1.3に、D1-1-8(`mutation.json` の `location` を読むこと)はタスク7に、D1-2-1(要件1の5の確かめ方)はタスク4に、D1-2-2(`git archive HEAD` をコミットのあとに使うこと)はタスク3に、記録のとおりに書かれていた。requirements の記録には tasks に回した食い違いが無かった。新しく見つけた前の段階の穴は無い。

- 往復: 1回目 / 高0 中0 低3
- 往復: 1回で収束 / 未解決: 0件
