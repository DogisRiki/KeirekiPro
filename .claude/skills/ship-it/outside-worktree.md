# gate-work 用の worktree で作業しているときの手順

gate-work 用の worktree とは、Claude Code の設定とフックを変えるために、gate-work のスキルの `gate-work.sh open` が作った worktree を指す。
gate-work 用の worktree で作業しているときは、セッションの worktree はブランチを取り出していない状態(detached HEAD)で、PR に入れる変更は gate-work 用の worktree にある。
セッションの worktree で `/ship-it` の Steps のコマンドをそのまま実行すると、PR に入れる変更が検査にもコミットにも入らない。
そのため、Claude は、Steps の順番と判断の決まりを変えずに、コマンドだけを次の形に替える。

この文書の「手順1」から「手順8」、「Steps」、「Report」は、`.claude/skills/ship-it/SKILL.md` の番号と節を指す。

この文書の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、セッションの worktree の最上位で、単独のコマンドとして呼ぶ。
この文書の `<ブランチ>` は、`gate-work.sh git rev-parse --abbrev-ref HEAD` が出すブランチの名前である。Claude は、セッションの worktree で `git branch --show-current` を実行しない。ブランチの名前が出ないためである。

1. **verify と push の前の3つのスクリプト**(Steps の手順1): Claude は、`/verify-all` を、`/verify-all` の「gate-work 用の worktree があるときの動かし方」のとおりに動かす。続けて、Claude は、3つのスクリプトを次の形で動かす。

   - `gate-work.sh run .claude/scripts/ship/pre-push-ci-checks.sh`
   - `gate-work.sh run .claude/scripts/ship/pre-push-dependency-review.sh`
   - `gate-work.sh run .claude/scripts/ship/pre-push-dependency-cooldown.sh`

   消したものの名前の残りは、`git grep` の代わりに、Grep のツールに gate-work 用の worktree の絶対のパスを渡して探す。`gate-work.sh git` は `grep` を受け付けないためである。
2. **コミットとレビュー**(Steps の手順1の「PR を作る前のレビュー」と手順3): Claude は、verify と3つのスクリプトが通ったあと、レビューより先にコミットする。`/code-review` はセッションの worktree で動くので、gate-work 用の worktree のコミットしていない変更を見られないためである。
   1. Claude は、コミットメッセージを scratchpad のファイルに Write で書き、`gate-work.sh git add <ファイル>...` と `gate-work.sh commit -F <メッセージのファイル>` を順に呼ぶ
   2. Claude は、`git fetch origin main` を単独のコマンドとして実行し、Skill のツールで `code-review` を、引数 `low origin/main...<ブランチ>` で呼ぶ。すべての変更がコミットに入っているので、`plus uncommitted changes` を付けない
   3. 指摘を直したときは、Claude は、修正を gate-work 用の worktree のファイルに当て、verify と3つのスクリプトを実行し直し、修正をコミットする
   4. 「項目ごとのレビュー」の節を行う。`acceptance.diff` は `gate-work.sh git diff origin/main...HEAD` の出力から作り、プロンプトの `WORKDIR` には gate-work 用の worktree の絶対のパスを書く
   5. 「コメントのレビュー」の節を行う。一覧は `gate-work.sh run .claude/scripts/ship/list-comments.sh <引数>` で作る。「消す」と判定されたコメントの修正は、3と同じ形で、gate-work 用の worktree のファイルに当ててコミットする
3. **push と PR の作成**(Steps の手順4と手順5): Claude は、`gate-work.sh push` で push する。
   続けて、Claude は、セッションの worktree から、`gh pr create` に `--head <ブランチ>` を付けて PR を作る。PR の番号は、`gh pr view <ブランチ> --json number -q .number` で得る。`--head` とブランチの名前を省くと、`gh` がどのブランチの PR かを決められないためである。
   PR を作ったあとのコミットでは、Claude は、コミット、`gate-work.sh push` の順に進める。
4. **ローカルでの main のマージ**(Steps の手順7の5と、ローカルでの push が拒まれたとき): Claude は、`gate-work.sh git fetch origin` と `gate-work.sh git merge origin/main` を順に呼ぶ。ローカルでの push が拒まれたときは、`origin/main` の代わりに `origin/<ブランチ>` を渡す。衝突が出たら、Claude は、次の順に進める。
   1. Claude は、gate-work 用の worktree のファイルを、絶対のパスに Edit で直し、1と同じ形で `/verify-all` を通す
   2. Claude は、`gate-work.sh git rev-parse --git-path MERGE_MSG` でマージのメッセージのファイルのパスを得る
   3. Claude は、`gate-work.sh git add <解消したファイル>...` と `gate-work.sh commit -F <得たパス>` を順に呼ぶ
5. **検査と承認を待つスクリプト**(Steps の手順7): Claude は、次の2つを、Steps と同じく Bash の `run_in_background` で動かす。
   - `gate-work.sh run .claude/scripts/ship/wait-checks.sh <PR番号>`
   - `gate-work.sh run .claude/scripts/ship/wait-approval.sh <PR番号>`

   所有者が確かめる画面を用意するとき(Steps の手順8)の `ui.sh` も、`gate-work.sh run .claude/scripts/parallel/ui.sh <引数>` で動かす。セッションの worktree で動かすと、変更の入っていない画面が開くためである。
6. **後片付け**: Claude は、PR が main に入ったことを確かめたあとに、`gate-work.sh close` を呼ぶ。PR が main に入る前に確認を終えるときは、`gate-work.sh close` を呼ばない。失敗した検査を直す作業が、gate-work 用の worktree に残っているためである。
