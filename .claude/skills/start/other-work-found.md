# ほかのセッションかIssueの作りかけが見つかったとき

`/start` の Step 1.5 で、`check-start` の JSON の `folder_conflict` `leftovers` `branch_only` のどれか1つでも空でないときに、AIが読んで行う。
この文書の「Step」の番号は、`.claude/skills/start/SKILL.md` の番号を指す。

## 所有者に出す問いと、呼ぶサブコマンド

AIは、JSON の項目ごとに、次の表で所有者に出す問いと、答えに応じて呼ぶサブコマンドを決める。表の `session.sh` は `bash .claude/scripts/parallel/session.sh` を指し、どのサブコマンドにもStep 1.5 の1で取ったIDを `--session <ID>` で付ける(`end` は除く)

| JSON の項目 | AIが所有者に出す問い | 答えに応じて呼ぶサブコマンド |
|---|---|---|
| `folder_conflict` が空でない | アーカイブされていないセッションがあるときだけ、やめたか | 「やめた」なら `session.sh end <ID>`(`<ID>` は要素の `session_id`) |
| `leftovers` の要素で `kinds` が `started` だけ | やめたか | 「やめた」なら `session.sh end <ID>`(`<ID>` は要素の `active_session` の `session_id`) |
| `leftovers` の要素で `is_self` が真 | 続きから進めるか | 「進める」なら `session.sh takeover <N> --from <いまの worktree>`(要素の `folder` と同じ) |
| `leftovers` の要素で `is_self` が偽、`active_session` が `null` でない | やめたか | 「やめた」なら `session.sh takeover <N> --from <folder>` |
| `leftovers` の要素で `is_self` が偽、`active_session` が `null` | 続きから進めるか | 「進める」なら `session.sh takeover <N> --from <folder>` |
| `branch_only` が空でない | ブランチ <branch> の続きから進めるか | 「進める」なら `session.sh takeover <N> --branch <branch>` |
| `capacity.active` の数が `capacity.limit` 以上 | 問いは出さない | なし |

- AIは、表の上の行から順に扱う。`folder_conflict` を、Issueの作りかけ(`leftovers` と `branch_only`)より先に扱う
- 問いを出すときは、AIは止まって所有者の答えを待つ。問いには、相手のセッションか作りかけを特定できることを添える。`folder_conflict` では、下の「同じ worktree の別のセッション」の箇条のとおりにする。`leftovers` の要素で `kinds` が `started` だけのものでは、worktree の場所(`folder`)と、そのセッションを始めた時刻と最後に操作された時刻(`active_session` の `started_at` と `last_seen` を読める日時にしたもの)と、そのセッションがまだブランチを作っていないこと。そのほかの `leftovers` の要素では、作りかけが残っている worktree の場所(`folder`)、作りかけの種類(`kinds`)、ブランチ(`branch`)、その worktree で作業中のセッションがあるかどうか(`active_session`)。`branch_only` では、残っているブランチの名前(`branch`)
- 同じ worktree の別のセッション: `folder_conflict` が空でないときは、AIは、尋ねる前に、デスクトップアプリのセッションの一覧を、アーカイブ済みのセッションも含めて読む(`list_sessions` を `include_archived` を真、`limit` を200にして呼ぶ)。一覧のセッションのうち、worktree(`cwd`)がいまの worktree と同じものが、同じ worktree の別のセッションである。記録の `session_id` はアプリのセッションのIDとは別の番号なので、AIは、セッションを worktree で見分ける
  - 同じ worktree の別のセッションがすべてアーカイブ済み(`isArchived` が真)のときは、AIは所有者に尋ねずに、`folder_conflict` の要素ごとに `session.sh end <ID>` を呼んで記録を消す。所有者がアーカイブしたセッションは終わっているためである
  - アーカイブされていないセッションが1つ以上あるときは、AIは、そのセッションごとに、タイトルとリンク(`[<タイトル>](#<セッションのID>)`)を示して「やめたか」を尋ねる。AIは、問いに、セッションのIDと時刻を書かない。所有者は、セッションのIDを見ても、どのセッションのことか分からないためである。問いには、同じ worktree で別のセッションが作業中であることと、そのセッションをやめていないなら worktree を選んでセッションを開き直してほしいことを添える。所有者が、尋ねたセッションをすべて「やめた」と答えたら、AIは `folder_conflict` の要素ごとに `session.sh end <ID>` を呼ぶ
  - 一覧を読めないとき(一覧を読むツールが無いとき、呼び出しが失敗したとき)と、同じ worktree の別のセッションが一覧に1つも無いとき(ターミナルから動かしたセッションや、消したセッションの記録が残ったとき)は、AIは、要素ごとに、worktree の場所と、`started_at`(始めた時刻)と `last_seen`(最後に操作された時刻)を日本の時刻に直したものを示して「やめたか」を尋ねる。記録の時刻は世界標準時の UNIX 秒なので、AIは `date -u -d @$((<秒> + 32400)) '+%Y-%m-%d %H:%M'` で9時間を足して直す。Git Bash では `TZ=Asia/Tokyo` を付けても世界標準時のまま出るためである。セッションが一覧に無いときも記録を消す前に尋ねるのは、ターミナルから動かしているセッションが、まだ作業中かもしれないためである
- `kinds` に `started` のほかの種類もある `leftovers` の要素は、AIは `kinds` が `started` だけの行ではなく、その下の `leftovers` の行で扱う。この要素の `active_session` は `null` でないので、AIは「やめたか」を尋ね、「やめた」なら `session.sh takeover <N> --from <folder>` を呼ぶ。どちらの行でも、AIは1つの要素につき1回だけ尋ねる
- `leftovers` の要素が複数あるときは、AIはすべての場所を示したうえで、要素ごとに1つずつ尋ねる
- `leftovers` の要素の `gate_work_origin` が `null` でないとき: その要素の `folder` は、gate-work のスキルの「言葉の意味」にある gate-work 用の worktree で、`gate_work_origin` は、それを開いたセッションの worktree である。AIは、問いと、呼ぶサブコマンドを、表のとおりに決める。AIは、問いに、`folder` が Claude Code の設定とフックを変える作業のためのフォルダであることと、`gate_work_origin` の場所も添える。所有者が「やめた」か「進める」と答えたあとの `session.sh takeover <N> --from <folder>` は、gate-work 用の worktree をコミットしていない変更ごといまの worktree の下に移し、いまの worktree を同じコミットの detached HEAD(ブランチを取り出さずに、コミットだけを取り出した状態)にする。いまの worktree のファイルとコミットは変わらない。いまの worktree に、取り出したブランチのコミットしていない変更か、別のブランチの gate-work 用の worktree があるときは、`session.sh takeover` は何も動かさずに失敗し、理由と次の手を出す
- `branch_only` で所有者が「進める」と答えたとき: AIは、`session.sh takeover` を呼ぶ前に、`git diff --name-only HEAD <branch>`(`where` が `remote` なら `<branch>` の代わりに `origin/<branch>`)を実行する。出たファイルに、`.claude/scripts/gate-guard/protected.json` の `protected` に挙げたパスのファイルが1つでもあれば、AIは、`session.sh takeover` を呼ばずに、gate-work のスキルの「古いブランチを取り出すとき」の手順を行い、そのあとで `check-start` を呼び直す。ブランチをそのままいまの worktree で取り出すと、Claude Code の設定とフックが、main に入っていない中身か古い中身に変わるためである。呼び直した `check-start` に出る、このブランチの要素は、所有者がすでに「進める」と答えたものなので、AIは、尋ね直さずに `session.sh takeover <N> --from <folder>` を呼ぶ
- 所有者が問いに「やめた」「進める」以外で答えたら(「まだ進めている」「進めない」など)、AIはこのセッションではIssue #N の作業をせず、ブランチを作らずに止まる。止まるときは、`folder_conflict` では worktree を選んでセッションを開き直すよう、`leftovers` では作りかけが残っている worktree の場所を、`branch_only` では残っているブランチの名前を、所有者に示す
- `end` か `takeover` を呼んだら、AIは結果を示してから `check-start` を呼び直し、残りの項目を同じ表で扱う。`takeover` が終了コード0で終わったときは、標準出力の、コピーしたファイル(いまの worktree のまま引き継いだときと、gate-work 用の worktree を引き継いだときは、作りかけ)の一覧と、いまのブランチを示す。gate-work 用の worktree を引き継いだときは、いまのブランチの代わりに、gate-work 用の worktree の場所とブランチを示す。標準エラーに注意の文が出ていれば、それも示す
- このセッションの Step 1.5 で `takeover` が終了コード0で終わったあとに呼び直した `check-start` に、`is_self` が真の要素(引き継いだいまの worktree)か、`gate_work_origin` がいまの worktree の要素(引き継いだ gate-work 用の worktree)が出ても、AIは尋ね直さず、引き継いだものとして扱う。セッションのIDが無いと(`--session` を付けずに呼び、いまの worktree のセッションの記録も無いとき)、`check-start` は自分の作りかけを除けず、引き継いだ作りかけを `is_self` の要素として出し続けるためである
- `end` か `takeover` が0でない終了コードで終わったら、AIは先へ進まず、どのコマンドが失敗したかと、標準エラーに出た文を、チャットに書いて止まる。AIは、終了コードの番号を所有者への文に書かない。`takeover` は、引き継げなかったときに終了コード1で終わり、引き継げなかった理由と、あれば次の手を `[parallel] 引き継げない:` で始まる文で標準エラーに出す
- `check-start` の `folder_conflict` `leftovers` `branch_only` がすべて空のとき(呼び直したときも含む。上の箇条で引き継いだものとして扱う要素は、無いものとみなす)は、AIは、Step 1.5 のとおり `capacity` を扱ってから Step 4 へ進む

## 引き継いだあとのブランチ

この節の「手順1」から「手順4」は、Step 7 の番号を指す。AIは、Step 7 の手順1を始める前に、次の箇条のうち当たるものに従う。

- Step 1.5 で引き継いだ(`session.sh takeover` を呼んだ)あとで、いまのブランチ(`git branch --show-current` の出力)が、Issueの記録 `issues/<N>.json` の `branch` と同じときは、AIはこの手順1を丸ごと飛ばす。新しいブランチを作らず、`session.sh claim` も呼ばずに、いまのブランチで進む。引き継いだブランチのコミットを置き去りにしないためである。Issueの記録は、`git rev-parse --path-format=absolute --git-common-dir` の出力のディレクトリの下の `keirekipro-parallel/issues/<N>.json` にある。記録が無いとき、または記録の `branch` が空のときは、同じとはみなさず、この手順1のとおり新しいブランチを作る
- Step 1.5 で gate-work 用の worktree を引き継いだときは、AIは、上の箇条の `git branch --show-current` の代わりに、`bash .claude/scripts/gate-work/gate-work.sh git rev-parse --abbrev-ref HEAD` の出力を、Issueの記録の `branch` と比べる。同じなら、AIはこの手順1を丸ごと飛ばし、gate-work のスキルの「手順」の3から、gate-work 用の worktree で作業を続ける。いまの worktree は、gate-work 用の worktree のブランチを取り出していないためである
- 引き継いだブランチに開いた PR があるとき(`gh pr list --head <ブランチ> --state open --json number` で確かめる)は、AIは、手順2から4をやり直さず、`/ship-it` の CI を確認する手順から続ける
