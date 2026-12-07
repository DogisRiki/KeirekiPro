# 調べたこと

この控えは、2026-12-06 に、ブランチ refactor/frontend-modernization の作業フォルダと、外部の資料を読んで書いた。

## 今あるものについて確かめた文

- requirements.md はじめに「今の frontend には、次の4種類の回り道がある」「5つの部品を書き換える5つのファイル」「版の上書き: … 今は9つある」: frontend/pnpm-workspace.yaml 24-40行、46-51行
- requirements.md はじめに「テストのときの読み込み方の設定」: frontend/vite.config.ts 80-87行
- requirements.md はじめに「コードの中の回り道」: frontend/src/features/auth/components/TwoFactorForm.tsx 5-11行
- requirements.md 範囲「開発環境の Node.js の版を変える PR と、`frontend/pnpm-workspace.yaml` を変える PR は、今の検査 dependency-gate が見つけ」: .github/scripts/check-dependency-additions.sh 15-18行
- requirements.md 要件1の1「`frontend/src/config/paths.ts` に書かれた19の行き先」: frontend/src/config/paths.ts 4-32行
- requirements.md 要件1の2「画面がブラウザの Cookie `XSRF-TOKEN` の値を写して付けるヘッダ `X-XSRF-TOKEN`」「同じ Cookie」: frontend/src/lib/protectedApiClient.ts 13行、24-33行、frontend/src/lib/publicApiClient.ts 9行
- requirements.md 要件1の2「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダと、… Origin と、名前が Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」: backend の生成していない Go のファイルを `Header.Get(` と `.Header[` と `r.Cookie(` で探した結果。backend/internal/httpapi/middleware/cors.go 36-67行、backend/internal/httpapi/middleware/csrf.go 32-35行、backend/internal/httpapi/users.go 93行(backend/internal/auth/oidccallback.go 335行は外部の認証の答えのヘッダで、画面の要求ではない)
- requirements.md 要件1の3「トークンを取り直す要求を1回送り」「取り直せなかったときは、画面は、ログアウトの状態にし、ログインの画面に移り」: frontend/src/lib/protectedApiClient.ts 38-55行
- requirements.md 要件1の3「ログインセッションの有効期限が切れました。もう一度ログインしてください。」: frontend/src/config/messages.ts 5行
- requirements.md 要件1の4 の6つの箇条: frontend/src/lib/axiosInterceptors.ts 12行、21-23行、29-32行、35-58行、61-64行、67-69行、72-75行
- requirements.md 要件1の5「Content-Disposition から取る」「`resume_backup.json`、`resume.pdf`、`resume.md`」: frontend/src/features/resume/hooks/useBackupResume.ts 7行、21行、24行、frontend/src/features/resume/hooks/useExportResume.ts 8行、23行、26行、frontend/src/features/resume/hooks/useResumePdfPreview.ts 16行、83行、85行
- requirements.md 要件1の6 の6つの箇条: frontend/src/features/auth/components/TwoFactorForm.tsx 40-59行、73行、79-84行
- requirements.md 要件1の7「測定の ID が設定されているときだけ」「問い合わせの文字列と、`#` のあとの文字列を送らない」: frontend/src/hooks/useGoogleAnalytics.tsx 11-20行
- requirements.md 要件2 理由「今の frontend は、Node.js の 24 で組み立てている」: docker/frontend/Dockerfile 1行、3行、.github/actions/frontend-setup/action.yml 18行
- requirements.md 要件2 理由「本番で動く部品の脆弱性の警告に限って、直した版を公開から72時間待たずに入れられ、直す PR を急ぎとして扱う」: .github/scripts/cooldown-match-alerts.sh 11行、75-84行、.github/scripts/frontend-vuln-fix.sh 38行
- requirements.md 要件2の2「今の 11」: frontend/package.json 5行
- requirements.md 要件2の3「公開から72時間が経っていない版の部品を入れない設定」「部品の中のプログラムを動かさない設定」: frontend/pnpm-workspace.yaml 22行、53-55行
- requirements.md 要件4 理由「今の5つの部品の差分ファイルは、すべて ESLint とその追加の決まりのためのもの」: frontend/pnpm-workspace.yaml 46-51行
- requirements.md 要件4の2 の9つの箇条と、要件4の3 の3つの集まり: frontend/eslint.config.js 32-44行、63-110行、127-138行、141行から最後まで
- requirements.md 要件6 の部品の一覧(残す、使っていないので消す、消して自前で作る): frontend/package.json 21-47行、49-87行
- requirements.md 要件6の1「dayjs はその1つ」: frontend/src/providers/AppProvider.tsx 9-10行、49行(MUI X の日付の部品に dayjs の橋渡しを渡している)
- requirements.md 要件6の3「GitHub と Google の2つの記号だけを使っている」: frontend/src/features/auth/components/LoginForm.tsx 7-8行、frontend/src/features/user/components/AuthProviderField.tsx 4-5行
- requirements.md 要件6の3「色の濃さと明るさを選ぶ四角と、色合いを選ぶ帯」: frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 30行、271行(react-colorful の HexColorPicker)
- requirements.md 要件6の3「画面の色の設定とログインの状態」を保存している名前: frontend/src/stores/themeStore.ts 14行、21行、frontend/src/stores/userAuthStore.ts 19行、36行
- requirements.md 要件6の2「2つとも、画面のコードがどこからも読み込んでいない」: frontend/src の下を `@dnd-kit` と `mui-file-input` で探し、読み込みが0件だった
- requirements.md 要件6の3「axios が頼る別の部品のために、版の上書きを1つ置いている」: frontend/pnpm-workspace.yaml 24-40行の follow-redirects の行、frontend/pnpm-lock.yaml の follow-redirects を axios が求める行(5440-5459行のあたり)
- requirements.md 要件8の1「文で 79%、分かれ道で 59%、関数で 80%、行で 80%」: frontend/vite.config.ts 93-98行
- requirements.md 要件11の1 の4つの文書の道具の名前: frontend/CLAUDE.md 3-4行、31行、33行、44-46行、54-61行、63行、.kiro/steering/tech.md 8-9行、18行、45-50行、59-61行、84行、86行、README.md 117行、124行、168-185行、413-414行、doc/インフラ設計/Github Actions設計/ワークフロー設計.md 163-165行
- requirements.md 要件12の3「CI の道具の版を上げるワークフローが、開発者のコンテナと CI の Node.js の版を、同じ版にそろえて上げる」「Dependabot は、開発者のコンテナの Node.js の版を上げず」: .github/dependabot.yml 119-121行、128-129行、.github/ci-tool-versions.json 4-19行、.github/scripts/ci-tool-version-update.sh 122-136行
- requirements.md 要件12の5「今の説明は、Dependabot が pnpm の 11 をまだ試しの段階で支えていることと、… 脆弱性の警告が出なくなることを書いている」: .github/dependabot.yml 37-42行
- requirements.md 要件1の2「失敗した要求を自分から送り直さない」「backend の答えを待つ時間に上限を設けない」: frontend/src/lib/baseApiClient.ts 7-10行(時間の上限の設定が無い)、frontend/src/lib/queryConfig.ts 9行
- requirements.md 要件1の7「トークンを `:token` の文字列に置き換えたパス `/password/reset/:token` を送る」: frontend/src/utils/analyticsUtils.ts 10-15行、frontend/src/config/paths.ts 10行
- requirements.md 要件1の8「今の単体のテストは、要求を送る部品を差し替えて、部品の呼び方を確かめている」: frontend/src の下で `vi.mock("@/lib"` を書いたテストのファイルが65個ある。例は frontend/src/features/resume/hooks/__tests__/useBackupResume.test.ts 15-17行
- requirements.md 要件4の4「ESLint、typescript-eslint、React、読み込み、React のフックのそれぞれの推奨の決まりの集まりと、改行を LF にそろえる決まり」: frontend/eslint.config.js 24行、32-44行、66行
- requirements.md 要件8の4「2段階認証の入力欄の部品の中身を取り出す書き方だけを確かめていたテストの場合」: frontend/src/features/auth/components/__tests__/TwoFactorForm.test.tsx 4-9行
- requirements.md 要件9の2「自動の直しの Claude に渡す文 `.github/claude-auto-fix/prompt.md` の、変えてはいけないファイルの一覧」: .github/claude-auto-fix/prompt.md 11-16行
- requirements.md 要件11の5 の4つの箇条: .kiro/steering/structure.md 10行、60行、63行、REVIEW.md 9行、17行、.kiro/settings/templates/specs/design.md 47行、51行、docker/frontend/.devcontainer/devcontainer.json 11-14行、.github/claude-auto-fix/prompt.md 13行
- design.md 全体の構成「開発者のコンテナは pnpm を Corepack で入れている」: docker/frontend/Dockerfile 1行、3行
- design.md 全体の構成「CI は pnpm の版を `packageManager` から読む」「Node.js の版を action の中に書いている」: .github/actions/frontend-setup/action.yml 9-12行、15-18行、26-29行
- design.md 全体の構成「Node.js の版を CI の道具の版の表で、開発者のコンテナと CI の3つのワークフローにそろえている」「主の版が違うと版の更新のワークフローが失敗する」: .github/ci-tool-versions.json 4-19行、.github/scripts/ci-tool-version-update.sh 122-150行
- design.md 全体の構成「開発者のコンテナの frontend のサービスは、`VITEST_MAX_WORKERS` を 8 にしている」: compose.yaml 70-92行、81行
- design.md 全体の構成「品質チェックの1回きりのコンテナは、部品の版の一覧が変わったときに `pnpm install --frozen-lockfile` を打つ」「同時に走らせる数で `VITEST_MAX_WORKERS` を割る」: .claude/scripts/parallel/run-check.sh 56-82行、213-219行、229行
- design.md 部品 apiClient「要求を送る3つの部品は、どれも Content-Type に application/json を既定で付ける」「ログインが要る要求の部品は、Cookie を送る」: frontend/src/lib/baseApiClient.ts 7-10行、frontend/src/lib/protectedApiClient.ts 11-14行、19行、frontend/src/lib/publicApiClient.ts 9行
- design.md 部品 apiClient「CSRF の対策のヘッダは、宛先が API の URL で始まるときに付ける」: frontend/src/lib/protectedApiClient.ts 24-33行
- design.md 部品 apiClient「エラーの答えの扱いの順番」: frontend/src/lib/axiosInterceptors.ts 12行、21-23行、29-32行、35-58行、61-64行、67-69行、72-75行
- design.md 部品 apiClient「起動のときの利用者の情報の取得は、トークンを取り直さない」: frontend/src/routes/AppLoader.tsx 10行
- design.md 部品 apiClient「API を呼ぶ関数の外で要求の部品を直接呼ぶのは3か所」: frontend/src/hooks/useGetUserInfo.ts 11行、frontend/src/hooks/useLogout.ts 17行、frontend/src/routes/AppLoader.tsx 10行
- design.md 部品 apiClient「書き出しは Accept に `application/pdf, application/json` か `text/markdown, application/json` を付け、答えを Blob で受ける」「設定を付けた書き出しは取り消しの合図を渡す」: frontend/src/features/resume/api/exportResume.ts 54-80行
- design.md 部品 apiClient「利用者の情報の更新は、値がある項目だけを FormData に入れて PUT で送る」: frontend/src/features/user/api/updateUserInfo.ts 19-30行
- design.md 部品 apiClient「取り消しかどうかを axios の関数で調べている」: frontend/src/features/resume/hooks/useResumePdfPreview.ts 150行、233行、frontend/src/features/resume/utils/notFoundError.ts 13行、21行
- design.md データの形「API の機能のまとまりの名前は auth、users、resumes、masters」「利用者の情報の更新は multipart/form-data で、画像の部分の種類は image/jpeg、image/png、image/gif」「CSRF の対策のヘッダは `/api/auth/` の下と GET、HEAD、OPTIONS のほかで要る」: backend/api/openapi.yaml 96-1334行の tags の行、465-507行、1411-1429行
- design.md データの形「設定を付けずに書き出す要求の Accept の決まり」: backend/api/openapi.yaml 791-838行
- design.md 部品 apiClient と API の関数の一覧「機能のまとまりの下の API の関数は45個」: frontend/src/features/auth/api、frontend/src/features/resume/api、frontend/src/features/user/api の下のファイルの数
- design.md 部品 store「保存する名前は `theme-storage` と `auth-storage`」「保存しない状態は、エラーの文、通知、離れる前の確認、経歴書の編集中の状態」: frontend/src/stores/themeStore.ts 14行、21行、frontend/src/stores/userAuthStore.ts 19行、36行、frontend/src/stores/errorMessageStore.ts、frontend/src/stores/notificationStore.ts、frontend/src/stores/leaveGuardStore.ts、frontend/src/features/resume/stores/resumeStore.ts
- design.md 消す部品の動きの一覧「2段階認証の入力欄の枠の大きさと間隔」「数字のキーボードと番号の候補」: frontend/src/features/auth/components/TwoFactorForm.tsx 40-59行、73行、79-84行
- design.md 消す部品の動きの一覧「戻しの欄は JSON だけを受け付け、知らせの文を出す」: frontend/src/features/resume/components/backup/RestoreSection.tsx
- design.md 消す部品の動きの一覧「色を選ぶ欄の大きさ」: frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 30行、271行
- design.md 消す部品の動きの一覧「入力が止まるまで待つ時間は、検索が500ミリ秒、自動の保存が5000ミリ秒、PDF のプレビューが500ミリ秒」: frontend/src/features/resume/components/resume-list/ResumeListContainer.tsx、frontend/src/features/resume/hooks/useAutoSave.ts、frontend/src/features/resume/hooks/useResumePdfPreview.ts
- design.md 消す部品の動きの一覧「画面の移動を送るのは、ログインが要る画面の枠と、ログインが要らない画面の枠だけ」: frontend/src/components/layouts/ProtectedLayout.tsx 40行、frontend/src/components/layouts/PublicLayout.tsx 19行、frontend/src/hooks/useGoogleAnalytics.tsx 11-20行
- design.md 消す部品の動きの一覧「エラーを受け止めたときの画面」: frontend/src/providers/AppProvider.tsx、frontend/src/components/errors/ErrorFallback.tsx
- design.md 公式の文書が勧める書き方の一覧「forwardRef を使う3か所」: frontend/src/components/ui/TextField.tsx 8行、frontend/src/features/resume/components/resume/BottomMenu.tsx 48行、frontend/src/components/errors/ErrorBunner.tsx 7行
- design.md 公式の文書が勧める書き方の一覧「列挙の型 `enum UserState`」: frontend/src/features/user/types/userState.ts 4行
- design.md 公式の文書が勧める書き方の一覧「MUI の入力欄に `inputProps` を渡している」: frontend/src/features/auth/components/TwoFactorForm.tsx 46行
- design.md 公式の文書が勧める書き方の一覧「型のチェックの設定は、target が ES2020 と ES2022 で、verbatimModuleSyntax と erasableSyntaxOnly が無い」「Vite の型を3重斜線の参照で読み込む」: frontend/tsconfig.app.json、frontend/tsconfig.node.json、frontend/src/vite-env.d.ts
- design.md 公式の文書が勧める書き方の一覧「Vite の設定は、テストの設定の型を自分で足し、組み立ての分け方を manualChunks で書く」: frontend/vite.config.ts 10行、38-55行、71-100行
- design.md 公式の文書が勧める書き方の一覧「React を既定の名前で読み込む3つのファイル」: frontend/src/components/errors/ErrorBunner.tsx、frontend/src/features/resume/components/resume/BottomMenu.tsx、frontend/src/features/resume/utils/index.ts
- design.md 品質の決まり「Stryker は、Vitest で流し、80 と 60 を閾値にする」: frontend/stryker.config.json
- design.md 品質の決まり「knip は、ESLint の設定のファイルを入口に入れている」: frontend/knip.json
- design.md テストの方針「E2E のテストは `pnpm run preview` を 4173 番で動かす」「E2E のテストのファイルは2つ」: frontend/playwright.config.ts、frontend/e2e/smoke.spec.ts 1-15行、frontend/e2e/email-verification.spec.ts
- design.md テストの方針「テストの準備のファイルは jest-dom を読み込み、環境の値を差し替える」: frontend/vitest-setup.ts
- design.md すぐ直せる不具合「読み込みの決まりの型の場所の指定が、機能のまとまりではなく providers を指している」「使わない全体の名前 `myCustomGlobal`」: frontend/eslint.config.js 117行、353-356行
- design.md すぐ直せる不具合「frontend の .gitignore に Stryker の作業のフォルダと Vitest の記録のフォルダが無い」: frontend/.gitignore
- design.md すぐ直せる不具合「どこからも読み込まれていない並べ替えの記号の部品」: frontend/src/components/dnd/DraggableIcon.tsx
- design.md 移行「CI の品質チェックの lint の手順の名前は Run ESLint」「E2E のテスト」: .github/workflows/ci.yaml 42-55行、185-233行、204-205行、235-266行
- design.md 移行「knip の検査」「割合を集めるスクリプトは `thresholds: {` の形を読む」「週1回の報告」「試しの PR の文」: .github/workflows/guardrails.yaml 409-419行、.github/scripts/collect-coverage.sh 95-102行、.github/workflows/mutation-report.yaml 101行、108-109行、.github/scripts/create-canary-prs.sh 9行、96行
- design.md 移行「検査を外す注釈を探すスクリプト」「設定のファイルの一覧」: .github/scripts/check-escape-hatches.sh 150-155行、207-226行、323-326行、.github/CODEOWNERS 25-56行、.claude/settings.json 76-79行、.github/claude-auto-fix/prompt.md 11-16行
- design.md 移行「脆弱性を直すスクリプトが流す frontend の検査」: .github/scripts/frontend-vuln-fix.sh 24-26行
- design.md 道具の名前を書いたファイルの一覧: リポジトリを `git grep` で eslint、prettier、axios、zustand、ESLint、Prettier の名前で探した結果(frontend/src、frontend/pnpm-lock.yaml、.kiro/specs、backend、frontend/patches を除く)
- design.md 開発者のエディタの設定「拡張と保存のときの設定」: docker/frontend/.devcontainer/devcontainer.json 11-18行、31-39行、55行
- design.md 全体の構成「組み立ての起点はリポジトリの最上位」「Dockerfile は、`frontend/package.json` を組み立ての中に写し」: compose.yaml 71-75行、docker/frontend/Dockerfile 1-8行
- design.md 全体の構成「pnpm を入れる action が `frontend/package.json` の `packageManager` から版を読む」「欄 `packageManager`」: frontend/package.json 5行、.github/actions/frontend-setup/action.yml
- design.md テストの方針「CI の成果物」「Playwright の報告」: frontend/playwright.config.ts 10-23行、.github/workflows/ci.yaml 235-266行
- design.md 部品 lint の決まりの見本「見本は `src/` の外にあるので、コマンド `lint`、`format`、`typecheck` と knip の対象に入らない」: frontend/package.json のコマンドの行、frontend/vite.config.ts 75行、frontend/knip.json、frontend/tsconfig.app.json
- design.md ファイルの構成「版の上書き9つと差分ファイル5つ」: frontend/pnpm-workspace.yaml
- design.md ファイルの構成「frontend のコンテナは `./frontend` を `/home/node/app` につなぐだけ」「品質チェックの1回きりのコンテナも、その作業フォルダの `compose.yaml` の frontend のサービスで動く」: compose.yaml 84-90行、.claude/scripts/parallel/run-check.sh 46行、229行
- design.md ファイルの構成「LoginContainer.tsx は `AxiosError` の `response.status` と `response.data.kind` で 409 を読む」「今の 409 のテスト」: frontend/src/features/auth/components/LoginContainer.tsx 10行、24-30行、frontend/src/features/auth/components/__tests__/LoginContainer.test.tsx 75行、88行、127行
- design.md 実行環境と変えるワークフローとスクリプトの一覧「Node.js の版を書いているのは3つのファイルと Dockerfile」「`.github/ci-tool-versions.json` は版の値を持たない」: .github/ci-tool-versions.json 4-19行、.github/actions/frontend-setup/action.yml 18行、.github/workflows/claude-auto-fix-target.yaml 329行、.github/workflows/frontend-vuln-fix.yaml 38行
- design.md 部品 orval「バックアップの要求の Accept は `application/json` で、答えを Blob で受ける」: frontend/src/features/resume/api/backupResume.ts 9-15行
- design.md 安全「CI の E2E のテストは本番の設定で組み立てる」「測定の ID は `frontend/.env.production` の値」: .github/workflows/ci.yaml 254-258行、frontend/.env.production 5行
- design.md 部品 TypeScript「`@types/node` は今の `frontend/package.json` に無い」「`tsconfig.node.json` の `include` は `vite.config.ts` だけ」: frontend/package.json 21-87行、frontend/tsconfig.node.json、frontend/tsconfig.app.json
- design.md テストの道具「knip の対象は `src/**/*.{ts,tsx}`」: frontend/knip.json 4行
- design.md テストの方針「Dependabot が frontend の部品の版を上げる PR を週1回作っている」: .github/dependabot.yml 46-56行、`gh pr list --author app/dependabot` で見た #1102、#1074、#1018
- design.md 変わる動きの一覧「今は、取り直しの間に別の要求が 401 を返したとき、その要求を送り直さずに失敗させる」: frontend/src/lib/protectedApiClient.ts 53-55行(`statusCodes` だけを渡し、`deduplicateRefresh` を変えていない)、frontend/pnpm-lock.yaml 1880行(axios-auth-refresh@5.0.2)。配っているコードの確かめは、外部の資料で確かめたことの節に書いた
- design.md テストの方針「5つ目の PR は `dependencies` の axios と axios-auth-refresh を消す」: frontend/package.json 20行(`dependencies`)、32-33行(`axios`、`axios-auth-refresh`)、49行(`devDependencies`)
- design.md 移行「React と React Router は今の版が design の決めた版と同じ」: frontend/package.json 37行(`react` `^19.3.1`)、44行(`react-router` `8.5.3`)

## 外部の資料で確かめたこと

どれも 2026-12-06 に読んだ。

- Node.js の版の予定: 24 は 2026-10-20 に直すだけの期間に入り、2028-04-30 に支援が終わる。26 は 2026-10-28 から長く支援される版の中心の期間にあり、2029-04-30 に支援が終わる。26 の最新は 2026-11-30 の 26.14.0。https://github.com/nodejs/Release/blob/main/schedule.json 、https://nodejs.org/dist/index.json
- Corepack: Node.js 25 の説明書は、25 から Corepack を配らないと書く。2026-12-06 に、イメージ `node:26.14.0-bookworm-slim` の中を確かめた。`/usr/local/bin` には docker-entrypoint.sh、node、nodejs、npm、npx だけがあり、corepack は無い。Node.js は v26.14.0、npm は 11.21.3 だった。そのため、開発者のコンテナは、pnpm を `npm install -g` で入れる。https://nodejs.org/download/release/latest-v25.x/docs/api/corepack.html
- pnpm の版の切り替え: pnpm の 11 の設定 `pmOnFail` は、`packageManager` に書いた版と動いている版が違うときの動きを決める。初めの値は `download` で、書かれた版を取ってきて動く。この設定は、pnpm の 10 の `managePackageManagerVersions` に代わる。https://pnpm.io/settings/cli
- Dependabot と pnpm: GitHub は 2026-10-20 に pnpm の 11 と 12 を正式に支えると知らせた。https://github.blog/changelog/2026-10-20-dependabot-now-supports-npm-12-pnpm-11-and-12-and-bun-1-4/
- 複数の文書の形の部品の版の一覧のファイル: dependabot-core#15904 は 2026-11-03 に閉じた。2026-11-06 と 2026-11-27 のコメントが、pnpm の 12 の一覧のファイルで、本番で動く部品と開発のときだけ使う部品の分け方を GitHub が取り違えると報告している。2026-12-06 の時点で、この取り違えを直したという書き込みは無い。https://github.com/dependabot/dependabot-core/issues/15904 、https://github.com/pnpm/pnpm/issues/13805
- ESLint の版の支援: 9 の支援は 2026-08-06 に終わった。https://eslint.org/version-support/
- ESLint の 10 に対応していない追加の決まり: https://github.com/jsx-eslint/eslint-plugin-react/issues/3977 、https://github.com/jsx-eslint/eslint-plugin-jsx-a11y/pull/1081 、https://github.com/import-js/eslint-plugin-import/issues/3278
- typescript-eslint と TypeScript の 7: https://github.com/typescript-eslint/typescript-eslint/issues/12518
- TypeScript の 7: https://devblogs.microsoft.com/typescript/announcing-typescript-7-0/
- oxlint の型を使う決まりと、ESLint の追加の決まりを動かす仕組み: https://oxc.rs/blog/2026-03-11-oxlint-js-plugins-alpha 、https://oxc.rs/blog/2025-10-09-oxlint-js-plugins
- Vite+ の 1.0: https://infoq.com/news/2026/10/cloudflare-viteplus-stable
- React Compiler と Vite の React の追加の部品: https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react/README.md
- Temporal をブラウザが使えるか: https://caniuse.com/temporal
- MUI の次の版と Emotion を使わない作り方: https://github.com/mui/material-ui/releases/tag/v10.0.0-alpha.0 、https://mui.com/blog/2026-and-beyond/ 、https://mui.com/material-ui/migration/migrating-to-pigment-css/
- file-saver の最後の版: https://github.com/eligrey/FileSaver.js
- MUI X の日付の部品が求める日付の部品: MUI X の説明書は、日付の部品として Day.js、date-fns、Luxon、Moment.js のどれか1つを入れ、橋渡しを渡すと書く。https://github.com/mui/mui-x/blob/master/docs/data/date-pickers/base-concepts/base-concepts.md 、https://github.com/mui/mui-x/blob/master/packages/x-date-pickers/README.md
- React のフックの推奨の決まりの重さ: eslint-plugin-react-hooks の 7.1.1 が配っているファイル(cjs/eslint-plugin-react-hooks.development.js の 55415-55418行)は、推奨の集まりで、フックを呼んでよい場所の決まりをエラーに、依存の配列の決まりを警告にしている。https://unpkg.com/eslint-plugin-react-hooks@7.1.1/cjs/eslint-plugin-react-hooks.development.js 。今の設定は、frontend/eslint.config.js 38行でこの推奨の集まりを入れ、63-110行で重さを上書きしていない。lint のコマンドは frontend/package.json 10行の `eslint ./src` で、警告では失敗しない
- TypeScript の 7 の使い方: 道具の名前は今と同じ `tsc` で、`tsc -b` の組み立ての形も使える。初めの値が変わり、`strict` は true、`types` は空、`rootDir` は `./` になる。`moduleResolution` の node10、`baseUrl`、target の es5 はエラーになる。TypeScript の内部を呼ぶ仕組み(API)は無い。https://devblogs.microsoft.com/typescript/announcing-typescript-7-0/
- Stryker と TypeScript の 7: Stryker の型のチェックの設定を書き換える処理が、TypeScript の 7 では `ts.parseConfigFileTextToJson is not a function` で失敗する。設定 `"tsconfigFile": "no-tsconfig-rewrite"` で書き換えを止めれば動く。直す変更 stryker-js#6231 はまだ取り込まれていない。https://github.com/stryker-mutator/stryker-js/issues/6110
- oxlint の ESLint の追加の決まりを動かす仕組み(JS の追加の決まり): 2026-12-06 に、開発者のコンテナと同じ Node.js で oxlint 1.96.0 を試した。testing-library と TanStack Query の追加の決まりは、読み込みのときに `Cannot find module 'eslint'` で失敗した(どちらも @typescript-eslint/utils 8.74.0 を通して eslint を読み込む)。jest-dom の追加の決まりは、eslint を入れずに読み込めて、`prefer-enabled-disabled` の誤りを見つけた。jest-dom の追加の決まりは、eslint を必ず要る相手として宣言しているので、pnpm の `packageExtensions` で任意に変える。
- oxlint の読み込みの禁止の決まり `no-restricted-imports`: 書いたとおりの読み込みの文字列と照らす。`group` は文字列の全体と照らし、`regex` は文字列の一部と照らす。https://oxc.rs/docs/guide/usage/linter/rules/eslint/no-restricted-imports
- oxlint の確認の文の無いテストの決まり `vitest/expect-expect`: 確認の関数の名前の型を `assertFunctionNames` で足せる。https://oxc.rs/docs/guide/usage/linter/rules/vitest/expect-expect
- oxlint の型を使う決まり: `oxlint --type-aware` と oxlint-tsgolint で動き、oxlint-tsgolint は TypeScript の 7 の型のチェックの仕組みで動く。https://oxc.rs/docs/guide/usage/linter/type-aware
- oxfmt: Prettier と同じ書式を作り、`.prettierignore` と `.editorconfig` を読み、`sortImports` で読み込みの行を並べる。https://oxc.rs/docs/guide/usage/formatter
- oxc のエディタの拡張: 拡張の名前は `oxc.oxc-vscode` で、lint と書式の両方を受け持つ。保存のときの動きは `source.format.oxc` と `source.fixAll.oxc`。https://marketplace.visualstudio.com/items?itemName=oxc.oxc-vscode
- orval: `client: "react-query"`、`httpClient: "fetch"`、`mode: "tags-split"` で、API の機能のまとまりごとにファイルを作る。`override.mutator` で要求を送る関数を自前の関数に替えられ、機能のまとまりごと(`override.tags`)と API ごと(`override.operations`)にも替えられる。`override.fetch.includeHttpResponseReturnType` は初めから true で、答えの状態の番号とヘッダも返す。`override.fetch.forceSuccessResponse` で、成功の答えの型だけを返す。`override.formData` で、multipart の本文を作る関数を替えられる。orval 8.49.0 から、orval は TypeScript を読み込まない。https://orval.dev/reference/configuration/output 、https://orval.dev/guides/fetch 、https://github.com/orval-labs/orval/issues/4562
- Vitest の 5: 記録のファイルを `.vitest/` に置く。`clearMocks` が初めから true になる。ブロックの中に書いた `vi.mock` はエラーになる。待たずに書いた確認の文は失敗する。`coverage.include` と `coverage.exclude` は、テストの設定の場所からの相対になる。Vite の 6.4 以上と Node.js の 22.12 以上が要る。https://vitest.dev/guide/migration
- Vite の 8 の組み立ての分け方: rolldown の `build.rolldownOptions.output.codeSplitting.groups` で書く。https://vite.dev/guide/migration
- create-vite の React と TypeScript のひな形: `verbatimModuleSyntax` と `erasableSyntaxOnly` を true にし、Vite の型を `compilerOptions.types` に書く。https://github.com/vitejs/vite/tree/main/packages/create-vite/template-react-ts
- npm の登録所で 2026-12-06 に確かめた最新の版: react 19.3.1、react-router 8.5.3、vite 8.4.1、@vitejs/plugin-react 6.3.1、@mui/material 9.6.0、@mui/x-date-pickers 9.19.0、@tanstack/react-query 5.108.5、typescript 7 の最新、vitest 5.1.2、@vitest/coverage-v8 5.1.2、happy-dom 21.0.4、@testing-library/react 16.3.3、@testing-library/user-event 14.6.14、@testing-library/jest-dom 8.0.0、@playwright/test 1.65.2、@stryker-mutator/core 10.1.1、knip 6.52.0、pnpm 11.29.0、orval 8.52.0、oxlint 1.96.0、oxlint-tsgolint 7.0.2009、oxfmt 0.81.0。https://registry.npmjs.org/
- @types/node: npm の登録所で 2026-12-06 に確かめた最新の版は 26.6.11(2026-11-26 公開)。https://registry.npmjs.org/@types/node
- oxlint と oxfmt の対象から外す設定: `.oxlintrc.json` と `.oxfmtrc.json` の `ignorePatterns` に、設定のファイルのあるディレクトリからの .gitignore の形のパスを書く。oxfmt は、この設定に当たるファイルを、名前を指しても整えない。https://oxc.rs/docs/guide/usage/linter/ignore-files.html 、https://oxc.rs/docs/guide/usage/formatter/ignore-files.html
- GitHub の部品の差分の API: `GET /repos/{owner}/{repo}/dependency-graph/compare/{basehead}` は、`{base}...{head}` の形で2つの版の部品の差分を返す。差分の行は `manifest`、`ecosystem`、`name`、`version`、`change_type`(`added` か `removed`)、`scope`(`unknown`、`runtime`、`development`)を持つ。部品の一覧を SPDX で返す API は 2026-11-13 で使えなくなり、本番で動く部品と開発のときだけ使う部品を分ける欄も無い。https://docs.github.com/en/rest/dependency-graph/dependency-review 、https://docs.github.com/en/rest/dependency-graph/sboms
- axios-auth-refresh 5.0.2 の取り直しの間の 401: 配っているコード dist/index.esm.js は、`deduplicateRefresh` を初めから true にする。取り直しを始めると要求の部品を見送りの一覧に入れ、一覧にある部品の 401 は、取り直しも送り直しもせずに失敗させる。取り直しの間に始まった要求は、要求の前の処理で取り直しの終わりを待つ。https://unpkg.com/axios-auth-refresh@5.0.2/dist/index.esm.js

## 概要

- 機能: `frontend-modernization`
- 調べ方の種類: 既存の仕組みとの深い組み合わせ(Complex Integration)。部品と道具の入れ替えが、開発者のコンテナ、CI、品質を守る検査の仕組み、文書のすべてに及ぶため
- 大事な発見:
  - oxlint の ESLint の追加の決まりを動かす仕組みでは、testing-library と TanStack Query の決まりが eslint の本体を求めて読み込めない。jest-dom の決まりだけが動く。そのため、要件4の受入基準3で消してよいと決めた決まりのうち、29の決まりを消す
  - Node.js の 26 のイメージには Corepack が無い。pnpm は `npm install -g` で入れ、版を `packageManager` とそろえる
  - axios は、本番では画面と API が同じ宛先なので、ログインが要らない要求とトークンを取り直す要求にも CSRF の対策のヘッダを付けている。自前の共通の部品は、この動きも写す。利用者の情報の更新は multipart の本文で、orval が作る本文の作り方が今と違うおそれがあるため、要求の記録で比べる

## 調べた記録

### 要求を送る共通の部品を fetch で作るときに写す axios の動き

- きっかけ: 要件1の受入基準2から4と、要件6の受入基準3で、axios と axios-auth-refresh を消して fetch で作る
- 読んだもの: 今の frontend/src/lib の5つのファイル、axios 1 系の配っているコード、axios-auth-refresh の配っているコード、backend/api/openapi.yaml
- 分かったこと:
  - axios の初めの Accept は `application/json, text/plain, */*` である
  - 本文が無いときは Content-Type を付けない。FormData のときは Content-Type を消し、ブラウザが境界の文字列を付ける
  - トークンを取り直す要求は、本文 `null` を JSON として送る
  - axios は、宛先が画面と同じ宛先のときに Cookie `XSRF-TOKEN` を名前どおりに読んでヘッダを付ける。本番は同じ宛先なので、3つの部品のすべてで付く
  - axios-auth-refresh は、取り直している間に届いた 401 を送り直さずに失敗させる。取り直している間に始まった要求は、取り直しを待ってから送る
  - 取り直す要求が失敗したときは、エラーの扱いが先に動き、そのあとに知らせ、ログアウト、ログインの画面への移動が動く
- 設計への影響: 共通の部品は、Accept、Content-Type、CSRF の対策のヘッダの付け方を、axios と同じにする。取り直している間に届いた 401 は、取り直しを待って1回だけ送り直す。今より良くなる変わり方として、要件1の受入基準11の一覧に書く

### lint の決まりの写し替え

- きっかけ: 要件4
- 読んだもの: 今の ESLint の設定を `eslint --print-config` で開いた177の決まり(テストは178)、oxlint 1.96.0 の決まりの一覧、手元での試し
- 分かったこと:
  - 127の決まりは、oxlint に同じ名前の決まりがある
  - 機能のまとまりの間の読み込みの禁止は、`no-restricted-imports` の `regex` で書く。oxlint は読み込みの文字列を書いたとおりに照らすので、相対のパスは `^(\.\./)+<まとまり>(/|$)` の形で書く
  - 確認の文の無いテストの決まりは `vitest/expect-expect` に替える。確認を中で行う手伝いの関数は、`assertFunctionNames` に名前の型を書く
  - フックを呼んでよい場所の決まり `react/rules-of-hooks` は、oxlint では細かい決まりの組に入っているので、名前を書いて入れる
  - oxlint に同じ決まりが無いのは、`no-octal`、`react/jsx-uses-react`、`react/jsx-uses-vars`、`react/no-deprecated`、`react-hooks/config`、`react-hooks/gating`、`linebreak-style`
- 設計への影響: 要件4の受入基準3と4の消した決まりの一覧を design に書く

### Node.js と pnpm

- きっかけ: 要件2、要件12
- 読んだもの: Node.js の版の予定、イメージ `node:26.14.0-bookworm-slim` の中、CI の道具の版の表と更新のスクリプト
- 分かったこと: 26 のイメージには Corepack が無い。CI の道具の版の更新のスクリプトは、開発者のコンテナと CI の主の版が違うと失敗する
- 設計への影響: 24 から 26 への上げは、4つのファイルを所有者のコマンドで1回だけ書き換える。そのあとは今の更新のワークフローが 26 の中で版をそろえる

### OpenAPI の定義から作る道具

- きっかけ: 要件14
- 読んだもの: orval の説明書、backend/api/openapi.yaml
- 分かったこと: orval は、機能のまとまりごとに、型、要求を送る関数、TanStack Query の関数を作る。要求を送る関数は自前の関数に替えられ、機能のまとまりごとにも替えられる。定義の auth のまとまりにはログインが要らない要求とログアウトがある
- 設計への影響: ログインが要る要求の関数を全体に、ログインが要らない要求の関数を auth のまとまりに、ログインが要る要求の関数をログアウトに当てる

### 消す部品が画面に与えている動き

- きっかけ: 要件1の受入基準10
- 読んだもの: react-verification-input 4.2.2、react-dropzone 15.0.0、react-colorful 5.8.2、use-debounce 10.1.1、file-saver 2.0.5、react-ga4 3.0.1、react-icons 5.7.0、react-error-boundary 6.1.6、zustand 5.1.0 の配っているコード
- 分かったこと: design の「消す部品の動きの一覧」に書いた
- 設計への影響: 今の単体のテストが確かめていない動きは、部品を消す前のコードでテストを書く

## 構成の案の比較

| 案 | 中身 | 良い点 | 悪い点 | 判断 |
|----|------|--------|--------|------|
| oxlint と oxfmt | lint と書式を Oxc の道具にする | 速い、型を使う決まりが TS7 で動く | 一部の追加の決まりが動かない | 採る |
| ESLint 10 と Prettier | 今の道具を上げる | 決まりを全部残せる | 追加の決まりと型の決まりが動かない | 採らない |
| Biome | lint と書式を Biome にする | 1つの道具 | 配置の決まりとテストの決まりが無い | 採らない |
| orval | 型と関数と Query の関数を作る | TS7 で動く、Query の関数も作る | 本文の作り方を確かめる要がある | 採る |
| openapi-typescript | 型だけを作る | 小さい | 更新が止まった、TS7 で動かない | 採らない |
| 自前の状態の仕組み | useSyncExternalStore で作る | 部品が減る | 作る量が増える | 採る |

## 設計の決定

### 決定: 共通の部品を1つにまとめ、ログインの要否で関数を分ける

- きっかけ: 今は要求を送る部品が3つある
- 比べた案: 3つの部品をそのまま fetch で作る案と、1つの部品の中で2つの関数に分ける案
- 選んだ案: 1つのファイル `src/lib/apiClient.ts` に、ログインが要る要求の関数とログインが要らない要求の関数を置く。トークンを取り直す要求は中で持つ
- 理由: 3つの部品の違いは、Cookie を送るかと、トークンを取り直すかだけである
- 引き換え: 1つのファイルが大きくなる
- 残る確かめ: 要求の記録で、3種類の要求が今と同じに出ることを確かめる

### 決定(一般化): 入力が止まるまで待つ処理を1つの部品にまとめる

- 今の3か所の使い方は、値を待つ使い方と、関数を待つ使い方の2つである。関数を待つ部品の上に、値を待つ部品を作る

### 決定(作るか使うか): 部品を自前で作る

- 要件6の受入基準3の10の項目は、すべて自前で作る。色を選ぶ欄、ファイルの欄、番号の入力欄は MUI の部品の上に作る

### 決定(減らす): 状態の仕組みに開発用の画面をつながない

- 今の Zustand の仕組みは開発用の画面につないでいない。自前の仕組みも、保存と読み出しと購読だけを持つ

## 危険と対策

- orval が作る multipart の本文が、今と違う形になる。要求の記録で、部分ごとに名前、ファイル名、種類、値を比べる。違うときは `override.formData` に自前の本文の作り方を渡す
- oxlint の JS の追加の決まりの仕組みは試しの段階にある。jest-dom の決まりが動かなくなったときは、要件4の受入基準3のとおり消してよい
- Stryker は TypeScript の 7 で設定の書き換えに失敗する。`tsconfigFile` の設定で書き換えを止める
- Vitest の 5 の変更で、テストの書き方を変える箇所が多い。確認の文を消さずに書き方だけを変える
- 自前の状態の仕組みが、今の保存の形と違う形で書くと、利用者の色の設定が戻る。今の保存の形を読み書きするテストを、部品を消す前に書く

## 参考

- https://devblogs.microsoft.com/typescript/announcing-typescript-7-0/ — TypeScript の 7
- https://oxc.rs/docs/guide/usage/linter — oxlint
- https://oxc.rs/docs/guide/usage/formatter — oxfmt
- https://marketplace.visualstudio.com/items?itemName=oxc.oxc-vscode — oxc のエディタの拡張
- https://orval.dev/reference/configuration/output — orval の設定
- https://github.com/stryker-mutator/stryker-js/issues/6110 — Stryker と TypeScript の 7
- https://vitest.dev/guide/migration — Vitest の 5 への移り方
- https://github.com/vitejs/vite/tree/main/packages/create-vite/template-react-ts — create-vite のひな形
