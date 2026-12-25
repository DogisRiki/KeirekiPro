# PR に一時のコミットを足して CI で検査を確かめるとき

Claude は、CI の上で検査を確かめるための一時のコミットを PR に足し、あとでそのコミットを戻すことがある。
GitHub Actions は PR に自動マージを有効にしているので、PR が下書きでないと、必須の検査がすべて通った時点で、戻すコミットを足す前に一時のコミットごと main に入ることがある。
PR #1258 では、一時のコミットが main に入り、戻すための PR が別に要った(#1261)。
GitHub は下書きの PR をマージしない(https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/about-pull-requests の「Draft pull requests」)。
そのため、Claude は、一時のコミットを push してから戻すコミットの検査が終わるまで、PR を下書きにしておく。
下書きの PR でも、push のたびに必須の検査は動く(下書きで作った CodeQL のサンプルの PR #753 で、`codeql-complete` が失敗した)。
この文書の「手順1」から「手順8」、「Steps」、「Report」は、`.claude/skills/ship-it/SKILL.md` の番号と節を指す。

1. **下書きにする**: Claude は、次のどちらかで PR を下書きにする。
   - 一時のコミットを足すことが PR を作る前から分かっているときは、Claude は、手順5の `gh pr create` に `--draft` を付けて、PR を下書きで作る。
     下書きの PR には GitHub Actions が自動マージを有効にしないので、Claude は手順6を、この文書の4で下書きから戻したあとに行う
   - PR を作ったあとで一時のコミットを足すことになったときは、Claude は、一時のコミットを push する前に、`gh pr ready <PR番号> --undo` を単独のコマンドとして実行し、PR を下書きにする
2. **下書きになったことを確かめる**: Claude は、`gh pr view <PR番号> --json isDraft,state` を単独のコマンドとして実行する。
   - `isDraft` が `true` で `state` が `OPEN` のときだけ、Claude は3に進む
   - `state` が `MERGED` のときは、PR は下書きにする前に main に入っている。Claude は、一時のコミットを push しない。Claude は、一時のコミットで確かめられなかったことを所有者に報告して止まる
   - `isDraft` が `false` のときと、`gh pr ready --undo` が失敗したときは、Claude は一時のコミットを push しない。Claude は、出力を所有者に示して止まる。
     下書きにならないまま push すると、一時のコミットが main に入るおそれがあるためである
3. **一時のコミットと戻すコミット**: Claude は、PR を下書きにしたまま、一時のコミットを push し、検査を確かめ、戻すコミットを push する。
   - Claude は、検査の結果を、手順7の2の検査を待つコマンドで待つ。下書きの間は、手順7の4の判定でマージや承認待ちに進まない。下書きの PR はマージされないので、main のマージも承認も、下書きから戻したあとの検査で要るためである
   - 確かめた結果が合格の条件に届かず直すときも、Claude は、PR を下書きにしたまま直し、一時のコミットを足し直す
4. **下書きから戻す**: Claude は、戻すコミットの検査の結果がすべて出たあとに、次の順に行う。
   1. Claude は、`git diff <一時のコミット>~1 <戻すコミット>` を単独のコマンドとして実行し、何も出ないことを確かめる。
      何も出なければ、戻すコミットが一時のコミットの変更をすべて打ち消している。
      一時のコミットと戻すコミットの間にほかのコミットがあるときは、Claude は、末尾に `-- <一時のコミットで変えたファイル>` を付けて、そのファイルだけで確かめる。
      何かが出たときは、Claude は下書きから戻さず、残った変更を戻すコミットを足して、3から続ける
   2. Claude は、`gh pr ready <PR番号>` を単独のコマンドとして実行し、PR を下書きから戻す。
      下書きから戻すと、ワークフロー(`auto-merge.yaml` の `ready_for_review`)が自動マージを有効にする
   3. Claude は、手順6で自動マージを確かめ、手順7の1から確認を続ける
5. **途中で止まるとき**: Claude は、一時のコミットを戻していない PR を下書きから戻さない。
   Claude が確認を終えるときと、所有者に止められたときに PR が下書きのままなら、Claude は、PR が下書きのままであることと、一時のコミットを戻したかどうかを報告に書く

gate-work 用の worktree で作業しているときは、Claude は、この文書の `git` のコマンドを、`.claude/skills/ship-it/outside-worktree.md` の `gate-work.sh git` の形で実行する。`gh` のコマンドは、セッションの worktree でそのまま実行する。
