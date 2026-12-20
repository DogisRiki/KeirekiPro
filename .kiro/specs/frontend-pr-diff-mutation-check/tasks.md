# タスク

- [x] 1. 変えた行を求め、Stryker の設定を作る
- [x] 1.1 変えた行を求めるサブコマンドを作る

  Claude は、検査のスクリプト `frontend-mutation-diff.sh` を作り、サブコマンド `lines` と、引数の誤りで終了コード2を返す入口を書く。Claude は、テスト `test-frontend-mutation-diff.sh` を `lib-test.sh` の形で作り、一時の git のリポジトリで `lines` を確かめる場合を足す。Claude は、このテストをコンテナで流すコマンドを、テストのファイルの冒頭に書く。そのコマンドは、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドの `apk add` に `git` を足し、`/w/frontend/stryker.config.json` を `/t/frontend/` に写す形にする。テストが一時の git のリポジトリを作り、`frontend/stryker.config.json` の `mutate` を読むためである。
  - 完了の確かめ方: テスト `test-frontend-mutation-diff.sh` の、名前が `lines:` で始まる場合と、場合「引数の誤りで終了コード2を返す」が通る
  - 受入基準とテストの対応: 要件1の受入基準1(テストのファイルと API の定義から作ったファイルを測らない)は、場合「lines: テストのファイルと生成したファイルと src の外のファイルを除く」と「lines: 除外の一覧が stryker.config.json の mutate と同じ」で確かめる。要件1の受入基準2(足した行と書き換えた行を測り、消しただけの行を測らない)は、場合「lines: 足した行を集める」「lines: 書き換えた行を集める」「lines: 消しただけの行を集めない」「lines: 名前だけを変えたファイルの行を集めない」で確かめる。要件1の受入基準4(測る行が無いときは成功で終わる)のうち、変えた行が無いと分かることは、場合「lines: 変えた行が無ければ空の JSON を書く」で確かめる。Claude は、加えて、場合「lines: 隣り合う範囲と重なる範囲をまとめる」と「lines: 引用符で囲まれたパスで失敗する」を足す
  - _要件: 1.1, 1.2, 1.4_

- [x] 1.2 Stryker の設定を作るサブコマンドを作る

  Claude は、検査のスクリプトに、サブコマンド `config` を足す。`config` は、`frontend/stryker.config.json` を写し、`mutate` `plugins` `ignorers` `reporters` の4つだけを差し替えた設定を書く。
  - 完了の確かめ方: テスト `test-frontend-mutation-diff.sh` の、名前が `config:` で始まる場合がすべて通る
  - 受入基準とテストの対応: 要件1の受入基準1(変えた行の変異を測る)のうち、変えたファイルだけを Stryker の変異の対象にし、Ignorer を設定に入れることは、場合「config: 4つの値だけを差し替える」で確かめる。ほかの値を元のまま写すことは、場合「config: ほかの値を元のまま写し、incremental を書かない」で確かめる
  - _要件: 1.1_

- [x] 1.3 変えた行に重ならないノードを外す Ignorer を作る (並行可)

  Claude は、Stryker の Ignorer のプラグイン `stryker-changed-lines-ignorer.mjs` を作る。Claude は、テスト `test-stryker-changed-lines-ignorer.sh` を作り、node でプラグインを読み込んで、偽のノードを渡す場合を足す。Claude は、このテストをコンテナで流すコマンドを、テストのファイルの冒頭に書く。そのコマンドは、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドの `apk add` に `nodejs` を足した形にする。Claude は、`.github/CLAUDE.md` を変えない。node が無いときは、テストは飛ばさずに失敗で終わる。
  - 完了の確かめ方: テスト `test-stryker-changed-lines-ignorer.sh` の場合がすべて通る。`apk add` に `nodejs` を足さないコンテナで流すと、テストが失敗で終わる
  - 受入基準とテストの対応: 要件1の受入基準1(変えた行の変異を測る)は、場合「変えた行に重なるノードを外さない」と「変えた行に重ならないノードを理由付きで外す」で確かめる。要件1の受入基準3(変えた行を一部に含む複数行の式の変異を測る)は、場合「10行目から20行目のノードの15行目だけを変えたときに外さない」で確かめる。外し方の誤りを成功として残さないことは、場合「位置の無いノードを外さない」「環境変数が無いときに例外を投げる」「変えた行の JSON を読めないときに例外を投げる」「ファイルの名前を取れないときに例外を投げる」「変えた行の JSON に無いファイルで例外を投げる」で確かめる
  - _要件: 1.1, 1.3_
  - _対象の部品: stryker-changed-lines-ignorer.mjs_

- [x] 2. 結果を数え、生き残った変異の一覧と要約を書く
- [x] 2.1 一覧を書く関数と、結果を確かめる関数を作る

  Claude は、`lib-frontend-mutation-diff.sh` を作り、関数 `fmd_survivor_markdown` と `fmd_validate_result` を書く。Claude は、2つの関数を確かめる場合を、テスト `test-frontend-mutation-diff.sh` に足す。
  - 完了の確かめ方: テスト `test-frontend-mutation-diff.sh` の、名前が `markdown:` か `validate:` で始まる場合がすべて通る
  - 受入基準とテストの対応: 要件2の受入基準2(生き残った変異ごとに、ファイルの名前と行の番号と、書き換える前と後のコードを表示する)は、場合「markdown: 変異ごとに見出しとコードを書く」「markdown: バッククォートを含むコードのフェンスを長くする」「markdown: 生き残り方を書き分ける」「markdown: 20行で切ったコードを、省いた行の1行も含めてフェンスの中に書く」で確かめる。要件3の受入基準1(Issue に生き残った変異の一覧が載る)のうち、Issue に載せる前に成果物を確かめることは、場合「validate: データの形に合う result.json を通す」と、design.md の「fmd_validate_result が確かめる決まり」の10の決まりごとに1つずつ足す「validate: <決まり>に外れた result.json を落とす」で確かめる
  - _要件: 2.2, 3.1_

- [x] 2.2 結果を数えて result.json を書く

  Claude は、検査のスクリプトが `lib-frontend-mutation-diff.sh` を読み込むようにする。Claude は、検査のスクリプトに、サブコマンド `report` のうち、`status` を design.md の10の判断で決め、`mutation.json` を数えて `result.json` を書く部分を足す。`report` は、`mutation.json` があれば、出力のフォルダに写す。テストは、場合ごとに偽の `mutation.json` を jq で作る。
  - 完了の確かめ方: テスト `test-frontend-mutation-diff.sh` の、名前が `report:` で始まる場合がすべて通る
  - 受入基準とテストの対応: 要件2の受入基準1(測った数と、気づいた数と、生き残った数)は、場合「report: 状態ごとに数える」で確かめる。この場合は、`Killed` と `Timeout` を気づいた数に、`Survived` と `NoCoverage` を生き残った数に数え、`CompileError` と `RuntimeError` と `Ignored` を測った数に入れないことを確かめる。要件2の受入基準3(生き残った変異があっても成功で終わる)は、場合「report: 生き残った変異があっても measured にする」で確かめる。要件2の受入基準4(測り終えられなかったときだけ失敗で終わり、理由を表示する)は、場合「report: 変えた行を求めるステップの失敗で failed にする」「report: 準備の失敗で failed にする」「report: 設定の失敗で failed にする」「report: 終了コード124で時間の上限の理由を書く」「report: 0でない終了コードで理由を書く」「report: mutation.json が無ければ failed にする」「report: Pending の変異で failed にする」「report: 変えた行に重ならない変異で failed にする」「report: 変えた行の一覧に無いファイルで failed にする」で確かめる。要件1の受入基準4(測る行が無いときは成功で終わる)は、場合「report: 変えた行が無ければ no-lines にする」で確かめる。要件3の受入基準1(Issue に生き残った変異の一覧が載る)のうち、Issue のスクリプトが成果物を確認に通せることは、場合「report: 20行を超えるコードを切る」「report: 3900文字を超えるコードを切って validate に通る」「report: 5001件の生き残った変異を5000件にして validate に通る」で確かめる
  - _要件: 1.4, 2.1, 2.3, 2.4, 3.1_

- [x] 2.3 要約を書く

  Claude は、`report` に、`summary.md` を design.md のデータの形の「要約」のとおりに書く部分を足す。
  - 完了の確かめ方: テスト `test-frontend-mutation-diff.sh` の、名前が `summary:` で始まる場合がすべて通る
  - 受入基準とテストの対応: 要件2の受入基準1(3つの数を表示する)は、場合「summary: 数の表を書く」で確かめる。要件2の受入基準2(生き残った変異の一覧を表示する)は、場合「summary: 生き残った変異の一覧を書く」「summary: 900000バイトを超える一覧を切り、残りの件数と続きの場所を書く」「summary: 書かなかった変異の件数と mutation.json を書く」で確かめる。要件1の受入基準4(測る行が無いことを表示する)は、場合「summary: no-lines で測る行が無いことを書く」で確かめる。要件2の受入基準4(測り終えられなかった理由を表示する)は、場合「summary: failed で理由を書く」で確かめる
  - _要件: 1.4, 2.1, 2.2, 2.4_

- [x] 3. 検査のサブコマンドと Stryker を、本物の frontend で通して動かす

  Claude は、design.md の「テストの方針」の「手元の結合の確認」の手順で、`lines` と `config` と Stryker と `report` を、本物の frontend で順に動かす。Claude は、変えた行を求めて Stryker の設定を作るタスク1と、結果を数えて一覧と要約を書くタスク2の変更をコミットしたあとにこの確認を動かし、`git archive HEAD` で、HEAD のコミットの中身を作業フォルダの外に写す。Claude は、コンテナの中で動かす手順を作業フォルダの外のシェルのスクリプトに書き、Bash の `run_in_background` で動かす。依存を入れて Stryker を動かすと、かかる時間が2分を超えるためである。Claude は、確かめた結果を、この tasks.md の節「## 実装のメモ」に書く。
  - 完了の確かめ方: 写しの `mutation.json` で、`Ignored` でない変異の行が、すべて変えた行に重なる。変えた行を一部に含む複数行の式の変異が、`Ignored` でない。`result.json` が `fmd_validate_result` に通り、`status` が `measured` になり、測った数が1以上である。節「## 実装のメモ」に、測った数と、複数行の式の変異の行と、使ったイメージのダイジェストが書いてある
  - 受入基準とテストの対応: 要件1の受入基準1(変えた行の変異を測る)と受入基準3(変えた行を一部に含む複数行の式の変異を測る)は、本物の Stryker と Ignorer を組み合わせて動かすこの確認で確かめる
  - _要件: 1.1, 1.3_

- [x] 4. PR ごとの検査のワークフローを作る

  Claude は、`frontend-mutation-diff.yaml` を、design.md の部品「frontend-mutation-diff.yaml」の手順1から8のとおりに作る。手順6で `report` に渡す環境変数のうち、`FMD_LINES` は `$RUNNER_TEMP/fmd/changed-lines.json`、`FMD_MUTATION` は Stryker の既定の出力の `$GITHUB_WORKSPACE/frontend/reports/mutation/mutation.json`、`FMD_OUT` は `$RUNNER_TEMP/fmd/out` にする。Claude は、`actions.lock` を手で書き換えない。push のあとに、Relock Actions が `actions.lock` を作り直す。
  - 完了の確かめ方: actionlint(`guardrails.yaml` の「Lint workflows (actionlint)」と同じコマンド)と、zizmor(`.github/CLAUDE.md` の「zizmor の指摘を直す」のコマンド)と、`check-action-pinning.sh` が、手元で指摘無しに終わる
  - 受入基準とテストの対応: 要件1の受入基準5(`frontend/` の下のファイルを変えない PR では動かない)は、ワークフローの `paths` が `frontend/**` だけであることを読んで確かめる。要件1の受入基準6(push のたびに測り直す)は、`synchronize` と、同時実行の組と `cancel-in-progress: true` を読んで確かめ、節「## 実装のメモ」の「出荷のときの確認」で実行を見て確かめる。要件2の受入基準5(必須の検査に入らない)と要件5の受入基準4(所有者が受け入れるまで下限を足さない)は、`git diff origin/main -- .github/audit/required-checks.json` の出力が空であることと、最後の手順が `status` の `failed` と空のときだけジョブを失敗にすることを読んで確かめる。要件1の受入基準1(変えた行の変異を測る)と受入基準4(測る行が無いときは成功で終わる)、要件2の受入基準1(3つの数を表示する)と受入基準3(生き残った変異があっても成功で終わる)と受入基準4(測り終えられなかったときだけ失敗で終わる)は、変えた行と設定を扱うタスク1と、結果を数えるタスク2のテストで確かめ、加えて「出荷のときの確認」で確かめる
  - _要件: 1.1, 1.4, 1.5, 1.6, 2.1, 2.3, 2.4, 2.5, 5.4_

- [x] 5. 2種類の Issue を作るスクリプトを作る
- [x] 5.1 PR の番号を求めるサブコマンドを作る (並行可)

  Claude は、Issue のスクリプト `frontend-mutation-issue.sh` を作り、`lib-frontend-mutation-diff.sh` を読み込む入口と、サブコマンド `resolve-push` と `resolve-run` を書く。スクリプトは、`gh` の呼び出しを1回ごとに60秒で打ち切る。Claude は、テスト `test-frontend-mutation-issue.sh` を作り、`gh` を偽物に差し替える。偽の `gh` は、場合ごとに用意した JSON と成果物を返し、呼ばれた引数を記録する。Issue を作るかどうかの判定と、2種類の Issue を作る処理を確かめるタスク5.2から5.4の場合も、この偽の `gh` を使う。Claude は、このテストをコンテナで流すコマンドを、テストのファイルの冒頭に書く。そのコマンドは、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドの `apk add` に `tzdata` を足した形にする。alpine には時間帯の情報が無く、提案する作業の Issue を作るタスク5.4で `TZ=Asia/Tokyo` を指定しても、エラーも警告も出さずに UTC の時刻で日が求められるためである。
  - 完了の確かめ方: テスト `test-frontend-mutation-issue.sh` の、名前が `resolve-push:` か `resolve-run:` で始まる場合がすべて通る
  - 受入基準とテストの対応: 要件3の受入基準1(マージされた PR の Issue が残る)のうち、マージのコミットから PR を求めることは、場合「resolve-push: マージのコミットから PR を選ぶ」と「resolve-push: 合う PR が無ければ何も書かない」で確かめる。要件3の受入基準2(最後のコミットを測った結果だけを使う)のうち、成果物の PR の番号を実行のコミットと突き合わせることは、場合「resolve-run: head.sha の違う成果物の番号を捨てる」「resolve-run: 検査のワークフローでない実行を捨てる」「resolve-run: 成功でない実行を捨てる」で確かめる
  - _要件: 3.1, 3.2_
  - _対象の部品: frontend-mutation-issue.sh_
  - _依存: 2.1_

- [x] 5.2 Issue を作るかどうかを判定する

  Claude は、サブコマンド `survivors` の、design.md の部品「frontend-mutation-issue.sh」に書いた手順1から5を書く。手順1から5は、PR がマージされたか、同じ PR の Issue がすでにあるか、最新の検査の実行が成功で終わったか、成果物が確認に通るか、生き残った変異があるかを順に確かめ、Issue を作るかどうかを決める手順である。
  - 完了の確かめ方: テスト `test-frontend-mutation-issue.sh` の、下に挙げた `survivors:` の場合がすべて通る
  - 受入基準とテストの対応: 要件3の受入基準2(最後のコミットを測った結果だけを使う)は、場合「survivors: run_started_at で最新の実行を選ぶ」で確かめる。要件3の受入基準3(1つの PR に Issue は1つ)は、場合「survivors: HTML のコメントのある Issue があれば作らない」と「survivors: github-actions[bot] でない利用者が書いた HTML のコメントでは止まらない」で確かめる。要件3の受入基準4(生き残った変異が無い PR と、マージされずに閉じた PR では残らない)は、場合「survivors: マージされていない PR では作らない」「survivors: 生き残った変異が0なら作らない」「survivors: no-lines なら作らない」で確かめる。要件3の受入基準5(最後のコミットの検査が測り終えられなかった PR では残らない)は、場合「survivors: 最新の実行が成功でなければ、前の実行が成功でも作らない」と「survivors: 終わっていない実行では作らない」で確かめる。design.md の「安全」の節の確認は、場合「survivors: 確認に通らない成果物で1で終わる」と「survivors: PR で変えていないファイルの変異で1で終わる」で確かめる
  - _要件: 3.2, 3.3, 3.4, 3.5_

- [x] 5.3 テストを足す作業の Issue を作る

  Claude は、`survivors` の手順6を書き、`survivors` が design.md のデータの形の「テストを足す作業の Issue の本文」のとおりに Issue を作るようにする。
  - 完了の確かめ方: テスト `test-frontend-mutation-issue.sh` の、下に挙げた `survivors:` の場合がすべて通る
  - 受入基準とテストの対応: 要件3の受入基準1(Issue に PR の番号と、要約と同じ一覧が載る)は、場合「survivors: 題名とラベルと4つの節で Issue を作る」で確かめる。この場合は、本文の一覧が `fmd_survivor_markdown` の出力と同じであることと、本文に PR の番号とスキルの名前 `frontend-mutation-diff` があることを確かめる。Claude は、加えて、場合「survivors: 書かなかった変異の件数を書く」を足す。要件3の受入基準3(1つの PR に Issue は1つ)は、場合「survivors: 本文の1行目に HTML のコメントを書く」で確かめる。長い本文の扱いは、場合「survivors: 65536文字を超える本文を変異ごとに分けてコメントに書く」と「survivors: コメントに失敗したら1で終わる」で確かめる
  - _要件: 3.1, 3.3_

- [x] 5.4 提案する作業の Issue を作る

  Claude は、サブコマンド `trial` を、design.md の部品「frontend-mutation-issue.sh」と、データの形の「提案する作業の Issue の本文」のとおりに書く。
  - 完了の確かめ方: テスト `test-frontend-mutation-issue.sh` の、名前が `trial:` で始まる場合が、テストのファイルの冒頭に書いたコマンドで流してすべて通る
  - 受入基準とテストの対応: 要件5の受入基準1(検査が main に入ったときに Issue が残り、入った日と4週間後の日が載る)は、場合「trial: HTML のコメントのある Issue があれば作らない」「trial: 閉じた Issue も探す」「trial: 最も古いコミットの日と28日後の日を日本の時刻で求める」「trial: 題名とラベルと本文の節で Issue を作る」で確かめる。日を求める場合には、UTC では前の日になる時刻のコミットを入れる
  - _要件: 5.1_

- [x] 6. Issue のワークフローをつなぎ、スクリプトのテストを CI で流す
- [x] 6.1 テストを足す作業の Issue のワークフローを作る

  Claude は、`frontend-mutation-issue.yaml` を、design.md の部品「frontend-mutation-issue.yaml」のとおりに作る。Claude は、`workflow_run` の行に、design.md に書いた zizmor の注釈を付ける。
  - 完了の確かめ方: actionlint と zizmor と `check-action-pinning.sh` が、手元で指摘無しに終わる。ジョブ `file` が、テスト `test-frontend-mutation-issue.sh` を流してから `survivors` を呼ぶ
  - 受入基準とテストの対応: 要件3の受入基準1から5(生き残った変異のある PR が main に入ったら、テストを足す作業を Issue に残す)は、PR の番号を求めるタスク5.1と、Issue を作るかどうかを判定するタスク5.2と、テストを足す作業の Issue を作るタスク5.3のテストで確かめる。ワークフローが main への push で動いて成功することは、節「## 実装のメモ」の「マージのあとの確認」で確かめる。ワークフローが `workflow_run` で動いて成功することは、スキル `frontend-mutation-diff` の提案する作業の Issue の節で、Claude が提案の前に確かめる
  - _要件: 3.1, 3.2, 3.3, 3.4, 3.5_

- [x] 6.2 提案する作業の Issue のワークフローを作る (並行可)

  Claude は、`frontend-mutation-trial-issue.yaml` を、design.md の部品「frontend-mutation-trial-issue.yaml」のとおりに作る。
  - 完了の確かめ方: actionlint と zizmor と `check-action-pinning.sh` が、手元で指摘無しに終わる。ジョブが、テスト `test-frontend-mutation-issue.sh` を流してから `trial` を呼ぶ
  - 受入基準とテストの対応: 要件5の受入基準1(検査が main に入ったときに Issue が残り、入った日と4週間後の日が載る)は、提案する作業の Issue を作るタスク5.4のテストで確かめる。ワークフローが Issue を作ることは、節「## 実装のメモ」の「マージのあとの確認」で確かめる
  - _要件: 5.1_
  - _対象の部品: frontend-mutation-trial-issue.yaml_

- [x] 6.3 新しい3つのテストを、いつも流すテストの一覧に足す

  Claude は、`run-script-tests.sh` の配列 `ALWAYS` に、`test-frontend-mutation-diff.sh` と `test-frontend-mutation-issue.sh` と `test-stryker-changed-lines-ignorer.sh` を、名前の順の位置に足す。
  - 完了の確かめ方: テスト `test-run-script-tests.sh` の場合 `workflow` が通る。この場合は、`ALWAYS` の一覧のファイルがすべてあることを確かめる
  - 受入基準とテストの対応: 要件1の受入基準1(テストのファイルと API の定義から作ったファイルを測らない)のうち、`frontend/stryker.config.json` の `mutate` だけを変えた PR で除外の一覧の食い違いを見つけることは、場合「lines: 除外の一覧が stryker.config.json の mutate と同じ」が CI で流れることで確かめる。一覧に足したことは、場合 `workflow` で確かめる
  - _要件: 1.1_

- [ ] 7. Claude が2種類の Issue を進めるスキルを書き、`frontend/CLAUDE.md` と `tech.md` に PR ごとの検査のことを1文ずつ書き足す (並行可)

  Claude は、スキル `.claude/skills/frontend-mutation-diff/SKILL.md` を、design.md の部品「スキル frontend-mutation-diff」のとおりに書く。Claude は、スキルの説明の文に、ラベル `mutation-survivors` の Issue と提案する作業の Issue に着手するときに必ず使うことを書く。Claude は、テストを足す作業の Issue の節に、行の番号と書き換える前のコードだけでは書き換える場所が1つに決まらない変異の扱いを書く。そのような変異では、Claude は、成果物の `mutation.json` の、その変異の `location` を読んで場所を決める。Claude は、`frontend/CLAUDE.md` の変異テストの箇条と、`.kiro/steering/tech.md` のミューテーションの行に、design.md の「ファイルの構成」に書いた1文ずつを足す。
  - 完了の確かめ方: SKILL.md に、テストを足す作業の Issue の節と、提案する作業の Issue の節がある。確認役が、下に挙げた受入基準ごとに、対応する手順の文を SKILL.md の中に見つけられる。`frontend/CLAUDE.md` と `tech.md` の差分が、それぞれ1文の追加だけである
  - 受入基準とテストの対応: 要件4の受入基準1から6(Claude が、生き残った変異にテストを足し、足さなかった変異の理由を残す)と、要件5の受入基準2から5(試す期間が過ぎたあとの、Claude の提案の進め方)は、確認役が SKILL.md の手順の文を読み、受入基準ごとに対応する文があることを確かめる。このスキルには自動のテストが無い。Claude がスキルのとおりに動くことは、2種類の Issue に初めて着手した会話で確かめる
  - _要件: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 5.2, 5.3, 5.4, 5.5_
  - _対象の部品: スキル frontend-mutation-diff_

- [ ] 8. ラベル mutation-survivors を足す

  Claude は、はじめに、会話の作業フォルダで `git status --porcelain` に出るファイルをすべてコミットする。このコミットには、まだ追跡されていない spec のファイル(`spec.json` `requirements.md` `design.md` と `reviews/` の記録など)も、監査の記録として入れる。`gate-work.sh open` は、コミットしていない変更や追跡されていないファイルがあると止まるためである。Claude は、`git status --porcelain` の出力が空になったことを確かめてから、gate-work のスキルの手順で外の作業フォルダを開き、`.github/labels.json` にラベル `mutation-survivors` を足す。Claude は、欄を design.md の部品「ラベル mutation-survivors」のとおりにする。design.md に色の決めが無いので、Claude は、色を、ほかのラベルと重ならない `fbca04` にする。Claude は、このタスクのあとの作業を、外の作業フォルダで続ける。Claude は、タスクの行の `- [ ]` を `- [x]` に書き換えるときも、外の作業フォルダの側の tasks.md を書き換える。
  - 完了の確かめ方: 外の作業フォルダの `labels.json` に `mutation-survivors` が1件だけある。テスト `test-sync-labels.sh` を `gate-work.sh container` で流し、テスト `test-check-issue-labels.sh` を `gate-work.sh run` で流して、どちらも通る
  - 受入基準とテストの対応: 要件3の受入基準1と3(Issue に付けて探すラベル)は、テスト `test-sync-labels.sh` が通ることで、ラベルの同期が足したラベルを読めることを確かめる。ラベルが GitHub に作られたことは、節「## 実装のメモ」の「マージのあとの確認」で確かめる
  - _要件: 3.1, 3.3_

## 実装のメモ

- シェルのテストの流し方: 途中のタスクでは、Claude は、足した場合を `KP_TEST_CASE` で名前を選んで、テストのファイルの冒頭に書いたコンテナのコマンドで流す。冒頭にコマンドを書いていないテストは、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」のコマンドで流す。大きなまとまりのサブタスクがすべて終わったとき、Claude は、最後に終わったサブタスクの中で、そのまとまりで足したテストの全部の場合を、`.github/CLAUDE.md` の GitHub Actions の環境変数を入れた形でも流し、shellcheck を `.github/CLAUDE.md` のコマンドで流す。`(並行可)` の付いたサブタスクのあるまとまりでは、番号の最後のサブタスクが最後に終わるとは限らない。GitHub Actions の環境変数を入れた形には、テストのファイルの冒頭のコマンドが足した `apk add` の道具と、ファイルの写しを同じく足す
- 新しいファイルの検査: `check-action-pinning.sh` と `.github/CLAUDE.md` の shellcheck のコマンドは、`git ls-files` で検査するファイルを集める。kiro-impl はタスクの確認のあとにコミットするので、Claude は、新しく作ったファイルを先に `git add` してから、この2つを流す。Claude は、足したファイルの名前が `git ls-files` の出力にあることを確かめる
- 手元の結合の確認の結果(タスク3、2026-12-20、コミット 8f9f3c51 の写し): イメージは `node:26.15.1-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214`、pnpm は `packageManager` の 11.29.0、Stryker は 10.1.1 である。`frontend/src/features/admin/utils/announcementInput.ts` の108行(107〜109行の三項演算子の2行目)の、オブジェクトの欄の順だけを入れ替えた。
  - 結果: Stryker は1つのファイルに237の変異を作り、233を `Ignored`、4を `Killed` にした(Stryker の実行は45秒)。`result.json` は `fmd_validate_result` に通り、`status` は `measured`、測った数は4、気づいた数は4、生き残った数は0だった
  - `Ignored` でない変異の行: 102〜124行の `BlockStatement`、106〜109行の `ConditionalExpression`(`case "selected":`)、108行の `ObjectLiteral` と `StringLiteral` である。すべて108行に重なる。108行に重なる変異で `Ignored` のものは無かった。102〜124行と106〜109行の2つが、変えた行を一部に含む複数行の変異である(どちらも文の変異で、design.md のとおり式か文かによらず測る。107〜109行の三項演算子を丸ごと置き換える変異は、Stryker が作らない)
  - 列の数え方: 108行の `StringLiteral` は 63〜81 で、行の63文字目から80文字目が `"audience.userIds"` だった。`ObjectLiteral` は 19〜83 で、`{` が19文字目、`}` が82文字目だった。本物の mutation.json の列は、1始まりで end を含まない
  - 先に試した91行(90〜91行のアロー関数の2行目)の変更では、測った数は14、生き残った数は2だった。90〜91行の `ArrowFunction` の変異は `Ignored` だったが、理由は Ignorer ではなく `ignoreStatic` の「Static mutant」だった。複数行の式の確かめに使えないので、108行の変更で確かめ直した
- 列の数え方(タスク2.2の審査で分かったこと): `report` は、`original` を jq の文字列の切り出しで作り、コードポイントの位置で数える。Babel と Stryker の列は UTF-16 のコード単位で数えるので、同じ行の変異の前に絵文字など BMP の外の文字があると、切り出しが1文字ずれる。タスク3で、本物の mutation.json の列が1始まりで end を含まないことと合わせて確かめる
- shellcheck の SC2016: テストの一重引用符の中に、バッククォートで囲んだ文字と jq の `$` の変数を書くと、info の警告になる。JSON は `\u0060` で書き、jq は `limit` と `repeat` や `.` で書いて、変数を使わない
- 出荷のときの確認: Claude は、すべてのタスクの行の `- [ ]` を `- [x]` に書き換え、`/kiro-validate-impl` が GO を返したあとに出荷する。Claude は、`/ship-it` の「外の作業フォルダで作業しているときの手順」で PR を出す。PR の本文には、`Spec: .kiro/specs/frontend-pr-diff-mutation-check` と、上の手元の結合の確認の結果と、下の「マージのあとの確認」で確かめる項目1と項目2を書く。項目1は、提案する作業の Issue が作られることで、項目2は、この spec の PR のマージの push で Issue のワークフローが動き、成功で終わることである。PR を出したあと、Claude は、design.md の「テストの方針」の「マージの前に CI で動かす確認」のとおりに、一時のコミットで検査を確かめる。
  - 一時のコミットの前に、Claude は、PR で動いた Relock Actions の実行が終わるのを待ち、Relock Actions が足したコミットを `gate-work.sh git fetch origin` と `gate-work.sh git merge origin/<ブランチ>` で外の作業フォルダに取り込む。この PR はワークフローを足すので、Relock Actions が `actions.lock` を作り直してコミットする。Claude がこのコミットを取り込まないと、一時のコミットの push が拒まれる。Claude は、取り込んだコミットの差分を読み、足したワークフローのほかの記録が変わっていないことを確かめる(`.github/CLAUDE.md` の「lockfile を作り直す」)
  - 一時のコミットで変えるファイルは、`frontend/src/lib/` か `frontend/src/utils/` の下の、テストのある `.ts` のファイル1つにする。画面のファイルを変えると、画面のファイルの検査が所有者の画面確認を求めるためである。変える行は、変異の起きる式のある行にし、design.md のとおり、動きと lint の結果が変わらない書き方に変える
  - Claude は、一時のコミットと、それを戻すコミットを、外の作業フォルダで `gate-work.sh git add` と `gate-work.sh commit -F` で作り、`gate-work.sh push` で push する。push が脆弱性の審査を求めて止まったときは、Claude は、vuln-review のスキルに従う
  - 合格の条件: 一時のコミットの検査の実行が成功で終わり、要約に数の表がある。成果物の `result.json` が `fmd_validate_result` に通り、`status` が `measured` で、測った数が1以上である。成果物の `mutation.json` で、`Ignored` でない変異の行が、すべて一時のコミットで変えた行に重なる。戻したコミットの検査の実行が、`no-lines` で成功する。2つの実行の URL が PR の本文にある
  - 合格の条件に届かないときは、Claude は、所有者に PR の承認を頼まずに直す。Claude は、所有者に承認を頼む前に、一時のコミットを戻す
- マージのあとの確認: Claude は、`/ship-it` で PR のマージを見届けたあと、同じ会話で、design.md の「テストの方針」の「マージのあとの確認」の項目1と項目2を確かめる。確かめることは、提案する作業の Issue が1つあり、本文に検査が main に入った日とその28日後の日があること、マージの push で動いた「Frontend Mutation Issue」の実行が成功で終わり、テストを足す作業の Issue を作っていないこと、ラベル `mutation-survivors` が GitHub にあることである。Claude は、結果と実行の URL を、提案する作業の Issue のコメントに書く。design.md の「マージのあとの確認」の項目3は、マージのあとの frontend の PR で、検査の実行が終わったときに Issue のワークフローが `workflow_run` で動き、成功で終わることである。Claude は、項目3を、スキル `frontend-mutation-diff` の提案する作業の Issue の節で、提案の前に確かめる

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
