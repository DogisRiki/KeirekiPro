# 調べた記録

## 今あるものについて確かめた文

- requirements.md はじめに・要件4「Codex の審査は変数で止めていて、秘密の API キーを使う」: .github/workflows/codex-review.yml 39-42行(`vars.CODEX_REVIEW_ENABLED == 'true'` のときだけ動く)、119行と319行(`secrets.OPENAI_API_KEY`)
- requirements.md 要件4「`OPENAI_API_KEY` と `CODEX_REVIEW_ENABLED` を使うのは Codex の審査だけ」: `git grep` で `.kiro/specs/` の外を探し、ワークフローでは .github/workflows/codex-review.yml だけが読む(ほかは .github/audit/required-checks.json 15行、.github/scripts/install-verified-codex.sh 8行のコメント、doc/開発フロー/基盤構築手順.md 75行、doc/開発フロー/監査手順.md 24行の記述)
- requirements.md 要件1.1・要件4「ruleset `main` が `codex-review` を必須の検査に挙げている」: `gh api repos/{owner}/{repo}/rulesets/2986186` の required_status_checks に `codex-review` がある(2026-12-05 に確かめた)
- requirements.md 要件1.5「期待一覧に `codex-review` がある」: .github/audit/required-checks.json 10-17行(state は paused)
- requirements.md 要件4.1「週に1回の監査が期待一覧と ruleset を比べる」: .github/scripts/check-audit-skipped-required.sh 3-9行、.github/workflows/audit-weekly.yaml 241行
- requirements.md 要件1.6「ラベルの一覧に無いラベルは消され、付いていた PR からも外れる」: .github/workflows/sync-labels.yaml 5-8行
- requirements.md 要件1.6「`codex-overruled` の定義」: .github/labels.json 117-122行
- requirements.md 要件1.6「`codex-overruled` が PR #160 に付いている」: `gh pr view 160 --json labels`(2026-12-05 に確かめた。PR #160 はマージ済み)
- requirements.md 要件1.6「このラベルを付けるのは `/review-loop` だけで、読む仕組みは無い」: `git grep codex-overruled` で `.kiro/specs/` の外を探し、.claude/skills/review-loop/SKILL.md 32-33行と85行、.github/labels.json 118行、.github/scripts/tests/test-sync-labels.sh 811行(期待するラベルの一覧)だけが出る
- requirements.md 要件1.4「決めた方式の節を抜き出す処理は Codex の審査のワークフローだけが使う」: `git grep extract-decided-method` で `.kiro/specs/` の外を探し、.github/workflows/codex-review.yml 99行と192行だけが出る
- requirements.md 要件1.7「カナリアの PR のロジックの誤りの種類は Codex の審査が見つけるはずのもの」: .github/scripts/create-canary-prs.sh 5-9行、90-102行
- requirements.md 要件1.7「判定する仕組みはこの種類を Codex の審査に対応させ、停止中として扱う」: .github/scripts/check-canary-results.sh 23行と93行(known-bug は codex-review に対応)、160行と206-209行(期待一覧で paused の検査は停止中として表に出す)
- requirements.md 要件1.8「集計の2つの行は Codex の審査のコメントを数える」: .claude/scripts/usage/report.pl 60-61行、1330-1331行、1640行、1646行、.claude/scripts/usage/github.pl 857行と860行
- requirements.md 要件2.1「版を上げる仕組みは Node.js・Trivy・Codex CLI・Terraform の4つを扱う」: .github/ci-tool-versions.json 4行、23行、33-40行、41行
- requirements.md 要件2.4「脆弱性の見張りと部品の版の一覧が Codex CLI を対象にしている」: .github/audit/inventory-targets.json 48行、.claude/scripts/vuln-watch/vuln-watch.pl 46行
- requirements.md 要件3.2「CLAUDE.md が Codex の審査を書いている」: CLAUDE.md 6行、43行、106行
- requirements.md 要件5.1「#161 と #341 は Codex の審査の不具合で、開いている」: `gh issue view 161` と `gh issue view 341`(2026-12-05 に確かめた。どちらも OPEN で kind/bug のラベルが付いている)
- requirements.md 要件5.2「#696 の本文に Codex CLI について確かめる記述がある」: `gh issue view 696`(2026-12-05 に確かめた。Codex CLI の未チェックの項目が1つと、ほかの項目の中の Codex CLI についての文が2つある)
- requirements.md 要件6「`/ship-it` は PR を作る前に差分を見る段階を持たない」: .claude/skills/ship-it/SKILL.md 14-58行(verify、ブランチの確認、commit、push、PR の作成の順)
- requirements.md 要件6.1「`/code-review` は重さを省くと最後に打った重さで動く。low は確かな指摘を少しだけ出す」: Claude Code 2.1.332 に組み込まれた `/code-review` のスキルの説明
- requirements.md 要件6.6「CI の中で動く Claude の自動の直し」: .github/workflows/claude-auto-fix.yaml と .github/workflows/claude-auto-fix-target.yaml
- requirements.md 要件5.3「`/ship-it` の見届けはマージを確かめると終わる」: .claude/skills/ship-it/SKILL.md 161行(`state` が `MERGED` なら見届けを終える)
- requirements.md 要件6.6「所有者が画面で確かめた結果を受けて直したときは、`/ship-it` で出荷し直す」: .claude/skills/ship-it/SKILL.md 313-314行
- requirements.md 要件3.1・3.5「git が管理するファイルの名前に codex と review-loop を含むのは、消す仕組みのファイルだけ」: `git ls-files` を `.kiro/specs/` の外で探すと、.claude/skills/review-loop/SKILL.md、.github/actions/verified-codex/action.yml、.github/scripts/install-verified-codex.sh、.github/scripts/tests/test-install-verified-codex.sh、.github/workflows/codex-review.yml だけが出る(2026-12-05 に確かめた)。依存のロックファイルの中身には3つの言葉が出ない
- requirements.md 要件5.1「PR の本文の `Closes` で閉じる Issue には、Issue ごとの AI の作業の集計が出る」: .claude/skills/ship-it/SKILL.md 161行、.claude/skills/usage-report/SKILL.md 24行、.claude/hooks/check-ship-watch-before-stop.sh 97-110行、.claude/scripts/usage/usage.sh 325-329行、.claude/scripts/usage/report.pl 484-487行(審査役がサイクル1 往復2で確かめた)
- design.md 出荷の前の審査「`/code-review` は対象を `<リモート>/<既定のブランチ>...HEAD plus uncommitted changes` の形で受け、最後の3語を外すとまだ commit していない変更を審査しない」: Claude Code 2.1.332 の実行ファイル(WinGet の Anthropic.ClaudeCode の claude.exe)の中の、`/code-review` を呼ぶときの指示の文字列(2026-12-05 に確かめた)
- design.md 出荷の前の審査「`/ship-it` の手順1は verify と3つの push の前のスクリプトを流し、手順2がブランチの確認、手順5が PR の作成」: .claude/skills/ship-it/SKILL.md 16-35行、36行、58-103行
- design.md 出荷の前の審査「手順8の6は、所有者が問題を見つけて直したら手順1から出荷し直す」: .claude/skills/ship-it/SKILL.md 313-314行
- design.md ship-it の直す箇所「69行目が codex-review を、188行目と189行目が `/review-loop` を、320-322行目が Refs を消さない理由として codex-review を書いている」: .claude/skills/ship-it/SKILL.md 68-70行、188-189行、320-322行
- design.md ship-it の直す箇所「Refs の行で PR と Issue を結ぶのは集計と close-linked-issues」: .claude/scripts/usage/report.pl 209-226行と472-487行、.claude/scripts/usage/usage.sh 40-42行と425行、.github/scripts/close-linked-issues.sh 8行、18行、75行
- design.md 出荷の作業「wait-checks.sh は `gh pr checks --required` が返す検査だけを見る」: .claude/scripts/ship/wait-checks.sh 66行
- design.md 出荷の作業「`gh pr checks` は報告された検査だけをまとめ、報告の無い必須の検査を出さない」: https://github.com/cli/cli/blob/trunk/pkg/cmd/pr/checks/checks.go と aggregate.go(Context7 で確かめた)
- design.md 出荷の作業「承認待ちのゲートの検査は escape-hatch、size-check、dependency-gate、pre-merge-check、dependency-cooldown」: .github/audit/required-checks.json の `approval_gated: true` の行、.claude/skills/ship-it/SKILL.md 166-168行
- design.md 消すファイル「Codex の審査だけが使う処理のファイル」: `git grep` で `extract-decided-method` `install-verified-codex` `verified-codex` を `.kiro/specs/` の外で探し、.github/workflows/codex-review.yml 99行・107行・111行・192行、.github/workflows/guardrails.yaml 130-133行、.github/scripts/tests/test-claude-auto-fix-workflows.sh 367-369行のほかに使う所が無い
- design.md 期待一覧「codex-review の行は10-17行で、state は paused、issue は166」: .github/audit/required-checks.json 10-17行
- design.md 期待一覧「週次の監査のスクリプトの説明が codex-review を例に挙げる」: .github/scripts/check-audit-skipped-required.sh 34行
- design.md 期待一覧「期待一覧を読むテストが codex-review を見本の値に使う」: .github/scripts/tests/test-check-audit-skipped-required.sh 247行・258行・272行・277行・281行・341行・369行・376行・381行、test-check-audit-dependabot-stuck.sh 212行、test-claude-auto-fix-sweep.sh 54行と316行、test-lib-claude-auto-fix.sh 360行
- design.md 期待一覧「期待一覧を変える PR では3本のテストを PR の前に流す」: .github/CLAUDE.md 82-85行
- design.md ラベル「codex-overruled の定義と、テストの期待するラベルの一覧」: .github/labels.json 117-122行、.github/scripts/tests/test-sync-labels.sh 811行
- design.md カナリア「作る仕組みは6種で、known-bug が1番目。4〜6と1〜3の役割の違いを番号で書いている」: .github/scripts/create-canary-prs.sh 1-30行、90-127行
- design.md カナリア「判定する仕組みは known-bug を codex-review に対応させる」: .github/scripts/check-canary-results.sh 4行、17行、22-28行、33行、89-99行
- design.md カナリア「6件と6種の数を書いた所」: .github/scripts/check-canary-results.sh 5行・17行・22行・32行・89行・266行・289行、.github/scripts/create-canary-prs.sh 5行と294行、.github/workflows/canary-verify.yaml 3行・37行・92行、.github/workflows/canary.yaml 3行、README.md 146行、doc/開発フロー/監査手順.md 83行
- design.md カナリア「判定のテストは known-bug を多くの場合の見本に使い、実物の期待一覧の paused を確かめる場合がある」: .github/scripts/tests/test-check-canary-results.sh 212-247行、302-309行、346-354行、400-404行
- design.md カナリア「ワークフローの説明が Codex のレビューを挙げる」: .github/workflows/canary.yaml 3-4行
- design.md 集計「定数と、数える関数と、表の行」: .claude/scripts/usage/report.pl 60-64行、1246行、1330-1347行、1640行、1646行
- design.md 集計「github.pl の行の名前と形の検査」: .claude/scripts/usage/github.pl 855-860行、936-941行
- design.md 集計「github.pl の `fits` はハッシュのキーの数が一致することを求める」: .claude/scripts/usage/github.pl 910-922行(917行)
- design.md 集計「集計のテストが Codex のコメントと2つの行を確かめる」: .claude/scripts/usage/tests/test-report.sh 669-706行、870行、909行、930行、.claude/scripts/usage/tests/test-github.sh 848行と910行
- design.md 集計「review-loop のスキルを出荷とレビュー対応に数える」: .claude/scripts/usage/usage-config.json 68行
- design.md 道具の版「版の一覧が codex を持つ」: .github/ci-tool-versions.json 11行(codex-review.yml の node-version)、33-40行(tools.codex)、57-59行(reason の文)
- design.md 道具の版「版の一覧と公開日時を取る処理の codex の分岐」: .github/scripts/lib-ci-tool-releases.sh 11行、35行、160行、185-189行、260-266行、329行
- design.md 道具の版「版を上げる処理は npm の registry の応答の写しを持ち、curl を包む」: .github/scripts/ci-tool-version-update.sh 58-95行(64行の説明)、502行(`e="$CACHE/run-err"`)
- design.md 道具の版「版を上げる処理の codex の分岐」: .github/scripts/ci-tool-version-update.sh 5行、101行、339行、514行、574行、582行、590行
- design.md 道具の版「公開からの時間の検査は、head の ci-tool-versions.json の tools だけを読み、変わった版を CI_TOOL_CHANGED_FILE に書く。署名を確かめるステップは、その道具ごとに install-verified-<道具>.sh を呼ぶ」: .github/scripts/check-ci-tool-release-age.sh 14-15行、134-169行、.github/workflows/dependency-review.yaml 241-258行、.github/workflows/claude-auto-fix-target.yaml 865-871行
- design.md ドキュメント「ワークフロー設計.md のカナリアの行の6件」: doc/インフラ設計/Github Actions設計/ワークフロー設計.md 176行
- design.md 道具の版「ワークフローとコメントの道具の名前」: .github/workflows/claude-auto-fix-target.yaml 867行、.github/workflows/ci-tool-version-update.yaml 2行、.github/workflows/dependency-review.yaml 226行、.github/workflows/guardrails.yaml 71行
- design.md 署名の確かめ「verify-ci-tool.sh の codex の処理」: .claude/scripts/ci-tool-signature/verify-ci-tool.sh 16-17行、27行、52行、65行、72行、80行、130-138行(integrity_of。check_codex だけが呼ぶ)、351-421行(check_codex)、428行
- design.md 署名の確かめ「信頼する署名した者のファイルの codex」: .claude/scripts/ci-tool-signature/trusted-signers.json 18-21行
- design.md 署名の確かめ「ci-tool-fast-update のスキルの道具の名前」: .claude/skills/ci-tool-fast-update/SKILL.md 3行、9行、23行、40行
- design.md 部品の版の一覧「Codex CLI の対象と、Node.js の対象のファイルの一覧」: .github/audit/inventory-targets.json 47-57行、84行
- design.md 部品の版の一覧「collect-inventory.sh の npm の型の処理と、例の部品の名前」: .github/scripts/collect-inventory.sh 349行
- design.md 部品の版の一覧「inventory.pl と vuln-watch.pl の codex」: .claude/scripts/vuln-watch/inventory.pl 209行、214行、218行、.claude/scripts/vuln-watch/vuln-watch.pl 46行と122行
- design.md 部品の版の一覧「見本とテストの codex」: .claude/scripts/vuln-watch/tests/fixtures/test-inventory/actions/setup-tool/action.yml 5行、.../workflows/review.yml 11行、.../test-vuln-watch/make-large.pl 15行と127行、.claude/scripts/vuln-watch/tests/test-inventory.sh 196行と198行、test-vuln-watch.sh 455-456行
- design.md 道具の版のテスト「npx の読み取りのテストと、開発の版を読むテストが codex を使う」: .github/scripts/tests/test-lib-ci-tool-versions.sh 193行、198行、528行
- design.md 文書「CLAUDE.md の3か所」: CLAUDE.md 6行、43行、106行
- design.md 文書「README の図と表と文」: README.md 52行、54-97行、99行、101行、107行、117行、122行、126行、133行、146行、311行、339行、393行、423行、445行
- design.md 文書「doc の3ファイル」: doc/インフラ設計/Github Actions設計/ワークフロー設計.md 17行、170行、189行、doc/開発フロー/基盤構築手順.md 75行、152行、172行、215-216行、277行、doc/開発フロー/監査手順.md 23-24行、83行
- design.md 文書「スキルと補助役の定義と手順の記述」: .claude/agents/spec-reviewer.md 14行、.claude/loop.md 14行、.claude/skills/file-issue/SKILL.md 34行と204行、.claude/skills/kiro-spec-init/SKILL.md 22行、.claude/skills/retrospective/SKILL.md 17行と27行、.claude/skills/spec-review/rules/requirements.md 25行
- design.md 書き方の例「owner-writing.md と例のファイルの Codex を題材にした組」: .kiro/settings/rules/owner-writing.md 302-323行、695行、.kiro/settings/rules/owner-writing-examples.md 19-43行、351行、364行、369行、478-486行、712行、719行、1115-1121行、1260-1264行
- design.md テストの方針「.github/ か .claude/ を変えた PR では、2つのフォルダの下のシェルのテストをすべて流す」: .github/workflows/guardrails.yaml 140-150行
- design.md テストの方針「テストはコンテナの中で流し、CI の環境変数を入れた形でも流す」: .github/CLAUDE.md 18-45行
- design.md テストの方針「KP_TEST_CASE で場合を選べるテストのファイル」: `git grep -l KP_TEST_CASE -- .github/scripts/tests .claude/scripts` が48ファイルを出す。test-collect-inventory.sh、test-check-canary-results.sh、test-check-audit-skipped-required.sh は出ない
- design.md 期待一覧「見本と見本の検査の結果に codex-review を書いた行」: .github/scripts/tests/test-check-audit-skipped-required.sh 247行・258行・272行・277行・281行・337行・341行・369行・376行・381行、test-check-audit-dependabot-stuck.sh 212行、test-claude-auto-fix-sweep.sh 54行・316行、test-lib-claude-auto-fix.sh 360行
- design.md 期待一覧「481行は実物の期待一覧と同じ並びの ruleset の見本で、480行の説明が現行22コンテキストと書く」: .github/scripts/tests/test-check-audit-skipped-required.sh 480-482行
- design.md カナリア「テストで known-bug を見本に使う箇所と PAUSED_CHECKS」: .github/scripts/tests/test-check-canary-results.sh 212行・217行・240-250行・270行・302-309行・323-324行・339行・346-353行・374行・400-404行・413行・421行・448行・477行。check-canary-results.sh 89-99行(skipped-test の期待する検査は escape-hatch)
- design.md 道具の版「見本のリポジトリに codex-review.yml と codex の項目があり、Node.js の CI の版を2つのファイルに書く」: .github/scripts/tests/test-ci-tool-version-update.sh 215-290行(236行・269行・277-280行)、545行、713-727行(quiet の codex の枝は719行)、794行、892-903行。実物の node.ci は .github/ci-tool-versions.json 8-15行で guardrails.yaml を含む
- design.md 道具の版「test-lib-ci-tool-releases.sh の Codex CLI の部分と、JSON として読めない応答を確かめるのは Codex CLI だけ」: .github/scripts/tests/test-lib-ci-tool-releases.sh 178行・183-219行・291-298行・310-327行・331-339行・344-368行・370-388行。_ctr_get の JSON として読めないときの処理は .github/scripts/lib-ci-tool-releases.sh 99-123行で道具によらない
- design.md 署名「test-verify-ci-tool.sh の Codex CLI だけが使う見本の作り方」: .claude/scripts/ci-tool-signature/test-verify-ci-tool.sh 1-11行・131-133行・147行からの attestation verify の枝・199-206行・269-300行・754-843行・864行
- design.md 部品の版の一覧「test-collect-inventory.sh が実物の対象の一覧の Codex CLI を確かめる行と、npm の型の見本」: .github/scripts/tests/test-collect-inventory.sh 247-248行、553-688行
- design.md 脆弱性の見張り「test-vuln-watch.sh の Codex CLI の部品の期待」: .claude/scripts/vuln-watch/tests/test-vuln-watch.sh 431行・453行・455-457行(npm=705)
- design.md マージのあとの作業「Issue #696 の Codex CLI の文」: `gh issue view 696` の本文の34行(未チェックの項目)、42行(チェック済みの項目の中の記録)、43行(未チェックの項目で、Node.js と Trivy と Terraform は確かめ済み、Codex CLI だけが未確認)(2026-12-05 に確かめた)
- design.md 出荷の作業「手順7の4の5、4の7、4の9の判定」: .claude/skills/ship-it/SKILL.md 160-195行
- design.md「4つの道具」を「3つの道具」にする行: .github/scripts/check-ci-tool-release-age.sh 5行・36行・161行・165行、.github/scripts/check-ci-tool-placement.sh 11行・13行・24行・80行、.github/scripts/tests/test-check-ci-tool-release-age.sh 313行・325行・326行、.github/scripts/tests/test-check-ci-tool-placement.sh 200行・211行
- design.md README 325行と file-issue 237行: README.md 325行「別のAIによるレビュー」、.claude/skills/file-issue/SKILL.md 237行「自動レビューが答えを守らせられない」
- design.md test-inventory.sh の直し: .claude/scripts/vuln-watch/tests/test-inventory.sh 195行・197-198行・203行
- design.md test-check-canary-results.sh の件数: .github/scripts/tests/test-check-canary-results.sh 226行・231行・252行・265行・332行・334-342行・346-354行
- design.md test-collect-inventory.sh の対象の数: .github/scripts/tests/test-collect-inventory.sh 233行・236行・243行・246-248行・553-556行・663-688行・881行
- design.md test-github.sh と test-report.sh の表: .claude/scripts/usage/tests/test-github.sh 848-849行・910行・916行、.claude/scripts/usage/tests/test-report.sh 870行・876行・909行・930行・936行
- design.md test-verify-ci-tool.sh の知らない道具: .claude/scripts/ci-tool-signature/test-verify-ci-tool.sh 862-864行
- design.md /code-review を Skill の道具から呼んだ確かめ: 2026-12-05 にこの作業フォルダで Skill の道具から code-review を引数 low origin/main...HEAD plus uncommitted changes で呼び、手順が読み込まれて ReportFindings で返った

## 概要

- **spec**: `replace-codex-review-with-code-review`
- **調べた範囲**: 既存の仕組みを直す変更(light)。外部のものは、Claude Code の `/code-review` の呼び方と、`gh pr checks` の集め方だけを調べた
- **主な発見**:
  - `/code-review` は、対象を省くと、取り出したブランチを審査する。対象を `origin/main...HEAD plus uncommitted changes` の形で渡せば、main から変えた差分の全体と、まだ commit していない変更を審査する
  - `gh pr checks --required` は、報告された検査だけを返す。ワークフローを消すと、`codex-review` は一覧に出ず、`wait-checks.sh` は「結果がすべて出た」で終わる。この変更の PR は、承認のあとに `codex-review` だけを待って止まる(`mergeStateStatus` が `BLOCKED`)ので、そこで ruleset の手順を示せる
  - Codex CLI のためだけにある処理は、npm の registry の応答の写し(ci-tool-version-update.sh の curl の包み)と、npm の tgz のハッシュを作る `integrity_of`(verify-ci-tool.sh)である。npm の型で部品の版を読む処理(collect-inventory.sh、lib-ci-tool-versions.sh の npx)は、ほかの部品にも使える一般の処理なので残る

## 調べた記録

### `/code-review` の呼び方

- **きっかけ**: 要件6.1 は、main から変えた差分の全体を対象にし、重さ low を指定することを求める
- **調べたもの**: Claude Code 2.1.332 の実行ファイルの中の、`/code-review` の説明と、Claude Code が自分で呼ぶときの指示の文字列。リポジトリの REVIEW.md
- **分かったこと**:
  - 重さは引数の最初に置く(low、medium、high、xhigh、max、ultra)。省くと、開発者が最後に打った重さで動く
  - 対象は重さのあとに置く。Claude Code が自分で呼ぶときの形は、`git fetch <リモート> <既定のブランチ>` のあとに、引数 `<重さ> <リモート>/<既定のブランチ>...HEAD plus uncommitted changes` である。最後の3語を外すと、まだ commit していない変更を審査しない
  - REVIEW.md は `/code-review` に読まれ、報告を日本語で書くよう決めている
- **設計への影響**: `/ship-it` の手順1の最後(commit の前)で、`git fetch origin main` のあとに、引数 `low origin/main...HEAD plus uncommitted changes` で呼ぶ

### 必須の検査の結果を待つ仕組みと、消したワークフロー

- **きっかけ**: 要件4.1 は、`codex-review` のほかの必須の検査がすべて通った時点で ruleset の手順を示すことを求める
- **調べたもの**: `.claude/scripts/ship/wait-checks.sh`、`gh pr checks` のソース(checks.go、aggregate.go)、ship-it の手順7の判定
- **分かったこと**: `gh pr checks --required` は、PR の statusCheckRollup に報告された検査だけをまとめる。ワークフローを消すと `codex-review` は報告されないので一覧に出ない。wait-checks.sh は「結果がすべて出た」で終わる。この PR は、テストのファイルを消すので escape-hatch が承認待ちになり、`.github/` と `.claude/` を変えるので CODEOWNERS の承認も要る。判定は手順7の4の5(承認待ち)に当たる。承認のあとは、承認待ちのゲートの検査も通り、`codex-review` のほかの必須の検査がすべて通る。このとき、`reviewDecision` は `APPROVED` で、`mergeStateStatus` は `BLOCKED` のままになる
- **設計への影響**: 承認のあとに上の状態になった時点で、ruleset の手順を示す。承認待ちの時点では、承認待ちのゲートの検査がまだ赤で、要件4.1 の「ほかの必須の検査がすべて通ったら」に当たらない。ruleset から `codex-review` を外さないと、承認のあとも `codex-review` が報告されないままでマージされない

### Codex CLI のためだけにある処理

- **きっかけ**: 要件1.4 と要件2 は、Codex の審査だけが使う処理を消し、残る3つの道具の動きを変えないことを求める
- **調べたもの**: ci-tool-version-update.sh、lib-ci-tool-releases.sh、verify-ci-tool.sh、collect-inventory.sh、lib-ci-tool-versions.sh、inventory.pl、vuln-watch.pl
- **分かったこと**:
  - ci-tool-version-update.sh 58-95行の CACHE と curl の包みは、npm の registry の約18MBの応答を1回だけ取るためにある。npm の registry を読む道具は Codex CLI だけである。CACHE のフォルダは、502行の run の中で、エラーを受けるファイル `run-err` の置き場にも使っている
  - verify-ci-tool.sh の `integrity_of` は check_codex だけが呼ぶ。80行の NPM_REGISTRY も check_codex だけが読む
  - collect-inventory.sh の npm の型と、lib-ci-tool-versions.sh の npx の読み取りは、部品の名前を決め打ちにしない一般の処理である
  - vuln-watch.pl 46行の %VW_KEEP_KEYS は、材料の一覧に残す npm の部品の鍵で、pnpm と Codex CLI の2つである
- **設計への影響**: CACHE と curl の包み、`integrity_of`、NPM_REGISTRY は消す。run の `run-err` は、別の mktemp のファイルに替える。npm の型と npx の読み取りは残し、テストの見本だけを一般の部品の名前に替える

## 比べた案

| 案 | 中身 | よい点 | 困る点 | 結論 |
|---|---|---|---|---|
| 審査を手順1の最後に置く | 手順の番号を変えずに、手順1の verify と push の前のスクリプトのあとに段を足す | 手順の番号を参照するフック(check-ship-watch-before-stop.sh)と、手順8の「手順1から出荷し直す」がそのまま使える | 手順1が長くなる | 選んだ |
| 新しい手順2として足し、番号を付け直す | 手順2〜8を手順3〜9にする | 手順ごとの役割が分かれる | フックの文と、SKILL.md の中の「手順7の4の5」などの参照をすべて直すことになる | 選ばなかった |
| npm の registry の写しを残す | ci-tool-version-update.sh の curl の包みを残す | 将来 npm で配る道具を足すときに使える | Codex CLI のほかに使う道具が無く、要件3.5 の探す言葉が説明の文に残る | 選ばなかった(要るときに足す) |

## 設計の決定

### 決定: `/code-review` を手順1の最後で、開いた PR が無いときだけ動かす

- **きっかけ**: 要件6.1 と6.6 は、PR がまだ無いときに `/ship-it` を1回動かすごとに1回動かし、PR を作ったあとのコミットには当てはめないことを求める
- **比べた案**: 1. PR の作成の直前(手順5)で動かす 2. 手順1の最後で動かす
- **選んだ案**: 2。指摘を直したら、手順1の verify と push の前のスクリプトを流し直す必要があり、手順1の中にあれば流し直しの範囲が手順1に閉じる。commit の前なので、直した変更も最初の commit に入る
- **PR がまだ無いかの見分け**: `gh pr list --head <ブランチ> --state open --json number --jq length` が0なら、PR がまだ無いとする。マージされずに閉じた PR しか無いブランチも、開いた PR が無いので、審査を動かす。`/ship-it` はそのあと新しい PR を作るためである
- **困る点**: 指摘を直したあとの変更は、`/code-review` が見ない。要件6.3 のとおり、テストと静的解析が見る

### 決定: PR の本文の節の文を、審査の直後に scratchpad に書く

- **きっかけ**: 要件6.4 は PR の本文に結果を書くことを求める。審査から PR の作成までの間に、手順1の流し直しで会話が要約されることがある
- **選んだ案**: Claude は、指摘ごとの扱いを決めた時点で、節の文を scratchpad のファイルに書き、手順5でそのファイルから本文に写す

### 決定: ruleset の手順は SKILL に入れず、この PR の出荷の作業として示す

- **きっかけ**: 要件4.1。ruleset から `codex-review` を外すのは、この変更で1回だけ行う作業である
- **選んだ案**: Claude は、この PR の `/ship-it` の見届けで、承認のあとに `codex-review` のほかの必須の検査がすべて通り、`mergeStateStatus` が `BLOCKED` のときに、手順7の4の7(所有者に提案して答えを待っている)として ruleset の手順を示す。承認待ちの時点では、承認のあとに手順を示すことを1行で伝える。SKILL.md には書かない(1回きりの作業を仕組みに入れない)

### 決定: 書き方の決まりの例は、題材を `/code-review` に替え、替えたことを組の中に書く

- **きっかけ**: 要件3.3。例のファイルは「出どころの文をそのまま写す」決まりで、題材を替えると出どころの文と食い違う
- **選んだ案**: 題材を替えた組には、組の中に「#1080 で題材を今ある仕組みに替えた」と書く。ファイルの冒頭の決まりに、この書き方を1行足す。組が示す外れた書き方と直し方は変えない。状態の語(止まっている など)も新しい題材の動きに合わせる

### 決定: npm の型の一般の処理は残し、Codex CLI のためだけの処理は消す

- **選んだ案**: 上の「Codex CLI のためだけにある処理」の結論のとおり
- **困る点**: 将来 npm で配る道具を CI に足すときは、版を上げる処理と署名の確かめに、npm の registry を読む処理を足し直すことになる。これは「設計を見直すきっかけ」に書く

## まとめの結果

- **まとめられること**: ship-it の審査の段は、既存の「手順1の中で外の確かめを順に流す」形に合わせ、新しいスクリプトを作らない。`/code-review` の呼び出しは、Claude Code の Skill の道具をそのまま使う
- **作るか使うか**: 審査は Claude Code に組み込まれた `/code-review` を使い、自分で審査の仕組みを作らない
- **小さくすること**: 新しいファイルは作らない。消す処理は、ほかの道具と共有する一般の処理(npm の型、npx の読み取り、期待一覧の paused の扱い、カナリアの停止中の扱い)を残し、Codex CLI と Codex の審査の名前の付いた分岐だけを消す

## 危険と対策

- 集計の下書きの形が変わる: github.pl の `fits` は、ハッシュのキーの数が一致することを求める。この変更の前の report.pl が作った下書き(`codex_rounds` と `decided_method_stops` を持つ)は、変更のあとの github.pl では形が合わず、公開できない。下書きはマージの見届けから60分以内に公開する決まりなので、マージの前後にまたがる下書きだけが当たる。当たったときは、変更のあとの report.pl で下書きを作り直す
- 古い PR の `codex-review` の失敗が CI の直しに数えられる: report.pl の count_pr_rework は、`codex-review` の失敗を CI の失敗から除いていた。除く設定を消すと、2026-08-14 より前の PR で `codex-review` が失敗したコミットは、CI の直しの回数に入る。2026-08-14 からは `codex-review` は skipped で、失敗として数えられないので、これから集計を出す Issue にはほとんど当たらない
- ruleset を外す前にマージを待つと止まる: ruleset に `codex-review` が残ると、この PR は承認のあともマージされない。対策は、承認のあとに `codex-review` だけを待つ状態を見つけたら、手順7の4の9(マージの途中)として扱わず、ruleset の手順を示して答えを待つこと
- ruleset を外してからマージまでの間に週次の監査が動く: 監査は期待一覧と ruleset の食い違いを2つ報告する。対策は、ほかの必須の検査が通ってから手順を示し、間を短くすること

## 参考

- https://github.com/cli/cli/blob/trunk/pkg/cmd/pr/checks/checks.go と aggregate.go: `gh pr checks` が報告された検査だけをまとめること
