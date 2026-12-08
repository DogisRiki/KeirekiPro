# design のレビュー記録

## サイクル1 往復1(2026-12-08)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- 概要「`.claude/settings.json` の禁止の設定が、ゲート設定ファイルへの Edit と Write をすべて止める」、ファイルの構成「禁止の設定の68行から129行(ゲート設定ファイルの Edit と Write の行)を消す。55行から67行の行は残す」: `.claude/settings.json` 54-130行(55-67行は push の強制、main への push、`rm -rf`、`terraform apply`、ワークフローの起動。68-129行は Edit と Write の62行) / 合っていた
- ファイルの構成「許可の一覧に足す」「UserPromptSubmit に `check-gate-launcher.sh` を足す」: `.claude/settings.json` 11-53行(許可の一覧)、344-372行(UserPromptSubmit に3つのフック) / 合っていた
- 使う既存の仕組み「各フックが読み込む共通の部品 `.claude/hooks/hook-json.sh`」: `.claude/hooks/protect-main.sh` 28行、`check-verify-before-stop.sh` 29行、`check-ship-watch-before-stop.sh` 35行ほか / 合っていた
- 使う既存の仕組み「`run-check.sh` の作業フォルダは、呼んだときの今の場所で決まる。通った記録を、その作業フォルダの `.claude/.state/gate-run-<領域>.txt` に書く」: `.claude/scripts/parallel/run-check.sh` 152-153行、252行。`.claude/scripts/parallel/lib.sh` 40-45行(`kp_folder`) / 合っていた
- 使う既存の仕組み「並行作業の記録を共通の git のフォルダの下に置く決まり」: `.claude/scripts/parallel/lib.sh` 32-37行 / 合っていた
- 使う既存の仕組み「`session.sh entered-worktree` が `.worktreeinclude` に当たる `.claude/settings.local.json` を移った先の worktree に写す」: `.claude/scripts/parallel/session.sh` 101-105行、1867-1880行。`.worktreeinclude` 3行 / 合っていた
- 使う既存の仕組み「検査を待つ `wait-checks.sh` と承認を待つ `wait-approval.sh`」、gate-work.sh「`.claude/scripts/ship/` の下の push の前の3つのスクリプト」: `.claude/scripts/ship/` に `wait-checks.sh` `wait-approval.sh` `pre-push-ci-checks.sh` `pre-push-dependency-review.sh` `pre-push-dependency-cooldown.sh` がある。`.claude/skills/ship-it/SKILL.md` 24-31行 / 合っていた
- 使う既存の仕組み「Claude は、外の作業フォルダのスクリプトを、コマンドの文字に `git` を含まない形で呼ぶ。そのため、`protect-main.sh` は、外の作業フォルダのスクリプトの中で動くコミットと push を見ない」: `.claude/hooks/protect-main.sh` 33行、41-43行、63行、117-127行。`protect-main.sh` が見るのは、空白か区切りのあとの `git` に commit か push が続く形である。`gate-work.sh commit -F` と `gate-work.sh push` はこの形に当たらないので、結論(見ない)は合っている。理由の文「コマンドの文字に `git` を含まない形」は、同じ design の `gate-work.sh git <status|diff|…>` の呼び方と合わない / 結論は合っていた。理由の文は design の中の食い違い(D1-1-8)
- 全体の構成「`.gitignore` が `.claude/worktrees/` を無視する」: `.gitignore` 9行 / 合っていた
- 作らないもの「spec の審査のフックは今も `CLAUDE_PROJECT_DIR` を見ており」: `.claude/hooks/check-spec-review-before-stop.sh` 22行、`notify-spec-review.sh` 25行、`record-spec-review.sh` 27行 / 合っていた
- protected.json の理由の欄「`session-registry.sh` と `restore-after-compact.sh` が `lib.sh` を読み込む」「`usage-hook.sh` が `extract.pl` を動かす」「`extract.pl` が `usage.sh` を動かし `usage-config.json` を読む」「`usage.sh` が `github.pl` を動かす」「`record-spec-review.sh` が `agent-model.pl` を動かす」「`report.pl` は `usage.sh` の下書きの系統からだけ呼ばれる」: `.claude/hooks/session-registry.sh` 57-60行、`restore-after-compact.sh` 62-64行、`usage-hook.sh` 12行、`.claude/scripts/usage/extract.pl` 200行と1158行、`.claude/scripts/usage/usage.sh` 38行と76行と492行、`.claude/hooks/record-spec-review.sh` 84行 / 合っていた
- protected.json の理由の欄と部品の節「`check-issue-labels.sh` が `.github/labels.json` を、`check-ship-watch-before-stop.sh` が `.github/audit/required-checks.json` を作業フォルダから読む」: `.claude/hooks/check-issue-labels.sh` 32-33行と290行、`.claude/hooks/check-ship-watch-before-stop.sh` 48-51行と137行 / 合っていた
- 部品の節「`check-verify-before-stop.sh` と `check-ship-watch-before-stop.sh` と `restore-after-compact.sh` は cwd の git の最上位を作業フォルダにする」(変える前の動き): `.claude/hooks/check-verify-before-stop.sh` 47-54行、`check-ship-watch-before-stop.sh` 47-56行(ブランチが空か main なら何もしない)、`restore-after-compact.sh` 38-57行 / 合っていた
- 部品の節「`.github/CLAUDE.md` の『書き込みと push』の節の、deny で止まることと、scratchpad で作って `cp` のコマンドを渡すことと、人間が置いたあとに `cmp` で確かめることの箇条」: `.github/CLAUDE.md` 7-13行 / 合っていた
- 部品の節「`CLAUDE.md` の自律動作の境界の『ゲート設定ファイル(次の箇条の一覧)は変更しない。変更が必要なときは理由を添えて人間に提案する』」: `CLAUDE.md` の自律動作の境界の2つ目の箇条 / 合っていた
- 部品の節(ship-it に足す節)「`code-review` を引数 `low origin/main...<ブランチ>` で呼ぶ」の今の形: `.claude/skills/ship-it/SKILL.md` 48-51行(今は `low origin/main...HEAD plus uncommitted changes` で、コミットの前に呼ぶ) / 合っていた(design は順番を変えると書いている)
- gate-work.sh「`shellcheck` は verify-all と同じ shellcheck のコマンドを動かす」: `.claude/skills/verify-all/SKILL.md` 39-43行 / 合っていた
- プロジェクトの決まり「品質チェックの設定: `.github/` の下のファイルを変えない」: design.md のファイルの構成の「Claude が変えるファイル」に `.github/CLAUDE.md` がある。`.claude/settings.json` 68-69行は `.github/**` の Edit と Write を止めている / 食い違っていた(D1-1-3)
- プロジェクトの決まり「管理者の設定のファイルは、Claude Code を個人の契約で使う PC でも、ファイルを置けば読まれる(research.md の『管理者の設定』)」: research.md 62-71行。契約の種類についての文は無い。置いて試した記録も無い / 食い違っていた(D1-1-1)
- 概要「Claude は、書き換えたファイルを scratchpad で作って、所有者に `cp` のコマンドを渡す」が書かれている今ある文書: `.github/CLAUDE.md` 10行のほかに、`.claude/skills/ci-tool-fast-update/SKILL.md` 43-45行にも同じ手順がある。design のファイルの構成は、このファイルを変えるファイルに挙げていない / 食い違っていた(D1-1-2)
- テストの方針「テストはホストの bash で流す。`KP_TEST_CASE` で場合を選べる」の今の形: `.claude/hooks/tests/` に同じ形のテストが並ぶ。`.github/workflows/` と `.github/scripts/*.sh` を `.claude/hooks` `.claude/scripts` で検索して当たりは無く、CI はこれらのテストを流していない / 合っていた
- 使う外部の機能(管理者の設定の `managed-settings.d/` のフック、PreToolUse の終了コード2、ConfigChange、保護されたパスの例外): 根拠はリポジトリの外の資料の控え(research.md 62-97行)だけである / 実ファイルでは確かめられない

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | `test-gate-work.sh`(open、commit、push、close)、`test-guard.sh` の `flow-*` | ホストの bash、alpine と `bash:3.2` のコンテナ | 一時的な bare の origin と clone と worktree | テストの方針。今ある手順のうち `ci-tool-fast-update` の「所有者に `cp` のコマンドを示す」を直す箇所は 無い(D1-1-2) |
| 1.2 | `test-gate-work.sh` の `run`、今あるフックのテスト3本と `test-work-folder.sh` | 同上 | 外の作業フォルダの記録 | テストの方針、gate-work.sh の `run` と `shellcheck`。`.github/CLAUDE.md` 20-24行と84-85行が求めるコンテナの中のテストを外の作業フォルダで流す方法は 無い(D1-1-4) |
| 1.3 | テストは無い。gate-work のスキルの手順の文で決める | 無い | 無い | 部品の節(gate-work/SKILL.md の「同じブランチで外の作業フォルダで続ける」) |
| 1.4 | `.claude/settings.json` の差分。会話の場所の、保護の一覧に無いゲート設定ファイル(たとえば `.github/workflows/` の下)への Edit が見張りを通る場合 | ホストの bash | 無い | 無い(D1-1-6) |
| 2.1 | `test-guard.sh`(書き換えの点検、`flow-*`)。手で確かめる手順の `bypassPermissions` の項目 | ホストの bash。開発者の PC | 一時的な origin。本物の管理者の設定のフォルダ、管理者の権限 | テストの方針。`bypassPermissions` で止まるか、管理者の設定のフックがこの PC で読まれるかは、実装のあとの手の確かめまで分からない(D1-1-1) |
| 2.2 | `test-launch.sh`、手で確かめる手順の「5つの会話の始め方」 | 開発者の PC | 使い捨ての bare の origin、そこから作った clone、本物の管理者の設定のフォルダに置いた起動の部品 | テストの方針。手順は `add-clone` だけを書き、main に入る前に `install` を打つことを書いていない(D1-1-7) |
| 2.3 | `test-guard.sh` の場所の点検と `flow-*` | ホストの bash | 一時的な origin | テストの方針 |
| 2.4 | `test-guard.sh` のパスの正規化(`KP_GUARD_OS`)、`test-install-launcher.sh`、`test-check-gate-launcher.sh`、alpine と `bash:3.2` のコンテナ | ホストの bash、コンテナ | `KP_GATE_LAUNCHER_DIR` の一時的なフォルダ | テストの方針。macOS と Linux の本物の管理者の設定のフォルダで起動の部品が動くことを確かめる手順は 無い(D1-1-6) |
| 2.5 | `test-guard.sh` の場所の点検と会話の移動と git の決まり。手で確かめる手順の ConfigChange の項目 | ホストの bash。開発者の PC | 一時的な origin、会話の記録 | テストの方針、guard.pl の場所の点検 |
| 3.1 | `test-guard.sh`(書き換えの点検、Bash の点検、git の決まり)、`test-protected-closure.sh` | ホストの bash、コンテナ | 入力の JSON、`.claude/settings.json` | テストの方針。引数に保護のパスを持つ git のコマンドの扱いは、2つの決まりで結果が違う(D1-1-5) |
| 3.2 | gate-work のスキルと CLAUDE.md と `.github/CLAUDE.md` の文。`test-guard.sh` の「承認された中身になる `git merge origin/main` が通る」 | ホストの bash | 一時的な origin | 部品の節、テストの方針 |
| 3.3 | `test-guard.sh` の「外の作業フォルダの保護のパスで通り」 | ホストの bash | 外の作業フォルダの記録 | テストの方針、guard.pl の書き換えの点検 |
| 3.4 | `test-guard.sh` の「どこかの `settings.local.json` で止まる」。`session.sh entered-worktree` の呼び出しが見張りを通る場合 | ホストの bash | 無い | 止まる場合はテストの方針。写しが通る場合のテストは 無い(D1-1-6) |

### 申告

**1. 見張りの起動を、各 PC の管理者の設定(managed settings)に置く** — 概要、全体の構成、launch.sh、install-launcher.sh、移行

- Issue の記載: なし。Issue は「所有者がゲート設定ファイルを手で置く作業をなくす」と書く
- 決めたこと: 各開発者が、PC ごとに1回、管理者の権限で `install-launcher.sh install` を打つ。起動の部品の雛形が main で変わるたびに、`check-gate-launcher.sh` がすべての依頼を止め、開発者が管理者の権限で入れ直す。起動のプログラムは、その PC のすべての Claude Code の会話(ほかのプロジェクトの会話も含む)のツール呼び出しのたびに動く
- 他にありえた選択肢: 見張りをプロジェクトの設定かユーザーの設定に置く(research.md の案の比較で採らなかった案)。ブランチを取り出した場所で始めた会話は、文書の決まりだけで守る
- 外れていた場合: 管理者の設定のフックがこの PC の条件で動かないか、所有者が PC ごとの管理者の権限の作業を望まないなら、設計の土台を作り直す。動くかどうかは、まだ試されていない(D1-1-1)

**2. 見張りは、失敗したときに止める側に倒す** — guard.pl の「失敗したとき」、launch.sh の手順5、check-gate-launcher.sh

- Issue の記載: なし
- 決めたこと: 保護の一覧を読めない、git が失敗した、入力を読めない、見張りのプログラムを取り出せないときは、読むだけの道具と `git fetch origin` のほかのツール呼び出しをすべて止める。起動の部品が古いか置かれていないときは、依頼そのものを止める
- 他にありえた選択肢: 失敗したときは通して、理由だけを知らせる
- 外れていた場合: 見張りの不具合が1つあると、登録した clone のすべての会話(同時に動くほかの作業の会話も含む)が、所有者が手で直すまで止まる。見張りのプログラムは main から読むので、直すには、直しを含む PR を main に入れることになる。その PR を作る作業も、同じ見張りに止められうる

**3. 承認されていない中身の場所では、ツール呼び出しだけを止め、その場所の設定に書かれたフックは動く** — 安全の「残る穴」、guard.pl の「呼び出し方」

- Issue の記載: あり。「どの会話の設定とフックも変わらない」
- 決めたこと: main に入っていないブランチを取り出した場所で始めた会話では、見張りは PreToolUse でツール呼び出しを止める。UserPromptSubmit は止めない。その場所の `.claude/settings.json` が書いたフックは動く。design の「残る穴」は SessionStart だけを挙げるが、UserPromptSubmit、Stop、読むだけの道具のあとの PostToolUse のフックも、同じく承認されていない中身で動く(D1-1-9)
- 他にありえた選択肢: 管理者の設定に `allowManagedHooksOnly` のような、プロジェクトのフックを止める設定を置く。または、見張りの UserPromptSubmit で依頼を止める(ほかのフックは並んで動くので、止めても防げない)
- 外れていた場合: 所有者が、承認されていないフックのプログラムが1つも動かないことまで望んでいるなら、要件2の5の読み方から決め直す

**4. 会話の設定とフックを変えるブランチは、ブランチの全部を外の作業フォルダで作業し、会話の作業フォルダは detached HEAD のまま残す** — 全体の構成、gate-work.sh の `open` と `close`、作らないもの

- Issue の記載: なし
- 決めたこと: `open` のあとは、同じブランチの frontend や backend や spec の変更も、外の作業フォルダの絶対のパスで編集し、git とテストは `gate-work.sh` を通す。spec の審査のフックは、会話の作業フォルダ(`open` のときのコミットのまま)の `.kiro/specs/` を見続ける
- 他にありえた選択肢: 保護のファイルだけを外で直す(research.md の案の比較で採らなかった案)
- 外れていた場合: `open` のあとに spec の本文やタスクの進み具合を直す作業(`/kiro-impl` の途中、審査の差し戻し)では、フックが見る本文と、実際に直している本文が別のフォルダになる。手戻りは、フックが見るフォルダを足す範囲に収まる

**5. もとになった main が古い場所は、取り込むまで作業が止まる** — guard.pl の場所の点検と git の決まり、移行

- Issue の記載: なし(requirements の申告で所有者が読んだ決めごとを、design が形にした)
- 決めたこと: 比べる main は手元の `refs/remotes/origin/main` にし、保護のパスの組の全体を比べる。`git pull` はすべて止める。導入の時点で保護のパス(`.claude/scripts/usage/` なども含む)に main に無い変更を持つ作業中のブランチは、導入のあと、その場所の会話が読むだけの道具のほかを使えなくなり、外の作業フォルダに移すことになる
- 他にありえた選択肢: 導入の前からある worktree を、最初の1回だけ今の中身で基準にする
- 外れていた場合: 手戻りは小さい。移行の節に、作業中のブランチの扱いを足す

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 高 | プロジェクトの決まりの「使う外部の機能がこのリポジトリで使えるか」、設計を見直すきっかけ、テストの方針の「手で確かめる手順」、性能 | 設計の土台になる外部の機能が、この PC の条件で使えるかを、まだ誰も試していない。(1) 「管理者の設定のファイルは、Claude Code を個人の契約で使う PC でも、ファイルを置けば読まれる(research.md の『管理者の設定』)」と書くが、research.md 62-71行に契約の種類についての文は無く、置いて試した記録も無い。いつ何をどう確かめたかが書かれていない。(2) `bypassPermissions` の会話で PreToolUse の終了コード2が止めるか、(3) `.claude/worktrees/gate-work-*` の下の `.claude/settings.json` と `.claude/hooks/` への Edit と Write が、保護されたパスとして毎回尋ねられないか(自動モードで判定役に止められないか)、(4) ほかの出どころのフックが通しても止まるか、(5) Windows で1回の呼び出しが1秒に収まるか、は、design が「実装のときに試す」「分かったら設計を見直す」と書いている。どれも、実装が全部終わったあとの手の確かめで初めて分かり、外れると、管理者の設定に置く方式か、外の作業フォルダを会話の作業フォルダの中に置く方式から作り直しになる。どれも、空のフックを1つ書いた JSON を管理者の設定のフォルダに置く、入れ子の worktree を1つ作って Edit する、という数分の試しで、承認の前に分かる | 承認の前に、所有者の PC で次を試し、日付と手順と結果を research.md に控え、design のこの項目に結論を書く。(a) `managed-settings.d/` に置いたフックが、デスクトップアプリの worktree の会話、本体のフォルダの会話、ターミナルの会話で動くこと。(b) プロジェクトの設定に `disableAllHooks` を書いても動くこと。(c) `bypassPermissions` と自動モードで終了コード2が止めること。(d) 入れ子の worktree の `.claude/` の下への Edit が尋ねられないこと。(e) Git Bash で `git show` と perl を1回ずつ起動する時間。外れた項目があれば、代わりの案を比べ直す |
| D1-1-2 | 高 | ファイルの構成の「Claude が変えるファイル」、部品の節の文書の一覧 | 要件1の1は、Claude が、ファイルを写すコマンドも置く手順も所有者に渡さないと決める。`.claude/skills/ci-tool-fast-update/SKILL.md` 43-45行は、「`.github/` の下にあり、Claude は書けない」「所有者に、完成品を置くコマンドを示す。コマンドは `cp` で写す形にする」「所有者が置いたあと」と書く。design は、このファイルを変えるファイルに挙げていない。このまま実装が終わると、CI の道具の版を変える作業では、Claude がこのスキルに従って所有者に `cp` のコマンドを渡し続ける。テストも確かめも、この残りを見つけない。あわせて、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 222-226行は、`.claude/settings.json` が `.github/**` の Edit と Write を拒否することと、本来の手順は「人間が配置する」ことを書いており、実装のあとは事実と違う文になる。`doc/開発フロー/参加者セットアップ手順.md` には、新しい開発者が `install-launcher.sh install` を打つ手順が無く、design も足すと書いていない(要件2の4は、開発者が複数いる場合を対象にする) | ファイルの構成と部品の節に、`.claude/skills/ci-tool-fast-update/SKILL.md`(Step 4 を、Claude が自分で書き換える手順に直す)、`ワークフロー設計.md` の4の項、`参加者セットアップ手順.md`(起動の部品を置く手順を足す)を足す。実装の前に、`cp` と「置く」と deny の語でリポジトリを検索し、ほかに残りが無いことを確かめる手順をテストの方針か tasks に回すと書く |
| D1-1-3 | 中 | プロジェクトの決まりの「品質チェックの設定」、移行の1つ目の箇条 | 「`.github/` の下のファイルを変えない」と書くが、ファイルの構成の「Claude が変えるファイル」に `.github/CLAUDE.md` がある。今の禁止の設定(`.claude/settings.json` 68-69行)は `.github/**` の Edit と Write を止めるので、このファイルも、この spec の PR では所有者が置くファイルになる。移行の節は、所有者が置くファイルを「`.claude/settings.json` と `.claude/hooks/`」とだけ書き、`.github/CLAUDE.md` を挙げていない。雛形のこの項目は、変える必要があるときは、所有者への提案として設計から分けて書くことを求めている | 「品質チェックの設定」の項目を、`.github/CLAUDE.md` を変えることと、その理由に直す。移行の節の、所有者が置くファイルの一覧に `.github/CLAUDE.md` を足す。所有者が置くファイルを、新しく作る `.claude/hooks/` の下のファイル(`check-gate-launcher.sh` `work-folder.sh` とテスト)も含めて、名前で並べる |
| D1-1-4 | 中 | gate-work.sh の `run` と `shellcheck`、部品の節(gate-work/SKILL.md、`.github/CLAUDE.md`)、requirements の記録 R1-1-7 | requirements の記録は、R1-1-7(要件1の2の「今の決まりが求めている確認」が、どの決まりのどの確認かが書かれていない)を「design で、確認の決まりの置き場所を書く」と回した。design は、verify-all と push の前の3つのスクリプトとフックのテストは書いたが、`.github/CLAUDE.md` が求める確認を書いていない。保護の一覧にある `.github/audit/required-checks.json` を変えるときは、`.github/CLAUDE.md` 84-85行が、期待一覧を読む3本のテストを流すことを求め、同じファイルの20-24行は、`.github/scripts/tests/*.sh` を「必ずコンテナの中で流す」と決める(`docker run -v "$(pwd -W):/w:ro" alpine:3 …`)。`gate-work.sh` の `run` は、外の作業フォルダの `.sh` をホストの bash で動かすだけで、このコンテナのコマンドを外の作業フォルダに向けて動かす方法が決まっていない。gate-work のスキルは「外の作業フォルダに `cd` したまま作業しない」「git とテストは `gate-work.sh` で動かす」と書くので、Claude は手順のとおりにはこのテストを流せない | 要件1の2の確認を、決まりの置き場所ごとに並べ(verify-all、`/ship-it` の3つのスクリプト、`.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」「CI で動くスクリプトを手元で確かめる」「期待一覧を変えるとき」)、それぞれを外の作業フォルダでどう流すかを書く。コンテナの中のテストは、`gate-work.sh` にサブコマンドを足すか、会話の作業フォルダから外の作業フォルダの絶対のパスを `-v` に渡す形にするかを決める |
| D1-1-5 | 中 | guard.pl の書き換えの点検(Bash と PowerShell の2つ目の箇条と3つの例外)、git の決まり | 書き換えの点検は、「読むだけのコマンドの一覧に無いコマンドの引数に、保護のパスがあれば止める」と決め、読むだけのコマンドの一覧にも3つの例外にも `git` は無い。git の決まりは、`status` `diff` `log` `show` `add` `restore --staged` を通すと決める。`git diff -- .claude/hooks/`、`git log -- .claude/settings.json`、`git add .claude/scripts/gate-guard/guard.pl` は、1つ目の決まりでは止まり、2つ目の決まりでは通る。どちらに従うかが書かれていない。`gh` や `docker` のように、保護のパスを読むだけの引数に取るほかのコマンドも同じである。止める側で作ると、会話の場所で差分や履歴を読む普通の作業が止まる | 書き換えの点検に、git のコマンドは引数のパスの決まりから外し、git の決まりだけで判定すると書く。会話の場所での `git add <保護のパス>` を通すかどうかも書く(会話の場所の保護のパスは変わっていないはずなので、どちらでも結果は同じかを確かめる) |
| D1-1-6 | 中 | テストの方針 | 受入基準を確かめる場合が3つ抜けている。(1) 要件1の4: 会話の場所で、保護の一覧に無いゲート設定ファイル(`.github/workflows/` の下、frontend と backend の品質チェックの設定ファイル)への Edit と Write と Bash の書き込みが、見張りを通る場合。保護の一覧の `.github/labels.json` と `.github/audit/required-checks.json` だけが止まることを確かめる場合も無い。(2) 要件3の4: `bash .claude/scripts/parallel/session.sh entered-worktree` の呼び出しが見張りを通る場合。(3) 要件2の4: macOS と Linux の本物の管理者の設定のフォルダに置いた起動の部品が動くこと。テストは `KP_GATE_LAUNCHER_DIR` の一時的なフォルダと `KP_GUARD_OS` の真似だけで、手で確かめる手順は1台の PC の分しか書いていない。確かめないなら、確かめないことと理由が書かれていない | (1) と (2) を `test-guard.sh` の場合に足す。(3) は、macOS と Linux の PC で手で確かめるか、確かめずに出荷する(その OS の開発者が加わったときに確かめる)かを決めて、テストの方針に書く |
| D1-1-7 | 低 | テストの方針の「手で確かめる手順」、移行の2つ目の箇条 | 手で確かめる手順は、使い捨ての clone を `install-launcher.sh add-clone` で登録すると書く。`add-clone` は `clones.txt` に行を足すだけで、起動の部品を置くのは `install` である。移行の節は「起動の部品は、PR が main に入ってから置く。main に入る前には置けない」と書くが、手の確かめは出荷の前に行うので、main に入る前に、使い捨ての clone から本物の管理者の設定のフォルダに `install` することになる。2つの節が合っていない。確かめのあとに、使い捨ての clone の登録と起動の部品をどう片付けるかも書かれていない | 手で確かめる手順を、使い捨ての clone で `install` を打つ形に直し、確かめのあとの片付け(`remove-clone` か `uninstall`)を足す。移行の文を「本物の clone からは、main に入る前には置けない」に直す |
| D1-1-8 | 低 | 使う既存の仕組みの `protect-main.sh` の箇条 | 「Claude は、外の作業フォルダのスクリプトを、コマンドの文字に `git` を含まない形で呼ぶ」は、同じ design の `gate-work.sh git <status|diff|log|…>` の呼び方と合わない。`protect-main.sh`(33行、63行)が見るのは、`git` に commit か push が続く形なので、「見ない」という結論は合っている | 「コマンドの文字に、`git` に commit か push が続く形を含まない形で呼ぶ」に直す |
| D1-1-9 | 低 | 安全の「残る穴」の2つ目 | 「そのブランチの SessionStart のフックが、見張りより先に動く。そのあとのツール呼び出しは、場所の点検が止める」と書くが、その場所の設定に書かれた UserPromptSubmit、Stop、読むだけの道具のあとの PostToolUse のフックも、承認されていない中身で動く。guard.pl は「UserPromptSubmit では止めない」と決めており、止めても、並んで動くほかのフックは止まらない。所有者が残る穴を読んで承認する材料として、挙げ方が足りない(申告3) | 残る穴に、ツール呼び出しのほかのフック(UserPromptSubmit、Stop、PostToolUse など)も、承認されていない中身で動くことを書く |

### 前の段階への指摘

前の段階(requirements)への指摘は無い。

- 往復: 1回目 / 高2 中4 低3

## サイクル1 往復2(2026-12-08)

### 審査の範囲

範囲: 差分

- design.md テストの方針の「実装の前に試すこと」と research.md の「設計を書くときに試したこと」: 差分が、設計を見直すきっかけの3つの箇条と、プロジェクトの決まりの外部の機能の項目を、この2つの箇所を指す形に直したため
- design.md gate-work.sh の `container` と、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」「CI で動くスクリプトを手元で確かめる」「期待一覧を変えるとき」: 差分が、この3つの節の確認を `container` で動かすと決めたため
- design.md guard.pl の「git の決まり」と Bash の点検の3つの箇条: 差分が、git のコマンドを引数のパスの決まりから外したため
- design.md protected.json の `everywhere` の箇条: 差分が、場所の点検の箇条から「`everywhere` のパスは比べる組から外す」を消したため(同じ決まりが protected.json の節に残っていることを確かめた)
- design.md ファイルの構成と移行と、`.claude/settings.json` の禁止の設定: 差分が、変えるファイルを3つ足し、所有者が置くファイルを名前で並べたため
- `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` の全体と、`.claude/skills/ci-tool-fast-update/SKILL.md` の全体: 差分が、この2つのファイルの書き換える箇所を決めたため。同じファイルのほかの箇所に、同じ決めごとの残りが無いかを見た
- requirements.md の要件1の1、1の2、1の4、2の1、2の2、2の4、2の5、3の1、3の4: 差分が足したテストと試しが、これらの受入基準を挙げているため
- requirements の記録の R1-1-7(design で確認の決まりの置き場所を書く): 差分が、gate-work/SKILL.md の「今の決まりが求める確認の動かし方」を足したため。置き場所ごとの動かし方は書かれた。`.github/CLAUDE.md` の分の食い違いは D1-2-2 に書いた

### 実ファイルで確かめた文

- 使う既存の仕組み「`protect-main.sh` が見るのは、コマンドの文字の中の、`git` に commit か push が続く形である。`gate-work.sh commit -F` と `gate-work.sh push` の呼び出しは、この形を含まない」: `.claude/hooks/protect-main.sh` 33行、41-43行、63行、117-127行 / 合っていた
- プロジェクトの決まり「今の `.github/CLAUDE.md` が、`.github/` への書き込みが禁止の設定で止まることと、所有者に `cp` のコマンドを渡すことを書いている」: `.github/CLAUDE.md` 7行、10行 / 合っていた
- ファイルの構成と部品の節「`ci-tool-fast-update/SKILL.md` の Step 4 の、Claude が書けないことと、所有者に `cp` のコマンドを示すことと、所有者が置いたあとに確かめることの3つの箇条」: `.claude/skills/ci-tool-fast-update/SKILL.md` 43行、44行、45行 / 合っていた。`ci` の組のファイルは `.github/ci-tool-versions.json` 9-11行、25-27行、35行のとおり `.github/workflows/` と `.github/actions/` の下で、保護の一覧に無い
- 部品の節「`ワークフロー設計.md` の4の項の、`.claude/settings.json` が `.github/**` の Edit と Write を拒否するという文と、本来の手順を『人間が配置する』とした文」「所有者の承認が本体の守りであるという文」: `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 220行、222行、224行、226行 / 合っていた
- ファイルの構成「所有者にファイルを置かせる手順の語(`cp` のコマンド、完成品、人間が配置、deny)で検索し、当たった文書は3つだけ」: この4つの語で `.kiro/specs/` を除いて検索した。手順を書いた文書は3つだけで、文は合っていた。`doc/インフラ設計/手順書/手動作業手順.md` 516行と `.github/workflows/terraform-apply.yaml` 40行の deny は、残す `terraform apply` の禁止の話で、変えなくてよい。ただし、同じ `ワークフロー設計.md` の188行「チェック設定の保護 / CODEOWNERS + settings.jsonの編集拒否」は、この4つの語に当たらず、design の書き換える範囲(4の項)にも入っていない / 検索の文は合っていた。書き換える範囲は足りない(D1-2-3)
- 部品の節「`参加者セットアップ手順.md` の、Claude Code を入れる手順のあとに」: `doc/開発フロー/参加者セットアップ手順.md` 101行(1-3. Claude Code CLI のインストール) / 合っていた
- gate-work.sh「`.github/CLAUDE.md` がコンテナの中で流すよう決めたテスト」、部品の節「`.github/CLAUDE.md` のコンテナのコマンドの `sh -c` の中身を、`gate-work.sh container <イメージ> <中身>` で動かす」: `.github/CLAUDE.md` 23行は `docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c '…'` で、`container` の形と合う。37行は `-e` を11個持つ。63行は `--platform` を足す。75行は Docker のソケットと `/var/lib/kp-check` を `-v` で渡し、`-e TMPDIR` を持つ / 食い違っていた(D1-2-2)
- 部品の節「`.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト」: `.claude/hooks/tests/` に16本、`.claude/scripts/{parallel,ship,spec-review,usage,vuln-watch,memory}/tests/` に19本 / 合っていた
- 移行「所有者が置くファイルは、`.claude/settings.json`、`.github/CLAUDE.md`、新しく作る4つ、変える6つ」: `.claude/settings.json` 68-129行(禁止の設定のうち、design のファイルの構成のファイルに当たるのは `.github/**`、`.claude/settings.json`、`.claude/hooks/**` だけ)。変える6つのファイルは `.claude/hooks/` と `.claude/hooks/tests/` に今ある / 合っていた
- 部品の節「`check-issue-labels.sh` は、会話の作業フォルダの `.github/labels.json` を読む」: 往復1で `.claude/hooks/check-issue-labels.sh` 32-33行と290行を確かめた文の言い換えで、中身は変わっていない / 合っていた
- テストの方針「自動のモードでは、Claude がこの設計を書くときに試し、同じ Edit と Write が尋ねられずに通った。試した結果は、research.md の『設計を書くときに試したこと』にある」: research.md 108行は、試した書き先を `.claude/hooks/probe-write.txt` の1つだけと書く。110行は、`.claude/worktrees/` の下の worktree の `.claude/settings.json` が保護されたパスの例外に入るかは文書に書かれていないと書く。`.claude/settings.json` への書き込みは試されていない / 食い違っていた(D1-2-1)
- プロジェクトの決まり「Claude Code の文書は、ファイルで置く管理者の設定に、契約の種類の条件を書いていない(research.md の『管理者の設定』)」: research.md 77行に同じ文と読んだ日付がある。もとの資料はリポジトリの外にある / research.md とは合っていた。実ファイルでは確かめられない

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | `test-gate-work.sh`、`flow-*`。実装の前に試すことの5つ目(入れ子の worktree への Edit と Write) | ホストの bash。開発者の PC の会話 | 一時的な origin。既定のモードと自動のモードの会話 | テストの方針。自動のモードで外の作業フォルダの `.claude/settings.json` に書けるかを試す箇所は 無い(D1-2-1) |
| 1.2 | `gate-work.sh run`、`shellcheck`、`container`。`test-gate-work.sh` の `container` の場合 | ホストの bash、Docker | 外の作業フォルダの記録、偽の `docker`。`.github/CLAUDE.md` 37行の環境変数、75行の Docker のソケットと `/var/lib/kp-check`、63行の `--platform` | gate-work.sh の `container`、部品の節。環境変数とソケットと `--platform` を渡す方法は 無い(D1-2-2) |
| 1.4 | `test-guard.sh` の「保護の一覧に無いゲート設定ファイル」 | ホストの bash、コンテナ | 入力の JSON | テストの方針 |
| 2.1 | `test-guard.sh`、`flow-*`。実装の前に試すことの3つ目(終了コード2が3つのモードで止める) | ホストの bash。開発者の PC | 試しの管理者の設定のファイル、管理者の権限 | テストの方針の「実装の前に試すこと」、設計を見直すきっかけの1つ目 |
| 2.2 | `test-launch.sh`。実装の前に試すことの1つ目と2つ目。手で確かめる手順の1つ目(5つの始め方) | 開発者の PC | 使い捨ての bare の origin と clone、`install` と `uninstall`、管理者の権限 | テストの方針。実装の前の試しは3つの始め方だけを挙げる(D1-2-4) |
| 2.4 | `test-guard.sh` の `KP_GUARD_OS`、alpine と `bash:3.2` のコンテナ。参加者セットアップ手順に足す確かめ方 | ホストの bash、コンテナ。その OS の開発者の PC | `KP_GATE_LAUNCHER_DIR` | テストの方針の「macOS と Linux の PC」、部品の節の参加者セットアップ手順 |
| 2.5 | `test-guard.sh` の場所の点検と会話の移動。実装の前に試すことの4つ目と、手で確かめる手順の2つ目(ConfigChange) | ホストの bash。開発者の PC | 一時的な origin、試しの管理者の設定のファイル | テストの方針 |
| 3.1 | `test-guard.sh` の Bash の点検と git の決まり | ホストの bash、コンテナ | 入力の JSON | guard.pl の書き換えの点検(git のコマンドを引数のパスの決まりから外す箇条)、git の決まり |
| 3.4 | `test-guard.sh` の「`session.sh entered-worktree` の呼び出しが通る」 | ホストの bash | 入力の JSON | テストの方針 |

### 申告

**1. 設計の土台になる外部の機能の試しを、承認の前ではなく、実装の最初のタスクに回す** — プロジェクトの決まりの「使う外部の機能がこのリポジトリで使えるか」、設計を見直すきっかけの1つ目、テストの方針の「実装の前に試すこと」

- Issue の記載: なし
- 決めたこと: 管理者の設定のフックが3つの始め方と `disableAllHooks` のもとで動くか、終了コード2が3つのモードで止めるか、ConfigChange が読み直しを止めるか、既定のモードで入れ子の worktree に書けるかは、design と tasks を承認したあとに、開発者が管理者の権限で試す。1つでも外れたら、ほかのタスクに進まず設計を見直す
- 他にありえた選択肢: 所有者が、design を承認する前に、管理者の権限で同じ試しをする(往復1の D1-1-1 の直し方の案)
- 外れていた場合: 実装のコードは書かれないが、design と tasks の承認を取り消して、管理者の設定に置く方式から選び直す

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 高 | テストの方針の「実装の前に試すこと」の5つ目、research.md の「設計を書くときに試したこと」 | 「自動のモードでは、Claude がこの設計を書くときに試し、同じ Edit と Write が尋ねられずに通った」と書くが、research.md 108行が試した書き先は `.claude/hooks/probe-write.txt` だけである。research.md 110行は、`.claude/worktrees/` の下の worktree の `.claude/settings.json` が保護されたパスの例外に入るかは文書に書かれておらず、「実装の前に試すこと」で試すと書く。ところが、「実装の前に試すこと」の5つ目は既定のモードだけを挙げる。自動のモードで外の作業フォルダの `.claude/settings.json` に Edit と Write ができるかは、設計のときにも、実装の前の試しでも、手で確かめる手順でも、テスト(見張りに JSON を渡すだけ)でも確かめられない。この spec の PR は所有者がファイルを置いて作るので、外れていても出荷まで誰も気づかず、次に `.claude/settings.json` を変える作業で初めて分かる。往復1の D1-1-1 の (3) の残りである | 「実装の前に試すこと」の5つ目を、既定のモードと自動のモードの両方で、`.claude/hooks/` の下と `.claude/settings.json` の両方に Edit と Write を試す形に直す。自動のモードで設計のときに試したのは `.claude/hooks/` の下だけであると書き直す。自動のモードの試しは Claude が自分でできるので、承認の前に試して research.md に控えてもよい |
| D1-2-2 | 中 | gate-work.sh の `container`、部品の節の gate-work/SKILL.md の「今の決まりが求める確認の動かし方」の3つ目 | `container` は `docker run --rm -v "<外の作業フォルダ>:/w:ro" <イメージ> sh -c <コマンド>` の形だけで、「Docker のソケットは渡さない」と決める。部品の節は、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」と「CI で動くスクリプトを手元で確かめる」の確認を、`sh -c` の中身を `container` に渡して動かすと書く。`.github/CLAUDE.md` 37行(PR を出す前に必ず流す形)は `-e` の環境変数を11個持ち、63行は `--platform` を足し、75行は Docker のソケットと `/var/lib/kp-check` の `-v` と `-e TMPDIR` を持つ。`sh -c` の中身だけを渡すと、37行の形は環境変数の無いコンテナで動き、23行の形と同じ確認になって通る。75行の形はソケットが無くて動かない。2つの箇所が合っておらず、`test-gate-work.sh` の `container` の場合も `:ro` の引数だけを見るので、この食い違いを見つけない | `container` が、イメージの前に `docker run` の指定(`-e`、`--platform`、追加の `-v`)を受け取れる形にするかを決める。75行の形(ソケットを渡す)は、`container` で通すか、外の作業フォルダでは別の動かし方にするかを決めて、gate-work/SKILL.md の箇条に書く。「Docker のソケットは渡さない」を残すなら、「CI で動くスクリプトを手元で確かめる」を `container` で動かすという文を直す |
| D1-2-3 | 中 | ファイルの構成の `ワークフロー設計.md` の行、部品の節の同じファイルの箇条 | design は、`ワークフロー設計.md` の書き換える箇所を「4の項」だけにする。同じファイルの188行(2.1 の表)は「チェック設定の保護 / CODEOWNERS + settings.jsonの編集拒否 / 品質チェックの設定がAIの判断で変更されること」と書く。禁止の設定の68行から129行を消したあとは、`settings.json` は品質チェックの設定の編集を拒否しないので、この行は事実と違う文になる。design が検索に使った4つの語は「編集拒否」に当たらないので、この行は見つかっていない。テストも確かめも、この残りを見つけない | 書き換える箇所に、2.1 の表の「チェック設定の保護」の行を足す。行の中身を、CODEOWNERS の承認と、会話の設定とフックの書き換えを見張りが止めることに直すと書く。検索の語に「拒否」を足す |
| D1-2-4 | 低 | テストの方針の「実装の前に試すこと」の1つ目、research.md 137行と154行 | 実装の前の試しは、管理者の設定のフックが動く始め方を3つ(デスクトップアプリの worktree、本体のフォルダ、ターミナル)だけ挙げる。要件2の2の5つのうち、本体のフォルダで始めて途中で worktree に移る会話と、ターミナルで worktree を作って始める会話は、出荷の前の手で確かめる手順で初めて試す。あわせて、research.md 137行「実装のときに3つの OS で試す」と154行「実装のときにテストで確かめる」は、直したあとの design(Windows の PC で、実装の最初のタスクで試す)と合っていない。試しに使う管理者の設定のファイルを Claude がどこに用意するか(リポジトリに入れないこと)も書かれていない | 実装の前の試しの1つ目を、要件2の2の5つの始め方にそろえる。research.md の2つの文を design に合わせる。試しのファイルは scratchpad に作り、コミットしないと書く |
| D1-2-5 | 低 | 部品の節の `ci-tool-fast-update/SKILL.md` の箇条 | 書き換えたあとの Step 4 は、Claude が Edit で版の行を直すと書く。`.claude/skills/ci-tool-fast-update/SKILL.md` 4行の `allowed-tools` は `Read, Write, Grep, Bash` で、Edit が無い。design は、この行を直すかどうかを書いていない | `allowed-tools` に Edit を足すか、足さない理由を書く |

### 前の段階への指摘

前の段階(requirements)への指摘は無い。

- 往復: 2回目 / 高1 中2 低2

## サイクル1 往復3(2026-12-08)

### 審査の範囲

範囲: 差分

- design.md gate-work.sh の `container` と、部品の節の gate-work/SKILL.md の「今の決まりが求める確認の動かし方」の3つ目と4つ目、テストの方針の `test-gate-work.sh`: 差分が、`container` に `-e` と `--platform` を足し、Docker のソケットを渡す確認を Bash で直に動かす形に分けたため。3つの箇所が同じ形を書いているかを見た
- design.md guard.pl の Bash の点検(読むだけのコマンドの一覧に無いコマンドの引数の決まり)と `gate-work.sh` の呼び出しを通す箇条: 差分が足した、Bash で直に動かす `docker run` のコマンドと `gate-work.sh container` の呼び出しが、見張りのプログラムに止められないかを見るため。直に動かすコマンドの引数は、外の作業フォルダの最上位のパスとコンテナの中のパスで、保護のパスに当たらない
- `.github/CLAUDE.md` の「シェルのスクリプトのテスト」「CI で動くスクリプトを手元で確かめる」「期待一覧を変えるとき」: 差分が、この3つの節のコマンドの形ごとに動かし方を決めたため
- design.md テストの方針の「実装の前に試すこと」の5つ目と、research.md の「設計を書くときに試したこと」: 差分が、自動のモードで試した書き先を書き直したため
- design.md ファイルの構成の「Claude が変えるファイル」と検索の文、部品の節の `ワークフロー設計.md` の箇条、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` の 2.1 の表と4の項: 差分が、書き換える箇所に 2.1 の表の行を足し、検索の語を足し、ファイルの構成の行を部品の節を指す形にまとめたため。まとめた行が指す部品の節の見出しが本文にあることと、まとめる前の中身が部品の節に残っていることを見た
- design.md 作らないものの1つ目と2つ目の箇条と、requirements.md の範囲の節の「この spec で決めないこと」: 差分が、この2つの箇条を書き直したため
- requirements.md の要件1の1、1の2: 差分が直したテストと試しが、この2つの受入基準を挙げているため
- 「見張り」を「見張りのプログラム」に直した行と、索引、refspec、木の語の説明を足した行: 言い換えと説明の追加で、決めごとは変わっていない。ほかの箇所への影響は無い

### 実ファイルで確かめた文

- gate-work.sh の `container`「`.github/CLAUDE.md` は、Docker のソケットを渡すコマンドを、自動の許可の判定に任せている」: `.github/CLAUDE.md` 80行 / 合っていた
- 部品の節「`.github/CLAUDE.md` のコンテナのコマンドの `-e` と `--platform` の指定と、`sh -c` の中身」「PR を出す前に流す、GitHub Actions の環境変数を入れた形」: `.github/CLAUDE.md` 23行(`-v` と `sh -c` だけ)、37行(`-e` が11個)、63行(`--platform`) / 合っていた。3つの形は、どれも `container [-e …]... [--platform …] <イメージ> <コマンド>` で動かせる
- 部品の節「『Linux のファイルの権限』の確認: Docker のソケットを渡す」「`.github/CLAUDE.md` のコマンドの `$(pwd -W)`」「判定に止められたときの扱いは `.github/CLAUDE.md` のとおり」: `.github/CLAUDE.md` 75行、80行 / 合っていた
- 部品の節「このコマンドは許可の一覧に当たらない」: `.claude/settings.json` 11-53行(許可の一覧の docker の行は `docker compose up -d` `docker compose ps` `docker ps` だけ) / 合っていた
- gate-work.sh の `container`「このサブコマンドの呼び出しは、許可の一覧の1行に当たる」: 足す行 `Bash(bash .claude/scripts/gate-work/gate-work.sh *)` は design のファイルの構成にある。今の `.claude/settings.json` 12-14行に同じ形の行がある / 合っていた
- テストの方針「自動のモードでは、`.claude/hooks/` の下と `.claude/settings.json` のそれぞれに Edit と Write を試し、どれも尋ねられずに通った。試した結果は、research.md の『設計を書くときに試したこと』にある」: research.md 110行(`.claude/hooks/probe-write.txt` に Write と Edit)、111行(`.claude/settings.json` に Edit と Write、`.claude/hooks/probe-write.sh` に Write) / 合っていた
- 部品の節「`ワークフロー設計.md` の 2.1 の表の『チェック設定の保護』の行の『CODEOWNERS + settings.jsonの編集拒否』」: `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 188行 / 合っていた
- ファイルの構成「所有者にファイルを置かせる手順の語と、禁止の設定が書き込みを止めることを書いた語(`cp` のコマンド、完成品、人間が配置、deny、拒否、禁止の設定、書けない)で検索した。当たった文書は3つだけ」: 拒否、禁止の設定、書けない、編集拒否の語で `.kiro/specs/` を除いて検索した。禁止の設定が書き込みを止めることを書いた文は、`ワークフロー設計.md` 188行と222行、`ci-tool-fast-update/SKILL.md` 43行だけだった。ほかの当たりは、スクリプトの失敗の文や別の話題の文である。手で置、人間が置、所有者が置、deny に当の語でも検索し、当たったのは `.github/CLAUDE.md` 7行と13行、`ci-tool-fast-update/SKILL.md` 45行、`ワークフロー設計.md` 226行だけだった / 合っていた
- 作らないもの「requirements.md の範囲の節の『この spec で決めないこと』に書いたもの」: requirements.md 59-62行(61行が PR を承認まで main に入れない仕組み、62行が main に入ったあとに変わる時期) / 合っていた
- 作らないもの「この決まりは、CLAUDE.md の『人間に提案する』の箇条と、各 verify のスキルの同じ決まりである」: `CLAUDE.md` の自律動作の境界の2つ目の箇条、`.claude/skills/verify-terraform/SKILL.md` 42行と46行 / 合っていた
- ファイルの構成「部品の節『check-verify-before-stop.sh と check-ship-watch-before-stop.sh と restore-after-compact.sh』のとおり」「部品の節『gate-work/SKILL.md・…・参加者セットアップ手順.md』のとおり」: design.md 388行と405行の見出し / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | `test-gate-work.sh`、`flow-*`。実装の前に試すことの5つ目(既定のモードで、入れ子の worktree の `.claude/hooks/` と `.claude/settings.json` への Edit と Write)。自動のモードは設計のときに試した結果 | ホストの bash。開発者の PC の会話 | 一時的な origin。既定のモードの会話。research.md の試しの控え | テストの方針の「実装の前に試すこと」、research.md の「設計を書くときに試したこと」 |
| 1.2 | `gate-work.sh container`(`-e` と `--platform` を渡す形)、Bash で直に動かす `docker run`(Docker のソケットを渡す形)。`test-gate-work.sh` の `container` の場合 | ホストの bash、Docker | 外の作業フォルダの記録、偽の `docker`、`.github/CLAUDE.md` 37行の環境変数、63行の `--platform`、75行のソケットと `/var/lib/kp-check`、外の作業フォルダのドライブ文字の形の絶対のパス | gate-work.sh の `container`、部品の節の「今の決まりが求める確認の動かし方」、テストの方針の `test-gate-work.sh` |

### 申告

**1. Docker のソケットを渡す確認は、`gate-work.sh` を通さず、Claude が Bash で直に動かす** — gate-work.sh の `container`、部品の節の「今の決まりが求める確認の動かし方」の4つ目

- Issue の記載: なし
- 決めたこと: `container` は `-e` と `--platform` だけを受け取り、ほかの `docker run` の指定を拒む。「Linux のファイルの権限」の確認だけは、Claude が、外の作業フォルダの絶対のパスを `-v` に書いた `docker run` を Bash で直に打つ。このコマンドは、今までどおり自動の許可の判定を通り、止められたら所有者に許可を求める
- 他にありえた選択肢: `container` がソケットも渡せる形にする。その場合、許可の一覧の1行に当たるので、ソケットを渡すコマンドが判定を通らずに動く
- 外れていた場合: 手戻りは小さい。`container` の受け取る指定と、スキルの箇条を直す

### 指摘

この往復の指摘は無い。

往復2の D1-2-1(高)、D1-2-2(中)、D1-2-3(中)は、差分で直っていることを確かめた。D1-2-4 と D1-2-5(どちらも低)は、response が tasks で書くと記録しており、この往復ではもう一度出さない。

### 前の段階への指摘

前の段階(requirements)への指摘は無い。

- 往復: 3回で収束 / 未解決: 0件

## サイクル2 往復1(2026-12-08)

### 審査の範囲

範囲: 差分

- design.md テストの方針の「実装の前に試すこと」の5つ目(492-496行)と、research.md の「設計を書くときに試したこと」「保護されたパスと許可の決まり」: 差分が、既定のモードの見込みを「尋ねられずに通る」から「開発者に尋ねる」に直し、モードごとの動きと、結果の置き場所を書いたため
- design.md 設計を見直すきっかけの1つ目(48行)と、「実装の前に試すこと」の前書き(487行): 差分が「結果が外れたとき」を「この設計が見込んだ動きと違う結果が出たとき」に直したため。5つ目の見込みを直したあとも、2つの文が合っていることを見た
- design.md 全体の構成の「外の作業フォルダは、会話の作業フォルダの `.claude/worktrees/` の下に置く」の段落(101行)と、gate-work.sh の「いつ動くか」(360行): 「尋ね」の語で検索して当たった。101行は「作業フォルダの外への書き込みとして」尋ねないと書いており、直した5つ目(守るフォルダへの書き込みとして尋ねる)と理由が別なので、食い違わない
- design.md 部品の節の gate-work/SKILL.md の中身(413-423行)と参加者セットアップ手順(437-439行): 既定のモードの会話で開発者が尋ねられることを、Claude と開発者が読む文書に書くかを見るため
- requirements.md 要件1の1と、Issue の本文の「困っていること」: 差分が「開発者が許可を押す作業は、ファイルを置く作業ではないので、要件1の1を満たす」と書いたため
- design.md 設計を見直すきっかけの2つ目(49行)、安全の残る穴の4つ目(510行)、性能の目標(515行)、launch.sh の「いつ動くか」(312行): 差分が「見張りの呼び出し」を「起動のプログラムの呼び出し」「起動のプログラムと見張りのプログラムの1回の呼び出し」に直したため
- design.md 使う既存の仕組みの `protect-main.sh` の箇条(41行)と gate-work.sh の `commit` と `push`(371-372行): 差分が「外の作業フォルダのスクリプトが自分で main へのコミットと push を拒む」の文を消したため。同じ決めごとが371-372行に残っていることを確かめた
- design.md 概要(9行)と作るもの(16行): 差分が、見張りのプログラムが何をするかの文を概要から消したため。同じ中身が16行に残っていることを確かめた
- tasks.md タスク1(5-26行): 直した5つ目を試すタスクが、同じ見込みを書いているかを見るため。18行は、既定のモードで尋ねたことを結果として書く形で、design と合っている
- 「見張り」を「見張りのプログラム」に直した行、箇条を分けた行、主語を足した行: 言い換えで、決めごとは変わっていない。ほかの箇所への影響は無い

### 実ファイルで確かめた文

- ファイルの構成「禁止の設定の68行から129行を消す。55行から67行の、Bash のコマンドを禁止する行は残す」: `.claude/settings.json` 55-67行(13行とも `Bash(…)` の形)、68-129行(Edit と Write の62行) / 合っていた
- 作らないもの「これらのフックは、今も `CLAUDE_PROJECT_DIR` を見て spec を探す」: `.claude/hooks/check-spec-review-before-stop.sh` 22行、`notify-spec-review.sh` 25行、`record-spec-review.sh` 27行 / 合っていた
- 使う既存の仕組み「`protect-main.sh` が見るのは、`git` に commit か push が続く形である。そのため、`gate-work.sh commit -F` と `gate-work.sh push` を見ない」: `.claude/hooks/protect-main.sh` 35行、111-125行 / 合っていた
- 部品の節「`.github/CLAUDE.md` の『書き込みと push』の節の、禁止の設定で止まることと、scratchpad で作って `cp` のコマンドを渡すことと、`cmp` で確かめることの箇条」: `.github/CLAUDE.md` 7行(`.claude/settings.json` の deny に当たって止まる)、10行、13行 / 合っていた
- guard.pl「このコマンド(`session.sh entered-worktree`)が `.claude/settings.local.json` を移った先の worktree に写す。`.worktreeinclude` に従ってファイルを写す」: `.claude/scripts/parallel/session.sh` 103行、1867-1880行。`.worktreeinclude` は最上位にある / 合っていた
- プロジェクトの決まり「この spec の PR で所有者が最後にもう1回ファイルを置く手順は、『移行』の節に書いた」: design.md 529行 / 合っていた
- テストの方針「試した結果は、research.md の『設計を書くときに試したこと』と『実装の前に試したこと』にある」: research.md に「実装の前に試したこと」の節は無い(節は108行の「設計を書くときに試したこと」まで)。「設計を書くときに試したこと」の110行と111行は「既定のモードでの動きは試していない」と書き、113行は既定のモードの動きを「文書に書かれていない」「『実装の前に試すこと』で試す」と書く。既定のモードで尋ねられたこと、許可を押すと書き込まれること、会話の間の書き込みを許す選択肢があることを、いつどう試したかは、どこにも控えられていない / 食い違っていた(D2-1-1)
- テストの方針「既定のモードと `acceptEdits` のモードでは、守るフォルダへの書き込みを尋ねる」「`bypassPermissions` のモードでは、Claude Code の文書のとおり、尋ねられずに通る」「自動のモードでは、自動の許可の判定が決める。設計を書くときに試したときは、どれも尋ねられずに通った」: research.md 98行(default と acceptEdits では尋ね、auto では判定役に回り、dontAsk では拒み、bypassPermissions では通る)、110-111行(自動のモードの試し) / research.md とは合っていた。もとの資料はリポジトリの外にあり、実ファイルでは確かめられない
- 使う既存の仕組み「管理者の設定を複数のファイルに分けて置くフォルダ `managed-settings.d/`」: research.md 74行 / research.md とは合っていた。実ファイルでは確かめられない

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | 実装の前に試すことの5つ目(既定のモードの会話で、入れ子の worktree の `.claude/hooks/` の下と `.claude/settings.json` への Edit と Write が尋ねられ、許可を押すと書き込まれること)。`test-gate-work.sh`、`flow-*` | 開発者の PC の会話。ホストの bash | 既定のモードの会話、禁止の設定にゲート設定ファイルの行が無いプロジェクトの設定を持つ使い捨てのリポジトリと、その `.claude/worktrees/` の下の worktree。試しの結果の控え | テストの方針の「実装の前に試すこと」(487行、492-496行)。試しの結果の控えは、design が挙げる research.md の節に 無い(D2-1-1) |

### 申告

**1. 既定のモードと `acceptEdits` のモードの会話では、開発者が許可を押すまで、Claude の書き込みが止まる。これを要件1の1を満たすものとして扱う** — テストの方針の「実装の前に試すこと」の5つ目

- Issue の記載: あり。「困っていること」は「所有者がファイルを手で置くまで、AI の作業が止まる」、「どうなれば解決か」は「所有者にファイルを置いてもらわずに、PR を作るところまで進められる」と書く。許可の画面については書いていない
- 決めたこと: 外の作業フォルダの置き場所(会話の作業フォルダの `.claude/worktrees/` の下)と、作る仕組みは変えない。既定のモードと `acceptEdits` のモードの会話では、外の作業フォルダの `.claude/hooks/` の下と `.claude/settings.json` への Edit と Write のたびに、Claude Code が開発者に尋ね、開発者が許可を押すか、会話の間の書き込みを許す選択肢を選ぶ。尋ねられないのは、自動のモード(判定が通したとき)と `bypassPermissions` のモードの会話だけである
- 他にありえた選択肢: 外の作業フォルダを、Claude Code が守るフォルダとして扱わない場所に置く(その場所が作業フォルダの外なら、別の理由で尋ねられる)。会話の設定とフックを変える作業を、自動のモードの会話に限ると決める
- 外れていた場合: 所有者が、許可を押すために会話に戻ることも「作業が止まる」に数えるなら、外の作業フォルダの置き場所から選び直す。会話の間の書き込みを許す選択肢が無いか、補助役の会話では効かないなら、開発者は書き込みのたびに許可を押すことになる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-1-1 | 中 | テストの方針の「実装の前に試すこと」の5つ目(492-496行) | 直した見込みは、試しの結果をもとにしているが、その試しの控えがどこにも無い。496行は「試した結果は、research.md の『設計を書くときに試したこと』と『実装の前に試したこと』にある」と書くが、research.md に「実装の前に試したこと」の節は無い。「設計を書くときに試したこと」の110行と111行は「既定のモードでの動きは試していない」、113行は既定のモードの動きを「『実装の前に試すこと』で試す」と書いたままで、直した design と合わない。493行の3つの文(尋ねること、許可を押すと書き込むこと、会話の間 `.claude` のフォルダへの書き込みを許す選択肢を選ぶと残りの書き込みが尋ねられないこと)は、いつ、どの PC の、どの版の Claude Code の、どの始め方の会話で、何をして確かめたかが書かれていない。とくに3つ目の文は、research.md 98行の文書の控えにも無く、根拠が1つも残っていない。所有者は、この文をもとに「許可を押す作業で足りる」と判断して承認する。あわせて、同じ節の487行は「Claude は、試した日付と手順と結果を research.md に控える」とこれからのこととして書き、496行は「ある」と書いていて、2つの文が合っていない | 承認の前に、タスク1で開発者が返した既定のモードの試しの結果(日付、PC と OS、Claude Code の版、会話の始め方、書き込んだパス、出た画面の選択肢、許可を押したあとの動き、会話の間の許可を選んだあとの次の書き込みの動き)を、research.md の「実装の前に試したこと」の節に書く。試していない文(`acceptEdits` のモード、会話の間の許可の選択肢)があれば、design の493行で、試した文と、文書から読んだ文と、まだ試していない文を分けて書く。research.md の110行、111行、113行の「既定のモードでの動きは試していない」「試す」を、試した結果を指す形に直す。節を書くのがタスク1の残りの試しのあとになるなら、496行を「『実装の前に試したこと』に控える」に直し、既定のモードの結果だけを先に「設計を書くときに試したこと」か新しい節に控える |
| D2-1-2 | 低 | 部品の節の gate-work/SKILL.md の中身(413-423行)、テストの方針の5つ目(492-495行) | 既定のモードと `acceptEdits` のモードの会話で開発者が尋ねられることは、テストの方針にだけ書かれ、Claude が作業のときに読む gate-work/SKILL.md の中身には無い。尋ねられて開発者が断ったときに、Claude が同じ書き込みを Bash のコマンドで通さないことも書かれていない(見張りのプログラムは外の作業フォルダへの書き込みを通すので、止めるのは Claude Code の許可の画面だけである)。また、research.md 98行は `dontAsk` のモードでは守るフォルダへの書き込みを拒むと書くが、5つ目の箇条は `dontAsk` のモードを挙げていない | gate-work/SKILL.md の手順に、既定のモードと `acceptEdits` のモードでは開発者が許可を尋ねられることと、断られた書き込みを別のコマンドで通さないことを足す。5つ目の箇条に `dontAsk` のモードの動き(拒まれるので、このモードの会話では会話の設定とフックを変える作業をしない)を足すか、挙げない理由を書く |
| D2-1-3 | 低 | 設計を見直すきっかけの2つ目(49行)、性能の目標(515行) | 差分は、性能の目標を「起動のプログラムと見張りのプログラムの1回の呼び出しを1秒以内」に直したが、同じ基準を書く49行は「見張りの1回の呼び出しが、Windows の PC で1秒を超えるとき」のままである。49行だけを読むと、起動のプログラムの時間を含むかが分からない | 49行を「起動のプログラムと見張りのプログラムの1回の呼び出しが」に直す |

### 前の段階への指摘

前の段階(requirements)への指摘は無い。

- 往復: 1回目 / 高0 中1 低2

## サイクル2 往復2(2026-12-08)

### 審査の範囲

範囲: 差分

- design.md テストの方針の「実装の前に試すこと」の5つ目(492-498行)と、research.md の「実装の前に試したこと」(115-137行)、「設計を書くときに試したこと」(110行、111行、113行)、「保護されたパスと許可の決まり」(98行): 差分が、既定のモードの箇条を、試して確かめた文と、文書と画面から読んで試していない文に分け、会話の残りが尋ねられないという文を消したため。D2-1-1 の直しが、research.md の控えと1文ずつ合うかを見た
- design.md 「実装の前に試すこと」の前書き(487行)と、プロジェクトの決まりの「使う外部の機能がこのリポジトリで使えるか」(58行)と、設計を見直すきっかけの1つ目(48行): 「試す」「試し」の語で検索して当たった。493行が「試して確かめた」と書いたあとも、これらの文が合っているかを見るため
- requirements.md 要件1の1(77行): 差分が、495行に要件1の1の言い換え(所有者にファイルを置くよう頼まずに Claude が PR を作る)を足したため
- design.md 部品の節「.claude/settings.json(会話の設定)」(401-405行): 差分が、ファイルの構成の `.claude/settings.json` の箇条(134行)から、消す行と足す許可と足すフックの文を消し、この節を指す形に直したため。消した3つの決めごとが、405行に残っていることを確かめた
- design.md guard.pl の場所の点検の最後の箇条(254行)と、tasks.md タスク3の完了の確かめ方(59行): 差分が、失敗したときの扱い(463行)から「止めた理由に、比べた基準と違ったパスを書く」を消したため。同じ決めごとが254行に残り、tasks.md の59行と合っていることを確かめた
- design.md データの形の `lock/`(450行): 差分が、guard.pl の「いつ動くか」(234行)に錠の説明の文を足したため。2つの文は合っている
- design.md gate-work.sh の「呼び出し方」(362行)と `open`(366行): 差分が、101行の主語を「`gate-work.sh` は、外の作業フォルダを…作る」に直したため。作る場所と作る部品は、362行と366行と合っている
- 概要(9行)、場所の点検(246行)、移行(532行)の差分: 文を分けた行と主語を足した行で、決めごとは変わっていない。ほかの箇所への影響は無い
- 前の段階の記録(requirements-review.md と requirements-response.md)が design で書くと記録した食い違い(R1-1-7、R1-1-8、R2-2-3、R2-3-1): 差分の行はどれにも触れていないので、読み直していない

### 実ファイルで確かめた文

- ファイルの構成「55行から67行の、Bash のコマンドを禁止する行は残す」と、部品の節「消すのは68行から129行である」: `.claude/settings.json` 55-67行(13行とも `Bash(…)`)、68-129行(Edit と Write の62行)、130行(配列の終わり) / 合っていた
- 部品の節「UserPromptSubmit に `check-gate-launcher.sh` を足す」: `.claude/settings.json` 344行(`"UserPromptSubmit"` がある) / 合っていた
- 全体の構成「`.gitignore` が `.claude/worktrees/` を無視する」: `.gitignore` 9行 / 合っていた
- テストの方針「既定のモードの会話では、書き込んでよいかを開発者に尋ねる。開発者が実装の最初のタスクで試して確かめた。尋ねる画面は、許可する選択肢と、その会話の間 `.claude` のフォルダへの書き込みを許す選択肢と、断る選択肢を示した」: research.md 119行(試した環境)、129-133行(`claude --permission-mode default` で始めた会話の4つの書き込みと、画面の3つの選択肢) / research.md とは合っていた。試しそのものはリポジトリの外で行われ、実ファイルでは確かめられない
- テストの方針「`acceptEdits` のモードでも同じく尋ねる。許可を押すと書き込む。この2つは、文書と尋ねる画面の選択肢から読んだことで、試していない」: research.md 98行(default と acceptEdits では尋ねる)、134行(許可を選んだあとの動きは試していない) / research.md とは合っていた
- テストの方針「試した結果は、research.md の『設計を書くときに試したこと』と『実装の前に試したこと』にある」: research.md 108行と115行に2つの節がある。110行、111行、113行は、115行の節を指す文に直っている / 合っていた
- テストの方針「自動のモードでは、Claude がこの設計を書くときに試したときは、どれも尋ねられずに通った」: research.md 110-111行 / research.md とは合っていた
- 「実装の前に試すこと」の1つ目から4つ目の見込み: research.md 121-128行(5つの始め方、`disableAllHooks`、3つのモードと通すフック)、136行(ConfigChange) / どれも見込みのとおりの結果が控えられていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | 実装の前に試すことの5つ目(既定のモードの会話で、入れ子の worktree の `.claude/hooks/` の下と `.claude/settings.json` への Edit と Write が尋ねられること)。`test-gate-work.sh`、`flow-*` | 開発者の PC の会話。ホストの bash | 既定のモードの会話、禁止の設定にゲート設定ファイルの行が無い使い捨てのリポジトリと、その `.claude/worktrees/` の下の worktree。試しの結果の控え | テストの方針の「実装の前に試すこと」(487行、492-498行)。控えは research.md 115-137行にある |
| 2.5 | `test-guard.sh` の場所の点検の場合と会話の移動の場合(止めた理由に、場所と違ったパスと比べた基準と戻し方が出ること) | ホストの bash | 一時的なフォルダの bare の origin と clone と worktree | guard.pl の場所の点検(254行)、テストの方針(478-479行) |

### 申告

**1. 既定のモードと `acceptEdits` のモードの会話では、開発者が許可を押すまで Claude の書き込みが止まる。これを要件1の1を満たすものとして扱う。許可を押したあとの動きは試さずに進める** — テストの方針の「実装の前に試すこと」の5つ目(493-495行)

- Issue の記載: あり。「困っていること」は「所有者がファイルを手で置くまで、AI の作業が止まる」、「どうなれば解決か」は「所有者にファイルを置いてもらわずに、PR を作るところまで進められる」と書く。許可の画面については書いていない
- 決めたこと: 外の作業フォルダの置き場所と作る仕組みは変えない。既定のモードで尋ねることは試して確かめた。`acceptEdits` のモードでも尋ねることと、許可を押すと書き込まれることは、文書と画面の選択肢から読んだだけで、試していない。会話の間の書き込みを許す選択肢を選んだあとに尋ねられなくなるかは、design に書いていない
- 他にありえた選択肢: 承認の前に、許可を押したあとの書き込みと、会話の間の書き込みを許す選択肢を選んだあとの次の書き込みを試す。外の作業フォルダを、Claude Code が守るフォルダとして扱わない場所に置く。会話の設定とフックを変える作業を、自動のモードの会話に限る
- 外れていた場合: 所有者が、許可を押すために会話に戻ることも「作業が止まる」に数えるなら、外の作業フォルダの置き場所から選び直す。許可を押しても書き込まれないなら、既定のモードと `acceptEdits` のモードの会話では、この仕組みで会話の設定とフックを変えられず、実装のあとの手で確かめる手順か最初の作業で分かる。会話の間の選択肢が効かないなら、開発者は書き込みのたびに許可を押す

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-2-1 | 低 | テストの方針の「実装の前に試すこと」の前書き(487行)、プロジェクトの決まりの「使う外部の機能がこのリポジトリで使えるか」(58行) | 493行は「開発者が実装の最初のタスクで試して確かめた」、498行は結果が research.md に「ある」と書くが、同じ節の前書きの487行は「開発者が…試す」「Claude は、試した日付と手順と結果を research.md に控える」と、これからのこととして書いたままである。58行も「実装の最初のタスクで、開発者が自分の PC で試す」のままである。5つの項目はどれも research.md 115-137行に結果があるので、作るものは変わらない | 487行と58行に、試しが 2026-12-08 に済み、結果が research.md の「実装の前に試したこと」にあることを1文足す |
| D2-2-2 | 低 | research.md 設計の判断の「確かめること」(164行)、リスクと対処の1つ目(181行)、「実装の前に試したこと」の後片付け(137行) | D2-1-1 の直しは110行、111行、113行を直したが、同じ research.md の164行は「保護されたパスとして尋ねられるかを、実装のときに3つの OS で試す」、181行は「`bypassPermissions` の会話で…実装のときにテストで確かめる」と、試す前の文のままである。164行の「3つの OS」は、design の502行(確認に使える PC は Windows の PC だけ)とも合わない。137行は、試しのファイルと使い捨てのリポジトリを「消す」と書き、消したかどうかを書いていない(tasks.md タスク1の完了の確かめ方の7つ目は、消したことを求める)。design の本文は変わらない | 164行と181行を、115行の節の結果を指す文に直す。137行は、消したあとに「消した」と書く |

### 前の段階への指摘

前の段階(requirements)への指摘は無い。

- 往復: 2回で収束 / 未解決: 0件
