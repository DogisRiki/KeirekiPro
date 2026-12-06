# design のレビューの記録

## サイクル1 往復1(2026-12-05)

### 審査の範囲

範囲: 全体

会話が途中で要約されたので、要約のあとに design.md と requirements.md と `rules/` の2つのファイルをファイルから読み直した。起動の文に差分の見出しは無く、範囲は始めから「全体」である。

### 実ファイルで確かめた文

- 使う既存の仕組み「Guardrails に、`.github/` か `.claude/` を変えた PR でシェルのテストをすべて流すステップ(#1068)がある」: `.github/workflows/guardrails.yaml` 140-169行 / 合っていた
- 使う既存の仕組み「手順7の見届けは `wait-checks.sh` と `wait-approval.sh`」「`gh pr checks --required` を読む」: `.claude/scripts/ship/wait-checks.sh` 61-99行、`.claude/skills/ship-it/SKILL.md` の手順7 / 合っていた
- 作らないもの「`REVIEW.md` は前からある」: リポジトリの最上位の `REVIEW.md` / 合っていた
- 作らないもの「spec-review の審査役を『別のAI』と書いた記述は README の367-369行と446行にある」: `README.md` 367-369行、446行 / 合っていた
- 全体の構成「フック `check-ship-watch-before-stop.sh` の文が手順の番号を参照している」: `.claude/hooks/check-ship-watch-before-stop.sh` の全文 / 合っていた
- ship-it の部品「1-3行、9行、69行、188行、189行、320-322行」: `.claude/skills/ship-it/SKILL.md` の各行 / 合っていた
- 削除の部品「`guardrails.yaml` の130-133行が Codex CLI のテストのステップ、71行がコメント」: `.github/workflows/guardrails.yaml` 71行、130-133行 / 合っていた
- ファイルの構成「`test-claude-auto-fix-workflows.sh` の偽のスクリプトに替えるファイルの一覧は366-368行」: `.github/scripts/tests/test-claude-auto-fix-workflows.sh` 367-369行(`install-verified-codex.sh` は369行) / 食い違っていた(D1-1-2)
- 削除の部品「`usage-config.json` の68行」: `.claude/scripts/usage/usage-config.json` 68行 / 合っていた
- 期待一覧の部品「`required-checks.json` の10-17行」「`check-audit-skipped-required.sh` の34行」: 各ファイルの各行 / 合っていた
- 期待一覧の部品「`test-check-audit-skipped-required.sh` の247行ほか10か所、480行の『現行22コンテキスト』、481行」: 同ファイルの各行(481行の名前は22個) / 合っていた
- 期待一覧の部品「`test-check-audit-dependabot-stuck.sh` 212行、`test-claude-auto-fix-sweep.sh` 54行と316行、`test-lib-claude-auto-fix.sh` 360行」: 各ファイルの各行 / 合っていた
- ラベルの部品「`labels.json` の117-122行、`test-sync-labels.sh` の811行」: 各ファイルの各行 / 合っていた
- カナリアの部品「`create-canary-prs.sh` の5行、90-127行、294行」「`check-canary-results.sh` の89-99行と『6件』『6種』の行」「`canary.yaml` 3-4行、`canary-verify.yaml` 3行・37行・92行」: 各ファイルの各行 / 合っていた
- カナリアの部品「`test-check-canary-results.sh` で `known-bug` と `codex-review` を使う箇所は 212行、217行、240-250行、270行、302-309行、323-324行、339行、346-353行、374行、400-404行、413行、421行、448行、477行」: `.github/scripts/tests/test-check-canary-results.sh` 226行、231行、265行、332行、334行、337行、342行、354行にも当たる行がある / 食い違っていた(D1-1-3)
- 集計の部品「`report.pl` の60-64行、1246行、1330-1347行、1640行、1646行」「`github.pl` の855-860行、940-941行」「`fits` はキーの数の一致を求める」: `.claude/scripts/usage/report.pl` の各行、`.claude/scripts/usage/github.pl` 855-860行、910-922行、940-941行 / 合っていた
- 集計の部品「`test-report.sh` の870行と930行の表の期待から行を消す」「`test-github.sh` の848行と910行から `codex_rounds` の行を消す」: `.claude/scripts/usage/tests/test-report.sh` 876行と936行、`.claude/scripts/usage/tests/test-github.sh` 849行と916行に、2つ目の値 `decided_method_stops` とその表の行がある / 食い違っていた(D1-1-5)
- 版の部品「`ci-tool-versions.json` の11行、33-40行、57-59行」「`lib-ci-tool-releases.sh` の11行、35行、160行、185-189行、260-266行、329行」「`ci-tool-version-update.sh` の5行、58-95行、101行、339行、502行、514行、574行・582行・590行」: 各ファイルの各行 / 合っていた
- 版の部品「`ci-tool-version-update.yaml` 2行、`dependency-review.yaml` 226行、`claude-auto-fix-target.yaml` 867行」: 各ファイルの各行 / 合っていた
- 版の部品「`test-ci-tool-version-update.sh` の215-290行、269行、545行、719行、794行、892-903行」: 同ファイルの各行 / 合っていた
- 版の部品「`test-lib-ci-tool-releases.sh` の178行、各場合の名前、JSON でない応答を確かめるのは Codex CLI だけ、Terraform の取り先 `https://hc.test/v1/releases/terraform/1.16.0`」: 同ファイル 178行、183-394行 / 合っていた
- 版の部品「`test-lib-ci-tool-versions.sh` の193行、198行、528行」: 同ファイルの各行 / 合っていた
- 版の部品「`check-ci-tool-release-age.sh` は head の `ci-tool-versions.json` の `tools` だけを読む」: `.github/scripts/check-ci-tool-release-age.sh` 14-19行、120行、134行 / 合っていた
- 作らないもの「`check-ci-tool-release-age.sh` と `check-ci-tool-placement.sh` は道具の名前を決め打ちにしないので残す」: 2つのファイルは道具の名前は書かないが、道具の数を「4つの道具」と書いている(`check-ci-tool-release-age.sh` 5行・36行・161行・165行、`check-ci-tool-placement.sh` 11行・13行・24行・80行) / 食い違っていた(D1-1-1)
- 署名の部品「`verify-ci-tool.sh` の16-17行、27行、52行、65行、72行、80行、130-138行、351-421行、428行」「`trusted-signers.json` の18-21行」: 各ファイルの各行 / 合っていた
- 署名の部品「`test-verify-ci-tool.sh` の1-11行、131-133行、147行、199-200行、203-206行、269-274行、864行」: 同ファイルの各行 / 合っていた
- 署名の部品「`ci-tool-fast-update/SKILL.md` の3行、9行、23行、40行」: 同ファイルの各行 / 合っていた
- 見張りの部品「`inventory-targets.json` の47-57行、84行」「`collect-inventory.sh` の349行」: 各ファイルの各行 / 合っていた
- 見張りの部品「`test-collect-inventory.sh` で直すのは247-248行と553行から後の見本」: `.github/scripts/tests/test-collect-inventory.sh` 233行、236行、243行、554行にも当たる行がある / 食い違っていた(D1-1-4)
- 見張りの部品「`inventory.pl` の209行、214行、218行」「`vuln-watch.pl` の46行、122行」「見本の3つのファイル」「`test-inventory.sh` の196行、198行」「`test-vuln-watch.sh` の431行、453行、455-457行」: 各ファイルの各行 / 合っていた
- 文書の部品「`CLAUDE.md` の6行、43行、106行」: `CLAUDE.md` の各行 / 合っていた
- 文書の部品「`README.md` の52行、54-97行の図、99行、101行、107行、117行、122行、126行、133行、146行、311行、339行、393行、423行、445行」: `README.md` の各行 / 合っていた
- 文書の部品「書き直しの対象は次のとおりである」(Codex の審査を指す記述の一覧): `README.md` 325行と `.claude/skills/file-issue/SKILL.md` 237行に、一覧に無い記述がある / 食い違っていた(D1-1-1)
- 文書の部品「`ワークフロー設計.md` の17行、170行、176行、189行」「`基盤構築手順.md` の75行、152行、172行、215-216行、277行」「`監査手順.md` の23-24行、83行」: 各ファイルの各行 / 合っていた
- 文書の部品「`spec-reviewer.md` 14行、`rules/requirements.md` 25行、`kiro-spec-init/SKILL.md` 22行、`file-issue/SKILL.md` 34行と204行、`retrospective/SKILL.md` 17行と27行、`loop.md` 14行」: 各ファイルの各行 / 合っていた
- 例の部品「題材を替える組の行(`owner-writing-examples.md` の19-43行、351行、364行、369行、478-486行、712行、719行、1115-1121行、1260-1264行、`owner-writing.md` の302-323行、695行)」: 2つのファイルの各行 / 合っていた
- テストの方針「`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh` は場合を選ぶ形を持たない」: 3つのファイルに `KP_TEST_CASE` が無い / 合っていた
- テストの方針「期待一覧を変えるときは `.github/CLAUDE.md` の3本を流す」: `.github/CLAUDE.md` の「期待一覧を変えるとき」 / 合っていた
- テストの方針「`test-ci-tool-version-update.sh` で、エラーを受けるファイルを `trap` で消すことを確かめる」「`test-lib-ci-tool-releases.sh` で、`_ctr_check_tool` が `codex` を知らない道具として扱うことを確かめる」「`test-verify-ci-tool.sh` で、`codex` を渡すと使い方の誤りで終わることを確かめる」: `test-ci-tool-version-update.sh` に `ERRF` と一時ファイルを見る場合が無い。`test-lib-ci-tool-releases.sh` に知らない道具の場合が無い。`test-verify-ci-tool.sh` 862-864行の知らない道具の場合は `python` を渡す / 食い違っていた(D1-1-6)

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | 消したファイルの名前ごとの `git grep -n`。Guardrails のシェルのテストのステップ | ホストの git。CI の Guardrails | 無い | 「Codex の審査の仕組みの削除」の「失敗したとき」、テストの方針の結合テスト |
| 1.2 | 同上 | 同上 | 無い | 同上 |
| 1.3 | 同上と、消した名前の残りを探す確認 | ホストの git | 無い | 同上、テストの方針の「消した名前の残りを探す確認」 |
| 1.4 | 同上 | 同上 | 無い | 同上 |
| 1.5 | `test-check-audit-skipped-required.sh` ほか3本と、期待一覧を読む3本 | `alpine:3` のコンテナ。CI の Guardrails | 見本の検査の名前 `paused-check` | 「必須の検査の期待一覧とその読み手」、テストの方針の単体テスト |
| 1.6 | `test-sync-labels.sh` | 同上 | 無い | 「ラベルの一覧」 |
| 1.7 | `test-check-canary-results.sh` | 同上 | `escape-hatch` を止めた見本の期待一覧。5種のときの件数の期待(「4件」「3件」)は design に無い(D1-1-3) | 「カナリアの PR の作成と判定」 |
| 1.8 | `test-report.sh`、`test-github.sh` | ホストの bash と perl。CI の Guardrails | 2つの値を外した見本。`decided_method_stops` の見本と表の行を消す箇所は design に無い(D1-1-5) | 「Issue ごとの作業の集計」 |
| 1.9 | Guardrails のシェルのテストのステップ、shellcheck、`/verify-all` | CI の Guardrails。`koalaman/shellcheck:v0.11.0` | 無い | テストの方針の結合テストと静的解析 |
| 2.1 | `test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh` | `alpine:3` のコンテナ。CI の Guardrails | 偽の `curl` と `gh`。`trap` の確かめと `codex` を渡す確かめは、今のテストに無く、作るとも書かれていない(D1-1-6) | 「CI の道具の版の一覧と版を上げる仕組み」 |
| 2.2 | `test-verify-ci-tool.sh` | ホストの bash と gpg。CI の Guardrails | テストの鍵。`codex` を渡す確かめは同上(D1-1-6) | 「配布元の署名で版を確かめる仕組みと ci-tool-fast-update」 |
| 2.3 | 消した名前の残りを探す確認 | ホストの git | 無い | 同上、テストの方針 |
| 2.4 | `test-collect-inventory.sh`、`test-inventory.sh`、`test-vuln-watch.sh` | `alpine:3` のコンテナ。ホストの bash と perl | npm の型の見本の正規表現の出どころと、対象の数の期待は design に無い(D1-1-4) | 「部品の版の一覧と脆弱性の見張り」 |
| 2.5 | 上の2.1〜2.4のテストの、残る3つの道具の場合 | 同上 | 無い | 各部品の節、テストの方針 |
| 3.1 | 消した名前の残りを探す確認と、文書の部品の一覧 | ホストの git | 3つの言葉で見つからない記述の一覧。一覧に抜けがある(D1-1-1) | 「文書と手順の記述」 |
| 3.2 | 差分の目視 | ホスト | 無い | 「文書と手順の記述」 |
| 3.3 | 差分で組ごとに比べる | ホスト | 無い | 「書き方の決まりの例」、テストの方針の文書の確認 |
| 3.4 | Markdown の表示で図を描く | ホスト | 無い | 「文書と手順の記述」の README、テストの方針の文書の確認 |
| 3.5 | `git grep -n -i -E` と `git ls-files` の2つのコマンド | ホストの git | 無い。テストに `codex` を渡す場合を足すと、この確かめが通らない(D1-1-6) | テストの方針の「消した名前の残りを探す確認」 |
| 4.1 | この PR の見届け(`gh pr view` と `gh pr checks --required`) | ホストの gh | 所有者の承認と、所有者の ruleset の操作 | 「この変更の出荷とマージのあとの作業」 |
| 4.2 | Issue #1080 のコメント | GitHub | 所有者の返事 | 同上 |
| 5.1 | `gh issue comment`、`gh issue close`、Issue #1080 のコメント | GitHub | PR の番号 | 同上 |
| 5.2 | `gh issue view 696` と `gh issue edit 696` | GitHub | scratchpad のファイル | 同上 |
| 5.3 | PR の本文の `## マージのあとに行う作業` の節と Issue #1080 のコメント | GitHub | 無い | 同上の「呼び出し方」 |
| 6.1 | この PR を出荷する `/ship-it` | 所有者の PC の Claude Code | Skill の道具から `code-review` を呼べること。呼べるかを試した記録は design に無い(D1-1-7) | 「ship-it の SKILL.md」、テストの方針の出荷の手順の確認 |
| 6.2 | 同上 | 同上 | 同上 | 同上 |
| 6.3 | 同上(流し直しは `/verify-all` と3つのスクリプト) | 同上 | 無い | 同上 |
| 6.4 | PR の本文の `## /code-review の結果` の節 | GitHub | scratchpad の `code-review-result.md` | 同上 |
| 6.5 | SKILL.md の文の目視。動かなかった場面は、この PR の出荷では作れない | ホスト | 無い | 「ship-it の SKILL.md」の「失敗したとき」 |
| 6.6 | SKILL.md の文の目視(開いた PR があるときは飛ばす) | ホスト | 無い | 「ship-it の SKILL.md」の「いつ動くか」 |

### 申告

**1. `/code-review` が動かないときは、出荷を止める** — 「ship-it の SKILL.md」の「失敗したとき」

- Issue の記載: なし。Issue は、PR を作る前に `/code-review` を重さ low で1回動かすことだけを書いている(止めることは requirements の要件6.5 にある)
- 決めたこと: Skill の道具がエラーを返すか、結果を返さずに終わったら、commit も push もせずに止まる。動かし直しも、重さの変更もしない。`gh pr list` が3回続けて失敗したときも同じく止まる
- 他にありえた選択肢: 1回だけ動かし直す。審査を飛ばして PR の本文に「動かなかった」と書いて進む
- 外れていた場合: Claude Code の更新で `/code-review` の引数の形が変わると、どの出荷もここで止まり、所有者が手を出すまで PR が作られない

**2. ruleset から `codex-review` を外す手順を、承認のあとに示す** — 「この変更の出荷とマージのあとの作業」

- Issue の記載: なし
- 決めたこと: 承認の依頼には1行だけ書き、承認のあとに、ほかの必須の検査がすべて通ってから手順を示す。所有者は、この PR のために2回操作する
- 他にありえた選択肢: 承認の依頼と一緒に手順を示し、所有者が1回で済ませる(requirements の記録 R1-1-4 が書いた形)
- 外れていた場合: 所有者が承認だけをして席を離れると、PR は `BLOCKED` のまま止まる。フック `check-ship-watch-before-stop.sh` は、この状態を「マージの途中」と読んで、返答の終わりを1回止める(D1-1-9)

**3. 集計の下書きの形を変え、古い下書きは作り直す** — 「Issue ごとの作業の集計」の「失敗したとき」

- Issue の記載: なし
- 決めたこと: `github.pl` の形の検査から2つの値を消す。この変更の前に作られた下書きは形が合わず公開されないので、Claude が作り直す
- 他にありえた選択肢: 形の検査で、2つの値を「あっても無くてもよい」にする
- 外れていた場合: マージの前後にまたがる下書きがあると、その Issue の集計が公開されず、Claude が気づいて作り直すまで残る。作り直す手順は、スキルにもスクリプトにも書かれない

**4. npm の registry を読む処理を、版を上げる仕組みと署名の確認から消す** — 「設計を見直すきっかけ」、版の部品、署名の部品

- Issue の記載: あり。「CI の道具の版を上げる仕組みが、Codex CLI を扱わなくなる」。npm の registry の処理をどこまで消すかは書かれていない
- 決めたこと: 応答の写しのフォルダ、`curl` を包む関数、`integrity_of`、`gh attestation verify` の偽物を消す
- 他にありえた選択肢: 道具によらない形で残す
- 外れていた場合: npm で配る道具を CI に足すときに、消した処理を作り直すことになる

**5. 書き方の例の題材を替え、組の中に注記を書く** — 「書き方の決まりの例」

- Issue の記載: なし(requirements の要件3.3 が、題材を今ある仕組みに替えると決めた)
- 決めたこと: 差し戻された文を出どころのとおりに写す決まりのファイルで、文の題材を書き換え、組に「#1080 で題材を今ある仕組みに替えた」と書き、冒頭の決まりに1行を足す
- 他にありえた選択肢: 組を消す。出どころが spec のファイルの組(組1、組2)は、出どころの文と例の文が食い違うことになる
- 外れていた場合: 例の文が出どころに残る文と違うので、決まりを変えたときの確かめ(一覧の文で決まりを試す)が、実際に差し戻された文でない文で行われる

**6. ゲート設定ファイルの `.github/` と `.claude/` を変え、テストを消す** — 「プロジェクトの決まりを守っているか」

- Issue の記載: あり。消すものを挙げている
- 決めたこと: テストのファイル2つを消し、テストの期待の値を替え、PR の本文に `Test-Change-Justification:` を書く
- 他にありえた選択肢: 無い(Issue が決めた)。所有者が承認のときに見る材料として挙げる
- 外れていた場合: escape-hatch と CODEOWNERS が承認まで止める

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 高 | design.md「文書と手順の記述」「ファイルの構成」「作らないもの」、テストの方針の「消した名前の残りを探す確認」 | 3つの言葉(codex、review-loop、OPENAI_API_KEY)で見つからない、Codex の審査と Codex CLI を指す記述が、一覧から抜けている(requirements の記録 R1-1-7 が design で書くとしたもの)。(1) `README.md` 325行「カバレッジ基準・別のAIによるレビューといった自動チェックの積み重ねで担保します」は、CLAUDE.md の6行と同じ中身の文である。(2) `.claude/skills/file-issue/SKILL.md` 237行「答えが本文に無いまま実装すると、自動レビューが答えを守らせられない」。(3) 道具の数を「4つの道具」と書いた文が、`.github/scripts/check-ci-tool-release-age.sh` 5行・36行・161行・165行(161行と165行は CI に出る文)、`.github/scripts/check-ci-tool-placement.sh` 11行・13行・24行・80行、`.github/scripts/tests/test-check-ci-tool-release-age.sh` 313行・325行・326行、`.github/scripts/tests/test-check-ci-tool-placement.sh` 200行・211行にある。4つのファイルは `## ファイルの構成` に無く、design は2つのスクリプトを「残す」とだけ書いている。どれもテストの方針の grep では見つからないので、誰も気づかないまま残る | 文書の部品に (1) と (2) の書き直しを足す。版の部品と `## ファイルの構成` に (3) の4つのファイルを足し、「4つの道具」を「3つの道具」にする(`test-check-ci-tool-release-age.sh` は期待の文も合わせる)。テストの方針に、3つの言葉で見つからない記述を探す言葉(「自動レビュー」「別のAI」「別AI」「AIレビュー」「クロスレビュー」「4つの道具」「4つの系統」「6件」「6種」)での確かめを足す |
| D1-1-2 | 中 | design.md「ファイルの構成」の `test-claude-auto-fix-workflows.sh` の行 | 「一覧(366-368行)」と書くが、一覧は367-369行で、`install-verified-codex.sh` は369行にある(`.github/scripts/tests/test-claude-auto-fix-workflows.sh` 369行)。research.md も同じ行番号を書いている | 行番号を 367-369行(消す行は369行)に直す |
| D1-1-3 | 中 | design.md「カナリアの PR の作成と判定」の `test-check-canary-results.sh` の箇条 | 直す箇所が足りない。`.github/scripts/tests/test-check-canary-results.sh` の231行(`VALID_CHECKS` の `codex-review`)、226行(「期待チェック5件」)、265行(「6種すべて」)、332行(「6件未満」)、334行・337行・342行(PR が5件のときの期待 `"5件"` と `"4件"`)、354行(`codex-review`。design は「346-353行」と書く)が挙がっていない。種類が5つになると、PR の数が足りない場合の見本の数と期待の値が変わるが、design は「`reset_defaults` の説明の6種を5種にする」しか書いていない | 上の行を箇条に足す。PR の数が足りない場合(334-342行)は、見本を4件と3件にして期待を合わせるのか、今の値のままにするのかを書く。`VALID_CHECKS` の `codex-review` を消したあとの検査の数も書く |
| D1-1-4 | 中 | design.md「部品の版の一覧と脆弱性の見張り」の `test-collect-inventory.sh` の箇条 | 直す箇所が足りない。`.github/scripts/tests/test-collect-inventory.sh` の233行(`check_eq "14" … 対象は14件`。対象を消すと13件)、236行と243行(名前の一覧の「Codex CLI」)が挙がっていない。554行は、npm の型の見本の正規表現を、実物の `inventory-targets.json` の Codex CLI の対象から `jq` で読んでいる。対象を消すと読めなくなるが、design は名前を替えるとしか書かず、正規表現をどこから持ってくるかと、553行の見本の鍵 `codex-version` を何に替えるかを決めていない | 233行・236行・243行を箇条に足す。554行は、正規表現をテストの中に直に書く形に替えると書き、見本の鍵の名前(たとえば `tool-version`)を決める |
| D1-1-5 | 中 | design.md「Issue ごとの作業の集計」の `test-report.sh` と `test-github.sh` の箇条 | 2つ目の値 `decided_method_stops` の箇所が挙がっていない。`.claude/scripts/usage/tests/test-github.sh` 849行(見本の値)と916行(表の行)、`.claude/scripts/usage/tests/test-report.sh` 876行と936行(表の行)である。design は `test-github.sh` について「`codex_rounds` の行を消す」とだけ書く。849行を残すと、キーの数を見る `fits` が見本を通さず、テストが落ちる | `test-github.sh` は848-849行と910行・916行、`test-report.sh` は870行・876行・930行・936行と書き、2つの値の両方を消すと書く |
| D1-1-6 | 中 | design.md「テストの方針」の単体テスト(要件2.1、2.2、2.5)と「消した名前の残りを探す確認」 | 節どうしが合わない。単体テストは「`_ctr_check_tool` が `codex` を知らない道具として扱う」「`codex` を渡すと使い方の誤りで終わる」を確かめると書くが、今のテストにその場合は無い(`test-verify-ci-tool.sh` 862-864行は `python` を渡す。`test-lib-ci-tool-releases.sh` に知らない道具の場合は無い)。場合を足すと、テストのファイルに `codex` の語が入り、同じ節の `git grep -n -i -E 'codex…'` が何も出さない確かめ(要件3.5)が通らない。「エラーを受けるファイルを `trap` で消すことを確かめる」も、今の `test-ci-tool-version-update.sh` に無く、版の部品もファイルの構成も、この場合を足すと書いていない | `codex` を渡す2つの確かめを消し、今ある「知らない道具」の場合(`python`)が通ることで確かめると書く。`trap` の確かめは、場合を足すなら版の部品に場合の名前と見るもの(実行のあとに一時ファイルが残らないこと)を書き、足さないならテストの方針から消す |
| D1-1-7 | 中 | design.md「プロジェクトの決まりを守っているか」の「使う外部の機能がこのリポジトリで使えるか」、「ship-it の SKILL.md」の「呼び出し方」 | 実測の書き方が足りない。「Claude Code 2.1.332 で確かめた」とあるが、いつ、何を、どう確かめたかが無い。research.md は、2026-12-05 に実行ファイルの中の文字列を読んだと書いていて、Skill の道具から `code-review` を呼んで結果が返るところまでは試していない。この設計の中心は、Claude が Skill の道具で組み込みの `/code-review` を呼べることである。呼べないか、結果が会話に返らない形なら、この PR の出荷が要件6.5 で止まり、design に戻る。「呼び出し方」が「その場で返さず裏で動いたことだけを返したとき」を仮の形で書いているのも、返る形を試していないためである | 承認の前に、作業のブランチで Skill の道具から `code-review` を引数 `low origin/main...HEAD plus uncommitted changes` で1回呼び、呼べたか、結果がどの形で返ったかを research.md に書く。design のこの項目に、確かめた日と、確かめた方法(実行ファイルの文字列と、実際の呼び出し)と、結果を書く。試せないなら、試していないことと、この PR の出荷で初めて分かることを書く |
| D1-1-8 | 低 | design.md「CI の道具の版の一覧と版を上げる仕組み」 | `CTR_NPM_REGISTRY` を読む処理を消すが、テストがこの変数を置く行が残る(`.github/scripts/tests/test-check-ci-tool-release-age.sh` 92行、`test-ci-tool-version-update.sh` 133行、`test-lib-ci-tool-releases.sh` 92行)。読む処理が無い変数なので、テストの動きは変わらない | 3つの行を消すと書く(`test-check-ci-tool-release-age.sh` は D1-1-1 でファイルの構成に足す) |
| D1-1-9 | 低 | design.md「この変更の出荷とマージのあとの作業」の「承認のあと」の箇条 | 承認のあと `codex-review` だけを待つ状態で見届けを終えると書くが、フック `.claude/hooks/check-ship-watch-before-stop.sh` 127-131行は、必須の検査がすべて通り、予約があり、承認待ちでない PR を「マージの途中」と読み、返答の終わりを1回止める。design はこのフックに触れていない。同じ状態では1回しか止めないので、2回目の返答で終えられる | フックが1回止めることと、そのときは ruleset の手順をもう一度全部書いて終えることを、箇条に書く |
| D1-1-10 | 低 | design.md「この変更の出荷とマージのあとの作業」の手順7の4の5の箇条 | requirements の記録 R1-1-4 は「承認待ちの `escape-hatch` を除いた必須の検査がそろったときに、承認の依頼と ruleset の手順を一緒に示す」を design で書くとした。design は、承認の依頼に1行だけ書き、手順は承認のあとに示す。記録のとおりではない(要件4.1 の文には合っている) | 記録のとおりに一緒に示すか、一緒に示さない理由(要件4.1 が、ほかの必須の検査がすべて通ったあとと決めている)を箇条に書く。申告2 も参照 |
| D1-1-11 | 低 | design.md「ship-it の SKILL.md」の「呼び出し方」 | requirements の記録 R1-2-2 は「PR の本文に書く `/code-review` の結果は、PR を作った回の `/ship-it` の中で動かした結果にする」を design で書くとした。閉じた PR しか無いブランチの扱いは書かれているが、こちらは文として書かれていない。scratchpad の `code-review-result.md` に前の回のファイルが残っていた場合の扱いも無い | 「手順5で写すのは、その回の `/ship-it` で書いた `code-review-result.md` である」の1文を足す |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階への指摘は無い。

- 往復: 1回目 / 高1 中6 低4

## サイクル1 往復2(2026-12-05)

### 審査の範囲

範囲: 差分

- design.md「テストの方針」の単体テスト(要件2.1、2.2、2.5)の `test-lib-ci-tool-releases.sh` の行(399行): 差分は、D1-1-6 の直しとして、同じ箇条の `test-ci-tool-version-update.sh` の行と `test-verify-ci-tool.sh` の行を直した。D1-1-6 は `test-lib-ci-tool-releases.sh` の行も挙げていたので、直っているかを見た
- design.md「部品の版の一覧と脆弱性の見張り」の `test-inventory.sh` の196行と198行の箇条(319行): 差分が同じファイルの195行・197-198行・203行の箇条を足したので、2つの箇条が合うかを見た
- design.md「CI の道具の版の一覧と版を上げる仕組み」の `ci-tool-version-update.sh` の5行の箇条: 差分が「4つの道具」を探す確認を足したので、同じ言葉を書いたほかの行が直す一覧にあるかを見た(5行は直す一覧にある)
- design.md「この変更の出荷とマージのあとの作業」の手順7の番号: 差分が手順7の1と3に名前を足したので、`ship-it/SKILL.md` の手順7の見出しと合うかを見た
- requirements.md の要件1.7、1.8、2.1、2.2、2.4、3.1、3.5、4.1、6.1: 差分が直した部品とテストの方針が対応する受入基準である。受入基準の文は変わっていないので、確かめ方だけを見直した

### 実ファイルで確かめた文

- プロジェクトの決まり「2026-12-05 に、Skill の道具から `code-review` を引数 `low origin/main...HEAD plus uncommitted changes` で呼び、`ReportFindings` で指摘を返す形で動くことを確かめた」: `.kiro/specs/replace-codex-review-with-code-review/research.md` 30行、94行(確かめた日と方法と結果の控えがある。呼び出しそのものは、ファイルからは確かめられない) / 合っていた
- ファイルの構成「`test-claude-auto-fix-workflows.sh` の一覧は367-369行で、`install-verified-codex.sh` は369行」: `.github/scripts/tests/test-claude-auto-fix-workflows.sh` 367-369行 / 合っていた
- 版の部品「`check-ci-tool-release-age.sh` の5行・36行・161行・165行、`check-ci-tool-placement.sh` の11行・13行・24行・80行、`test-check-ci-tool-release-age.sh` の313行・325行・326行、`test-check-ci-tool-placement.sh` の200行・211行に『4つの道具』がある」: 各ファイルの各行(`.github/` の下で「4つの道具」を書くのは、この4つのファイルと `ci-tool-version-update.sh` 5行だけ) / 合っていた
- カナリアの部品「`test-check-canary-results.sh` の226行は稼働中の検査の件数、231行は `VALID_CHECKS` の `codex-review`、252行と265行は『6種』、332行は『6件未満』、334-342行は欠落の場合、346-354行は `codex-review` を使う場合」: 同ファイルの各行。`check-canary-results.sh` 266行の文は見つかった件数を出すので、5種で1件が欠ければ「4件」、2件が欠ければ「3件」になる / 合っていた
- 集計の部品「`test-report.sh` の870行・876行・930行・936行と909行、`test-github.sh` の848行・849行・910行・916行」: `.claude/scripts/usage/tests/test-report.sh` と `test-github.sh` の各行 / 合っていた
- 見張りの部品「`test-collect-inventory.sh` の233行は『14』、236行と243行は名前の一覧、246-248行は Codex CLI の対象を確かめる行、554行は実物の対象の一覧から正規表現を読む、663-688行と881行に同じ名前がある」: `.github/scripts/tests/test-collect-inventory.sh` の各行。直に書く正規表現は、`.github/audit/inventory-targets.json` 52行の正規表現の鍵の名前だけを替えたものである / 合っていた
- 見張りの部品「`.claude/scripts/vuln-watch/tests/test-inventory.sh` の195行の正規表現、203行の `npm:(?!\@openai/)`」: 同ファイル 195行、203行 / 合っていた
- 見張りの部品「197-198行の場所の期待から `npm:@openai/codex` とその場所を消す」: 同ファイル 197-199行。鍵 `npm:@openai/codex` は198行にあり、その場所(最後の `.github/workflows/review.yml`)は199行にある / 食い違っていた(D1-2-3)
- 文書の部品「`file-issue/SKILL.md` 237行の『自動レビューが答えを守らせられない』」「`README.md` 325行の『別のAIによるレビュー』」: 各ファイルの各行 / 合っていた
- 出荷の部品「手順7の1(衝突の確かめ)、手順7の3(状態の読み取り)」: `.claude/skills/ship-it/SKILL.md` 130行、151行 / 合っていた
- テストの方針「`test-verify-ci-tool.sh` の862-864行は `python` を渡す知らない道具の場合で、使い方の文を確かめる」: `.claude/scripts/ci-tool-signature/test-verify-ci-tool.sh` 862-864行 / 合っていた
- テストの方針「`test-lib-ci-tool-releases.sh` で、`_ctr_check_tool` が `codex` を知らない道具として扱うことを確かめる」: `.github/scripts/tests/test-lib-ci-tool-releases.sh` に、`_ctr_check_tool` の名前も、知らない道具を渡す場合も無い(`_ctr_check_tool` は `lib-ci-tool-releases.sh` 158行にあるだけ) / 食い違っていた(D1-2-2)
- テストの方針「追加の言葉の `git grep` の出した行が、すべて直す一覧か、残す一覧(README の367-369行と446行、`test-render.sh` の162行、`owner-writing-examples.md` の308行・799行・1310行、`test-lib-claude-auto-fix.sh` の53行と307行、`spec-review/SKILL.md` の3行)にある」: 同じ言葉でリポジトリを検索すると、どちらの一覧にも無い行が出る。`.kiro/settings/rules/owner-writing-examples.md` 1314行・1397行・1398行・1402行・1403行、`.kiro/settings/rules/owner-writing.md` 98行・173行・177行・660行・1022行、`.kiro/settings/rules/spec-writing.md` 193行(「76件」)、`backend/internal/resume/rules_test.go` 77行(「6件」)、`backend/internal/resume/testdata/export/markdown/201.md` 1063行・2318行(「26件」「16件」) / 食い違っていた(D1-2-1)

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.7 | `test-check-canary-results.sh` | `alpine:3` のコンテナ。CI の Guardrails | `escape-hatch` を止めた見本の期待一覧。5種のときの件数の期待(「4件」「3件」) | 「カナリアの PR の作成と判定」の `test-check-canary-results.sh` の箇条 |
| 1.8 | `test-report.sh`、`test-github.sh` | ホストの bash と perl。CI の Guardrails | 2つの値を外した見本と表の期待 | 「Issue ごとの作業の集計」 |
| 2.1 | `test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh`、`test-check-ci-tool-release-age.sh`、`test-check-ci-tool-placement.sh` | `alpine:3` のコンテナ。CI の Guardrails | 偽の `curl` と `gh`。`_ctr_check_tool` に `codex` を渡す確かめは、今のテストに無く、作るとも書かれていない(D1-2-2) | 「CI の道具の版の一覧と版を上げる仕組み」、テストの方針 |
| 2.2 | `test-verify-ci-tool.sh`(862-864行の `python` の場合) | ホストの bash と gpg。CI の Guardrails | テストの鍵 | 「配布元の署名で版を確かめる仕組みと ci-tool-fast-update」、テストの方針 |
| 2.4 | `test-collect-inventory.sh`、`test-inventory.sh`、`test-vuln-watch.sh` | `alpine:3` のコンテナ。ホストの bash と perl | テストに直に書く正規表現と、見本の鍵 `tool-version`。対象の数の期待「13」 | 「部品の版の一覧と脆弱性の見張り」 |
| 3.1 | 消した名前の残りを探す確認(3つの言葉と、追加の言葉) | ホストの git | 追加の言葉で出る行の、残す一覧。一覧に抜けがある(D1-2-1) | 「文書と手順の記述」、テストの方針の「消した名前の残りを探す確認」 |
| 3.5 | `git grep -n -i -E` と `git ls-files` の2つのコマンド | ホストの git | 無い。`test-lib-ci-tool-releases.sh` に `codex` を渡す場合を足すと、この確かめが通らない(D1-2-2) | テストの方針の「消した名前の残りを探す確認」 |
| 4.1 | この PR の見届け(`gh pr view` と `gh pr checks --required`) | ホストの gh | 所有者の承認と、所有者の ruleset の操作 | 「この変更の出荷とマージのあとの作業」 |
| 6.1 | この PR を出荷する `/ship-it` | 所有者の PC の Claude Code | Skill の道具から `code-review` を呼べること(2026-12-05 に確かめた記録がある) | 「プロジェクトの決まりを守っているか」、「ship-it の SKILL.md」 |

### 申告

この往復の差分に、新しく申告する決定は無い。往復1の申告1〜6は変わらない。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 中 | design.md「テストの方針」の「消した名前の残りを探す確認」(406行) | 残す一覧が足りない。追加の言葉の `git grep` は、直す一覧にも残す一覧にも無い行を出すので、「出した行が、すべて…一覧にある」の確かめは、書いたとおりには通らない。出るのは次の行である。(1) 「別のAI」: `.kiro/settings/rules/owner-writing-examples.md` 1314行・1397行・1398行・1402行・1403行、`.kiro/settings/rules/owner-writing.md` 173行・177行・1022行(どれも Codex の審査のことではない)。(2) 「6件」: `owner-writing.md` 98行・660行(例のファイルの799行と308行の引用)、`.kiro/settings/rules/spec-writing.md` 193行(「76件」)、`backend/internal/resume/rules_test.go` 77行、`backend/internal/resume/testdata/export/markdown/201.md` 1063行・2318行(「26件」「16件」)。残す一覧の `spec-review/SKILL.md` 3行の「別モデル」は、この `git grep` の言葉に当たらないので、出ない | 残す一覧に (1) と (2) の行を足す。「6件」は数字の途中にも当たるので、`backend/` と `frontend/` を検索から外すか、言葉を「カナリア」と組にするなど、当たる行を絞る形にしてもよい。「別モデル」の行は一覧から消す |
| D1-2-2 | 中 | design.md「テストの方針」の単体テスト(要件2.1、2.2、2.5)の `test-lib-ci-tool-releases.sh` の行(399行) | D1-1-6 の直しが、この行に届いていない。「`_ctr_check_tool` が `codex` を知らない道具として扱い」を確かめると書くが、`.github/scripts/tests/test-lib-ci-tool-releases.sh` に、知らない道具を渡す場合は無く、版の部品もこの場合を足すと書いていない。場合を足して `codex` を渡すと、テストのファイルに `codex` の語が入り、同じ節の `git grep -n -i -E 'codex…'` が何も出さない確かめ(要件3.5)が通らない | 「`_ctr_check_tool` が `codex` を知らない道具として扱い、」を消し、残る3つの道具の版の一覧と公開日時と注記の URL が今と同じに返ることだけを書く。知らない道具の扱いを確かめたいなら、版の部品に、場合の名前と、渡す名前(`codex` でない名前。たとえば `python`)と、期待する終わり方(2)を書く |
| D1-2-3 | 中 | design.md「部品の版の一覧と脆弱性の見張り」の `.claude/scripts/vuln-watch/tests/test-inventory.sh` の箇条(315行) | 行番号が合わない。「197-198行の場所の期待から `npm:@openai/codex` とその場所を消す」と書くが、場所の期待の値は199行にある(`.claude/scripts/vuln-watch/tests/test-inventory.sh` 199行の最後の `.github/workflows/review.yml`)。198行にあるのは鍵の並びだけである。同じ節の319行の「196行と198行の期待から Codex CLI の部品を消す」とも、同じ直しを2回書いている | 「197-199行の場合は、198行の鍵の並びから `npm:@openai/codex` を消し、199行の期待の値から最後の `.github/workflows/review.yml` を消す」と書く。319行の `test-inventory.sh` の文は、315行にまとめて消す |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階への指摘は無い。

- 往復: 2回目 / 高0 中3 低0

## サイクル1 往復3(2026-12-05)

### 審査の範囲

範囲: 差分

- design.md「作らないもの」の、審査役を「別のAI」と書いた記述の箇条(27行): 差分が、テストの方針の追加の言葉の検索の場所を `.github` `.claude` `README.md` `CLAUDE.md` `doc` に限り、残す一覧を書き直した。27行は、「別のAI」と書いた記述のある場所を挙げた文で、残す一覧と同じ行を指すはずなので、2つが合うかを見た
- design.md「書き方の決まりの例」の題材を替える組の一覧(359行)と、`.kiro/settings/rules/` の2つのファイル: 差分が、追加の言葉の検索から `.kiro/settings/rules/` を外した。外したあとも、Codex の審査を指す記述が直す一覧にすべて載っているかを見た。差分が組ごとに足した、外れた書き方の説明が、例のファイルの「当たる決まり」と合うかも見た
- design.md「部品の版の一覧と脆弱性の見張り」の `test-inventory.sh` の箇条(314行): 差分が行番号を直したので、実ファイルの行と合うかを見た
- design.md「ship-it の SKILL.md」の「呼び出し方」の、`/code-review` を呼び直さない箇条(189行)と、「いつ動くか」の `gh pr list` が3回失敗したときの箇条(179行): 差分が、処理の流れの「審査は流し直さない」を消し、「失敗したとき」を2つの場合に書き直したので、同じことを書いたほかの箇所と合うかを見た
- design.md「この変更の出荷とマージのあとの作業」の「承認のあと」の箇条(374行)と「失敗したとき」(391行): 差分が、使う既存の仕組みと失敗したときの扱いから、ruleset の手順を示す時点の文を消したので、同じ中身が部品の節に残っているかを見た
- requirements.md の要件1.1、1.2、1.4〜1.9、2.1、2.2、2.4、2.5、3.1〜3.5、6.1〜6.5 と範囲の「この spec で決めないこと」: 差分が、テストの方針の要件の番号に要件の中身の説明を足し、作らないものから1行を消したので、説明が受入基準の文と合うかを見た

### 実ファイルで確かめた文

- 見張りの部品「`test-inventory.sh` の195行は部品を選ぶ正規表現、196行は期待の値、198行は部品の並び `qw(…)`、199行は場所の期待で、その部品の場所は `.github/workflows/review.yml`、203行は `npm:(?!\@openai/)`」: `.claude/scripts/vuln-watch/tests/test-inventory.sh` 195-203行 / 合っていた
- テストの方針「追加の言葉の検索を `.github` `.claude` `README.md` `CLAUDE.md` `doc` で流すと、出る行は、直す一覧の行と、残す一覧(README の367-369行と446行、`test-render.sh` の162行、`test-lib-claude-auto-fix.sh` の53行と307行)の行だけである」: 同じ言葉で5つの場所を検索した(`.claude/.state/` と `.claude/worktrees/` は `.gitignore` 5行と9行で git の管理の外)。出た行は、直す一覧の行と、消すファイルの行と、残す一覧の7行だけだった / 合っていた
- テストの方針「`.kiro/settings/rules/` の書き方の例が、Codex の審査と関係のない『別のAI』を持つ」: `.kiro/settings/rules/owner-writing-examples.md` 1310行・1314行・1397-1403行、`owner-writing.md` 173行・177行・1022行 / 合っていた
- 作らないもの「spec-review の審査役を『別のAI』と書いた記述があるのは、README の367-369行と446行、kiro-impl の VERDICT、`extract.pl` の1149行である」: `.claude/scripts/usage/extract.pl` 1149行は、補助役の報告から `VERDICT:` の行を読む正規表現で、「別のAI」の語も、spec-review の審査役の記述も無い。`.claude/skills/kiro-impl/` の下にも「別のAI」「別AI」の語は無い(`SKILL.md` 123-124行と `templates/reviewer-prompt.md` 101-106行は、確認役の判定の欄の書式を書いている)。`.claude/` の下で「別のAI」「別AI」に当たる行は1つも無い / 食い違っていた(D1-3-1)
- 例の部品「組1は別々のことを1つの行に詰め込んだ組、組2は長い条件を文の前に置いた組、組17は矢印でつないだ組、組23は指すものを言い切っていない組、組34は別々のことを1つの行に詰め込んだ組、組53は矢印でつないだ組、組61は括弧に補足を詰め込んだ組」: `.kiro/settings/rules/owner-writing-examples.md` 30-33行、45-47行、372-375行、488-491行、723-726行、1125-1128行、1266-1269行の「当たる決まり」 / 合っていた
- テストの方針「集計の表の2つの行の名前は『PR の Codex レビューとの往復』と『自動レビューが、Issue の決めた方式から外れたとして PR を止めた』で、値の名前は `codex_rounds` と `decided_method_stops`」: `.claude/scripts/usage/report.pl` 1640行、1646行 / 合っていた
- テストの方針「`.github/CLAUDE.md` の『期待一覧を変えるとき』は、期待一覧を読む3本のテストを挙げている」: `.github/CLAUDE.md` 82-85行 / 合っていた
- 文書の部品「README の直す箇所は13か所で、325行は品質を担保する自動チェックの並び」: `README.md` 52行、67行、99行、126行、146行、311行、325行、339行、393行、423行(箇条の数は13) / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.8 | `test-report.sh`、`test-github.sh` | ホストの bash と perl。CI の Guardrails | 2つの行の名前と2つの値の名前(本文に書かれた) | 「Issue ごとの作業の集計」、テストの方針の要件1.8の単体テスト |
| 2.1 | `test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh` ほか | `alpine:3` のコンテナ。CI の Guardrails | 偽の `curl` と `gh`。`codex` を渡す場合は足さない | 「CI の道具の版の一覧と版を上げる仕組み」、テストの方針 |
| 2.4 | `test-collect-inventory.sh`、`test-inventory.sh`、`test-vuln-watch.sh` | `alpine:3` のコンテナ。ホストの bash と perl | `test-inventory.sh` の196行・198行・199行の期待から Codex CLI の部品とその場所を外した値 | 「部品の版の一覧と脆弱性の見張り」の `test-inventory.sh` の箇条 |
| 3.1 | 消した名前の残りを探す確認(3つの言葉と、追加の言葉) | ホストの git(`git grep -P`) | 探す5つの場所と、残す一覧の7行 | テストの方針の「消した名前の残りを探す確認」 |
| 3.3 | 差分で組ごとに比べる | ホスト | 題材を替える組の一覧。追加の言葉の検索は `.kiro/settings/rules/` を見ないので、この一覧と差分の確かめだけが頼りになる(D1-3-2) | 「書き方の決まりの例」、テストの方針の文書の確認 |
| 3.5 | `git grep -n -i -E` と `git ls-files` の2つのコマンド | ホストの git | 無い | テストの方針の「消した名前の残りを探す確認」 |
| 6.3 | この PR を出荷する `/ship-it`(流し直しは `/verify-all` と3つのスクリプト) | 所有者の PC の Claude Code | 無い | 「ship-it の SKILL.md」の「呼び出し方」の、`/code-review` を呼び直さない箇条 |
| 6.5 | SKILL.md の文の目視 | ホスト | 無い | 「ship-it の SKILL.md」の「失敗したとき」と「いつ動くか」 |

### 申告

この往復の差分に、新しく申告する決定は無い。往復1の申告1〜6は変わらない。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-3-1 | 中 | design.md「作らないもの」の、審査役を「別のAI」と書いた記述の箇条(27行) | 今あるものについての文が実ファイルと食い違う。27行は、spec-review の審査役を「別のAI」と書いた記述が「kiro-impl の VERDICT、`extract.pl` の1149行」にもあると書く。`.claude/scripts/usage/extract.pl` 1149行は `VERDICT:` の行を読む正規表現で、「別のAI」の語は無い。`.claude/skills/kiro-impl/` の下にも無い。`.claude/` の下で「別のAI」「別AI」に当たる行は無い。テストの方針の残す一覧(README の367-369行と446行だけを「別のAI」の行として挙げる)とも合わない。27行のとおりなら、追加の言葉の検索が `.claude/` の2つの場所を出し、「出した行が、すべて残す一覧にある」の確かめが通らないことになる。実ファイルでは出ないので、確かめは通る。作るものは変わらないが、`common.md` の「事実の誤り」のとおり中にする | 27行の「この記述があるのは」の文を、「この記述があるのは、README の367-369行と446行である」にする。kiro-impl の VERDICT と `extract.pl` の1149行を変えないことを書き残したいなら、別の文にして、理由(確認役の判定の欄で、Codex の審査の判定ではない)を書く |
| D1-3-2 | 低 | design.md「テストの方針」の「消した名前の残りを探す確認」(417行) | 「探す場所を、この変更が直すファイルのあるフォルダとファイルに限る」と書くが、この変更は `.kiro/settings/rules/` の2つのファイルも直す。そこは探す場所に入っていない。`.kiro/settings/rules/` にある、3つの言葉を持たない Codex の審査の記述(`owner-writing-examples.md` の19-43行と712行・719行、`owner-writing.md` の302-323行の「自動レビュー」)は、どの検索にも出なくなり、題材を替える組の一覧と、差分で組ごとに確かめる確認だけで見つける。今のファイルでは、当たる行はすべて題材を替える組の一覧に載っている | 「この変更が直すファイルのあるフォルダとファイルのうち、`.kiro/settings/rules/` を除いた場所に限る」と書き、`.kiro/settings/rules/` の2つのファイルは題材を替える組の一覧で確かめると書く |

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階への指摘は無い。

- 往復: 3回 / 未解決: 1件

## サイクル2 往復1(2026-12-05)

### 審査の範囲

範囲: 差分

- design.md「テストの方針」の「消した名前の残りを探す確認」の残す一覧(438行): 差分が、「作らないもの」の27行から「kiro-impl の VERDICT、`extract.pl` の1149行」を消した(D1-3-1 の直し)。27行は「別のAI」と書いた記述の場所を挙げた文で、残す一覧と同じ行を指すはずなので、2つが合うかを見た
- design.md「作らないもの」の30行と31行: 差分が、「この変更の出荷とマージのあとの作業」の役割から「作業の手順をスキルやスクリプトに書かず」と「ruleset と変数と秘密を変えず、所有者に手順を示す」を消した。同じ決まりがほかの箇所に残っているかを見た(30行と31行に残っている)
- design.md「ship-it の SKILL.md」の役割(173行)と概要(7行): 差分が、全体の構成の87行から「手順1の最後に段を足す」を消した。段を足す場所がほかの箇所に残っているかを見た(2つの箇所に残っている)
- design.md「Codex の審査の仕組みの削除」の「失敗したとき」(225行): 差分が、「失敗したときの扱い」の1つ目の箇条を、この箇所を指す形に書き換えた。指す先に、探し方(`git grep -n`)と、残ると何が起きるかが書かれているかを見た(書かれている)
- design.md「この変更の出荷とマージのあとの作業」の「失敗したとき」(412行): 差分が、「承認のあと」の箇条の3つの条件の書き方を変えた。同じ3つの条件を書いた412行と合うかを見た(合っている)
- requirements.md の範囲の「この spec で決めないこと」(50行)と要件3.1(87行): 差分が、「作らないもの」の24行から「ほかの spec が Codex の審査を作ると書いていても、その本文は残す」を消した。残った「`.kiro/specs/` の下のファイルを変えない」が requirements と合うかを見た(合っている)
- `.kiro/settings/rules/owner-writing-examples.md` と `owner-writing.md`: 差分が、題材を替える組の一覧を箇条に分け、「8つの組と、2か所の引用」の数を足した。数と行が実ファイルと合うかを見た
- 箇条に分けただけの箇所(`test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh`、`test-verify-ci-tool.sh` の箇条)と、言葉を替えただけの箇所(「registry」を「レジストリ」、「commit」を「コミット」、主語を足した文): 前の文と中身が同じかを差分の行で比べた。中身は変わっていない。影響を受けるほかの箇所は無い

### 実ファイルで確かめた文

- 作らないもの「spec-review の審査役を『別のAI』と書いた記述があるのは、README の367-369行と446行である」: `README.md` 367-369行、446行。`README.md` `CLAUDE.md` `.claude/` `.github/` `doc/` を「別のAI」「別AI」で検索して出たほかの行は、`README.md` 325行・339行・423行と `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` 189行で、どれも Codex の審査を指し、直す一覧にある。`.claude/` の下に当たる行は無い / 合っていた
- 使う既存の仕組み「`sync-labels.yaml` は、`labels.json` から外したラベルを GitHub から消す」: `.github/workflows/sync-labels.yaml` 6-8行 / 合っていた
- 全体の構成「手順8の『手順1から出荷し直す』が、手順の番号を参照している」: `.claude/skills/ship-it/SKILL.md` 314行 / 合っていた
- 使う技術「Claude は、shellcheck を `koalaman/shellcheck:v0.11.0` のイメージで流す」「テストのファイルを、`.github/CLAUDE.md` の形の `alpine:3` のコンテナで流す」: `.github/CLAUDE.md` 23行、48行、`.github/workflows/guardrails.yaml` 60行、`.claude/skills/verify-all/SKILL.md` 42行 / 合っていた
- 例の部品「題材を替えるのは、`owner-writing-examples.md` の8つの組(組1、組2、監査手順の見出しの組、組17、組23、組34、組53、組61)と、`owner-writing.md` の2か所の引用(302-323行、695行)である」: `.kiro/settings/rules/owner-writing-examples.md` 15-47行(組1と組2)、337-356行(監査手順の見出しの組は組16で、351行はこの組の中にある)、358-375行(組17)、472行・707行・1111行・1256行の見出し。2つのファイルを「codex」「自動レビュー」「review-loop」「OPENAI」で検索して出た行は、すべてこの8つの組と2か所の引用の中にある / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.6 | `test-sync-labels.sh`。マージのあとは `sync-labels.yaml` がラベルを消す | `alpine:3` のコンテナ。CI の Guardrails | 無い | 「ラベルの一覧」、「使う既存の仕組み」の `sync-labels.yaml` の箇条 |
| 1.7 | `test-check-canary-results.sh` | `alpine:3` のコンテナ。CI の Guardrails | `escape-hatch` を止めた見本の期待一覧 | 「カナリアの PR の作成と判定」の「停止中の見本」の箇条 |
| 2.1 | `test-ci-tool-version-update.sh`、`test-lib-ci-tool-releases.sh` | `alpine:3` のコンテナ。CI の Guardrails | 偽の `curl` と `gh`。Terraform の取り先が JSON でない応答を返す見本 | 「CI の道具の版の一覧と版を上げる仕組み」の2つのテストの箇条 |
| 2.2 | `test-verify-ci-tool.sh` | ホストの bash と gpg。CI の Guardrails | テストの鍵 | 「配布元の署名で版を確かめる仕組みと ci-tool-fast-update」の `test-verify-ci-tool.sh` の箇条 |
| 3.1 | 消した名前の残りを探す確認(3つの言葉と、追加の言葉) | ホストの git(`git grep -P`) | 探す5つの場所と、残す一覧の7行。27行の「別のAI」の場所は、残す一覧と同じ README の4行になった | 「作らないもの」の27行、テストの方針の「消した名前の残りを探す確認」 |
| 3.3 | 差分で組ごとに比べる | ホスト | 題材を替える8つの組と2か所の引用の一覧 | 「書き方の決まりの例」、テストの方針の文書の確認 |
| 4.1 | この PR の見届け(`gh pr view` と `gh pr checks --required`) | ホストの gh | 所有者の承認と、所有者の ruleset の操作。`codex-review` だけを待つ状態を見分ける3つの条件 | 「この変更の出荷とマージのあとの作業」の「承認のあと」の箇条 |
| 4.2 | Issue #1080 のコメント | GitHub | 所有者の返事 | 同じ部品の「マージを見届けたあと」の1つ目の箇条 |
| 5.2 | `gh issue view 696` と `gh issue edit 696` | GitHub | scratchpad のファイル | 同じ部品の「マージを見届けたあと」の2つ目の箇条 |
| 6.5 | SKILL.md の文の目視 | ホスト | 無い | 「ship-it の SKILL.md」の「失敗したとき」と「いつ動くか」 |

### 申告

この往復の差分に、新しく申告する決定は無い。サイクル1 往復1の申告1〜6は変わらない。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|

指摘は無い。サイクル1 往復3 の D1-3-1 は、27行の直しで解けた。

### 前の段階への指摘

| ID | 対象 | レベル | 作るもの | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|---|---|

前の段階への指摘は無い。

- 往復: 1回で収束 / 未解決: 0件
