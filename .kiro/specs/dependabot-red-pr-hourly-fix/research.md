# 調べたこと

## 今あるものについて確かめた文

- requirements.md はじめに「必須の検査が赤で終わると、その PR は自動でマージされずに止まる」: .github/scripts/check-audit-dependabot-stuck.sh 37-40行
- requirements.md はじめに「止まった Dependabot の PR を探すのは、今は主に、週次監査が終わったときと、所有者が手で仕組みを動かしたとき」: .github/workflows/claude-auto-fix.yaml 17-20行、105-114行、.github/scripts/claude-auto-fix-dispatch.sh 27-31行、493-495行
- requirements.md はじめに「1時間ごとの定期実行は、Claude を動かす鍵を取り替えた直後などのほかは、止まった Dependabot の PR を探さない」: .github/workflows/claude-auto-fix.yaml 39-40行、.github/scripts/claude-auto-fix-dispatch.sh 12-18行、728-773行
- requirements.md はじめに「週次監査は週に1回動く」: .github/workflows/audit-weekly.yaml 60行
- requirements.md はじめに「所有者の承認で結果が変わる検査が赤で終わった実行を、所有者が承認したときに動かし直すワークフロー」があること: .github/workflows/rerun-approval-gated-checks.yaml 3-9行、19-21行
- requirements.md 範囲「spec claude-auto-fix-unresolved-alerts の要件1の4と要件1の6は、Claude を動かすきっかけを、週次監査が止まった PR を見つけたときと、所有者の手での起動と、次の日の動かし直しに限っている」: .kiro/specs/claude-auto-fix-unresolved-alerts/requirements.md 72行、74-80行
- requirements.md 範囲「赤くなった Dependabot の PR」の決まりが、週次監査が止まった Dependabot の PR と数える今の決まりと同じであること: .github/scripts/check-audit-dependabot-stuck.sh 4-15行
- requirements.md 範囲「承認を待つ検査は、今は escape-hatch、size-check、dependency-gate、pre-merge-check、dependency-cooldown の5つ」: .github/audit/required-checks.json 6行、7行、18行、19行、24行
- requirements.md 範囲「今の仕組みは、赤の検査が dependency-review と承認を待つ検査だけの Dependabot の PR では、Claude を動かさない」: .github/scripts/lib-claude-auto-fix.sh 207-222行、.github/scripts/claude-auto-fix-dispatch.sh 519-527行
- requirements.md 要件1の2「週次監査が止まった Dependabot の PR と判定する決まり」を仕組みが使っていること: .github/scripts/claude-auto-fix-dispatch.sh 495-500行
- requirements.md 要件3の3「鍵の取り替えを求める Issue が開いている間は、UTC の1日に1つだけ Claude を動かす」: .github/scripts/claude-auto-fix-dispatch.sh 20-22行、728-731行
- requirements.md 要件3の3「同じ Dependabot の PR について UTC の今日すでに Claude を動かしたときは動かさない」: .github/scripts/claude-auto-fix-dispatch.sh 48-49行、271行
- requirements.md 要件3の3「Claude の変更の PR が開いているとき、直せなかったことを知らせる Issue が開いているときは動かさない」: .github/scripts/claude-auto-fix-dispatch.sh 40-47行
- requirements.md 要件3の4「Claude の変更の PR には Dependabot の版上げも入っている」: .kiro/specs/claude-auto-fix-unresolved-alerts/design.md 585行、589行
- requirements.md 要件4の3「Claude が動けなかった対象について、次の日に Claude をもう一度動かす」: .kiro/specs/claude-auto-fix-unresolved-alerts/requirements.md 133行、.github/scripts/claude-auto-fix-dispatch.sh 12-16行
- requirements.md 要件5の理由「Dependabot の PR を閉じると、その依存の更新が、そのあと Dependabot から届かなくなることがある」: CLAUDE.md 52行
- requirements.md 要件5の理由「動いている検査の実行を取り消すと、その検査は成功として残らず、PR は誰かが動かし直すまで赤のまま進まなくなる」: CLAUDE.md 48行、.github/scripts/check-audit-dependabot-stuck.sh 28-31行
- requirements.md 要件5の3「古いコミットの実行を動かし直すと、その実行が、今の head のコミットで動いている同じ組の実行を取り消すことがある」: .github/workflows/rerun-approval-gated-checks.yaml 12-15行
- requirements.md 要件6の2「仕組みの実行の記録を Actions の画面で読める」: .github/scripts/claude-auto-fix-dispatch.sh 36行
- requirements.md はじめに「所有者が CodeQL の警告を却下したあとに、赤のままの codeql-complete を動かし直すワークフロー」がほかの PR と同じく Dependabot の PR も動かし直すこと: .github/workflows/codeql-recheck.yaml 23-25行、102-105行、144-145行
- requirements.md はじめに「承認を待つ検査が赤で終わった実行の、失敗したジョブをすべて動かし直す。承認を待つ検査が赤でない実行は動かし直さない」: .github/workflows/rerun-approval-gated-checks.yaml 87-97行、115行
- requirements.md 要件4の3「所有者の手での起動のときは、直せなかったことを知らせる Issue の決まりを外し、UTC の1日に1回の決まりは待っているか動いている実行だけを見る」: .github/scripts/claude-auto-fix-dispatch.sh 8-11行、46-49行、271行
- requirements.md 要件3の3と要件4の3「直せなかったことを知らせる Issue が、Claude が動けなかったことを知らせているときは動かす」: .github/scripts/claude-auto-fix-dispatch.sh 43-45行
- requirements.md 要件3の3と要件4の3「鍵の取り替えを求める Issue が開いている間は、1時間ごとの定期実行で UTC の1日に1つだけ動かし、ほかのきっかけでは動かさない」: .github/scripts/claude-auto-fix-dispatch.sh 20-23行
- design.md 概要・部品「claude-auto-fix.yaml の workflow_run は今4つのワークフローの completed で、run-branch ジョブは if を持たない」: .github/workflows/claude-auto-fix.yaml 16-23行、31-41行、50-67行
- design.md 部品「dispatch ジョブの今の if は、2つの vuln-fix のワークフローを結論が failure のときだけ動かす」: .github/workflows/claude-auto-fix.yaml 70-75行
- design.md 部品「dispatch ジョブの今の権限」: .github/workflows/claude-auto-fix.yaml 78-85行
- design.md 部品「Dispatch targets の手順が workflow_run で trigger、workflow_dispatch で manual、schedule で retry を選ぶ」: .github/workflows/claude-auto-fix.yaml 100-113行
- design.md 部品「dispatch ジョブは GITHUB_TOKEN だけを使い、bot の PAT は run-branch ジョブの手順にだけ渡す」: .github/workflows/claude-auto-fix.yaml 11-14行、63-67行、103行
- design.md 全体の構成「専用のブランチを合わせる処理は、2つの実行が同時に動いても force=true で main のコミットに合わせる」: .github/scripts/claude-auto-fix-run-branch.sh 7-17行
- design.md 全体の構成「絞り込みの決まりは関数 consider が1か所で掛ける」: .github/scripts/claude-auto-fix-dispatch.sh 40-58行、223-292行
- design.md 部品「鍵の取り替えを求める Issue が開いているとき、retry のほかの形は何も起動せずに終わる」: .github/scripts/claude-auto-fix-dispatch.sh 159-173行
- design.md 部品「consider は鍵の Issue が開いている間、鍵を確かめる1つのほかは起動しない」: .github/scripts/claude-auto-fix-dispatch.sh 228-231行、286-289行
- design.md 部品「collect_stuck は STUCK_JSON_OUT を付けて check-audit-dependabot-stuck.sh を呼び、fixable_red_checks で除いた残りが無ければ起動しない」: .github/scripts/claude-auto-fix-dispatch.sh 493-529行
- design.md 部品「形 trigger の Audit Weekly は own_trigger_run のあとに collect_codeql と collect_stuck を呼ぶ。manual は collect_stuck manual no を呼ぶ」: .github/scripts/claude-auto-fix-dispatch.sh 777-802行
- design.md 部品「retry は鍵の Issue が開いているとき、待っているか動いているか今日の実行があれば何も起動せずに戻り、無ければ結果が key の対象か4つの集め方から1つを選ぶ。鍵の Issue が閉じてから25時間のうちは4つの集め方で集め直す」: .github/scripts/claude-auto-fix-dispatch.sh 711-775行
- design.md 部品「閉じたものも含めた Claude の変更の PR を、ブランチ名と head のリポジトリとラベルで読む今の関数」: .github/scripts/claude-auto-fix-dispatch.sh 532-543行
- design.md 使う既存の仕組み「止まった PR の一覧は {number, sha, red: [{name, conclusion}]} の形で、red には承認待ちの赤も入る」: .github/scripts/check-audit-dependabot-stuck.sh 75-82行
- design.md 安全「check-audit-dependabot-stuck.sh は作成者が dependabot[bot] の開いている PR だけを選ぶ」: .github/scripts/check-audit-dependabot-stuck.sh 168-182行
- design.md 部品「止まった PR の判定は、同じ名前の検査の記録の started_at と id が最も新しい記録の結論で決まる」: .github/scripts/check-audit-dependabot-stuck.sh 201行、209-217行
- design.md 部品「dependency-cooldown の赤は、記録のコメントが無ければ止まった赤に数える」: .github/scripts/check-audit-dependabot-stuck.sh 223-237行
- design.md 部品「fixable_red_checks は dependency-review と承認を待つ検査を除く」: .github/scripts/lib-claude-auto-fix.sh 207-222行
- design.md 部品「種類 dependabot の対象ごとの実行のブランチ名は fix/claude-auto-fix-dependabot-pr-<番号>」: .github/scripts/lib-claude-auto-fix.sh 121-127行、229-230行
- design.md データの形「目印の名前と欄の形の決まり」: .github/scripts/lib-claude-auto-fix.sh 151-176行
- design.md 部品「prepare は種類 dependabot で reason が red-check でないときに MERGE_HEAD を止まった PR の一覧の SHA から決め、今の出力は main_sha、base_sha、base_sha256、base_patch、checks」: .github/scripts/claude-auto-fix-prepare.sh 154-179行、221-222行
- design.md 失敗したときの扱い「2つ目の実行の準備のスクリプトは、開いている Claude の変更の PR を見つけて止まる(claude-pr-open)」: .github/scripts/claude-auto-fix-prepare.sh 116行
- design.md 部品「対象ごとの実行の prepare ジョブの outputs と、Ship の手順の env」: .github/workflows/claude-auto-fix-target.yaml 114-120行、892-907行
- design.md 失敗したときの扱い「対象ごとの実行は組 claude-auto-fix-target-<kind>-<key> で1つずつ動く」: .github/workflows/claude-auto-fix-target.yaml 73-75行
- design.md 部品「write_body は目印 claude-auto-fix-pr kind key の行を書き、種類 dependabot では版上げも入っていると書く」: .github/scripts/claude-auto-fix-ship.sh 166-189行
- design.md 部品「sweep のスクリプトは目印の行を ^<!-- claude-auto-fix-pr kind=… key=… -->$ の形でだけ読む」: .github/scripts/claude-auto-fix-sweep.sh 84-86行
- design.md 全体の構成「必須の検査を持つワークフローは8つで、名前は CI Workflow、Guardrails、Dependency Gate、Pre-merge Check、Dependency Review、Terraform、Container Image Vulnerability Scan、CodeQL」: .github/audit/required-checks.json 3-30行、.github/workflows/ci.yaml 1行、guardrails.yaml 1行、dependency-gate.yaml 1行、pre-merge-check.yaml 1行、dependency-review.yaml 33行、terraform-plan.yaml 1行、container-scan.yaml 1行、codeql.yaml 1行
- design.md 部品「dependency-graph-generate と dependency-graph-submit に、承認を待つ検査 dependency-cooldown が needs で頼る」: .github/workflows/dependency-review.yaml 47行、75-76行、108-109行、143-144行
- design.md 失敗したときの扱い「CI Workflow などは PR の同時実行の組で動いている実行を取り消す設定を持つ」: .github/workflows/ci.yaml 16-19行、guardrails.yaml 18-20行、dependency-review.yaml 41-43行、container-scan.yaml 36-39行
- design.md 部品「Guardrails、Dependency Gate、Pre-merge Check は pull_request_review でも動く」: .github/workflows/guardrails.yaml 8-11行、dependency-gate.yaml 12-15行、pre-merge-check.yaml 16-20行
- design.md 作らないもの「承認を待つ検査の動かし直しは rerun-approval-gated-checks.yaml が受け持つ」: .github/workflows/rerun-approval-gated-checks.yaml 3-9行、87-129行
- design.md 部品「過去の回のジョブの ID でジョブ1つを動かし直すと断られるので、最新の回のジョブの一覧から ID を選ぶ」: .github/workflows/rerun-approval-gated-checks.yaml 88-93行
- design.md 作らないもの「緑のまま main より遅れた PR は update-pr-branches.yaml が受け持つ」: .github/workflows/update-pr-branches.yaml 9-11行
- design.md ファイルの構成「README の表の claude-auto-fix.yaml の行」: README.md 130行
- design.md ファイルの構成「監査手順.md の「Dependabot のPRが赤いとき」の節」: doc/開発フロー/監査手順.md 150-166行
- design.md テストの方針「ワークフローのテストは yq でワークフローのファイルを読み、dispatch ジョブの if を github の文脈を作って評価する」: .github/scripts/tests/test-claude-auto-fix-workflows.sh 72行、1216行
- design.md テストの方針「ワークフローのテストに、workflow_run の一覧と同時実行の組が無いことの場合がある」: .github/scripts/tests/test-claude-auto-fix-workflows.sh 1162-1172行
- design.md テストの方針「振り分けのスクリプトのテストは KP_TEST_CASE で場合を選べる」: .github/scripts/tests/test-claude-auto-fix-dispatch.sh 10行、24行
- design.md プロジェクトの決まり「このリポジトリは個人のアカウントの公開のリポジトリ」: gh api repos/:owner/:repo の owner.type が User、visibility が public(2026-11-30 に読んだ)
- design.md 部品「`backend-test` は `backend-go` に `needs` と `if: always()` で頼る」: .github/workflows/ci.yaml 306-308行、368-374行
- design.md 部品「`codeql-complete` は `analyze` と `upload` に `needs` と `if: always()` で頼り、`analyze` は言語ごとに分かれるジョブ」: .github/workflows/codeql.yaml 64-72行、142-148行
- design.md 部品「`backend-go` と `analyze` と `upload` は期待一覧に載っていない。8つのワークフローで、`if` が `always()` を含み、期待一覧に無いジョブの結論(`needs.<ID>.result`)を読む必須の検査は `backend-test` と `codeql-complete` だけ」: .github/audit/required-checks.json の context の一覧と、8つのワークフローのファイルの jobs と needs と if(2026-11-30 に読んだ)。ci.yaml 386行、codeql.yaml 156-158行
- design.md テストの方針「`container-scan` と `container-scan-script-tests` は `detect-container-scan-changes` に頼るが、`if` が `always()` を含まず `!cancelled()` で動く」: .github/workflows/container-scan.yaml 49行、150-155行、283-286行。`detect-container-scan-changes` は期待一覧に無い

## そのほかに調べたこと

- Dependabot の PR の検査にかかる時間: `gh run list` の直近400件の実行のうち Dependabot のブランチの約8件では、CI Workflow は中央値6分、最大7分で、ほかの検査はどれも3分以内に終わった(2026-11-30 に調べた)

## design で調べた GitHub の仕様

- Dependabot が起こした実行をきっかけにした `workflow_run` の実行には、Dependabot の PR の実行に掛かる権限と秘密の値の制限が掛からない。根拠: https://docs.github.com/en/code-security/dependabot/troubleshooting-dependabot/troubleshooting-dependabot-on-github-actions 、https://github.blog/changelog/2021-02-19-github-actions-workflows-triggered-by-dependabot-prs-will-run-with-read-only-permissions/ 、https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run
- `workflow_run` は、動かし直した実行が終わったときにも `completed` を送る。根拠: https://github.com/orgs/community/discussions/25484
- `workflow_run` は3段までしかつながらず、ワークフローのファイルが既定のブランチにあるときだけ動く。根拠: https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run
- `POST actions/jobs/{job_id}/rerun` はそのジョブと、そのジョブに `needs` で頼るジョブを動かし直す。`POST actions/runs/{run_id}/rerun-failed-jobs` は失敗したジョブ(取り消されたジョブを含む)と、それに頼るジョブを動かし直す。動いている実行は動かし直せない。実行から30日を過ぎると動かし直せず、1つの実行の動かし直しは50回までである。動かし直した実行は元の実行を起こした人の権限で動く。根拠: https://docs.github.com/en/rest/actions/workflow-runs 、https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-workflow-runs/re-running-workflows-and-jobs 、https://github.com/orgs/community/discussions/67654
- 同時実行の組の既定の動きでは、組ごとに動く実行1つと待つ実行1つだけが残り、あとから来た待つ実行が先に待っていた実行を取り消す。根拠: https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/control-the-concurrency-of-workflows-and-jobs
- 検査の記録の ID はジョブの ID と同じで、`details_url` は `…/actions/runs/<run_id>/job/<job_id>` の形である。根拠: https://github.com/orgs/community/discussions/8945
- 確かめていないこと: `rerun-failed-jobs` が、結論が `timed_out` のジョブを動かし直すかどうか。動かし直さないと、その検査の開始時刻が1つのまま残り、新しいスクリプトは呼ばれるたびに動かし直しを頼み続ける。そのため design は、`failure` でも `cancelled` でもない結論のジョブを、`rerun-failed-jobs` に頼らず、ジョブの ID で指して動かし直すことにした。ID で指したジョブは必ず動き直すので、この点を確かめなくても、仕組みは同じ検査の動かし直しを頼み続けない

## design で実測したこと

- 動かし直しの実行は、動かし直さなかったジョブの写しを、新しい ID と元の開始時刻のまま作る。そのため、`run_attempt` では検査が動かし直されたかを見分けられず、同じ実行の同じ名前の検査の記録の開始時刻の数で見分けられる。Guardrails の実行 46330324180 の2回目の回で確かめた(2026-11-30)
- `GITHUB_TOKEN` で頼んだ動かし直しが終わったときにも、`workflow_run` の `completed` が届く。Update PR Branches の実行 46330958054 で確かめた(2026-11-30)
- Dependabot の PR の検査の実行の終わりで、`workflow_run` のワークフローが動く。PR #1018(head 2644b13d)の検査の終わりで、update-pr-branches の実行 46328711138 などが動いたことで確かめた(2026-11-30)
- `workflow_run` で起動した実行の `head_sha` は main のコミットで、きっかけの実行の head ではない。そのため、仕組みはきっかけの実行の head を使わず、PR の一覧から head を読む

## 設計の判断

- 作るか既存を使うか: 止まった PR の判定は `check-audit-dependabot-stuck.sh` を使い、絞り込みは関数 `consider` を使う。新しく作るのは、動かし直しの要否の判定と動かし直しだけである。GitHub の Marketplace の動かし直しのアクションは、承認を待つ検査を除く決まりと、一度動かし直されたかの判定を持たないので使わない
- まとめたこと: 形 `dependabot`、週次監査の形 `trigger`、1時間ごとの形 `retry` の3つで、同じ関数 `pass_dependabot` を呼ぶ。3つのきっかけで動かし直しの決まりを1つにするためである
- 簡単にしたこと: 新しいスクリプトは状態を持たず、動かし直されたかを毎回 GitHub の検査の記録から読む。同じ PR を何度調べても、同じ検査を2回動かし直さない
- 3つの定数は、実行のたびにワークフローのファイルから作らず、テストで突き合わせる。ランナーの `yq` に振り分けの処理を頼らないためである

## 採らなかった案

- 動かし直されたかを `run_attempt` で見分ける案: 動かし直しの回には、動かし直さなかったジョブの写しも入るので、ほかの検査の動かし直しでも2回目と数えてしまう
- 振り分けのスクリプトのすべての形に同時実行の組を付ける案: 待っている週次監査の実行が、あとから来た形 `dependabot` の実行に取り消され、週次監査の対象を見逃す
- 別のワークフローを作る案: 絞り込みの決まりを2か所に持つことになる
- 承認を待つ検査の無い実行でもジョブ1つずつ動かし直す案: 同じ実行に赤の検査が2つ以上あると、実行の長さの分ずつ Claude を動かすまでの時間が延びる。承認を待つ検査の無い実行では、1回で済む `rerun-failed-jobs` を使う
- 必須の検査のジョブだけを ID で動かし直す案: `backend-test` は `backend-go` に、`codeql-complete` は `analyze` と `upload` に、`needs` と `if: always()` で頼り、頼る先の結論で自分の結論を決める。ジョブを ID で動かし直すと、GitHub はそのジョブに頼るジョブを動かし直すが、そのジョブが頼る先のジョブは動かし直さない。そのため、`backend-go` が一時的に失敗したときに `backend-test` だけを動かし直すと、`backend-test` はまた赤で終わる。頼る先の赤のジョブを ID で動かし直す。頼る先は定数 `CAF_RERUN_NEEDS` に持たせ、ワークフローのテストで突き合わせる。根拠: .github/workflows/ci.yaml 372-374行、.github/workflows/codeql.yaml 142-148行
- `dependency-graph-generate` と `dependency-graph-submit` を、`dependency-cooldown` ごと動かし直す案: 承認を待つ検査を動かし直さない決まりに反する
- 動かし直しを頼んだ人で、仕組みが動かし直したかを見分ける案: 所有者やほかのワークフローが動かし直したときも一度と数える決まりに合わない。また、update-pr-branches が head を更新した PR では、実行を起こした人が Dependabot でなくなる
- マージされた Claude の変更の PR を、コミットの日時で Dependabot の head と結び付ける案: Claude の変更の PR は main の上にパッチを当てて作るので、Dependabot の head のコミットが Claude の変更の PR の履歴に入らず、日時では結び付けられない。PR の本文の目印に SHA を残す

## 残るおそれ

- 1時間ごとの定期実行か週次監査の実行が、`workflow_run` の実行と同時に Claude を起動しようとすることがある。対象ごとの実行の同時実行の組と、準備のスクリプトの `claude-pr-open` の止まり方で、Claude の変更の PR は1つにとどまる
- 頼む直前に head を読み直しても、読み直しと頼む間に Dependabot が head を変えると、古いコミットの実行の動かし直しが、同じ組の新しい実行を取り消すことがある。取り消された実行は、次の起動で新しい head の赤の検査として1回動かし直される
- GitHub が一時的に動かし直しを断ったときは、仕組みは Claude を動かす。そのあとの起動で、同じ検査の動かし直しが受け付けられることがある。動かし直して緑になれば、Dependabot の PR はそのままマージされ、対象の消えた Claude の変更の PR は sweep のスクリプトが閉じる
- 8つのワークフローの終わりのたびに Claude Auto Fix の実行ができ、Dependabot でない PR では飛ばされた実行として Actions の画面に並ぶ
- 終わらずに残った検査の記録(ランナーが来ないジョブなど)があると、仕組みはその PR を待ち続ける。この時間は、要件の1時間に数えない動いている時間に当たる
