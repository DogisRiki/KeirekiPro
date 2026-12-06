## サイクル1 往復1(2026-12-06)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- 概要・ファイルの構成「axios の部品は index を含めて5つのファイル。`queryConfig.ts` は残す」: frontend/src/lib/baseApiClient.ts、publicApiClient.ts、protectedApiClient.ts、axiosInterceptors.ts、index.ts / 合っていた
- ファイルの構成「`frontend/src/features/*/api/` の45個のファイル」: frontend/src/features/{auth,resume,user}/api の下 / 合っていた
- ファイルの構成「`frontend/src/features/*/hooks/`、`src/hooks/`、`AppLoader.tsx` で axios の関数を替える」「消す部品を使うファイルは TwoFactorForm.tsx、LoginForm.tsx … notFoundError.ts」: frontend/src/features/auth/components/LoginContainer.tsx 10行、24-29行(`AxiosError` と `error.response.status` を使う) / 食い違っていた(D1-1-5)
- ファイルの構成「stores の5つのファイルと resumeStore.ts」: frontend/src/stores/(errorMessageStore、notificationStore、themeStore、userAuthStore、leaveGuardStore)、frontend/src/features/resume/stores/resumeStore.ts / 合っていた
- 処理の流れ「取り直しの要求は `POST /api/auth/token/refresh` を Cookie 付き、本文 null で送る」「`GET /api/users/me` は skipAuthRefresh」: frontend/src/lib/protectedApiClient.ts 38-53行、frontend/src/routes/AppLoader.tsx / 合っていた
- apiClient「取り直せなかったら global-toast に知らせを残し、ログアウトし、`location.replace(paths.login)`」「共通のエラーの扱いの6つの場合と assign と replace の使い分け」: frontend/src/lib/protectedApiClient.ts 38-53行、frontend/src/lib/axiosInterceptors.ts / 合っていた
- apiClient「宛先は VITE_API_URL の末尾の `/` を除き、orval のパスの先頭の `/api` を除いてつなぐ」: frontend/.env.production(`https://app.keirekipro.click/api/`)、frontend/.env.development(`http://localhost:8080/api/`)、backend/api/openapi.yaml 93行ほか(パスが `/api/` で始まる) / 合っていた
- orval「書き出しの要求の Accept は `application/pdf, application/json` か `text/markdown, application/json`」: frontend/src/features/resume/api/exportResume.ts / 合っていた。ただし backupResume.ts の Accept `application/json` と blob は書かれていない(D1-1-10)
- orval「利用者の情報の更新は multipart で、username、profileImage、twoFactorAuthEnabled の順」: frontend/src/features/user/api/updateUserInfo.ts / 合っていた
- orval「API の機能のまとまりは auth、users、resumes、masters」「ログアウトは auth にあり、今はログインが要る要求として送る」: backend/api/openapi.yaml の tags と 144行(`/api/auth/logout`)、frontend/src/hooks/useLogout.ts / 合っていた
- 使う既存の仕組み「CI の道具の版の表 `.github/ci-tool-versions.json`」と、変えるワークフローとスクリプトの一覧「CI の道具の版の表 … の Node.js の版を 26.14.0 にする」、実行環境「4つのファイル」、移行「`.github/` の下の4つのファイル」: .github/ci-tool-versions.json 4-19行(版の値は無く、版を書いた場所の一覧だけ)、.github/actions/frontend-setup/action.yml 18行、.github/workflows/claude-auto-fix-target.yaml 329行、.github/workflows/frontend-vuln-fix.yaml 38行 / 食い違っていた(D1-1-2)
- 実行環境「版の更新のワークフローは、開発者のコンテナと CI の主の版が違うと失敗する」: .claude/scripts の ci-tool-version-update.sh 134-135行 / 合っていた
- 実行環境「CI は pnpm を入れる action が `packageManager` から版を読む」: .github/actions/frontend-setup/action.yml(pnpm/action-setup に package_json_file を渡す) / 合っていた
- 実行環境「組み立ての起点はリポジトリの最上位なので、Dockerfile から `frontend/package.json` を写せる」: compose.yaml 71-75行(context `.`) / 合っていた
- orval「開発者と Claude が `pnpm run generate:api` を打つ」「`input.target` は `../backend/api/openapi.yaml`」: compose.yaml 84-90行(frontend のコンテナにつなぐのは `./frontend` だけ)、.claude/scripts/parallel/run-check.sh 229行(compose の frontend をそのまま使う) / 食い違っていた(D1-1-1)
- 実行環境「開発者のコンテナは今 Corepack で pnpm 11.10.0 を入れる」: docker/frontend/Dockerfile 1行、3行、frontend/package.json 5行 / 合っていた
- 画面の土台「`typecheck` は今と同じ `tsc -b`、`build` は `tsc -b && vite build`」: frontend/package.json 9行、12行 / 合っていた
- 画面の土台「`tsconfig.node.json` の types に `["node"]` を書く」: frontend/package.json 60-62行ほか(`@types/node` を直に入れていない)、frontend/pnpm-lock.yaml 640行ほか(相手の部品として任意で求められるだけ)、frontend/tsconfig.node.json 23-25行 / 食い違っていた(D1-1-4)
- 画面の土台「今の `manualChunks` は `vendor-mui`、`vendor-query`、`vendor` の3つ」: frontend/vite.config.ts / 合っていた
- lint と書式「コマンド名 `lint` `lint:fix` `format` `format:fix`」: frontend/package.json 10-14行 / 合っていた
- lint と書式「今の Prettier の設定の値」: frontend/.prettierrc / 合っていた(今は prettier-plugin-organize-imports も使い、design は `sortImports` に替える)
- lint と書式「配置の決まりは、相対のパスも見つける」: frontend/eslint.config.js 16-20行(機能のまとまりの間は `../` を5階層まで並べる)、204-205行ほか(共通の部分は `import/no-restricted-paths` でパスを解いて照らす) / design の書き方では共通の部分からの相対のパスの扱いが決まっていない(D1-1-6)
- lint の決まりの確認「見本は `src/` の外にあるので knip の対象に入らない。対象から外す設定は足さない」とテストの道具「knip の設定で lint の見本のディレクトリを対象から外す」: frontend/knip.json(project は `src/**/*.{ts,tsx}`) / 2つの文が食い違う(D1-1-8)
- テストの道具「`.gitignore` に `.stryker-tmp/`、`reports/`、`.vitest/` が無い」: frontend/.gitignore / 合っていた
- テストの道具「割合の下限は今の `thresholds: {` の形」「下限 79、59、80、80」: frontend/vite.config.ts、.github/scripts/collect-coverage.sh 98-104行 / 合っていた
- 状態の仕組み「保存の名前は `theme-storage` と `auth-storage`、`{"state":…,"version":0}`」: frontend/src/stores/themeStore.ts 13-25行、userAuthStore.ts 17-41行 / 合っていた
- 変わる動きの一覧「開発者の道具で Zustand の状態を見られた」: frontend/src/stores/*.ts と resumeStore.ts 3行、124行(devtools を使う) / 合っていた
- 2段階認証の番号の入力欄「`inputMode` numeric、`autoComplete` one-time-code、16px、600px より狭いときは間隔 8px と 40px×48px、広いときは 16px と 56px×56px と 1.5rem」「部品の中身を取り出す書き方」: frontend/src/features/auth/components/TwoFactorForm.tsx 10行、40-59行、73行、79-84行 / 合っていた
- 色を選ぶ欄「高さ 155px」: frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 265-271行 / 合っていた
- ファイルのドロップの欄「`multiple` なし、「JSONファイルのみ選択可能です」「ファイルをドロップしてください」」、すぐ直せる不具合「経歴書の戻しの画面に `any` の配列」: frontend/src/features/resume/components/backup/RestoreSection.tsx 22行、36-41行、147-149行 / 合っていた
- Google Analytics「`set` のあとに page_view を送る」「送るのは2か所」: frontend/src/hooks/useGoogleAnalytics.tsx 18-19行、frontend/src/providers/AppProvider.tsx 29-30行 / 合っていた
- 安全「比べる E2E のテストの測定の ID は、テストのために決めた値」: frontend/.env.production(本番の測定の ID が入る)、.github/workflows/ci.yaml 254-258行(E2E は本番の設定で組み立てる) / 食い違っていた(D1-1-11)
- 比べる E2E のテスト「CI の E2E のテストは本番の設定で組み立てた画面を4173番で使い、報告を7日残す」: .github/workflows/ci.yaml 235-266行、frontend/playwright.config.ts 10-23行 / 合っていた
- 作り直しの検査「frontend の品質チェックを動かす条件のパスに `backend/api/openapi.yaml` を足す」: .github/workflows/ci.yaml 42行以降の paths-filter(今は `frontend/**`) / 合っていた
- 変えるワークフローとスクリプトの一覧「lint の手順の名前を「Run lint」に変える」: .github/workflows/ci.yaml 204行(「Run ESLint」) / 合っていた
- 変えるワークフローとスクリプトの一覧「試しの PR の文から道具の名前を消す」: .github/scripts/create-canary-prs.sh 9行、96行 / 合っていた
- 変えるワークフローとスクリプトの一覧「escape-hatch のスクリプトの設定のファイルの名前と注釈の照らし方」: .github/scripts/check-escape-hatches.sh 151行、212-224行、325行 / 合っていた
- 変えないで同じに働くもの「knip の週1回の検査」「Stryker の週1回の報告」: .github/workflows/guardrails.yaml 413-419行、.github/workflows/mutation-report.yaml 101行 / 合っていた
- Dependabot「pnpm に対する説明の文」「グループの設定に ESLint の名前を書いているときは替える」: .github/dependabot.yml 37-61行(説明の文はある。グループに ESLint の名前は無い) / 合っていた
- 道具ごとの設定のファイルの一覧「Stryker の今の設定のファイル `stryker.config.json` は `stryker.conf*` に当たる」: frontend/stryker.config.json / 合っていた
- 残る回り道の一覧「版の上書きは9つ」「部品の差分ファイルは5つ」: frontend/pnpm-workspace.yaml、frontend/patches/ / 合っていた
- すぐ直せる不具合「型の置き場の決まりが `src/providers` を対象にしている」「`myCustomGlobal`」: frontend/eslint.config.js 117行、336-362行 / 合っていた
- 書き換えるファイルの一覧(要件11の受入基準6の全部): リポジトリの frontend と spec のほかで道具と消す部品の名前を含むファイル32個を Grep で探した。.github/scripts/tests の下のテストと vuln-watch のテストの材料のほかは、一覧か、変えるワークフローとスクリプトの一覧に載っていた / 合っていた
- 変わる動きの一覧「前は、取り直しの間に 401 を返した要求を送り直さずに失敗させていた」: 作業フォルダに frontend/node_modules が無く、axios-auth-refresh の配っているコードを開けなかった。frontend/src/lib/protectedApiClient.ts 53行の設定(`statusCodes` だけで `pauseInstanceWhileRefreshing` を付けていない)は確かめた / 確かめられなかった(D1-1-9)

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.1 | 比べる E2E のテスト(要求の記録と19の行き先の写真)、今の単体と結合のテスト | CI の e2e-smoke、frontend-test | 本番の宛先の差し替え、backend の代わりの答え `fixtures.ts`、Cookie `XSRF-TOKEN` の決めた値、基準 `baseline/` | 比べる E2E のテスト(494-514行)、テストの方針 |
| 1.2 | 比べる E2E のテストの要求の記録、apiClient の単体テスト | CI の e2e-smoke、frontend-test | 基準 `requests.json`、fetch の差し替え | 比べる E2E のテスト(509-510行)、データの形(576-604行)、テストの方針(617-624行) |
| 1.3 | apiClient の単体テスト、比べる E2E のテストのログインの期限切れの流れ | CI の frontend-test、e2e-smoke | 401 を返す答えと取り直しの成功と失敗の答え | 処理の流れ(180-211行)、テストの方針(620-622行、644行) |
| 1.4 | apiClient の単体テスト(6つの場合) | CI の frontend-test | 答えの状態の番号ごとの差し替え、Blob の 400 の答え | apiClient の失敗したとき(243-252行)、テストの方針(623行) |
| 1.5 | saveFile の単体テスト | CI の frontend-test | Content-Disposition の有無の答え | ファイルの保存(394-400行)、テストの方針(627行) |
| 1.6 | OtpInput の単体テスト | CI の frontend-test | 貼り付けと幅の切り替え | 2段階認証の番号の入力欄(402-408行)、テストの方針(628行) |
| 1.7 | analytics の単体テスト、比べる E2E のテストの `dataLayer` の記録 | CI の frontend-test、e2e-smoke | 測定の ID、Google の読み込みの止め方 | Google Analytics の送信(410-420行)、比べる E2E のテスト(508行) |
| 1.8 | 単体テスト、今の E2E、写真、要求の記録の4つ | CI と Claude の目視 | CI の成果物から写真と記録を取り出す手順 | 比べる E2E のテスト(510-511行)、移行(930行、937行) |
| 1.9 | 自前で作ったあとの比べる E2E のテストと単体テスト、所有者への報告 | CI | なし | 比べる E2E のテストの失敗したとき(514行) |
| 1.10 | 消す部品の動きの一覧と、部品を消す前のコードで書く単体テスト | CI の frontend-test | 利用者の操作をまねる道具 | 消す部品の動きの一覧(662-733行)、テストの方針(630行)、移行(930行) |
| 1.11 | 変わる動きの一覧と、別のテスト | CI | なし | 変わる動きの一覧(735-741行)、比べる E2E のテスト(510行) |
| 2.1 | コンテナの `node --version` と CI の版の比べ | 開発者のコンテナと CI | Dockerfile と3つのファイルの版 | 実行環境(296-301行)。版を書くファイルの数が誤り(D1-1-2) |
| 2.2 | コンテナの `pnpm --version` と CI の pnpm の版の比べ | 開発者のコンテナと CI | `packageManager` | 実行環境(298-300行)、テストの方針(638行) |
| 2.3 | 作らないもの | 本文の確かめ | なし | 作らないもの(30行) |
| 2.4 | 作らないもの | 本文の確かめ | なし | 作らないもの(30行) |
| 3.1 | `package.json` の版、`typecheck` と `build` | CI の frontend-test | なし | 使う技術(106-114行)、画面の土台(314-325行) |
| 3.2 | 同上 | CI | なし | 使う技術(108行) |
| 3.3 | `typecheck` | 開発者のコンテナと CI | `@types/node` | 画面の土台(322-323行)。`@types/node` を入れることが無い(D1-1-4) |
| 3.4 | `build` | CI | なし | 画面の土台(324行) |
| 3.5 | 作らないもの | 本文の確かめ | なし | 作らないもの(31行) |
| 4.1 | `lint` と `format` | 開発者のコンテナと CI | orval が作ったファイルの扱い | lint と書式(331-348行)。作ったファイルの扱いが無い(D1-1-3) |
| 4.2 | lint の決まりの確認 `lintRules.test.ts` | CI の frontend-test | 見本のファイルと `lint-samples/tsconfig.json` | lint の決まりの確認(352-358行)、lint と書式(337-346行)。共通の部分からの相対の読み込みが無い(D1-1-6) |
| 4.3 | 消す lint の決まりの一覧 | 本文の確かめ | なし | 消す lint の決まりの一覧(743-785行) |
| 4.4 | 消す lint の決まりの一覧 | 本文の確かめ | なし | 消す lint の決まりの一覧(786-792行) |
| 4.5 | 全体の構成の比べ | 本文の確かめ | なし | 全体の構成(102行) |
| 5.1 | `package.json` の版、`coverage`、E2E、Stryker と knip の週1回の検査 | CI | Stryker の `no-tsconfig-rewrite` | テストの道具(360-371行)、残る回り道の一覧(799行) |
| 6.1 | `package.json` の版 | CI | なし | 画面の部品の整理(373-379行) |
| 6.2 | `package.json` と knip | CI | なし | 画面の部品の整理(377行) |
| 6.3 | 自前の部品ごとの単体テスト、比べる E2E のテスト | CI | なし | 自前の部品の各節(381-460行)、apiClient の節 |
| 6.4 | 画面の部品の整理 | 本文の確かめ | なし | 画面の部品の整理(377行) |
| 6.5 | 止まって報告 | なし | なし | 画面の部品の整理の失敗したとき(379行) |
| 7.1 | `pnpm why` で版の上書きを1つずつ外して確かめる | 開発者のコンテナ | なし | 回り道の整理(462-468行) |
| 7.2 | 残る回り道の一覧 | 本文の確かめ | なし | 残る回り道の一覧(794-800行) |
| 7.3 | `vite.config.ts` と TwoFactorForm の書き換え | CI | なし | 回り道の整理(466行) |
| 7.4 | `typescript/no-deprecated` の lint | CI の frontend-test | 型を使う lint | 書き方の書き換え(470-474行)、lint と書式(344行) |
| 7.5 | 公式の文書が勧める書き方の一覧 | 本文の確かめ | なし | 公式の文書が勧める書き方の一覧(802-821行) |
| 7.6 | 残る回り道の一覧 | 本文の確かめ | なし | 回り道の整理(468行) |
| 8.1 | `coverage` の下限 | CI の frontend-test | 作ったファイルを割合から外す設定 | 品質の基準(476-484行) |
| 8.2 | `lintRules.test.ts` | CI の frontend-test | 見本と型の設定 | lint の決まりの確認(352-358行) |
| 8.3 | `pnpm-workspace.yaml` の `minimumReleaseAge` と部品の中のプログラムを動かさない設定 | 本文と設定の確かめ | なし | 品質の基準(480行) |
| 8.4 | 消すテストの場合の一覧、escape-hatch | CI の guardrails | なし | 消すテストの場合の一覧(823-832行) |
| 8.5 | 例外の3つ | 本文の確かめ | なし | 品質の基準(482行)、消す lint の決まりの一覧 |
| 9.1 | escape-hatch のテスト | CI の guardrails | 4つの注釈の照らし方 | 品質を守る検査の仕組みの合わせ込み(490行)、変えるワークフローとスクリプトの一覧(855行) |
| 9.2 | 5か所の一覧の比べ | 本文と設定の確かめ | 道具ごとの設定のファイルの一覧 | 道具ごとの設定のファイルの一覧(834-847行)、移行(932行) |
| 9.3 | `package.json` のコマンドの名前 | 本文の確かめ | なし | 品質を守る検査の仕組みの合わせ込み(490行)。`generate:api` を足す(D1-1-12) |
| 9.4 | 期待一覧と週次の監査 | CI の監査 | なし | 変えるワークフローとスクリプトの一覧(853行) |
| 9.5 | 5つの仕組みの一覧 | CI | なし | 変えるワークフローとスクリプトの一覧(849-869行) |
| 10.1-10.4 | `run-check.sh` と `time` で5回ずつ | 開発者のコンテナ | 慣らしの1回、作業のフォルダを消す手順、PC の情報 | 時間の測り方(516-522行) |
| 11.1-11.7 | 書き換えるファイルの一覧と、書き換えたあとの Grep | 本文の確かめ | なし | 文書の書き換え(524-528行)、書き換えるファイルの一覧(871-901行) |
| 12.1 | 入れ替えのあとに Dependabot が PR と警告を出すことの確かめ | GitHub | 確かめ方 | 版の更新と脆弱性の警告(306-312行)。確かめ方が無い(D1-1-7) |
| 12.2 | 警告の本番と開発の分け方の確かめ | GitHub | 確かめ方 | 同上。確かめ方が無い(D1-1-7) |
| 12.3 | 版の更新のワークフロー | CI | 主の版をそろえること | 実行環境(301行) |
| 12.4 | `packageManager` の版の比べ | 開発者のコンテナと CI | なし | 実行環境(302行)、テストの方針(638行) |
| 12.5 | dependabot.yml の説明の文 | 本文の確かめ | なし | 版の更新と脆弱性の警告(312行) |
| 13.1 | 本番に配るワークフローを変えないこと | 差分の確かめ | なし | 画面の配信(530-536行)、変えないもの(867行) |
| 13.2 | 止まって報告 | なし | なし | 画面の配信の失敗したとき(536行) |
| 14.1-14.3 | `generate:api`、`typecheck`、画面のコードのテスト | 開発者のコンテナと CI | `backend/api/openapi.yaml` がコンテナから読めること | orval が作る型と関数(254-278行)。開発者のコンテナで読めない(D1-1-1) |
| 14.4 | 作らないもの | 本文の確かめ | なし | 全体の構成(100行) |
| 14.5 | 作り直しの検査 | CI の frontend-test | 作ったファイルと書式の整え方がそろうこと | 作り直しの検査(280-288行)。書式の扱いが無い(D1-1-3) |
| 14.6 | 止まって報告 | なし | なし | orval の失敗したとき(278行) |
| 14.7 | 文書の書き換え | 本文の確かめ | なし | 文書の書き換え(528行) |
| 14.8 | 割合と knip の対象から外す設定 | CI | lint と書式の対象から外すか | 品質の基準(482行)、テストの道具(371行)。lint と書式の扱いが無い(D1-1-3) |
| 15.1-15.4 | すぐ直せるかの分け方と、直した PR のテスト | CI | なし | 作業中に見つけた不具合の扱い(538-542行)、すぐ直せる不具合の一覧(903-911行) |

### 申告

**1. 要求を送る部品を、axios の代わりに fetch で自前で作り、トークンの取り直しの間に 401 を返した要求も送り直す** — apiClient、処理の流れ、変わる動きの一覧

- Issue の記載: あり。部品は自前で作れるものを消す(要件6の受入基準3で axios と axios-auth-refresh を消すと決めた)。利用者の操作の結果を今より悪くしない
- 決めたこと: 3つの要求の部品を1つの apiClient にまとめ、`protectedFetch` と `publicFetch` を出す。取り直しの間に 401 を返した要求も、取り直しを待って1回送り直す。これを「変わる動き」とした
- 他にありえた選択肢: 取り直しの間の 401 の扱いを今の部品の動きのまま写す
- 外れていた場合: 画面からのすべての要求が通る部品なので、ヘッダや送り直しの回数が違うと、backend が断るか、利用者の操作が失敗する。比べる E2E のテストの要求の記録が見つける作りになっている

**2. 比べる E2E のテストを、本番の宛先を差し替えて動かし、基準を CI の成果物から取り出す** — 比べる E2E のテスト

- Issue の記載: なし(要件1の受入基準8で、記録の仕組みは design で決めるとした)
- 決めたこと: 画面を `https://app.keirekipro.click` で開き、`/api/` は決めた答えを返し、ほかは4173番の組み立ての画面から返す。基準は最初の PR の CI の成果物から取り出して足す。写真の違いではテストを失敗させず、Claude が比べて所有者に示す
- 他にありえた選択肢: 手元の宛先のまま記録する、写真の違いでテストを失敗させる
- 外れていた場合: 本番の宛先でない形で記録すると、CSRF の対策のヘッダの付き方が本番と違うまま比べることになる。写真の比べは Claude の目視に頼る

**3. pnpm を npm で入れ、版を `packageManager` の1か所に書き、Dependabot に上げさせる** — 実行環境

- Issue の記載: なし(要件2の受入基準2で、入れ方は design で決めるとした)
- 決めたこと: Dockerfile は `packageManager` の値を読んで `npm install -g --ignore-scripts` で入れる。pnpm の 11 の `pmOnFail` の初めの値 `download` に頼り、コンテナを組み立て直していなくても書かれた版で動かす。pnpm の版は Dependabot が `packageManager` を上げる PR で上げる
- 他にありえた選択肢: Dockerfile にも版を書き、版の更新のワークフローでそろえる
- 外れていた場合: Dependabot が `packageManager` を上げないときは、pnpm の版が上がらなくなる。design は Dependabot が `packageManager` を上げることの根拠を research.md に挙げていない

**4. 品質チェックの設定と pnpm の設定を変え、jest-dom の決まりを ESLint の追加の決まりを動かす仕組みで残す** — lint と書式、残る回り道の一覧、プロジェクトの決まりを守っているか

- Issue の記載: なし(要件4の受入基準3で、試しの段階の仕組みで動かすと決めた)
- 決めたこと: jest-dom の決まりを oxlint の jsPlugins で動かし、`frontend/pnpm-workspace.yaml` の `packageExtensions` で eslint を任意の依存にする。この変更は所有者の承認が要る
- 他にありえた選択肢: jest-dom の決まりも消す
- 外れていた場合: 試しの段階の仕組みが変わると lint が動かなくなる。design は、動かなくなったら消すと決めている

**5. 29の lint の決まりと、そのほかの7つの決まりを消す** — 消す lint の決まりの一覧

- Issue の記載: なし(要件4の受入基準3と4で、消してよいと所有者が承認した)
- 決めたこと: testing-library の22の決まりと TanStack Query の7つの決まりを、eslint の本体を読み込むので動かないとして消す。`no-octal` ほか7つを、oxlint に同じ決まりが無いとして消す
- 他にありえた選択肢: oxlint と ESLint を両方使う(要件4の受入基準5で採らないと決めた)
- 外れていた場合: テストの書き方の誤り(待たずに書いた操作など)を lint が見つけなくなる。frontend/CLAUDE.md の「Lint が拒むもの」に書いた `no-node-access` も効かなくなる

**6. orval の要求の関数を API の機能のまとまりごとに分ける** — orval が作る型と関数

- Issue の記載: あり(型を OpenAPI の定義から作る)
- 決めたこと: 全体を `protectedFetch`、auth を `publicFetch`、ログアウトだけを `protectedFetch` にする
- 他にありえた選択肢: 要求ごとに定義の安全の欄で分ける
- 外れていた場合: auth に、この先ログインが要る要求が足されると、ログインが要らない要求として送られ、トークンを取り直さない

**7. Stryker の型の設定の書き換えを止める** — 画面の土台、残る回り道の一覧

- Issue の記載: なし
- 決めたこと: `"tsconfigFile": "no-tsconfig-rewrite"` で止める
- 他にありえた選択肢: Stryker の直る版を待つ
- 外れていた場合: 週1回の報告で、コードを壊した版が型のチェックで落ちる数え方が変わるおそれがある

**8. 入れ替えを8つの PR に分ける** — 移行

- Issue の記載: なし(要件の範囲で、PR の数と順は design で決めるとした)
- 決めたこと: 基準の記録、Node.js と pnpm、lint と書式、TypeScript と道具、orval と apiClient、部品の自前化、書き方と文書、あとの時間の測定の順
- 他にありえた選択肢: 道具と部品をまとめて1つか2つの PR にする
- 外れていた場合: 途中の PR で比べる E2E のテストが通らないと、後ろの PR が止まる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-1-1 | 中 | design.md 260行、266行、`## ファイルの構成` | design は「開発者と Claude が `pnpm run generate:api` を打つ」とし、orval の `input.target` を `../backend/api/openapi.yaml` にする。しかし、品質チェックのコンテナは compose.yaml の frontend をそのまま使い(.claude/scripts/parallel/run-check.sh 229行)、frontend のコンテナにつなぐのは `./frontend` を `/home/node/app` にだけである(compose.yaml 84-90行)。コンテナの中から `../backend/api/openapi.yaml` は見えないので、開発者のコンテナで型と関数を作れない。compose.yaml も `## ファイルの構成` に無い。CI はリポジトリの全体を取り出すので動く | compose.yaml の frontend に `./backend/api` を読み取りだけでつなぐ(たとえば `/home/node/backend/api`)ことを決め、compose.yaml を `## ファイルの構成` に足す。または、開発者のコンテナでの作り方を別に決める |
| D1-1-2 | 中 | design.md 38行、301行、857行、931行 | 事実の誤り。`.github/ci-tool-versions.json` には Node.js の版の値は無く、版を書いた場所の一覧(4-19行)があるだけである。Node.js の版を書いているのは .github/actions/frontend-setup/action.yml 18行、.github/workflows/claude-auto-fix-target.yaml 329行、.github/workflows/frontend-vuln-fix.yaml 38行の3つと Dockerfile である。design は「CI の道具の版の表 … の Node.js の版を 26.14.0 にする」と書き、書き換えるファイルを4つと数えている | 857行から「CI の道具の版の表」を除き、301行と931行の「4つのファイル」を「3つのファイル」に直す。38行は「版を書いた場所の一覧」と書く |
| D1-1-3 | 中 | design.md 335行、371行、482行、288行 | 要件14の受入基準8は、orval が作ったファイルを lint と書式の確認の対象から外してよいとする。design が外すと決めたのは割合の計算(482行)と knip(371行)だけで、`lint` の `oxlint --type-aware ./src` と `format` の `oxfmt --check ./src` は `src/lib/api/generated/` も調べる。orval が作るファイルは `.oxfmtrc.json`(幅 120、字下げ 4)の書式にならないので、`format` が落ちる。作ったあとに `format:fix` で整えると、作り直しの検査の `git diff --exit-code` が、整えていない作り直しと食い違う | `.oxlintrc.json` と `.oxfmtrc.json` の対象から外す設定(`ignorePatterns`)を決めるか、`generate:api` の中で作ったあとに oxfmt で整えることを決め、作り直しの検査も同じ手順で作り直す |
| D1-1-4 | 中 | design.md 323行、809行、59行、112行、358行 | `tsconfig.node.json` の types に `["node"]` を書くとするが、`@types/node` は frontend/package.json に無く(60-62行ほか)、pnpm-lock.yaml では相手の部品から任意で求められるだけである(640行ほか)。TypeScript の 7 は `types` に書いた型が見つからないと失敗するので、`typecheck` が落ちる。また、`lintRules.test.ts` は `src/` の下に置かれ、oxlint を動かすのに Node.js の機能を読み込むが、`tsconfig.app.json` の types は `vite/client` と `vitest/globals` だけである。足す道具の一覧(59行、112行)にも `@types/node` が無い | `@types/node` を開発のときだけ使う部品として足すことと、`lintRules.test.ts` の型を読む設定(types に `node` を足すか、別の tsconfig に入れる)を決める。`orval.config.ts` を `tsconfig.node.json` の include に入れるかも決める |
| D1-1-5 | 中 | design.md 156行、161行(`## ファイルの構成`) | frontend/src/features/auth/components/LoginContainer.tsx は `AxiosError` を読み込み(10行)、ログインの失敗が 409 のときに `error.response.status` と `error.response.data.kind` を読んで、メールアドレスの確認がまだの知らせを出す(24-29行)。axios を消すと、この部品は `ApiError` の `status` と `data` を読む形に書き換える必要があるが、`## ファイルの構成` に無い。156行は hooks だけを、161行は LoginForm.tsx を挙げている | LoginContainer.tsx を変えるファイルに足し、409 の扱いが今と同じになることを確かめるテストを書くと決める |
| D1-1-6 | 中 | design.md 338行、358行 | 要件4の受入基準2の1つ目は、配置の決まりに反する読み込みを、相対のパスで書いたものも見つけるとする。今の lint は、共通の部分から機能のまとまりへの読み込みを `import/no-restricted-paths` でパスを解いて照らしており(frontend/eslint.config.js 204-205行ほか)、`../features/auth` のような相対のパスも見つける。design は、機能のまとまりの間の相対のパス `^(\.\./)+<名前>(/|$)` だけを書き、共通の部分からの相対のパスをどう照らすかを書いていない。oxlint は読み込みの文字列を書いたとおりに照らすので、書かないと見つけなくなる | 共通の部分の `overrides` に `^(\.\./)+features(/|$)` のような相対のパスの照らし方を書き、lint の決まりの確認の見本に、共通の部分から相対のパスで機能のまとまりを読み込む見本を足す |
| D1-1-7 | 中 | design.md 306-312行、`## テストの方針` | 要件12の受入基準1と2(入れ替えのあとも Dependabot が PR と脆弱性の警告を出し、本番で動く部品と開発のときだけ使う部品を今と同じに分ける)を、入れ替えのあとにどう確かめるかが design に無い。dependabot.yml 39-42行は、部品の版の一覧のファイルが複数の文書の形になると警告が出なくなると書いており、pnpm 11.29.0 で書き直した pnpm-lock.yaml がこの形にならないことの確かめも無い | 入れ替えのあとの pnpm-lock.yaml が1つの文書であることを確かめる手順と、マージのあとに GitHub の依存の一覧か警告で本番と開発の分け方を確かめる手順を、テストの方針に書く |
| D1-1-8 | 低 | design.md 358行、371行 | 358行は lint の見本は `src/` の外にあるので knip の対象に入らず、対象から外す設定を足さないと書く。371行は knip の設定で lint の見本のディレクトリを対象から外すと書く。knip.json の project は `src/**/*.{ts,tsx}` なので、どちらでも動きは同じである | 371行から lint の見本のディレクトリを除く |
| D1-1-9 | 低 | design.md 739行 | 変わる動きの一覧の1つ目は、今は取り直しの間に 401 を返した要求を送り直さずに失敗させるとする。axios-auth-refresh は、`pauseInstanceWhileRefreshing` を付けないとき(protectedApiClient.ts 53行の設定)、取り直しの間に届いた 401 も同じ取り直しを待って送り直す、と審査役は理解している。作業フォルダに node_modules が無く、配っているコードで確かめられなかった。食い違っていても、作る apiClient は同じである | 最初の PR で、今のコードで取り直しの間に 401 を返す要求の単体テストを書いて今の動きを確かめ、変わらなければ一覧から外す |
| D1-1-10 | 低 | design.md 274行 | 画面のコードが作った関数の第2引数で Accept と blob を渡すのは、書き出しの要求だけと書かれている。frontend/src/features/resume/api/backupResume.ts は、バックアップの要求で Accept `application/json` と blob を付けている。比べる E2E のテストの要求の記録が見つける | バックアップの要求も、Accept `application/json` と `responseType: "blob"` を渡すと書く |
| D1-1-11 | 低 | design.md 655行 | 比べる E2E のテストの測定の ID はテストのために決めた値とするが、CI の E2E は `pnpm run build` で本番の設定で組み立てるので(.github/workflows/ci.yaml 254-258行)、frontend/.env.production の本番の測定の ID が入る。本番の測定の ID は画面の組み立てに含まれる公開の値で、秘密ではない | 「測定の ID は本番の組み立てのもの」と書き直すか、テストのときだけ別の値を入れる方法を書く |
| D1-1-12 | 低 | design.md 167行、260行 | 167行は package.json のコマンドの名前を変えないとするが、260行で新しいコマンド `generate:api` を使う。要件9の受入基準3は今の5つの名前を変えないとするだけなので、足すことは妨げない | 167行に「コマンド `generate:api` を足す」と書く |
| D1-1-13 | 低 | design.md 302行、280-288行 | Dependabot が orval の版を上げる PR では、作るファイルが変わると作り直しの検査が落ちる。Dependabot の PR は作り直しをしないので、PR は赤のまま止まる | Dependabot の orval の PR の扱い(自動の直しに任せるか、手で作り直すか)を書く |

### 前の段階への指摘

前の段階への指摘は無い。requirements の記録(requirements-review.md と requirements-response.md)で design に回すとした食い違いは、どれも design の本文に書かれていた。

- 往復: 1回目 / 高0 中7 低6

## サイクル1 往復2(2026-12-06)

### 審査の範囲

範囲: 差分

- design.md 13-31行、46-49行、59-60行、115-118行、208-235行、606-617行、912-936行(書き方の点検の書き直し): 差分の行を読み、中身が変わっていないことを確かめた。59行と115行の `@types/node` の追加は、326-327行の型のチェックの節と同じ中身である
- design.md 178行(`compose.yaml` を足す)と 263行(orval のいつ動くか): `compose.yaml` と `generate:api` で本文を検索し、orval の設定(266行ほか)、作り直しの検査(287-291行)、品質チェックの1回きりのコンテナ(run-check.sh)とのつながりを見た。作り直しの検査は CI で動くので、CI の取り出し方も見た
- design.md 38行、304行、865行、939行(Node.js の版を書くファイルの数): `ci-tool-versions.json` と「3つ」で検索し、実行環境の節と移行の節と変えるワークフローの一覧が同じ数を言うかを見た。要件12.3 にも当たる
- design.md 326-327行(`@types/node` と tsconfig): `lintRules` と `tsconfig` で検索し、lint の決まりの確認の節(363行)と、knip の設定(376行)を見た
- design.md 352行(`ignorePatterns`): `generated` で検索し、品質の基準(487行)、knip の設定(376行)、作り直しの検査(291行)、要件14.8 と要件8.5 を見た
- design.md 342行と 363行(配置の決まりの相対のパス): 今の eslint.config.js の相対のパスの照らし方と比べた。要件4.2 にも当たる
- design.md 163行(LoginContainer.tsx): axios を読み込む画面のコードがほかに漏れていないかを、frontend/src の全体で検索した。要件1.4 にも当たる
- design.md 277行(バックアップの要求の Accept): 比べる E2E のテストの要求の記録(要件1.2)に当たる
- design.md 644-646行(Dependabot の確かめ): 実行環境の節(301-305行)、版の更新と脆弱性の警告の節(309-315行)、移行の節(937-941行)の PR の分け方と、要件12.1、12.2 を見た
- design.md 663行(測定の ID): 比べる E2E のテストの節と CI の組み立て方を見た
- design.md 808行(残る回り道の一覧から follow-redirects の文を消した): follow-redirects と `pnpm why` で検索し、回り道の整理の節(473行)に同じ中身が残っていることを確かめた
- design.md 376行(knip の設定)と 363行(lint の見本は knip の対象の外): knip.json と比べた

### 実ファイルで確かめた文

- 178行「今の frontend のコンテナは `./frontend` を `/home/node/app` につなぐだけ」: compose.yaml 84-90行 / 合っていた
- 178行「品質チェックの1回きりのコンテナも、その作業フォルダの `compose.yaml` の frontend のサービスで動く」: .claude/scripts/parallel/run-check.sh 210行、229-231行(作業フォルダの最上位で `-f compose.yaml run` し、足すのは node_modules とストアのボリュームだけ) / 合っていた
- 263行「CI はリポジトリの全体を取り出すので、同じ相対のパスで読める」: .github/workflows/ci.yaml 185-199行、235-249行(actions/checkout を範囲を絞らずに使い、`working-directory: frontend`) / 合っていた
- 38行、865行「`.github/ci-tool-versions.json` は版を書いた場所の一覧で、版の値を持たない」: .github/ci-tool-versions.json 4-19行 / 合っていた
- 304行、939行「Node.js の版を書く `.github/` の下のファイルは3つ」: .github/actions/frontend-setup/action.yml 18行、.github/workflows/claude-auto-fix-target.yaml 329行、.github/workflows/frontend-vuln-fix.yaml 38行 / 合っていた
- 301行「組み立ての起点はリポジトリの最上位」と今の Dockerfile: compose.yaml 73-75行、docker/frontend/Dockerfile 1行、3行 / 合っていた
- 326行「`@types/node` は今の `frontend/package.json` に無い」: frontend/package.json(`@types/node` の行が無い) / 合っていた
- 327行「`tsconfig.node.json` の `include` は今 `vite.config.ts`」「`tsconfig.node.json` には `vitest/globals` と `@/` の読み替えが無い」: frontend/tsconfig.node.json 1-26行、frontend/tsconfig.app.json 26-40行、frontend/tsconfig.json 1-11行 / 合っていた
- 342行「機能のまとまりの間の相対のパスを禁じる」と今の lint: frontend/eslint.config.js 16-20行、141-163行(機能のまとまりの名前の前に `../` を1つから5つ並べた形を禁じる) / 合っていた
- 163行「LoginContainer.tsx は `AxiosError` の `response.status` と `response.data.kind` で 409 を読む」「今の 409 のテスト `LoginContainer.test.tsx`」: frontend/src/features/auth/components/LoginContainer.tsx 10行、24-30行、frontend/src/features/auth/components/__tests__/LoginContainer.test.tsx 9-15行、33-42行、75行 / 合っていた
- 154-170行の変えるファイルの一覧で axios を読み込む画面のコードが漏れていないか: frontend/src のテストでないファイルのうち axios を読み込む89個(api、hooks、lib、testUtils.tsx、useLogout.ts、notFoundError.ts、LoginContainer.tsx) / 合っていた
- 277行「バックアップの要求の Accept は `application/json`、書き出しは `application/pdf, application/json` か `text/markdown, application/json`、どちらも blob」: frontend/src/features/resume/api/backupResume.ts 12-14行、exportResume.ts 60-62行、80-82行 / 合っていた
- 363行、376行「knip の対象は `src/**/*.{ts,tsx}`」: frontend/knip.json 4行 / 合っていた
- 644行「今の Dependabot の設定のファイルの説明の文が、複数の文書になると先頭の文書しか読まず警告が出なくなると書く」: .github/dependabot.yml 37-42行 / 合っていた
- 646行「次の月曜の Dependabot の frontend の定期の実行」: .github/dependabot.yml 46-52行(weekly、monday) / 合っていた
- 646行「pnpm を 11 に上げる PR」: frontend/package.json 5行(`pnpm@11.10.0`)、docker/frontend/Dockerfile 3行(`pnpm@11.10.0`)。今すでに pnpm は 11 である / 食い違っていた(D1-2-1)
- 663行「CI の E2E のテストは本番の設定で組み立て、測定の ID は `frontend/.env.production` の本番の値」: .github/workflows/ci.yaml 254-258行、frontend/.env.production 5行 / 合っていた
- 473行「follow-redirects の上書きは axios が無くなるので消す」が残っていること: design.md 473行 / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.2 | 比べる E2E のテストの要求の記録(書き出しとバックアップの Accept と blob) | CI の e2e-smoke | 基準 `requests.json` | orval が作る型と関数(277行)、比べる E2E のテスト(514-515行) |
| 1.4 | LoginContainer のテスト(409 の扱い)、apiClient の単体テスト | CI の frontend-test | apiClient の差し替えと `ApiError` の 409 の答え | ファイルの構成(163行)、テストの方針 |
| 2.1 | コンテナの `node --version` と CI の版の比べ | 開発者のコンテナと CI | Dockerfile と `.github/` の下の3つのファイルの版 | 実行環境(301-304行)、移行(939行) |
| 3.3 | `typecheck` | 開発者のコンテナと CI | `@types/node`、`tsconfig.node.json` の include と `tsconfig.app.json` の exclude | 画面の土台(326-327行)、使う技術(115行) |
| 4.1 | `lint` と `format` | 開発者のコンテナと CI | `ignorePatterns` の `src/lib/api/generated/**` | lint と書式(352行) |
| 4.2 | lint の決まりの確認 `lintRules.test.ts` | CI の frontend-test | `@/features` と相対のパスの両方の見本、`lint-samples/tsconfig.json` | lint と書式(342行)、lint の決まりの確認(363行) |
| 8.5 | 例外が、作ったファイルを lint と書式と割合と knip から外すことだけであることの本文の確かめ | 本文の確かめ | なし | lint と書式(352行)、品質の基準(487行)、テストの道具(376行) |
| 12.1 | lockfile に `---` が無いことの確かめ、部品の差分の API、マージのあとの Dependabot の PR の確かめ | GitHub と Claude の手での確かめ | 確かめる PR、差分の行が出ること | テストの方針(644-646行)。確かめる PR が決まっていない(D1-2-1) |
| 12.2 | 部品の差分の API の `scope` | GitHub | 本番で動く部品と開発の部品の両方の足した行が出る PR | テストの方針(645行)。どの PR で足した行が出るかが無い(D1-2-1) |
| 12.3 | CI の道具の版を上げるワークフロー | CI | 主の版をそろえること | 実行環境(304行) |
| 14.1-14.3 | `generate:api`、`typecheck`、画面のコードのテスト | 開発者のコンテナと CI | コンテナの中の `/home/node/backend/api` | ファイルの構成(178行)、orval が作る型と関数(263行) |
| 14.5 | 作り直しの検査 | CI の frontend-test | 作ったファイルを書式の確認から外すこと、CI のリポジトリの全体の取り出し | 作り直しの検査(287-291行)、lint と書式(352行) |
| 14.8 | 割合、lint、書式、knip の対象から外す設定 | CI | `ignorePatterns`、knip の設定、割合の設定 | lint と書式(352行)、テストの道具(376行)、品質の基準(487行) |

### 申告

**1. 作ったファイルを lint と書式の確認から外し、作ったあとに書式を整えない** — lint と書式(352行)

- Issue の記載: あり。型は `backend/api/openapi.yaml` から作る。外してよいことは要件14の受入基準8で所有者が承認した
- 決めたこと: `.oxlintrc.json` と `.oxfmtrc.json` の `ignorePatterns` に `src/lib/api/generated/**` を書く。型のチェックは作ったファイルも調べる
- 他にありえた選択肢: `generate:api` の中で作ったあとに oxfmt で整え、作り直しの検査も同じ手順で作り直す
- 外れていた場合: 作ったファイルが読みにくい書式のまま残る。lint の決まりに反する書き方を orval が作っても見つけない。設定のファイルは品質チェックの設定なので、変える PR は所有者の承認が要る

**2. 開発者のコンテナに `backend/api` を読み取りだけでつなぐ** — ファイルの構成(178行)、orval(263行)

- Issue の記載: なし
- 決めたこと: `compose.yaml` の frontend のサービスに `./backend/api` を `/home/node/backend/api` へ読み取りだけでつなぐ
- 他にありえた選択肢: `backend/api/openapi.yaml` を frontend の下に写す手順を足す
- 外れていた場合: 開発者が今のコンテナを作り直さないと、コンテナの中で `generate:api` が失敗する

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-2-1 | 中 | design.md 644-646行 | 事実の誤り。646行は「pnpm を 11 に上げる PR」と書くが、今の pnpm はすでに 11 である(frontend/package.json 5行と docker/frontend/Dockerfile 3行の `pnpm@11.10.0`)。移行の節(939行)は、2つ目の PR で pnpm を 11.29.0 に上げるとしている。また、644行の「`pnpm-lock.yaml` を書き直す PR」と 645行の「同じ PR」は、8つの PR のどれかを決めていない。部品の差分の API は、2つの版の間で変わった部品の行だけを返す。部品の組が変わらない PR(たとえば、`packageManager` と Node.js の版だけを変える2つ目の PR)では行が1つも出ないので、645行の「`manifest` が `frontend/pnpm-lock.yaml` の行が出ること」と、足した行の `scope` を確かめられない。tasks を書くときか実装のときに、どの PR で確かめるかを design に戻って決め直すことになる | 646行を「pnpm を 11.29.0 に上げる2つ目の PR のマージのあと」に直す。644行の `---` の確かめは、`pnpm-lock.yaml` を変えるすべての PR で行うか、確かめる PR の番号を書く。645行の `scope` の確かめは、本番で動く部品と開発のときだけ使う部品の両方に足した行が出る PR(たとえば、React と、テストの道具の版を上げる4つ目の PR)を書く |

### 前の段階への指摘

前の段階への指摘は無い。

- 往復: 2回目 / 高0 中1 低0

## サイクル1 往復3(2026-12-06)

### 審査の範囲

範囲: 差分

- design.md 654-656行(D1-2-1 の直し): 「4つ目」「React」「19.3.1」「8.5.3」で本文を検索し、使う技術(106-107行)、画面の部品の整理(384-390行)、移行の節(948-955行)の PR の分け方と、要件12.1、12.2 を見た。直しの根拠の「4つ目の PR が本番で動く部品の版を上げる」が成り立つかを、今の package.json と pnpm-lock.yaml で確かめた
- design.md 5-9行(概要から3つの文を消した): 消した文の中身(今より悪くならないこと、部品を消す前のテスト、所有者のコマンドで置くこと)が、本文のほかの箇所に残っているかを「消す前」「悪くならない」「所有者」で検索した。645行、948行、957行、60行、287行、949-950行に残っていた。要件1.10 と requirements-response.md の R2-1-1 にも当たる
- design.md 96-104行(全体の構成から状態の仕組みの文と orval の読み込みの文を消した): 「useSyncExternalStore」「読み込まない」「protectedFetch」で検索し、状態の仕組みの節(392-403行)と orval の使う部品(263行)に同じ中身が残っていることを確かめた
- design.md 211行(`skipAuthRefresh`): 今の frontend のコードと、単体テストの方針(637行)を見た。要件1.3 に当たる
- design.md 241行(apiClient の状態の持ち方): 処理の流れの節(209行)に Promise を1つ持つことが書かれていることを確かめた
- design.md 302行と 949行(Node.js を上げる4つのファイル): 2つの箇所が同じ数とファイルを言うことを確かめた
- design.md 361-369行(lint の決まりの確認の7つ)と 532-537行(時間の測り方の4つ): 書き直す前の文と同じ中身で、数が箇条の数と合うことを確かめた
- design.md 498行と 865行(5か所の一覧): 要件9.2 の5か所と同じであることと、865行が指す節の見出し(497行)があることを確かめた
- design.md 151行、178行、259行、352行、521行、623行、670-672行、682行、767行、794行、869行(書き方の点検の書き直し): 差分の行を読み、中身が変わっていないことを確かめた。672行の `BrandIcon` は 136行と 469-471行の部品と同じである

### 実ファイルで確かめた文

- 655行「4つ目の PR は、本番で動く部品(React、React Router)の版を上げる」: frontend/package.json 37行(`react` `^19.3.1`)、44行(`react-router` `8.5.3`)、frontend/pnpm-lock.yaml 3199行(`react-router@8.5.3`)、3227行(`react@19.3.1`)。design の使う技術(106行)が決めた版と同じで、4つ目の PR で版は変わらない / 食い違っていた(D1-3-1)
- 655行が拠る、4つ目の PR で上がる本番の部品の今の版: frontend/pnpm-lock.yaml 901行(`@mui/x-date-pickers@9.18.0`)、1435行(`@tanstack/react-query@5.108.4`)。design 107行の版(9.19.0、5.108.5)とは違うので、今の時点では上がる / 合っていた(参考)
- 211行「起動のときの利用者の情報の取得 `GET /api/users/me` は `skipAuthRefresh: true` を付けて呼び、401 でも取り直さない」: frontend/src/routes/AppLoader.tsx 10-12行 / 合っていた
- 498行「`.github/claude-auto-fix/prompt.md` の変えてはいけないファイルの一覧」: .github/claude-auto-fix/prompt.md(ファイルがある) / 合っていた
- 654行「今の Dependabot の設定のファイルの説明の文」: 往復2で .github/dependabot.yml 37-42行を確かめた文で、直しは文の対象の PR だけを変えた / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 1.3 | apiClient の単体テスト(`skipAuthRefresh` を付けた要求が 401 で取り直さないこと) | CI の frontend-test | fetch の差し替え | 処理の流れ(211行)、単体テスト(637行) |
| 1.10 | 消す部品の今のテストが確かめていない動きのテスト | CI の frontend-test | 部品を消す前のコード | 単体テスト(645行)、移行(948行) |
| 9.2 | 5か所の一覧の書き換え | 所有者のコマンドと escape-hatch | 道具ごとの設定のファイルの一覧 | 品質を守る検査の仕組みの書き換え(498行)、道具ごとの設定のファイルの一覧(865行) |
| 12.1 | lockfile に `---` が無いことの確かめ、部品の差分の API の `manifest`、2つ目の PR のマージのあとの Dependabot の PR の確かめ | GitHub と Claude の手での確かめ | `pnpm-lock.yaml` を変える PR、変わった部品の行が出る PR | 結合テスト(654-656行) |
| 12.2 | 部品の差分の API の `scope` | GitHub | 本番で動く部品と開発の部品の両方の行が出る PR | 結合テスト(655行)。本番で動く部品の行が出る理由が誤っている(D1-3-1) |

### 申告

この往復の差分に、新しく申告する決定は無い。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| D1-3-1 | 中 | design.md 655行(あわせて 951行) | 事実の誤り。655行は「4つ目の PR は、本番で動く部品(React、React Router)…の版を上げるので、両方の部品の足した行が出る」と書くが、今の React は 19.3.1、React Router は 8.5.3 で(frontend/package.json 37行、44行、frontend/pnpm-lock.yaml 3199行、3227行)、design 106行が決めた版と同じである。4つ目の PR で2つの版は変わらないので、この2つの部品の行は部品の差分の API に出ない。今の時点では、4つ目の PR で上がる MUI X の日付の部品(9.18.0 から 9.19.0)と TanStack Query(5.108.4 から 5.108.5)の行が `runtime` で出る見込みだが、どちらも版の小さな更新で、4つ目の PR の前に Dependabot の週1回の PR が上げると、4つ目の PR には本番で動く部品の行が1つも出ず、要件12.2 の `scope` の確かめができない。実装のときに design に戻って確かめる PR を決め直すことになる | 本番で動く部品の行が必ず出る PR で確かめる。たとえば、`dependencies` の axios と axios-auth-refresh を消し、`devDependencies` に orval を足す5つ目の PR にし、axios の消した行の `scope` が `runtime`、orval の足した行の `scope` が `development` になることで確かめる(API は消した行にも `scope` を返す)。4つ目の PR のままにするときは、React と React Router の名前を、4つ目の PR で版が変わる本番の部品に直し、本番の部品の行が出なかったときに確かめる次の PR を書く |

### 前の段階への指摘

前の段階への指摘は無い。requirements-response.md の R2-1-1 で design に書くとした、部品を消す前のテストは、差分で概要と比べる E2E のテストの節と消す部品の動きの一覧の前書きから消えたが、単体テスト(645行)と移行(948行)に残っている。

- 往復: 3回 / 未解決: 1件

## サイクル2 往復1(2026-12-06)

### 審査の範囲

範囲: 差分

- design.md 664行(D1-3-1 の直し。部品の差分の API で確かめる PR を5つ目の PR にした): 「5つ目」「axios」「orval」で本文を検索し、移行の節(961行)の5つ目の PR の中身と、使う技術(121行)、新しいライブラリの追加(68行)、ファイルの構成(163-166行)を見た。5つ目の PR が `dependencies` の axios と axios-auth-refresh を消し `devDependencies` に orval を足すことを、今の package.json と pnpm-lock.yaml で確かめた。要件12.1、12.2 に当たる
- design.md 960行(4つ目の PR から React と React Router を外し、新しい版が出ていれば上げると書いた): 「React Router」「4つ目」「19.3.1」で本文を検索し、概要(7行)、全体の構成(105行)、使う技術(115行、124行)、画面の土台の節(328行)と、要件3.1、3.2 を見た。4つ目の PR の部品の差分の API に頼る文がほかに残っていないことを確かめた(664行だけが部品の差分の API を書く)
- design.md 328行と 397行(画面の土台の節と画面の部品の整理の節の役割から「入れない」の文を消した): 要件3.5 と要件6 の「入れない」の受入基準が本文のほかの箇所で裏付けられているかを、「React Compiler」「Vite+」「入力の欄の値」で検索した。作らないもの(40-41行)と、消す lint の決まりの一覧(818行)に残っていた
- design.md 566行(すぐ直せる不具合の条件を5つの箇条に分けた): 要件15.1 の4つの条件と比べた。要件の4つ目の条件(悪い結果にならないことと、要求と Google Analytics の情報が変わらないこと)を design が2つに分けただけで、中身は同じである
- design.md 18-29行、105行、189行、229行、243行、248行、298行、311行、347行、353行、439行、456行、464行、522-526行(書き方の点検の書き直し): 差分の行を読み、中身が変わっていないことを確かめた。311行の4つのファイルは 958行の2つ目の PR の中身と同じである。526行の 4173 番のポートは今の Playwright の設定と同じである

### 実ファイルで確かめた文

- 664行「5つ目の PR は、`dependencies` の axios と axios-auth-refresh を消し、`devDependencies` に orval を足す」: frontend/package.json 32-33行(`axios`、`axios-auth-refresh` が `dependencies`)、49-87行(`devDependencies` に orval が無い) / 合っていた
- 664行「本番で動く部品の消した行が必ず出る」が拠る、axios と axios-auth-refresh がほかの部品から使われていないこと: frontend/pnpm-lock.yaml 62-67行(直接の依存)、1880-1885行、5453-5457行(axios を求めるのは axios-auth-refresh だけ) / 合っていた。今の部品の組では、2つを消すと版の一覧から無くなる
- 960行「React と React Router は、実装のときに新しい版が出ていれば上げる」の前提の今の版: frontend/package.json 37行(`react` `^19.3.1`)、44行(`react-router` `8.5.3`)。design 115行の版と同じ / 合っていた
- 526行「手元の 4173 番のポートで動かした組み立ての画面」: frontend/playwright.config.ts 15行、19-20行 / 合っていた
- 311行「Node.js の版を 26.14.0 にする3つのファイルと `docker/frontend/Dockerfile`」: 往復2で .github/actions/frontend-setup/action.yml 18行、.github/workflows/claude-auto-fix-target.yaml 329行、.github/workflows/frontend-vuln-fix.yaml 38行を確かめた文で、差分は文の順を変えただけである / 合っていた

### 受入基準ごとの確かめ方

| 受入基準 | 確かめる道具 | 動かす場所 | 動かすのに要るもの | design の箇所 |
|---|---|---|---|---|
| 12.1 | 部品の差分の API の `manifest` の確かめ、lockfile に `---` が無いことの確かめ、マージのあとの Dependabot の PR の確かめ | GitHub と Claude の手での確かめ | 変わった部品の行が出る PR(5つ目の PR) | 結合テスト(663-665行)、移行(961行) |
| 12.2 | 部品の差分の API の `scope` | GitHub | 本番で動く部品の消した行(axios、axios-auth-refresh)と開発の部品の足した行(orval)が出る PR | 結合テスト(664行)、移行(961行) |
| 3.1 | 使う技術の版と package.json の比べ | 開発者のコンテナと CI | 実装のときの React の 19 の最新の版 | 使う技術(115行、124行)、画面の土台(328行)、移行(960行) |
| 3.2 | 使う技術の版と package.json の比べ | 開発者のコンテナと CI | 実装のときの React Router の 8 の最新の版 | 使う技術(115行、124行)、画面の土台(328行)、移行(960行) |
| 3.5 | 本文の確かめ(React Compiler と Vite+ を入れないこと) | 本文の確かめ | なし | 作らないもの(40行)、消す lint の決まりの一覧(818行) |
| 15.1 | 不具合を分ける条件の当てはめ | Claude の判断 | なし | すぐ直せる不具合を直す手順(566行) |

### 申告

この往復の差分に、新しく申告する決定は無い。

### 指摘

指摘は無い。

### 前の段階への指摘

前の段階への指摘は無い。

- 往復: 1回で収束 / 未解決: 0件
