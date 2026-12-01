## サイクル1 往復1(2026-11-30)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- 「作るもの」「claude-auto-fix.yaml」「今の4つのきっかけ(Frontend Transitive Vulnerability Fix、Backend Vulnerability Fix、Audit Weekly、Scheduled Container Image Vulnerability Scan)と types completed」: .github/workflows/claude-auto-fix.yaml 31-38行 / 合っていた
- 「claude-auto-fix.yaml」「8つのワークフローの名前(CI Workflow、Guardrails、Dependency Gate、Pre-merge Check、Dependency Review、Terraform、Container Image Vulnerability Scan、CodeQL)」: 各ワークフローの name の行(ci.yaml、guardrails.yaml、dependency-gate.yaml、pre-merge-check.yaml、dependency-review.yaml、terraform-plan.yaml、container-scan.yaml、codeql.yaml)と .github/audit/required-checks.json / 合っていた
- 「claude-auto-fix.yaml」「dispatch ジョブと sweep ジョブは run-branch ジョブを needs に持つ」: claude-auto-fix.yaml 71行、118行 / 合っていた
- 「claude-auto-fix.yaml」「dispatch ジョブの今の if は、2つの vuln-fix の終わりでは結論が failure のときだけ動かす」: claude-auto-fix.yaml 72-75行 / 合っていた
- 「claude-auto-fix.yaml」「dispatch ジョブの今の権限」: claude-auto-fix.yaml 78-85行 / 合っていた
- 「claude-auto-fix.yaml」「Dispatch targets の手順の今の振り分け(workflow_run は trigger、workflow_dispatch は manual、schedule は retry)」: claude-auto-fix.yaml 108-113行 / 合っていた
- 「処理の流れ」「1時間ごとの定期実行(毎時17分)」: claude-auto-fix.yaml 39-40行 / 合っていた
- 「使う既存の仕組み」「check-audit-dependabot-stuck.sh を STUCK_JSON_OUT を付けて呼び、形は [{number, sha, red: [{name, conclusion}]}]」: .github/scripts/check-audit-dependabot-stuck.sh(全体)、claude-auto-fix-dispatch.sh 495-529行(collect_stuck) / 合っていた
- 「rerun.sh 手順1」「承認を待つ検査は期待一覧の approval_gated が true の検査。今は5つ」: .github/audit/required-checks.json / 合っていた
- 「lib-claude-auto-fix.sh」「fixable_red_checks、target_names、marker_line がある」: .github/scripts/lib-claude-auto-fix.sh 167-176行、207-222行 / 合っていた
- 「lib-claude-auto-fix.sh」「CAF_RERUN_WITH_GATED の2つの検査には dependency-cooldown が needs で頼っている」: .github/workflows/dependency-review.yaml 142-161行 / 合っていた
- 「claude-auto-fix-dispatch.sh」「consider の今の絞り込みの決まり(Claude の変更の PR、知らせの Issue、同じ表示名の実行、鍵の Issue)」: claude-auto-fix-dispatch.sh 221-292行 / 合っていた
- 「claude-auto-fix-dispatch.sh」「鍵の取り替えを求める Issue が開いているとき、形 manual と週次監査のほかの形 trigger では何も起動せずに終わる」: claude-auto-fix-dispatch.sh 170-173行 / 合っていた
- 「claude-auto-fix-dispatch.sh」「形 retry の今の動かし直しと集め直し(鍵の Issue が閉じてから25時間)」: claude-auto-fix-dispatch.sh 711-775行 / 合っていた
- 「prepare.sh」「MERGE_HEAD は種類 dependabot で reason が red-check でないときに止まった PR の一覧の SHA から決まる。今の出力の行に main_sha がある」: .github/scripts/claude-auto-fix-prepare.sh 172-178行、221-222行 / 合っていた
- 「target.yaml」「prepare ジョブの outputs と Ship の手順の env」: .github/workflows/claude-auto-fix-target.yaml 114-120行、892-907行 / 合っていた
- 「ship.sh」「write_body に今の目印の行 claude-auto-fix-pr がある」: .github/scripts/claude-auto-fix-ship.sh 166-189行 / 合っていた
- 「ship.sh」「sweep のスクリプトは目印の行を ^<!-- claude-auto-fix-pr kind=… key=… -->$ の形でだけ読む」: .github/scripts/claude-auto-fix-sweep.sh 85行 / 合っていた
- 「dependabot_merged」「Claude の変更の PR のブランチは fix/claude-auto-fix-dependabot-pr-<番号>、ラベルは claude-auto-fix」: lib-claude-auto-fix.sh 126行、229-240行 / 合っていた
- 「失敗したときの扱い」「同じ組で取り消しの設定を持つワークフロー(CI Workflow など)」と「同時実行の組の既定の動き」: ci.yaml の concurrency、dependency-review.yaml 41-43行、codeql.yaml の concurrency(cancel-in-progress: false)、research.md 79行 / 合っていた
- 「失敗したときの扱い」「対象ごとの実行は組 claude-auto-fix-target-dependabot-<番号> で1つずつ動く」: claude-auto-fix-target.yaml の concurrency / 合っていた
- 「ファイルの構成」「test-claude-auto-fix-workflows.sh の『同時実行の組が無い』の場合を直す」: .github/scripts/tests/test-claude-auto-fix-workflows.sh 1172行 / 合っていた。ただし、同じファイルの 1302-1303行(run-branch ジョブが if を持たない)と 1199-1215行(if の評価の関数が関数の呼び出しを読めない)には触れていない(D1-1-1)
- 「ファイルの構成」「README の Mermaid の図は、claude-auto-fix.yaml がすでにプルリクエストの検査の流れに描かれているので変えない」: README.md 54-93行 / 食い違っていた(D1-1-4)
- 「README.md と 監査手順.md」「README の表の claude-auto-fix.yaml の行」と「監査手順.md の『Dependabot のPRが赤いとき』の節」: README.md 130行、doc/開発フロー/監査手順.md 150行 / 合っていた
- 「プロジェクトの決まり」「GITHUB_TOKEN で頼んだ動かし直しが終わったときにも workflow_run の completed が届くことは、このリポジトリの実行で確かめた」: research.md 83行以降(実行 46330958054、PR #1018、2026-11-30) / 合っていた。design.md の本文には、いつ何で確かめたかが無い(D1-1-5)
- 「部品 rerun.sh 手順6」「rerun-failed-jobs が timed_out のジョブを動かし直さないときは GitHub が断る」: research.md 81行(確かめていないこととして書いてある) / 確かめられていない前提(D1-1-3)

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | test-claude-auto-fix-dispatch.sh の形 dependabot の場合、test-claude-auto-fix-workflows.sh の workflow_run の一覧と run-branch ジョブの if の場合 | コンテナ(alpine)と CI の dispatch ジョブのテストの手順 | 偽の gh、本物の check-audit-dependabot-stuck.sh、きっかけの文脈(workflow_run の名前、head_repository、head_branch、event) | テストの方針 311行、318-321行。if の評価のやり方は 無い(D1-1-1) |
| 1.2 | test-claude-auto-fix-dispatch.sh(本物の check-audit-dependabot-stuck.sh を使う) | コンテナと CI | 偽の gh が返す PR と検査の記録 | 使う既存の仕組み 33行、テストの方針 310行 |
| 1.3 | test-claude-auto-fix-dispatch.sh の形 retry の場合 | コンテナと CI | 偽の gh | 形ごとの動き 265行、テストの方針 312行 |
| 2.1 | test-claude-auto-fix-dependabot-rerun.sh | コンテナと CI | 偽の gh が返す検査の記録・実行・ジョブ、期待一覧 | rerun.sh 手順1-5、テストの方針 304-305行 |
| 2.2 | test-claude-auto-fix-dispatch.sh(止まった PR の一覧に入らない PR で何もしない) | コンテナと CI | 偽の gh | pass_dependabot の 250行 |
| 2.3 | test-claude-auto-fix-dependabot-rerun.sh の ready の場合、test-claude-auto-fix-dispatch.sh の ready で起動する場合 | コンテナと CI | 偽の gh | テストの方針 304行、311行 |
| 2.4 | test-claude-auto-fix-dependabot-rerun.sh の wait の場合 | コンテナと CI | 動いている検査の記録、終わっていない実行 | rerun.sh 手順2、テストの方針 303行 |
| 2.5 | test-claude-auto-fix-dependabot-rerun.sh の開始時刻が2つの場合 | コンテナと CI | 同じ実行の同じ名前の検査の記録2つ | rerun.sh 手順3、テストの方針 304行 |
| 2.6 | test-claude-auto-fix-dependabot-rerun.sh の断られた場合と CAF_RERUN_WITH_GATED の場合、test-claude-auto-fix-dispatch.sh のまとめの行 | コンテナと CI | 失敗を返す偽の gh、GITHUB_STEP_SUMMARY のファイル | テストの方針 306-307行。ready の PR の notes をまとめに書く決まりは 無い(D1-1-2) |
| 2.7 | test-claude-auto-fix-dependabot-rerun.sh の head-moved の場合 | コンテナと CI | 頼む直前に違う SHA を返す偽の gh | rerun.sh 手順5、テストの方針 308行 |
| 2.8 | test-claude-auto-fix-dependabot-rerun.sh の承認を待つ検査の場合、test-claude-auto-fix-workflows.sh の CAF_RERUN_WITH_GATED の突き合わせ | コンテナと CI | 期待一覧、ワークフローのファイル | テストの方針 305行、320行 |
| 3.1 | test-claude-auto-fix-dispatch.sh の直しても緑にならない検査だけの場合 | コンテナと CI | 偽の gh | pass_dependabot 手順4、テストの方針 316行 |
| 3.2 | 実機での確認(Actions の画面の実行のまとめ) | GitHub の本物の実行 | マージ後に赤くなる Dependabot の PR | テストの方針 326行、処理の流れ 140-142行。動かし直されない赤の検査があるときに毎回動かし直しを頼み続ける場合の扱いは 無い(D1-1-3) |
| 3.3 | test-claude-auto-fix-dispatch.sh の鍵の Issue が開いている場合 | コンテナと CI | 開いている鍵の Issue を返す偽の gh | 形ごとの動き 265-270行、テストの方針 314行 |
| 3.4 | test-claude-auto-fix-dispatch.sh のマージ済みの PR の場合、test-claude-auto-fix-prepare.sh、test-claude-auto-fix-ship.sh | コンテナと CI | 閉じた PR の本文を返す偽の gh | dependabot_merged 254-260行、テストの方針 315行、323行 |
| 4.1 | test-claude-auto-fix-dispatch.sh の形 trigger の場合 | コンテナと CI | 偽の gh、Audit Weekly の実行 | 形ごとの動き 264行、テストの方針 312行 |
| 4.2 | test-claude-auto-fix-dispatch.sh の形 manual の場合 | コンテナと CI | 偽の gh | 形ごとの動き 269行、テストの方針 313行、315行 |
| 4.3 | test-claude-auto-fix-dispatch.sh の consider の今の場合 | コンテナと CI | 偽の gh | pass_dependabot 手順4、252行 |
| 5.1 | test-claude-auto-fix-dependabot-rerun.sh の頼まれた API の一覧 | コンテナと CI | 書き込みを記録する偽の gh | テストの方針 309行、安全 334行 |
| 5.2 | test-claude-auto-fix-dependabot-rerun.sh の頼まれた API の一覧 | コンテナと CI | 書き込みを記録する偽の gh | テストの方針 309行 |
| 5.3 | test-claude-auto-fix-dependabot-rerun.sh の head_sha が違う場合 | コンテナと CI | 違う head_sha の実行を返す偽の gh | rerun.sh 手順5、テストの方針 308行 |
| 5.4 | test-claude-auto-fix-workflows.sh の run-branch ジョブの if の場合 | コンテナと CI | fork のブランチ、Dependabot でないブランチ、push の実行の文脈 | テストの方針 321行。contains・fromJSON・startsWith を含む if を評価するやり方は 無い(D1-1-1) |
| 6.1 | test-claude-auto-fix-dispatch.sh のまとめの行 | コンテナと CI | GITHUB_STEP_SUMMARY のファイル | pass_dependabot 手順3、テストの方針 311行。ready の PR の notes は 無い(D1-1-2) |
| 6.2 | 実機での確認、監査手順.md の節 | GitHub の本物の実行 | Actions の画面 | README.md と 監査手順.md の節 285行、テストの方針 326行 |

### 申告

**1. dependency-graph-generate と dependency-graph-submit を、どの場合も動かし直さない** — design.md lib-claude-auto-fix.sh の CAF_RERUN_WITH_GATED(228行)、rerun.sh 手順4(209行)

- Issue の記載: あり。「通信の一時的な失敗だけで赤くなった Dependabot の PR では、Claude が動かずに、PR が緑になる」
- 決めたこと: この2つの検査が赤のときは、承認を待つ検査 dependency-cooldown が needs で頼っているので、動かし直さずに Claude を動かす
- 他にありえた選択肢: この2つが赤のときは dependency-cooldown は必ず飛ばされている(赤ではない)ので、2つを動かし直し、dependency-cooldown が一緒に動くのを認める。requirements の範囲の文の読み方による(D1-1-6)
- 外れていた場合: go mod download と go mod verify(通信を使う)や依存の一覧の送信が一時的に失敗するたびに Claude が動き、所有者の Claude の契約の使える量を使い、要らない PR ができる

**2. 形 dependabot の実行を1つの同時実行の組にまとめ、待っている実行を取り消させる** — design.md claude-auto-fix.yaml の同時実行の組(167-173行)

- Issue の記載: なし
- 決めたこと: 組 claude-auto-fix-dependabot で1つずつ動かし、あとから来た待つ実行が先に待っていた実行を取り消すのを認める
- 他にありえた選択肢: 組を付けずに、consider の今の重複の防ぎ方と rerun.sh の手順6だけに任せる。または head のコミットごとに組を分ける
- 外れていた場合: Actions の画面に取り消された Claude Auto Fix の実行が多く残り、所有者が実行のまとめを探しにくくなる(要件6の2)。処理は、あとから来た実行が受け持つ

**3. 同じ head のコミットのマージ済みの判定を、新しく足す PR の本文の目印で行う** — design.md dependabot_merged(254-260行)

- Issue の記載: なし(要件3の4で決めた)
- 決めたこと: Claude の変更の PR の本文に目印 claude-auto-fix-dependabot-head を足し、その SHA で判定する
- 他にありえた選択肢: マージされた Claude の変更の PR のコミットの中身や、PR がマージされた時刻と Dependabot の PR の head のコミットの時刻を比べる
- 外れていた場合: この変更の前にマージされた Claude の変更の PR には目印が無いので、その Dependabot の PR が閉じるまでに、同じ head のコミットで Claude がもう一度動くことがある

**4. 8つのワークフローの終わりのたびに Claude Auto Fix を起動し、run-branch ジョブを毎回動かす** — design.md 処理の流れ(140行)、claude-auto-fix.yaml の if(155-164行)

- Issue の記載: なし
- 決めたこと: 1つの head のコミットで8回ほど起動し、そのたびに bot の PAT で専用のブランチを main に合わせる run-branch ジョブも動く
- 他にありえた選択肢: 必須の検査の最後に終わるワークフローを待つ仕組みを別に持つ。または run-branch ジョブを形 dependabot の起動で飛ばし、Claude を動かすときだけ動かす
- 外れていた場合: Dependabot の PR が多い日に Actions の実行の数が増え、run-branch ジョブの失敗が対象ごとの実行の起動を止める回数も増える

**5. dependency-review も動かし直す** — design.md rerun.sh 手順1(206行)

- Issue の記載: なし(requirements の要件2の1で決めた)
- 決めたこと: 承認を待たない赤の必須の検査として dependency-review も1回動かし直す
- 他にありえた選択肢: Claude が直しても緑にならない検査なので動かし直さない
- 外れていた場合: 脆弱性で赤の dependency-review のために、Actions の実行が1回増える

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 中 | design.md テストの方針 321-322行、ファイルの構成 102行 | テストの方針は、run-branch ジョブの if と dispatch ジョブの同時実行の組を、きっかけの組み合わせごとに評価すると書く。しかし、今の test-claude-auto-fix-workflows.sh の if を評価する関数 runs()(1199-1215行)は、「文字列、文脈の名前、== != && || と括弧だけ」を読み、関数の呼び出し(`/[A-Za-z_]\s*\(/`)と、= の付かない `!` を見つけると unreadable を返す。design の if(157-164行)は contains・fromJSON・startsWith を、同時実行の組の式(171行)は `!contains`・fromJSON・format を使うので、今の関数では評価できない。design は、この関数をどう広げるか、または別の確かめ方を書いていない。また、1302-1303行の「run-branch ジョブが if を持たない」の場合は、新しい if と食い違うが、ファイルの構成は「同時実行の組が無い」の場合(1172行)を直すことしか書いていない。実装のときに、確かめの道具が無いことに必ず気づき、design に戻ることになる | 評価の関数で読める関数(contains、fromJSON、startsWith、format)と `!` の扱いを足すことを書く(例: jq の式に直す対応の表)。または、if を評価せずに、きっかけの組み合わせごとの期待値を別の書き方で確かめるやり方を書く。ファイルの構成に、1302-1303行の場合を「run-branch ジョブの if が design の式と同じ」に替えることを足す |
| D1-1-2 | 中 | design.md pass_dependabot 手順3(243-247行)、手順4(248行) | 要件2の6は、仕組みが検査を動かし直せなかったことと、その理由を実行の記録に書くことを求め、要件6の1も、どちらもしなかったときの理由を書くことを求める。rerun.sh は、GitHub が断った理由と、CAF_RERUN_WITH_GATED の検査を動かし直さない理由を notes に入れたうえで ready を返す(手順4、手順6、失敗したときの扱い 295行)。しかし、pass_dependabot 手順3がまとめに書く文を決めているのは rerun・wait・head-moved・error だけで、ready の PR の notes をまとめに書く決まりが無い。手順4の consider は、起動したかどうかの理由だけを書く。このままでは、動かし直せなかったことと理由が実行の記録に残らないことがある。要件2の6と要件6の1を確かめるテストを書くときに必ず気づき、design に戻ることになる | 手順3に ready の行(例:「動かし直さずに Claude を動かすかを決める: dependabot <番号>(<notes の文>)」)を足すか、手順4で consider を呼ぶ前に notes をまとめに書くと書く。テストの方針 307行に、まとめに notes の文があることを確かめる場合を足す |
| D1-1-3 | 中 | design.md rerun.sh 手順3・手順6・手順7(208-216行)、research.md 81行 | 赤の必須の検査の結論は、失敗のほかに、取り消し・時間切れ・操作待ちがある(check-audit-dependabot-stuck.sh の赤の数え方)。research.md 81行は、rerun-failed-jobs が timed_out のジョブを動かし直すかを確かめていないと書き、そのときは「GitHub が断るか何も動かさないので、手順6で断られたと数える」とする。しかし手順6は、API が失敗したときだけを扱う。API が成功して新しい回を作り、その検査のジョブを動かし直さずに写しだけを作ったときは、その検査の記録の開始時刻は1つのままなので、手順3では一度も動かし直されていないと数えられる。すると、その実行が終わるたびに workflow_run の起動で rerun-failed-jobs をまた頼み、GitHub が回の上限で断るまで ready にならない。そのあいだ Claude は動かず、要件3の2の1時間を守れない。取り消しと操作待ちの結論についても、rerun-failed-jobs が動かし直すかは書かれていない。この場合はテストの偽の gh では再現されないので、実機で赤のまま止まったときに気づくことになる | 実装の前に、rerun-failed-jobs が cancelled と timed_out のジョブを動かし直すかを確かめ、research.md と design に書く。あわせて、手順3か手順6に、頼んだ動かし直しで検査が動かし直されなかった場合の判定を足す(例: 実行の run_attempt がその検査の最新の記録の回より大きいのに、その検査の開始時刻が1つのままなら、動かし直せない検査として扱い、notes に書いて ready にする。または、結論が failure でない検査はジョブの ID を指定して jobs/{job_id}/rerun で動かし直す) |
| D1-1-4 | 中 | design.md ファイルの構成 107行 | 「Mermaid の図は、claude-auto-fix.yaml がすでにプルリクエストの検査の流れに描かれているので変えない」と書くが、README.md 54-93行の図では、claude-auto-fix はプルリクエストを作る者の1つ(56行の PR のノードの中の名前)としてだけ現れ、claude-auto-fix.yaml のワークフローも、検査の流れとのつながりも描かれていない。一方、検査が赤で終わったときに起動し、赤の判定を動かし直す codeql-recheck は、91-92行で Q との矢印として描かれている。この設計で claude-auto-fix.yaml は、同じく必須の検査の終わりで起動し、赤の検査を動かし直すワークフローになる。ルートの CLAUDE.md と .github/CLAUDE.md は、ワークフローを変える PR で README の表と Mermaid の図を直すことを求めている。今ある図についての文が実ファイルと食い違うので中にする | 107行を、README の Mermaid の図に、必須の検査(Q)が Dependabot のプルリクエストで赤で終わったときに claude-auto-fix が起動し、赤の検査を1回動かし直す、のつながりを codeql-recheck と同じ形で足す、に直す。図の書き方は doc/CLAUDE.md に従うと書く |
| D1-1-5 | 低 | design.md プロジェクトの決まり 52行 | 「GITHUB_TOKEN で頼んだ動かし直しが終わったときにも workflow_run の completed が届くことは、このリポジトリの実行で確かめた」と書くが、いつ、どの実行で確かめたかが本文に無い。research.md 83行以降には実行の ID と日付がある。また、設計を見直すきっかけ(45行)が頼る「動かし直さなかったジョブの写しを元の開始時刻のまま作る」の確かめも、この項目に無い | 52行に、確かめた日付と実行(research.md の実行の ID)を書き、写しの作りの確かめも並べて書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|
| D1-1-6 | requirements | 高 | 変わる | requirements.md 範囲の「この spec で決めないこと」の2つ目(45行)と要件2の1(68-71行) | 範囲の節は「仕組みは、この spec でも、承認を待つ検査を動かし直さない」と書き、要件2の1は承認を待つ検査を除いた赤の必須の検査をすべて動かし直すと書く。dependency-graph-generate と dependency-graph-submit のどちらかが赤のときは、dependency-cooldown の if(.github/workflows/dependency-review.yaml 157-161行)により dependency-cooldown は必ず飛ばされ、赤ではない。しかし、2つを動かし直すと、GitHub は needs で頼る dependency-cooldown も一緒に動かす。requirements は、赤でない(飛ばされた)承認を待つ検査が一緒に動くことを「承認を待つ検査を動かし直す」に数えるかを決めていない。design は数えると読み、2つの検査をどの場合も動かし直さない(CAF_RERUN_WITH_GATED)。そのため、go mod download と go mod verify のように通信を使うジョブが一時的に失敗したときも、仕組みは必ず Claude を動かす。これは Issue #1014 の「通信の一時的な失敗だけで赤くなった Dependabot の PR では、Claude が動かずに、PR が緑になる」に届かない。受入基準と外から見える動きが変わるので、作るものが変わる | 範囲の節の文を「仕組みは、承認を待つ検査の赤を動かし直さない。赤でない(飛ばされた)承認を待つ検査が、動かし直した検査に needs で頼るために一緒に動くのは認める」のように直し、要件2の1に dependency-graph-generate と dependency-graph-submit の扱いを書くかを所有者が決める。今の決まりのままにするなら、この2つの検査の一時的な失敗では Claude が動くことを要件2に書く |

- 往復: 1回目 / 高0 中4 低1

## サイクル1 往復2(2026-11-30)

### 審査の範囲

範囲: 差分

- design.md 作らないもの(26行の dependency-graph-generate と dependency-graph-submit): 新しく足した境界の文なので、同じ2つを扱う rerun.sh 手順4・手順5(210-218行)と CAF_RERUN_WITH_GATED(230行)を、rerun-failed-jobs で一緒に動かし直されないかの点で読んだ。あわせて dependency-review.yaml の needs と if を読んだ
- design.md rerun.sh 手順5(214-218行、timed_out の場合を足した箇所): 動かし直しの選び方が変わったので、手順3(一度動かし直されたかの判定)・手順7、要件2の1・2の5、テストの方針 306-308行を読んだ
- design.md pass_dependabot 手順3の ready の行(247行): 手順4(251行)と、要件2の6・6の1、テストの方針 316行を読んだ
- design.md ファイルの構成 103行とテストの方針 325-326行(関数 runs と wr、run-branch ジョブの if の場合): 今のテストのファイルの関数と場合と、新しい if(158-165行)と同時実行の組の式(172行)を読んだ。同じテストのファイルの、振り分けと workflow_run の一覧の今の場合も、新しい決まりで変わるので読んだ
- design.md ファイルの構成 108行(README の Mermaid の図): README.md の今の図を読んだ
- design.md 使う既存の仕組み 39行、claude-auto-fix.yaml の権限 176行、rerun.sh の「失敗したとき」の削除、失敗したときの扱いの workflow_run が届かなかったときの行の削除、安全 337行: 消した文の中身が本文のほかの箇所(189行、204行、297行、143行、176行)に残っているかを確かめた。残っていた
- そのほかの差分(主語を足した書き直し): 意味が変わっていないことを確かめた。影響を受ける箇所は無い

### 実ファイルで確かめた文

- ファイルの構成 103行・テストの方針 325行「ジョブの if を jq の式に直す関数 runs があり、contains と fromJSON と startsWith は読めない。= の付かない ! は読めないとして失敗にする」: .github/scripts/tests/test-claude-auto-fix-workflows.sh 1199-1215行 / 合っていた
- テストの方針 325行「きっかけの文脈を作る関数 wr があり、今は head_repository.full_name と head_branch と event と github.repository を持たない」: 同 1216行 / 合っていた
- テストの方針 325行「今の『run-branch ジョブが if を持たない』の場合で、権限と checkout とテストの手順と打ち切りの時間を確認している」: 同 1301-1309行 / 合っていた。ただし、この場合はジョブの env に秘密の値が無いことも確認していて、design の「残す」の列挙に入っていない(D1-2-3)
- ファイルの構成 103行「今の『同時実行の組が無い』の場合」: 同 1172行 / 合っていた
- ファイルの構成 103行「直す場合は『同時実行の組が無い』と『run-branch ジョブが if を持たない』の2つ」: 同 1167-1168行(workflow_run は4つ)と 1264-1283行(workflow_run の名前 W0 で trigger を期待する)も、新しい決まりで食い違う / 列挙が足りない(D1-2-3)
- ファイルの構成 108行「今の図では、claude-auto-fix はプルリクエストを作る者の名前としてだけ描かれ、検査の流れとのつながりが無い。codeql-recheck は Q との2本の点線の矢印で描かれている」: README.md 56行、86行、91-92行 / 合っていた
- 作らないもの 26行「dependency-graph-generate と dependency-graph-submit を動かし直すと、dependency-cooldown も一緒に動く」: .github/workflows/dependency-review.yaml 142-161行 / 合っていた。あわせて、dependency-review のジョブは generate の成功と submit が failure でないことを if に持つ(115行)ので、2つの検査のどちらかが赤の実行では dependency-review は赤にならず、rerun-failed-jobs の枝で2つが一緒に動かし直されることは無いと確かめた
- 作らないもの 26行「Issue #1014 の本文の『決めた方式』に書いてある」: Issue #1014 の本文 / 合っていた
- rerun.sh 手順5 216行「Claude は、rerun-failed-jobs がその結論のジョブを動かし直すかを確かめていない」: research.md 81行 / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.1 | test-claude-auto-fix-dependabot-rerun.sh の rerun-failed-jobs の場合、timed_out の場合 | コンテナと CI の dispatch ジョブのテストの手順 | 偽の gh が返す、結論が timed_out のジョブと最新の回のジョブの一覧 | rerun.sh 手順5 214-218行、テストの方針 306-308行。1つのジョブを ID で動かし直したあとの、同じ実行のほかの赤の検査の動かし直し方は 無い(D1-2-1) |
| 2.5 | test-claude-auto-fix-dependabot-rerun.sh の開始時刻が2つの場合 | コンテナと CI | 同じ実行の同じ名前の検査の記録2つ | rerun.sh 手順3、テストの方針 306行。一度動かし直された赤の検査が、同じ実行のほかの検査の rerun-failed-jobs で動かし直されない確かめは 無い(D1-2-1) |
| 2.6 | test-claude-auto-fix-dispatch.sh の ready の PR のまとめの行の場合 | コンテナと CI | 失敗を返す偽の gh、CAF_RERUN_WITH_GATED の検査が赤の記録、GITHUB_STEP_SUMMARY のファイル | pass_dependabot 手順3 247行、テストの方針 316行 |
| 3.2 | test-claude-auto-fix-dependabot-rerun.sh の timed_out の場合、実機での確認 | コンテナと CI、GitHub の本物の実行 | 結論が timed_out のジョブ | rerun.sh 手順5 216行、テストの方針 308行、330行 |
| 5.4 | test-claude-auto-fix-workflows.sh の run-branch ジョブの if の場合 | コンテナと CI | 関数 wr が作る、head_repository.full_name・head_branch・event・github.repository を持つ文脈。contains・fromJSON・startsWith を jq に直す決まり | テストの方針 325行、ファイルの構成 103行 |
| 6.1 | test-claude-auto-fix-dispatch.sh のまとめの行の場合 | コンテナと CI | GITHUB_STEP_SUMMARY のファイル | pass_dependabot 手順3 245-250行、テストの方針 314行、316行 |
| 6.2 | 実機での確認、README と監査手順.md | GitHub の本物の実行 | Actions の画面 | ファイルの構成 108-109行、README.md と 監査手順.md の節 288行 |

### 申告

**1. 結論が failure でも cancelled でもない赤の検査は、rerun-failed-jobs に頼らず、ジョブの ID で1つずつ動かし直す** — design.md rerun.sh 手順5(216行)

- Issue の記載: なし
- 決めたこと: timed_out などのジョブは、rerun-failed-jobs が動かし直すかを確かめずに、ジョブの ID で指して1つずつ動かし直す。1回の呼び出しで1つだけにするので、同じ実行に動かし直す検査が2つ以上あると、実行が終わるたびに1つずつ進む
- 他にありえた選択肢: 実装の前に、rerun-failed-jobs が timed_out のジョブを動かし直すかを実機で確かめ、動かし直すならいつも rerun-failed-jobs を使う
- 外れていた場合: 同じ実行に動かし直す検査が2つあると、Claude を動かすまでに、その実行の長さの分だけ時間が延びる(要件3の2は、検査が動いていた時間を数えないので、1時間の決まりには当たらない)。あわせて、下の D1-2-1 の二度目の動かし直しが起きる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 中 | design.md rerun.sh 手順5(214-218行)、テストの方針 306-308行 | 手順5は、承認を待つ検査が赤でなく、動かし直す検査のジョブの結論がすべて failure か cancelled なら、rerun-failed-jobs で「その実行の赤のジョブをすべて」動かし直す。しかし、その実行の最新の回には、すでに一度動かし直されてまた赤で終わったジョブが残っていることがある。この差分で足した timed_out の決まりで、仕組み自身がその状態を作る。例: CI Workflow の1つの実行で、ジョブ A が timed_out、ジョブ B が failure で、どちらも動かし直されていない。1回目の呼び出しは、A を先に選んで jobs/A/rerun を頼む。新しい回では B は元の開始時刻のまま写される。A がまた failure で終わると、2回目の呼び出しでは、A は一度動かし直されたので動かし直す検査に入らず、B だけが入る。B の結論は failure なので、手順5は rerun-failed-jobs を頼み、GitHub は B と一緒に A をもう一度動かし直す。A は2回動かし直され、要件2の1の「1回だけ」と要件2の5に反する。所有者やほかのワークフローが A だけを先に動かし直していたときも同じことが起きる(要件2の5は、誰が動かし直したかによらないと決めている)。テストの方針の場合は、どれも1回の呼び出しだけを見るので、この食い違いを見つけない。実装したあと、要件2の5を確かめるテストを書くときか、実機で同じ検査が2回動き直したのを所有者が見たときに見つかり、design に戻ることになる | 手順5の rerun-failed-jobs の枝を、「その実行の最新の回の、結論が success でも skipped でもないジョブが、すべて動かし直す検査のジョブで、その結論がすべて failure か cancelled のとき」だけに絞る。そうでなければ(一度動かし直された赤のジョブ、CAF_RERUN_WITH_GATED のジョブ、承認を待つ検査の赤のジョブ、failure でも cancelled でもないジョブのどれかがあれば)、ジョブの ID で1つずつ動かし直す、と書く。テストの方針に、同じ実行で A を ID で動かし直したあとの2回目の呼び出しで、rerun-failed-jobs を呼ばずに B の ID で動かし直す場合を足す |
| D1-2-2 | 低 | design.md pass_dependabot 手順3の ready の行(247行) | ready は、動かし直す検査が1つも無かったとき(赤が記録のコメントの無い dependency-cooldown だけの PR、所有者がすでに動かし直していた PR)にも返る。そのときもまとめに「動かし直しを終えた」と書くと、所有者は、仕組みが動かし直したと読むことがある。要件6の1は、動かし直したか、どちらもしなかったかを書くことを求めている。手順1で承認を待つ検査を除いたことを notes に書く決まりも無い | ready の行の文を「動かし直す検査が残っていない: dependabot <番号>」のように、動かし直したかどうかによらず正しい文にする。または、この呼び出しで動かし直さなかった検査の名前と理由(承認を待つ検査、一度動かし直された検査)を、手順1と手順3でも notes に入れると書く |
| D1-2-3 | 低 | design.md ファイルの構成 103行、テストの方針 325行 | 103行は、test-claude-auto-fix-workflows.sh で直す今の場合を「同時実行の組が無い」と「run-branch ジョブが if を持たない」の2つと列挙する。しかし、1167-1168行の「workflow_run は4つのワークフローの completed である」と、1264-1283行の、名前 W0 の workflow_run で trigger を期待する場合も、新しい決まりで失敗する(W0 は今の4つでないので dependabot になる)。どちらも同じファイルの中で、テストの方針 322行と 326行に新しい期待が書いてあるので、実装のときに直せる。また、325行の「残す」の列挙に、今の場合が確認しているジョブの env に秘密の値が無いこと(1305行)が入っていない。列挙のとおりにすると、この確認が消える | 103行の列挙に、1167-1168行と 1264-1283行の場合を足す。325行の「残す」の列挙に、ジョブの env に秘密の値が無いことを足す |

- 往復: 2回目 / 高0 中1 低2

## サイクル1 往復3(2026-11-30)

### 審査の範囲

範囲: 差分

- design.md rerun.sh 手順5(214-218行、rerun-failed-jobs を使う条件を絞った箇所): 動かし直すジョブの選び方が変わったので、手順3・手順4・手順7、CAF_RERUN_WITH_GATED(230行)、要件2の1・2の2・2の5、テストの方針 306-309行を読んだ。あわせて、必須の検査のジョブが needs で頼る、必須の検査でないジョブがあるかを、8つのワークフローのファイルと期待一覧で確かめた
- design.md テストの方針 309行(A と B の2回の呼び出しの場合): 手順5の新しい条件で、書いたとおりに動くかをたどった
- design.md ファイルの構成 103行とテストの方針 330行(直す今の4つの場合と、残す確認): 今のテストのファイルの行を読んだ
- design.md 作らないもの 24行(spec claude-auto-fix-unresolved-alerts で決めた): その spec のフォルダがあるかを確かめた
- design.md rerun.sh 手順1 207行(dependency-cooldown が記録のコメントが無くて赤に数えられる): check-audit-dependabot-stuck.sh を読んだ
- そのほかの差分(主語を足した書き直し、文を分けた書き直し): 意味が変わっていないことを確かめた。影響を受ける箇所は無い

### 実ファイルで確かめた文

- rerun.sh 手順5 214-217行「赤のジョブがすべて、この呼び出しで動かし直す検査のジョブでなければ、動かし直す検査のジョブを ID で1つだけ動かし直す。ジョブを1つ動かし直すと、GitHub はそのジョブに needs で頼るジョブを動かし直す」: .github/workflows/ci.yaml 306-307行(backend-go)、372-374行(backend-test は backend-go に needs と always() で頼る)、.github/workflows/codeql.yaml 64行(analyze)、114-115行(upload)、142-148行(codeql-complete は analyze と upload に needs と always() で頼る)、.github/audit/required-checks.json(backend-go、analyze、upload は載っていない)、research.md 78行 / 食い違っていた(D1-3-1)。必須の検査 backend-test と codeql-complete は、必須の検査でないジョブの結果を判定するだけのジョブで、その赤のジョブを動かし直す決まりが無い
- research.md 102行「backend-test が backend-go に needs と if: always() で頼るので、ジョブ1つの動かし直しと赤のジョブの動かし直しで、動かし直すジョブが変わらない」: research.md 78行(jobs/{job_id}/rerun はそのジョブと、そのジョブに needs で頼るジョブを動かし直す)、ci.yaml 372-374行 / 食い違っていた(D1-3-1)。backend-test を ID で動かし直しても、backend-test が頼る backend-go は動かない
- ファイルの構成 103行「直す今の4つの場合」: .github/scripts/tests/test-claude-auto-fix-workflows.sh 1167-1168行、1172行、1264-1283行(W0 で trigger を期待する)、1301-1309行 / 合っていた
- テストの方針 330行「今の『run-branch ジョブが if を持たない』の場合は、ジョブの env に秘密の値が無いことも確認している」: 同 1303-1305行 / 合っていた
- 作らないもの 24行「spec claude-auto-fix-unresolved-alerts」: .kiro/specs/claude-auto-fix-unresolved-alerts/ / 合っていた
- rerun.sh 手順1 207行「dependency-cooldown は、72時間待たずに入れる版の記録のコメントが PR に無いと赤に数えられる」: .github/scripts/check-audit-dependabot-stuck.sh 12行、48-55行、221-231行 / 合っていた
- rerun.sh 手順5 218行「GitHub は、動かし直しを頼んだ実行が終わるまで、その実行の次の動かし直しを受け付けない」: research.md 78行(動いている実行は動かし直せない) / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.1 | test-claude-auto-fix-dependabot-rerun.sh の rerun-failed-jobs の場合、承認を待つ検査の場合、timed_out の場合、A と B の場合 | コンテナと CI の dispatch ジョブのテストの手順 | 偽の gh が返す最新の回のジョブの一覧。必須の検査でないジョブ(backend-go、analyze)が赤で、それを判定する必須の検査(backend-test、codeql-complete)も赤の実行 | rerun.sh 手順5 214-218行、テストの方針 306-309行。必須の検査でない赤のジョブを動かし直す決まりと、その場合のテストは 無い(D1-3-1) |
| 2.2 | test-claude-auto-fix-dispatch.sh(動かし直して緑になった PR で何もしない) | コンテナと CI | 偽の gh | pass_dependabot 253行。backend-go や analyze が一時的に失敗した PR では、緑になる動かし直しを頼まない(D1-3-1) |
| 2.5 | test-claude-auto-fix-dependabot-rerun.sh の A と B の場合 | コンテナと CI | 同じ実行に赤のジョブ A と B があり、A だけが2つの開始時刻を持つ検査の記録とジョブの一覧 | rerun.sh 手順5 215行、テストの方針 309行 |

### 申告

**1. 同じ実行に、一度動かし直されてまた赤のジョブが残っているときは、残りの検査をジョブの ID で1つずつ動かし直す** — design.md rerun.sh 手順5(214-218行)

- Issue の記載: なし
- 決めたこと: rerun-failed-jobs を使うのは、最新の回の赤のジョブがすべてこの呼び出しで動かし直す検査のジョブで、結論がすべて failure か cancelled のときだけにする。そうでなければ1回の呼び出しで1つのジョブだけを動かし直す
- 他にありえた選択肢: 同じ実行の残りの検査のジョブを、それぞれ ID で1回の呼び出しの中で続けて頼む(GitHub が動いている実行の動かし直しを断るので、できない見込み)
- 外れていた場合: 同じ実行に動かし直す検査が2つ以上あると、その実行の長さの分ずつ Claude を動かすまでの時間が延びる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-3-1 | 高 | design.md rerun.sh 手順5(214-218行)、テストの方針 306-309行、research.md 102行 | 必須の検査の中には、必須の検査でないジョブの結果を判定するだけのジョブがある。CI Workflow の backend-test は backend-go に(ci.yaml 372-374行)、CodeQL の codeql-complete は analyze と upload に(codeql.yaml 142-148行)、needs と always() で頼る。backend-go、analyze、upload は期待一覧に載っていない。backend-go が通信の一時的な失敗で赤になると、最新の回の赤のジョブは backend-go と backend-test になる。backend-go はこの呼び出しで動かし直す検査のジョブではないので、この差分で絞った手順5の1つ目の条件を満たさず、手順5は backend-test をジョブの ID で動かし直す。ID で動かし直すと、GitHub はそのジョブと、そのジョブに needs で頼るジョブだけを動かし直し(research.md 78行)、backend-test が頼る backend-go は動かない。backend-test は前の回の backend-go の結論をもとにまた赤で終わり、開始時刻が2つになるので、次の呼び出しで ready になり、Claude が動く。CodeQL の analyze が一時的に失敗したときも同じである。そのため、backend と CodeQL の通信の一時的な失敗では、PR は緑に戻らず、必ず Claude が動き、要件2の1と2の2、Issue #1014 の「通信の一時的な失敗だけで赤くなった Dependabot の PR では、Claude が動かずに、PR が緑になる」に届かない。往復2の design では、この場合は rerun-failed-jobs の枝に入り、backend-go も動き直していた。research.md 102行の「ジョブ1つの動かし直しと赤のジョブの動かし直しで、動かし直すジョブが変わらない」も、ID で動かし直すジョブが頼る先のジョブは動かないので誤りである。テストの偽の gh は design のとおりに作るので、この食い違いを見つけない。実機で backend-go が一時的に失敗したときに、所有者が Claude の要らない変更の PR を見て初めて分かる | 手順5で、動かし直す検査のジョブが needs で頼る、必須の検査でない赤のジョブ(期待一覧に名前が無いジョブ)を、動かし直す対象に含めると書く。たとえば、1つ目の条件の「赤のジョブ」から、期待一覧に名前の無いジョブで、動かし直す検査のジョブが needs で頼るものを、動かし直す検査のジョブと同じに扱う。ID で1つずつ動かし直す枝では、動かし直す検査のジョブが頼る赤のジョブがあれば、そのジョブを ID で動かし直す(GitHub が頼る側の必須の検査のジョブも動かし直す)。どのジョブが頼る先かは、ジョブの一覧に needs が無いので、定数(例: backend-test → backend-go、codeql-complete → analyze と upload)か別の読み方で決め、ワークフローのテストで突き合わせる。テストの方針に、backend-go と backend-test が赤の実行で backend-go が動き直す場合と、analyze と codeql-complete が赤の実行の場合を足す。research.md 102行も直す |

- 往復: 3回 / 未解決: 1件

## サイクル2 往復1(2026-11-30)

### 審査の範囲

範囲: 差分

- design.md lib-claude-auto-fix.sh の CAF_RERUN_NEEDS(235行)と、テストの方針の突き合わせの場合(333行): D1-3-1 の直しの中心なので、定数の値が、テストの方針の決まりで8つのワークフローのファイルと期待一覧から作り直した値と同じになるかを、ci.yaml、codeql.yaml、container-scan.yaml、dependency-review.yaml、terraform-plan.yaml、guardrails.yaml、dependency-gate.yaml、pre-merge-check.yaml の jobs と needs と、required-checks.json で確かめた
- design.md rerun.sh 手順5(214-222行、rerun-failed-jobs の条件と、ID で1つ動かし直す枝): 動かし直すジョブの選び方が変わったので、手順3・手順7、要件2の1・2の2・2の5、テストの方針 311-316行を読み、backend-go と analyze が赤の場合と、frontend-test が timed_out の場合をたどった。あわせて、ID で動かし直すジョブに needs で頼るジョブ(backend-go に頼るのは backend-test だけ、analyze に頼るのは upload と codeql-complete)を確かめた
- design.md テストの方針 314-315行(新しい2つの場合): 手順5の新しい決まりで、書いたとおりに動くかをたどった
- design.md 作るもの 19行、設計を見直すきっかけ 44行、ファイルの構成 99行・103行・105行、lib の対応する要件 230行、そのほかのテスト 341行: 「3つの定数」と CAF_RERUN_NEEDS の名前が、本文のほかの箇所(Grep で「2つの定数」「3つの定数」「CAF_RERUN_NEEDS」を検索)と合っているかを確かめた。合っていた
- design.md 概要 7行(動かし直した検査の終わりで workflow_run が届く文を消した): 同じ中身が処理の流れ 142行に残っていることを確かめた
- design.md pass_dependabot 手順3の ready の行(252行、notes を続けて書く文を消した): 同じ手順の 250行の「notes の文は、行のあとに続けて書く」で足りることを確かめた
- そのほかの差分(主語を足した書き直し、文を分けた書き直し: 172行、202行、208行、216行、260行): 意味が変わっていないことを確かめた。影響を受ける箇所は無い
- requirements の review と response を design で検索した: design で書くと記録された食い違いは無かった

### 実ファイルで確かめた文

- lib 235行「backend-test は backend-go に needs と if: always() で頼り、backend-go の結論で自分の結論を決める」: .github/workflows/ci.yaml 372-374行、385-386行(GO_RESULT に needs.backend-go.result) / 合っていた
- lib 235行「codeql-complete は analyze と upload に同じ形で頼る」: .github/workflows/codeql.yaml 146-148行、157-158行 / 合っていた(codeql-complete は detect-codeql-languages にも頼るが、detect-codeql-languages は期待一覧の30行に載る)
- lib 235行「backend-go と analyze と upload は期待一覧に載っていない」: .github/audit/required-checks.json / 合っていた
- lib 235行「analyze は言語ごとに分かれるジョブで、ジョブの一覧では analyze に『 (』と言語の値が続く名前になる」: codeql.yaml 64-72行(name が無く matrix の include)、.github/scripts/detect-codeql-languages.sh 150行(language が最初の欄)、.github/codeql/languages.tsv(actions、go、javascript-typescript ほか) / 合っていた。言語の値のあとに build-mode と build-command の値も続くが、前方一致の決まりなので読める。upload も同じく matrix のジョブ(codeql.yaml 122-125行)で、同じ決まりで読める
- テストの方針 333行と lib 235行「CAF_RERUN_NEEDS は、承認を待たない必須の検査のジョブから needs をたどった先の、期待一覧に名前の無いジョブを集めたもので、値は backend-test と codeql-complete の2つ」: .github/workflows/container-scan.yaml 49行(detect-container-scan-changes。name が無い)、150-151行、155行、283-286行、required-checks.json(detect-container-scan-changes は載らない) / 食い違っていた(D2-1-1)
- research.md 70行「8つのワークフローで、必須の検査が期待一覧に無いジョブに頼るのは backend-test と codeql-complete だけ」: 上と同じ container-scan.yaml 151行、284行 / 食い違っていた(D2-1-1)
- rerun.sh 手順5 218行「GitHub は、ID で指したジョブに needs で頼るジョブも動かし直す」: research.md 81行(根拠の URL)、ci.yaml 186行・253行・307行・373行・399行(backend-go に頼るのは backend-test だけ)、codeql.yaml 115行・146行 / 合っていた
- rerun.sh 手順5 221行「CodeQL の言語ごとの analyze のジョブが2つ赤になることがある」: .github/codeql/languages.tsv(言語が3つ以上)、codeql.yaml 70行(fail-fast: false) / 合っていた
- research.md 106行(D1-3-1 で誤りとした旧 102行の文を、採らなかった案として書き直した): ci.yaml 372-374行、codeql.yaml 142-148行 / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.1 | test-claude-auto-fix-dependabot-rerun.sh の backend-go と backend-test の場合、analyze (go) と codeql-complete の場合、frontend-test が timed_out の2回の呼び出しの場合 | コンテナと CI の dispatch ジョブのテストの手順 | 偽の gh が返す最新の回のジョブの一覧(backend-go、backend-test、analyze (go)、codeql-complete、frontend-test の結論)と検査の記録、CAF_RERUN_NEEDS | rerun.sh 手順5 214-222行、lib 235行、テストの方針 314-315行 |
| 2.1, 2.2 | test-claude-auto-fix-workflows.sh の CAF_RERUN_NEEDS の突き合わせの場合 | コンテナと CI | 8つのワークフローのファイルと期待一覧 | テストの方針 333行。決まりで作り直した値が、lib 235行の値と合わない(D2-1-1) |
| 2.2 | test-claude-auto-fix-dispatch.sh(動かし直して緑になった PR で何もしない) | コンテナと CI | 偽の gh | pass_dependabot 258行、rerun.sh 手順5 218行 |

### 申告

**1. 検査が結論を読む赤のジョブが2つ以上ある実行で、rerun-failed-jobs を使えないときは、1つだけを動かし直し、残りが赤なら Claude を動かす** — design.md rerun.sh 手順5(221行)

- Issue の記載: あり。「通信の一時的な失敗だけで赤くなった Dependabot の PR では、Claude が動かずに、PR が緑になる」
- 決めたこと: CodeQL の analyze が2つの言語で赤で、どちらかの結論が failure でも cancelled でもない(または同じ実行に一度動かし直されてまた赤のジョブがある)ときは、analyze を1つだけ ID で動かし直す。codeql-complete は開始時刻が2つになり、残りの analyze が赤のままなのでまた赤で終わり、仕組みは Claude を動かす
- 他にありえた選択肢: codeql-complete が一度動かし直されたと数える前に、残りの analyze を次の呼び出しで ID で動かし直す(codeql-complete が3回目に動くので、要件2の1の「1回だけ」の読み方による)
- 外れていた場合: 2つの言語の analyze が同時に一時的に失敗し、そのうち1つが時間切れのときに、Claude が要らない変更の PR のために動く

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D2-1-1 | 中 | design.md lib-claude-auto-fix.sh の CAF_RERUN_NEEDS(235行)、テストの方針 333行、research.md 70行 | 事実の誤りと設計内の矛盾。テストの方針 333行は、CAF_RERUN_NEEDS を「承認を待たない必須の検査のジョブごとに、needs をたどった先のジョブのうち、期待一覧に名前(名前が無ければジョブの ID)が無いジョブを集めたもの」と決める。しかし、Container Image Vulnerability Scan の必須の検査 container-scan と container-scan-script-tests は、どちらも detect-container-scan-changes に needs で頼る(.github/workflows/container-scan.yaml 151行、284行)。detect-container-scan-changes は name を持たず(49行)、期待一覧(.github/audit/required-checks.json)に載らない。そのため、この決まりで作り直した値は `{"backend-test":["backend-go"],"codeql-complete":["analyze","upload"],"container-scan":["detect-container-scan-changes"],"container-scan-script-tests":["detect-container-scan-changes"]}` になり、235行の値と合わない。research.md 70行の「必須の検査が期待一覧に無いジョブに頼るのは backend-test と codeql-complete だけ」も誤りである。この2つの検査は、`!cancelled()` の if で、detect-container-scan-changes が失敗したときも走り(155行、286行)、自分の検査をして結論を決める。detect-container-scan-changes の結論で自分の結論を決めるのではないので、235行の「検査が結論を読むジョブ」には当たらない。テストを書くときに、定数とテストのどちらに合わせるかが決まらず、design に戻ることになる。テストに合わせて定数を足すと、ID で動かし直す枝で detect-container-scan-changes を動かし直し、30分の arm64 のビルドを持つ container-scan と container-scan-script-tests をまとめて動かし直すことになる | テストの方針 333行の決まりを、235行の「検査が結論を読むジョブ」の意味に合わせて絞る。たとえば、「検査のジョブの if が always() を持ち、手順の env か run で `needs.<ジョブの ID>.result` を読むジョブのうち、期待一覧に名前が無いもの」とする(backend-test は ci.yaml 374行と 386行、codeql-complete は codeql.yaml 148行と 157-158行で当たり、container-scan と container-scan-script-tests は if に always() を持たないので当たらない)。research.md 70行を、container-scan と container-scan-script-tests も期待一覧に無いジョブに頼るが、結論を読まないので定数に入れない、と直す |

### 前の段階への指摘

前の段階への指摘は無い。

- 往復: 1回目 / 高0 中1 低0

## サイクル2 往復2(2026-11-30)

### 審査の範囲

範囲: 差分

- design.md テストの方針 333-334行(CAF_RERUN_NEEDS の突き合わせの決まりを、job の if が always() を含み needs.<ID>.result で結論を読むジョブに絞った。container-scan の2つが載らない理由を足した): D2-1-1 の直しの中心なので、決まりで8つのワークフローのファイルと期待一覧から作り直した値が、lib 235行の値と同じになるかを、8つのワークフローの always() と needs.<ID>.result の行(Grep)と required-checks.json で確かめた
- design.md lib-claude-auto-fix.sh の CAF_RERUN_NEEDS(235行): 333行の決まりと「検査が結論を読むジョブ」の意味が合っているかを確かめた。合っていた
- design.md rerun.sh 手順5(215行。検査が結論を読むジョブを CAF_RERUN_NEEDS で決める): 333行の決まりの変更で、定数の値が変わらないので、影響を受けないと判断した
- design.md 使う既存の仕組み 35-36行、run-branch のいつ動くか 154行、README と監査手順 293行、失敗したときの扱い 302行(書き方の点検の直し): 文を分けた書き直しと主語を足した書き直しで、意味が変わっていないことを確かめた。293行は run-branch の if(155行)と、302行は状態の持ち方(226行)と合っていた
- research.md 70-71行(D2-1-1 の直しに合わせて直した行と足した行): 下の実ファイルで確かめた
- requirements の review と response を design で検索することは、サイクル2 往復1で済んでおり、requirements は直されていないので、この往復では繰り返さない

### 実ファイルで確かめた文

- テストの方針 333行と lib 235行「承認を待たない必須の検査のジョブのうち、job の if が always() を含み、needs.<ID>.result で期待一覧に無いジョブの結論を読むのは、backend-test(backend-go)と codeql-complete(analyze、upload)だけ」: .github/workflows の Grep(8つのワークフローで job の if に always() を持つのは ci.yaml 374行の backend-test と codeql.yaml 148行の codeql-complete だけ。ci.yaml 242行・296行・351行は手順の if)、ci.yaml 372-387行(needs は detect-changes と backend-go。result を読むのは 386行の backend-go だけ。detect-changes は outputs を読む)、codeql.yaml 146-158行(detect-codeql-languages、analyze、upload の result を読む)、required-checks.json 26行・30行(detect-changes と detect-codeql-languages は載る。backend-go、analyze、upload は載らない) / 合っていた
- テストの方針 334行と research.md 71行「container-scan と container-scan-script-tests は、期待一覧に無い detect-container-scan-changes に頼るが、if が always() を含まず !cancelled() で動く」: .github/workflows/container-scan.yaml 49行(name が無い)、150-155行、283-286行、required-checks.json 28-29行(detect-container-scan-changes は載らない) / 合っていた
- research.md 70行「8つのワークフローで、if が always() を含み、期待一覧に無いジョブの結論を読む必須の検査は backend-test と codeql-complete だけ。ci.yaml 386行、codeql.yaml 156-158行」: 上の Grep と同じ。dependency-review.yaml 115行・160-161行は !cancelled() で always() を含まない / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 2.1, 2.2 | test-claude-auto-fix-workflows.sh の CAF_RERUN_NEEDS の突き合わせの場合 | コンテナと CI | 8つのワークフローのファイル(yq で読む jobs の needs と if と手順の env・run)と期待一覧 | テストの方針 333-334行、lib 235行 |

### 申告

この往復の差分の中に、新しく申告する決定は無い。

### 指摘

この往復の指摘は無い。

### 前の段階への指摘

前の段階への指摘は無い。

- 往復: 2回で収束 / 未解決: 0件
