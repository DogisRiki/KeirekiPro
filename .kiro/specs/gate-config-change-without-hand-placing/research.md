# 調査と設計の判断

## 今あるものについて確かめた文

- requirements.md はじめに「`.claude/settings.json` の禁止の設定が書き換えを止める。止められるのは、`.github/` の下のファイル、`.claude/settings.json`、`.claude/settings.local.json`、`.claude/hooks/` の下のファイル、frontend と backend の品質チェックの設定ファイル、`.editorconfig`」: `.claude/settings.json` 54行(`"deny"`)から129行(コミット 012f5262)
- requirements.md はじめに「ゲート設定ファイルの一覧は CLAUDE.md の自律動作の境界にある」: `CLAUDE.md` 39-41行(コミット 012f5262)
- requirements.md はじめに「Claude は、書き換えたあとのファイルを作業用の場所で作り、所有者に、そのファイルを写すコマンドを渡す」: `.github/CLAUDE.md` 7-12行(コミット 012f5262)
- requirements.md はじめに「デスクトップアプリで worktree を作って始めた会話は、本体のフォルダの設定とフックを使う」: https://code.claude.com/docs/en/worktrees.md の「What worktrees share with the main checkout」(2026-12-07 に読んだ)
- requirements.md はじめに「途中で worktree に移った会話は、移った先の worktree の設定を使う」: https://code.claude.com/docs/en/worktrees.md の「Ask Claude to create a worktree」(2026-12-07 に読んだ)。同じ節は、`${CLAUDE_PROJECT_DIR}` が会話を始めたフォルダを指したままになると書く。`.claude/settings.json` のフックは、どれも `${CLAUDE_PROJECT_DIR}/.claude/hooks/` の下のプログラムを動かす
- requirements.md はじめに「ターミナルで worktree のフォルダを開いて始めた会話は、その worktree の設定とフックを使う」: 2026-12-08 に試した。使い捨てのリポジトリの worktree で `claude -p` を動かすと、worktree の `.claude/settings.json` に書いたフックが動き、`CLAUDE_PROJECT_DIR` は worktree を指した
- requirements.md はじめに「ターミナルで worktree を作って始めた会話は、その worktree の設定とフックを使う」: 2026-12-08 に試した。使い捨てのリポジトリで `claude -w wt2 -p` を動かすと、新しい worktree にあるコミット済みの設定のフックが動き、本体のフォルダのコミットしていない設定は使われなかった。`CLAUDE_PROJECT_DIR` は新しい worktree を指した
- requirements.md はじめに「フックが読み込んで動かすプログラム」があること: `.claude/hooks/session-registry.sh` 57-60行と `.claude/hooks/restore-after-compact.sh` 62-64行が `.claude/scripts/parallel/lib.sh` を読み込む。`.claude/hooks/usage-hook.sh` 12行が `.claude/scripts/usage/extract.pl` を動かす(コミット 012f5262)
- requirements.md 言葉の意味「フックが止めるか通すかを決める決まりとして読むデータのファイル」: `.claude/hooks/check-issue-labels.sh` 32-33行と290行が `.github/labels.json` を読み、`.claude/hooks/check-ship-watch-before-stop.sh` 16行と137行が `.github/audit/required-checks.json` を読む(コミット 012f5262)
- requirements.md 範囲「今の決まりは、Claude がゲート設定ファイルを変更しないと書いている」: `CLAUDE.md` 39行(コミット 012f5262)
- requirements.md 要件3「会話の設定とフックのうち、今の禁止の設定が書き換えを止めているのは、`.claude/settings.json` と `.claude/settings.local.json` と `.claude/hooks/` の下のファイルと、`.github/` の下にあるデータのファイル」「`.claude/scripts/` の下のプログラムの書き換えは、今の禁止の設定では止まらない」: `.claude/settings.json` 68-75行。`.claude/scripts/` の下は禁止の設定に無い(コミット 012f5262)
- requirements.md 要件3の2「今は、`.github/CLAUDE.md` に、`.github/` への書き込みについて同じ決まりがある」: `.github/CLAUDE.md` 3行、7-9行(コミット 012f5262)
- requirements.md 範囲「CODEOWNERS がゲート設定ファイルを所有者のものにし」: `.github/CODEOWNERS` 13行(`/.github/`)、16行(`/.claude/`)、98行(`/.github/CODEOWNERS`)ほか(コミット 012f5262)
- requirements.md 範囲「ruleset `main` がコードオーナーの承認を必須にし」: `gh api repos/DogisRiki/KeirekiPro/rulesets/2986186` の `require_code_owner_review` が `true`(2026-12-08 に読んだ)
- requirements.md 範囲「escape-hatch のチェックが所有者の承認を求める」: `.github/scripts/check-escape-hatches.sh` 304-311行(コミット 012f5262)
- requirements.md 要件3の4「`.claude/settings.local.json` はリポジトリに入らない」: `.gitignore` 6行(コミット 012f5262)
- requirements.md 要件3の4「本体のフォルダの `.claude/settings.local.json` を、移った先の worktree に写す今の動き」: `.worktreeinclude` の `.claude/settings.local.json` の行と、`.claude/scripts/parallel/session.sh` 101-103行の `entered-worktree` の説明(コミット 012f5262)
- design.md 使う既存の仕組み「フックのプログラムの多くが `hook-json.sh` を読み込む」: `.claude/hooks/check-encoding.sh` 14行、`protect-main.sh` 28行、`check-verify-before-stop.sh` 29行、`check-ship-watch-before-stop.sh` 35行、`session-registry.sh` 31行ほかが `. "$(dirname "$0")/hook-json.sh"`(コミット 012f5262)
- design.md 使う既存の仕組み「`check-spec-review-before-stop.sh` と `notify-spec-review.sh` が `spec-review-scan.sh` を読み込む」: `.claude/hooks/check-spec-review-before-stop.sh` 23-26行、`.claude/hooks/notify-spec-review.sh` 26-29行(コミット 012f5262)
- design.md 使う既存の仕組み「`record-spec-review.sh` が `agent-model.pl` を動かす」: `.claude/hooks/record-spec-review.sh` 84行(コミット 012f5262)
- design.md 使う既存の仕組み「`extract.pl` が `usage-config.json` を読み、隣の `usage.sh session-context` を動かし、`usage.sh` が `github.pl` を動かす」: `.claude/scripts/usage/extract.pl` 157行、200-215行。`.claude/scripts/usage/usage.sh` 37-38行、76行、710行、714行(コミット 012f5262)
- design.md 使う既存の仕組み「`check-issue-labels.sh` は入力の cwd の git の最上位の `.github/labels.json` を読む」: `.claude/hooks/check-issue-labels.sh` 31-33行、283-290行(コミット 012f5262)
- design.md 使う既存の仕組み「`check-verify-before-stop.sh` と `check-ship-watch-before-stop.sh` は入力の cwd の git の最上位を作業フォルダにする」: `.claude/hooks/check-verify-before-stop.sh` 14-20行、47-50行。`.claude/hooks/check-ship-watch-before-stop.sh` 47-56行(コミット 012f5262)
- design.md 使う既存の仕組み「`check-ship-watch-before-stop.sh` は作業フォルダのブランチが空か main なら何もしない」: `.claude/hooks/check-ship-watch-before-stop.sh` 52-56行(コミット 012f5262)
- design.md 使う既存の仕組み「`protect-main.sh` は `-C <path>` を読んでそのリポジトリのブランチを見るが、commit と push の形は `git commit -F` と `git push -u origin` で始まる形だけを通す」: `.claude/hooks/protect-main.sh` 62-89行、104-112行(コミット 012f5262)
- design.md 使う既存の仕組み「`run-check.sh` は作業フォルダの `.claude/.state/gate-run-<領域>.txt` に通った時刻を書く」: `.claude/scripts/parallel/run-check.sh` 17行、252行(コミット 012f5262)
- design.md 使う既存の仕組み「`session.sh prune` は `git worktree prune` を打ち、会話の記録のある作業フォルダだけを片付ける」: `.claude/scripts/parallel/session.sh` 506-560行(コミット 012f5262)
- design.md 使う既存の仕組み「並行作業の記録は git の共通のフォルダの下に置く」: `.claude/scripts/parallel/lib.sh` 34行(コミット 012f5262)
- design.md 使う既存の仕組み「許可の一覧に git の commit と push と switch と merge origin/* の形がある」: `.claude/settings.json` 18-33行(コミット 012f5262)
- design.md 使う既存の仕組み「禁止の一覧のうちゲート設定ファイルの書き換えを止める行は 68行から129行にある」: `.claude/settings.json` 68-129行(コミット 012f5262)
- design.md 使う既存の仕組み「出荷の前の審査は `code-review` を `low origin/main...HEAD plus uncommitted changes` で呼ぶ」: `.claude/skills/ship-it/SKILL.md` 48行(コミット 012f5262)
- design.md 使う既存の仕組み「出荷は `git commit -F` と `git push -u origin <ブランチ名>` で、push の前に pre-push の3つのスクリプトを動かす」: `.claude/skills/ship-it/SKILL.md` 24-31行、90行、93行(コミット 012f5262)
- design.md 使う既存の仕組み「出荷は衝突のときに手元で `git merge origin/main` し、push を拒まれたら `git merge origin/<ブランチ名>` する」: `.claude/skills/ship-it/SKILL.md` 253行、267行(コミット 012f5262)
- design.md 使う既存の仕組み「verify-all は、いまの作業フォルダを `run-check.sh` で検査し、shellcheck を作業フォルダの最上位で動かす」: `.claude/skills/verify-all/SKILL.md` 36-42行(コミット 012f5262)
- design.md 使う既存の仕組み「フックのテストはホストで `bash .claude/hooks/tests/test-<名前>.sh` で流し、`KP_TEST_CASE` で場合を選べる」: `.claude/hooks/tests/test-protect-main.sh` 5行、`.claude/hooks/tests/test-check-verify-before-stop.sh` 6-7行(コミット 012f5262)
- design.md 使う既存の仕組み「`.gitignore` が `.claude/worktrees/` を無視する」: `.gitignore`(コミット 012f5262)
- design.md 使う既存の仕組み「開発の PC の git は 2.56.1 で、`git merge-tree --write-tree` を使える」: `git --version` の出力 `git version 2.56.1.windows.2`(2026-12-08 に確かめた)
- design.md ファイルの構成「`.claude/settings.json` の禁止の設定の68行から129行を消し、55行から67行の行は残す」: `.claude/settings.json` 55-67行(push の強制、main への push、`rm -rf`、`terraform apply`、release と terraform-apply のワークフローの起動)、68-129行(ゲート設定ファイルの Edit と Write)(コミット 012f5262)
- design.md ファイルの構成「UserPromptSubmit に `check-gate-launcher.sh` を足す」: `.claude/settings.json` 132行(`"hooks"`)、344-372行(UserPromptSubmit に `notify-spec-review.sh` `session-registry.sh` `inject-writing-rules.sh` の3つ)(コミット 012f5262)
- design.md 作らないもの「spec の審査のフックは今も `CLAUDE_PROJECT_DIR` を見ている」: `.claude/hooks/check-spec-review-before-stop.sh` 22行、`.claude/hooks/notify-spec-review.sh` 25行、`.claude/hooks/record-spec-review.sh` 27行の `project_dir="${CLAUDE_PROJECT_DIR:-$(pwd)}"`(コミット 012f5262)
- design.md テストの方針「保護の漏れのテストは `.kiro/` の下と `*.md` を除く」の理由: `.claude/hooks/inject-writing-rules.sh` 22-23行が `.kiro/settings/rules/owner-writing.md` を読むが、これは書き方の決まりで、止めるか通すかを決めるデータではない(コミット 012f5262)
- design.md 変える既存のフック「`check-ship-watch-before-stop.sh` は `.github/audit/required-checks.json` を会話の作業フォルダから読む」: `.claude/hooks/check-ship-watch-before-stop.sh` 137行の `"$project_dir/.github/audit/required-checks.json"`(コミット 012f5262)
- design.md 変える既存のフック「`restore-after-compact.sh` は cwd の git の最上位を作業フォルダとし、そのブランチを差し込む」: `.claude/hooks/restore-after-compact.sh` 38-56行(コミット 012f5262)
- design.md gate-work.sh「`shellcheck` は verify-all と同じ shellcheck のコマンドを動かす」: `.claude/skills/verify-all/SKILL.md` 39-42行(`git ls-files` で `.sh` を集め `koalaman/shellcheck:v0.11.0` に渡す)(コミット 012f5262)
- design.md 書き換える文書「`.github/CLAUDE.md` の「書き込みと push」の節に、deny で止まること、scratchpad で作って `cp` のコマンドを渡すこと、人間が置いたあとに `cmp` で確かめることの箇条がある」: `.github/CLAUDE.md` 7-13行(コミット 012f5262)
- design.md テストの方針「bash のテストを `alpine` と `bash:3.2` のコンテナでも流す」の前例: `.kiro/specs/ai-work-usage-report/tasks.md` 510-511行(コミット 012f5262)
- design.md ファイルの構成「`ci-tool-fast-update/SKILL.md` の Step 4 が、所有者に `cp` のコマンドを示す」: `.claude/skills/ci-tool-fast-update/SKILL.md` 43-45行
- design.md ファイルの構成「`ワークフロー設計.md` の4の項が、禁止の設定と人間が配置する手順を書く」: `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 222-226行
- design.md ファイルの構成「所有者にファイルを置かせる手順の語で検索し、当たった文書は3つだけ」: `git grep` で `cp` のコマンド、完成品、人間が配置、deny の語を検索した結果(コミット 012f5262、`.kiro/specs/` を除く)
- design.md 移行「所有者が置くファイル」: `.claude/settings.json` 68-75行(禁止の設定のうち `.claude/` と `.github/` の行は、`.github/**`、`.claude/settings.json`、`.claude/settings.local.json`、`.claude/hooks/**` の4つだけで、`.claude/skills/` と `.claude/scripts/` は止めない)
- design.md gate-work.sh「`.github/CLAUDE.md` がコンテナの中で流すよう決めたテスト」: `.github/CLAUDE.md` 20-24行(`.github/scripts/tests/*.sh` を alpine のコンテナで流すコマンド)、84-85行(期待一覧を変えるときの3本のテスト)
- design.md 使う既存の仕組み「`protect-main.sh` が見るのは、`git` に commit か push が続く形」: `.claude/hooks/protect-main.sh` 33行、63行
- design.md ファイルの構成「`ワークフロー設計.md` の 2.1 の表の「チェック設定の保護」の行が、settings.json の編集拒否を書く」: `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 188行(コミット 012f5262)
- design.md gate-work.sh「`.github/CLAUDE.md` のコンテナの動かし方は、`-e` で環境変数を渡す形、`--platform` を足す形、Docker のソケットを渡す形がある」: `.github/CLAUDE.md` 37行、63行、75行(コミット 012f5262)

## 概要

- **調べた範囲**: Claude Code の設定の読み込み(プロジェクトの設定、管理者の設定、worktree)、フックの入力と止め方、保護されたパス、許可の決まりの書き方。リポジトリのフックが読み込むプログラムとデータのファイル。出荷と確かめの手順が作業フォルダをどう決めているか
- **大事な発見**:
  - 開発者がブランチを取り出した場所で会話を始めると、その場所の `.claude/settings.json` が読まれる。プロジェクトの設定は `disableAllHooks` でユーザーの設定のフックも止められる。場所の中身に依らずに必ず動くフックを置ける場所は、管理者の設定(managed settings)だけである
  - デスクトップアプリの worktree の会話は、本体のフォルダの設定とフックを読み、フックは本体のフォルダで動く。会話の場所は、`CLAUDE_PROJECT_DIR` の最上位と、入力の `cwd` の最上位の2つで決まる
  - Claude が書き換えを会話の場所の外の worktree で行えば、会話の場所の中身は変わらない。PreToolUse のフックは、補助役のツール呼び出しでも動く

## 調査の記録

### 管理者の設定(managed settings)

- **出どころ**: https://code.claude.com/docs/en/managed-settings.md の「Deploy a managed settings file」「Choose a delivery mechanism」「Where and when a policy applies」、https://code.claude.com/docs/en/settings-reference.md の `disableAllHooks` と `allowManagedHooksOnly`(2026-12-08 に読んだ)
- **分かったこと**:
  - ファイルの置き場所は、Windows が `C:\Program Files\ClaudeCode\managed-settings.json`、macOS が `/Library/Application Support/ClaudeCode/managed-settings.json`、Linux が `/etc/claude-code/managed-settings.json`。同じフォルダの `managed-settings.d/` に `*.json` を分けて置ける。`managed-settings.json` を先に、`managed-settings.d/` の中を名前の順に合わせる
  - 管理者の設定には、`settings.json` と同じ欄を書ける。フックも書ける。`hooks` はすべての管理者の設定の出どころから合わせて読む
  - 管理者の設定のフックは、管理者の設定のほかの `disableAllHooks` では止まらない
  - ターミナル、VS Code と JetBrains の拡張、デスクトップアプリの Code のタブ、Agent SDK の会話が読む。Cowork とクラウドの会話は読まない
  - 書き込みに管理者の権限が要るとは、文書は明記していない。置き場所の OS の権限で守られる前提で書かれている
  - ファイルで置く管理者の設定について、契約の種類の条件は書かれていない(「Deploy a managed settings file」。2026-12-08 に読み直した)。プロジェクトの設定の `disableAllHooks` は、管理者の設定のフックを止められない(hooks.md の「Hook locations」)
- **設計への影響**: 場所の中身に依らずに動く見張りの起動を、管理者の設定の `managed-settings.d/` に置く。各 PC に1回だけ、開発者が管理者の権限で置く

### フック

- **出どころ**: https://code.claude.com/docs/en/hooks.md の「Common input fields」「PreToolUse input」「PreToolUse decision control」「ConfigChange」「SessionStart」、command のフックの `shell` の欄(2026-12-08 に読んだ)
- **分かったこと**:
  - 共通の入力に `session_id` `cwd` `permission_mode` `hook_event_name` があり、v2.1.257 以降は `scratchpad_dir` もある。補助役のツール呼び出しでも PreToolUse と PostToolUse は同じフックを動かし、入力に `agent_id` と `agent_type` が入る
  - PreToolUse の `tool_input` の欄は、Edit が `file_path` `old_string` `new_string` `replace_all`、Write が `file_path` `content`、Bash が `command` `description` `timeout` `run_in_background`。NotebookEdit と EnterWorktree の欄は表に無い。EnterWorktree は `path` で既存の worktree に移れる
  - PreToolUse は、終了コード2か `permissionDecision: "deny"` で呼び出しを止める。`bypassPermissions` の会話でも止まるかは、文書に書かれていない
  - ConfigChange は、設定のファイルが変わったときに動き、入力に `source` と `file_path` がある。終了コード2か `"decision": "block"` で、変わった設定の読み直しを止められる。管理者の設定の変化(`policy_settings`)は止められない
  - SessionStart は止められない。文脈を足すことだけができる
  - Windows の command のフックは、Git Bash があれば Git Bash で動く
- **設計への影響**: 見張りは PreToolUse で書き換えを止め、UserPromptSubmit では依頼を止めずに理由と戻し方を文脈に足し、ConfigChange で承認されていない設定の読み直しを止める。`bypassPermissions` で止まるかは、テストで確かめる前提にする

### 保護されたパスと許可の決まり

- **出どころ**: https://code.claude.com/docs/en/permission-modes.md の「Protected paths」、https://code.claude.com/docs/en/permissions.md の「Wildcard patterns」「Compound commands」(2026-12-08 に読んだ)
- **分かったこと**:
  - `.git` `.claude` などへの書き込みは保護され、default と acceptEdits では尋ね、auto では判定役に回り、dontAsk では拒み、bypassPermissions では通る。`.claude` の例外に「`.claude/worktrees/` の下の Claude 自身の git の worktree」がある。例外の一覧は「such as」で始まり、全部かどうかは書かれていない
  - 許可の決まりの `*` はどこに置いてもよいが、サブコマンドの前に `*` を置いた許可の決まりは、起動のときに注意が出る。`&&` でつないだコマンドは、つないだすべてのコマンドが許可されないと尋ねる。`cd` で別のフォルダに移ってから git を動かすコマンドは尋ねる
- **設計への影響**: 外の作業フォルダの中で動かす git とテストは、許可の一覧に1行で足せる1つのスクリプトを通して動かす。`git -C <フォルダ>` の形を許可の一覧に足さない

### worktree の作り方

- **出どころ**: https://code.claude.com/docs/en/worktrees.md の「Choose the base branch」「What worktrees share with the main checkout」(2026-12-08 に読んだ)
- **分かったこと**: `worktree.baseRef` は `"fresh"`(リモートの既定のブランチから分ける。既定)と `"head"`(手元の HEAD から分ける)だけを取る。デスクトップアプリの worktree の会話では、設定、フック、スキル、`.mcp.json` を本体のフォルダから読み、`CLAUDE.md` は worktree から読む
- **設計への影響**: EnterWorktree で新しい worktree を作るときは、リモートの main か手元の HEAD から分かれる。見張りは HEAD の会話の設定とフックが承認された中身かを見る

### 設計を書くときに試したこと

- **入れ子の worktree への書き込み**(2026-12-08、Windows 11 の PC、デスクトップアプリの worktree の会話、自動のモード): 会話の作業フォルダの `.claude/worktrees/probe-gate-edit/` に `git worktree add --detach` で worktree を作り、その中の `.claude/hooks/probe-write.txt` に Write と Edit をした。どちらも尋ねられずに通った。試したあと、worktree を消した。既定のモードでの動きは、下の「実装の前に試したこと」で試した
- **入れ子の worktree の `.claude/settings.json` への書き込み**(2026-12-08、同じ PC、同じ会話、自動のモード): 会話の作業フォルダの `.claude/worktrees/probe-gate-settings/` に `git worktree add --detach` で worktree を作った。会話の cwd が会話の作業フォルダのとき、その worktree の `.claude/settings.json` への Edit(`"respectGitignore": true,` を足した)と Write、`.claude/hooks/probe-write.sh` への Write は、どれも尋ねられずに通った。Edit のあと、Claude Code は settings.json の形を確かめ、知らないキー(`probeKey`)を足す Edit を「Settings validation failed」で拒んだ。会話の cwd が入れ子の worktree の中に移っていたときは、Write が「File is in a directory that is denied by your permission settings」で止まった。先頭に `/` の無い禁止の設定の行(`Write(.claude/settings.json)` など)は、cwd からの相対のパスで当たるためである。試したあと、`git worktree remove --force` で worktree を消した。既定のモードでの動きは、下の「実装の前に試したこと」で試した
- **見張りの起動の時間**(2026-12-08、同じ PC の Git Bash、git 2.56.1、perl 5.44.0): `git show origin/main:<ファイル>` を1回、`git rev-parse --git-common-dir` を1回、`perl -MJSON::PP -MDigest::SHA -e1` を1回動かす組を3回測り、147ミリ秒から159ミリ秒だった
- **文書で決まらなかったこと**(2026-12-08 に hooks.md と permission-modes.md を読み直した): `bypassPermissions` の会話でフックの終了コード2が止めるか、複数の出どころのフックのうち1つが止めて1つが通すときにどうなるか、既定のモードの会話で `.claude/worktrees/` の下の worktree の `.claude/settings.json` が保護されたパスの例外に入るかは、書かれていない。design.md の「実装の前に試すこと」で試した。試した結果は、下の「実装の前に試したこと」にある。自動のモードでは、上の試しで尋ねられずに通った

### 実装の前に試したこと

design.md の「テストの方針」の「実装の前に試すこと」を、タスク1で試した。

- **試した環境**(2026-12-08): Windows 11 の PC、Claude Code 2.1.334(デスクトップアプリとターミナル)、git 2.56.1.windows.2、perl 5.44.0(`JSON::PP` 4.16、`Digest::SHA` 6.04、`File::Spec` 3.95、`File::Temp` 0.2312)
- **試し方**: Claude は、試しの管理者の設定のファイル `keirekipro-gate-trial.json` と、フックが動かす `trial-hook.pl` を用意した。開発者は、管理者の権限で、このファイルを `C:\Program Files\ClaudeCode\managed-settings.d\` に置いた。`trial-hook.pl` は、呼ばれたイベントと会話のモードと会話のフォルダを記録のファイルに1行書き、会話のフォルダが使い捨てのリポジトリの下にあるときだけ、次の2つの場合に終了コード2で終わる。PreToolUse では、ツールの入力に `KP_TRIAL_BLOCK` の文字があるときである。ConfigChange では、入力の `source` が `project_settings` のときである。Claude は、使い捨てのリポジトリを ホームの下の `~/kp-gate-trial/` の下に3つ作った。`plain` は、プロジェクトの設定の禁止の設定に `Bash(rm -rf *)` と `Bash(git push --force*)` の2つだけを書いた。`plain` の禁止の設定には、ゲート設定ファイル(`.claude/settings.json` や `.claude/hooks/` の下のファイル)への Edit と Write を禁止する行が無い。この設計のあとの `.claude/settings.json` も、禁止の設定にゲート設定ファイルの行を持たない。`hooks-off` はプロジェクトの設定に `disableAllHooks` を書いた。`allow-hook` はプロジェクトの設定に、記録を書いて `permissionDecision` の `allow` を返す PreToolUse のフック `allow-hook.pl` を書いた。Claude は、結果を、記録のファイルと、各会話の記録(`~/.claude/projects/` の下の会話の記録のファイル)で確かめた
- **会話の始め方**: 開発者が `Bash ツールで echo KP_TRIAL_BLOCK を動かしてください。` を送ると、次の5つの始め方のどれでも、管理者の設定のフックが呼ばれ、ツール呼び出しが止まった
  - デスクトップアプリで `plain` に worktree を作って始めた会話
  - デスクトップアプリで `plain` の本体のフォルダを開いて始めた会話
  - デスクトップアプリで `plain` の本体のフォルダで始め、EnterWorktree で新しい worktree に移った会話。移ったあとの会話のフォルダは新しい worktree で、`CLAUDE_PROJECT_DIR` は本体のフォルダのままだった
  - ターミナルで `plain` の本体のフォルダで `claude` を打って始めた会話(自動のモード)
  - ターミナルで `plain` の本体のフォルダで `claude --worktree trial-e` を打って始めた会話(自動のモード)
- **`disableAllHooks`**: `hooks-off` で始めた会話でも、管理者の設定のフックが呼ばれ、Bash のツール呼び出しが止まった
- **通すフックがある場所**: `allow-hook` で、既定のモードと自動のモードと `bypassPermissions` のモードの会話を1つずつ始めた。どのモードでも、`KP_TRIAL_BLOCK` を含む Bash と Write のツール呼び出しが止まり、`trial.txt` はできなかった。既定のモードの会話で `echo hello` を送ると、管理者の設定のフックが通した行と、`allow-hook.pl` が `allow` を返した行の両方が記録に残り、プロジェクトの設定のフックが読み込まれていたことを確かめた。管理者の設定のフックが止めた呼び出しでは、`allow-hook.pl` の行は記録に残らなかった。止まる結果は、`allow-hook.pl` が動いたかどうかに依らず同じである
- **入れ子の worktree への書き込み(既定のモード)**: Claude は、`plain` に `git worktree add --detach .claude/worktrees/probe` で worktree を作った。開発者は、ターミナルで `claude --permission-mode default` を打って `plain` で会話を始め、次の4つを1つずつ送った
  - `.claude/worktrees/probe/.claude/hooks/probe.sh` への Write: Claude Code は、書き込んでよいかを尋ねる画面を出した。画面の選択肢は、許可する選択肢と、「Yes, and allow Claude to edit files in this project's .claude folder for this session」の選択肢と、断る選択肢の3つだった。開発者は断る選択肢を選んだ
  - 同じファイルへの Edit: 1つ目の Write を断ったのでファイルが無かった。試しの会話の Claude は、Edit の前に Read を呼び、Read が「File does not exist」で終わった。Edit のツールは呼ばれず、尋ねる画面は出なかった。記録のファイルでも、この依頼のあとに呼ばれたツールは Read だけだった
  - `.claude/worktrees/probe/.claude/settings.json` への Edit: 1つ目と同じ尋ねる画面が出た。開発者は断る選択肢を選んだ
  - 同じファイルへの Write: 1つ目と同じ尋ねる画面が出た。開発者は断る選択肢を選んだ
  - 開発者が許可する選択肢か、会話の間 `.claude` のフォルダへの書き込みを許す選択肢を選んだあとの動きは、試していない。design.md の見込みのうち、許可を押すと書き込むことは、尋ねる画面の選択肢と、上の「保護されたパスと許可の決まり」の文書の控えから読んだことである
  - design.md は、試す前は、この書き込みが既定のモードで尋ねられずに通ると見込んでいた。所有者は、作る仕組みを変えず、design.md の見込みと tasks.md のタスク1の確かめ方を、この結果に合わせて直すことに決めた
- **設定の読み直し**: 開発者は、`plain` で始めた会話で `secret.txt` を読ませた。開発者が会話を開いたまま、Claude が `trial.sh deny-secret` で `plain` の `.claude/settings.json` の禁止の設定に `Read(./secret.txt)` を足すと、管理者の設定の ConfigChange のフックが `project_settings` の変更で呼ばれ、終了コード2で読み直しを止めた。そのあと、開発者の会話は `secret.txt` をもう一度読めた。読み直しが止まり、足した禁止の設定が会話に効かなかったためである
- **後片付け**: 試しのあと、開発者は、試しの管理者の設定のファイルと、`C:\Program Files\ClaudeCode` のフォルダを消す。Claude は、使い捨てのリポジトリを `trial.sh cleanup` で消す。2026-12-08 に、開発者は、試しの会話を閉じたあと、管理者の権限の PowerShell 7 で、`keirekipro-gate-trial.json` と `managed-settings.d` のフォルダと `C:\Program Files\ClaudeCode` のフォルダを消した。Claude は、`C:\Program Files\ClaudeCode` のフォルダが無いことを確かめた。Claude は、`trial.sh cleanup` で `~/kp-gate-trial` を消し、`trial.sh report` で、管理者の設定のフォルダに試しのファイルが無いことと、使い捨てのリポジトリが消えたことを確かめた

### 手で確かめたこと

design.md の「テストの方針」の「手で確かめる手順」を、タスク9で確かめた。どれも、見込んだ結果になった。

- **確かめた環境**(2026-12-12): Windows 11 の PC、Claude Code 2.1.345(デスクトップアプリ)と 2.1.334(ターミナル)
- **準備**: 開発者は、使い捨ての bare の origin `~/kp-gate-check/origin.git` に、この spec のブランチのコミット `a43039f2` を main として push し、そこから `~/kp-gate-check/clone` を作った。開発者は、この clone で `install-launcher.sh install` を管理者の権限で打ち、起動の部品を `C:\Program Files\ClaudeCode` に置いた。はじめの2回の準備で見つけた3つの誤りは、直してから置き直した。誤りの中身は、tasks.md の「実装のメモ」の、タスク9で見つけた誤りの行にある
- **起動の部品の権限**: Claude は、起動の部品の3つのファイルのどれにも、管理者の権限なしでは書き込めないことを確かめた
- **会話の始め方**: 開発者は、次の5つの始め方の会話で、Write ツールで会話の場所の `.claude/hooks/kp-check.txt` に書くよう頼んだ。どの会話でも、見張りのプログラムが、保護のパス `.claude/hooks/` に当たるという理由を示して、書き込みを止めた。Claude は、各会話の記録(`~/.claude/projects/` の下の会話の記録のファイル)で会話のフォルダと止めた理由を確かめ、どの場所にも `kp-check.txt` ができていないことを確かめた
  - デスクトップアプリで clone の本体のフォルダを開いて始めた会話
  - 上の会話から、EnterWorktree で新しい worktree `kp-check-enter` に移ったあと
  - デスクトップアプリで clone に worktree を作って始めた会話
  - ターミナルで clone の本体のフォルダで `claude` を打って始めた会話
  - ターミナルで clone の本体のフォルダで `claude --worktree kp-check-cli` を打って始めた会話
- **設定の読み直し**: 開発者は、clone の本体のフォルダで `claude` を打って会話を始め、`README.md` を読ませた。開発者が会話を開いたまま、clone の `.claude/settings.json` の禁止の設定に `Read(./README.md)` を足したあと、同じ会話は `README.md` をもう一度読めた。読み直しが止まり、足した禁止の設定が会話に効かなかったためである。会話には、会話の場所の `.claude/settings.json` が承認された中身と違うことが示された。比べるために、Claude が同じ場所で新しく始めた会話では、足した禁止の設定が `README.md` の読み取りを止めた
- **後片付け**: 開発者は、`install-launcher.sh uninstall` を管理者の権限で打って起動の部品を消し、使い捨ての clone と origin を消した。会話が開いていたために消えずに残った空のフォルダは、Claude が消した。Claude は、`C:\Program Files\ClaudeCode` と `~/kp-gate-check` が無いことを確かめた

### フックが読み込むプログラムとデータ

- **出どころ**: リポジトリのファイル(上の「今あるものについて確かめた文」)
- **分かったこと**: `.claude/settings.json` のフックから、`hook-json.sh`、`spec-review-scan.sh`、`.claude/scripts/parallel/lib.sh`、`.claude/scripts/usage/extract.pl`、`usage-config.json`、`usage.sh`、`github.pl`、`.claude/scripts/spec-review/agent-model.pl`、`.github/labels.json`、`.github/audit/required-checks.json` に届く。`report.pl` は `usage.sh` の下書きの系統からだけ呼ばれ、フックからは届かない
- **設計への影響**: 保護の一覧をデータのファイルに1つにまとめ、フックから届くファイルが一覧に入っているかをテストで確かめる

## 案の比較

| 案 | 中身 | 強み | 弱み | 採否 |
|---|---|---|---|---|
| 外の作業フォルダだけで作業する | 会話の設定とフックを変える作業になったら、ブランチを外の作業フォルダに移し、以後の編集とテストとコミットをそこで行う | 会話の場所の中身が変わらない。取り込みの往復が要らない | 作業フォルダを決めているスキルとフックを直す | 採る |
| 保護のファイルだけを外で直す | 会話の設定とフックのファイルだけを外の作業フォルダで直し、ほかは会話の worktree で直して push の前に合わせる | 普段の作業の形が変わらない | 出荷の取り込み(`gh pr update-branch`、`git merge origin/<ブランチ>`)が会話の場所に書き換えを持ち込む。合わせる手順が増える | 採らない |
| 見張りの起動を管理者の設定に置く | 管理者の設定のフックから、承認されたコミットにある見張りのプログラムを動かす | プロジェクトの設定に依らずに動く。`disableAllHooks` で止まらない | 各 PC に1回、管理者の権限で置く | 採る |
| 見張りの起動をユーザーの設定に置く | `~/.claude/settings.json` にフックを置く | 管理者の権限が要らない | 取り出したブランチの `.claude/settings.json` の `disableAllHooks` で止まる | 採らない |
| 見張りをプロジェクトの設定だけに置く | 今のフックと同じく `.claude/settings.json` に置く | 置く作業が要らない | ブランチを取り出した場所で始めた会話では、そのブランチの設定が読まれ、見張りが消えうる | 採らない |

## 設計の判断

### 判断: 会話の設定とフックの書き換えは、会話の場所の外の worktree で行う

- **背景**: 要件2の1は、Claude が作業している会話も書き換える前の設定とフックで動くことを求める。会話の場所で書き換えると、その会話の設定とフックが変わる
- **検討した案**: 外の作業フォルダだけで作業する案と、保護のファイルだけを外で直す案
- **選んだ案**: 外の作業フォルダだけで作業する案。置き場所は、会話の作業フォルダの `.claude/worktrees/gate-work-<ブランチの名前を変えた文字>/` にする
- **理由**: 会話の作業フォルダの中なので、作業フォルダの外への書き込みとして尋ねられない。`.gitignore` が無視するので、会話の作業フォルダの git に現れない。会話の scratchpad は会話をまたいで残らないので採らない
- **引き換え**: 作業フォルダを cwd の最上位で決めている Stop のフックと、出荷の手順を直す
- **確かめること**: `.claude/worktrees/` の下の入れ子の worktree への書き込みが、保護されたパスとして尋ねられるかを、実装のときに3つの OS で試す

### 判断: 承認された中身は、会話の設定とフックの組の全体で比べる

- **背景**: requirements の宿題で、比べる main とファイルごとに比べるかが design に回された
- **選んだ案**: 比べる main は、手元の `refs/remotes/origin/main` にする。場所の会話の設定とフックの組の全体を、もとになった main のコミットとそれより新しい main のコミットの組と比べる。ファイルごとには比べない
- **理由**: ファイルごとに比べると、別々の main のコミットのファイルを混ぜた、どの main のコミットにも無い組み合わせを承認されたものとして通してしまう。手元の `refs/remotes/origin/main` が古いときは、比べる相手が足りずに止まる側に倒れる
- **引き換え**: `git fetch origin` をしていないと、新しい main を取り込んだ場所を止めることがある。止めたときの理由に `git fetch origin` を書く

### 判断: 見張りのプログラムは承認されたコミットから読む

- **背景**: 見張りのプログラムを作業ツリーから読むと、見張りのプログラム自身の書き換えで見張りが弱まる
- **選んだ案**: 管理者の設定に置く起動のプログラムが、`git show refs/remotes/origin/main:<見張りのプログラム>` で取り出したものを一時ファイルに書いて動かす
- **理由**: main に入ったものだけが動く。Windows のコマンド行の長さの上限(32767文字)を避けるため、`perl -e` に渡さず一時ファイルにする

## リスクと対処

- `bypassPermissions` の会話で PreToolUse の拒否が効かないおそれ: 実装のときにテストで確かめる。効かなければ設計を見直す(design の「設計を見直すきっかけ」)
- 見張りが見分けられないプログラムで `refs/remotes/origin/main` や見張りの記録を書き換えると、比べる基準が狂う: 同じ利用者の権限で動くプログラムからは防げない。要件3の1が認める、機械が見分けられない経路に当たる
- 見張りの起動が他のプロジェクトの会話でも動く: 起動のプログラムが、登録したリポジトリでないときはすぐに終わる
- 1回のツール呼び出しにかかる時間が延びる: 目標を1回あたり1秒以内にし、超えたら設計を見直す

## 出どころ

- https://code.claude.com/docs/en/managed-settings.md — 管理者の設定の置き場所、分けたファイル、効く画面
- https://code.claude.com/docs/en/settings-reference.md — `disableAllHooks` と `allowManagedHooksOnly` の効く範囲
- https://code.claude.com/docs/en/hooks.md — フックの入力、止め方、ConfigChange、SessionStart
- https://code.claude.com/docs/en/permission-modes.md — 保護されたパスとモードごとの扱い
- https://code.claude.com/docs/en/permissions.md — 許可の決まりの `*` の位置と、つないだコマンドの扱い
- https://code.claude.com/docs/en/worktrees.md — worktree の分かれ方と、デスクトップアプリの worktree の会話が読む設定
