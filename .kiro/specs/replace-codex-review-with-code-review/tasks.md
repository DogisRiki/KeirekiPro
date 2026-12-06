# タスク

- [x] 1. Codex の審査の仕組みと、Codex の審査だけが使っていた処理を消す
- [x] 1.1 Codex の審査のワークフローと、Codex CLI を入れる処理と、指摘に対応するスキルを消す

  Claude は、design.md の「Codex の審査の仕組みの削除」の節に挙げた7つのファイルを `git rm` で消す。Claude は、消したファイルを呼んでいた `guardrails.yaml` のテストのステップと、`test-claude-auto-fix-workflows.sh` の偽のスクリプトに替えるファイルの一覧を、同じ節のとおりに直す。`usage-config.json` のスキルの分類から `review-loop` を消す作業は、同じファイルを読む集計のテストを直すタスク 1.5 で行う。
  - 完了の確かめ方: `git ls-files -- ':!.kiro/specs' | grep -i -E 'codex|review-loop'` が何も出さない。消した7つのファイルの名前ごとに `git grep -n` を流すと、`guardrails.yaml` と `test-claude-auto-fix-workflows.sh` の行が出ない。alpine:3 のコンテナで流した `test-claude-auto-fix-workflows.sh` の場合 `target_cooldown_judge` と `target_cooldown_signature` と `target_cooldown_signature_fail` が通る
  - 受入基準とテストの対応: 要件1の受入基準1(ワークフロー `codex-review.yml` を消す)と受入基準2(Codex CLI を確かめて入れる処理とそのテストを消す)と受入基準3(`/review-loop` を消す)と受入基準4(Codex の審査だけが使っていた処理とそのテストを消す)は、`git ls-files` で7つのファイルが無いことと、`git grep -n` で呼ぶ箇所が残っていないことで確かめる。受入基準1のうち、この変更のあとの PR の検査の一覧に `codex-review` が出ないことは、この変更の PR の検査の一覧で確かめるタスク 6.1 で確かめる
  - _要件: 1.1, 1.2, 1.3, 1.4_

- [x] 1.2 必須の検査の期待一覧から codex-review を消す (並行可)

  Claude は、design.md の「必須の検査の期待一覧とその読み手」の節のとおり、`required-checks.json` から `codex-review` の項目を消し、`check-audit-skipped-required.sh` の説明の例を、検査の名前を挙げない文に替える。Claude は、期待一覧を読む4つのテストの見本の値の `codex-review` を `paused-check` に替え、`test-check-audit-skipped-required.sh` の ruleset の見本から `codex-review` を消す。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-check-audit-skipped-required.sh` の全体と、`test-check-audit-dependabot-stuck.sh` と `test-claude-auto-fix-sweep.sh` と `test-lib-claude-auto-fix.sh` の全部の場合が通る。期待一覧と、`check-audit-skipped-required.sh` と、4つのテストのファイルに `git grep -n -i codex` を流すと、何も出ない。この4つのテストのほかに、`test-check-canary-results.sh` も期待一覧を読む。Claude は、`test-check-canary-results.sh` の、実物の期待一覧を読む場合の期待を、カナリアの種類と一緒に直す。そのため、Claude は、このテストを、カナリアの PR の種類を消すタスク 1.3 で直してから流す
  - 受入基準とテストの対応: 要件1の受入基準5(期待一覧から `codex-review` を消す)は、`git grep` で期待一覧に `codex-review` が無いことと、`test-check-audit-skipped-required.sh` の ruleset の見本の場合が、消したあとの期待一覧と同じ並びで通ることで確かめる。要件1の受入基準9(残る検査とテストが同じに動き通る)のうち、止めた検査の扱いは、4つのテストの、見本の名前を `paused-check` に替えた場合(`test-claude-auto-fix-sweep.sh` の `red_check` など)が、替える前と同じ期待の値で通ることで確かめる
  - _要件: 1.5, 1.9_
  - _対象の部品: 必須の検査の期待一覧とその読み手_

- [x] 1.3 カナリアの PR の種類から、Codex の審査が見つけるはずだった種類を消す

  Claude は、design.md の「カナリアの PR の作成と判定」の節のとおり、`create-canary-prs.sh` と `check-canary-results.sh` から種類 `known-bug` を消して6種を5種にし、`canary.yaml` と `canary-verify.yaml` の説明を5種と5件に合わせる。Claude は、`test-check-canary-results.sh` の種類の一覧と見本と件数の期待を、同じ節のとおりに直す。このタスクは、期待一覧から `codex-review` を消すタスク 1.2 のあとに置く。`test-check-canary-results.sh` の実物の期待一覧を読む場合は、タスク 1.2 で `paused` の項目が無くなった期待一覧を読むためである。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-check-canary-results.sh` の全体が通る。`.github/CLAUDE.md` の「期待一覧を変えるとき」に挙げた期待一覧を読む3本のテスト(`test-check-audit-skipped-required.sh`、`test-check-audit-dependabot-stuck.sh`、`test-check-canary-results.sh`)を、alpine:3 のコンテナで続けて流すと、すべて通る。カナリアの4つのファイルとテストに `git grep -n -i -P 'codex|known-bug|(?<![0-9])6件|(?<![0-9])6種'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件1の受入基準7(カナリアの PR の作成と判定から、Codex の審査が見つけるはずだった種類を外す)は、`test-check-canary-results.sh` の、5種のカナリアが期待する検査に対応する場合と、PR が5件に満たないときに欠けた種類を報告する場合で確かめる。要件1の受入基準9のうち、止めた検査に対応する種類を停止中として扱う処理は、`escape-hatch` を `paused` にした見本で、種類 `skipped-test` の check-runs を読まずに停止中として扱う場合で確かめる。Claude は、この場合の見本を Codex の審査から `escape-hatch` に替え、同じ動きを確かめ続ける。そのため、Claude は、完了条件の4つ目のとおり、`check-canary-results.sh` の停止中の扱いを写しで壊して、この場合が失敗することを確かめる。`test-check-canary-results.sh` は、場合を選んで流す形を持たない。そのため、Claude は写しのテストの全体を流す
  - _要件: 1.7, 1.9_
  - _依存: 1.2_

- [x] 1.4 ラベルの一覧から codex-overruled を消す (並行可)

  Claude は、design.md の「ラベルの一覧」の節のとおり、`labels.json` から `codex-overruled` の項目を消し、`test-sync-labels.sh` の期待するラベルの一覧から `"codex-overruled"` を外す。Claude は、GitHub のラベルを手で消さない。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-sync-labels.sh` の全体が通る。`labels.json` と `test-sync-labels.sh` に `git grep -n -i codex` を流すと、何も出ない
  - 受入基準とテストの対応: 要件1の受入基準6(ラベルの一覧から `codex-overruled` を消す)は、`test-sync-labels.sh` の、実物の `labels.json` のラベルの名前を期待の一覧と比べる場合で確かめる。マージのあとに GitHub からラベルが消えることは、マージのあとの作業のタスク 6.2 で `gh label list` を読んで確かめる
  - _要件: 1.6_
  - _対象の部品: ラベルの一覧_

- [x] 1.5 Issue ごとの作業の集計から、Codex の審査に関わる2つの行と、`/review-loop` のスキルの分類を消す (並行可)

  Claude は、design.md の「Issue ごとの作業の集計」の節のとおり、`report.pl` から、2つの行と2つの値(`codex_rounds` と `decided_method_stops`)を数える処理と、PR のコメントを読む処理を消す。Claude は、`github.pl` の行の名前と形の検査から2つの値を消し、`test-report.sh` と `test-github.sh` の見本と期待を合わせる。Claude は、design.md の「Codex の審査の仕組みの削除」の節のとおり、`usage-config.json` のスキルの分類から `review-loop` を消す。`report.pl` と `github.pl` が `usage-config.json` を読むので、Claude は、`usage-config.json` を、集計の処理とテストと同じタスクで直す。
  - 完了の確かめ方: Git Bash で流した `.claude/scripts/usage/tests/` の `test-report.sh` と `test-github.sh` の全体と、`test-usage.sh` と `test-extract.sh` が通る。`.claude/scripts/usage/` に `git grep -n -i -E 'codex|decided_method|review-loop'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件1の受入基準8(集計が Codex の審査に関わる2つの行を出さない)は、`test-report.sh` の、PR のコミットと検査の結果から `ci_fix` と `size_check_stops` を数える場合と、表の行の名前の一覧を確かめる場合で確かめる。`test-github.sh` の、2つの値の無い下書きが形の検査を通る場合でも確かめる。要件1の受入基準9のうち、ほかの行の数え方が同じであることは、`test-report.sh` の `ci_fix` と `size_check_stops` の期待の値が、直す前と同じであることで確かめる
  - _要件: 1.3, 1.8, 1.9_
  - _対象の部品: Issue ごとの作業の集計_

- [x] 2. CI の道具の版の仕組みから Codex CLI を外す
- [x] 2.1 CI の道具の版の一覧と、版の書き場所の検査から Codex CLI を外す

  Claude は、design.md の「CI の道具の版の一覧と版を上げる仕組み」の節のとおり、`ci-tool-versions.json` から `tools.codex` と、`tools.node.ci` の `codex-review.yml` の行を消し、`reason` の文から Codex CLI を外す。Claude は、`check-ci-tool-release-age.sh` と `check-ci-tool-placement.sh` の説明と出力の文の「4つの道具」を「3つの道具」にし、`claude-auto-fix-target.yaml` の道具の名前の `case` から `codex` を外す。Claude は、`ci-tool-version-update.yaml` と `dependency-review.yaml` と `guardrails.yaml` のコメントから Codex CLI を外す。Claude は、`test-lib-ci-tool-versions.sh` と `test-check-ci-tool-release-age.sh` と `test-check-ci-tool-placement.sh` を同じ節のとおりに直す。Claude は、design.md の「失敗したときの扱い」の、消した設定の名前の残りを同じ PR で消す決まりのとおり、`test-check-ci-tool-release-age.sh` の92行の `export CTR_NPM_REGISTRY=…` を消す。`CTR_NPM_REGISTRY` は、公開された版を調べる処理と版を上げる処理から Codex CLI を外すタスク 2.2 と 2.3 で、それを読む処理が無くなる設定だからである。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-lib-ci-tool-versions.sh` の場合 `scan_npx` と `dev_from_repo`、`test-check-ci-tool-release-age.sh` と `test-check-ci-tool-placement.sh` の「3つの道具」に替えた場合が通る。`claude-auto-fix-target.yaml` の道具の名前の `case` を読む `test-claude-auto-fix-workflows.sh` の場合 `target_cooldown_signature` と `target_cooldown_signature_fail` が、alpine:3 のコンテナで通る。このタスクで変えたファイルに `git grep -n -i -E 'codex|CTR_NPM_REGISTRY'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件2の受入基準1(版を上げる仕組みが3つの道具だけを扱う)のうち版の一覧の部分は、`test-lib-ci-tool-versions.sh` の場合 `dev_from_repo` が、実物の版の一覧で node と terraform の開発環境の版を読み、trivy に開発環境の版が無いと答えることで確かめる。要件2の受入基準5(3つの道具が同じに動く)は、`test-lib-ci-tool-versions.sh` の場合 `scan_npx` が一般の部品の名前 `@example/tool` で npx の行を読むことと、`test-check-ci-tool-release-age.sh` と `test-check-ci-tool-placement.sh` が「3つの道具」の文で替える前と同じ判定を返すことで確かめる。実物のリポジトリでの版の書き場所の検査は、部品の版の一覧の対象を直すタスク 2.5 のあとの、機能全体を確かめるタスク 5.1 で流す
  - _要件: 2.1, 2.5_

- [x] 2.2 公開された版を調べる処理から Codex CLI を外す

  Claude は、design.md の「CI の道具の版の一覧と版を上げる仕組み」の節のとおり、`lib-ci-tool-releases.sh` の取り先の説明と `CTR_NPM_REGISTRY` の説明を消し、道具の並びと、公開日時と版の一覧と注記の URL の `codex` の枝を消す。Claude は、`test-lib-ci-tool-releases.sh` から Codex CLI だけを確かめる場合 `list_codex_cpu` を消し、ほかの道具と一緒に確かめる場合から Codex CLI の部分を消し、場合 `fetch_fail` の見本を Terraform の取り先が JSON でない応答を返す見本に替える。Claude は、`test-lib-ci-tool-releases.sh` の92行の `export CTR_NPM_REGISTRY=…` を消す。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-lib-ci-tool-releases.sh` の全部の場合が通る。`lib-ci-tool-releases.sh` と `test-lib-ci-tool-releases.sh` に `git grep -n -i -E 'codex|CTR_NPM_REGISTRY'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件2の受入基準1のうち新しい版を調べる部分と、要件2の受入基準5は、`test-lib-ci-tool-releases.sh` の場合 `list_no_prerelease`、`list_ts_format`、`list_other_major`、`notes_url`、`field_missing` が、残る3つの道具の版の一覧と公開日時と注記の URL を、直す前と同じ値で返すことで確かめる。応答が JSON として読めないときに理由を出して1で終わることは、場合 `fetch_fail` で確かめる。Claude は、この場合の見本を Codex CLI から Terraform に替え、同じ動きを確かめ続ける。そのため、Claude は、完了条件の4つ目のとおり、`_ctr_get` の JSON として読めないときの処理を写しで壊して、この場合が失敗することを確かめる。Claude は `codex` を渡す場合を足さない
  - _要件: 2.1, 2.5_

- [x] 2.3 版を上げる処理から Codex CLI を外す

  Claude は、design.md の「CI の道具の版の一覧と版を上げる仕組み」の節のとおり、`ci-tool-version-update.sh` から、npm のレジストリの応答の写しのフォルダ `CACHE` と `curl` を包む関数を消し、`run` の中の失敗の出力の置き場所を、`run` の始めに `mktemp` で作るファイルに替える。Claude は、道具の並びと `case` と `for` から `codex` を外し、`codex` の取り先の枝を消す。Claude は、`test-ci-tool-version-update.sh` の見本のリポジトリと `quiet` と、場合 `codex_once` を、同じ節のとおりに直す。Claude は、design.md の「失敗したときの扱い」の決まりのとおり、`test-ci-tool-version-update.sh` の133行の `export CTR_NPM_REGISTRY=…` を消す。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-ci-tool-version-update.sh` の全部の場合が通る。`ci-tool-version-update.sh` と `test-ci-tool-version-update.sh` に `git grep -n -i -E 'codex|CACHE|CTR_NPM_REGISTRY'` を流すと、何も出ない。`run` の始めに作った失敗の出力のファイルが、スクリプトの終わりに `trap` で `ERRF` と一緒に消えることを、テストの作業フォルダに残ったファイルで確かめてある
  - 受入基準とテストの対応: 要件2の受入基準1(版を上げる PR を3つの道具だけについて作る)は、`test-ci-tool-version-update.sh` の、`run` が node、trivy、terraform の3つの道具を順に扱う場合で確かめる。要件2の受入基準5は、Node.js の2つ目のファイルを `guardrails.yaml` に替えた見本で、本文の表と書き換えの期待が直す前と同じ形で通ることで確かめる
  - _要件: 2.1, 2.5_

- [x] 2.4 署名で版を確かめる仕組みと、CI の道具を早く上げるスキルから Codex CLI を外す (並行可)

  Claude は、design.md の「配布元の署名で版を確かめる仕組みと ci-tool-fast-update」の節のとおり、`verify-ci-tool.sh` から Codex CLI を確かめる処理と、その処理だけが使う関数と設定を消し、`trusted-signers.json` から `codex` の項目を消す。Claude は、`test-verify-ci-tool.sh` から Codex CLI の場合と、その場合だけが使う見本の作り方を消し、`ci-tool-fast-update` のスキルの道具の一覧と引数から Codex CLI を外す。
  - 完了の確かめ方: Git Bash で流した `test-verify-ci-tool.sh` の全部の場合が通る。`.claude/scripts/ci-tool-signature/` と `.claude/skills/ci-tool-fast-update/` に `git grep -n -i -E 'codex|NPM_REGISTRY|integrity_of'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件2の受入基準2(署名の確認が Codex CLI を確かめない)は、`test-verify-ci-tool.sh` の場合 `args` が、知らない道具 `python` を使い方の誤りで終わらせ、使い方の文を `<node|trivy|terraform>` にすることで確かめる。要件2の受入基準3(`ci-tool-fast-update` のスキルが Codex CLI を扱わない)は、スキルの本文を design.md のこの部品の節と照合して確かめる。要件2の受入基準5は、`test-verify-ci-tool.sh` の Node.js と Trivy と Terraform の場合が、直す前と同じに通ることで確かめる
  - _要件: 2.2, 2.3, 2.5_
  - _対象の部品: 配布元の署名で版を確かめる仕組みと ci-tool-fast-update_

- [x] 2.5 部品の版の一覧と脆弱性の見張りから Codex CLI を外す (並行可)

  Claude は、design.md の「部品の版の一覧と脆弱性の見張り」の節のとおり、`inventory-targets.json` から Codex CLI の対象と、Node.js の対象の `codex-review.yml` を消し、`collect-inventory.sh` の説明の例を一般の名前に替える。Claude は、`inventory.pl` と `vuln-watch.pl` から `codex-version` と `npm:@openai/codex` の扱いを消し、`test-collect-inventory.sh` と `test-inventory.sh` と `test-vuln-watch.sh` と見本のファイルを、同じ節のとおりに直す。
  - 完了の確かめ方: alpine:3 のコンテナで流した `test-collect-inventory.sh` の全体が通る。Git Bash で流した `test-inventory.sh` と `test-vuln-watch.sh` の全部の場合が通る。`.github/audit/inventory-targets.json` と `.github/scripts/collect-inventory.sh` と `test-collect-inventory.sh` と `.claude/scripts/vuln-watch/` に `git grep -n -i -E 'codex|openai'` を流すと、何も出ない
  - 受入基準とテストの対応: 要件2の受入基準4(脆弱性の見張りと部品の版の一覧が Codex CLI を扱わない)は、`test-collect-inventory.sh` の、実物の対象の一覧の数が13で名前の一覧に Codex CLI が無いことを確かめる場合と、`test-inventory.sh` と `test-vuln-watch.sh` の、部品の一覧に `npm:@openai/codex` が無い期待で確かめる。要件2の受入基準5は、`test-collect-inventory.sh` の npm の型の見本と、`test-vuln-watch.sh` の、材料の一覧に `npm:pnpm` を残す場合が、直す前と同じ期待で通ることで確かめる。npm の型の見本は、スコープの `/` を `%2f` にすること、最新の版を読むこと、取れないときの扱い、既定の接続先の4つを確かめる場合である。Claude は、npm の型の見本を、正規表現をテストの中に直に書く形に替え、同じ動きを確かめ続ける。そのため、Claude は、完了条件の4つ目のとおり、`collect-inventory.sh` の npm の型の版の読み取りを写しで壊して、この見本の場合が失敗することを確かめる
  - _要件: 2.4, 2.5_
  - _対象の部品: 部品の版の一覧と脆弱性の見張り_

- [x] 3. 出荷の手順に、PR を作る前の /code-review の段を足す (並行可)

  Claude は、design.md の「ship-it の SKILL.md」の節のとおり、`ship-it` の SKILL.md の手順1の最後に「出荷の前の審査」の段を足し、手順5の「PR本文に必ず含めるもの」に `## /code-review の結果` の節を足す。Claude は、同じ節の「そのほかの直す箇所」に挙げた description と Job の流れと、Codex の審査と `/review-loop` を指す文と、報告の形を直す。Claude は、手順の番号を変えない。
  - 完了の確かめ方: SKILL.md の手順の見出しの番号が、直す前と同じ1から8である。SKILL.md に `git grep -n -i -E 'codex|review-loop'` を流すと、何も出ない。Git Bash で流した `.claude/hooks/tests/test-check-ship-watch-before-stop.sh` が通る。足した段の文を design.md のこの部品の節と照合し、足した段の文に次の10の事柄がすべて書いてあることを確かめてある
    - `gh pr list` の読み方
    - 3回続けて失敗したときに止まること
    - `git fetch origin main`
    - `code-review` の引数 `low origin/main...HEAD plus uncommitted changes`
    - 付けない引数
    - 裏で動いたときに待つこと
    - 指摘を直すかどうかの決め方
    - scratchpad の `code-review-result.md`
    - 節の形
    - 動かなかったときに止まること
  - 受入基準とテストの対応: 要件6の受入基準1から受入基準6と、要件1の受入基準3のうち SKILL.md から `/review-loop` を指す文を消すことは、SKILL.md の文を design.md のこの部品の節と照合して確かめる。要件6の受入基準1から受入基準5の実際の動きは、この変更の PR を出荷するタスク 6.1 で確かめる
  - _要件: 1.3, 6.1, 6.2, 6.3, 6.4, 6.5, 6.6_
  - _対象の部品: ship-it の SKILL.md_

- [x] 4. 文書と手順の記述から、Codex の審査を指す記述を消す
- [x] 4.1 CLAUDE.md と README と doc/ の記述を直す

  Claude は、design.md の「文書と手順の記述」の節のとおり、`CLAUDE.md` の3か所と、`README.md` の13か所と、`doc/` の3つの文書の記述を、消すか、残る仕組みの文に書き直す。Claude は、README のワークフローの一覧の表と流れの図から Codex の審査を消し、図の系統の数を3にする。Claude は、spec-review の審査役を「別のAI」と書いた README の記述を変えない。この記述は、直す前の README の367-369行の、`/kiro-spec-requirements` と `/kiro-spec-design` と `/kiro-spec-tasks` の3つの行の「別のAIがレビューする」と、446行の `/spec-review` の行である。
  - 完了の確かめ方: `CLAUDE.md` と `README.md` と `doc/` に `git grep -n -i -E 'codex|review-loop|OPENAI_API_KEY'` を流すと、何も出ない。README を Markdown として表示すると、流れの図が描け、図に `codex-review` と4つ目の系統が無い。`CLAUDE.md` の6行目が、出荷の前に `/ship-it` が動かす `/code-review` による差分の審査を書いた文になっている
  - 受入基準とテストの対応: 要件3の受入基準1(リポジトリのファイルから Codex の審査と Codex CLI を指す記述を消す)のうち3つの場所の部分は、上の `git grep` で確かめる。要件3の受入基準2(消すと意味が通らない文を書き直す)は、直した文を design.md のこの部品の節と照合して確かめる。要件3の受入基準4(README の表と図から Codex の審査を消す)は、README の表示で確かめる
  - _要件: 3.1, 3.2, 3.4_

- [x] 4.2 スキルと補助役の定義の記述を直す (並行可)

  Claude は、design.md の「文書と手順の記述」の節のとおり、`.claude/agents/spec-reviewer.md` と `.claude/skills/spec-review/rules/requirements.md` と `.claude/skills/kiro-spec-init/SKILL.md` と `.claude/skills/file-issue/SKILL.md` と `.claude/skills/retrospective/SKILL.md` と `.claude/loop.md` の、Codex の審査を指す記述を、消すか、残る仕組みの文に書き直す。
  - 完了の確かめ方: 6つのファイルに `git grep -n -i -E 'codex|review-loop|自動レビュー'` を流すと、何も出ない。直した文が、spec-reviewer だけを判定の基準を読む審査として書いている
  - 受入基準とテストの対応: 要件3の受入基準1のうち `.claude/` のスキルと補助役の定義と手順の部分は、上の `git grep` で確かめる。要件3の受入基準2は、直した文を design.md のこの部品の節と照合して確かめる
  - _要件: 3.1, 3.2_
  - _対象の部品: 文書と手順の記述_

- [x] 4.3 書き方の決まりの例の題材を、今ある仕組みに替える (並行可)

  Claude は、design.md の「書き方の決まりの例」の節のとおり、`owner-writing-examples.md` の8つの組と、`owner-writing.md` の2か所の引用の題材を、主に `/ship-it` の出荷の前の `/code-review` に替える。Claude は、題材を替えた組の中に「#1080 で題材を今ある仕組みに替えた」の1行を書き、例のファイルの冒頭の決まりの段落に、題材にした仕組みが無くなった組の扱いを書いた1行を足す。
  - 完了の確かめ方: 2つのファイルに `git grep -n -i -E 'codex|review-loop|自動レビュー|クロスレビュー'` を流すと、何も出ない。題材を替えた組ごとに、替える前と替えたあとの差分を並べ、組の「当たる決まり」と、外れた書き方と直し方が替える前と同じであることを確かめてある。`owner-writing.md` の引用が、例のファイルの同じ組と同じ文である。Git Bash で流した `.claude/hooks/tests/test-inject-writing-rules.sh` が通る
  - 受入基準とテストの対応: 要件3の受入基準3(書き方の決まりの例の題材を替え、示す決まりを変えない)は、組ごとの差分の照合で確かめる。要件3の受入基準1のうち `.kiro/settings/` の部分は、上の `git grep` で確かめる
  - _要件: 3.1, 3.3_
  - _対象の部品: 書き方の決まりの例_

- [x] 5. 機能全体を確かめる
- [x] 5.1 残るテストと静的解析が、変更の前と同じに通ることを確かめる

  Claude は、`.github/scripts/tests/` と `.claude/scripts/` と `.claude/hooks/tests/` のシェルのテストをすべて、alpine:3 のコンテナで流し、CI の環境変数を入れた形でも流す。Claude は、`git ls-files -z '*.sh'` のすべての `.sh` を `koalaman/shellcheck:v0.11.0` に渡し、変えたワークフローを `guardrails.yaml` と同じ版の actionlint のイメージで検査する。Claude は、実物のリポジトリで `check-ci-tool-placement.sh` を流す。
  - 完了の確かめ方: すべてのシェルのテストが通る。shellcheck と actionlint の指摘が0件である。実物のリポジトリで流した `check-ci-tool-placement.sh` が指摘を出さずに0で終わる。`/verify-all` の手順が通る
  - 受入基準とテストの対応: 要件1の受入基準9(残る検査とテストが同じに動き通る)と要件2の受入基準5(3つの道具が同じに動く)は、すべてのシェルのテストと shellcheck と actionlint の結果と、実物のリポジトリでの版の書き場所の検査の結果で確かめる。消したテストのファイルが流れないことは、テストの一覧に消したファイルが無いことで確かめる
  - _要件: 1.9, 2.5_

- [x] 5.2 消した名前の残りが無いことを確かめる

  Claude は、design.md の「テストの方針」の「消した名前の残りを探す確認」の3つの探し方を、`.kiro/specs/` の外で流す。
  - 完了の確かめ方: 次の5つを満たす
    - `git grep -n -i -E 'codex|review-loop|OPENAI_API_KEY' -- ':!.kiro/specs'` と `git ls-files -- ':!.kiro/specs' | grep -i -E 'codex|review-loop'` が何も出さない
    - `git ls-files` にも `.kiro/specs` を外す指定を付けるのは、この spec のフォルダの名前が「codex」を含み、要件3の受入基準5が `.kiro/specs/` の外を探すと決めているためである
    - 追加の言葉の探し方が出した行が、すべて design.md の残す一覧にある
    - Claude は、README の残す行を、行の番号ではなく中身で見分ける。タスク 4.1 で README の前のほうの行を消すと、行の番号がずれるためである。README の残す行は、`/kiro-spec-requirements` と `/kiro-spec-design` と `/kiro-spec-tasks` の3つの行の「別のAIがレビューする」と、`/spec-review` の行である。README のほかに残す行は、`test-render.sh` の162行と、`test-lib-claude-auto-fix.sh` の53行と307行の「6種類」である
    - 消した関数と消した設定の項目の名前(`integrity_of`、`check_codex`、`CTR_NPM_REGISTRY`、`NPM_REGISTRY`、`codex_rounds`、`decided_method_stops`、`CODEX_HEADING`、`NOT_FOLLOWED`、`CODEX_CHECK`、`known-bug`、`codex-overruled`)で、語の全体が一致するものだけを探す `git grep -n -w` を `.kiro/specs/` の外で流すと、何も出ない。語の全体が一致するものだけを探すのは、残る設定 `NPM_REGISTRY_BASE` を `NPM_REGISTRY` の残りとして拾わないためである
  - 受入基準とテストの対応: 要件3の受入基準1と受入基準5(`.kiro/specs/` の外を「codex」「review-loop」「OPENAI_API_KEY」で探しても何も見つからない)は、上の3つの探し方で確かめる
  - _要件: 3.1, 3.5_

- [ ] 6. この変更を出荷し、マージのあとの作業を行う
- [ ] 6.1 この変更の PR を出荷し、出荷の前の審査の段が動くことを確かめる

  Claude は、`/ship-it` でこの変更の PR を作る。Claude は、design.md の「この変更の出荷とマージのあとの作業」の節のとおり、PR の本文に `## マージのあとに行う作業` の節と `Test-Change-Justification:` の行を書き、PR を作った直後に Issue #161 と Issue #341 にコメントを書く。Claude は、所有者の承認を待つ間と、承認のあとに PR が ruleset の `codex-review` だけを待つ間を、同じ節のとおりに扱う。
  - 完了の確かめ方: `/ship-it` の手順1で、`gh pr list` が `0` を返し、`code-review` が引数 `low origin/main...HEAD plus uncommitted changes` で呼ばれ、結果が返っている。PR の本文に `## /code-review の結果` と `## マージのあとに行う作業` の節があり、`Closes #161` と `Closes #341` が無い。Issue #161 と Issue #341 に、PR の番号を書いたコメントがある。PR の検査の一覧に `codex-review` が出ない。`codex-review` のほかの必須の検査がすべて通ったあとに、Claude が ruleset `main` の必須の検査から `codex-review` を外す手順を所有者に示し、所有者が外したあとに PR がマージされている
  - 受入基準とテストの対応: 要件6の受入基準1から受入基準5は、この PR の `/ship-it` の手順1の動きと、PR の本文の節で確かめる。要件1の受入基準1のうち PR の検査の一覧に `codex-review` が出ないことは、この PR の検査の一覧で確かめる。要件4の受入基準1(ほかの必須の検査がすべて通ってから ruleset の手順を示す)は、手順を示した時点の `reviewDecision` と `gh pr checks --required` と `mergeStateStatus` で確かめる。要件5の受入基準1のうちマージの前のコメントと、要件5の受入基準3のうち PR の本文の一覧は、Issue のコメントと PR の本文で確かめる
  - _要件: 1.1, 4.1, 5.1, 5.3, 6.1, 6.2, 6.3, 6.4, 6.5_

- [ ] 6.2 マージのあとに、変数と秘密の手順を示し、Codex の審査に関わる Issue を閉じるか書き換える

  Claude は、design.md の「この変更の出荷とマージのあとの作業」の節のとおり、マージを見届けたあとに、変数 `CODEX_REVIEW_ENABLED` と秘密 `OPENAI_API_KEY` を消す手順と、OpenAI の API キーを無効にする手順を所有者に示す。Claude は、Issue #161 と Issue #341 を閉じ、Issue #696 の本文の Codex CLI について確かめる記述を書き換える。Claude は、1つの作業を終えるごとに、終えた作業と日時を Issue #1080 のコメントに書く。
  - 完了の確かめ方: Issue #161 と Issue #341 が「not planned」で閉じている。Issue #696 の本文で、Codex CLI について確かめる記述が、PR の番号を添えた「確かめない」の文に替わり、Node.js と Trivy と Terraform の記録が変わっていない。Issue #1080 に、PR の本文の一覧の4つの作業ごとに、終えた作業と日時を書いたコメントがある。`gh label list` に `codex-overruled` が無い
  - 受入基準とテストの対応: 要件4の受入基準2(マージのあとに変数と秘密と API キーの手順を示す)と要件5の受入基準1のうち Issue を閉じることと、要件5の受入基準2(Issue #696 の本文を書き換える)と、要件5の受入基準3のうち Issue #1080 のコメントは、`gh issue view` で読んだ Issue の状態と本文とコメントで確かめる。要件1の受入基準6のうち GitHub からラベルが消えることは、`gh label list` で確かめる
  - _要件: 1.6, 4.2, 5.1, 5.2, 5.3_

## 実装のメモ

- 手元の PC には `jq` が無いので、Claude は、`.github/scripts/tests/` のテストを、design.md のテストの方針のとおり alpine:3 のコンテナで流す。`.kiro/settings/rules/spec-writing.md` は、Git Bash のほかの環境で流すテストを、大きなまとまりの最後のタスクで1回だけ流すと決めている。この spec では、`jq` を使うテストを Git Bash で流せないので、Claude は、それらのテストをタスクごとにコンテナで流す。
- Claude は、コンテナに、`.github/CLAUDE.md` の「シェルのスクリプトのテスト」の形が足す `bash`、`jq`、`coreutils` と、テストが使う `perl`、`curl`、`git`、`yq` を `apk add` で足す。`coreutils` は、`timeout` と `date` を CI と同じ GNU の版にするために足す。`yq` は、`test-claude-auto-fix-workflows.sh` と `test-claude-auto-fix-verify.sh` が、無ければ失敗で終わるために足す。
- `.claude/scripts/` の下のテストは、perl で JSON を読むので、Git Bash で流せる
- 機能全体を確かめるタスク 5.1 で、`.github/scripts/tests/` のテストを全部コンテナで流すときは、Claude は、コンテナに `zip` と `openssl` も足す。`test-install-verified-terraform.sh` は `zip` を、`test-check-dependency-cooldown.sh` と `test-cooldown-check-signer.sh` は `openssl` を使う。Claude は、`.claude/scripts/ci-tool-signature/test-verify-ci-tool.sh` をコンテナで流すときは、コンテナに `perl` を足す
- この spec のタスクが流すテストのうち、場合の名前を `KP_TEST_CASE` に入れて選んで流せないテストは、`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh`、`test-sync-labels.sh`、`test-report.sh`、`test-github.sh`、`test-usage.sh`、`test-extract.sh`、`test-check-ship-watch-before-stop.sh`、`test-inject-writing-rules.sh` の10個である。Claude は、この10個のファイルを全体で流す
- Claude は、この spec で frontend と backend と terraform のコードを変えない。そのため、共通の完了条件の2つ目にある verify のスキルは、どのタスクにも当てはまらない。代わりに、Claude は、shellcheck と actionlint を、機能全体を確かめるタスク 5.1 で1回だけ流す
- Claude は、この spec で新しいテストの場合を足さない。Claude は、共通の完了条件の4つ目の、テストの対象のコードを一時的に壊してテストが失敗することを確かめる決まりを、Codex の部分を別の道具か別の検査に替えて同じ動きを確かめ続ける場合(タスク 1.3 の停止中の見本、タスク 2.2 の `fetch_fail`、タスク 2.5 の npm の型の見本)に当てはめる
- 共通の完了条件の1つ目(確かめるテストの無い受入基準を残さない)には、2つの例外がある。1つ目の例外は、手順と文書の文を直すタスク 3 と 4.1 から 4.3 である。これらのタスクでは、Claude は、受入基準を、直した文を design.md と照合して確かめる。2つ目の例外は、出荷とマージのあとの作業のタスク 6.1 と 6.2 である。これらのタスクでは、Claude は、受入基準を、PR と Issue の実際の状態で確かめる
- タスク 1.1 で `codex-review.yml` を消してから、タスク 2.1 と 2.5 で版の一覧と部品の版の一覧の対象から `codex-review.yml` を消すまでの間は、実物のリポジトリで流す `check-ci-tool-placement.sh` が、消したファイルを指す組を報告する。Claude は、この間に実物のリポジトリで流した `check-ci-tool-placement.sh` の結果を合否に使わず、実物のリポジトリでの `check-ci-tool-placement.sh` を、機能全体を確かめるタスク 5.1 で流す
- Claude は `.github/` に書き込めない(`.claude/settings.json` が拒む)ので、`.github/` の下を直すときは、直したファイルを `.claude/.state/replace-codex-review-with-code-review/place/dot-github/` に置き、所有者に `robocopy` で `.github/` に写してもらってからコミットする。テストは、置き場を `.github/` に重ねた写しを作って alpine:3 のコンテナで流す補助のスクリプト `.claude/.state/replace-codex-review-with-code-review/run-tests.sh` で流す。写しの場所が1つなので、このスクリプトを2つ同時に流さない
- alpine:3 のコンテナでは、`test-check-encoding.sh` と `test-pre-push-ci-checks.sh` と、gpg を使う `test-verify-ci-tool.sh` と `test-install-verified-node.sh` と `test-install-verified-terraform.sh` の5つが、道具が無いために main でも同じ件数で失敗する。前の2つは手元の Git Bash で、後の3つは gnupg を入れた alpine:3 のコンテナで流すと通る

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
