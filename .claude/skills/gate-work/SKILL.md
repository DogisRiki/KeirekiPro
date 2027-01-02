---
name: gate-work
description: Claude Code の設定とフック(.claude/settings.json、.claude/hooks/、フックが読み込むスクリプト、.github/labels.json、.github/audit/required-checks.json など)を変更して PR を作る手順。.claude/scripts/gate-guard/protected.json の protected に挙げたパスのファイルを1つでも変更するときに必ず使う。Claude Code の設定とフックを変更したブランチや、main より古いブランチをセッションの worktree で取り出す前と、gate-guard のプログラムに書き換えをブロックされたときにも使う。
---

# gate-work

このスキルは、Claude が、Claude Code の設定とフックを変更して PR を作るときの手順を定める。Claude は、Claude Code の設定とフックを、セッションの worktree ではなく、gate-work 用の worktree で書き換える。セッションの worktree で書き換えると、PR が検査を通って main に入る前に、開発者の Claude Code の設定とフックが変わってしまうためである。

## 言葉の意味

- Claude Code の設定とフック: `.claude/scripts/gate-guard/protected.json` の `protected` に挙げたパスのファイルと、`.claude/settings.local.json` を指す。プログラムとフックの出力では「会話の設定とフック」と書かれる。`protected` の `/` で終わるパスは、そのフォルダの下のすべてのファイルを指す。
- セッションの worktree: このセッションの Claude が現在作業しているフォルダを指す。元のリポジトリのフォルダか、セッションのために作った worktree である。
- gate-work 用の worktree: 下の「手順」の節の `gate-work.sh open` が、`<セッションの worktree>/.claude/worktrees/gate-work-<ブランチの名前の / を - に置き換えた文字>/` に作る worktree を指す。`gate-work.sh` とフックの出力では「外の作業フォルダ」と書かれる。開発者は、このフォルダでセッションを開始しない。
- gate-guard のプログラム: `.claude/scripts/gate-guard/guard.pl` を指す。このプログラムの出力では「見張りのプログラム」と書かれる。Claude がツールを呼ぶたびに動作し、Claude Code の設定とフックの書き換えを実行の前にブロックする。gate-guard のプログラムは、gate-work 用の worktree の中のファイルへの Edit と Write は許可する。

この文書の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、セッションの worktree の最上位で、単独のコマンドとして呼ぶ。`cd` や `| tail` をつなぐと、許可の一覧に一致せず、自動の許可の判定にブロックされることがあるためである。

## 使用する場面

Claude は、次の2つのどちらかの場面で、変更するファイルに Claude Code の設定とフックのファイルが1つでもあるときに、このスキルを使う。

- 着手した Issue を解決するために、ゲート設定ファイルの変更が必要である。Claude は、変更してよいかを所有者に確認しない。検査やレビューの基準をゆるめる変更だけは、`/start` の「元に戻せない変更と、検査やレビューをゆるめる変更が無いかを確認する」のとおりに質問する
- 所有者が、会話でゲート設定ファイルの変更を依頼したか、変更に同意した

ゲート設定ファイルの一覧は、`AGENTS.md` の「自律動作の境界」にある。Claude は、この2つのどちらの場面でも、所有者にファイルを置くよう依頼しない。Claude は、ファイルをコピーするコマンドも、ファイルを置く手順も、所有者に提示しない。

ゲート設定ファイルのうち、`protected` に無いファイルだけを変更するときは、Claude は、このスキルを使わずに、セッションの worktree で Edit と Write で書き換える。たとえば、`.github/workflows/` の下のワークフローと、frontend と backend の品質チェックの設定ファイルが、これに当たる。

この2つの場面のどちらにも当たらないときは、その変更は依頼の範囲の外にあるので、Claude は、ゲート設定ファイルを書き換えずに、`AGENTS.md` の「自律動作の境界」の「依頼範囲外の問題を検出したら」のとおりに起票する。

## 手順

1. Claude は、セッションの worktree の作業をコミットする。`gate-work.sh open` は、セッションの worktree にコミットしていない変更があると、gate-work 用の worktree を作らずに停止するためである。続けて、Claude は、`gate-work.sh status` を呼び、下の「古いブランチを取り出すとき」の2と同じく、このセッションの worktree から開いた別のブランチの gate-work 用の worktree が残っていないかを確認し、残っていれば同じ2のとおりに対応する。
2. Claude は、`gate-work.sh open` を呼ぶ。`gate-work.sh open` は、セッションの worktree を同じコミットの detached HEAD(ブランチを取り出さずに、コミットだけを取り出した状態)にし、現在のブランチを gate-work 用の worktree に取り出して、gate-work 用の worktree の絶対のパスを出力する。
3. Claude は、以後の編集を、gate-work 用の worktree の絶対のパスに Edit と Write で行う。Claude は、Claude Code の設定とフックのほかの変更も、同じブランチで、gate-work 用の worktree で続ける。Claude は、Claude Code の設定とフックの変更だけを別の PR に分けない。検査を通す PR の数を増やさないためである。
4. Claude は、git とテストを、次のサブコマンドで実行する。`gate-work.sh` は、どれも gate-work 用の worktree の中で実行する。
   - `gate-work.sh git <status|diff|log|show|add|rev-parse|ls-files|merge-base|fetch|merge> [<引数>]...`: git を実行する。`merge` に渡せるのは `origin/main` と `origin/<ブランチ>` だけである。`fetch` は `origin` からだけ取得する
   - `gate-work.sh commit -F <メッセージのファイル>`: コミットする。Claude は、先に `gate-work.sh git add <ファイル>...` で、変更したファイルを1つずつ指定する
   - `gate-work.sh push`: `origin` の同じ名前のブランチに push する
   - `gate-work.sh run <gate-work 用の worktree からの .sh の相対のパス> [<引数>]...`: gate-work 用の worktree の中のスクリプトとテストを実行する
   - `gate-work.sh shellcheck`: verify-all と同じ shellcheck のコマンドを実行する
   - `gate-work.sh container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>`: gate-work 用の worktree を読み取り専用で `/w` にマウントしたコンテナで、コマンドを実行する
   - `gate-work.sh status [<ブランチ>]`: gate-work 用の worktree の場所と、コミットしていない変更と、記録の食い違いを出力する。Claude は、gate-work 用の worktree の場所が不明になったときに、これを呼ぶ
   - `gate-work.sh takeover <ブランチ>`: 別のセッションの worktree から開いた gate-work 用の worktree を、コミットしていない変更ごと、現在のセッションの worktree の下に移し、移したあとの絶対のパスを出力する。Claude は、`/start` で途中の作業を引き継ぐときは、このサブコマンドを直接呼ばない。`/start` が呼ぶ `session.sh takeover` が呼ぶためである。移すときは、セッションの worktree を、`gate-work.sh open` と同じく detached HEAD にする。ほかのブランチを取り出したままだと、Claude が、どちらのブランチの作業をしているかを取り違えるためである。セッションの worktree がブランチを取り出していてコミットしていない変更があるときと、別のブランチの gate-work 用の worktree があるときは、何も実行せずに理由を出力して停止する。開いたセッションがまだ作業しているかは確認しないので、Claude は、`/start` を通らずに呼ぶときは、そのセッションの作業を終了したかを先に所有者に確認する
5. Claude は、下の「現在のルールが求める確認の実行方法」のとおりに確認を完了し、`.claude/skills/ship-it/outside-worktree.md` のとおりに PR を作る。
6. Claude は、PR が main に入ったあとに `gate-work.sh close` を呼ぶ。`gate-work.sh close` は、gate-work 用の worktree を削除し、セッションの worktree を detached HEAD のまま残す。

Claude は、セッションの worktree を削除する前に、必ず `gate-work.sh close` を呼ぶ。gate-work 用の worktree はセッションの worktree の中にあるので、先にセッションの worktree を削除すると、gate-work 用の worktree のコミットしていない変更も失われるためである。

`gate-work.sh` は、失敗すると、理由を「[gate-work]」で始まる文で出力する。次に呼ぶコマンドがその文に書いてあるときは、Claude は、その文のとおりに修正してから、同じコマンドを再度呼ぶ。書いていないときは、Claude は、実行した git やテストの出力を読んで原因を修正する。

## 禁止事項

- Claude は、gate-work 用の worktree に `cd` したまま作業しない。`cd` したまま返答を終了すると、返答の終了時に実行されるフックが、gate-work 用の worktree をセッションの worktree として扱い、main に入っていない内容をルールとして読むためである。
- Claude は、セッションの worktree と、元のリポジトリのフォルダと、ほかのセッションのために作った worktree で、Claude Code の設定とフックのファイルを書き換えない。Edit と Write だけでなく、`cp` `sed` `perl` のような Bash のコマンドでも書き換えない。
- Claude は、gate-guard のプログラムがブロックした書き換えを、別のツールや別のコマンドで実行しない。gate-guard のプログラムがブロックしなかったときも、Claude は、上の箇条の場所で、Claude Code の設定とフックを書き換えない。
- Claude は、どこにある `.claude/settings.local.json` も書き換えない。このファイルはリポジトリに含まれず、PR の検査も所有者の承認も経ないためである。
- Claude は、Claude Code の設定とフックを変更したブランチを、PR が main に入る前に、セッションの worktree で取り出さない。

## 古いブランチを取り出すとき

セッションの worktree より古い main から分かれたブランチを、セッションの worktree で取り出すと、Claude Code の設定とフックが古い内容に戻る。そのため、Claude は、先に、gate-work 用の worktree でそのブランチに main をマージする。

1. Claude は、`git fetch origin` を、セッションの worktree で単独のコマンドとして実行する。
2. Claude は、`gate-work.sh status` を呼び、このセッションの worktree から開いた gate-work 用の worktree が残っていないかを確認する。gate-work 用の worktree が2つになると、`gate-work.sh` は git もテストも実行せず、どちらの作業も停止するためである。残っていて、そのブランチの PR が main に入っていれば、Claude は、`gate-work.sh close <そのブランチ>` を呼んでから次に進む。PR が main に入っていなければ、Claude は、ブランチを取り出さずに、先に完了すべき作業があることを会話の相手に伝えて停止する。
3. Claude は、`gate-work.sh open <ブランチ>` を呼び、ブランチを gate-work 用の worktree に取り出す。
4. Claude は、`gate-work.sh git merge origin/main` を呼ぶ。競合が発生したら、Claude は、gate-work 用の worktree の絶対のパスに Edit で競合を解消し、`gate-work.sh git add <修正したファイル>...` を呼ぶ。続けて、Claude は、`gate-work.sh git rev-parse --git-path MERGE_MSG` で得たパスを、`gate-work.sh commit -F <パス>` に渡してコミットする。
5. Claude は、`gate-work.sh git diff --name-only origin/main...HEAD` を呼び、ブランチが Claude Code の設定とフックのファイルを変更しているかを確認する。変更していれば、Claude は、`gate-work.sh close` を呼ばずに、上の「手順」の3から、gate-work 用の worktree で作業を続ける。
6. 変更していなければ、Claude は、`gate-work.sh close <ブランチ>` を呼び、セッションの worktree で `git switch <ブランチ>` を実行する。

## サブエージェントに依頼するとき

サブエージェントとは、Claude が Agent のツールで実行する、別のセッションの Claude を指す。サブエージェントは、このセッションのやり取りを参照できない。そのため、Claude は、gate-work 用の worktree の作業をサブエージェントに依頼するとき、プロンプトに次の4つを書く。

- gate-work 用の worktree の絶対のパス
- 編集は、gate-work 用の worktree の絶対のパスに Edit と Write で行うこと
- git とテストは、セッションの worktree の最上位で、`bash .claude/scripts/gate-work/gate-work.sh` のサブコマンドを単独のコマンドとして呼んで実行すること
- 上の「禁止事項」の節のルール

変更を確認するサブエージェントにも、Claude は同じ4つを書く。セッションの worktree で `git diff` を実行しても、gate-work 用の worktree の変更は表示されないためである。サブエージェントは、`gate-work.sh git diff` で変更を確認する。

## 現在のルールが求める確認の実行方法

Claude は、PR を作る前に、現在のルールが求める確認を、書き換えたファイルで完了する。書き換えたファイルは gate-work 用の worktree にあるので、Claude は、確認を次のとおりに実行する。

- verify-all の検査: `/verify-all` の「gate-work 用の worktree があるときの実行方法」のとおりに、`gate-work.sh run` と `gate-work.sh shellcheck` で実行する。
- `/ship-it` の push の前の3つのスクリプトと、検査と承認を待つスクリプト: `.claude/skills/ship-it/outside-worktree.md` のとおりに、`gate-work.sh run` で実行する。
- `.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト: 必要なテストのパスを1つのコマンドにすべて並べ、`gate-work.sh run .claude/scripts/parallel/run-tests.sh <テストのパス>...` で同時に実行する。1本だけのときも、この形で実行する。`test-guard.sh` のように長いテストは、関数ごとに分けて同時に実行されるためである。たとえば、`gate-work.sh run .claude/scripts/parallel/run-tests.sh .claude/scripts/gate-guard/tests/test-guard.sh .claude/hooks/tests/test-work-folder.sh` を呼ぶ。`KP_TEST_CASE` で関数を選ぶときだけは、`gate-work.sh run <テストのパス>` で実行する。
- `.github/scripts/TESTING.md` の「シェルのスクリプトのテスト」と、`.github/AGENTS.md` の「期待一覧を変更するとき」のテストと、「CI で実行されるスクリプトをローカルで確認する」の「ランナーの CPU」の確認: `.github/scripts/TESTING.md` のコンテナのコマンドの `-e` と `--platform` の指定と、`sh -c` の内容を、`gate-work.sh container` に渡して実行する。`docker run --rm -v "$(pwd -W):/w:ro"` と `sh -c` は、`gate-work.sh container` が自動で付けるので渡さない。PR を作成する前に実行する、GitHub Actions の環境変数を設定した形も、`-e` を渡して同じく実行する。たとえば、環境変数を設定しない形は、次のとおりになる。

  ```bash
  bash .claude/scripts/gate-work/gate-work.sh container alpine:3 'apk add --no-cache bash jq perl git coreutils grep curl nodejs yq-go gnupg openssl python3 zip >/dev/null 2>&1 && mkdir -p /t && cd /w && cp -r .claude .github backend compose.yaml docker frontend terraform /t/ && cd / && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
  ```

- 「CI で実行されるスクリプトをローカルで確認する」の「Linux のファイルの権限」の確認: `gate-work.sh container` を使わない。この確認は Docker のソケットをコンテナに渡すが、`gate-work.sh container` はソケットを渡さないためである。Claude は、`.github/scripts/TESTING.md` のコマンドの `$(pwd -W)` を、gate-work 用の worktree の絶対のパスに置き換えたコマンドを、Bash で直接実行する。絶対のパスは、Windows では `C:/Users/…` のドライブ文字の形にする。このコマンドは、許可の一覧に一致せず、自動の許可の判定を受ける。判定にブロックされたときは、Claude は、`.github/scripts/TESTING.md` のとおりに、別の形に変更して実行せず、何を確認するためのコマンドかを添えて所有者に許可を求める。
