# ほかのセッションかIssueの作りかけが見つかったとき

`/start` の Step 1.5 で、`check-start` の JSON の `folder_conflict` `leftovers` `branch_only` のどれか1つでも空でないときに、AIが読んで行う。
この文書の「Step」の番号は、`.claude/skills/start/SKILL.md` の番号を指す。

## 所有者に提示する質問と、呼ぶサブコマンド

AIは、JSON の項目ごとに、次の表で所有者に提示する質問と、回答に応じて呼ぶサブコマンドを決定する。表の `session.sh` は `bash .claude/scripts/parallel/session.sh` を指し、どのサブコマンドにも Step 1.5 の1で取得したIDを `--session <ID>` で付ける(`end` は除く)

| JSON の項目 | AIが所有者に提示する質問 | 回答に応じて呼ぶサブコマンド |
|---|---|---|
| `folder_conflict` が空でない | アーカイブされていないセッションがあるときだけ、作業を終了したか | 「終了した」なら `session.sh end <ID>`(`<ID>` は要素の `session_id`) |
| `leftovers` の要素で `kinds` が `started` だけ | 作業を終了したか | 「終了した」なら `session.sh end <ID>`(`<ID>` は要素の `active_session` の `session_id`) |
| `leftovers` の要素で `is_self` が真 | 中断した箇所から再開するか | 「再開する」なら `session.sh takeover <N> --from <現在の worktree>`(要素の `folder` と同じ) |
| `leftovers` の要素で `is_self` が偽、`active_session` が `null` でない | 作業を終了したか | 「終了した」なら `session.sh takeover <N> --from <folder>` |
| `leftovers` の要素で `is_self` が偽、`active_session` が `null` | 中断した箇所から再開するか | 「再開する」なら `session.sh takeover <N> --from <folder>` |
| `branch_only` が空でない | ブランチ <branch> の中断した箇所から再開するか | 「再開する」なら `session.sh takeover <N> --branch <branch>` |
| `capacity.active` の数が `capacity.limit` 以上 | 質問しない | なし |

- AIは、表の上の行から順に扱う。`folder_conflict` を、Issueの作りかけ(`leftovers` と `branch_only`)より先に扱う
- 質問を提示したら、AIは停止して所有者の回答を待つ。質問には、相手のセッションか作りかけを特定できることを添える。`folder_conflict` では、下の「同じ worktree の別のセッション」の箇条のとおりにする。`leftovers` の要素で `kinds` が `started` だけのものでは、worktree の場所(`folder`)と、そのセッションを開始した時刻と最後に操作された時刻(`active_session` の `started_at` と `last_seen` を読める日時にしたもの)と、そのセッションがまだブランチを作っていないことを添える。そのほかの `leftovers` の要素では、作りかけが残っている worktree の場所(`folder`)、作りかけの種類(`kinds`)、ブランチ(`branch`)、その worktree で作業中のセッションがあるかどうか(`active_session`)を添える。`branch_only` では、残っているブランチの名前(`branch`)を添える
- 同じ worktree の別のセッション: `folder_conflict` が空でないときは、AIは、質問する前に、デスクトップアプリのセッションの一覧を、アーカイブ済みのセッションも含めて読む(使うツールは、`.kiro/settings/rules/ai-tools.md` の「セッションの一覧を読む」の行に書いてある)。一覧のセッションのうち、worktree(`cwd`)が現在の worktree と同じものが、同じ worktree の別のセッションである。記録の `session_id` はアプリのセッションのIDとは別の番号なので、AIは、セッションを worktree で判別する
  - 同じ worktree の別のセッションがすべてアーカイブ済み(`isArchived` が真)のときは、AIは所有者に確認せずに、`folder_conflict` の要素ごとに `session.sh end <ID>` を呼んで記録を削除する。所有者がアーカイブしたセッションは、作業を終了しているためである
  - アーカイブされていないセッションが1つ以上あるときは、AIは、そのセッションごとに、タイトルとリンク(`[<タイトル>](#<セッションのID>)`)を示して「作業を終了したか」を質問する。AIは、質問に、セッションのIDと時刻を書かない。所有者は、セッションのIDを見ても、どのセッションのことかを判断できないためである。質問には、同じ worktree で別のセッションが作業中であることと、そのセッションの作業を終了していないなら worktree を選んでセッションを開き直すよう依頼する文を添える。所有者が、質問したセッションをすべて「終了した」と回答したら、AIは `folder_conflict` の要素ごとに `session.sh end <ID>` を呼ぶ
  - 一覧を読めないとき(一覧を読むツールが無いとき、呼び出しが失敗したとき)と、同じ worktree の別のセッションが一覧に1つも無いとき(ターミナルから実行したセッションや、削除したセッションの記録が残ったとき)は、AIは、要素ごとに、worktree の場所と、`started_at`(開始した時刻)と `last_seen`(最後に操作された時刻)を日本時間に変換したものを示して「作業を終了したか」を質問する。記録の時刻は世界標準時の UNIX 秒なので、AIは `date -u -d @$((<秒> + 32400)) '+%Y-%m-%d %H:%M'` で9時間を加えて変換する。Git Bash では `TZ=Asia/Tokyo` を付けても世界標準時のまま表示されるためである。セッションが一覧に無いときも記録を削除する前に質問するのは、ターミナルから実行しているセッションが、まだ作業中の可能性があるためである
- `kinds` に `started` のほかの種類もある `leftovers` の要素は、AIは `kinds` が `started` だけの行ではなく、その下の `leftovers` の行で扱う。この要素の `active_session` は `null` でないので、AIは「作業を終了したか」を質問し、「終了した」なら `session.sh takeover <N> --from <folder>` を呼ぶ。どちらの行でも、AIは1つの要素につき1回だけ質問する
- `leftovers` の要素が複数あるときは、AIはすべての場所を示したうえで、要素ごとに1つずつ質問する
- `leftovers` の要素の `gate_work_origin` が `null` でないとき: その要素の `folder` は、gate-work のスキルの「言葉の意味」にある gate-work 用の worktree で、`gate_work_origin` は、それを開いたセッションの worktree である。AIは、質問と、呼ぶサブコマンドを、表のとおりに決定する。AIは、質問に、`folder` が Claude Code の設定とフックを変更する作業のためのフォルダであることと、`gate_work_origin` の場所も添える。所有者が「終了した」か「再開する」と回答したあとの `session.sh takeover <N> --from <folder>` は、gate-work 用の worktree をコミットしていない変更ごと現在の worktree の下に移し、現在の worktree を同じコミットの detached HEAD(ブランチを取り出さずに、コミットだけを取り出した状態)にする。現在の worktree のファイルとコミットは変わらない。現在の worktree に、取り出したブランチのコミットしていない変更か、別のブランチの gate-work 用の worktree があるときは、`session.sh takeover` は何も実行せずに失敗し、理由と次に行う操作を出力する
- `branch_only` で所有者が「再開する」と回答したとき: AIは、`session.sh takeover` を呼ぶ前に、`git diff --name-only HEAD <branch>`(`where` が `remote` なら `<branch>` の代わりに `origin/<branch>`)を実行する。表示されたファイルに、`.claude/scripts/gate-guard/protected.json` の `protected` に挙げたパスのファイルが1つでもあれば、AIは、`session.sh takeover` を呼ばずに、gate-work のスキルの「古いブランチを取り出すとき」の手順を行い、そのあとで `check-start` を呼び直す。ブランチをそのまま現在の worktree で取り出すと、Claude Code の設定とフックが、main に入っていない内容か古い内容に変わるためである。呼び直した `check-start` が出力する、このブランチの要素は、所有者がすでに「再開する」と回答したものなので、AIは、質問し直さずに `session.sh takeover <N> --from <folder>` を呼ぶ
- 所有者が質問に「終了した」「再開する」以外で回答したら(「まだ作業中」「再開しない」など)、AIはこのセッションではIssue #N の作業をせず、ブランチを作らずに停止する。停止するときは、`folder_conflict` では worktree を選んでセッションを開き直すよう、`leftovers` では作りかけが残っている worktree の場所を、`branch_only` では残っているブランチの名前を、所有者に提示する
- `end` か `takeover` を呼んだら、AIは結果を提示してから `check-start` を呼び直し、残りの項目に同じ表のとおりに対応する。`takeover` が終了コード0で終了したときは、標準出力の、コピーしたファイル(現在の worktree のまま引き継いだときと、gate-work 用の worktree を引き継いだときは、作りかけ)の一覧と、現在のブランチを所有者に提示する。gate-work 用の worktree を引き継いだときは、現在のブランチの代わりに、gate-work 用の worktree の場所とブランチを提示する。標準エラーに注意の文が表示されていれば、それも提示する
- このセッションの Step 1.5 で `takeover` が終了コード0で終了したあとに呼び直した `check-start` に、`is_self` が真の要素(引き継いだ現在の worktree)か、`gate_work_origin` が現在の worktree の要素(引き継いだ gate-work 用の worktree)が含まれていても、AIは質問し直さず、引き継いだものとして扱う。セッションのIDが無いと(`--session` を付けずに呼び、現在の worktree のセッションの記録も無いとき)、`check-start` は自分の作りかけを除外できず、引き継いだ作りかけを `is_self` の要素として出力し続けるためである
- `end` か `takeover` が0でない終了コードで終了したら、AIは先へ進まず、どのコマンドが失敗したかと、標準エラーに表示された文を、チャットに書いて停止する。AIは、終了コードの番号を所有者への文に書かない。`takeover` は、引き継げなかったときに終了コード1で終了し、引き継げなかった理由と、あれば次に行う操作を `[parallel] 引き継げない:` で始まる文で標準エラーに出力する
- `check-start` の `folder_conflict` `leftovers` `branch_only` がすべて空のとき(呼び直したときも含む。上の箇条で引き継いだものとして扱う要素は、無いものとみなす)は、AIは、`.claude/skills/start/SKILL.md` の Step 1.5 の4と5のとおりに、`capacity` への対応とタイトルの変更を行ってから Step 1.6 へ進む

## 引き継いだあとのブランチ

この節の「手順1」から「手順4」は、Step 7 の番号を指す。AIは、Step 7 の手順1を開始する前に、次の箇条のうち該当するものに従う。

- Step 1.5 で引き継いだ(`session.sh takeover` を呼んだ)あとで、現在のブランチ(`git branch --show-current` の出力)が、Issueの記録 `issues/<N>.json` の `branch` と同じときは、AIはこの手順1をすべて省略する。新しいブランチを作らず、`session.sh claim` も呼ばずに、現在のブランチで進む。引き継いだブランチのコミットを取り残さないためである。Issueの記録は、`git rev-parse --path-format=absolute --git-common-dir` の出力のディレクトリの下の `keirekipro-parallel/issues/<N>.json` にある。記録が無いとき、または記録の `branch` が空のときは、同じとはみなさず、この手順1のとおり新しいブランチを作る
- Step 1.5 で gate-work 用の worktree を引き継いだときは、AIは、上の箇条の `git branch --show-current` の代わりに、`bash .claude/scripts/gate-work/gate-work.sh git rev-parse --abbrev-ref HEAD` の出力を、Issueの記録の `branch` と比較する。同じなら、AIはこの手順1をすべて省略し、gate-work のスキルの「手順」の3から、gate-work 用の worktree で作業を続ける。現在の worktree は、gate-work 用の worktree のブランチを取り出していないためである
- 引き継いだブランチに開いた PR があるとき(`gh pr list --head <ブランチ> --state open --json number` で確認する)は、AIは、手順2から4を再実行せず、`/ship-it` の CI を確認する手順から続ける
