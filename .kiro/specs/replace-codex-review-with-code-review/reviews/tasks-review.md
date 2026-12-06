# tasks のレビュー

## サイクル1 往復1(2026-12-05)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- タスク 1.1「消すファイルは7つで、呼ぶ箇所は `guardrails.yaml` のテストのステップと `test-claude-auto-fix-workflows.sh` の偽のスクリプトの一覧」: `.github/workflows/guardrails.yaml` 130-133行、`.github/scripts/tests/test-claude-auto-fix-workflows.sh` 365-369行、消す名前での検索(ほかに呼ぶ箇所は `codex-review.yml` と `verified-codex/action.yml` だけ) / 合っていた
- タスク 1.1「`test-claude-auto-fix-workflows.sh` に場合 `target_cooldown_judge` `target_cooldown_signature` `target_cooldown_signature_fail` がある」: 同ファイル 1004行、1103行、1135行 / 合っていた
- タスク 1.1 と 2.1「`test-claude-auto-fix-workflows.sh` を alpine:3 のコンテナで流す」と、実装のメモ「コンテナに、テストが使う `bash`、`jq`、`perl`、`curl`、`git` を足す」: 同ファイル 78行(`yq` が無ければ 1 で終わる)、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」(`coreutils` を足す形) / 食い違っていた(T1-1-1)
- タスク 1.2「期待一覧を読む4つのテストと、`test-claude-auto-fix-sweep.sh` の場合 `red_check`」: `test-claude-auto-fix-sweep.sh` 16-17行と310行、`test-lib-claude-auto-fix.sh` 178-199行(実物の期待一覧を読む) / 合っていた
- タスク 1.2 と 1.3「`test-check-canary-results.sh` は実物の期待一覧を読む場合を持ち、`paused` の項目は `codex-review` だけ」: `test-check-canary-results.sh` 400行、`.github/audit/required-checks.json` 3-31行(`paused` は13行の1件だけ) / 合っていた
- タスク 1.3「`.github/CLAUDE.md` の「期待一覧を変えるとき」に挙げた3本のテスト」: `.github/CLAUDE.md` の同じ節 / 合っていた
- タスク 1.3「停止中の見本を `escape-hatch` に替えると、種類 `skipped-test` が停止中になる」: `test-check-canary-results.sh` 314行(`skipped-test` の期待する検査は `escape-hatch`)、319-324行 / 合っていた
- タスク 1.4「`labels.json` の `codex-overruled` と `test-sync-labels.sh` の期待の一覧」: `.github/labels.json` 118行、`test-sync-labels.sh` 811行 / 合っていた
- タスク 1.5「`usage-config.json` は `report.pl` と `github.pl` が読む」: `report.pl` 31行、`github.pl` 876行(`extract.pl` 1158行と `usage.sh` 39行も読む) / 合っていた
- タスク 1.5「`.claude/scripts/usage/tests/` に `test-report.sh` `test-github.sh` `test-usage.sh` `test-extract.sh` がある」: 同フォルダの一覧 / 合っていた
- タスク 2.1、2.2、2.3「`export CTR_NPM_REGISTRY=…` は `test-check-ci-tool-release-age.sh` の92行、`test-lib-ci-tool-releases.sh` の92行、`test-ci-tool-version-update.sh` の133行」: それぞれの行 / 合っていた
- タスク 2.1「`claude-auto-fix-target.yaml` の道具の名前の `case`」と「`test-lib-ci-tool-versions.sh` の場合 `scan_npx` と `dev_from_repo`」: `claude-auto-fix-target.yaml` 867行、`test-lib-ci-tool-versions.sh` 187行と514行 / 合っていた
- タスク 2.2「`test-lib-ci-tool-releases.sh` の場合 `list_codex_cpu` `list_no_prerelease` `list_ts_format` `list_other_major` `notes_url` `fetch_fail` `field_missing`」: 同ファイル 183行、211行、291行、310行、331行、344行、370行 / 合っていた
- タスク 2.3「`CACHE` と `ERRF` と `trap`、場合 `codex_once`」: `ci-tool-version-update.sh` 60-62行、88行、502行、`test-ci-tool-version-update.sh` 892行。2つのファイルで大文字と小文字を区別せずに `cache` を探すと、出るのは消す5行だけ / 合っていた
- タスク 2.4「`verify-ci-tool.sh` の `NPM_REGISTRY` と `integrity_of`、`test-verify-ci-tool.sh` の場合 `args`」: `verify-ci-tool.sh` 80行、131行、351行、428行、`test-verify-ci-tool.sh` 855行 / 合っていた
- タスク 2.5「実物の対象の一覧の数の期待」: `test-collect-inventory.sh` 233行(今は14)、236行、243行、246-248行 / 合っていた
- タスク 3「SKILL.md の手順の番号は1から8」と「`test-check-ship-watch-before-stop.sh` がある」: `.claude/skills/ship-it/SKILL.md` 16行、36行、40行、47行、58行、105行、116行、300行、`.claude/hooks/tests/` の一覧 / 合っていた
- タスク 4.1「`CLAUDE.md` の3か所、README の13か所、README の367-369行と446行」: `CLAUDE.md` 6行、43行、106行、`README.md` 52行、67-68行、99行、101行、107行、117行、122行、126行、133行、146行、311行、325行、339行、367-369行、393行、423行、445行、446行 / 合っていた
- タスク 4.2「6つのファイルの `自動レビュー`」: `.claude/skills/file-issue/SKILL.md` 204行と237行(ほかの5つには無い) / 合っていた
- タスク 4.3「2つのファイルの `自動レビュー` と `クロスレビュー` と `codex`」と「`test-inject-writing-rules.sh` がある」: `owner-writing-examples.md` 19-43行、351行、364行、369行、478-486行、712行、719行、1115-1121行、1260-1264行、`owner-writing.md` 302-323行と695行、`.claude/hooks/tests/` の一覧 / 合っていた
- タスク 5.1「`koalaman/shellcheck:v0.11.0` と、`guardrails.yaml` と同じ版の actionlint」: `guardrails.yaml` 50行(`rhysd/actionlint:1.7.12`)と60行 / 合っていた
- タスク 5.2「残す行は `test-render.sh` の162行と、`test-lib-claude-auto-fix.sh` の53行と307行」と「残る設定 `NPM_REGISTRY_BASE`」: それぞれの行、`check-dependency-cooldown.sh` 90行、`cooldown-check-signer.sh` 58行、`pre-push-cooldown.sh` 26行 / 合っていた
- タスク 5.2「この spec のフォルダの名前のほかに、名前に codex を含む git の管理するファイルは、消す5つだけ」: ファイルの名前の検索、`.gitignore` 5行(`.claude/.state/` は管理の外) / 合っていた
- 実装のメモ「場合の名前を `KP_TEST_CASE` に入れて選んで流せないテストは、6つである」: `KP_TEST_CASE` の検索(6つは持たない。タスク 1.5 が流す `test-usage.sh` と `test-extract.sh`、タスク 3 と 4.3 が流す `test-check-ship-watch-before-stop.sh` と `test-inject-writing-rules.sh` も持たない) / 食い違っていた(T1-1-2)
- 実装のメモ「`test-install-verified-terraform.sh` は `zip` を、`test-check-dependency-cooldown.sh` と `test-cooldown-check-signer.sh` は `openssl` を使う」: 3つのファイルの検索 / 合っていた
- 実装のメモ「`check-ci-tool-placement.sh` は、版の一覧と部品の版の一覧の対象を読む」: `check-ci-tool-placement.sh` 35-36行 / 合っていた
- 完了条件の4つ目「`.kiro/steering/tech.md` の「テストの完全性」」: `tech.md` 63行 / 合っていた
- 実装のメモ「手元の PC には `jq` が無い」: 審査役はコマンドを動かせないので確かめていない(T1-1-5 に書き方の指摘)

### 確かめの道具を作るタスク

この spec は新しいテストを作らない。道具は今あるテストで、「作るタスク」の欄には、そのテストを直すタスクを書いた。

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `git ls-files` と `git grep`(タスクごとの残りの確かめ) | 無い(今あるコマンド) | 1.1〜4.3 | 前 |
| `test-claude-auto-fix-workflows.sh` の3つの場合 | 1.1(偽のスクリプトの一覧を直す) | 1.1、2.1 | 前 |
| `test-check-audit-skipped-required.sh`、`test-check-audit-dependabot-stuck.sh`、`test-claude-auto-fix-sweep.sh`、`test-lib-claude-auto-fix.sh` | 1.2 | 1.2 | 前 |
| `test-check-canary-results.sh` | 1.3 | 1.2(期待一覧)、1.3 | 前(1.2 はこのテストを 1.3 に回すと書き、1.3 に `_依存: 1.2_` がある) |
| `test-sync-labels.sh` | 1.4 | 1.4 | 前 |
| `test-report.sh`、`test-github.sh` | 1.5 | 1.5 | 前 |
| `test-usage.sh`、`test-extract.sh` | 無い(直さない) | 1.5 | 前 |
| `test-lib-ci-tool-versions.sh`、`test-check-ci-tool-release-age.sh`、`test-check-ci-tool-placement.sh` | 2.1 | 2.1 | 前 |
| `test-lib-ci-tool-releases.sh`(`fetch_fail` を壊して確かめる写しを含む) | 2.2 | 2.2 | 前 |
| `test-ci-tool-version-update.sh` | 2.3 | 2.3 | 前 |
| `test-verify-ci-tool.sh` | 2.4 | 2.4 | 前 |
| `test-collect-inventory.sh`、`test-inventory.sh`、`test-vuln-watch.sh` | 2.5 | 2.5 | 前 |
| `test-check-ship-watch-before-stop.sh` | 無い(直さない) | 3 | 前 |
| `test-inject-writing-rules.sh` | 無い(直さない) | 4.3 | 前 |
| alpine:3 のコンテナと、足す道具の一覧(実装のメモ) | 無い(メモが一覧を決める) | 1.1〜2.5、5.1 | 前(一覧に `yq` が無い。T1-1-1) |
| 実物のリポジトリで流す `check-ci-tool-placement.sh` | 無い(今あるスクリプト) | 1.1、2.1、2.5(流すのは 5.1) | 前 |
| shellcheck と actionlint のイメージ、`/verify-all` | 無い(今あるもの) | 1.1〜4.3(流すのは 5.1) | 前 |
| 3つの探し方(消した名前の残り) | 無い(design のコマンド) | 1.1〜4.3(流すのは 5.2) | 前 |
| この変更の PR の `/ship-it`(出荷の前の審査の段) | 3 | 3(確かめるのは 6.1) | 前 |
| `gh issue view`、`gh label list`、`gh pr checks --required` | 無い(今あるコマンド) | 6.1、6.2 | 前 |

### 申告

**1. 出荷の手順と文書の受入基準を、テストではなく design.md との照合で確かめる** — タスク 3、4.1、4.2、4.3 と、実装のメモの6つ目

- Issue の記載: なし
- 決めたこと: 要件6の受入基準1〜6と要件3の受入基準2〜4を、直した文を design.md と照合して確かめ、要件6の実際の動きはこの変更の PR の出荷(タスク 6.1)で1回だけ確かめる
- 他にありえた選択肢: SKILL.md に要る文があることを機械で確かめるテストを足す
- 外れていた場合: 出荷の前の審査の段に抜けがあっても、この PR の出荷で通らなかった道筋(開いた PR があるとき、`gh pr list` が3回失敗したとき、`/code-review` が結果を返さないとき)は、誰も確かめないまま残る

**2. 見本を替えたテストのうち、対象のコードを壊して失敗を確かめるのは3つの場合だけにする** — 実装のメモの5つ目

- Issue の記載: なし
- 決めたこと: 壊して確かめるのは、タスク 1.3 の停止中の見本、タスク 2.2 の `fetch_fail`、タスク 2.5 の npm の型の見本にする。名前だけを替える見本(タスク 1.2 の `paused-check`、タスク 2.1 の `@example/tool`、タスク 2.3 の `guardrails.yaml`)は壊して確かめない
- 他にありえた選択肢: 見本を替えたすべての場合で壊して確かめる
- 外れていた場合: 名前を替えた見本が、対象の処理を通らずに通る形になっていても気づかない。止めた検査を直す対象にしないことを確かめる場合(タスク 1.2)は、何も起きないことを期待するので、この外れ方をしやすい

**3. `.github/scripts/tests/` のテストを、タスクごとにコンテナで流す** — 実装のメモの1つ目

- Issue の記載: なし
- 決めたこと: `spec-writing.md` の「Git Bash のほかの環境は、大きなまとまりの最後のタスクで1回だけ流す」から外れ、途中のタスクでもコンテナで流す
- 他にありえた選択肢: 途中のタスクでは流さず、タスク 5.1 でまとめて流す
- 外れていた場合: タスクごとの時間が延びる。作るものは変わらない

**4. verify のスキルを大きなまとまりごとに流さず、shellcheck と actionlint をタスク 5.1 で1回だけ流す** — 実装のメモの4つ目

- Issue の記載: なし
- 決めたこと: frontend と backend と terraform を変えないので、共通の完了条件の2つ目の verify のスキルを当てはめない
- 他にありえた選択肢: 大きなまとまりの最後のタスクごとに shellcheck を流す
- 外れていた場合: shellcheck の警告がタスク 5.1 まで見つからず、前のタスクに戻って直す

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-1-1 | 中 | tasks.md 実装のメモの1つ目と2つ目(150-151行)、タスク 1.1 と 2.1 の完了の確かめ方 | メモは、コンテナに足す道具を `bash`、`jq`、`perl`、`curl`、`git`(タスク 5.1 では `zip` と `openssl` も)と書いている。`.github/scripts/tests/test-claude-auto-fix-workflows.sh` の78行は `yq` が無ければ「yq がありません」を出して 1 で終わる。タスク 1.1 と 2.1 は、このテストの場合が通ることを完了の確かめ方にしているので、メモのとおりのコンテナでは完了を確かめられない。タスク 5.1 で流す `test-claude-auto-fix-verify.sh` の502行も `yq` を求める。また `.github/CLAUDE.md` の「シェルのスクリプトのテスト」の形は `coreutils` を足す(busybox の `date` と `timeout` が GNU の版と違うため)。`test-check-canary-results.sh` の71行は `date` を使うが、メモの一覧に `coreutils` が無い | メモの一覧に `yq` と `coreutils` を足す。または、一覧を「`.github/CLAUDE.md` の形の道具に、流すテストが `command -v` で求める道具(`yq` など)を足す」と書き直す |
| T1-1-2 | 中 | tasks.md 実装のメモの3つ目(152行) | メモは「場合の名前を `KP_TEST_CASE` に入れて選んで流せないテストは、6つである」と言い切っている。タスク 1.5 が流す `test-usage.sh` と `test-extract.sh`、タスク 3 が流す `test-check-ship-watch-before-stop.sh`、タスク 4.3 が流す `test-inject-writing-rules.sh` も `KP_TEST_CASE` を読まない(4つのファイルに `KP_TEST_CASE` の行が無い)。タスクの本文はこの4つを全体で流すと読めるので作るものは変わらないが、今あるものについての文が実ファイルと食い違っている | 文を「この spec で直すテストのうち、選んで流せないのは6つである」に直すか、4つのファイルを一覧に足す |
| T1-1-3 | 低 | tasks.md タスク 6.2 | design.md の「Issue ごとの作業の集計」の「失敗したとき」は、マージの前に作られてマージのあとに公開される集計の下書きがあったときに、変更のあとの `report.pl` で下書きを作り直すと決めている。この作業を扱うタスクが無い。下書きの形が合わないときは公開が失敗して見えるので、気づかないまま終わることは無い | タスク 6.2 の説明に、「マージの前に作られた集計の下書きが公開に失敗したときは、design.md の「Issue ごとの作業の集計」の節のとおりに作り直す」の1文を足す |
| T1-1-5 | 低 | tasks.md 実装のメモの1つ目(150行) | コンテナで流す理由を「手元の PC には `jq` が無いので」と書いている。`.github/CLAUDE.md` は、`.github/scripts/tests/*.sh` を、PC に `jq` があるかどうかによらず「必ずコンテナの中で流す」と決めている。1台の PC の事情を理由にすると、`jq` のある PC の開発者が Git Bash で流してよいと読める | 理由を「`.github/CLAUDE.md` が、`.github/scripts/tests/` のテストを必ずコンテナで流すと決めているので」に替える |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|
| T1-1-4 | design | 中 | 変わらない | design.md「テストの方針」の最初の段落(422行) | design は「`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh` の3つは、場合を選ぶ形を持たない」と書いている。同じ節が確かめに使う `test-sync-labels.sh`、`test-report.sh`、`test-github.sh` も `KP_TEST_CASE` を読まない(3つのファイルに `KP_TEST_CASE` の行が無い)。tasks.md の実装のメモは、この3つを足して6つと書いている。テストの流し方の文だけの食い違いで、受入基準、外から見える動き、権限、方式には関わらない | design.md の文を、tasks.md の実装のメモと同じ6つのファイルに直す(T1-1-2 の直しと数をそろえる) |

- 往復: 1回目 / 高0 中3 低2

## サイクル1 往復2(2026-12-05)

### 審査の範囲

範囲: 差分

- tasks.md 実装のメモの1つ目から3つ目(160-162行)と、タスク 1.1、2.1、5.1 の完了の確かめ方: コンテナに足す道具の一覧が変わった。`test-claude-auto-fix-workflows.sh` を流すタスク 1.1 と 2.1、すべてのテストを流すタスク 5.1 が、この一覧のコンテナで完了を確かめる
- tasks.md 実装のメモの5つ目(164行)と、テストの名前を挙げるタスク 1.1 から 4.3 の完了の確かめ方: 選んで流せないテストの一覧が6つから10個に変わった。タスクが名前を挙げるテストのうち、一覧に無いものが `KP_TEST_CASE` を読むかを確かめた
- tasks.md タスク 1.2、1.3、1.5、2.2、2.5、3、5.2: 書き方の点検で文を分けた行がある。分ける前と中身が同じかと、分けた文が実ファイルと合うかを確かめた
- design.md「テストの方針」の最初の段落(422行)と、design.md がテストの名前を挙げるほかの行: 承認を残した直しで3つが6つに変わった。design.md が挙げるテストのうち、6つに無いものが `KP_TEST_CASE` を読むかを確かめた
- design の review と response を「tasks」で検索した結果、tasks で書くと記録された食い違いは無かった
- そのほかのタスク(2.3、2.4、4.1 から 4.3、6.1、6.2)と完了条件の節は、差分の語が当たらないので読み直していない

### 実ファイルで確かめた文

- 実装のメモの2つ目「`.github/CLAUDE.md` の「シェルのスクリプトのテスト」の形が足す `bash`、`jq`、`coreutils`」: `.github/CLAUDE.md` 18行と23行 / 合っていた
- 実装のメモの2つ目「`coreutils` は、`timeout` と `date` を CI と同じ GNU の版にするために足す」: `.github/CLAUDE.md` 29-30行 / 合っていた
- 実装のメモの2つ目「`yq` は、`test-claude-auto-fix-workflows.sh` と `test-claude-auto-fix-verify.sh` が、無ければ失敗で終わるために足す」: `test-claude-auto-fix-workflows.sh` 78行(1で終わる)、`test-claude-auto-fix-verify.sh` 502-503行(場合 `filters` が `ng` で失敗になる) / 合っていた
- 実装のメモの2つ目「テストが使う `git`」: `.github/CLAUDE.md` 37行と42行(CI の環境変数を入れた形は `git` を足す) / 合っていた
- 実装のメモの5つ目「選んで流せないテストは10個である」: `KP_TEST_CASE` の検索。10個のファイルには `KP_TEST_CASE` の行が無い。タスク 1.1 から 4.3 が名前を挙げるほかの12のテスト(`test-claude-auto-fix-workflows.sh`、`test-check-audit-dependabot-stuck.sh`、`test-claude-auto-fix-sweep.sh`、`test-lib-claude-auto-fix.sh`、`test-lib-ci-tool-versions.sh`、`test-check-ci-tool-release-age.sh`、`test-check-ci-tool-placement.sh`、`test-lib-ci-tool-releases.sh`、`test-ci-tool-version-update.sh`、`test-verify-ci-tool.sh`、`test-inventory.sh`、`test-vuln-watch.sh`)には行がある / タスクが名前を挙げるテストに限る読み方で、合っていた(タスク 5.1 が流す「すべてのテスト」まで入れる読み方については T1-2-1)
- タスク 1.2「`test-check-canary-results.sh` も期待一覧を読む」: `test-check-canary-results.sh` 400-404行 / 合っていた
- タスク 1.3「`escape-hatch` を `paused` にした見本で、種類 `skipped-test` を停止中として扱う」「場合を選んで流す形を持たない」: `test-check-canary-results.sh` 219行、243行、319-328行、`KP_TEST_CASE` の行が無いこと / 合っていた
- タスク 1.5「`report.pl` と `github.pl` が `usage-config.json` を読む」: `report.pl` 31行、`github.pl` 876行 / 合っていた
- タスク 2.2「`_ctr_get` の JSON として読めないときの処理」: `lib-ci-tool-releases.sh` 99行と122行 / 合っていた
- タスク 2.5「npm の型の見本は、スコープの `/` を `%2f` にすること、最新の版を読むこと、取れないときの扱い、既定の接続先の4つを確かめる」: `test-collect-inventory.sh` 663-678行 / 合っていた
- タスク 5.2「README の残す行は、3つの行の「別のAIがレビューする」と `/spec-review` の行」: `README.md` 367-369行と446行 / 合っていた
- design.md 422行「6つは、場合を選ぶ形を持たない」: `KP_TEST_CASE` の検索。6つには行が無い。design.md が挙げるほかのテスト(消す2つを除く13のファイル)には行がある / 合っていた
- 実装のメモの2つ目「`yq` を `apk add` で足す」: alpine の配布物に `yq` の名前で足せるかは、審査役はコマンドを動かせないので確かめていない。足せないときは `apk add` が失敗してテストが流れないので、気づかないまま進むことは無い

### 確かめの道具を作るタスク

差分が当たるタスクの道具だけを書く。この spec は新しいテストを作らないので、「作るタスク」の欄には、そのテストを直すタスクを書いた。

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| alpine:3 のコンテナと、足す道具の一覧(`bash`、`jq`、`coreutils`、`perl`、`curl`、`git`、`yq`) | 無い(実装のメモが一覧を決める) | 1.1〜2.5、5.1 | 前 |
| `test-check-audit-skipped-required.sh`、`test-check-audit-dependabot-stuck.sh`、`test-claude-auto-fix-sweep.sh`、`test-lib-claude-auto-fix.sh` | 1.2 | 1.2 | 前 |
| `test-check-canary-results.sh`(停止中の扱いを壊して確かめる写しを含む) | 1.3 | 1.2(期待一覧)、1.3 | 前(1.3 に `_依存: 1.2_` がある) |
| `test-report.sh`、`test-github.sh` | 1.5 | 1.5 | 前 |
| `test-usage.sh`、`test-extract.sh` | 無い(直さない) | 1.5 | 前 |
| `test-lib-ci-tool-releases.sh`(`fetch_fail` を壊して確かめる写しを含む) | 2.2 | 2.2 | 前 |
| `test-collect-inventory.sh`(npm の型の見本を壊して確かめる写しを含む)、`test-inventory.sh`、`test-vuln-watch.sh` | 2.5 | 2.5 | 前 |
| `test-check-ship-watch-before-stop.sh` | 無い(直さない) | 3 | 前 |
| design.md の「ship-it の SKILL.md」の節との照合(10の事柄) | 無い(承認済みの design) | 3 | 前 |
| 3つの探し方(消した名前の残り) | 無い(design のコマンド) | 1.1〜4.3(流すのは 5.2) | 前 |

### 申告

この往復の差分で、新しく申告することは無い。往復1の申告の4件は変わっていない。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-2-1 | 低 | tasks.md 実装のメモの5つ目(164行) | 「この spec のタスクが流すテストのうち、選んで流せないテストは10個である」は、タスク 5.1 が流す「すべてのシェルのテスト」まで入れて読むと、10個より多い(たとえば `test-audit-issue.sh` と `test-check-escape-hatches.sh` も `KP_TEST_CASE` を読まない)。タスク 5.1 はどのファイルも全体で流すので、作業は変わらない。タスクが名前を挙げるテストに限って読めば、文は実ファイルと合っている | 「タスク 1.1 から 4.3 が名前を挙げるテストのうち」と書く |

### 前の段階への指摘

この往復で見つけた前の段階の穴は無い。

### 承認を残して直した前の段階の審査

- 直しの番号 1: T1-1-4: 埋まった / 作るもの: 変わらない

- 往復: 2回で収束 / 未解決: 0件
