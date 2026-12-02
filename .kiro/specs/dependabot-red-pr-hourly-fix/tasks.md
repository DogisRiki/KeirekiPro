# タスク

- [x] 1. 置き場所と、テストを流すスクリプトを作る
- [x] 1.1 置き場所に今の版のファイルを写し、写しのリポジトリでテストを流すスクリプトを作る

  Claude は、実装のメモの置き場所を作り、設計の「ファイルの構成」で変える `.github/` の下のファイルの今の版を、置き場所の `dot-github/` に写す。写すファイルは、`claude-auto-fix.yaml`、`claude-auto-fix-target.yaml`、`claude-auto-fix-dispatch.sh`、`lib-claude-auto-fix.sh`、`claude-auto-fix-prepare.sh`、`claude-auto-fix-ship.sh` と、5つのテストのファイル `test-claude-auto-fix-workflows.sh`、`test-claude-auto-fix-dispatch.sh`、`test-lib-claude-auto-fix.sh`、`test-claude-auto-fix-prepare.sh`、`test-claude-auto-fix-ship.sh` である。Claude は、置き場所の外の `.claude/.state/dependabot-red-pr-hourly-fix/` に、テストを流すスクリプト `run-tests.sh` を作る。このスクリプトは、scratchpad にリポジトリの写しを作り、置き場所の `dot-github/` のファイルを写しの `.github/` に重ね、x86_64 の alpine のコンテナで、引数に渡したテストのファイルを流す。このスクリプトは、コンテナに `bash` と `jq` と `coreutils` と `git` と `perl` と `yq` を入れ、`.github/CLAUDE.md` に書かれたとおりに GitHub Actions の環境変数を渡し、環境変数 `KP_TEST_CASE` をそのままコンテナに渡す。Claude は、あとのタスクのテストを、すべてこのスクリプトで流す。
  - 完了の確かめ方: 次の3つが起きる
    - 置き場所の `dot-github/` の11のファイルが、`.github/` の今のファイルと `cmp` で同じである
    - `run-tests.sh` で流した、写した5つのテストのファイルの場合が、すべて通る
    - `KP_TEST_CASE` に場合の名前を1つ入れて `run-tests.sh` を流すと、その場合だけが流れる
  - 受入基準とテストの対応: Claude は、このタスクで、あとのタスクで受入基準を確かめるための置き場所とスクリプト `run-tests.sh` を作る。このタスクだけで確かめる受入基準は無い
  - _要件: 1.1_

- [ ] 2. Claude の変更の PR の本文に、直した Dependabot の PR の head のコミットを書く処理と、共通のスクリプトの定数と、赤の検査を1回だけ動かし直すスクリプトを作る
- [x] 2.1 種類 dependabot の Claude の変更の PR の本文に、直した Dependabot の PR の head のコミットを書く (並行可)

  Claude は、置き場所の3つのファイルを、設計の「claude-auto-fix-prepare.sh、claude-auto-fix-target.yaml、claude-auto-fix-ship.sh」の部品の節のとおりに直す。`claude-auto-fix-prepare.sh` は、出力に `merge_head` を足す。`claude-auto-fix-target.yaml` は、`merge_head` を、`claude-auto-fix-ship.sh` に `CAF_MERGE_HEAD` として渡す。`claude-auto-fix-ship.sh` は、本文に目印 `claude-auto-fix-dependabot-head` の行を書く。Claude は、`test-claude-auto-fix-prepare.sh` と `test-claude-auto-fix-ship.sh` に場合を足す。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-prepare.sh` と `test-claude-auto-fix-ship.sh` の場合が、前からある場合も含めてすべて通る
    - 置き場所の `claude-auto-fix-target.yaml` を `yq` で読むと、prepare ジョブの `outputs` に `merge_head` があり、Ship の手順の `env` の `CAF_MERGE_HEAD` が `needs.prepare.outputs.merge_head` を指している
  - 受入基準とテストの対応: 要件3の受入基準4と要件4の受入基準2のうち、Claude の変更の PR に、直した Dependabot の PR の head のコミットを残すことは、`test-claude-auto-fix-prepare.sh` の「種類 dependabot で reason が red-check でないときに merge_head を出す」「reason が red-check のときは merge_head を出さない」と、`test-claude-auto-fix-ship.sh` の「種類 dependabot で CAF_MERGE_HEAD があれば本文に claude-auto-fix-dependabot-head の行を書く」「CAF_MERGE_HEAD が SHA の形でなければ PR を作らずに失敗する」で確かめる
  - _要件: 3.4, 4.2_
  - _対象の部品: claude-auto-fix-prepare.sh、claude-auto-fix-target.yaml、claude-auto-fix-ship.sh_

- [x] 2.2 共通のスクリプトに3つの定数を足し、ワークフローのファイルと期待一覧から作り直した値と突き合わせるテストを作る (並行可)

  Claude は、置き場所の `lib-claude-auto-fix.sh` に、設計の「lib-claude-auto-fix.sh」の部品の節の3つの定数 `CAF_CHECK_WORKFLOWS`、`CAF_RERUN_WITH_GATED`、`CAF_RERUN_NEEDS` を足す。Claude は、`test-lib-claude-auto-fix.sh` に定数の書式を確かめる場合を足す。Claude は、`test-claude-auto-fix-workflows.sh` に、設計の「テストの方針」のワークフローのテストの項のとおりに、ワークフローのファイルと期待一覧から3つの値を作り直して定数と突き合わせる場合を足す。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-lib-claude-auto-fix.sh` と `test-claude-auto-fix-workflows.sh` の場合が、前からある場合も含めてすべて通る
    - 置き場所の `CAF_CHECK_WORKFLOWS` から `CodeQL` を除いた写しで流すと、突き合わせの場合が失敗する
  - 受入基準とテストの対応: 次の3つである
    - 要件1の受入基準1のうち、必須の検査を持つワークフローの名前をすべて定数 `CAF_CHECK_WORKFLOWS` に載せることは、`test-claude-auto-fix-workflows.sh` の「CAF_CHECK_WORKFLOWS が必須の検査を持つワークフローの名前と同じである」で確かめる
    - 要件2の受入基準8のうち、承認を待つ検査を一緒に動かす検査の名前を定数 `CAF_RERUN_WITH_GATED` に載せることは、`test-claude-auto-fix-workflows.sh` の「CAF_RERUN_WITH_GATED が承認を待つ検査のジョブに needs でたどられるジョブの名前と同じである」で確かめる
    - 要件2の受入基準1と受入基準2のうち、検査が結論を読むジョブを定数 `CAF_RERUN_NEEDS` に載せることは、`test-claude-auto-fix-workflows.sh` の「CAF_RERUN_NEEDS が always() の必須の検査が結論を読む期待一覧に無いジョブと同じである」と、`test-lib-claude-auto-fix.sh` の「3つの定数が文字列の JSON の配列と、値が文字列の配列のオブジェクトである」で確かめる
  - _要件: 1.1, 2.1, 2.2, 2.8_
  - _対象の部品: lib-claude-auto-fix.sh_

- [ ] 2.3 赤の検査を動かし直すかどうかを判定し、PR ごとの結果を出すスクリプトを作る

  Claude は、置き場所に、新しいスクリプト `claude-auto-fix-dependabot-rerun.sh` を作る。Claude は、このスクリプトを、設計の「claude-auto-fix-dependabot-rerun.sh」の部品の節の呼び出し方と、動かし直す検査を決めてから動かし直せない検査を除くまでの手順の1から4と、結果を `ready` にする手順の7の決まりのとおりに作る。このタスクのスクリプトは、動かし直す検査を決め、動いている検査を待ち、一度動かし直された検査と承認を待つ検査を一緒に動かす検査を除き、結果を `wait`、`ready`、`error` のどれかにする。Claude は、動かし直しを頼む処理を、次のタスクで足す。Claude は、テスト `test-claude-auto-fix-dependabot-rerun.sh` を、今のテストのファイルと同じく `KP_TEST_CASE` で場合を選んで流せるように作る。テストの偽の `gh` は、一時のフォルダに置いた検査の記録と実行とジョブと PR を返し、頼まれた書き込みの API を記録のファイルに1行ずつ書く。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-dependabot-rerun.sh` の場合が、すべて通る
    - スクリプトの出力の行が、どの場合も、設計の呼び出し方の欄が決めた書式の JSON である
  - 受入基準とテストの対応: 次の5つである
    - 要件2の受入基準4(必須の検査がすべて終わるまで Claude を動かさず、動かし直しもしない)は、テストの「動いている検査の記録があれば wait を返し、動かし直しの API を呼ばない」「検査の記録が無い終わっていない実行があれば wait を返す」で確かめる
    - 要件2の受入基準3と受入基準5(一度動かし直された検査を動かし直さずに Claude を動かす)は、テストの「同じ実行の同じ名前の検査の記録が2つの開始時刻を持てば ready を返す」で確かめる
    - 要件2の受入基準1と受入基準8のうち、承認を待つ検査と dependency-cooldown を動かし直さないことは、テストの「承認を待つ検査と dependency-cooldown を動かし直す検査に入れない」で確かめる
    - 要件2の受入基準6のうち、動かし直せない検査の理由を記録に書くことは、テストの「CAF_RERUN_WITH_GATED の検査を動かし直さず notes に理由を書く」で確かめる
    - 設計の失敗したときの扱いのうち、検査の記録を読めない PR の扱いは、テストの「検査の記録を読めない PR を error にし、ほかの PR の判定を続けて1で終わる」「引数か環境変数が足りなければ2で終わる」で確かめる
  - _要件: 2.1, 2.3, 2.4, 2.5, 2.6, 2.8_
  - _対象の部品: claude-auto-fix-dependabot-rerun.sh_
  - _依存: 2.2_

- [ ] 2.4 赤の検査の動かし直しを GitHub に頼む処理を足す

  Claude は、置き場所の `claude-auto-fix-dependabot-rerun.sh` に、動かし直しを頼む処理を足す。Claude は、この処理を、設計の同じ部品の節の、残った検査を実行ごとに動かし直す手順の5と、動かし直しの API が失敗したときの手順の6と、結果を `rerun` にする手順の7の決まりのとおりに作る。この処理は、頼む直前に PR の head のコミットと実行の `head_sha` を読み直し、実行ごとに、`rerun-failed-jobs` で赤のジョブをすべて動かし直すか、最新の回のジョブの ID でジョブを1つだけ動かし直す。Claude は、テスト `test-claude-auto-fix-dependabot-rerun.sh` に、設計の「テストの方針」の単体テストの項の残りの場合を足す。Claude は、このテストに、すべての場合を流したあとに偽の `gh` の書き込みの記録を読み、取り消しの API と PR を閉じる API とコメントの API と Dependabot の PR への push が無いことを確かめる場合も足す。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-dependabot-rerun.sh` の場合が、前のタスクの場合も含めてすべて通る
    - 実装のメモの「静的解析の道具」のとおりに流した shellcheck と actionlint の指摘が0件である。Claude は、shellcheck を、置き場所を重ねたリポジトリの写しで流し、actionlint に置き場所の2つのワークフローを重ねた写しを渡す
  - 受入基準とテストの対応: 次の7つである
    - 要件2の受入基準1のうち、赤の検査を1回だけ動かし直すことは、テストの「開始時刻が1つの赤の検査だけの実行では rerun-failed-jobs を呼んで rerun を返す」「承認を待つ検査が赤の実行ではジョブ1つを最新の回のジョブの ID で動かし直す」で確かめる
    - 要件2の受入基準1と要件3の受入基準2のうち、結論が timed_out の検査を動かし直し、Claude を動かすまでの時間を延ばさないことは、テストの「結論が timed_out のジョブの実行では rerun-failed-jobs を呼ばずにジョブ1つを動かし直す」で確かめる
    - 要件2の受入基準2のうち、検査が結論を読むジョブも動かし直して緑に戻すことは、テストの「backend-go と backend-test の赤と、analyze (go) と codeql-complete の赤では rerun-failed-jobs を呼ぶ」「frontend-test の timed_out と backend-go と backend-test の failure を2回の呼び出しで動かし直す」で確かめる
    - 要件2の受入基準5のうち、誰が動かし直したかによらず同じ検査を2回動かし直さないことは、テストの「赤のジョブ A と B を2回の呼び出しで1つずつ動かし直し、所有者が A を先に動かし直したときも B だけを動かし直す」で確かめる
    - 要件2の受入基準6(動かし直せなかったら Claude を動かし、理由を記録に書く)は、テストの「動かし直しの API が断られ実行が終わったままなら notes にエラーの文を書いて ready を返し、実行が動いていれば wait を返す」で確かめる
    - 要件2の受入基準7と要件5の受入基準3(今の head のコミットの実行だけを動かし直す)は、テストの「頼む直前に PR の head が変わっていれば何も呼ばずに head-moved を返す」「実行の head_sha が PR の head と違えば、その実行を動かし直さない」「新しい head のコミットの赤の検査を、古い head のコミットの動かし直しによらず1回動かし直す」で確かめる
    - 要件5の受入基準1(仕組みは Dependabot の PR を閉じず、Dependabot へのコマンドを打たず、新しいコミットを足さない)と受入基準2(仕組みは検査の実行を取り消さない)は、テストの「どの場合でも、取り消しの API と PR を閉じる API とコメントの API と Dependabot の PR への push を呼ばない」で確かめる
  - _要件: 2.1, 2.2, 2.5, 2.6, 2.7, 3.2, 5.1, 5.2, 5.3_
  - _対象の部品: claude-auto-fix-dependabot-rerun.sh_

- [ ] 3. 振り分けのスクリプトが、赤の検査を動かし直してから Claude を動かすようにする
- [ ] 3.1 形 dependabot と、止まった PR を調べて動かし直す処理を足す

  Claude は、置き場所の `claude-auto-fix-dispatch.sh` に、設計の「claude-auto-fix-dispatch.sh」の部品の節の関数 `pass_dependabot` と、形 `dependabot` を足す。`pass_dependabot` は、止まった PR の一覧を作り、新しいスクリプトに渡し、PR ごとの結果を実行のまとめに書き、結果が `ready` の PR についてだけ関数 `consider` を呼ぶ。Claude は、`test-claude-auto-fix-dispatch.sh` に場合を足す。テストは、今と同じく偽の `gh` と本物の `check-audit-dependabot-stuck.sh` を使い、新しいスクリプト `claude-auto-fix-dependabot-rerun.sh` にも本物を使う。今の偽の `gh` は、`actions/runs/<ID>` に、分岐 `*/actions/runs/*` でファイル `run-<ID>.json` を返す。この分岐は、`actions/runs/<ID>/jobs` と `rerun-failed-jobs` の POST も拾い、答えのファイルが無いので失敗する。また、今の偽の `gh` は、`actions/runs?head_sha=` と `pulls/<番号>` と `actions/jobs/<ID>/rerun` に答えない。新しいスクリプトは、動かし直しを頼む直前に `pulls/<番号>` で PR の head のコミットを読み直す。そのため、新しいスクリプトが動かし直しを頼むテストの場合では、偽の `gh` が `pulls/<番号>` の読み出しを受ける。そのため、Claude は、偽の `gh` に、`actions/runs?head_sha=` と `pulls/<番号>` と `actions/runs/<ID>/jobs` に答える分岐と、`rerun-failed-jobs` と `actions/jobs/<ID>/rerun` の POST に答える分岐を足す。Claude は、`actions/runs/<ID>/jobs` と `rerun-failed-jobs` の分岐を、分岐 `*/actions/runs/*` より前に置く。偽の `gh` は、今もすべての呼び出しを `FAKE_LOG` のファイルに書く。そのため、テストは、動かし直しの POST を、`FAKE_LOG` のファイルから読んで確かめる。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-dispatch.sh` の場合が、前からある場合も含めてすべて通る
    - 形 `dependabot` で動いたときの実行のまとめに、PR ごとの結果を、設計の `pass_dependabot` の手順3で結果ごとに決めた文で書いた行が、PR ごとに1行ある
  - 受入基準とテストの対応: 次の7つである
    - 要件1の受入基準1(必須の検査が赤で終わったら、週次監査を待たずに判定する)と、要件2の受入基準3(動かし直した検査がまた赤なら Claude を動かす)と、要件2の受入基準4(必須の検査が動いている間は Claude を動かさない)と、要件6の受入基準1(PR ごとに何をしたかを記録に書く)は、テストの「形 dependabot で ready の PR だけ起動し、rerun と wait の PR では起動せず、まとめに PR ごとの行を書く」で確かめる
    - 要件1の受入基準2(週次監査と同じ決まりで赤くなった PR を判定する)と、要件2の受入基準2(動かし直した検査が緑で終わり、承認を待つ検査のほかに赤が無ければ Claude を動かさない)と、要件2の受入基準8(赤が承認を待つ検査だけの PR では検査を動かし直さず、Claude も動かさない)は、テストの「動かし直した検査が緑で終わり、承認を待つ検査のほかに赤が無い PR を調べない」「赤が承認を待つ検査だけの PR では検査を動かし直さず起動しない」で確かめる
    - 要件2の受入基準6と要件6の受入基準1のうち、動かし直さなかった理由を記録に書くことは、テストの「ready の PR のまとめの行に、GitHub が断ったときのエラーの文と CAF_RERUN_WITH_GATED の検査を動かし直さない理由を書く」で確かめる
    - 要件3の受入基準1(直しても緑にならない検査だけの PR では Claude を動かさない)は、テストの「赤の検査が直しても緑にならない検査だけの ready の PR では起動しない」で確かめる
    - 要件3の受入基準3と要件4の受入基準3のうち、鍵の取り替えを求める Issue が開いている間も検査を動かし直すことは、テストの「鍵の取り替えを求める Issue が開いているとき、形 dependabot で動かし直しの API を呼び、対象ごとの実行を起動しない」で確かめる
    - 要件6の受入基準2のうち、記録を Actions の画面で読める場所に書くことは、テストの「形 dependabot で ready の PR だけ起動し、rerun と wait の PR では起動せず、まとめに PR ごとの行を書く」が `GITHUB_STEP_SUMMARY` のファイルを読んで確かめる
    - 設計の失敗したときの扱いのうち、検査の記録を読めない PR の扱いは、テストの「検査の記録を読めない PR で ::error:: の行を出して起動せず、ジョブを失敗にする」で確かめる
  - _要件: 1.1, 1.2, 2.2, 2.3, 2.4, 2.6, 2.8, 3.1, 3.3, 4.3, 6.1, 6.2_
  - _対象の部品: claude-auto-fix-dispatch.sh_
  - _依存: 2.4_

- [ ] 3.2 マージされた Claude の変更の PR と同じ head のコミットについて、Claude を動かさないようにする

  Claude は、置き場所の `claude-auto-fix-dispatch.sh` に、設計の同じ部品の節の関数 `dependabot_merged` を足し、関数 `consider` が、種類 `dependabot` で入力 `pr` を持たない対象を起動する前に、形によらずこの関数を呼ぶようにする。Claude は、`test-claude-auto-fix-dispatch.sh` に場合を足す。テストの閉じた Claude の変更の PR の本文には、タスク 2.1 の PR を作るスクリプトが書くのと同じ書式の目印の行を置く。関数 `dependabot_merged` は、`pulls/<番号>` で Dependabot の PR を読む。今の場合のうち、種類 `dependabot` で入力 `pr` を持たない対象の起動を期待する場合には、Dependabot の PR の答えが無い。そのため、それらの場合では、`dependabot_merged` が PR を読めず、関数 `consider` が対象を起動しないので、場合が落ちる。落ちる今の場合は、`manual` と `manual_stuck` と `retry_unavailable` と、`dependabot` と `fails` の5つである。`dependabot` と `fails` が落ちるのは、このタスクを終えた時点では、週次監査の形 `trigger` がまだ `collect_stuck` を呼ぶためである。Claude は、この5つの場合に、タスク 3.1 で足した `pulls/<番号>` の分岐が返す、Dependabot の PR の今の head のコミットの答えを足す。Claude は、偽の `gh` に、閉じた Claude の変更の PR の一覧(`pulls?state=closed&head=`)に答える分岐を、今の分岐 `*/pulls\?*` より前に足す。
  - 完了の確かめ方: `run-tests.sh` で流した `test-claude-auto-fix-dispatch.sh` の場合が、前からある場合も含めてすべて通る
  - 受入基準とテストの対応: 要件3の受入基準4と要件4の受入基準2のうち、マージされた Claude の変更の PR と同じ head のコミットについて Claude を動かさないことは、テストの「マージされた Claude の変更の PR の目印の SHA が今の head と同じなら、形 dependabot でも形 manual でも起動しない」「目印の SHA が今の head と違えば起動する」「マージされていないか、ラベルが無いか、fork のブランチの PR の目印は数えない」「閉じた Claude の変更の PR を読めなければ ::error:: の行を出して起動しない」で確かめる
  - _要件: 3.4, 4.2_
  - _対象の部品: claude-auto-fix-dispatch.sh_
  - _依存: 2.1, 3.1_

- [ ] 3.3 週次監査と1時間ごとの定期実行でも、先に検査を動かし直すようにする

  Claude は、置き場所の `claude-auto-fix-dispatch.sh` の形 `trigger` の週次監査と形 `retry` を、設計の同じ部品の節の「形ごとの動き」のとおりに直す。`claude-auto-fix-dispatch.sh` は、週次監査の形 `trigger` と1時間ごとの定期実行の形 `retry` で、`collect_stuck` の代わりに `pass_dependabot` を呼び、鍵の取り替えを求める Issue が開いているときも検査の動かし直しだけを行う。形 `manual` は今のまま `collect_stuck` を呼ぶ。Claude は、スクリプトの先頭の説明のコメントを、4つの形に合わせて直す。Claude は、`test-claude-auto-fix-dispatch.sh` の今の場合 `dependabot` と `fails` のうち、週次監査の形 `trigger` で止まった Dependabot の PR がすぐ起動されることを期待するところを、新しい動きに合わせて直す。新しい動きでは、`claude-auto-fix-dispatch.sh` は、先に検査を動かし直し、一度動かし直された検査がまた赤なら、その PR の対象ごとの実行を起動する。Claude は、直したあとも、直しても緑にならない5つの検査だけの PR が外れることを確かめる、今の場合の意図を残す。Claude は、今の場合 `key_closed` と `recollect_filters` を直さない。この2つの場合には Dependabot の PR が無いためである。Claude は、`test-claude-auto-fix-dispatch.sh` に場合を足す。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-dispatch.sh` の場合が、前からある場合も含めてすべて通る
    - 実装のメモの「静的解析の道具」のとおりに流した shellcheck の指摘が0件である。Claude は、shellcheck を、置き場所を重ねたリポジトリの写しで流す
  - 受入基準とテストの対応: 次の4つである
    - 要件4の受入基準1(週次監査でも、先に検査を動かし直してから Claude を動かす)は、テストの「週次監査の形 trigger で、一度も動かし直されていない検査を先に動かし直し、起動しない」で確かめる
    - 要件1の受入基準3と要件3の受入基準3のうち、検査の終わりを見逃しても1時間ごとに見つけることは、テストの「1時間ごとの形 retry で、一度も動かし直されていない検査を先に動かし直し、起動しない」「1時間ごとの形 retry で、一度動かし直されてまた赤の PR について起動する」で確かめる
    - 要件4の受入基準2(所有者の手での起動では、検査を動かし直さずに Claude を動かす)は、テストの「形 manual では動かし直しの API を呼ばずに起動する」で確かめる
    - 要件3の受入基準3と要件4の受入基準3のうち、鍵の取り替えを求める Issue が開いている間の決まりは、テストの「鍵の取り替えを求める Issue が開いているとき、形 retry で鍵を確かめる1つのほかは起動せず、検査を動かし直す」「鍵の取り替えを求める Issue が開いていて今日の対象ごとの実行があるとき、形 retry で何も起動せず、検査を動かし直す」「鍵の取り替えを求める Issue が開いているとき、週次監査の形 trigger で CodeQL の警告を集めず、検査を動かし直す」で確かめる
  - _要件: 1.3, 3.3, 4.1, 4.2, 4.3_
  - _対象の部品: claude-auto-fix-dispatch.sh_

- [ ] 4. ワークフローが、Dependabot の PR の検査の終わりで振り分けのスクリプトを動かすようにする
- [ ] 4.1 8つのワークフローの終わりをきっかけに足し、run-branch ジョブが Dependabot のブランチの PR の実行だけで動くようにする (並行可)

  Claude は、置き場所の `claude-auto-fix.yaml` を、設計の「claude-auto-fix.yaml」の部品の節の「いつ動くか」のとおりに直す。`on.workflow_run.workflows` に8つのワークフローを足し、run-branch ジョブに設計の式の `if` を足す。Claude は、ワークフローの先頭の説明のコメントも直す。Claude は、`test-claude-auto-fix-workflows.sh` の関数 `runs` に、`contains(fromJSON('<JSON の配列>'), <式>)` と `startsWith(<式>, '<文字列>')` を jq の式に直す決まりを足し、関数 `wr` に `head_repository.full_name` と `head_branch` と `event` と `github.repository` を足す。Claude は、今の「workflow_run は4つのワークフローの completed である」の場合と「run-branch ジョブが if を持たない」の場合を、`on.workflow_run.workflows` に足した8つのワークフローと、run-branch ジョブに足した `if` に合わせて直し、場合を足す。
  - 完了の確かめ方: `run-tests.sh` で流した `test-claude-auto-fix-workflows.sh` の場合が、前からある場合も含めてすべて通る
  - 受入基準とテストの対応: 次の3つである
    - 要件1の受入基準1と要件3の受入基準2のうち、Dependabot の PR の必須の検査が終わったときに仕組みが起動することは、テストの「workflow_run は今の4つと CAF_CHECK_WORKFLOWS を合わせたワークフローの completed である」で確かめる
    - 要件5の受入基準4(利用者が書いたものをきっかけに動かない)は、テストの「run-branch ジョブは、fork のブランチと Dependabot でないブランチと push の実行で飛ばされ、Dependabot のブランチの pull_request の実行と、今の4つのきっかけと、定期実行と、手での起動で動く」で確かめる
    - 要件5の受入基準4のうち、run-branch ジョブがほかの決まりを今のまま守ることは、テストの「run-branch ジョブの if が設計の式と同じで、権限と checkout とテストの手順と打ち切りの時間とジョブの env は今のとおりである」で確かめる
  - _要件: 1.1, 3.2, 5.4_
  - _対象の部品: claude-auto-fix.yaml_
  - _依存: 2.2_

- [ ] 4.2 dispatch ジョブが形 dependabot を選び、形 dependabot の実行を1つずつ動かすようにする

  Claude は、置き場所の `claude-auto-fix.yaml` の dispatch ジョブを、設計の同じ部品の節の「いつ動くか」の同時実行の組と「呼び出し方」のとおりに直す。Dispatch targets の手順は、今の4つのきっかけのワークフローの終わりでは `trigger` を、ほかの `workflow_run` では `dependabot` を引数にする。Test dispatch script の手順は、新しいスクリプトのテストも流す。Claude は、`test-claude-auto-fix-workflows.sh` の、きっかけのワークフローの名前を `W0` にした `workflow_run` で `trigger` を期待する今の場合と、「同時実行の組が無い」の場合を、直した Dispatch targets の手順の引数の選び方と、dispatch ジョブに足した同時実行の組に合わせて直し、場合を足す。
  - 完了の確かめ方: 次の2つが起きる
    - `run-tests.sh` で流した `test-claude-auto-fix-workflows.sh` の場合が、前からある場合も含めてすべて通る
    - 実装のメモの「静的解析の道具」のとおりに流した actionlint と shellcheck の指摘が0件である。Claude は、actionlint に置き場所の2つのワークフローを重ねた写しを渡し、shellcheck を、置き場所を重ねたリポジトリの写しで流す
  - 受入基準とテストの対応: 次の3つである
    - 要件1の受入基準1のうち、Dependabot の PR の検査の終わりで振り分けのスクリプトを形 dependabot で動かすことは、テストの「今の4つのきっかけのワークフローの終わりでは trigger を、ほかの workflow_run では dependabot を引数にする」で確かめる
    - 要件4の受入基準1と要件5の受入基準2のうち、週次監査の実行を取り消さず、動いている実行を止めないことは、テストの「同時実行の組の group の式が設計の式と同じで、cancel-in-progress が false である」で確かめる
    - 要件2の受入基準1のうち、仕組みが新しいスクリプトのテストを流してから動くことは、テストの「Test dispatch script の手順が test-claude-auto-fix-dependabot-rerun.sh を流す」で確かめる
  - _要件: 1.1, 2.1, 4.1, 5.2_
  - _対象の部品: claude-auto-fix.yaml_

- [ ] 5. 所有者が読む文書に、新しいきっかけと、仕組みが何をしたかを読む場所を書く
- [ ] 5.1 README のワークフローの一覧と図と、監査手順の「Dependabot のPRが赤いとき」の節を書き直す (並行可)

  Claude は、`README.md` と `doc/開発フロー/監査手順.md` を、設計の「README.md と 監査手順.md」の部品の節と「ファイルの構成」の README の項のとおりに、本来の場所で直す。README の表の `claude-auto-fix.yaml` の行には、新しいきっかけと、赤の検査を1回動かし直してから Claude を動かすことを書く。README の Mermaid の図には、claude-auto-fix のノードと2本の点線の矢印を足す。監査手順には、仕組みが検査を動かし直し、また赤なら1時間ほどで Claude を動かすことと、Actions の画面の Claude Auto Fix の実行のまとめで、仕組みが PR ごとに何をしたかを読めることを書く。
  - 完了の確かめ方: 次の3つが起きる
    - README の表の `claude-auto-fix.yaml` の行に、必須の検査の8つのワークフローの完了と、Dependabot のブランチの PR の実行だけで動くことと、赤の検査を1回動かし直すことが書いてある
    - README の Mermaid の図に、claude-auto-fix のノードと、設計に書いた2本の点線の矢印がある
    - 監査手順の「Dependabot のPRが赤いとき」の節に、Actions の画面で Claude Auto Fix の実行を開き、まとめの行を読む手順が書いてある
  - 受入基準とテストの対応: 要件6の受入基準2のうち、所有者が記録を読む場所を知ることは、このタスクの完了の確かめ方で文書を読んで確かめる
  - _要件: 6.2_
  - _対象の部品: README.md と 監査手順.md_

- [ ] 6. 所有者が置いたファイルで全体を確かめ、出荷する
- [ ] 6.1 所有者に置き場所のファイルを置いてもらい、置いた場所ですべてのテストと検査を流す

  Claude は、作業フォルダに移る `cd` と、置き場所の `dot-github/` のファイルを本来の `.github/` に写す `cp -r` を、`&&` でつないだコマンドを1つ所有者に示し、そのコマンドでファイルを置くよう所有者に頼む。依頼には、Claude が `.github/` に書けないことを添える。所有者が置いたら、Claude は、置いたファイルが置き場所のファイルと同じかを `cmp` で確かめる。Claude は、本来の場所で、この spec で作るか変えた6つのテストのファイルと、shellcheck と actionlint を流す。
  - 完了の確かめ方: 次の3つが起きる
    - 所有者が置いたファイルが、置き場所のファイルとすべて同じである
    - x86_64 の alpine のコンテナで、本来の場所から流した6つのテストのファイルの場合が、すべて通る
    - 実装のメモの「静的解析の道具」のとおりに流した shellcheck と actionlint の指摘が0件である。Claude は、shellcheck を本来の場所で流す
  - 受入基準とテストの対応: このタスクの `_要件:_` の行の受入基準とテストの対応は、各タスクの受入基準とテストの対応のとおりである。Claude は、このタスクで、それらのテストを、所有者が置いた本来の場所でまとめて流し直す
  - _要件: 1.1, 1.2, 1.3, 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 3.1, 3.2, 3.3, 3.4, 4.1, 4.2, 4.3, 5.1, 5.2, 5.3, 5.4, 6.1, 6.2_
  - _依存: 2.1, 2.2, 2.3, 2.4, 3.1, 3.2, 3.3, 4.1, 4.2, 5.1_

- [ ] 6.2 実装の PR の本文に、マージのあとの確認の手順を書いて出荷する

  Claude は、`/ship-it` で、実装の PR を作る。Claude は、PR の本文に、`Spec: .kiro/specs/dependabot-red-pr-hourly-fix` と `Refs: #1014` と、設計の「テストの方針」の「実機での確認」の手順を、「マージのあとにすること」として書く。Claude は、実装のメモの「設計の文との食い違い」に書いたことを、PR の本文にも書く。この PR は `.github/` を変えるので、所有者が承認するまでマージされない。
  - 完了の確かめ方: 次の4つが起きる
    - 実装の PR の本文に、`Spec:` と `Refs:` の行と、「マージのあとにすること」の手順がある
    - push したあとの GitHub のブランチの画面に、README の Mermaid の図が表示される
    - 「マージのあとにすること」の手順に、Dependabot の PR が赤くなったときに、所有者が Actions の画面で Claude Auto Fix の実行を開き、「検査を動かし直した」の行と「動かし直しを終えた」の行と、対象ごとの実行を起動した行を読むことと、行が無いときに何をするかが書いてある
    - 実装の PR の必須の検査のうち、所有者の承認を待つ検査のほかが緑である
  - 受入基準とテストの対応: 要件6の受入基準2のうち、GitHub が実際に仕組みを起動し、所有者が Actions の画面で記録を読めることは、テストでは確かめられない。このタスクでは、Claude が、所有者がマージのあとに確かめる手順を PR の本文に書く
  - _要件: 6.2_

## 実装のメモ

- 置き場所: Claude は、`.github/` の下に置くファイルを、`.claude/.state/dependabot-red-pr-hourly-fix/place-1/dot-github/` の下に、`.github/` と同じ並びで作る。`settings.json` の `deny` の `.github/**` が Claude の Edit と Write を止めるためである。名前を `dot-github` にするのは、置き場所の中の `.github/` にも `deny` が当たるためである。`.claude/.state/` は `.gitignore` に当たるので、置き場所はコミットされない
- `README.md` と `doc/` の下の文書と `.kiro/specs/` の下のファイルは、Claude が本来の場所に書く
- テストを流す環境: `.github/scripts/tests/` のテストは `jq` を使い、ワークフローのテストは `yq` も使う。この PC の Git Bash には `jq` と `yq` が無いので、Git Bash ではテストを流せない。そのため、Claude は、設計の「テストの方針」の「実装する PC のシェル」と「x86_64 の Linux のコンテナ」の2つのうち、x86_64 の alpine のコンテナだけでテストを流す。この PC の Docker の CPU は x86_64 で、`ubuntu-24.04` のランナーと同じである。Claude は、設計の「テストの方針」の「実装する PC のシェル」と「x86_64 の Linux のコンテナ」の2つのうち、x86_64 の alpine のコンテナだけでテストを流したことを、実装の PR の本文に書く
- 静的解析の道具: actionlint は、guardrails.yaml と同じ `rhysd/actionlint:1.7.12` のイメージで流す。shellcheck は、`.github/CLAUDE.md` と同じ `koalaman/shellcheck:v0.11.0` のイメージで流す。shellcheck には、置き場所を重ねたリポジトリの写しか本来の場所の、すべての `.sh` を一度に渡す。すべての `.sh` を一度に渡すのは、変えたファイルだけを渡すと、shellcheck が `. "$LIB"` で読み込む先のファイルをたどらないためである。変えたファイルだけを渡したときは、CI の shellcheck だけが警告を出す
- この spec は `frontend/` `backend/` `terraform/` を変えないので、大きなまとまりの最後のタスクで流す verify のスキルは無い。代わりに、Claude は、シェルのスクリプトかワークフローを変えたまとまりの最後のタスクで、shellcheck と actionlint を流す
- 設計の文との食い違い: 実装の途中で、設計の文のとおりに作ると要件を満たせないところが見つかったときは、Claude は、ここに1件1行で書く
- 実物での確認のために Claude が所有者に頼むことは、ファイルを置くタスク 6.1 のコマンドの1つだけである

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
