---
name: gate-work
description: 会話の設定とフック(.claude/settings.json、.claude/hooks/、フックが読み込むスクリプト、.github/labels.json、.github/audit/required-checks.json など)を変えて PR を作る手順。.claude/scripts/gate-guard/protected.json の protected に挙げたパスのファイルを1つでも変えるときに必ず使う。会話の設定とフックを変えたブランチや、main より古いブランチを会話の作業フォルダで取り出す前と、見張りのプログラムに書き換えを止められたときにも使う。
---

# gate-work

このスキルは、Claude が、会話の設定とフックを変えて PR を作るときの手順を定める。Claude は、会話の設定とフックを、会話の作業フォルダではなく、外の作業フォルダで書き換える。会話の作業フォルダで書き換えると、所有者が PR を承認する前に、開発者の会話の設定とフックが変わってしまうためである。

## 言葉の意味

- 会話の設定とフック: `.claude/scripts/gate-guard/protected.json` の `protected` に挙げたパスのファイルと、`.claude/settings.local.json` を指す。`protected` の `/` で終わるパスは、そのフォルダの下のすべてのファイルを指す。
- 会話の作業フォルダ: Claude がいま会話で作業しているフォルダを指す。本体のフォルダか、会話のために作った worktree である。
- 外の作業フォルダ: 下の「手順」の節の `gate-work.sh open` が、`<会話の作業フォルダ>/.claude/worktrees/gate-work-<ブランチの名前の / を - に変えた文字>/` に作る worktree を指す。開発者は、このフォルダで会話を始めない。
- 見張りのプログラム: `.claude/scripts/gate-guard/guard.pl` を指す。Claude がツールを呼ぶたびに動き、会話の設定とフックの書き換えを実行の前に止める。見張りのプログラムは、外の作業フォルダの中のファイルへの Edit と Write を通す。

この文書の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、会話の作業フォルダの最上位で、単独のコマンドとして呼ぶ。`cd` や `| tail` をつなぐと、許可の一覧に当たらず、自動の許可の判定に止められることがあるためである。

## いつ使うか

Claude は、次の4つのどれかの場面で、変えるファイルに会話の設定とフックのファイルが1つでもあるときに、このスキルを使う。

- Claude がゲート設定ファイルの変更を所有者に提案し、所有者が会話で同意した
- 所有者が承認した spec のタスクが、ゲート設定ファイルの変更を含む
- Issue の本文の要望か「決めた方式」が、ゲート設定ファイルの変更を含む
- Claude が、usage-report のスキルの「料金表に価格を足す手順」で、集計の料金表に公式の料金ページの価格を足す

ゲート設定ファイルの一覧は、`CLAUDE.md` の「自律動作の境界」にある。Claude は、この4つのどの場面でも、所有者にファイルを置くよう頼まない。Claude は、ファイルを写すコマンドも、ファイルを置く手順も、所有者に渡さない。

ゲート設定ファイルのうち、`protected` に無いファイルだけを変えるときは、Claude は、このスキルを使わずに、会話の作業フォルダで Edit と Write で書き換える。たとえば、`.github/workflows/` の下のワークフローと、frontend と backend の品質チェックの設定ファイルが、これに当たる。

この4つの場面のどれにも当たらないときは、Claude は、ゲート設定ファイルを書き換えずに、変更を理由とともに所有者に提案する。

## 手順

1. Claude は、会話の作業フォルダの作業をコミットする。`gate-work.sh open` は、会話の作業フォルダにコミットしていない変更があると、外の作業フォルダを作らずに止まるためである。続けて、Claude は、`gate-work.sh status` を呼び、下の「古いブランチを取り出すとき」の2と同じく、この会話の作業フォルダから開いた別のブランチの外の作業フォルダが残っていないかを見て、残っていれば同じ2のとおりにする。
2. Claude は、`gate-work.sh open` を呼ぶ。`gate-work.sh open` は、会話の作業フォルダを同じコミットの detached HEAD(ブランチを取り出さずに、コミットだけを取り出した状態)にし、今のブランチを外の作業フォルダに取り出して、外の作業フォルダの絶対のパスを出す。
3. Claude は、以後の編集を、外の作業フォルダの絶対のパスに Edit と Write で行う。Claude は、会話の設定とフックのほかの変更も、同じブランチで、外の作業フォルダで続ける。Claude は、会話の設定とフックの変更だけを別の PR に分けない。所有者が承認する PR の数を増やさないためである。
4. Claude は、git とテストを、次のサブコマンドで動かす。`gate-work.sh` は、これらを外の作業フォルダの中で動かす。
   - `gate-work.sh git <status|diff|log|show|add|rev-parse|ls-files|merge-base|fetch|merge> [<引数>]...`: git を動かす。`merge` に渡せるのは `origin/main` と `origin/<ブランチ>` だけである。`fetch` は `origin` からだけ取る
   - `gate-work.sh commit -F <メッセージのファイル>`: コミットする。Claude は、先に `gate-work.sh git add <ファイル>...` で、変えたファイルを1つずつ指定する
   - `gate-work.sh push`: `origin` の同じ名前のブランチに push する
   - `gate-work.sh run <外の作業フォルダからの .sh の相対のパス> [<引数>]...`: 外の作業フォルダの中のスクリプトとテストを動かす
   - `gate-work.sh shellcheck`: verify-all と同じ shellcheck のコマンドを動かす
   - `gate-work.sh container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>`: 外の作業フォルダを読むだけの形で `/w` につないだコンテナで、コマンドを動かす
   - `gate-work.sh status [<ブランチ>]`: 外の作業フォルダの場所と、コミットしていない変更と、記録の食い違いを出す。Claude は、外の作業フォルダの場所が分からなくなったときに、これを呼ぶ
   - `gate-work.sh takeover <ブランチ>`: 別の会話の作業フォルダから開いた外の作業フォルダを、コミットしていない変更ごと、いまの会話の作業フォルダの下に移し、移したあとの絶対のパスを出す。Claude は、`/start` で途中の作業を引き継ぐときは、これを直に呼ばない。`/start` が呼ぶ `session.sh takeover` が、これを呼ぶためである。移すときは、会話の作業フォルダを、`gate-work.sh open` と同じく detached HEAD にする。引き継いだ作業の量が、会話の作業フォルダで取り出していたブランチの作業として集計されないようにするためである。会話の作業フォルダがブランチを取り出していてコミットしていない変更があるときと、別のブランチの外の作業フォルダがあるときは、何も動かさずに理由を出して止まる。開いた会話がまだ作業しているかは確かめないので、Claude は、`/start` を通らずに呼ぶときは、その会話をやめたかを先に所有者に尋ねる
5. Claude は、下の「今の決まりが求める確認の動かし方」のとおりに確認を済ませ、`/ship-it` の「外の作業フォルダで作業しているときの手順」の節のとおりに PR を作る。
6. Claude は、PR が main に入ったあとに `gate-work.sh close` を呼ぶ。`gate-work.sh close` は、外の作業フォルダを外し、会話の作業フォルダを detached HEAD のまま残す。

Claude は、会話の作業フォルダを消す前に、必ず `gate-work.sh close` を呼ぶ。外の作業フォルダは会話の作業フォルダの中にあるので、先に会話の作業フォルダを消すと、外の作業フォルダのコミットしていない変更も消えるためである。

`gate-work.sh` は、失敗すると、理由を「[gate-work]」で始まる文で出す。次に呼ぶコマンドがその文に書いてあるときは、Claude は、その文のとおりに直してから、同じコマンドを呼び直す。書いていないときは、Claude は、動かした git やテストの出力を読んで原因を直す。

## してはいけないこと

- Claude は、外の作業フォルダに `cd` したまま作業しない。`cd` したまま返答を終えると、返答の終わりに動くフックが、外の作業フォルダを会話の作業フォルダとして扱い、所有者が承認していない中身を決まりとして読むためである。
- Claude は、会話の作業フォルダと、本体のフォルダと、ほかの会話のために作った worktree で、会話の設定とフックのファイルを書き換えない。Edit と Write だけでなく、`cp` `sed` `perl` のような Bash のコマンドでも書き換えない。
- Claude は、見張りのプログラムが止めた書き換えを、別の道具や別のコマンドで通さない。見張りのプログラムが止めなかったときも、Claude は、上の箇条の場所で、会話の設定とフックを書き換えない。
- Claude は、どこにある `.claude/settings.local.json` も書き換えない。このファイルはリポジトリに入らず、所有者の承認を通らないためである。
- Claude は、会話の設定とフックを変えたブランチを、PR が main に入る前に、会話の作業フォルダで取り出さない。

## 古いブランチを取り出すとき

会話の作業フォルダより古い main から分かれたブランチを、会話の作業フォルダで取り出すと、会話の設定とフックが古い中身に戻る。そのため、Claude は、先に、外の作業フォルダでそのブランチに main を取り込む。

1. Claude は、`git fetch origin` を、会話の作業フォルダで単独のコマンドとして打つ。
2. Claude は、`gate-work.sh status` を呼び、この会話の作業フォルダから開いた外の作業フォルダが残っていないかを見る。外の作業フォルダが2つになると、`gate-work.sh` は git もテストも動かさず、どちらの作業も止まるためである。残っていて、そのブランチの PR が main に入っていれば、Claude は、`gate-work.sh close <そのブランチ>` を呼んでから次に進む。PR が main に入っていなければ、Claude は、ブランチを取り出さずに、先に終える作業があることを会話の相手に伝えて止まる。
3. Claude は、`gate-work.sh open <ブランチ>` を呼び、ブランチを外の作業フォルダに取り出す。
4. Claude は、`gate-work.sh git merge origin/main` を呼ぶ。衝突が出たら、Claude は、外の作業フォルダの絶対のパスに Edit で衝突を直し、`gate-work.sh git add <直したファイル>...` を呼ぶ。続けて、Claude は、`gate-work.sh git rev-parse --git-path MERGE_MSG` で得たパスを、`gate-work.sh commit -F <パス>` に渡してコミットする。
5. Claude は、`gate-work.sh git diff --name-only origin/main...HEAD` を呼び、ブランチが会話の設定とフックのファイルを変えているかを見る。変えていれば、Claude は、`gate-work.sh close` を呼ばずに、上の「手順」の3から、外の作業フォルダで作業を続ける。
6. 変えていなければ、Claude は、`gate-work.sh close <ブランチ>` を呼び、会話の作業フォルダで `git switch <ブランチ>` を打つ。

## 外の作業フォルダの spec を読み書きするとき

spec で進めている作業で `gate-work.sh open` か `gate-work.sh takeover` を呼んだあとは、spec の新しい中身は、外の作業フォルダの `.kiro/specs/<spec の名前>/` にある。会話の作業フォルダの同じ場所には、spec が無いか、開いたときの古い中身が残っている。会話をクリアすると、Claude は外の作業フォルダがあることを覚えていない。そのため、Claude は、spec の段階のコマンド(`/kiro-spec-init` `/kiro-spec-requirements` `/kiro-spec-design` `/kiro-spec-tasks` `/kiro-impl`)と、`/spec-review` `/kiro-validate-gap` `/kiro-validate-impl` `/kiro-spec-status` を動かすときは、次のとおりにする。

1. Claude は、spec のファイルを読むか作る前に、`gate-work.sh status` を呼ぶ。この会話の作業フォルダから開いた外の作業フォルダが無ければ、Claude は、会話の作業フォルダで、スキルの文書のとおりに進める。
2. 外の作業フォルダがあれば、Claude は、`git branch --show-current` を会話の作業フォルダで打ち、この spec の Issue の作業のブランチが、どちらの作業フォルダで取り出されているかを見る。外の作業フォルダのブランチは、`gate-work.sh status` が「ブランチ:」の行に出す。どの Issue のブランチか分からないときは、Claude は、`gate-work.sh git log origin/main..HEAD` に出るコミットの `Refs:` の番号と、外の作業フォルダの spec の spec.json の `issue` を見る。
   - 外の作業フォルダで取り出されている: Claude は、外の作業フォルダの spec を読み書きする
   - 会話の作業フォルダで取り出されているか、外の作業フォルダのブランチがほかの作業のもの(たとえば、料金表に価格を足す PR が main に入るのを待っているブランチ)である: Claude は、会話の作業フォルダの spec を読み書きする
3. 外の作業フォルダの spec を読み書きするときは、Claude は、スキルの文書にある `.kiro/specs/<spec の名前>/` を、外の作業フォルダの絶対のパスに読み替える。`/kiro-spec-init` で新しい spec を作るときも、外の作業フォルダの `.kiro/specs/<spec の名前>/` に作る。会話の作業フォルダに作ると、会話の作業フォルダはブランチを取り出していないので、spec が Issue のブランチにも PR にも入らないためである。spec のファイルが見つからないという判断も、外の作業フォルダを見てから行う。Claude は、実装のファイルも外の作業フォルダの絶対のパスで読み書きし、git とテストを、上の「手順」の4のサブコマンドで動かす。`spec-reviewer` や確認役などの補助役に渡す spec のパスも、外の作業フォルダの絶対のパスにし、依頼文に、`.kiro/specs/<spec の名前>/` をそのパスに読み替えることを書く。

## 補助役に頼むとき

補助役とは、Claude が Agent の道具で動かす、別の会話の Claude を指す。補助役は、この会話のやり取りを見られない。そのため、Claude は、外の作業フォルダの作業を補助役に頼むとき、依頼文に次の4つを書く。

- 外の作業フォルダの絶対のパス
- 編集は、外の作業フォルダの絶対のパスに Edit と Write で行うこと
- git とテストは、会話の作業フォルダの最上位で、`bash .claude/scripts/gate-work/gate-work.sh` のサブコマンドを単独のコマンドとして呼んで動かすこと
- 上の「してはいけないこと」の節の決まり

実装を調べる確認役にも、Claude は同じ4つを書く。会話の作業フォルダで `git diff` を打っても、外の作業フォルダの変更は出ないためである。確認役は、`gate-work.sh git diff` で変更を見る。

## 今の決まりが求める確認の動かし方

Claude は、PR を作る前に、今の決まりが求める確認を、書き換えたファイルで済ませる。書き換えたファイルは外の作業フォルダにあるので、Claude は、確認を次のとおりに動かす。

- verify-all の検査: `/verify-all` の「外の作業フォルダがあるときの動かし方」のとおりに、`gate-work.sh run` と `gate-work.sh shellcheck` で動かす。
- `/ship-it` の push の前の3つのスクリプトと、検査と承認を待つスクリプト: `/ship-it` の「外の作業フォルダで作業しているときの手順」のとおりに、`gate-work.sh run` で動かす。
- `.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト: `gate-work.sh run <テストのパス>` で動かす。たとえば、`gate-work.sh run .claude/hooks/tests/test-work-folder.sh` を呼ぶ。
- `.github/CLAUDE.md` の「シェルのスクリプトのテスト」と「期待一覧を変えるとき」のテストと、「CI で動くスクリプトを手元で確かめる」の「ランナーの CPU」の確認: `.github/CLAUDE.md` のコンテナのコマンドの `-e` と `--platform` の指定と、`sh -c` の中身を、`gate-work.sh container` に渡して動かす。`docker run --rm -v "$(pwd -W):/w:ro"` と `sh -c` は、`gate-work.sh container` が自分で付けるので渡さない。PR を出す前に流す、GitHub Actions の環境変数を入れた形も、`-e` を渡して同じく動かす。たとえば、環境変数を入れない形は、次のとおりになる。

  ```bash
  bash .claude/scripts/gate-work/gate-work.sh container alpine:3 'apk add --no-cache bash jq coreutils >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
  ```

- 「CI で動くスクリプトを手元で確かめる」の「Linux のファイルの権限」の確認: `gate-work.sh container` を使わない。この確認は Docker のソケットをコンテナに渡すが、`gate-work.sh container` はソケットを渡さないためである。Claude は、`.github/CLAUDE.md` のコマンドの `$(pwd -W)` を、外の作業フォルダの絶対のパスに置き換えたコマンドを、Bash で直に動かす。絶対のパスは、Windows では `C:/Users/…` のドライブ文字の形にする。このコマンドは、許可の一覧に当たらず、自動の許可の判定を通る。判定に止められたときは、Claude は、`.github/CLAUDE.md` のとおりに、別の形に変えて通さず、何を確かめるためのコマンドかを添えて所有者に許可を求める。
