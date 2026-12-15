# design のレビューの記録

## サイクル1 往復1(2026-12-15)

### 審査の範囲

範囲: 全体

審査の途中で会話が要約された。範囲はもともと全体なので変えず、design.md と requirements.md をファイルから読み直して審査を続けた。

### 実ファイルで確かめた文

- 使う既存の仕組み「protect-main.sh は Claude の push を `git push [-u] origin <ブランチ>` の単独の形に限っている」: `.claude/hooks/protect-main.sh` 12-17行、125行 / 合っていた
- 使う既存の仕組み「`gate-work.sh push` は、スクリプトの中で push する」、ファイルの構成「`cmd_push`」: `.claude/scripts/gate-work/gate-work.sh` 730-737行 / 合っていた
- 使う既存の仕組み「hook-json.sh のフックの入力を読む関数」: `.claude/hooks/hook-json.sh` 9-12行(`extract` `extract_bool` `hook_json_get`)/ 合っていた
- 使う既存の仕組み「agent-model.pl は補助役が動いたモデルの系統を会話の記録から読む」: `.claude/scripts/spec-review/agent-model.pl` 3行、13-21行、57-70行 / 合っていた
- 使う既存の仕組み「補助役の種類は、記録の隣の `meta.json` の `agentType` にある」: `.claude/scripts/usage/extract.pl` 1278-1286行(`agent-<id>.meta.json` の `agentType` を読む)/ 合っていた
- 使う既存の仕組み「rerun-approval-gated-checks.yaml の赤の検査を動かし直すやり方」: `.github/workflows/rerun-approval-gated-checks.yaml` 31-34行、162-200行 / 合っていた
- 使う既存の仕組み「select-prs-to-update.sh は、承認を待つ検査のほかの必須の検査がすべて通った PR だけを選ぶ」、移行「結果の無い検査を通っていないと数える」: `.github/scripts/select-prs-to-update.sh` 12-14行、69-74行、97-101行 / 合っていた
- 使う既存の仕組み「期待一覧」、部品「`{"context": "vuln-review", "mode": "always", "state": "active", "approval_gated": false}` を足す」: `.github/audit/required-checks.json`(21件。欄は context、mode、state、approval_gated)/ 合っていた
- 所有者への提案「size-check は、行数に数えないテストのフォルダを1件ずつ並べている」: `.github/workflows/guardrails.yaml` 237-246行 / 合っていた
- 所有者への提案「settings.json に4つのフックの登録と許可を足す」、部品「`UserPromptExpansion`」: `.claude/settings.json` 27行、66-68行、149行、305-316行(`UserPromptExpansion` は今も使っている)/ 合っていた
- ファイルの構成「protected.json の保護の一覧に足す」: `.claude/scripts/gate-guard/protected.json`(`.claude/scripts/vuln-review/` と `.claude/agents/` は今の一覧に無い)/ 合っていた
- ファイルの構成「usage-config.json の `roles.agent_types`」: `.claude/scripts/usage/usage-config.json` 71-74行 / 合っていた
- ファイルの構成「`.claude/scripts/gate-work/tests/` のテスト」: `.claude/scripts/gate-work/tests/test-gate-work.sh` / 合っていた
- 部品「vuln-reviewer の定義の `tools` と `model: fable`」: `.claude/agents/spec-reviewer.md` 4-5行(同じ欄を今の定義が使っている。`omitClaudeMd` を使う定義は今は無い)/ 合っていた
- 部品「`CAF_CHECK_WORKFLOWS` は今は8つ」: `.github/scripts/lib-claude-auto-fix.sh` 247行 / 合っていた
- 部品「`fixable_red_checks` は、`dependency-review` と承認を待つ検査を外している」: `.github/scripts/lib-claude-auto-fix.sh` 207-222行 / 合っていた
- 部品「sweep の `red_checks` は、承認を待つ検査のほかの赤を数える」: `.github/scripts/claude-auto-fix-sweep.sh` 110-121行 / 合っていた
- ファイルの構成「claude-auto-fix.yaml の `workflow_run` の一覧と、ワークフローの数を書いた注釈」: `.github/workflows/claude-auto-fix.yaml` 19行、24行、42-55行、68行 / 合っていた
- ファイルの構成「update-pr-branches.yaml の `workflow_run` の一覧」: `.github/workflows/update-pr-branches.yaml` 52-55行 / 合っていた
- 部品「今の5種類」「件数を『5件』と書いた文と条件」: `.github/scripts/check-canary-results.sh` 5行、22-27行、264-265行、`.github/scripts/create-canary-prs.sh` 5行、257行、`.github/workflows/canary-verify.yaml` 3行、42行、102行 / 合っていた
- 部品「`監査手順.md` の同じ文」: `doc/開発フロー/監査手順.md` 54行(「カナリアPRが5件揃っていません」)/ 合っていた
- 部品「基盤構築手順.md の『Required status checks の指定』の表と『21本』」: `doc/開発フロー/基盤構築手順.md` 141-170行(表は21行)/ 合っていた
- 部品「参加者セットアップ手順.md」「terraform/CLAUDE.md」「tech.md」: 3つのファイルがある / 合っていた
- 部品「ship-it の手順3のコミット、手順4の push、手順5の PR、手順7の CI の見張り、『外の作業フォルダで作業しているときの手順』」: `.claude/skills/ship-it/SKILL.md` 87行、94行、105行、162行、426行 / 合っていた
- テストの方針「`.github/` か `.claude/` を変えた PR では、2つのフォルダの下の `test-*.sh` がすべて CI で流れる」: `.github/scripts/run-script-tests.sh` 5-7行、60-74行、`.github/workflows/guardrails.yaml` 139-162行 / 合っていた
- 審査の材料「`.claude/.state/` は git の管理の外にある」: `.gitignore` 5行 / 合っていた
- 分け方「backend の `.golangci.yml` `.gremlins.yaml` `.testcoverage.yml` `.gitignore` `go.sum` `CLAUDE.md` `README.md`」「`oapi-codegen.yaml` `sqlc.yaml` `.dockerignore`」: `backend/` の直下と `backend/api/oapi-codegen.yaml` にある / 合っていた
- 分け方「frontend の `vitest-setup.ts` `playwright.config.ts` `stryker.config.json` `.oxfmtrc.json` `.oxlintrc.json` `.prettierignore` `knip.json` `.gitignore` `pnpm-lock.yaml`、`src/test/` `e2e/` `lint-samples/`」「`.env.development` `.env.production` `vite.config.ts` `tsconfig*.json` `orval.config.ts`」: `frontend/` の直下と3つのフォルダにある / 合っていた
- 分け方「terraform の `.terraform.lock.hcl` `.tflint.hcl` `.checkov.yaml` `.checkov.baseline` `.gitignore`」: `terraform/` の直下にある。`.tf` のほかのファイルは、これらと `CLAUDE.md` `README.md` `environments/prod/terraform.tfvars` `modules/cloudfront/spa-rewrite.js` だけである / 合っていた
- 分け方「`docker/backend/` の `Dockerfile.prod`」、消し方「`FROM` の行のイメージの版と digest」: `docker/backend/Dockerfile.prod` 11行、41行(組み立ての文脈は `backend` で、`backend/` の外のファイルを COPY しない)/ 合っていた。`Dockerfile.prod.dockerignore` は今は無い。本文は「ある」とは書いていないので、食い違いに数えない(D1-1-6)
- 消し方「go.mod の `go` と `toolchain` の行、`// indirect` の行、`tool`」: `backend/go.mod` 3行、5行、7行、36行から / 合っていた
- 消し方「package.json の依存の欄と `packageManager`」: `frontend/package.json` 5行、21行、34行 / 合っていた
- 消し方「pnpm-workspace.yaml の `overrides` と `minimumReleaseAgeExclude`」: `frontend/pnpm-workspace.yaml` 16-21行、24-30行(`minimumReleaseAgeExclude` は今は要素が無く、注釈に書き方がある)/ 合っていた
- 部品「ルートの CLAUDE.md は、大きさの検査の上限まで156バイトしか無い」: `.github/workflows/guardrails.yaml` 24行(上限 22100)。ファイルのバイト数は、審査役の道具では測れないので確かめていない
- 確かめられなかった文: ランナーに入っている git、OpenSSH、perl、jq の版、`gh` の `author.is_bot` の値、ruleset の今の中身、Claude Code の版と `"onFailure": "block"` が使える版。どれもリポジトリのファイルに無い

### 受入基準ごとの確かめ方

「シェルのテスト」は、Windows の Git Bash、`alpine:3` のコンテナ、`bash:3.2` のコンテナと、CI の script-tests で流す。要るものは、一時のリポジトリ、一時の鍵、偽の `gh` である(テストの方針の最初の段落)。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 1.2 1.3 | `test-vuln-review-app-tree.sh` | シェルのテスト | 一時のリポジトリ、今のファイルの一覧の見本 | テストの方針の単体テスト |
| 1.4 1.5 | `test-vuln-review-match.sh`(文書だけ、消すだけ、取り消し)と `test-vuln-review-app-tree.sh`(版だけの変更) | シェルのテスト | 一時の鍵と一覧 | テストの方針の単体テスト |
| 1.6 | `test-check-vuln-review.sh`、`test-notify-vuln-review.sh`、マージのあとの確認 | シェルのテスト、実際の PR | 偽の `gh` | テストの方針、移行 |
| 1.7 | `terraform/CLAUDE.md` の文を読む | 文書 | 無し | 手順書と決まりの文書 |
| 2.1 2.7 | `read-review.pl` のテスト(差分のファイルをすべて読んだか、`READ_ALL`) | シェルのテスト | 会話の記録の見本 | テストの方針の単体テスト |
| 2.2 2.3 | 審査を実際に動かす確認(権限の確認を消したブランチ) | `claude -p` の会話 | リポジトリの写し、ローカルの `origin`、試しの鍵の一覧 | テストの方針 |
| 2.4 | 審査を実際に動かす確認(frontend のブランチ) | `claude -p` の会話 | 同上 | テストの方針 |
| 2.5 | 審査を実際に動かす確認(指摘が出る場合と、脆弱性の無い場合) | `claude -p` の会話 | 同上 | テストの方針 |
| 2.6 | 無い(D1-1-4) | | | |
| 2.8 | 定義の `tools` の限りと、審査を実際に動かす確認(注釈に指示を書いたブランチ) | `claude -p` の会話 | 同上 | vuln-reviewer の権限、テストの方針 |
| 2.9 | 無い(D1-1-4) | | | |
| 3.1 3.8 | `read-review.pl` のテスト、`vuln-review.sh` のテスト(`finish` の3つの答え)、`test-guard-vuln-review.sh` | シェルのテスト | 会話の記録の見本 | テストの方針 |
| 3.2 3.4 3.5 3.6 | `test-vuln-review-match.sh` | シェルのテスト | 一時の鍵と一覧 | テストの方針の単体テスト |
| 3.3 | 定義の文と、`read-review.pl` のテスト(依頼文が `start` の文と同じ) | シェルのテスト | 会話の記録の見本 | vuln-reviewer の役割、テストの方針 |
| 3.7 | `test-check-vuln-review.sh`、カナリアの6つ目の種類 | シェルのテスト、実際の PR | 偽の `gh` | テストの方針、create-canary-prs.sh |
| 4.1 | スキルの文と、審査を実際に動かす確認(指摘が出て記録ができない) | `claude -p` の会話 | リポジトリの写し | スキル vuln-review、テストの方針 |
| 4.2 | `vuln-review.sh` のテスト | シェルのテスト | 会話の記録の見本 | テストの方針の結合テスト |
| 4.3 4.4 | `test-accept-vuln-finding.sh`、`test-guard-vuln-review.sh`、審査を実際に動かす確認(`/vuln-accept`)。実際に動かす確認は、誰がどの会話で動かすかが無い(D1-1-1) | シェルのテスト、`claude -p` の会話 | 試しの鍵の一覧の `owner-` の行 | テストの方針 |
| 4.5 4.6 | `test-accept-vuln-finding.sh`(開発者の PC、知らない番号) | シェルのテスト | 一時の鍵と一覧 | テストの方針の結合テスト |
| 4.7 | `vuln-review.sh` のテスト(指すコードが変わった認めた指摘が残る) | シェルのテスト | 同上 | テストの方針の結合テスト |
| 4.8 | `vuln-review.sh` のテスト(3回続けて残ったあとの断りと `--again`) | シェルのテスト | 同上 | テストの方針の結合テスト |
| 5.1 5.3 5.4 5.7 | `test-check-vuln-review-before-push.sh`(7つの段、読み取れない形、PowerShell、CI の中、`gate-work.sh push`) | シェルのテスト | 一時のリポジトリ、偽の `gh` | テストの方針の結合テスト |
| 5.2 | 同じテスト(止めるときの文)と、審査を実際に動かす確認(尋ねずに審査を始める) | シェルのテスト、`claude -p` の会話 | 同上 | テストの方針 |
| 5.5 | `ship-it` の SKILL.md の文を読む | 文書 | 無し | ship-it |
| 5.6 | `vuln-review.sh` のテスト(`incomplete`) | シェルのテスト | 会話の記録の見本 | テストの方針の結合テスト |
| 6.1 6.3 6.4 6.5 | `test-check-vuln-review.sh`、マージのあとの確認(記録の無いときの赤) | シェルのテスト、実際の PR | 偽の `gh` | テストの方針 |
| 6.2 | マージのあとの確認(`attach` のあとの緑、main を取り込んだあとも緑)、claude-auto-fix の今あるテスト | 実際の PR、シェルのテスト | ruleset への登録 | テストの方針、移行 |
| 6.6 | CODEOWNERS と今ある検査(`.github/` の変更は所有者の承認まで止まる) | 今ある仕組み | 無し | allowed_signers、vuln-review.yaml の権限 |
| 6.7 | `test-rerun-vuln-review.sh`、マージのあとの確認。ワークフローの checkout の中身が足りない(D1-1-2) | シェルのテスト、実際の PR | 偽の `gh` | rerun-vuln-review.yaml |
| 7.1 7.2 7.5 | `test-notify-vuln-review.sh` | シェルのテスト | 偽の `gh` | テストの方針の結合テスト |
| 7.3 | `vuln-review.sh` のテスト(別の会話の審査中、3時間たった審査中) | シェルのテスト | 無し | テストの方針の結合テスト |
| 7.4 | `vuln-review.sh` のテスト(`--auto` の `remaining`、`attach`)、`test-rerun-vuln-review.sh` | シェルのテスト | 偽の `gh` | テストの方針の結合テスト |
| 7.6 | claude-auto-fix の今あるテスト(一覧の一致と外す検査) | シェルのテスト | `jq` | テストの方針の「今あるテスト」 |
| 8.1 8.2 8.3 | `test-check-vuln-review.sh`(出す文に指摘の言葉が無い)、`test-guard-vuln-review.sh`、記録の形(2行だけ) | シェルのテスト | 偽の `gh` | テストの方針、データの形 |
| 8.4 | 無い(D1-1-4) | | | |
| 9.1 9.2 | `setup.sh` のテスト。テストの方針に中身が無い(D1-1-3)。macOS の実機は確かめられないと本文が書いている | シェルのテスト(3つの環境) | `ssh-keygen` | テストの方針の「確かめられないこと」 |
| 9.3 | `test-check-vuln-review-before-push.sh`(4の段)、`vuln-review.sh` のテスト(`not-ready`) | シェルのテスト | 一時の鍵と一覧 | テストの方針の結合テスト |
| 9.4 9.5 | `test-vuln-review-match.sh`(一覧に無い鍵、一覧から外した鍵) | シェルのテスト | 一時の鍵と一覧 | テストの方針の単体テスト |
| 9.6 | 導入の PR の本文と `基盤構築手順.md` の文を読む | 文書 | 無し | 移行、手順書と決まりの文書 |
| 10.1 | 今ある監査のテストと、期待一覧を変える PR で流す3本のテスト | シェルのテスト | `jq` | required-checks.json |
| 10.2 10.3 | `test-check-canary-results.sh`、マージのあとの確認(仕組みを手で1回動かして6件を照合) | シェルのテスト、実際の PR | ruleset への登録 | テストの方針 |

### 申告

**1. 審査が済んだことを、補助役の会話の記録を読んで確かめる** — 部品 vuln-review.sh の「審査が済んだかの確認」、設計を見直すきっかけ

- Issue の記載: なし(「審査をせずに『審査を済ませた』と書いても通らない」という結果だけがある)
- 決めたこと: `finish` が、Claude Code が PC に書く補助役の会話の記録と `meta.json` を読み、補助役の種類、依頼文、読んだファイル、モデル、報告の形がそろったときだけ署名を作る
- 他にありえた選択肢: 補助役の終わりに動くフックで記録を作る。審査役に鍵を持たせて自分で署名させる。所有者が PR ごとに承認する
- 外れていた場合: 会話の記録の置き場所と形は Claude Code の公開の仕様ではない。Claude Code の更新で形が変わると、`finish` がすべて `incomplete` になり、アプリのコードを変える出荷が、直しの PR が入るまで全部止まる

**2. 審査したコードと今のコードが同じかを、アプリのコードだけの木の ID と、main の変更の足し引きで決める** — 処理の流れ「記録が今のコードに合うかの判定」、部品 vuln-review-match.sh

- Issue の記載: あり(「審査のあとにアプリのコードが変わると、もう一度審査するまで push もマージもできない」)。比べ方は書いていない
- 決めたこと: 審査した分かれ目 B0 と木 D に署名する。main を取り込んだあとは、`git merge-tree` で main の変更を戻した木と足した木の両方を比べる。取り込みが衝突したら「合わない」とする
- 他にありえた選択肢: コミットの SHA に署名する(main を取り込むたびに審査をやり直す)。差分の文字列のハッシュに署名する
- 外れていた場合: 分け方か版の箇所の消し方を1つ変えると、開いている PR の記録がすべて合わなくなる。同じファイルを main と PR の両方が変えた PR では、main が進むたびに審査のやり直しになる

**3. PC ごとに合い言葉の無い鍵を作り、所有者が認めた鍵の一覧を `.github/` に置く** — 部品 allowed_signers、setup.sh、安全の「鍵」

- Issue の記載: なし
- 決めたこと: PC ごとの ed25519 の鍵で署名し、`.github/vuln-review/allowed_signers` の行で PC を認める。名前が `owner-` で始まる PC だけが指摘を外せる。鍵が漏れたら行を消す
- 他にありえた選択肢: 所有者の鍵1つだけにする。GitHub の承認のレビューを記録にする。鍵に合い言葉を付ける
- 外れていた場合: 鍵のファイルを読める者は、審査をせずに合う記録を作れる。公開のリポジトリに、PC の名前と公開鍵が載る。所有者かどうかは PC の行の名前だけで決まるので、所有者の PC を使える人は指摘を外せる

**4. 必須の検査を1つ足し、ゲート設定を4か所変える** — プロジェクトの決まりの「所有者への提案」、移行

- Issue の記載: あり(マージを止めること)。どの設定を変えるかは書いていない
- 決めたこと: ruleset と期待一覧に `vuln-review` を足す。`settings.json` に4つのフックと `vuln-review.sh` の許可を足す。`size-check` の数えないフォルダを1つ足す。claude-auto-fix の直す対象から `vuln-review` の赤を外す
- 他にありえた選択肢: 今ある検査(escape-hatch など)の中に判定を入れる。`vuln-review` を承認を待つ検査(`approval_gated: true`)にする
- 外れていた場合: 導入のあと、開いている PR はすべて、main を1回取り込むまでマージできない。ruleset に足すのが遅れると、期待一覧との食い違いで週次の監査が赤になる

**5. 部品の版の箇所を消してから比べる** — 部品 vuln-review-app-tree.pl の「部品の版を書いた箇所の消し方」

- Issue の記載: なし(要件1の2と5で決めた)
- 決めたこと: `go.mod` の `go` と `toolchain` の行と `// indirect` の行と版、`package.json` と `pnpm-workspace.yaml` の `overrides` の版、`minimumReleaseAgeExclude` の要素、`Dockerfile.prod` の `FROM` の版と digest を消した中身で木を作る
- 他にありえた選択肢: 4つのファイルを丸ごとアプリのコードにする(Dependabot の PR がすべて審査を待つ)。4つのファイルを丸ごと外す(部品の差し替えが審査されない)
- 外れていた場合: 消す形に当たる行は、何を変えても審査を求められない。`// indirect` の行は、行ごと消すので、間接の部品の追加と削除は審査を求められない

**6. 調べられないときは止める。会話の始めの知らせだけは止めない** — 失敗したときの扱い、部品 check-vuln-review.sh、notify-vuln-review.sh

- Issue の記載: なし(要件5の4と6の5で決めた)
- 決めたこと: `origin/main` を取ってこられないときと判定の失敗では push を止める。検査は、PR を作ったときだけ90秒まで記録を待つ。指摘が3回続けて残ったら `start` が断る。会話の始めのフックは、GitHub を読めなければ何も出さない
- 他にありえた選択肢: 調べられないときは通して、検査だけで止める。待たずに赤にして、動かし直しのワークフローに任せる
- 外れていた場合: GitHub か通信が止まっている間、アプリのコードを変えたブランチを Claude は push できない。PR を作ってから `attach` までが90秒を超えると、検査がいったん赤になり、動かし直しのワークフローが緑にするまで待つ

**7. Dependabot の PR を、仕組みが作った PR に入れる** — 部品 notify-vuln-review.sh、スキル vuln-review

- Issue の記載: なし(requirements の審査で、design で決めると記録した)
- 決めたこと: 作成者が bot で、このリポジトリのブランチから出た PR を、仕組みが作った PR とする。Dependabot の PR で直しが要るときは、Dependabot のブランチに push せず、別の PR で先に直す
- 他にありえた選択肢: Dependabot の PR を外し、所有者が番号を挙げて頼んだときだけ審査する
- 外れていた場合: 版のほかの箇所を変えた Dependabot の PR が、会話の始めに自動で審査され、AI の使用量が増える

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 中 | テストの方針「審査を実際に動かす確認」、部品 guard-vuln-review.sh の「止める操作」 | 確認は、`claude -p` の会話で `/vuln-accept` を打って指摘が外れることを確かめると書く。一方、guard-vuln-review.sh は「`claude` を動かし `vuln-accept` を含むコマンド」を止める。research.md は、Claude が Bash で `claude -p "/<コマンド>"` を打つと人が打ったのと同じに扱われると書いている。この確認を、所有者が手で動かすのか、実装の Claude が動かすのかが書かれていない。実装の Claude が動かすなら、止めるフックが入った会話では止まり、入っていない会話では Claude が所有者の代わりに指摘を外せることになる。tasks でこの確認の「完了の確かめ方」を書けない | 5つの確認のそれぞれについて、誰がどこで動かすかを書く。`/vuln-accept` の確認は、所有者が自分の手で打つと書くか、フックのスクリプトを偽の入力で動かすシェルのテストだけで確かめると書く |
| D1-1-2 | 中 | 部品 rerun-vuln-review.yaml の「権限」と「呼び出し方」の1 | スクリプトは、手順の1で `check-vuln-review.sh` を動かす。`check-vuln-review.sh` は、分かれ目と木を作るので、全部の履歴と PR の head のコミットが要る。vuln-review.yaml の節には `fetch-depth: 0` と `refs/pull/<PR 番号>/head` の fetch が書いてあるが、このワークフローの節は「既定のブランチを checkout する」だけである。書いてあるとおりに作ると、判定が終了コード2で終わる。手順の1は「失敗したら、何もせずに成功で終わる」なので、ジョブは緑のまま、検査は動かし直されない。偽の `gh` を使うシェルのテストでは見つからず、main に入れたあとの確認で初めて分かる | このワークフローの節にも、`fetch-depth: 0` と `persist-credentials: false` と PR の head の fetch を書く。手順の1で、記録が合わないときと、調べられなかったときを分け、調べられなかったときはジョブを失敗にする |
| D1-1-3 | 低 | ファイルの構成「`.claude/scripts/vuln-review/tests/`: 上の4つのテスト」、テストの方針 | ファイルの構成は、`vuln-review.sh` `setup.sh` `lib.sh` `read-review.pl` の4つのテストを置くと書く。テストの方針には、`read-review.pl` のテストと `vuln-review.sh` のテストの中身だけがあり、`setup.sh` と `lib.sh` のテストで何を確かめるかが無い。要件9の1と2(もう一度動かしても鍵を作り直さない、道具が足りないときの終わり方)の確かめ方が決まらない | テストの方針に、`setup.sh` のテストで確かめる場合(初めての準備、2回目、道具が足りないとき、名前の形が違うとき)と、`lib.sh` の登録の確認の4つの結果を足す |
| D1-1-4 | 低 | テストの方針 | 要件2の6(PR が変えていないコードの指摘)、要件2の9(API にも画面にも当たらない変更)、要件8の4(直したコミットと PR に新しい動きだけを書く)は、審査役の定義とスキルの文で満たすと書いてあるが、確かめる場面がテストの方針に無い | 確かめないなら、「確かめられないこと」に、この3つは定義とスキルの文を読んで確かめると書く。確かめるなら、「審査を実際に動かす確認」に場面を足す |
| D1-1-5 | 低 | ファイルの構成「Claude が変えるファイル」、部品 claude-auto-fix | `fixable_red_checks` が外す検査が1つ増える。`.github/scripts/claude-auto-fix-dispatch.sh` の583行、587行、661行、665行は、外す検査を「直しても緑にならない5つの検査」と書いている。このファイルは「Claude が変えるファイル」に無い | `claude-auto-fix-dispatch.sh` の文の直しを、変えるファイルに足す。`fixable_red_checks` を呼ぶほかのスクリプトの注釈も、同じ数を書いていないかを実装で調べると書く |
| D1-1-6 | 低 | 部品 vuln-review-app-tree.pl の「アプリのコードの分け方」 | `docker/backend/Dockerfile.prod.dockerignore` は今のリポジトリに無い。組み立ての文脈は `backend` で、今使われている除外のファイルは `backend/.dockerignore` である。あとで置かれたときのための行なら、そう読めるように書いたほうがよい。また、`backend/Makefile` は、外すファイルの一覧に無いので、アプリのコードになる。`oapi-codegen.yaml` と `sqlc.yaml` は残る理由が書いてあるが、`Makefile` は書かれていない | `Dockerfile.prod.dockerignore` は今は無く、置かれたときのための行だと書く。`Makefile` を、アプリのコードに残るファイルの文に足す |
| D1-1-7 | 低 | 部品 vuln-review.yaml の「いつ動くか」 | 検査は `opened` `synchronize` `reopened` で動く。ほかのブランチに向けて作った PR の向き先を、あとから main に変えたとき(`edited`)は検査が動かない。必須の検査の結果が無いのでマージはされないが、PR は、コミットを足すまで待ったままになる | 待ったままになることと、コミットを足すか PR を開き直せば動くことを、「失敗したときの扱い」か `監査手順.md` に足す内容に書く。または、向き先の変更でも動くようにする |

### 前の段階への指摘

無し。

requirements の記録で design に書くと決めた3件(R1-1-4 Dependabot の PR の入れ先、R1-2-2 要件7の5の場面で準備が足りないときの扱い、R2-1-1 `terraform/CLAUDE.md` に入れない命令)は、design の本文にそのとおり書かれていた。

- 往復: 1回目 / 高0 中2 低5

## サイクル1 往復2(2026-12-15)

### 審査の範囲

範囲: 差分

差分のファイル(`app-code-security-review-gate__design.round2.diff`)を初めから終わりまで読んだ。差分の行はすべて審査した。主語を足しただけの行と、言い回しを直しただけの行は、意味が前と変わっていないことを確かめた。

- design.md 部品 vuln-review.yaml と check-vuln-review.sh の「権限」と「失敗したとき」: PR の head を取る役が、ワークフローから `check-vuln-review.sh` に移り、終了コードが1と2に分かれた。同じスクリプトを呼ぶ rerun-vuln-review.sh の手順と合うかを見た
- design.md 部品 rerun-vuln-review.yaml と rerun-vuln-review.sh の「権限」「呼び出し方」「失敗したとき」: D1-1-2 の直しの本体である。checkout の中身と、終了コードごとの動きが、節の中と vuln-review.yaml の節とで合うかを見た
- design.md テストの方針の `test-check-vuln-review.sh` と `test-rerun-vuln-review.sh` の行: 終了コードを分けた動きを確かめる場合があるかを見た(D1-2-1)
- design.md テストの方針「審査を実際に動かす確認」「`/vuln-accept` の確認」と、部品 guard-vuln-review.sh の「止める操作」の表と止めない操作の文、部品 vuln-accept と accept-vuln-finding.sh: D1-1-1 の直しで、確かめる人と道具が変わった。新しい確かめ方が、guard が止める操作に当たらないかを見た
- requirements.md 要件4の3と4、要件6の4と5と7: 上の2つの直しが確かめ方を変えた受入基準である
- design.md 部品 vuln-review-app-tree.pl の「アプリのコードの分け方」と、要件1の1から3: `Dockerfile.prod.dockerignore` と `backend/Makefile` の文が足された。足した文が実ファイルと合うかを見た
- design.md 処理の流れ「会話の Claude が自分のブランチを出荷するとき」と部品 ship-it、要件5の5: 「push の前に `attach` を呼ぶ」の文が、処理の流れから消え、理由の文が ship-it の節に足された。順番(コミット、審査、`attach`、push)が ship-it の節に残っていることを確かめた
- design.md 部品 vuln-review.sh の「状態の持ち方」と `finish` の `incomplete`、データの形の `targets/<対象>.json` と回数の文: 言い回しが変わった。回数の数え方と審査中の扱いが、データの形の節と合うことを確かめた
- design.md 安全「審査をせずに記録を作ること」と guard-vuln-review.sh の表: 止める対象の呼び名が変わった。表の2行目(PC の審査のフォルダ、補助役の会話の記録)と合うことを確かめた
- 影響を受けないと判断した箇所: 全体の構成、データの形の記録の形、性能、移行。差分の語(`fetch-depth`、終了コード、`vuln-accept`、`Makefile`、`dockerignore`、`CAF_CHECK_WORKFLOWS`)で検索して、当たる文が無かった

### 実ファイルで確かめた文

- 分け方「`Dockerfile.prod.dockerignore` は今は無く」: `docker/backend/` のファイルは `Dockerfile` と `Dockerfile.prod` の2つだけである / 合っていた
- 分け方「`backend/Makefile` も、コードの生成のコマンドを持つ」: `backend/Makefile` 34-39行(`generate` が `go tool oapi-codegen` と `go tool sqlc generate` を動かす)、42-59行(`generate-check`)/ 合っていた
- 消し方「pnpm-workspace.yaml の `overrides` の行の、`1.2.3` `^1.2.3` `~1.2.3` の形の版」: `frontend/pnpm-workspace.yaml` 24-30行(値は `"^6.15.2"` と `"^11.0.1"`)/ 合っていた
- 部品「`CAF_CHECK_WORKFLOWS` に並ぶワークフローは今は8つ」「`fixable_red_checks` は、`dependency-review` と承認を待つ検査を外している」: `.github/scripts/lib-claude-auto-fix.sh` 247行(8つの名前)、216行 / 合っていた
- 部品 rerun-vuln-review.yaml「`rerun-failed-jobs`」(今あるワークフローと同じやり方): `.github/workflows/rerun-approval-gated-checks.yaml` 169-186行(`gh api -X POST …/actions/runs/<id>/rerun-failed-jobs`)/ 合っていた
- 部品 vuln-accept「`UserPromptExpansion`。matcher は `vuln-accept`」(今ある登録と同じ形): `.claude/settings.json` 305-316行(matcher はスキルの名前を `|` でつないだ形)/ 合っていた
- プロジェクトの決まり「リポジトリは公開のリポジトリ」(`persist-credentials: false` のまま `check-vuln-review.sh` が `refs/pull/<PR 番号>/head` を fetch する前提): リポジトリのファイルでは確かめられない。Issue 1166 の「調べた事実」と往復1の記録は、公開のリポジトリとして扱っている

### 受入基準ごとの確かめ方

差分で確かめ方が変わった受入基準だけを書く。「シェルのテスト」の動かす場所と要るものは、往復1と同じである。

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 1.2 1.3 | `test-vuln-review-app-tree.sh`(分け方の一覧の項目ごとのファイル、今のファイルの一覧の見本) | シェルのテスト | 一時のリポジトリ。`backend/Makefile` は今あるファイルなので見本に入る | テストの方針の単体テスト |
| 4.3 | `test-accept-vuln-finding.sh`(フックの入力の JSON を `accept-vuln-finding.sh` に渡す)。コマンドからフックが動くことは、マージのあとに所有者が初めて `/vuln-accept` を使うときに確かめる(申告8) | シェルのテスト、所有者の PC の会話 | 一時の鍵と、`owner-` の行のある一覧。テストは `tests/` の下にあるので、guard-vuln-review.sh は止めない | テストの方針の「`/vuln-accept` の確認」、guard-vuln-review.sh の止めない操作の文 |
| 4.4 | `test-guard-vuln-review.sh`(止める操作の表の行ごと)と、審査を実際に動かす確認(Claude に外すよう頼んでも外れない)。実装をする Claude が `claude -p` で動かす | シェルのテスト、`claude -p` の会話 | リポジトリの写し、ローカルの `origin`、試しの鍵の一覧。`claude -p` に渡す文に `vuln-accept` の文字を入れなければ、guard は止めない | テストの方針の「審査を実際に動かす確認」 |
| 5.5 | `ship-it` の SKILL.md の文を読む | 文書 | 無し | ship-it(コミット、審査、`attach`、push の順) |
| 6.4 6.5 | `test-check-vuln-review.sh`(4つの判定の答え、GitHub の読み取りの失敗、出す文)。終了コードは、記録が無いか合わないときは1、調べられなかったときは2 | シェルのテスト | 偽の `gh` | vuln-review.yaml と check-vuln-review.sh の「失敗したとき」 |
| 6.7 7.4 | `test-rerun-vuln-review.sh`(にせの記録で動かし直さない、head が変わったときの中止)、マージのあとの確認(`attach` のあとの緑)。調べられなかったときにジョブを失敗にする場合は、名前が挙がっていない(D1-2-1) | シェルのテスト、実際の PR | 偽の `gh`。ワークフローは main を `fetch-depth: 0` で checkout し、PR の head はスクリプトが fetch する | rerun-vuln-review.yaml の「権限」「呼び出し方」 |
| 4.8 7.3 | `vuln-review.sh` のテスト(3回続いたあとの断りと `--again`、別の会話の審査中、3時間たっても審査中のまま) | シェルのテスト | 一時の鍵と一覧 | テストの方針の結合テスト |
| 9.1 | `setup.sh` のテスト(2回目は鍵を作り直さず、同じ1行を出す)。中身は tasks で書くと記録済み(D1-1-3) | シェルのテスト | `ssh-keygen` | setup.sh と lib.sh |

### 申告

往復1の申告の1から7は変わらない。差分で足された決定を1件足す。

**8. 所有者が `/vuln-accept` を打ったときにフックが動くことを、マージの前に確かめない** — テストの方針の「`/vuln-accept` の確認」

- Issue の記載: あり(「Claude が誤りだと考えた指摘は、所有者が会話で認めたときだけ外れる」)。確かめ方は書いていない
- 決めたこと: 実装をする Claude は `/vuln-accept` を打つ会話を動かさない。指摘が外れて記録ができることは、シェルのテストが、フックの入力の JSON をスクリプトに渡して確かめる。コマンドを打ったときに Claude Code がフックを呼ぶことは、マージのあとに、所有者が初めて `/vuln-accept` を使うときに確かめる
- 他にありえた選択肢: マージの前に、所有者が、試しの鍵の一覧を入れたリポジトリの写しの会話で `/vuln-accept` を1回打って確かめる
- 外れていた場合: `settings.json` の登録か matcher が合っていないと、所有者が初めて誤りの指摘を外そうとしたときに外れず、その PR の出荷が、直しの PR(`.claude/` だけの変更)が main に入るまで止まる。指摘が勝手に外れる向きの失敗にはならない

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 低 | テストの方針の `test-check-vuln-review.sh` と `test-rerun-vuln-review.sh` の行、部品 rerun-vuln-review.sh の「呼び出し方」の1 | 往復1の D1-1-2 の直しで、`rerun-vuln-review.sh` は、`check-vuln-review.sh` の終了コードが1なら何もせずに成功で終わり、2ならジョブを失敗にすると決まった。テストの方針の行は「4つの判定の答えと GitHub の読み取りの失敗」を2つのテストにまとめて書いていて、`test-rerun-vuln-review.sh` が、終了コード2でジョブを失敗にする場合を確かめるかが読み取れない | tasks で、`test-rerun-vuln-review.sh` の場合に「`check-vuln-review.sh` が終了コード2で終わったときに、`rerun-vuln-review.sh` が0でない終了コードで終わる」を足す |

往復1の指摘の直しは、次のとおり確かめた。

- D1-1-1: テストの方針に、審査を実際に動かす確認を実装をする Claude が動かすことと、`/vuln-accept` を打つ会話を Claude が動かさないことが書かれた。新しい確かめ方は、guard-vuln-review.sh が止める操作に当たらない。直っている
- D1-1-2: rerun-vuln-review.yaml の節に `fetch-depth: 0` と `persist-credentials: false` が書かれ、PR の head を `check-vuln-review.sh` が取ることが vuln-review.yaml の節に書かれた。終了コードが1と2に分かれ、調べられなかったときはジョブが失敗になる。2つの節の間に食い違いは無い。直っている
- D1-1-6: `Dockerfile.prod.dockerignore` が今は無いことと、`backend/Makefile` がアプリのコードに残ることが書かれ、どちらも実ファイルと合っていた。直っている

### 前の段階への指摘

無し。

requirements の記録で design に書くと決めた3件(R1-1-4、R1-2-2、R2-1-1)に当たる design の文は、差分で意味が変わっていない(R1-2-2 に当たる文は、主語の「Claude は」が足されただけである)。

- 往復: 2回で収束 / 未解決: 0件
