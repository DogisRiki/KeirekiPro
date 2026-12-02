## サイクル1 往復1(2026-12-02)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- タスク 1.1「写すファイルは claude-auto-fix.yaml ほか6つと、5つのテストのファイルである」: `.github/workflows/` と `.github/scripts/` と `.github/scripts/tests/` の Glob の結果 / 合っていた
- タスク 1.1「`.github/CLAUDE.md` の形で GitHub Actions の環境変数を渡す」: `.github/CLAUDE.md` 32-43行 / 合っていた
- タスク 2.1「準備のスクリプトの MERGE_HEAD は、種類 dependabot で reason が red-check でないときに決まる」: `.github/scripts/claude-auto-fix-prepare.sh` 154-177行、201-209行、221行 / 合っていた
- タスク 2.1「prepare ジョブの outputs と Ship の手順の env」: `.github/workflows/claude-auto-fix-target.yaml` 114-120行、892-907行 / 合っていた
- タスク 2.1「目印の行は marker_line で作る」: `.github/scripts/lib-claude-auto-fix.sh` 152-176行 / 合っていた
- タスク 3.1「テストは今と同じく偽の gh と本物の check-audit-dependabot-stuck.sh を使う」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 5-8行 / 合っていた
- タスク 3.1、3.2「前からある場合も含めてすべて通る」の前提になる偽の gh の答える先: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 106-138行。`actions/runs?head_sha=`、`pulls/<番号>`、`actions/runs/<ID>/jobs` に答える分岐が無く、`*) exit 1` に落ちる / タスクに書かれていない(T1-1-2)
- タスク 3.3「鍵の取り替えを求める Issue が閉じてから25時間のうちの集め直しで collect_stuck が動くことを期待する今の場合」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 953-971行(key_closed)、991-1010行(recollect_filters)。どちらにも Dependabot の PR は無く、collect_stuck が動くことを期待していない。週次監査の形 trigger で止まった PR の起動を期待する場合は、541-577行(dependabot)と 1013-1023行(fails の1つ目)である / 食い違っていた(T1-1-1)
- タスク 3.3「形 manual は今のまま collect_stuck を呼ぶ」「retry の集め直し」: `.github/scripts/claude-auto-fix-dispatch.sh` 495-529行、711-775行、777-802行 / 合っていた
- タスク 4.1「今の『workflow_run は4つのワークフローの completed である』の場合と『run-branch ジョブが if を持たない』の場合」「関数 runs と wr」: `.github/scripts/tests/test-claude-auto-fix-workflows.sh` 1164-1173行、1202-1216行、1298-1309行 / 合っていた
- タスク 4.2「W0 の workflow_run で trigger を期待する今の場合」「同時実行の組が無い」: `.github/scripts/tests/test-claude-auto-fix-workflows.sh` 1172行、1264-1283行 / 合っていた
- タスク 4.2「Test dispatch script の手順」: `.github/workflows/claude-auto-fix.yaml` 96-97行 / 合っていた
- 実装のメモ「actionlint は guardrails.yaml と同じ rhysd/actionlint:1.7.12、shellcheck は .github/CLAUDE.md と同じ koalaman/shellcheck:v0.11.0」: `.github/workflows/guardrails.yaml` 44行、54行、`.github/CLAUDE.md` 45-48行 / 合っていた
- 実装のメモ「settings.json の deny の .github/** が Edit と Write を止める」「.claude/.state/ は .gitignore に当たる」: `.claude/settings.json` 70-71行、`.gitignore` 5行 / 合っていた(置き場所の中の `.github/` にも deny が当たるかは、実ファイルからは確かめられない。`dot-github` の名前にしても害は無い)
- 実装のメモ「この PC の Git Bash には jq と yq が無い」: `C:\Program Files\Git\usr\bin` に jq と yq が無いことを Glob で確かめた / 合っていた(ただし T1-1-8)
- タスク 5.1「監査手順の『Dependabot のPRが赤いとき』の節」「README の Mermaid の図で claude-auto-fix は PR を作る者の名前としてだけ描かれる」: `doc/開発フロー/監査手順.md` 150行、`README.md` 55-86行 / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `run-tests.sh`(KP_TEST_CASE の受け渡しを含む) | 1.1 | 2.1、2.2、2.3、2.4、3.1、3.2、3.3、4.1、4.2 | 前 |
| `cmp` での突き合わせ | 今ある道具 | 1.1、6.1 | 前 |
| `test-claude-auto-fix-prepare.sh` と `test-claude-auto-fix-ship.sh` の足す場合 | 2.1 | 2.1 | 前 |
| `yq` で読む target の outputs と env | 1.1(コンテナに yq を入れる) | 2.1 | 前 |
| `test-lib-claude-auto-fix.sh` の定数の形の場合 | 2.2 | 2.2 | 前 |
| `test-claude-auto-fix-workflows.sh` の3つの定数の突き合わせの場合 | 2.2 | 2.2 | 前 |
| CodeQL を除いた CAF_CHECK_WORKFLOWS の写し | 2.2 | 2.2 | 前 |
| `test-claude-auto-fix-dependabot-rerun.sh` とその偽の gh(書き込みの記録を含む) | 2.3 | 2.3、2.4 | 前 |
| 取り消しの API、PR を閉じる API、コメントの API が無いことの確かめ | 名前のあるテストが無い(T1-1-3) | 2.4 | 前 |
| shellcheck と actionlint のイメージ | 今ある道具(実装のメモ) | 2.4、3.3、4.2、6.1 | 前 |
| `test-claude-auto-fix-dispatch.sh` の偽の gh の、新しいスクリプトと dependabot_merged が読む先の答え | 無い(T1-1-2) | 3.1、3.2、3.3 | 前 |
| `test-claude-auto-fix-dispatch.sh` の足す場合 | 3.1、3.2、3.3 | 3.1、3.2、3.3 | 前 |
| `test-claude-auto-fix-workflows.sh` の関数 runs と wr の広げ | 4.1 | 4.1 | 前 |
| `test-claude-auto-fix-workflows.sh` の dispatch ジョブの場合 | 4.2 | 4.2 | 前 |
| GitHub のプレビューでの Mermaid の図の描画 | 6.2(push のあとでしか使えない) | 5.1 | 後ろ(T1-1-4) |
| 実装の PR の本文と必須の検査 | 6.2 | 6.2 | 前 |

### 申告

**1. 実機での確認を、マージのあとに所有者がする手順として PR の本文に書くだけにした** — タスク 6.2

- Issue の記載: あり。「Dependabot の PR が赤くなってから長くても1時間ほどで、Claude が直しに行く」「通信の一時的な失敗だけで赤くなった Dependabot の PR では、Claude が動かずに、PR が緑になる」
- 決めたこと: GitHub が実際に `workflow_run` を送って仕組みが動くことは、この spec のタスクでは確かめず、マージのあとに所有者が Actions の画面で読む手順だけを PR の本文に書く。確かめた結果を記録するタスクは無い
- 他にありえた選択肢: マージのあとの最初の Dependabot の赤で、Claude が実行のまとめを読んで結果を Issue に書くタスクを置く。または、確かめが済むまで Issue を閉じない
- 外れていた場合: `workflow_run` が届かないか、run-branch ジョブの `if` が実際のイベントで誤って飛ばされても、1時間ごとの定期実行が代わりに拾うので気づきにくい。そのとき「1時間ほど」は「2時間ほど」に延びたまま残る

**2. テストを x86_64 の alpine のコンテナだけで流し、design の「実装する PC のシェル」では流さない** — 実装のメモ「テストを流す環境」

- Issue の記載: なし
- 決めたこと: design の「テストの方針」の2つの環境のうち、コンテナだけで流す。食い違いを実装の PR の本文に書く
- 他にありえた選択肢: jq と yq を入れた PC のシェルでも流す。design を直してから進める
- 外れていた場合: 影響は小さい。`.github/CLAUDE.md` 20行は、もともと `.github/scripts/tests/*.sh` をコンテナで流すと決めている

**3. 新しいスクリプトの出力の形が違う行を error と同じに扱うことを、テストで確かめない** — タスク 3.1

- Issue の記載: なし
- 決めたこと: design の「データの形」の、振り分けのスクリプトが出力の行の形を確かめる決まりに、タスクもテストも触れていない(T1-1-7)
- 他にありえた選択肢: 3.1 のテストで、新しいスクリプトを差し替えて形の違う行を返させる場合を足す
- 外れていた場合: 形の確かめが実装されなくても気づかない。新しいスクリプトの出力が崩れたときに、PR を誤って ready として扱うおそれがある

**4. テストを流すスクリプト `run-tests.sh` をリポジトリに残さない** — タスク 1.1

- Issue の記載: なし
- 決めたこと: `run-tests.sh` を `.claude/.state/` に置き、コミットしない
- 他にありえた選択肢: なし(この spec の作業の道具であり、仕組みの一部ではない)
- 外れていた場合: 影響は小さい。あとの spec で同じ道具を作り直すことになる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-1-1 | 中 | tasks.md タスク 3.3 の説明の文 | 事実の誤り。タスク 3.3 は「鍵の取り替えを求める Issue が閉じてから25時間のうちの集め直しで `collect_stuck` が動くことを期待する今の場合」を直すと書くが、`test-claude-auto-fix-dispatch.sh` にその場合は無い。25時間のうちの集め直しの場合 key_closed(953-971行)と recollect_filters(991-1010行)には Dependabot の PR が無く、`collect_stuck` の動きを期待していない。一方、タスク 3.3 で週次監査の形 trigger が `collect_stuck` の代わりに `pass_dependabot` を呼ぶと、今の場合 dependabot(541-577行。`run_dispatch "$AW" 930` で PR 63 がすぐ起動されることを期待する)と、fails の1つ目(1013-1023行。`run_dispatch "$AW" 1010` で dependabot 63 の起動を期待する)が落ちる。偽の検査の記録(`checkruns` 247-255行)には `status` と `details_url` が無く、新しいスクリプトは wait か error を返すためである。タスクがこの2つの場合を挙げていないので、実装する Claude は、名指しされていない今の場合の期待を変えるかどうかを自分で決めることになり、アサーションを変える理由が spec に無いまま確認役に回る | タスク 3.3 の文を、「今の場合 dependabot と fails の、週次監査の形 trigger で止まった Dependabot の PR がすぐ起動されることを期待するところを、新しい動き(先に検査を動かし直す。一度動かし直された検査なら起動する)に合わせて直す。直しても場合の意図(直しても緑にならない5つの検査だけの PR が外れること)は残す」に替える。key_closed と recollect_filters は直さないと書く |
| T1-1-2 | 中 | tasks.md タスク 3.1、3.2 | タスク 3.2 で `consider` が形によらず `dependabot_merged` を呼ぶと、`GET repos/{repo}/pulls/{番号}` を読む。今の偽の gh(`test-claude-auto-fix-dispatch.sh` 106-138行)には `pulls/<番号>` に答える分岐が無く `exit 1` になるので、`dependabot_merged` が読めずに起動しない。そのため、今の場合 manual(710-740行。dependabot 63 の起動を期待する)と manual_stuck(789-804行)が落ちる。タスク 3.1 の新しいスクリプトが読む `actions/runs?head_sha=` と `actions/runs/<ID>/jobs` と、動かし直しの POST も、今の偽の gh は答えない。また、今の関数 `no_write`(209-215行)は `-X` を書き込みと数える。タスク 3.1 と 3.2 は「前からある場合も含めてすべて通る」を完了の確かめ方にしているのに、偽の gh に答える先を足すことと、落ちる今の場合の直し方を書いていない | タスク 3.1 の説明に、偽の gh に、新しいスクリプトが読む先(`actions/runs?head_sha=`、`actions/runs/<ID>`、`actions/runs/<ID>/jobs?filter=latest`、`pulls/<番号>`)と動かし直しの POST を足し、POST を記録することを書く。タスク 3.2 の説明に、偽の gh に `pulls/<番号>` と閉じた Claude の変更の PR の一覧を返す先を足し、今の場合 manual と manual_stuck に Dependabot の PR の今の head の答えを足すことを書く |
| T1-1-3 | 中 | tasks.md タスク 2.4 の「受入基準とテストの対応」の最後の箇条 | 要件5の受入基準1と2を、テストの名前ではなく「完了の確かめ方の、偽の gh の書き込みの記録に…無いこと」で確かめると書いている。完了条件の1つ目は、受入基準ごとにテストのファイル名とテスト名を書くことを求める。design の「テストの方針」(320行)も、この確かめを単体テストの1項目として決めている。テストの場合として作らないと、実装する Claude が記録を手で読んで済ませることができ、あとで取り消しや PR を閉じる API を足しても CI のテストが見つけない。安全に関わる受入基準である | 「要件5の受入基準1と2は、テストの『どの場合でも、取り消しの API と PR を閉じる API とコメントの API と Dependabot の PR への push を呼ばない』で確かめる」に替え、2.4 の説明の文に、この場合をテストに足すことを書く |
| T1-1-4 | 中 | tasks.md タスク 5.1 の完了の確かめ方の2つ目 | 「GitHub のプレビューで図が描ける」を確かめる道具は、ブランチを push したあとでしか使えない。push は 6.2 の `/ship-it` で初めて行うので、道具が確かめる成果物を作るタスク 5.1 より後ろにある。5.1 の完了のときに、Claude は図が描けるかを確かめられない | 5.1 では、Mermaid の CLI のコンテナで README の図を描いて確かめると書く。または、プレビューの確かめを 6.2 の完了の確かめ方に移し、5.1 からは外す |
| T1-1-5 | 低 | tasks.md タスク 1.1 の `_要件:_` | 「このタスクだけで確かめる受入基準は無い」と書くのに、`_要件: 1.1_` を付けている | `_要件:_` の行を、要件の番号を持たない形にするか、1.1 を外す理由を書く |
| T1-1-6 | 低 | tasks.md タスク 2.4、3.3、4.1、4.2 | 2.4 は 2.3 のスクリプトに、3.3 は 3.1 の `pass_dependabot` に、4.2 は 4.1 と同じ2つのファイルに頼るのに、`_依存:_` が無い。4.1 は `(並行可)` だが、4.2 と同じ `claude-auto-fix.yaml` と `test-claude-auto-fix-workflows.sh` を変える。kiro-impl は1つずつ流すので衝突はしない | 2.4 に `_依存: 2.3_`、3.3 に `_依存: 3.1_`、4.2 に `_依存: 4.1_` を足し、4.1 の `(並行可)` を外す |
| T1-1-7 | 低 | tasks.md タスク 3.1 | design の「データの形」(297行)の、振り分けのスクリプトが新しいスクリプトの出力の行の形を確かめ、形の違う行を error と同じに扱う決まりに、タスクが触れていない。テストも無い | 3.1 の説明の文に「データの形」の節を挙げ、新しいスクリプトを差し替えて形の違う行を返させる場合を足す |
| T1-1-8 | 低 | tasks.md 実装のメモ「テストを流す環境」 | コンテナだけで流す理由を「この PC の Git Bash に jq と yq が無い」と1台の PC の事実で書いている。`.github/CLAUDE.md` 20行が `.github/scripts/tests/*.sh` をコンテナで流すと決めているので、そちらを理由にすれば PC によらない | 理由を `.github/CLAUDE.md` の「シェルのスクリプトのテスト」の決まりに替える |
| T1-1-9 | 低 | tasks.md タスク 6.1、実装のメモの最後の項目 | 「写すコマンドを1つ所有者に示す」と書くが、`.github/CLAUDE.md` 10-12行は、`cp` の前に作業フォルダに移る `cd <作業フォルダの絶対パス>` を別のコマンドとして渡すと決めている | 「`cd` のコマンドと、`cp -r` を `&&` でつないだ写すコマンドの2つを示す」のように、`.github/CLAUDE.md` に合わせて書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|
| T1-1-10 | design | 低 | 変わらない | design.md「テストの方針」343行 | 「テストを、実装する PC のシェル(Windows では Git Bash)と、x86_64 の Linux のコンテナで流す」は、`.github/CLAUDE.md` 20行の「`.github/scripts/tests/*.sh` は、必ずコンテナの中で流す」と合わない。tasks は実装のメモで食い違いとして扱っている | 「テストを、ランナーと同じ x86_64 の Linux のコンテナで流す(`.github/CLAUDE.md` の決まり)」に直す |
| T1-1-11 | design | 低 | 変わらない | design.md「ファイルの構成」104行 | `test-claude-auto-fix-dispatch.sh` について「場合を足す」とだけ書き、今の場合 dependabot、fails、manual、manual_stuck の期待を新しい動きに合わせて直すことと、偽の gh に答える先を足すことが書かれていない(T1-1-1、T1-1-2 と同じ食い違い) | 同じ行に、直す今の場合の名前と、偽の gh に足す答える先を書く |

- 往復: 1回目 / 高0 中4 低7

## サイクル1 往復2(2026-12-02)

### 審査の範囲

範囲: 差分

- tasks.md タスク 3.1 の偽の gh の分岐の文: 差分で足した文。新しいスクリプトが読む先(design.md「claude-auto-fix-dependabot-rerun.sh」の手順2〜6、208-223行)と、今の偽の gh の case(test-claude-auto-fix-dispatch.sh 106-138行)を突き合わせる必要があるため
- tasks.md タスク 3.2 の、落ちる今の場合の文: 差分で足した文。`consider` から `dependabot_merged` を「形によらず」呼ぶ(design.md 262-268行)ので、`consider` を種類 dependabot・入力 pr 無しで呼ぶ今の場合すべて(dispatch.sh の `collect_stuck` 527行と `retry_outcome` 669行を通る場合)が影響を受けるため
- tasks.md タスク 3.3 の、直す今の場合の文: 差分で書き換えた文。名指しした場合 dependabot、fails、key_closed、recollect_filters の中身を実ファイルで確かめるため。3.2 と 3.3 の順(3.2 の完了のときは trigger がまだ `collect_stuck` を呼ぶ)も見た
- tasks.md タスク 2.4 の説明と受入基準とテストの対応: 差分で足した書き込みの記録の場合。design.md「テストの方針」320行と 353行と突き合わせた
- tasks.md タスク 5.1 と 6.2 の完了の確かめ方: Mermaid の描画の確かめを移した。確かめの道具の並びを見た
- tasks.md タスク 6.1 と実装のメモの最後の項目: コマンドの示し方を替えた。`.github/CLAUDE.md` 10-12行と owner-writing.md 779-787行と突き合わせた
- tasks.md タスク 1.1、2、2.1、2.2、2.3、実装のメモの「テストを流す環境」「静的解析の道具」: 書き方の点検で直した文。意味が変わっていないかを見た。ほかのタスクに影響しない
- 前の段階の design-review.md と design-response.md を「tasks」「タスク」で検索した。後ろの段階で書くと記録された食い違いは無かった

### 実ファイルで確かめた文

- タスク 1.1「`.github/CLAUDE.md` に書かれたとおりに GitHub Actions の環境変数を渡す」: `.github/CLAUDE.md` 32-43行 / 合っていた
- タスク 3.1「今の偽の gh は、新しいスクリプトが読む先に答えない。そのため、`actions/runs?head_sha=` と `actions/runs/<ID>` と `actions/runs/<ID>/jobs` に答える分岐を足す」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 121行、136行、134-137行、design.md 212行 / 食い違っていた(T1-2-1)
- タスク 3.1「動かし直しの POST に答えて、その呼び出しを記録のファイルに書く分岐も足す」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 46行、121行 / 食い違っていた(T1-2-1。46行はすでにすべての呼び出しを FAKE_LOG に書く。POST の `actions/runs/<ID>/rerun-failed-jobs` は 121行の分岐に当たる)
- タスク 3.2「今の偽の gh は `pulls/<番号>` に答えない」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 134-137行 / 合っていた
- タスク 3.2「今の場合 manual と manual_stuck では dependabot_merged が PR を読めず、この2つの場合は落ちる」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 710-740行、789-804行、807-836行、541-577行、1013-1023行、`.github/scripts/claude-auto-fix-dispatch.sh` 669行、785行、design.md 262-268行 / 食い違っていた(T1-2-2。落ちるのは2つだけではない)
- タスク 3.3「今の場合 dependabot と fails は、週次監査の形 trigger で止まった Dependabot の PR がすぐ起動されることを期待する」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 557-561行、1020-1021行 / 合っていた
- タスク 3.3「今の場合 key_closed と recollect_filters には Dependabot の PR が無い」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 953-971行、991-1010行 / 合っていた
- タスク 3.3「直しても緑にならない5つの検査だけの PR が外れることを確かめる、今の場合の意図」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 541-577行 / 合っていた
- タスク 3.3「形 manual は今のまま collect_stuck を呼ぶ」: `.github/scripts/claude-auto-fix-dispatch.sh` 795-800行 / 合っていた
- 実装のメモ「すべての `.sh` を一度に渡すのは、変えたファイルだけを渡すと `. "$LIB"` で読み込む先をたどらないためで、CI の shellcheck だけが警告を出す」: `.github/CLAUDE.md` 45行 / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `run-tests.sh` | 1.1 | 2.3、2.4、3.1、3.2、3.3 | 前 |
| 設計の呼び出し方の欄の書式との突き合わせ(出力の行の JSON) | 2.3 | 2.3 | 前 |
| `test-claude-auto-fix-dependabot-rerun.sh` の、書き込みの記録を読む場合 | 2.4 | 2.3、2.4 | 前 |
| shellcheck と actionlint のイメージ | 今ある道具(実装のメモ) | 2.4、3.3、6.1 | 前 |
| 偽の gh の `actions/runs?head_sha=` と `actions/runs/<ID>/jobs` と動かし直しの POST の分岐 | 3.1 | 3.1 | 前 |
| 偽の gh の `pulls/<番号>` の分岐(新しいスクリプトが動かし直す直前に読む) | 3.2 | 3.1(形 dependabot で rerun を返す場合、鍵の Issue が開いているときに動かし直しの API を呼ぶ場合) | 後ろ(T1-2-1) |
| 偽の gh の閉じた Claude の変更の PR の一覧の分岐 | 3.2 | 3.2 | 前 |
| 今の場合 retry_unavailable の、Dependabot の PR 64 の `pulls/<番号>` の答え | 無い(T1-2-2) | 3.2 | 前 |
| 実行のまとめ(`GITHUB_STEP_SUMMARY`)の行 | 今ある道具(偽のファイル) | 3.1 | 前 |
| README と監査手順を読む確かめ | 今ある道具 | 5.1 | 前 |
| `cmp` | 今ある道具 | 6.1 | 前 |
| GitHub のブランチの画面での Mermaid の図の描画 | 作るタスクは無い(GitHub の画面。使えるのは 6.2 の push のあと) | 5.1 の README(確かめは 6.2 の完了のとき) | 前 |
| 実装の PR の本文と必須の検査 | 6.2 | 6.2 | 前 |

### 申告

往復1の申告から変わったものは無い。往復1の申告3(新しいスクリプトの出力の書式が違う行を error と同じに扱うことをテストで確かめない)は、差分で変わっていないので、そのまま残る。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-2-1 | 中 | tasks.md タスク 3.1 の説明の、偽の gh に足す分岐の文 | 事実の誤り。(1) 「今の偽の gh は、新しいスクリプトが読む先に答えない」と書き、足す分岐に `actions/runs/<ID>` を挙げるが、今の偽の gh(`test-claude-auto-fix-dispatch.sh` 121行 `*/actions/runs/*) f="run-${ep##*/}.json"`)はすでに `actions/runs/<ID>` に `run-<ID>.json` で答え、136行は検査の記録 `commits/<sha>/check-runs` に答える。121行は `actions/runs/<ID>/jobs?filter=latest` と POST の `actions/runs/<ID>/rerun-failed-jobs` も拾って `run-jobs?filter=latest.json` などの無いファイルを探して失敗するので、足す分岐は 121行より前に置く必要がある。また、46行はすでにすべての呼び出しを `FAKE_LOG` に書いている。(2) 新しいスクリプトは、動かし直しを頼む直前に `GET repos/{repo}/pulls/{number}` で PR の head を読み直す(design.md 212行)。3.1 の足すテストのうち「形 dependabot で ready の PR だけ起動し、rerun と wait の PR では起動せず…」と「鍵の取り替えを求める Issue が開いているとき、形 dependabot で動かし直しの API を呼び…」は、この読み直しを通るが、3.1 は `pulls/<番号>` の分岐を足すと書かず、3.2 で足すと書く。道具を作るタスク(3.2)が、それで確かめる成果物を作るタスク(3.1)より後ろにある。文のとおりに作ると、3.1 の rerun の場合は、PR を読めずに rerun にならず落ちる | 3.1 の文を次のように直す。「今の偽の gh は、`actions/runs/<ID>`(121行。`run-<ID>.json` を返す)と検査の記録(136行)には答えるが、`actions/runs?head_sha=`、`actions/runs/<ID>/jobs`、`pulls/<番号>`、2つの動かし直しの POST には答えない。Claude は、この5つに答える分岐を、121行の `*/actions/runs/*` より前に足す。POST の呼び出しは、今の 46行の記録(`FAKE_LOG`)で読む」。3.2 の `pulls/<番号>` の分岐は「3.1 で足した分岐を使う」に替える |
| T1-2-2 | 中 | tasks.md タスク 3.2 の説明の、落ちる今の場合の文 | 事実の誤り。3.2 は、`dependabot_merged` が PR を読めずに落ちる今の場合を「manual と manual_stuck」の2つだけと書く。しかし、`consider` は種類 dependabot・入力 pr 無しの対象に「形によらず」`dependabot_merged` を掛ける(design.md 262-268行)ので、次の場合も落ちる。(a) retry_unavailable(`test-claude-auto-fix-dispatch.sh` 807-836行): 結果のファイルの `dependabot 64`(pr は null)を `retry_outcome`(`claude-auto-fix-dispatch.sh` 669行)が `consider` に渡し、起動を期待する(825-829行)。`pulls.json` には Claude の変更の PR 520 しか無く(819-820行)、PR 64 の答えが無い。(b) dependabot(541-577行)と fails(1013-1023行): 3.2 の完了のときは、週次監査の形 trigger はまだ `collect_stuck` を呼ぶ(dispatch.sh 785行。`pass_dependabot` に替えるのは 3.3)ので、PR 63 の起動の前に `pulls/63` を読む。3.2 は、この2つの場合に答えを足すと書いていない。3.2 の完了の確かめ方は「前からある場合も含めてすべて通る」なので、文のとおりに作るとこの3つの場合が落ち、実装する Claude は、名指しされていない今の場合の期待と偽の応答を、自分の判断で変えることになる | 3.2 の文に、`pulls/<番号>` の分岐は、場合ごとの `pulls.json` から番号の合う PR を返すか、`pull-<番号>.json` のようなファイルを返すかを書き、落ちる今の場合として manual、manual_stuck、retry_unavailable、dependabot、fails を名指しする。retry_unavailable には PR 64 の今の head の答えを足すと書く(`pulls.json` に PR 64 を足すと、3.3 で retry が毎回呼ぶ `pass_dependabot` の止まった PR の一覧に入るおそれがあるので、別のファイルにするのがよい) |
| T1-2-3 | 低 | tasks.md タスク 2.4 の説明の「すべての場合を流したあとに偽の gh の書き込みの記録を読み」 | 今のテストのファイルは場合ごとに記録を消す(`test-claude-auto-fix-dispatch.sh` の `reset` 175-185行)。新しいテストも同じ作りにすると、最後にまとめて読む記録には最後の場合の呼び出ししか残らず、受入基準とテストの対応の「どの場合でも…呼ばない」を確かめられない。実装する Claude が記録の持ち方を決めれば済む | 「場合ごとに記録を読んで確かめるか、場合をまたいで消さない記録を別に持つ」と書く |
| T1-2-4 | 低 | tasks.md タスク 6.1 と実装のメモの最後の項目 | `.github/CLAUDE.md` 11行は「`cp` のコマンドの前に、作業フォルダに移る `cd` を、別のコマンドとして渡す」と決め、owner-writing.md 781-787行は続けて打つシェルのコマンドを `&&` でつなぐと決めている。6.1 は後者に従った。`cd` を前に置くので、`.github/CLAUDE.md` 12行の理由(本体フォルダの main に入れない)は満たされ、実装には影響しない。ただし2つの決まりの食い違いはこの spec の範囲の外にある | spec は直さない。2つの決まりの食い違いを、範囲の外の問題として所有者に報告する |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

- 往復: 2回目 / 高0 中2 低2

## サイクル1 往復3(2026-12-02)

### 審査の範囲

範囲: 差分

- tasks.md タスク 3.1 の偽の gh の分岐の文: T1-2-1 の直しで書き換えた文。今の偽の gh の case(test-claude-auto-fix-dispatch.sh 44-147行)と、新しいスクリプトが読む先と頼む先(design.md 38行、208-217行)を突き合わせる必要があるため
- tasks.md タスク 3.2 の、落ちる今の場合の文と `_依存:_`: T1-2-2 の直しで書き換えた文。`consider` から形によらず `dependabot_merged` を呼ぶ(design.md 262行)ので、種類 dependabot・入力 pr 無しの起動を期待する今の場合を、テストのファイルの全体から「dependabot」で検索して数え直した。閉じた PR の一覧の分岐の置き場所も、今の分岐(134-135行)と collect_stuck の読む先(dispatch.sh 538行)と突き合わせた
- tasks.md タスク 3.3: 3.2 が5つの場合に足す `pulls/<番号>` の答えが、3.3 で形 retry と週次監査の形 trigger を `pass_dependabot` に替えたあとに食い違わないかを見た。形 retry は今も `collect_stuck retry yes`(dispatch.sh 744行、772行)を呼んで `pulls.json` を読むので、3.2 の直しの時点で同じ読み出しを通る
- tasks.md タスク 2.1、3.1 の完了の確かめ方、3.3、4.1、4.2、6.2 の完了の確かめ方、実装のメモの「静的解析の道具」: 書き方の点検で直した文。言い換えで意味が変わっていないかを見た。名前の置き換え(「準備のスクリプト」を `claude-auto-fix-prepare.sh` にしたなど)と、「新しい決まり」を中身に書き換えたもので、ほかのタスクに影響しない
- 前の段階の design-review.md と design-response.md を「tasks」「タスク」で検索した。後ろの段階で書くと記録された食い違いは無かった

### 実ファイルで確かめた文

- タスク 3.1「今の偽の gh は、`actions/runs/<ID>` に、分岐 `*/actions/runs/*` でファイル `run-<ID>.json` を返す」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 121行 / 合っていた
- タスク 3.1「この分岐は、`actions/runs/<ID>/jobs` と `rerun-failed-jobs` の POST も拾い、答えのファイルが無いので失敗する」: 同じファイル 121行(`${ep##*/}` が `jobs?filter=latest` や `rerun-failed-jobs` になる)、139行 / 合っていた
- タスク 3.1「今の偽の gh は、`actions/runs?head_sha=` と `pulls/<番号>` と `actions/jobs/<ID>/rerun` に答えない」: 同じファイル 106-137行(どの分岐にも当たらず 137行の `*) exit 1` に落ちる) / 合っていた
- タスク 3.1「偽の gh は、今もすべての呼び出しを `FAKE_LOG` のファイルに書く」: 同じファイル 46行 / 合っていた
- タスク 3.2「今の場合のうち、種類 dependabot で入力 pr を持たない対象の起動を期待する場合には、Dependabot の PR の答えが無い」「落ちる今の場合は manual、manual_stuck、retry_unavailable、dependabot、fails の5つ」: 同じファイル 549-561行(dependabot)、717-728行(manual)、793-798行(manual_stuck)、812-829行(retry_unavailable)、1017-1021行(fails)。テストのファイルで「dependabot」の対象の起動を期待する場合はこの5つだけである。`.github/scripts/claude-auto-fix-dispatch.sh` 404行の `target_gone`(`pulls/<番号>` を読む `lib-claude-auto-fix.sh` 507行)は vuln の種類にしか使われない / 合っていた
- タスク 3.2「このタスクを終えた時点では、週次監査の形 trigger がまだ `collect_stuck` を呼ぶ」: `.github/scripts/claude-auto-fix-dispatch.sh` 785行 / 合っていた
- タスク 3.2「閉じた Claude の変更の PR の一覧の分岐を、今の分岐 `*/pulls\?*` より前に足す」: `.github/scripts/tests/test-claude-auto-fix-dispatch.sh` 134-135行(`pulls?state=closed&head=` は 134行の `*/pulls\?state=all*` に当たらず、135行の `*/pulls\?*` に当たって `pulls.json` を返す) / 合っていた
- タスク 3.3「形 manual は今のまま `collect_stuck` を呼ぶ」: `.github/scripts/claude-auto-fix-dispatch.sh` 798行 / 合っていた
- タスク 2.1「`claude-auto-fix-target.yaml` は `merge_head` を `CAF_MERGE_HEAD` として渡す」の前提(prepare ジョブの outputs と Ship の手順の env): `.github/workflows/claude-auto-fix-target.yaml` 114行、896行 / 合っていた
- 実装のメモ「変えたファイルだけを渡したときは、CI の shellcheck だけが警告を出す」: `.github/CLAUDE.md` の「shellcheck は、CI と同じく、すべての `.sh` を一度に渡す」の段落 / 合っていた

### 確かめの道具を作るタスク

| 道具 | 作るタスク | 確かめる成果物を作るタスク | 並び |
|---|---|---|---|
| `run-tests.sh` | 1.1 | 2.1、3.1、3.2、3.3、4.1、4.2 | 前 |
| `yq` で読む target の outputs と env | 1.1(コンテナに yq を入れる) | 2.1 | 前 |
| 偽の gh の `actions/runs?head_sha=`、`pulls/<番号>`、`actions/runs/<ID>/jobs` の分岐と、2つの動かし直しの POST の分岐 | 3.1 | 3.1、3.2 | 前 |
| 偽の gh の呼び出しの記録(`FAKE_LOG`) | 今ある道具(46行) | 3.1 | 前 |
| 実行のまとめ(`GITHUB_STEP_SUMMARY`)の行 | 今ある道具(偽のファイル) | 3.1 | 前 |
| 5つの今の場合の、Dependabot の PR の今の head の答え | 3.2 | 3.2 | 前 |
| 偽の gh の閉じた Claude の変更の PR の一覧の分岐 | 3.2 | 3.2 | 前 |
| shellcheck と actionlint のイメージ | 今ある道具(実装のメモ) | 3.3、4.2 | 前 |
| `test-claude-auto-fix-workflows.sh` の直した場合と足す場合 | 4.1、4.2 | 4.1、4.2 | 前 |
| GitHub のブランチの画面での Mermaid の図の表示 | 作るタスクは無い(GitHub の画面。使えるのは 6.2 の push のあと) | 5.1 の README(確かめは 6.2 の完了のとき) | 前 |

### 申告

往復1の申告から変わったものは無い。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| T1-3-1 | 低 | tasks.md タスク 3.2 の説明の、5つの場合に足す答えの文 | 3.2 は、5つの今の場合に足すものを「Dependabot の PR の今の head のコミットの答え」だけと書く。しかし `dependabot_merged` は、PR を読んだあとに閉じた Claude の変更の PR の一覧も読み(design.md 262行)、読めなければ起動しない。今の `reset`(test-claude-auto-fix-dispatch.sh 175-185行)は `pulls` `pulls-all` などの決まったファイルだけを空の配列で作るので、足す分岐が新しいファイルを返す作りなら、5つの場合はその答えが無くてもう一度落ちる。完了の確かめ方の「前からある場合も含めてすべて通る」ですぐ見つかり、期待を変えずに `reset` に空の一覧を足すか、分岐がファイルの無いときに空の配列を返せば済むので、実装には影響しない | 「閉じた Claude の変更の PR の一覧の分岐は、ファイルが無ければ空の配列を返す(または `reset` で空の一覧を作る)」と1文足す |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

- 往復: 3回で収束 / 未解決: 0件
