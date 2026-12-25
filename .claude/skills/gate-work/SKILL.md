---
name: gate-work
description: Claude Code の設定とフック(.claude/settings.json、.claude/hooks/、フックが読み込むスクリプト、.github/labels.json、.github/audit/required-checks.json など)を変えて PR を作る手順。.claude/scripts/gate-guard/protected.json の protected に挙げたパスのファイルを1つでも変えるときに必ず使う。Claude Code の設定とフックを変えたブランチや、main より古いブランチをセッションの worktree で取り出す前と、gate-guard のプログラムに書き換えを止められたときにも使う。
---

# gate-work

このスキルは、Claude が、Claude Code の設定とフックを変えて PR を作るときの手順を定める。Claude は、Claude Code の設定とフックを、セッションの worktree ではなく、gate-work 用の worktree で書き換える。セッションの worktree で書き換えると、PR が検査を通って main に入る前に、開発者の Claude Code の設定とフックが変わってしまうためである。

## 言葉の意味

- Claude Code の設定とフック: `.claude/scripts/gate-guard/protected.json` の `protected` に挙げたパスのファイルと、`.claude/settings.local.json` を指す。プログラムとフックの出力では「会話の設定とフック」と書かれる。`protected` の `/` で終わるパスは、そのフォルダの下のすべてのファイルを指す。
- セッションの worktree: このセッションの Claude がいま作業しているフォルダを指す。元のリポジトリのフォルダか、セッションのために作った worktree である。
- gate-work 用の worktree: 下の「手順」の節の `gate-work.sh open` が、`<セッションの worktree>/.claude/worktrees/gate-work-<ブランチの名前の / を - に変えた文字>/` に作る worktree を指す。`gate-work.sh` とフックの出力では「外の作業フォルダ」と書かれる。開発者は、このフォルダでセッションを始めない。
- gate-guard のプログラム: `.claude/scripts/gate-guard/guard.pl` を指す。このプログラムの出力では「見張りのプログラム」と書かれる。Claude がツールを呼ぶたびに動き、Claude Code の設定とフックの書き換えを実行の前に止める。gate-guard のプログラムは、gate-work 用の worktree の中のファイルへの Edit と Write を通す。

この文書の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、セッションの worktree の最上位で、単独のコマンドとして呼ぶ。`cd` や `| tail` をつなぐと、許可の一覧に当たらず、自動の許可の判定に止められることがあるためである。

## いつ使うか

Claude は、次の2つのどちらかの場面で、変えるファイルに Claude Code の設定とフックのファイルが1つでもあるときに、このスキルを使う。

- 着手した Issue を解決するために、ゲート設定ファイルの変更が要る。Claude は、変えてよいかを所有者に尋ねない。検査やレビューの基準をゆるめる変更だけは、`/start` の「元に戻せない変更と、検査やレビューをゆるめる変更を見つける」のとおりに尋ねる
- 所有者が、会話でゲート設定ファイルの変更を頼んだか、変更に同意した

ゲート設定ファイルの一覧は、`CLAUDE.md` の「自律動作の境界」にある。Claude は、この2つのどちらの場面でも、所有者にファイルを置くよう頼まない。Claude は、ファイルをコピーするコマンドも、ファイルを置く手順も、所有者に渡さない。

ゲート設定ファイルのうち、`protected` に無いファイルだけを変えるときは、Claude は、このスキルを使わずに、セッションの worktree で Edit と Write で書き換える。たとえば、`.github/workflows/` の下のワークフローと、frontend と backend の品質チェックの設定ファイルが、これに当たる。

この2つの場面のどちらにも当たらないときは、その変更は依頼の範囲の外にあるので、Claude は、ゲート設定ファイルを書き換えずに、`CLAUDE.md` の「自律動作の境界」の「依頼範囲外の問題を見つけたら」のとおりに起票する。

## 手順

1. Claude は、セッションの worktree の作業をコミットする。`gate-work.sh open` は、セッションの worktree にコミットしていない変更があると、gate-work 用の worktree を作らずに止まるためである。続けて、Claude は、`gate-work.sh status` を呼び、下の「古いブランチを取り出すとき」の2と同じく、このセッションの worktree から開いた別のブランチの gate-work 用の worktree が残っていないかを見て、残っていれば同じ2のとおりにする。
2. Claude は、`gate-work.sh open` を呼ぶ。`gate-work.sh open` は、セッションの worktree を同じコミットの detached HEAD(ブランチを取り出さずに、コミットだけを取り出した状態)にし、今のブランチを gate-work 用の worktree に取り出して、gate-work 用の worktree の絶対のパスを出す。
3. Claude は、以後の編集を、gate-work 用の worktree の絶対のパスに Edit と Write で行う。Claude は、Claude Code の設定とフックのほかの変更も、同じブランチで、gate-work 用の worktree で続ける。Claude は、Claude Code の設定とフックの変更だけを別の PR に分けない。検査を通す PR の数を増やさないためである。
4. Claude は、git とテストを、次のサブコマンドで動かす。`gate-work.sh` は、これらを gate-work 用の worktree の中で動かす。
   - `gate-work.sh git <status|diff|log|show|add|rev-parse|ls-files|merge-base|fetch|merge> [<引数>]...`: git を動かす。`merge` に渡せるのは `origin/main` と `origin/<ブランチ>` だけである。`fetch` は `origin` からだけ取る
   - `gate-work.sh commit -F <メッセージのファイル>`: コミットする。Claude は、先に `gate-work.sh git add <ファイル>...` で、変えたファイルを1つずつ指定する
   - `gate-work.sh push`: `origin` の同じ名前のブランチに push する
   - `gate-work.sh run <gate-work 用の worktree からの .sh の相対のパス> [<引数>]...`: gate-work 用の worktree の中のスクリプトとテストを動かす
   - `gate-work.sh shellcheck`: verify-all と同じ shellcheck のコマンドを動かす
   - `gate-work.sh container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>`: gate-work 用の worktree を読むだけの形で `/w` につないだコンテナで、コマンドを動かす
   - `gate-work.sh status [<ブランチ>]`: gate-work 用の worktree の場所と、コミットしていない変更と、記録の食い違いを出す。Claude は、gate-work 用の worktree の場所が分からなくなったときに、これを呼ぶ
   - `gate-work.sh takeover <ブランチ>`: 別のセッションの worktree から開いた gate-work 用の worktree を、コミットしていない変更ごと、いまのセッションの worktree の下に移し、移したあとの絶対のパスを出す。Claude は、`/start` で途中の作業を引き継ぐときは、これを直に呼ばない。`/start` が呼ぶ `session.sh takeover` が、これを呼ぶためである。移すときは、セッションの worktree を、`gate-work.sh open` と同じく detached HEAD にする。ほかのブランチを取り出したままだと、Claude が、どちらのブランチの作業をしているかを取り違えるためである。セッションの worktree がブランチを取り出していてコミットしていない変更があるときと、別のブランチの gate-work 用の worktree があるときは、何も動かさずに理由を出して止まる。開いたセッションがまだ作業しているかは確かめないので、Claude は、`/start` を通らずに呼ぶときは、そのセッションをやめたかを先に所有者に尋ねる
5. Claude は、下の「今の決まりが求める確認の動かし方」のとおりに確認を済ませ、`.claude/skills/ship-it/outside-worktree.md` のとおりに PR を作る。
6. Claude は、PR が main に入ったあとに `gate-work.sh close` を呼ぶ。`gate-work.sh close` は、gate-work 用の worktree を外し、セッションの worktree を detached HEAD のまま残す。

Claude は、セッションの worktree を消す前に、必ず `gate-work.sh close` を呼ぶ。gate-work 用の worktree はセッションの worktree の中にあるので、先にセッションの worktree を消すと、gate-work 用の worktree のコミットしていない変更も消えるためである。

`gate-work.sh` は、失敗すると、理由を「[gate-work]」で始まる文で出す。次に呼ぶコマンドがその文に書いてあるときは、Claude は、その文のとおりに直してから、同じコマンドを呼び直す。書いていないときは、Claude は、動かした git やテストの出力を読んで原因を直す。

## してはいけないこと

- Claude は、gate-work 用の worktree に `cd` したまま作業しない。`cd` したまま返答を終えると、返答の終わりに動くフックが、gate-work 用の worktree をセッションの worktree として扱い、main に入っていない中身を決まりとして読むためである。
- Claude は、セッションの worktree と、元のリポジトリのフォルダと、ほかのセッションのために作った worktree で、Claude Code の設定とフックのファイルを書き換えない。Edit と Write だけでなく、`cp` `sed` `perl` のような Bash のコマンドでも書き換えない。
- Claude は、gate-guard のプログラムが止めた書き換えを、別のツールや別のコマンドで通さない。gate-guard のプログラムが止めなかったときも、Claude は、上の箇条の場所で、Claude Code の設定とフックを書き換えない。
- Claude は、どこにある `.claude/settings.local.json` も書き換えない。このファイルはリポジトリに入らず、PR の検査も所有者の承認も通らないためである。
- Claude は、Claude Code の設定とフックを変えたブランチを、PR が main に入る前に、セッションの worktree で取り出さない。

## 古いブランチを取り出すとき

セッションの worktree より古い main から分かれたブランチを、セッションの worktree で取り出すと、Claude Code の設定とフックが古い中身に戻る。そのため、Claude は、先に、gate-work 用の worktree でそのブランチに main をマージする。

1. Claude は、`git fetch origin` を、セッションの worktree で単独のコマンドとして実行する。
2. Claude は、`gate-work.sh status` を呼び、このセッションの worktree から開いた gate-work 用の worktree が残っていないかを見る。gate-work 用の worktree が2つになると、`gate-work.sh` は git もテストも動かさず、どちらの作業も止まるためである。残っていて、そのブランチの PR が main に入っていれば、Claude は、`gate-work.sh close <そのブランチ>` を呼んでから次に進む。PR が main に入っていなければ、Claude は、ブランチを取り出さずに、先に終える作業があることを会話の相手に伝えて止まる。
3. Claude は、`gate-work.sh open <ブランチ>` を呼び、ブランチを gate-work 用の worktree に取り出す。
4. Claude は、`gate-work.sh git merge origin/main` を呼ぶ。衝突が出たら、Claude は、gate-work 用の worktree の絶対のパスに Edit で衝突を直し、`gate-work.sh git add <直したファイル>...` を呼ぶ。続けて、Claude は、`gate-work.sh git rev-parse --git-path MERGE_MSG` で得たパスを、`gate-work.sh commit -F <パス>` に渡してコミットする。
5. Claude は、`gate-work.sh git diff --name-only origin/main...HEAD` を呼び、ブランチが Claude Code の設定とフックのファイルを変えているかを見る。変えていれば、Claude は、`gate-work.sh close` を呼ばずに、上の「手順」の3から、gate-work 用の worktree で作業を続ける。
6. 変えていなければ、Claude は、`gate-work.sh close <ブランチ>` を呼び、セッションの worktree で `git switch <ブランチ>` を実行する。

## サブエージェントに頼むとき

サブエージェントとは、Claude が Agent のツールで動かす、別のセッションの Claude を指す。サブエージェントは、このセッションのやり取りを見られない。そのため、Claude は、gate-work 用の worktree の作業をサブエージェントに頼むとき、プロンプトに次の4つを書く。

- gate-work 用の worktree の絶対のパス
- 編集は、gate-work 用の worktree の絶対のパスに Edit と Write で行うこと
- git とテストは、セッションの worktree の最上位で、`bash .claude/scripts/gate-work/gate-work.sh` のサブコマンドを単独のコマンドとして呼んで動かすこと
- 上の「してはいけないこと」の節の決まり

変更を確かめるサブエージェントにも、Claude は同じ4つを書く。セッションの worktree で `git diff` を実行しても、gate-work 用の worktree の変更は出ないためである。サブエージェントは、`gate-work.sh git diff` で変更を見る。

## 今の決まりが求める確認の動かし方

Claude は、PR を作る前に、今の決まりが求める確認を、書き換えたファイルで済ませる。書き換えたファイルは gate-work 用の worktree にあるので、Claude は、確認を次のとおりに動かす。

- verify-all の検査: `/verify-all` の「gate-work 用の worktree があるときの動かし方」のとおりに、`gate-work.sh run` と `gate-work.sh shellcheck` で動かす。
- `/ship-it` の push の前の3つのスクリプトと、検査と承認を待つスクリプト: `.claude/skills/ship-it/outside-worktree.md` のとおりに、`gate-work.sh run` で動かす。
- `.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト: `gate-work.sh run <テストのパス>` で動かす。たとえば、`gate-work.sh run .claude/hooks/tests/test-work-folder.sh` を呼ぶ。
- `.github/CLAUDE.md` の「シェルのスクリプトのテスト」と「期待一覧を変えるとき」のテストと、「CI で動くスクリプトをローカルで確かめる」の「ランナーの CPU」の確認: `.github/CLAUDE.md` のコンテナのコマンドの `-e` と `--platform` の指定と、`sh -c` の中身を、`gate-work.sh container` に渡して動かす。`docker run --rm -v "$(pwd -W):/w:ro"` と `sh -c` は、`gate-work.sh container` が自分で付けるので渡さない。PR を出す前に実行する、GitHub Actions の環境変数を入れた形も、`-e` を渡して同じく動かす。たとえば、環境変数を入れない形は、次のとおりになる。

  ```bash
  bash .claude/scripts/gate-work/gate-work.sh container alpine:3 'apk add --no-cache bash jq coreutils >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
  ```

- 「CI で動くスクリプトをローカルで確かめる」の「Linux のファイルの権限」の確認: `gate-work.sh container` を使わない。この確認は Docker のソケットをコンテナに渡すが、`gate-work.sh container` はソケットを渡さないためである。Claude は、`.github/CLAUDE.md` のコマンドの `$(pwd -W)` を、gate-work 用の worktree の絶対のパスに置き換えたコマンドを、Bash で直に動かす。絶対のパスは、Windows では `C:/Users/…` のドライブ文字の形にする。このコマンドは、許可の一覧に当たらず、自動の許可の判定を通る。判定に止められたときは、Claude は、`.github/CLAUDE.md` のとおりに、別の形に変えて通さず、何を確かめるためのコマンドかを添えて所有者に許可を求める。
