# 元のリポジトリのフォルダで開かれたセッションを worktree に移す

`/start` の Step 1.4 で、`session.sh folder-kind` が `main` と出力したときに、Claude が読んで行う。
この文書の「Step」の番号は、`.claude/skills/start/SKILL.md` の番号を指す。

1. AIは、所有者に確認せずに、`.kiro/settings/rules/ai-tools.md` の「worktree に移る」の行の方法で新しい worktree を作り、このセッションをその worktree に移す。worktree の名前は `issue-<N>-<6桁>` にし、6桁は `head -c3 /dev/urandom | od -An -tx1 | tr -d ' \n'` の出力(16進数)にする。worktree の名前がほかの worktree と重複しないようにするためである。worktree を作れないとき、または移動に失敗したときは、AIは元のリポジトリのフォルダのまま着手を進めない。AIは、worktree に移れなかったことと、ツールが返したエラーの文をチャットに書いて停止する
2. 移ったら、AIは、移った先の worktree で次のコマンドを呼ぶ。このコマンドは、元のリポジトリのフォルダの `.worktreeinclude` に書いたファイルのうち、worktree に無いもの(ボットの資格情報の場所を書いた `.claude/settings.local.json` など)を元のリポジトリのフォルダからコピーし、このセッションの記録の worktree を、移った先の worktree に書き直す。コピーしないと、gh がボットとして動作できず、PR を作れないためである。記録を書き直さないと、元のリポジトリのフォルダで開いたほかのセッションの `/start` に、すでに元のリポジトリのフォルダを離れたこのセッションが、同じ worktree のセッションとして表示されるためである。`<ID>` は、Step 1.5 の1と同じ方法で取得し、取得できなければ `--session <ID>` を付けずに呼ぶ

   ```bash
   bash .claude/scripts/parallel/session.sh entered-worktree --session <ID>
   ```

   終了コードが0でないときは、AIは先へ進まない。AIは、どのコマンドが失敗したかと、標準エラーに表示された文を、チャットに書いて停止する。AIは、終了コードの番号を所有者への文に書かない
3. AIは、このセッションを worktree に移したことと、移った先の worktree の場所を、所有者に1行で伝え、Step 1.5 へ進む。AIは、この Step のあとのコマンドを、すべて移った先の worktree で実行する。worktree と一緒に作られたブランチは使わず、ブランチは Step 7 のとおりに作る
