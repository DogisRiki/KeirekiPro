---
description: verify-all→出荷の前の /code-review の審査→ブランチ確認→規約準拠commit→脆弱性の審査→push→PR作成→auto-mergeの予約の確認→CI監視まで、実装完了からCIの見届けまでを一気通貫で行う。auto-mergeは仕組みが予約する。
---

# ship-it

## Job

実装完了後の出荷手順。verify → 出荷の前の審査 → commit → 脆弱性の審査 → push → PR作成 → auto-mergeの予約の確認 → CI監視。
auto-mergeは、PRが作られると仕組み(ワークフロー)が予約する。AIは予約の操作をせず、予約されたことを確かめる。
人間はマージに関与しない(ゲート全通過で自動マージされる)。
`pre-merge-check` ラベルの付いたPRでは、承認を待つところで、所有者が確かめる画面と手順を用意する(手順8)。
外の作業フォルダ(`gate-work.sh open` が作った worktree)で作業しているときは、はじめに、この文書の最後の「外の作業フォルダで作業しているときの手順」を読み、コマンドをそこに書いた形に替えて進める。

## Steps

1. **verify**: verify の前に、AIは、この変更で消したもの(ファイル、部品、設定の項目、スクリプト、ポートなど)の名前の残りを探す。
   名前の残りを消すことは、消す作業の一部である。AIは、名前の残りを依頼の範囲の外の問題として扱わず、PR の本文に書くだけで済ませない。PR の本文に書いても、残りは直らないためである。
   - AIは、消したものの名前ごとに `git grep -n <名前>` を実行し、設定と図と文書に残った名前を探す
   - 見つかった残りは、AIが同じ PR で消す
   - 残りがゲート設定ファイル(CLAUDE.md の「自律動作の境界」に挙げたファイル)にあるときは、AIは、残りの場所と消す理由を所有者に示し、消してよいかを尋ねる。所有者が消してよいと答えたら、AIは同じ PR で消す
   - AIは、残りを消してから、下の verify を実行する。消した変更も品質チェックを通すためである

   続けて、`/verify-all` の手順を実行し、全PASSを確認する。FAILがあれば出荷しない。
   全PASSのあと、AIは `bash .claude/scripts/ship/pre-push-ci-checks.sh` を実行する。このスクリプトは、push のあとに CI で初めて赤になっていた gitleaks の検査を、main からの差分(まだ commit していない変更を含む)に手元で当てる。
   - スクリプトが「止まった」か「調べられなかった」を出したときは、AIは commit も push もしない。「調べられなかった」のまま push すると、秘密の値を調べないままリポジトリの外へ出すことになるためである。AIは、出力の理由を直してから、スクリプトを実行し直す
   - AIは、gitleaks が止めた箇所のうち、秘密の値ではないと考える箇所を、自分で除外しない。AIは、出力の一覧のファイルと行と規則を所有者に示し、所有者の判断を受ける。所有者が受け入れたら、AIは commit してからスクリプトを実行し直し、そのときに出た指紋を `.gitleaksignore` に書き足す。指紋には commit の番号が入り、commit する前に出た指紋は仮の番号を含むので、`.gitleaksignore` に書けるのは commit したあとに出た指紋になる。AIは、`.gitleaksignore` を書き足した変更を commit し、スクリプトを実行し直して通ることを確かめてから push する

   続けて、AIは `bash .claude/scripts/ship/pre-push-dependency-review.sh` を実行する。push のあとに CI の dependency-review が赤にする、増えた部品の moderate 以上の脆弱性を、main からの差分(まだ commit していない変更を含む)で手元で見つける。
   「止まった」と出たら、commit も push もせず、出力の部品を、脆弱性の直った版か、止まらない別の版に替える。「調べられなかった」と出たら、出力の理由を直してから実行し直す。直せないときは、出力をそのまま所有者に示す。

   続けて、AIは `bash .claude/scripts/ship/pre-push-dependency-cooldown.sh` を実行する。push のあとに CI の dependency-cooldown が赤にする、増えた部品のうち公開から72時間経っていない版を、main からの差分(まだ commit していない変更を含む)で手元で見つける。
   - 「止まった」と出たら、AIは commit も push もしない。AIは、出力の部品を、公開から72時間経った古い版に替え、品質チェックとこのスクリプトを実行し直す。どちらも通れば出荷を続ける
   - 古い版では品質チェックが通らないときと、脆弱性を直した版を72時間待たずに入れたいときは、AIは push しない。AIは、出力の部品と、入れられるようになる時刻を所有者に示し、所有者の判断を受ける。依存の検査で止まったときは、まず止まらない古い版に替える。ゲート設定の変更を提案するのは最後の手段とする
   - 「調べられなかった」と出たら、AIは push しない。公開時刻を確かめないまま push すると、CI で同じ検査が赤になり、push をやり直すことになるためである。AIは、出力の理由を直してから実行し直す。直せないときは、出力をそのまま所有者に示す

   続けて、AIは「出荷の前の審査」の段を行う。AIは、`/verify-all` と上の3つのスクリプトがすべて通ったあとに、この段を始める。
   この段では、PR がまだ無いときに、AIが `/code-review` を1回呼び、指摘の扱いを決め、結果を PR の本文の節にする。
   AIは、この段で、PR を作ったあとのコミットと、`/ship-it` を通らない PR とコミットを審査しない。
   PR を作ったあとのコミットは、テストと静的解析と CI の検査が見るためである。
   審査の指摘をAIが直す範囲は、`/code-review` が審査した差分にある不具合に限る。
   - AIは、`git branch --show-current` を単独のコマンドとして実行し、ブランチ名を読む
   - AIは、`gh pr list --head <ブランチ名> --state open --json number --jq length` を単独のコマンドとして実行する。
     `0` なら審査を動かす。`1` 以上なら審査を飛ばし、報告の `/code-review` の行に「開いた PR があるので動かさなかった」と書く。
     マージされずに閉じた PR しか無いブランチでは、このコマンドが `0` を返すので、AIは審査を動かす。手順5で新しい PR を作るためである
   - 審査を飛ばしたときは、AIは手順5で PR を作らない。開いた PR があるブランチでは、`/ship-it` はコミットと push だけを行い、PR の本文は変えない
   - `gh pr list` が失敗したときは、AIは60秒待って読み直す。続けて3回失敗したら、AIはコミットも push もせずに止まり、出力を所有者に示す。
     PR があるかを読めないまま進めると、審査を飛ばした PR を作るおそれがあるためである
   - AIは、`git fetch origin main` を単独のコマンドとして実行する。続けて、Skill の道具で `code-review` を、引数 `low origin/main...HEAD plus uncommitted changes` で呼ぶ。
     最初の `low` は重さである。AIは `low` を省かない。省くと、`/code-review` は開発者が最後に打った重さで動き、開発者ごとに審査の深さが変わるためである。
     `origin/main...HEAD` は、作業のブランチが main から分かれたあとに変えた差分の全体を指す。
     最後の `plus uncommitted changes` は、まだコミットしていない変更を審査に含める。この時点ではコミットしていないので、この3語が無いと審査は何も見ない
   - AIは、`--fix` と `--comment` と `--max-findings` を引数に付けない。
     `--fix` を付けると、`/code-review` は、指摘を確かめずに直しを作業フォルダに当てる。
     `--comment` は、PR のコメントに書く形なので、PR がまだ無い時点では使えない。
     `--max-findings` は、開発者が選んだ数を次からも使う設定として残すためである
   - Skill の道具が結果をその場で返さず、裏で動いたことだけを返したときは、AIは結果の知らせが届くまで待ち、その間に手順2へ進まない
   - AIは、指摘ごとに、指摘が挙げた不具合が起きる道筋を差分のコードで確かめ、その指摘を直すか直さないかを決める。
     直すのは、指摘が差分の不具合を正しく指しているときである。
     直さないのは、AIがコードを読んで、指摘が挙げた不具合が起きないと確かめたときと、直すとゲート設定ファイルを変えることになり、所有者の承認が要るときである。
     AIは、後者の指摘を、上の「残りがゲート設定ファイルにあるとき」と同じく所有者に示し、所有者の判断を受ける
   - AIは、指摘の扱いを決めた直後に、PR の本文に置く節の文を scratchpad の `code-review-result.md` に Write で書く。
     手順5で、AIはこのファイルの中身を PR の本文に写す。流し直しの途中で会話が要約されても、節の文を PR の本文に写せるようにするためである。節の形は次のとおりにする

     ```markdown
     ## /code-review の結果

     - 重さ: low
     - 指摘の数: <N>件
     - 直した指摘の数: <M>件
     - 直さなかった指摘: <指摘ごとに、指摘の中身と、直さない理由>
     ```

     指摘が無かったときは、AIは、「指摘の数」から下の3行の代わりに、「- 指摘は無かった」の1行を書く。直さなかった指摘が無いときは、「直さなかった指摘」の行に「無し」と書く
   - AIは、直すと決めた指摘をすべて直してから、`/verify-all` と上の3つのスクリプトを流し直す。AIは `/code-review` を呼び直さない。
     流し直しで FAIL が出たときは、AIは、上の verify の決まりのとおりに直して流し直す
   - 次の2つのときは、AIは手順2に進まず、コミットも push もしない。
     1つ目は、Skill の道具がエラーを返したときで、たとえば `code-review` が見つからないときと、引数を受け付けないときである。
     2つ目は、審査が指摘の一覧も「指摘は無かった」の結果も返さずに終わったときである。
     AIは、`/code-review` が動かなかったことと、Skill の道具が返した文をそのまま所有者に示して止まる。差分を誰も見ないまま出荷しないためである。
     AIは、審査を動かし直したり、重さを変えたりして、この段を通そうとしない

2. **ブランチ確認**: `git branch --show-current` で現在のブランチを確認する。
   - mainにいる場合: `.branch_name_template` に従い `git switch -c <type>/<short-description>` で作成
   - featureブランチにいる場合: 作業内容と合っているか確認

3. **commit**: `.commit_template` の形式に従う(prefix / subject / Changes / Reason / BREAKING CHANGE / Refs)。
   次の3つを、それぞれ単独のコマンドとして順に実行する。
   1. コミットメッセージを scratchpad のファイルに Write で書く
   2. `git add <ファイル1> <ファイル2> ...`(変更したファイルを個別に指定する。`-A` で無関係なファイルを巻き込まない)
   3. `git commit -F <メッセージのファイル>`
   - `Refs: #<Issue番号>` を必ず入れる

4. **push**: Claude は、push の前に、次の「push の前の脆弱性の審査」を行う。審査が済んでから、`git push -u origin <ブランチ名>` を単独のコマンドとして実行する。
   この手順4の形で push するときは、PR を作ったあとのコミットを push するときも含めて、いつも審査を先に行う。

   **push の前の脆弱性の審査**: Claude は、所有者に尋ねずに、`vuln-review` のスキルの「自分のブランチを審査する」に従って審査する。
   Claude は、`/verify-all` と3つのスクリプトと `/code-review` の指摘への直しが終わり、直しをコミットしてから審査を始める。
   先に審査をすると、あとの直しでコードが変わり、審査をやり直すことになるためである。
   審査をせずに push しても、アプリのコードを変えたブランチでは、`.claude/hooks/check-vuln-review-before-push.sh` が push を止める。
   - `start` が `not-needed` を返したときは、アプリのコードが変わっていないので、Claude は、審査をせずに push する。このときは、PR に記録を付けない
   - `start` が `recorded` を返したときと、`finish` が `recorded` を返したときは、審査の記録がこの PC にある。
     このブランチに開いた PR があれば、Claude は、push の前に `bash .claude/scripts/vuln-review/vuln-review.sh attach <PR番号>` を単独のコマンドとして実行してから push する。
     push で検査 `vuln-review` が動いたときに、今のコードに合う記録が PR にもう付いているようにするためである。
     開いた PR が無ければ、Claude は push し、手順5で PR を作った直後に記録を付ける
   - `finish` が `incomplete` を返したときは、Claude は、`vuln-review` のスキルのとおりに進める。審査役が Fable の系統で動かなかったとき(Fable が使用量の上限に達したときなど)は、`start` からやり直し、Opus の審査役で審査し直す
   - `start` が `not-ready` `busy` `limit` を返したとき、Opus の審査役でも `finish` が `incomplete` を返したときと、ほかの理由で `incomplete` を返したとき、指摘が残って直せないとき、`vuln-review.sh` が終了コード2で終わったときは、Claude は push をしない。
     Claude は、`vuln-review` のスキルのとおりに、足りないことか、残った指摘と直せなかった理由か、審査が動かなかった理由を、会話の相手に示して出荷を止める

   commit と push は、上の形から変えない。`-q` などのオプションを足さない、`cd` や `git log` や
   `| tail` を `&&` `;` `|` でつながない、`-m` やヒアドキュメントでメッセージを渡さない。
   この形は `.claude/settings.json` の許可ルールにそのまま当たり、auto mode の判定に回らない。
   形がずれると判定に回り、ゲート設定(`.github/` `.claude/`)を含む変更は止められることがある。
   形は `.claude/hooks/protect-main.sh` が実行前に確かめ、外れていれば止めて正しい形を案内する
   (mainへのcommit/pushと強制pushも止める)。結果を確かめたいときは、`git log --oneline -1` を
   別のコマンドとして実行する。リモートのブランチの削除(`git push origin --delete`)も止まるので、
   削除が要るときは人間に依頼する。

5. **PR作成**: `gh pr create` で作成する。PR本文に必ず含めるもの:
   - `Refs: #<Issue番号>`
   - `Closes #<Issue番号>`(例外なく必須。マージ時にGitHubがIssueを自動で閉じる。GitHubが閉じなかったときは仕組みが閉じる)
   - Lane A(spec駆動)の場合: `Spec: .kiro/specs/<feature>`(size-checkがこの行で判定する)
   - テストのアサーションを意図的に変更した場合: `Test-Change-Justification: <理由>`。
     本文を書く前に、変えた・消したアサーションの行(テストのファイルを消した場合も含む)があるかを差分で確かめ、あれば `gh pr create` の時点の本文に書く。
     あとから `gh pr edit` で足すと、所有者の承認のあとに pull_request の検査をやり直しても、やり直しは PR を作ったときの本文を読むので、escape-hatch がまた落ちる。
     あとから足すしかないときは、承認の前に、PR を閉じて開き直すよう所有者に頼む
   - 変更概要・検証結果(verifyのReport)
   - `## /code-review の結果` の節: 手順1の「出荷の前の審査」の段で scratchpad の `code-review-result.md` に書いた中身を写す

   分けた部分のIssue(サブIssue)のPRでは、`Refs:` と `Closes` にサブIssueの番号を書き、元のIssue(親)の番号は書かない。
   close-linked-issues は元のIssueに「`Refs:` だけ」の知らせを出さない。
   元のIssueは、サブIssueがすべて閉じたときに仕組みが閉じる。

   更新した spec(spec.json に `additional_issues` がある)のPRでは、本文に
   「このPRが実装するのは `(#N)` の印の付いた項目です。印の無い項目と `(PR #… で変更済み)` の印の項目は以前のPRで実装済みです」と書き、
   `Refs:` と `Closes` には追加のIssueの番号を書く。

   spec 無しのPR(本文に `Spec:` の行が無いPR)では、本文に `## AIが決めたこと` の節を必ず置く。
   節は、`/start` の「観点2と観点3の当てはめ方」で控えた作り方と材料と、実装の途中で決めたことをもとに書く。
   節の形は次のとおりにし、行は決めたことの種類に合わせて次の3種から選ぶ。

   ```markdown
   ## AIが決めたこと

   - 作り方: <選んだ作り方>。選ばなかった作り方: <作り方>。選ばなかった理由: <理由>。どの作り方でも、<所有者や利用者から見える結果の文>
   - 補った動き: <Issueの本文に無かった見える動き>。決めた材料: <今の動きのまま | Issueの目的の節「<節の名前>」 | <既存の文書のファイル>:<行> | Issueの「決めた方式」に書いた所有者の答え>
   - 食い違う spec: `.kiro/specs/<feature>/<requirements.md か design.md>` <要件の番号か節の見出し>。<spec に書かれた動き> を <このPRで変えた動き> に変えた
   ```

   - 決めたことが1つも無ければ、節の中身を「無し」の1行にする
   - 「食い違う spec:」の行は、承認済みの spec の要件か設計に書かれた、所有者や利用者から見える動きを変えたときだけ書く。
     この行があるときは、節の中身を「無し」にしない
   - 「食い違う spec:」の行は、`- 食い違う spec: ` のあとに `` `.kiro/specs/ `` が続く形から変えない。
     spec を更新するときに、kiro-spec-requirements と kiro-spec-design がこの形でマージ済みのPRの本文を検索するためである

   対応するIssue(Refs: #<Issue番号>)に `pre-merge-check` ラベルが付いているかを、PRを作る前に確かめる。
   付いている場合は、`gh pr create` に `--label pre-merge-check` を付け、PRの作成と同時に同じラベルを付ける。
   PRを作った後からラベルを付ける形にしない。仕組みがPRの作成の直後にauto-mergeを予約するため、
   後から付けると、付くまでの間は保留が効かない。
   このラベルのPRは、所有者がローカル確認してApproveするまで pre-merge-check チェックが赤のままになる。

   PRを作ったら、`gh pr view --json number -q .number` を単独のコマンドとして実行し、いまのブランチのPRの番号を得る。
   以降の手順の `<PR番号>` には、この番号を使う。ほかのPRの番号を使わない(並行して動くほかのセッションのPRを扱わないため)。

   手順4の脆弱性の審査で審査の記録ができていたときは、Claude は、PR の番号を得た直後に、
   `bash .claude/scripts/vuln-review/vuln-review.sh attach <PR番号>` を単独のコマンドとして実行し、PR のコメントに記録を付ける。
   検査 `vuln-review` は、PR のコメントの記録だけを読むので、記録を付けるまで赤のままになるためである。
   `attach` が終了コード2で終わったときは、記録は PC に残っているので、Claude は審査をやり直さずに `attach` だけをやり直す

6. **auto-mergeの予約の確認**: auto-mergeは仕組みが予約する。AIは `gh pr merge` で予約の操作をしない。
   はじめに、`gh pr view <PR番号> --json mergeStateStatus --jq .mergeStateStatus` を単独のコマンドとして実行する。
   `DIRTY`(PRが main と衝突している)なら、予約の確認を飛ばして手順7の1に進む。
   衝突しているPRでは仕組みのワークフローが起動しないので、予約が付かないためである。
   予約は、手順7の手元での取り込みのあとの push で、仕組みが付ける。
   `DIRTY` でなければ、予約されたことを次のコマンドで確かめる(`true` なら予約済み)。
   `gh pr view <PR番号> --json autoMergeRequest --jq '.autoMergeRequest != null'`
   - PRの作成の直後はまだ付いていないことがある(ワークフローが動くまで1分ほど)。`false` のときは少し待って確かめ直す
   - 数分たっても付かないとき、またはPRに予約の失敗を知らせるコメントが付いたときは、
     自分で予約の操作をせず、その旨を報告する(手順7のCI監視は続ける)

7. **CI監視**: PRがマージされたことを確かめるまで見届ける。見届けの途中で、PRのブランチが main と衝突しているか、
   検査が通ったあとで main の最新を含んでいなければ、main を取り込む。下の1から順に進め、コマンドはどれも単独のコマンドとして実行する。
   状態は覚えておかず、3のたびに読み直す。ただし、60秒待って読み直した回数だけは数える。

   60秒待つときは、Claude Code の待ちの道具(Monitor など)で待つ。Bash の前で動かす `sleep` は止められるので使わない。

   見届けを続ける状態のまま返答を終えようとすると、`.claude/hooks/check-ship-watch-before-stop.sh` が返答の終わりを止める。
   止める状態は、4の判定の2(衝突)と9(マージの途中)と、1でマージされたのに集計がまだ出ていないときと、
   4(結果が出ていない検査)なのに検査の結果を待つコマンド(`.claude/scripts/ship/wait-checks.sh`)が動いていないときと、
   5(所有者の承認待ち)なのに承認を待つコマンド(`.claude/scripts/ship/wait-approval.sh`)が動いていないときである。
   待つコマンドが動いているかは、コマンドが読み直しのたびに `.claude/.state/ship-watch/` に書く時刻が5分以内かで見分ける。
   止められたら、フックの文を読み、1から見届けを続ける。所有者がチャットで見届けをやめるよう書いたときは、そのことを書いて返答を終える。
   フックは同じ状態では1回だけ止めるので、2回目は返答を終えられる。

   1. **衝突の確かめ**: `gh pr view <PR番号> --json mergeStateStatus --jq .mergeStateStatus` を実行する。
      - `DIRTY`(main と衝突している)なら、検査の結果を待たずに、5の「手元での取り込み」に進む。
        衝突しているPRでは GitHub が必須の検査を起動しないので、検査の結果が出る時点が来ないためである
      - `UNKNOWN`(GitHub がまだ計算していない)なら、60秒待って読み直す
      - それ以外なら2に進む
   2. **検査の見届け**: 必須の検査の結果がすべて出るのを、次の順に待つ。この間は、ブランチを合わせる操作をしない。
      1. `bash .claude/scripts/ship/wait-checks.sh <PR番号>` を、Bash の `run_in_background` で動かす。
         このコマンドは、60秒ごとに PR と必須の検査を読み直し、PR がマージされたか閉じられたとき、必須の検査の結果がすべて出たとき
         (赤の検査があるときも含む)、必須の検査がまだ1つも報告されていないときに、何が起きたかを1行出して終わる。待つ時間の上限は無い。
         `gh pr checks --watch` で待たないのは、マージのあとも GitHub に「実行中」のまま残る検査があると、
         `--watch` が終わらず、マージに気づけないためである(PR #958 の `size-check` で起きた)
      2. 検査の結果を待っていることを報告して、返答を終える。Claude は、検査が終わったらチャットに書くよう所有者に頼まない。
         コマンドが終わると Claude が呼び戻されるので、所有者がチャットに何も書かなくても、続きが始まるためである
      3. 呼び戻されたら、コマンドの出力の1行を読み、次のとおり進む
         - 「マージされた」「閉じられた」「結果がすべて出た」: 3に進む
         - 「まだ1つも報告されていない」: 60秒待って1に戻る
           (push の直後に衝突して GitHub が検査を起動しないときに、1の `DIRTY` の判定で拾うため)
         - 「続けて5回読めなかった」: 60秒待ってから、1のコマンドを動かし直す

      このコマンドが動いている間に、フックに返答の終わりを止められたときや、所有者のチャットへの返答を終えるときは、
      コマンドを動かし直さない。同じ PR の検査を待つコマンドが2つ動き、呼び戻しが2回来るためである
   3. **状態の読み取り**: 次の4つを、それぞれ単独のコマンドとして順に実行する。
      1. `gh pr view <PR番号> --json state,mergeStateStatus,reviewDecision,autoMergeRequest,headRefName`
      2. `gh pr checks <PR番号> --required --json name,bucket`(`bucket` が `pass` `skipping` なら通った、
         `fail` `cancel` なら赤、`pending` なら結果が出ていない)
      3. `git fetch origin`
      4. `git log --oneline origin/<headRefName>..origin/main`(1行でも出れば、PRのブランチは main の最新を含んでいない)

      ブランチが古いかどうかを `mergeStateStatus` で読まないのは、承認待ちなどほかの理由があると `BLOCKED` になり、
      古いことが読めないためである。
   4. **判定**: 3で読んだ状態を次の順に当て、最初に当たったものに従う。判定には必須の検査だけを使う。
      1. `state` が `MERGED`: PR の本文の行頭に `Closes #<N>` があれば、usage-report のスキルの『マージを見届けたとき』の手順で集計を裏で始めてから、集計の終わりを待たずに見届けを終える
      2. `mergeStateStatus` が `DIRTY`: 5の「手元での取り込み」に進む
      3. `git log` が1行以上を出し、承認待ちのゲートの検査(5の `approval_gated: true` の検査)のほかの必須の検査がすべて通っていて、
         `escape-hatch` の結果が出ている(`bucket` が `pending` でない。赤でもよい):
         5の「サーバーでの取り込み」に進む。
         検査が通る前に取り込まないのは、取り込むと検査が最初からやり直しになり、赤の検査や結果が出ていない検査のやり直しが
         無駄になるためである(仕組みの `update-pr-branches.yaml` も同じ条件で取り込む)。
         承認待ちより先に取り込むのは、承認のあとに取り込むと承認が外れ、所有者が承認し直すことになるためである
      4. 必須の検査に結果が出ていないもの(`bucket` が `pending`)がある: 2に戻る。
         読み直しの間に main が進み、仕組みがブランチを合わせて検査がやり直されたときに当たる
      5. 所有者の承認を待っている: `reviewDecision` が `REVIEW_REQUIRED` のとき(CODEOWNERS の承認待ちを含む)、
         または承認待ちのゲートの検査が赤のとき。承認待ちのゲートの検査は、`.github/audit/required-checks.json` で
         `approval_gated: true` の検査(今は `escape-hatch` `size-check` `dependency-gate` `pre-merge-check` `dependency-cooldown`)である。
         spec 無しのPRの `size-check` の赤は、所有者が最新のコミットを承認すると緑になる(#975)。
         `dependency-cooldown` の赤は、下の「`dependency-cooldown` の赤の見分け」で記録のコメントがあると分かったときだけ、
         承認待ちのゲートの赤に数える。
         この項に当たるのは、承認待ちのゲートのほかに必須の検査の赤が無いときに限る。
         ほかに赤があれば、この項を飛ばして6に進む。当たったら、Claude は次の順に行い、見届けを続ける。
         1. PRに `pre-merge-check` ラベルが付いていれば、手順8で所有者が確かめる画面を用意する
         2. `bash .claude/scripts/ship/wait-approval.sh <PR番号>` を、Bash の `run_in_background` で動かす。
            このコマンドは、PR が承認されたとき、ほかのレビューかコメントが付いたとき、head が変わったとき、
            マージされたか閉じられたときに、何が起きたかを1行出して終わる。待つ時間の上限は無い
         3. 承認を待っていることを報告して、返答を終える。Claude は、承認したらチャットに書くよう所有者に頼まない。
            コマンドが終わると Claude が呼び戻されるので、所有者がチャットに何も書かなくても、続きが始まるためである
         4. 呼び戻されたら、コマンドの出力の1行を読み、1から見届けを続ける。コメントが付いたときは、
            `gh pr view <PR番号> --comments` で読んで答える。続けて5回 PR を読めずにコマンドが終わったときは、
            60秒待ってから2のコマンドを動かし直す

         この項を6より先に置くのは、承認待ちのゲートの赤を、コードを直して通そうとしないためである
      6. 必須の検査に赤がある: 修正して手順4の形でpushし、1に戻る。
         `codeql-complete` が赤のときは、下の「`codeql-complete` の赤の扱い」に従う。
         `vuln-review` が赤のときは、下の「`vuln-review` の赤の扱い」に従う
      7. 所有者に提案して答えを待っている(ゲートの設定の変更、コンテナの脆弱性の抑制の追加など):
         状態を報告して見届けを終える
      8. 必須の検査がすべて通り、`autoMergeRequest` が `null`: 自動マージの予約が付いていない。
         自分で予約を付けず、状態を報告して見届けを終える
      9. それ以外(予約があり、必須の検査がすべて通り、ブランチが最新): マージの途中なので、60秒待って3に戻る
   5. **取り込み**:
      - **サーバーでの取り込み**(衝突していないとき): 次の3つを、それぞれ単独のコマンドとして順に実行する。
        1. `gh pr view <PR番号> --json headRefOid --jq .headRefOid` で、取り込みの前の head を読む
        2. `gh pr update-branch <PR番号>`
        3. `gh pr view <PR番号> --json headRefOid --jq .headRefOid` で、取り込みのあとの head を読む

        GitHub がサーバーで main を取り込み、PRの検査がやり直される。手元で push しないので、手元の `/verify-all` は通さない。
        衝突していないPRを手元で取り込まない。
        - head が進んだら、2に戻る
        - head が進んでいなければ、60秒待って head を読み直す
        - `gh pr update-branch` が衝突で失敗したら、下の「手元での取り込み」に進む
        - `gh pr update-branch` が衝突のほかの理由で失敗したら、60秒待ってやり直す
      - **手元での取り込み**(衝突しているとき): `git fetch origin` と `git merge origin/main` を、それぞれ単独のコマンドとして順に実行する。
        衝突が出たら解消し、`/verify-all` を通してから、次の3つを、それぞれ単独のコマンドとして順に実行してマージを完了する。
        1. `git rev-parse --git-path MERGE_MSG` でマージのメッセージのファイルのパスを得る
           (worktree の作業フォルダと本体フォルダとでパスが違うため、パスを決め打ちしない)
        2. `git add <解消したファイル>`
        3. `git commit -F <手順1で得たパス>`(手順3と同じく、コマンドの置き換え `$(...)` でパスを渡さない)

        衝突が出ずにマージが完了したときも、`/verify-all` を通す。`/verify-all` が通らなければ push しない。
        最後に、手順4の形で push し、1に戻る
   6. **見届けを終えるとき**: 報告に、終えた理由と、3で読んだ `mergeStateStatus` を「Report」の節の言い換えで日本語の文にしたものと、
      ブランチが main の最新を含んでいるかどうかを添える

   **手元での push が拒まれたとき**: 手元で push する場面(5の手元での取り込みで衝突を直したとき、4の6で赤を直したとき)で、
   サーバーでの取り込みやワークフローによってリモートのブランチが進んでいて push が拒まれたら、
   `git fetch origin` と `git merge origin/<ブランチ名>` を、それぞれ単独のコマンドとして順に実行してリモートのPRブランチを取り込む。
   衝突が出たら、5の「手元での取り込み」と同じく解消し、`git rev-parse --git-path MERGE_MSG` でパスを得て、
   `git add <解消したファイル>` と `git commit -F <得たパス>` を、それぞれ単独のコマンドとして順に実行してマージを完了する。
   衝突が出たときも出なかったときも、`/verify-all` を通してから手順4の形で push し直す。`/verify-all` が通らなければ push しない。

   **同じ失敗が3回続いたとき**: 次のどれかが3回続いたら、CLAUDE.md の「同一の失敗が3回続いたら停止」に当たるとして、
   PRの状態を報告して見届けを終える。見届けを終える前に、`bash .claude/scripts/usage/usage.sh mark same-failure` を1回呼ぶ。
   このコマンドは、集計に入れる印を残す。このコマンドが失敗しても、手順を続ける。
   - 1の `UNKNOWN` と、4の9(それ以外)で、60秒待って読み直しても状態が変わらない。
     予約があり検査がすべて通っていれば、GitHub は通常1分ほどでマージするので、3分たってもマージされないのは何かが止まっているときである
   - 2で、60秒待って1に戻っても、検査がまだ1つも報告されていない
   - 5のサーバーでの取り込みで、取り込みのあとに読み直しても head が進んでいない
   - 5のサーバーでの取り込みで、`gh pr update-branch` が衝突のほかの理由で失敗する
   - 5の手元での取り込みで、衝突を直したあとの `/verify-all` が同じ理由で通らない
   - 手元での push が拒まれる
   - 下の「`codeql-complete` の赤の扱い」で、`codeql-complete` が判定不能で赤になる(最初の赤を1回目に数える)

   **`dependency-cooldown` の赤の見分け**: 4の判定で `dependency-cooldown` が赤のとき、Claude は、4の5に当てる前に、
   次のコマンドを単独のコマンドとして実行し、PR に記録のコメントがあるかを見分ける。
   記録のコメントは、`github-actions[bot]` が書き、本文に目印 `<!-- cooldown-exception-record kind=exception` を含むコメントである。

   ```bash
   gh api --paginate repos/{owner}/{repo}/issues/<PR番号>/comments --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | contains("<!-- cooldown-exception-record kind=exception"))) | .id'
   ```

   `gh` の `--jq` は `gh` に組み込まれているので、このコマンドは jq の無い PC でも動く。
   Claude は、`record-cooldown-exception.sh` を手元で動かさない。このスクリプトが使う `lib-notice-comment.sh` は、jq が無いと失敗するためである。
   - **1行でも出た**: 記録のコメントがある。所有者が承認すれば緑になる赤なので、Claude は承認待ちのゲートの赤に数え、4の5に従う
   - **何も出ずに終了コード 0 で終わった**: 記録のコメントが無い。72時間経っていない版で止めた赤で、所有者が承認しても緑にならないので、
     Claude は `dependency-cooldown` の赤について所有者に承認を求めない。
     承認待ちのゲートの検査のほかに必須の検査の赤があれば、Claude は先に4の6でその赤を直す。
     承認待ちのゲートの検査の赤は、所有者の承認でしか緑にならないので、Claude は直そうとしない。
     記録のコメントが無い `dependency-cooldown` の赤と、承認待ちのゲートの検査の赤だけが残ったら、Claude は次の3つを順に行い、見届けを終える。
     ほかの承認待ちのゲートの検査も赤のときは、Claude は、報告の「人間の承認」の行に、承認も待っていることを書く
     1. `gh pr checks <PR番号> --required --json name,link` で `dependency-cooldown` の `link` を読み、
        URL の `/actions/runs/<実行の番号>/` から実行の番号を取る
     2. `gh run view <実行の番号> --log-failed` で、`72時間の待ちで止めた部品:` を含む行を読む。
        スクリプトは `::error::` の行として出すが、ログでは行の頭が `##[error]` になっている。
        1つの行が、止めた部品1つの名前と版と理由と入るようになる時刻を持つ
     3. 止めた部品ごとに、名前と版と理由と入るようになる時刻を報告に書く。入るようになる時刻が「入らない」の部品は、
        悪意のある部品の一覧に載った版なので、マージしてはいけないことを書く。
        `72時間の待ちで止めた部品:` を含む行が1つも無いときは、`dependency-cooldown` は止めた部品を判定する前に赤で終わっている。
        外部のサービスに問い合わせられなかったときなどで、時刻を待たずに再実行すれば通ることがある。
        このとき、Claude は72時間の待ちに数えない。Claude は、ログの `##[error]` で始まる行をすべて報告に書き、
        見届けを終えた理由を「dependency-cooldown が止めた部品を出さずに赤で終わった」にする
   - **0 以外の終了コードで終わった**: 記録のコメントを読めなかった。Claude は承認待ちに数えない。
     Claude は、記録のコメントを読めなかったことを報告に書いて、見届けを終える

   **`vuln-review` の赤の扱い**: 4の6で `vuln-review` が赤のとき、PR のコメントに、PR の今のコードに合う審査の記録が無い。
   Claude は、所有者に尋ねずに、次の順に進む。`vuln-review` の赤の文は、審査の記録が無いことと合わないことだけを示し、指摘の中身を示さない。
   1. Claude は、`bash .claude/scripts/vuln-review/vuln-review.sh attach <PR番号>` を単独のコマンドとして実行し、記録を付け直す
      - `attached` を返したら、Claude は手順7の2の検査の見届けに戻る。記録のコメントが書かれると、検査を動かし直すワークフロー(`rerun-vuln-review.yaml`)が `vuln-review` を動かし直す
      - `missing` を返したら、この PC に、この PR の記録が無い。Claude は、`vuln-review` のスキルの「自分のブランチを審査する」のとおりに審査し、記録ができたら `attach` を呼んで手順7の2の検査の見届けに戻る
   2. 1で記録を付け直したあとも `vuln-review` が赤のときは、Claude は、この PC の記録が PR の今のコードに合うかを、次の順に確かめる
      1. Claude は、`git fetch origin` と `git merge origin/<ブランチ名>` を、それぞれ単独のコマンドとして順に実行し、手元のブランチを PR の今のコミットに合わせる。
         `start` は手元のブランチを調べるので、サーバーで main を取り込んだあと(5の「サーバーでの取り込み」と、仕組みの `update-pr-branches.yaml`)に合わせないと、PR の今のコードに合わない記録を「合う」と判定するためである
      2. Claude は、`bash .claude/scripts/vuln-review/vuln-review.sh start <ブランチ名>` を単独のコマンドとして実行し、返った語ごとに次のとおり進む
         - `start` が `recorded` 以外を返したら、この PC の記録は使えない。`ready` は、記録が PR の今のコードに合わないときで、main を取り込んで、審査した分かれ目が変わったときなどに当たる。
           Claude は、`vuln-review` のスキルの「自分のブランチを審査する」のとおりに、`start` が返した語から審査を続け、記録ができたら `attach` を呼んで手順7の2の検査の見届けに戻る
         - `start` が `recorded` を返したら、記録は合うので、`rerun-vuln-review.yaml` が `vuln-review` を動かし直せていない。
           前の実行が失敗したあとに同じ記録でコメントを書き直しても、本文が変わらないので、`rerun-vuln-review.yaml` がもう一度動くとは限らない。
           そのため、Claude は、この PR の最後の失敗した実行を、次の順に探して動かし直す。
           1. Claude は、`gh run list --workflow rerun-vuln-review.yaml --status failure --limit 20 --json databaseId,createdAt` を単独のコマンドとして実行し、新しい順に並んだ実行の `databaseId` を読む。
              `rerun-vuln-review.yaml` はどの PR のコメントでも main で動くので、一覧には、並行して動くほかの会話の PR の実行も並ぶ
           2. Claude は、新しい実行から順に、`gh run view <databaseId> --log` を単独のコマンドとして実行し、手順の始めに出る `env:` の欄の `PR_NUMBER:` の行が `<PR番号>` と同じかを読む。
              Claude は、同じだった最初の実行を、この PR の最後の失敗した実行とする。ほかの PR の実行を動かし直さない
           3. Claude は、`gh run rerun <databaseId> --failed` を単独のコマンドとして実行してその実行を動かし直し、手順7の2の検査の見届けに戻る。
              `rerun-vuln-review.sh` は、動かし直した時点の PR の今のコミットを読み直すので、記録を付け直す前の実行を動かし直してよい
           4. 20件の中にこの PR の失敗した実行が無いときと、動かし直した実行も失敗で終わったときは、Claude は、`vuln-review` が赤のままであることと、`attach` の結果と、読んだ実行の番号を報告に書いて見届けを終える
   3. Claude は、`vuln-review` の赤を、検査の設定を変えて通そうとしない。CI の中の Claude に審査をさせる方法も無い

   **`codeql-complete` の赤の扱い**: 4の6で `codeql-complete` が赤のとき、Claude は、次の2つを単独のコマンドとして順に実行し、赤の理由を読む。
   1. `gh pr checks <PR番号> --required --json name,link` で `codeql-complete` の `link` を読み、
      URL の `/actions/runs/<実行の番号>/` から実行の番号を取る
   2. `gh run view <実行の番号> --log-failed` で、失敗したステップの出力を読む

   - **「重さが中以上の CodeQL の警告が <数> 件あります」の行がある**: PR が警告を持ち込んだ。その行の前の行が、警告の番号と重さを1行に1つずつ持つ。
     Claude は、警告ごとに `gh api repos/{owner}/{repo}/code-scanning/alerts/<番号>` で、警告の場所と規則と説明を読む。
     PR の注記は、警告の場所が PR の差分の外にあると出ないので、Claude は注記に頼らない。
     Claude は、脆弱性を直すコードを同じ PR に足し、手順4の形で push して手順7の1に戻る
   - **読んだ警告を、Claude が誤検知だと判断した**: Claude は、PR を止めたまま、警告の番号と場所と理由を Claude Code の会話の返事に書いて会話の相手に示し、4の7に進む。
     Claude は、その理由を、PR の本文とコメント、Issue の本文とコメント、コミットのメッセージのような、誰でも読める場所に書かない。
     まだ直していない脆弱性の場所と中身が、攻撃の手がかりとして公開されるためである。
     会話の相手が所有者でないときは、Claude は、同じ返事に、会話の相手が所有者へ警告の却下を頼むことと、頼むときに誰でも読める場所を使わないことを書く。
     所有者が却下すると、`codeql-recheck.yaml` が10分ほどで `codeql-complete` を動かし直す
   - **「判定不能」を含む行がある**: `check-codeql-pr-alerts.sh` が、警告の一覧を API で読めなかった。
     Claude は `gh run rerun <実行の番号> --failed` で失敗したジョブを動かし直し、手順7の1に戻る。
     Claude は、最初の判定不能の赤を1回目に数え、上の「同じ失敗が3回続いたとき」の数に入れる
   - **上のどれにも当たらない**: 診断のジョブか、`codeql-complete` の中の段が、ほかの理由で失敗した。
     たとえば、言語を見つけるジョブか、診断するジョブか、結果を送るジョブか、`codeql-complete` の中のテストが失敗したときや、
     `check-codeql-pr-alerts.sh` が CODEOWNERS から所有者を読めなかったときである。
     Claude は、ほかの赤と同じく、失敗したステップの出力から原因を読み、4の6のとおりに直す

   Claude は、CodeQL の警告を却下しない。却下は所有者だけが行う。
   Claude は、診断の結果を自分で送る API(`code-scanning/sarifs`)と、検査の結果を作る API(`check-runs` への POST)と、
   コードスキャンの解析を消す API(`code-scanning/analyses` への DELETE)を呼ばない。
   これらの API を呼ぶと、警告を数える `codeql-complete` の結論を偽れるためである

   見届けを終えたあとは、`/ship-it` は自分では動かない。所有者が会話で再実行を頼んだら、
   Claude は `gh run rerun <実行の番号> --failed` で失敗したジョブを再実行し、手順7の1から見届けを続ける。

8. **所有者が確かめる画面の用意**: `pre-merge-check` ラベルの付いたPRで、手順7の4の5に当たったときに行う。
   ラベルは `gh pr view <PR番号> --json labels --jq '[.labels[].name] | index("pre-merge-check") != null'` で確かめる(`true` なら付いている)。
   承認を待つ検査のほかの必須の検査がすべて通ってから用意するのは、所有者が確かめたあとにコミットが積まれると、承認し直しになるためである。
   1. `/verify-ui` の手順1のとおりに、`ui.sh start` で開発サーバを起動する。起動できなかったときの扱いも `/verify-ui` の「順番待ちと検査できないとき」に従い、
      起動できなかったことと理由を所有者に報告して見届けを終える
   2. Claude Code のデスクトップアプリの中のブラウザが使えるときは、`ui.sh` が出した「所有者が開く URL」(`localhost`)をそのブラウザで開き、
      変更した画面へ移っておく。中のブラウザが使えないとき(ターミナルの Claude Code など)は、その URL をチャットに書く
   3. 確かめる内容と手順をチャットに書く。手順には、PRの変更とIssueの「どうなれば解決か」をもとに、開く画面、押す場所と入れる値、
      うまくいったときに見えるもの、うまくいかなかったときにすることを書く。手順の最後には、確かめ終わって問題が無ければ PR を承認することと、
      問題があればPRのコメントかチャットに書くことを書く。書き方は `.kiro/settings/rules/owner-writing.md` に従う
   4. 開発サーバは、所有者が確かめ終わるまで動かしておく。動かしている間は画面確認の枠が埋まり、ほかのセッションの品質チェックと画面確認は順番待ちになる
   5. 承認を待つコマンドの出力で PR が承認されたと分かったとき、または所有者が確かめ終わったことをチャットに書いたときは、
      `bash .claude/scripts/parallel/ui.sh stop` で開発サーバを止める
   6. 所有者が問題を見つけたときは、コードを直す前に `ui.sh stop` で開発サーバを止める(`/verify-ui` の手順6と同じ理由)。
      直したら、手順1からこの手順で出荷し直す。手順7の4の5に当たったら、この手順8で画面を用意し直す

## Rules

- verify全PASSまでpushしない。手順7でPRが main と衝突していないときは、`gh pr update-branch` でサーバーで main を取り込み、手元で push しない
- アプリのコードを変えたブランチは、手順4の脆弱性の審査で記録ができるまで push しない。指摘の中身も、指摘があったことも、PR の本文とコメントとコミットのメッセージに書かない(`vuln-review` のスキルの「書いてはいけないこと」)
- 1つのPRに複数の関心事を混ぜない
- マイグレーション・依存追加・ゲート設定変更を含む場合と、spec 無しで実装の差分が200行を超える場合は、PR本文冒頭に「人間承認が必要な変更」として明記する
- `Refs: #<Issue番号>` は `Closes` と併記しても消さない。Issue ごとの作業の集計(`report.pl` と `usage.sh`)と `close-linked-issues.sh` が、この行で PR と Issue を結ぶため

## Report

```
出荷の結果:
- /verify-all による品質チェックの全体: 通った
- /code-review: <重さ low で動かし、指摘 N 件のうち M 件を直した、または開いた PR があるので動かさなかった>
- ブランチ: <ブランチ名>
- コミット: <コミットハッシュ> <コミットメッセージの1行目>
- PR: <PR の URL>
- 自動マージの予約: <Auto Merge のワークフローが予約したことを確かめた、または予約が付いていない>
- 予約が付いていないときに確かめたこと: <確かめた結果と、予約の失敗の知らせが届いたかどうか>
- PR の検査: <見届けた結果>
- 人間の承認: <承認を待っている。承認されたら AI が見届けを続ける、承認された、または承認は要らない>
- 所有者が確かめる画面: <開発サーバを起動して画面を開いた、または起動できなかった>
- マージ: <マージされた、承認を待つコマンドを裏で動かして承認を待っている、または見届けを終えた>
- 見届けを終えた理由: <提案の答え待ち、予約が無い、同じ失敗が3回続いた、72時間の待ち、記録のコメントを読めなかった、dependency-cooldown が止めた部品を出さずに赤で終わった、のどれか>
- 72時間の待ちで止めた部品: <部品ごとに、名前と版と理由と入るようになる時刻>
- dependency-cooldown のログのエラーの行: <ログの ##[error] で始まる行のすべて>
- 見届けを終えたときの PR の状態: <mergeStateStatus の値を、下の言い換えで日本語にした文>。ブランチは main の最新を<含んでいる、または含んでいない>
- Issue: PR の本文に Closes #<Issue番号> を書いた。マージすると GitHub が Issue を閉じる。GitHub が閉じなかったときは、Close Linked Issues のワークフローが閉じる
```

Claude は、「予約が付いていないときに確かめたこと」の行を、予約が付いていないときだけ書く。Claude は、「見届けを終えた理由」と「見届けを終えたときの PR の状態」の行を、マージされずに見届けを終えたときだけ書く。Claude は、「72時間の待ちで止めた部品」の行を、見届けを終えた理由が「72時間の待ち」のときだけ書く。Claude は、「dependency-cooldown のログのエラーの行」の行を、見届けを終えた理由が「dependency-cooldown が止めた部品を出さずに赤で終わった」のときだけ書く。Claude は、「所有者が確かめる画面」の行を、手順8を行ったときだけ書き、報告のあとに手順8の3の内容と手順を続ける。

Claude は、作業の終わりの報告で次の Issue の作業を案内するときは、新しいセッションで打つ `/start #<番号>` だけを案内する。次の Issue には、同じ spec の残りのタスクと、分けた部分の Issue も含める。Claude は、この会話で続けて打つコマンド(`/clear`、`/kiro-impl`、spec の各段階のコマンドなど)を案内しない。出荷した作業のやり取りが次の作業の会話に残ると、次の作業の Claude が古いやり取りを前提にして動くためである。次の作業に要ることは、Issue の本文と spec.json と tasks.md に残っており、`/start` がそこから読み直す。

PR がマージされたことを報告するとき、PR の本文に `Spec: .kiro/specs/<feature>` の行があり、その spec の tasks.md に `- [ ]` のタスクが1つでも残っていれば、Claude は、報告のあとに次のとおり続きを案内する。

- Claude は、その spec の spec.json の `issue` と `additional_issues` の Issue のうち、開いている Issue を探す。開いているかどうかは `gh issue view <番号> --json state` で読む
- 開いている Issue があれば、Claude は、次の形で案内する。`<番号>` は、開いている Issue のうち最も小さい番号に置き換える。`/start` は、その番号から spec を見つけ、所有者が次に打つコマンドを示す

  ````
  続きを進めるときは、新しいセッションを開き、次のコマンドを打ってください。

  ```
  /start #<番号>
  ```
  ````

- 開いている Issue が無ければ、Claude は、残っているタスクの数と、その spec の Issue がすべて閉じていることを報告に書き、コマンドを案内しない。閉じた Issue には `/start` で着手できないためである
- Claude は、コマンドを、言語の名前を付けないコードブロックに書く。所有者が、コマンドを1回の操作でコピーできるようにするためである
- Claude は、この案内を、報告の本文に書く。返事の最後に出るまとめの文とボタン付きの質問には、コードブロックを書けないためである
- PR がまだマージされていないときと、tasks.md のタスクがすべて `- [x]` のときは、Claude はこの案内を書かない

Claude は、PR がマージされたことを報告するときも、報告のあとも、セッションのアーカイブと自動アーカイブを勧めない。Claude は、返事の最後に出るボタンにも、アーカイブのボタンを出さない。所有者は、マージのあとも、起票などのやり取りで同じセッションを使い続けるためである。

Claude は、`mergeStateStatus` の値を報告にそのまま書かず、次のとおり言い換える。言い換えは、GitHub の GraphQL API の `MergeStateStatus` の説明に合わせてある。

- `CLEAN` と `HAS_HOOKS`: マージできる状態です
- `UNSTABLE`: 必須でない検査が通っていませんが、マージできる状態です
- `BLOCKED`: ブランチの保護の設定に止められていて、マージできません。必須の検査か承認がまだ済んでいないときに、この状態になります
- `BEHIND`: main の最新の変更を取り込む必要があります
- `DIRTY`: main の変更とぶつかっていて、マージできません
- `DRAFT`: 下書きの PR なので、マージできません
- `UNKNOWN`: GitHub が、まだマージできるかどうかを判定していません

## 外の作業フォルダで作業しているときの手順

外の作業フォルダとは、会話の設定とフックを変えるために、gate-work のスキルの `gate-work.sh open` が作った worktree を指す。
外の作業フォルダで作業しているときは、会話の作業フォルダはブランチを取り出していない状態(detached HEAD)で、出荷する変更は外の作業フォルダにある。
会話の作業フォルダで上の Steps のコマンドをそのまま打つと、出荷する変更が検査にもコミットにも入らない。
そのため、Claude は、上の Steps の順番と判断の決まりを変えずに、コマンドだけを次の形に替える。

この節の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、会話の作業フォルダの最上位で、単独のコマンドとして呼ぶ。
この節の `<ブランチ>` は、`gate-work.sh git rev-parse --abbrev-ref HEAD` が出すブランチの名前である。Claude は、会話の作業フォルダで `git branch --show-current` を打たない。ブランチの名前が出ないためである。

1. **verify と push の前の3つのスクリプト**(Steps の手順1): Claude は、`/verify-all` を、`/verify-all` の「外の作業フォルダがあるときの動かし方」のとおりに動かす。続けて、Claude は、3つのスクリプトを次の形で動かす。

   - `gate-work.sh run .claude/scripts/ship/pre-push-ci-checks.sh`
   - `gate-work.sh run .claude/scripts/ship/pre-push-dependency-review.sh`
   - `gate-work.sh run .claude/scripts/ship/pre-push-dependency-cooldown.sh`

   消したものの名前の残りは、`git grep` の代わりに、Grep の道具に外の作業フォルダの絶対のパスを渡して探す。`gate-work.sh git` は `grep` を受け付けないためである。
2. **コミットと審査**(Steps の手順1の「出荷の前の審査」と手順3): Claude は、verify と3つのスクリプトが通ったあと、審査より先にコミットする。`/code-review` は会話の作業フォルダで動くので、外の作業フォルダのコミットしていない変更を見られないためである。
   1. Claude は、コミットメッセージを scratchpad のファイルに Write で書き、`gate-work.sh git add <ファイル>...` と `gate-work.sh commit -F <メッセージのファイル>` を順に呼ぶ
   2. Claude は、`git fetch origin main` を単独のコマンドとして打ち、Skill の道具で `code-review` を、引数 `low origin/main...<ブランチ>` で呼ぶ。すべての変更がコミットに入っているので、`plus uncommitted changes` を付けない
   3. 指摘を直したときは、Claude は、直しを外の作業フォルダのファイルに当て、verify と3つのスクリプトを流し直し、直しをコミットする
3. **脆弱性の審査と push と PR の作成**(Steps の手順4と手順5): Claude は、push の前に、Steps の手順4の「push の前の脆弱性の審査」を、`vuln-review.sh start <ブランチ>` の形で行う。会話の作業フォルダはブランチを取り出していないので、ブランチの名前を渡さないと、`start` が対象を決められないためである。
   審査が済んだら、Claude は、`gate-work.sh push` で push する。`gate-work.sh push` も、push の前に、審査の記録が今のコードに合うかを調べる。
   続けて、Claude は、会話の作業フォルダから、`gh pr create` に `--head <ブランチ>` を付けて PR を作る。PR の番号は、`gh pr view <ブランチ> --json number -q .number` で得る。`--head` とブランチの名前を省くと、`gh` がどのブランチの PR かを決められないためである。
   審査の記録ができていれば、Claude は、PR の番号を得た直後に `vuln-review.sh attach <PR番号>` を呼ぶ。
   PR を作ったあとのコミットでは、Claude は、コミット、`start <ブランチ>` からの審査、`attach <PR番号>`、`gate-work.sh push` の順に進める。
4. **手元での取り込み**(Steps の手順7の5と、手元での push が拒まれたとき): Claude は、`gate-work.sh git fetch origin` と `gate-work.sh git merge origin/main` を順に呼ぶ。手元での push が拒まれたときと、Steps の手順7の「`vuln-review` の赤の扱い」で手元のブランチを PR の今のコミットに合わせるときは、`origin/main` の代わりに `origin/<ブランチ>` を渡す。衝突が出たら、Claude は、次の順に進める。
   1. Claude は、外の作業フォルダのファイルを、絶対のパスに Edit で直し、1と同じ形で `/verify-all` を通す
   2. Claude は、`gate-work.sh git rev-parse --git-path MERGE_MSG` でマージのメッセージのファイルのパスを得る
   3. Claude は、`gate-work.sh git add <解消したファイル>...` と `gate-work.sh commit -F <得たパス>` を順に呼ぶ
5. **検査と承認を待つスクリプト**(Steps の手順7): Claude は、次の2つを、上の Steps と同じく Bash の `run_in_background` で動かす。
   - `gate-work.sh run .claude/scripts/ship/wait-checks.sh <PR番号>`
   - `gate-work.sh run .claude/scripts/ship/wait-approval.sh <PR番号>`

   所有者が確かめる画面を用意するとき(Steps の手順8)の `ui.sh` も、`gate-work.sh run .claude/scripts/parallel/ui.sh <引数>` で動かす。会話の作業フォルダで動かすと、変更の入っていない画面が開くためである。
6. **後片付け**: Claude は、PR が main に入ったことを確かめたあとに、`gate-work.sh close` を呼ぶ。PR が main に入る前に見届けを終えるときは、`gate-work.sh close` を呼ばない。赤の検査を直す作業が、外の作業フォルダに残っているためである。
