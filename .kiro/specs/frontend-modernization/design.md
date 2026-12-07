# 設計

## 概要

この設計は、KeirekiPro の画面(frontend)の部品と道具を入れ替える。開発者と CI は、Node.js の 26 と pnpm の 11 の最新の版で frontend を組み立てる。型のチェックは TypeScript の 7 に、lint は oxlint に、書式は oxfmt に替わる。テストの道具は今の道具の最新の版に上がる。

Claude は、画面の部品のうち、MUI、Emotion、MUI X の日付の部品、dayjs、TanStack Query、React、React Router だけを残す。axios と axios-auth-refresh は、ブラウザの標準の要求の仕組み fetch で作る共通の部品 apiClient に替わる。backend とやり取りする型と要求を送る関数は、orval が backend の OpenAPI の定義から作る。そのほかの消す部品は、ブラウザの標準の仕組みと、MUI の部品の上に作る自前のコードに替わる。

入れ替えで品質の基準と検査の仕組みを弱めないために、Claude は、最初の PR で今の画面の動きを記録する仕組みを作る。

## 作るものと作らないもの

### 作るもの

- 開発者のコンテナと CI の Node.js の 26 と pnpm の 11.29.0 への切り替え
- 型のチェック、lint、書式の道具を入れ替えることと、テストの道具と使われていないコードを見つける道具の版を上げること
- 自前の要求の共通の部品 apiClient と、orval が作る型と要求を送る関数
- 消す部品の代わりに作る、次の9つの自前の部品
  - 状態の仕組み
  - ファイルの保存
  - 2段階認証の番号の入力欄
  - エラーを受け止める部品
  - 色を選ぶ欄
  - ファイルのドロップの欄
  - 入力が止まるまで待つ処理
  - Google Analytics の送信
  - GitHub と Google の公式の記号
- 画面のコードの書き方の、公式の文書が勧める書き方への書き換え
- 入れ替えの前とあとを比べるもの: 画面が送る要求を記録し、画面の写真を撮る、比べる E2E のテストと、開発のコマンドの時間の測定
- 品質を守る検査の仕組みを新しい道具に合わせることと、道具の名前を書いた文書を書き換えること
- 入れ替えの作業中に見つけた、すぐ直せる不具合の直し

### 作らないもの

- backend、terraform、backend の API の変更。`backend/api/openapi.yaml` も変えない
- 機能の追加と、画面の見た目と操作をわざわざ良くする変更
- 画面の配信の形の変更。組み立てたファイルを S3 に置き、CloudFront から配信する形を続ける
- 部品の保守の状態を定期的に見直す新しい仕組み
- pnpm を 12 に上げること。Node.js と pnpm を、ほかの仕組みに替えること
- React Compiler と Vite+ の導入
- 入力の欄の値を持つ部品とデータの形を確かめる部品の導入

## 使う既存の仕組み

- 品質チェックの1回きりのコンテナを動かす仕組み `run-check.sh`。開発者のコンテナのイメージに pnpm が入っていることを前提にする
- CI のワークフロー ci.yaml の frontend の品質チェックと E2E のテスト。検査の名前は変えない
- CI の道具の版を上げるワークフローと、版を書いた場所の一覧 `.github/ci-tool-versions.json`。Node.js の 26 の中の版の更新に使う
- Dependabot と、その設定のファイル。部品の版の更新と脆弱性の警告に使う
- 検査を外す注釈を見つける検査 escape-hatch、新しい部品を見つける検査 dependency-gate、公開から72時間待つ検査 dependency-cooldown、新しい脆弱性を見つける検査 dependency-review
- 本番に画面を配るワークフロー。CI が作った組み立ての成果物を S3 に置く
- `backend/api/openapi.yaml`。型と関数を作る元として読むだけにする

依存の向きは、画面のコードから orval が作ったファイルへ、orval が作ったファイルから apiClient への一方向にする。apiClient は、機能のまとまり(`src/features/`)を読み込まない。

## 設計を見直すきっかけ

- `backend/api/openapi.yaml` の形が変わったとき。orval が作るファイルが変わる。作ったファイルを作り直していない PR は、CI が止める
- apiClient の呼び出し方の取り決め(引数の形、返す値の形、投げるエラーの形)が変わったとき。orval が作る関数とすべての画面のコードが、この取り決めに頼っている
- 保存の名前 `theme-storage` と `auth-storage` と、保存の形を変えるとき。利用者のブラウザに保存した設定が読めなくなる
- oxlint の ESLint の追加の決まりを動かす仕組みが試しの段階を抜けるか、なくなったとき。jest-dom の決まりの扱いを見直す
- Stryker が TypeScript の 7 の型の設定を読めるようになったとき。設定の書き換えを止めた回り道を消せる
- GitHub が pnpm の 12 の部品の版の一覧の読み取りを直したとき。pnpm の 12 への上げを考え直す

## プロジェクトの決まりを守っているか

- frontend の機能ごとの境界: apiClient、状態の仕組み、自前の共通の部品は `src/lib/` と `src/hooks/` と `src/components/` に置き、機能のまとまりを読み込まない。orval が作るファイルは `src/lib/api/generated/` に置く。画面のコードは、機能のまとまりの入口のファイルを通して使う。境界の決まりは oxlint の `no-restricted-imports` で引き続き守らせる
- frontend の状態の持ち方: backend から取るデータは TanStack Query に置く。画面の中だけで持つ状態は、Zustand の代わりの自前の状態の仕組みに置く。入力の欄の値は、今と同じく欄を描くコードの中で持つ。この決まりを書いた `.kiro/steering/tech.md` と `frontend/CLAUDE.md` は、自前の状態の仕組みに置く決まりに書き換える
- 新しいライブラリの追加: 画面の部品は足さない。開発のときだけ使う道具として、oxlint、oxlint-tsgolint、oxfmt、orval、Node.js の型 `@types/node` を足す。ほかの選択肢と比べた結果は全体の構成の節に書く。`frontend/pnpm-workspace.yaml` は、部品の差分ファイルと版の上書きを消し、jest-dom の追加の決まりの依存の宣言を直す設定を足すために変える。`frontend/pnpm-workspace.yaml` を変える PR は、所有者が承認するまでマージされない
- 品質チェックの設定: lint、書式、型のチェック、テスト、Stryker、knip、orval の設定のファイルと、`.github/` と `.claude/` の下のファイルを変える。Claude は、これらのファイルの中身を作る。所有者は、Claude が作った中身をコマンドで置く。変更の一覧は、道具ごとの設定のファイルの一覧と、変えるワークフローとスクリプトの一覧の節に書く
- 使う外部の機能がこのリポジトリで使えるか: Dependabot は pnpm の 11 を正式に支えている。CI の E2E のテストは今の GitHub のホストの実行環境で Playwright の Chromium を入れて動いている。新しく頼る外部のサービスは無い
- 関係のない項目: backend のコードを置く層、データベースの表の形

## 全体の構成

```mermaid
flowchart TB
    Pages[画面のコード]
    Generated[orval が作った型と関数]
    Query[TanStack Query]
    ApiClient[apiClient]
    Store[自前の状態の仕組み]
    Parts[自前の部品]
    MUI[MUI と MUI X]
    Fetch[ブラウザの fetch]
    Backend[backend の API]
    GA[Google の測定の仕組み]
    OpenAPI[OpenAPI の定義]
    Orval[orval]

    Pages --> Generated
    Pages --> Store
    Pages --> Parts
    Parts --> MUI
    Pages --> MUI
    Generated --> Query
    Generated --> ApiClient
    ApiClient --> Store
    ApiClient --> Fetch
    Fetch --> Backend
    Pages --> GA
    OpenAPI --> Orval
    Orval --> Generated
```

Claude は、画面の土台として、今の React、React Router、Vite、MUI を最新の版に上げて使い続ける。

要求を送る部品は、apiClient の1つにまとめる。今の frontend が axios で作っている3つの要求の部品の違いは、Cookie を送るかどうかと、トークンを取り直すかどうかだけである。apiClient は、ログインが要る要求の関数 `protectedFetch` と、ログインが要らない要求の関数 `publicFetch` を出す。orval は、この2つの関数を呼んで要求を送る関数を作る。

型と関数を作る道具は orval にする。orval は TypeScript の 7 で動き、TanStack Query の関数も作る。型だけを作る openapi-typescript は、更新が止まり、TypeScript の 7 で動かないので採らない。

lint の道具は oxlint に、書式の道具は oxfmt にする。oxlint は、型を使う決まりを oxlint-tsgolint で TypeScript の 7 の型の仕組みの上で動かす。ESLint の 10 と Prettier に上げる案は、追加の決まりが ESLint の 10 に対応せず、型の決まりの道具が TypeScript の 7 に対応しないので採らない。Biome に替える案は、配置の決まりと確認の文の無いテストを見つける決まりが無いので採らない。oxlint と ESLint を両方使う案は、2つの設定と部品の差分ファイルが残るので採らない。

**使う技術**:
- 実行環境: Node.js 26.14.0(イメージ `node:26.14.0-bookworm-slim`)と pnpm 11.29.0。開発者のコンテナと CI で frontend を組み立て、確かめる
- 画面の土台: React 19.3.1 と React Router 8.5.3。画面の中で行き先を切り替える使い方を続ける
- 画面の部品: MUI 9.6.0、Emotion、MUI の絵の記号、MUI X の日付の部品 9.19.0、dayjs、TanStack Query 5.108.5 とその開発用の画面
- 組み立て: Vite 8.4.1 と React のための追加の道具 6.3.1
- 型のチェック: TypeScript の 7 の最新の版。道具の名前は今と同じ `tsc`
- lint と書式: oxlint 1.96.0、oxlint-tsgolint 7.0.2009、oxfmt 0.81.0、jest-dom の ESLint の追加の決まり
- テスト: Vitest 5.1.2 とその割合を測る追加の道具、happy-dom 21.0.4、Testing Library 16.3.3、jest-dom 8.0.0、user-event 14.6.14、Playwright 1.65.2、Stryker 10.1.1、knip 6.52.0
- 型と関数を作る道具: orval 8.52.0
- Node.js の型: `@types/node` 26.6.11

版は、2026-12-06 に npm のレジストリで確かめた最新の版である。実装のときに新しい版が出ていれば、Claude は、公開から72時間が経った最新の版を使う。

## ファイルの構成

`frontend/` を起点のパスで書く。

Claude が新しく作るファイル:

- `frontend/src/lib/apiClient.ts`: backend に要求を送る共通の部品。`protectedFetch`、`publicFetch`、`ApiError`、`isApiError`、`isAbortError` を出す
- `frontend/src/lib/apiErrorHandler.ts`: エラーの答えに応じて画面を動かす処理
- `frontend/src/lib/csrf.ts`: Cookie `XSRF-TOKEN` を読む処理
- `frontend/src/lib/api/generated/`: orval が作る型と関数。API の機能のまとまり auth、users、resumes、masters ごとに1つのディレクトリになる。手でコードを書かない
- `frontend/src/lib/store.ts`: 自前の状態の仕組み `createStore` と、ブラウザに保存する `persist`
- `frontend/src/lib/analytics.ts`: Google の測定の仕組みを読み込み、画面の移動を送る処理
- `frontend/src/lib/saveFile.ts`: ファイルを保存させる処理
- `frontend/src/hooks/useDebounce.ts`: 入力が止まるまで待つ `useDebouncedCallback` と `useDebouncedValue`
- `frontend/src/components/errors/ErrorBoundary.tsx`: エラーを受け止める部品
- `frontend/src/components/ui/OtpInput.tsx`: 2段階認証の番号の入力欄
- `frontend/src/components/ui/ColorPicker.tsx`: 色を選ぶ欄
- `frontend/src/components/ui/FileDropZone.tsx`: ファイルをドラッグとドロップで選ぶ欄
- `frontend/src/assets/brand/github-mark.svg`、`github-mark-white.svg`、`google-g.svg`: GitHub と Google が配る公式の記号
- `frontend/src/components/ui/BrandIcon.tsx`: 公式の記号を画面の色の設定に合わせて出す部品
- 上の新しいファイルのそれぞれのテスト: 同じ階層の `__tests__/` に置く
- `frontend/orval.config.ts`: orval の設定(品質チェックの設定のファイル)
- `frontend/.oxlintrc.json`: oxlint の設定(品質チェックの設定のファイル)
- `frontend/.oxfmtrc.json`: oxfmt の設定(品質チェックの設定のファイル)
- `frontend/e2e/regression/regression.spec.ts`: 入れ替えの前とあとを比べる E2E のテスト
- `frontend/e2e/regression/fixtures.ts`: 比べる E2E のテストが backend の代わりに返す答え
- `frontend/e2e/regression/operations.ts`: API を呼ぶ操作の一覧と、それぞれの操作の手順
- `frontend/e2e/regression/baseline/requests.json`: 入れ替えの前に記録した要求と Google Analytics の情報
- `frontend/e2e/regression/baseline/screenshots/`: 入れ替えの前に撮った19の行き先の画面の写真。行き先と幅ごとに1つの PNG のファイル
- `frontend/lint-samples/src/`: lint の決まりに反するコードの見本。決まりの対象のパスを再現したディレクトリの形で置く
- `frontend/lint-samples/tsconfig.json`: 見本に型を使う決まりを当てるための型のチェックの設定(品質チェックの設定のファイル)
- `frontend/src/test/lintRules.test.ts`: 見本ごとに、lint が失敗するか警告を出して成功するかを確かめるテスト
- `frontend/src/lib/api/formData.ts`: orval が作る multipart の本文の作り方が今と違うときだけ作る、本文の作り方。multipart の本文は、要求の本文を名前の付いた部分に分け、文字の値とファイルを一緒に送る形である
- `.kiro/specs/frontend-modernization/timing.md`: 入れ替えの前とあとに測った時間の表

Claude が変えるファイル:

- `frontend/src/features/*/api/` の45個のファイル: 消す。orval が作った関数に替える
- `frontend/src/features/*/hooks/`、`frontend/src/hooks/`、`frontend/src/routes/AppLoader.tsx`: axios の関数と手で書いた API の関数を、orval が作った関数に替える
- `frontend/src/lib/` の axios の部品の5つのファイルとそのテスト: 消す。`queryConfig.ts` は残す
- `frontend/src/types/axios.d.ts`: 消す。`frontend/src/types/` の手で書いた API の型のうち、orval が作った型で置き換えられるものも消す
- `frontend/src/stores/` の5つのファイルと `frontend/src/features/resume/stores/resumeStore.ts`: Zustand を自前の状態の仕組みに替える。外から見える関数の名前は変えない
- `frontend/src/test/testUtils.tsx`: axios のヘッダの型を消し、状態を戻す処理を自前の状態の仕組みに合わせる
- `frontend/src/features/auth/components/TwoFactorForm.tsx`、`LoginForm.tsx`、`frontend/src/features/user/components/AuthProviderField.tsx`、`frontend/src/features/resume/components/backup/RestoreSection.tsx`、`frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx`、`frontend/src/providers/AppProvider.tsx`、`frontend/src/hooks/useGoogleAnalytics.tsx`、`frontend/src/features/resume/hooks/useAutoSave.ts`、`useBackupResume.ts`、`useExportResume.ts`、`useResumePdfPreview.ts`、`frontend/src/features/resume/components/resume-list/ResumeListContainer.tsx`、`frontend/src/features/resume/utils/notFoundError.ts`: 消す部品の代わりに自前の部品を使う
- `frontend/src/features/auth/components/LoginContainer.tsx`: ログインの失敗が 409 かを、axios の `AxiosError` の `response.status` と `response.data.kind` の代わりに、`ApiError` の `status` と `data` の `kind` で読む。今の 409 のテスト `LoginContainer.test.tsx` を、apiClient を差し替える形に書き直して通す
- `frontend/src/features/user/types/userState.ts`: `enum` を定数のオブジェクトとその値の型の組に書き換える
- `frontend/src/components/ui/TextField.tsx`、`frontend/src/features/resume/components/resume/BottomMenu.tsx`、`frontend/src/components/errors/ErrorBunner.tsx`: `forwardRef` を使わず `ref` を引数で受ける形に書き換える
- `frontend/src/features/resume/utils/index.ts`、`BottomMenu.tsx`、`ErrorBunner.tsx`: React の既定の読み込みを、使う名前だけの読み込みに書き換える
- `frontend/src/**/*.test.ts`、`frontend/src/**/*.test.tsx`: Vitest の 5 の書き方に合わせる
- `frontend/src/components/dnd/`: どこからも使われていないドラッグの記号の部品のディレクトリを消す
- `frontend/package.json`: 部品と道具の版、`packageManager`、コマンドの中身を変える。コマンドの名前は変えない
- `frontend/pnpm-lock.yaml`: 部品の版の一覧を作り直す
- `frontend/pnpm-workspace.yaml`: 部品の差分ファイルと要らなくなった版の上書きを消し、jest-dom の追加の決まりの依存の宣言を直す設定を足す
- `frontend/patches/` の5つのファイル: 消す
- `frontend/eslint.config.js`、`frontend/.prettierrc`: 消す
- `frontend/vite.config.ts`、`frontend/tsconfig.app.json`、`frontend/tsconfig.node.json`、`frontend/tsconfig.json`、`frontend/stryker.config.json`、`frontend/knip.json`、`frontend/playwright.config.ts`、`frontend/vitest-setup.ts`、`frontend/src/vite-env.d.ts`: 新しい道具の版に合わせる
- `frontend/.gitignore`: Stryker の作業のフォルダ `.stryker-tmp/`、Stryker の報告 `reports/`、Vitest の記録 `.vitest/` を足す
- `frontend/e2e/smoke.spec.ts`: axios の名前を書いた説明の文を直す
- `docker/frontend/Dockerfile`: Node.js の 26 のイメージと、pnpm の入れ方を変える
- `compose.yaml`: frontend のサービスに、`./backend/api` を `/home/node/backend/api` へ読み取りだけでつなぐ。今の frontend のコンテナは、`./frontend` を `/home/node/app` につなぐだけである。`./backend/api` をつながないと、orval は、コンテナの中から設定の `../backend/api/openapi.yaml` を読めず、型と関数を作れない。品質チェックの1回きりのコンテナも、その作業フォルダの `compose.yaml` の frontend のサービスで動くので、orval は、そのコンテナの中でも `../backend/api/openapi.yaml` を読める
- `docker/frontend/.devcontainer/devcontainer.json`: エディタの拡張と設定を oxc の拡張に替える
- 変えるワークフローとスクリプトの一覧の節に書いた `.github/` と `.claude/` の下のファイル
- 書き換えるファイルの一覧の節に書いた文書

## 処理の流れ

次の図は、ログインが要る要求でログインの期限が切れたときの流れを示す。

```mermaid
sequenceDiagram
    participant Caller as 画面のコード
    participant Client as apiClient
    participant API as backend
    Caller->>Client: protectedFetch
    Client->>API: 元の要求
    API-->>Client: 401
    alt 取り直しが動いていない
        Client->>API: POST auth token refresh
    else 取り直しが動いている
        Client->>Client: 動いている取り直しを待つ
    end
    alt 取り直せた
        Client->>API: 元の要求を1回だけ送り直す
        API-->>Client: 答え
        Client-->>Caller: 答え
    else 取り直せなかった
        Client->>Client: 共通のエラーの扱い
        Client->>Client: 知らせを残し ログアウトし ログインの画面に移る
        Client-->>Caller: 取り消しとして失敗
    end
```

- apiClient は、動いているトークンの取り直しを、1つの Promise として持つ。Promise は、処理が終わったときに結果を受け取れる、JavaScript の値である。取り直しが動いている間に 401 が返った要求も、取り直しが動いている間に始まった要求も、同じ Promise を待つ。apiClient は、取り直しの要求を、同時に1つしか送らない
- 送り直した要求が 401 を返したときは、apiClient は、もう取り直さず、その失敗を共通のエラーの扱いに渡す
- 画面のコードは、起動のときの利用者の情報の取得 `GET /api/users/me` を、`skipAuthRefresh: true` を付けて呼ぶ。apiClient は、この要求が 401 を返しても、今と同じくトークンを取り直さない
- apiClient は、トークンを取り直すときに、要求 `POST /api/auth/token/refresh` を、Cookie を付け、本文 `null` を JSON として送る

## 部品

### apiClient(backend に要求を送る共通の部品)

対応する要件: 1.2, 1.3, 1.4, 6.3, 14.2

**役割**: apiClient は、画面から backend へのすべての要求を、ブラウザの fetch で送る。CSRF の対策のヘッダを付けること、トークンを取り直すこと、エラーの答えに応じて画面を動かすことを受け持つ。CSRF とは、ほかのサイトが、ログインしている利用者のブラウザに、利用者の意図しない要求を backend へ送らせる攻撃を指す。答えを待つ時間に上限を設けない。トークンの取り直しのほかで、失敗した要求を送り直さない。要求の形は、今の axios が実際に送る形と同じにする。

**使う部品**: orval が作った関数が apiClient を呼ぶ。apiClient は、ブラウザの fetch、自前の状態の仕組みの利用者の認証の状態とエラーの文の状態と通知の状態、行き先の定義 `paths`、知らせの文の定義を使う。

**呼び出し方**:

- `protectedFetch<T>(url: string, options: ApiRequestInit): Promise<ApiResponse<T>>`: ログインが要る要求を送る。Cookie を送り(`credentials: "include"`)、401 のときはトークンを取り直す
- `publicFetch<T>(url: string, options: ApiRequestInit): Promise<ApiResponse<T>>`: ログインが要らない要求を送る。Cookie を送る。401 でもトークンを取り直さない
- `ApiRequestInit` は、fetch の `RequestInit` に次の3つを足した型である
  - `accept?: string`: ヘッダ Accept の値。無いときは axios の初めの値 `application/json, text/plain, */*` を付ける
  - `responseType?: "json" | "blob"`: `blob` のときは本文を Blob で返す
  - `skipAuthRefresh?: boolean`: 401 のときにトークンを取り直さない
- `ApiResponse<T>` は `{ data: T; status: number; headers: Headers }` である。orval が作る関数の戻り値の形と同じにする
- apiClient は、成功(状態の番号が 200 から 299)のときだけ値を返す。それ以外は `ApiError { status: number; data: unknown; headers: Headers }` を投げる。答えが返らないときは `ApiError` の `status` を 0 にする。呼び出した側が取り消したときは、fetch が投げる `AbortError` をそのまま投げる。呼び出した側は、`isApiError` と `isAbortError` で、`ApiError` と `AbortError` を見分ける
- apiClient は、環境の値 `VITE_API_URL` の末尾の `/` を除いたものに、orval が作るパスの先頭の `/api` を除いたものをつないで、宛先を作る。この宛先は、今の要求と同じ URL になる
- 本文とヘッダ Content-Type は、axios と同じく次のように付ける
  - 本文が FormData のとき: 本文をそのまま渡し、Content-Type を付けない。ブラウザが `multipart/form-data; boundary=...` を付ける
  - 本文が無いとき: 本文も Content-Type も付けない
  - 本文が JSON の文字列のとき: Content-Type に `application/json` を付ける
- apiClient は、Cookie `XSRF-TOKEN` を名前どおりに読み、URL の符号を戻した値を、CSRF の対策のヘッダ `X-XSRF-TOKEN` に付ける。Cookie が無いときは付けない。ログインが要る要求では、Cookie があればいつも付ける。ログインが要らない要求とトークンを取り直す要求では、宛先が画面と同じ宛先(`location.origin`)のときだけ付ける。本番では画面と API が同じ宛先なので、今の axios と同じく3種類の要求のすべてに付く
- 答えの本文は、`responseType` が `blob` なら Blob で読む。そのほかは文字列で読み、JSON として読めれば JSON の値にし、読めなければ文字列のままにする。本文が空なら空の文字列にする

**状態の持ち方**: apiClient は、処理の流れの節に書いたトークンの取り直しの Promise を、取り直しが終わったら消す。

**失敗したとき**: apiClient は、要求が失敗したときに、共通のエラーの扱いを次の順に当てる。この扱いは、トークンの取り直しの要求が失敗したときにも、取り直しの失敗の扱いより先に当てる。

1. 取り消し(`AbortError`): 何もせずに投げ直す
2. 答えが返らない: サーバーのエラーの画面 `paths.serverError` に `location.assign` で移る
3. 400 か 404 で本文があるとき: 本文の `message` と `errors` をエラーの文の状態に入れる。本文が Blob で、その種類が JSON のときは、Blob を読んで JSON にしてから入れる
4. 403: ログアウトの状態にし、最初の画面 `paths.top` に `location.replace` で移る
5. 500: サーバーのエラーを知らせる通知を出す
6. 502、503、504: メンテナンスの画面 `paths.maintenance` に `location.assign` で移る

トークンを取り直せなかったときは、apiClient は、共通のエラーの扱いのあとに、sessionStorage の `global-toast` に知らせの文「ログインセッションの有効期限が切れました。もう一度ログインしてください。」を残し、ログアウトの状態にし、ログインの画面 `paths.login` に `location.replace` で移る。取り直しを待っていた要求は、取り消しとして失敗させ、画面にエラーを出さない。

### orval が作る型と関数(OpenAPI の定義から作るファイル)

対応する要件: 14.1, 14.2, 14.3, 14.4, 14.5, 14.6, 14.7, 14.8

**役割**: orval は、`backend/api/openapi.yaml` から、データの型、要求を送る関数、TanStack Query で使う関数を作る。Claude は、手で書いた API の関数と型のうち、作った型と関数で置き換えられるものを消す。orval は、作ったファイルを `src/lib/api/generated/` に置く。Claude は、`src/lib/api/generated/` に手でコードを書かない。

**いつ動くか**: 開発者と Claude が `pnpm run generate:api` を打ったとき。CI の frontend の品質チェックでも動く。開発者のコンテナでは、`compose.yaml` でつないだ `/home/node/backend/api` を、`/home/node/app` から見た `../backend/api` として読む。CI はリポジトリの全体を取り出すので、同じ相対のパスで読める。

**使う部品**: orval。作った関数は、apiClient の `protectedFetch` と `publicFetch` と TanStack Query だけを読み込む。

**呼び出し方**: 設定 `orval.config.ts` は次のとおりにする。

- `input.target`: `../backend/api/openapi.yaml`
- `output.target`: `src/lib/api/generated`、`output.mode`: `tags-split`、`output.client`: `react-query`、`output.httpClient`: `fetch`、`output.clean`: `true`
- `output.override.mutator`: `src/lib/apiClient.ts` の `protectedFetch`
- `output.override.tags.auth.mutator`: `publicFetch`。auth のまとまりの要求は、ログインが要らない要求である
- `output.override.operations.logout.mutator`: `protectedFetch`。ログアウトは auth のまとまりにあるが、今と同じくログインが要る要求として送る
- `output.override.fetch.includeHttpResponseReturnType`: `true`。ファイルの名前を答えのヘッダ Content-Disposition から取るためである
- `output.override.fetch.forceSuccessResponse`: `true`。失敗の答えは apiClient が `ApiError` として投げる

画面のコードは、書き出しの要求とバックアップの要求で、Accept と `responseType: "blob"` を、作った関数の第2引数(`request`)で渡す。Accept は、今と同じく、設定を付けずに書き出す要求で `application/pdf, application/json` か `text/markdown, application/json`、バックアップの要求で `application/json` にする。

利用者の情報の更新は、multipart の本文で送る。orval が作る本文の作り方が今と違う形になるときは、Claude は、`output.override.formData` に自前の本文の作り方 `src/lib/api/formData.ts` を渡す。今の形は、値がある項目だけを、`username`、`profileImage`、`twoFactorAuthEnabled` の順に入れ、`twoFactorAuthEnabled` は `true` か `false` の文字列にする形である。Claude は、違うかどうかを、比べる E2E のテストの要求の記録で確かめる。

**失敗したとき**: `backend/api/openapi.yaml` の定義が、backend が実際に返す答えと食い違うと分かったときは、Claude は定義を直さずに止まり、食い違う API と、定義と実際の答えの違いを所有者に報告する。

### 作り直しの検査(作ったファイルが定義と合っているかを確かめる手順)

対応する要件: 14.5

**役割**: この検査は、`backend/api/openapi.yaml` を変えたのに作ったファイルを作り直していない PR を止める。

**いつ動くか**: CI の frontend の品質チェックの中で、部品を入れたあと、書式の確認の前に動く。Claude は、ci.yaml の、frontend の品質チェックを動かす条件のパスに `backend/api/openapi.yaml` を足した中身を作る。所有者は、その中身をコマンドで ci.yaml に置く。こうすると、CI は、定義だけを変えた PR でも、この検査を動かす。

**呼び出し方**: CI は、`pnpm run generate:api` を打ち、`git diff --exit-code -- src/lib/api/generated` で差分を探す。差分が見つかったら、この検査は失敗する。この設計は、この検査を、マージの前に通らなければならない frontend の品質チェックの中の1つの手順にする。そのため、検査の名前は増えない。

### 実行環境(Node.js と pnpm)

対応する要件: 2.1, 2.2, 2.3, 2.4, 12.3, 12.4

**役割**: 開発者のコンテナと CI が、同じ Node.js の 26 の版と同じ pnpm の版で frontend を組み立てる。

**呼び出し方**:

- 開発者のコンテナのイメージは `node:26.14.0-bookworm-slim` に、そのときのダイジェストを付けて書く。ダイジェストは、イメージの中身から計算した値で、書いた値と同じ中身のイメージだけが使われる。Node.js の 26 のイメージには Corepack が無いので、pnpm は npm で入れる。Corepack は、pnpm のような部品を入れる道具を、決めた版で入れる仕組みである。Dockerfile は、`frontend/package.json` を組み立ての中に写し、欄 `packageManager` の値(`pnpm@11.29.0`)を読み、`npm install -g --ignore-scripts <その値>` で入れる。組み立ての起点はリポジトリの最上位なので、Dockerfile から `frontend/package.json` を写せる
- CI は、今と同じく、pnpm を入れる action が `frontend/package.json` の `packageManager` から版を読む。CI の Node.js の版は 26.14.0 にする
- pnpm の版は `packageManager` の1か所に書き、Dockerfile には書かない。pnpm の 11 は、`packageManager` の版と違う版で動いたときに、書かれた版を取ってきて動く(設定 `pmOnFail` の初めの値 `download`)。そのため、`packageManager` を上げたあとに開発者のコンテナを組み立て直していなくても、品質チェックは `packageManager` の版で動く
- Claude は、Node.js を 24 から 26 へ上げる1つの PR に、次の4つのファイルの書き換えを入れる。4つのファイルは、変えるワークフローとスクリプトの一覧の節で Node.js の版を 26.14.0 にする3つのファイルと、`docker/frontend/Dockerfile` である。CI の道具の版を上げるワークフローは、開発者のコンテナと CI の Node.js の主の版が違うと失敗する。主の版は、24 や 26 のような、版の番号の最初の数である。そのため、Node.js を 24 から 26 へ上げるときだけは、CI の道具の版を上げるワークフローを使わずに、1回だけ手で版を書き換える。`.github/` の下は所有者のコマンドで書き換える。そのあとは、今の CI の道具の版を上げるワークフローが 26 の中で版をそろえて上げる
- pnpm の版の上げ方: Dependabot が `packageManager` の版を上げる PR を作る。ほかのファイルは書き換えない。開発者のコンテナと CI は、どちらも `packageManager` から版を読むので、同じ版になる

**失敗したとき**: pnpm の 11 の最新の版が Node.js の 26 で動かないと分かったときは、Claude は止まり、所有者に報告する。

### 版の更新と脆弱性の警告(Dependabot の設定)

対応する要件: 12.1, 12.2, 12.5

**役割**: 入れ替えのあとも、Dependabot が frontend の部品と道具の版を上げる PR を作り、脆弱性の警告を出す。

**呼び出し方**: Dependabot の設定のファイルの frontend の欄は、今のディレクトリと仕組みのまま残す。pnpm に対する説明の文を、GitHub が 2026-10-20 に pnpm の 11 と 12 を正式に支えると知らせたことと、2026-11-03 に複数の文書の形の部品の版の一覧の不具合を直したことに書き直す。pnpm を 11 に留めているので、部品の版の一覧は今と同じ形で、本番で動く部品と開発のときだけ使う部品の分け方は今と同じになる。グループの設定に ESLint の部品の名前を書いているときは、新しい道具の名前に替える。

### 画面の土台と組み立て(React、React Router、Vite、TypeScript)

対応する要件: 3.1, 3.2, 3.3, 3.4, 3.5

**役割**: Claude は、React、React Router、Vite、React のための Vite の追加の道具を最新の版に上げる。型のチェックの道具を TypeScript の 7 に替える。

**呼び出し方**:

- コマンド `typecheck` は今と同じ `tsc -b`、`build` は今と同じ `tsc -b && vite build` にする。TypeScript の 7 の道具の名前は `tsc` である
- TypeScript の 7 で初めの値が変わる `types` は、`tsconfig.app.json` に `["vite/client", "vitest/globals"]` を、`tsconfig.node.json` に `["node"]` を書く。Node.js の型 `@types/node` は今の `frontend/package.json` に無いので、開発のときだけ使う部品として足す。足さないと、`tsconfig.node.json` の `types` の `node` が見つからず、`typecheck` が失敗する
- `tsconfig.node.json` の `include` は、今の `vite.config.ts` に、`orval.config.ts` と `src/test/lintRules.test.ts` を足す。`tsconfig.app.json` の `exclude` に `src/test/lintRules.test.ts` を書く。lint の決まりの確認のテストは、Node.js の機能で oxlint を動かす。そのため、型のチェックは、このテストを Node.js の型で調べる。このテストは `vitest` から関数を読み込み、`@/` の読み込みを使わない。`tsconfig.node.json` には、全体の変数の型 `vitest/globals` と `@/` の読み替えが無いためである
- Vite の組み立ての分け方は、今の `manualChunks` の3つの組 `vendor-mui`、`vendor-query`、`vendor` を、`build.rolldownOptions.output.codeSplitting.groups` に書き直す
- Stryker の型の設定の書き換えは、`"tsconfigFile": "no-tsconfig-rewrite"` で止める

### lint と書式(oxlint と oxfmt)

対応する要件: 4.1, 4.2, 4.3, 4.4, 4.5, 8.2

**役割**: oxlint は lint を行い、oxfmt は書式の確認と読み込みの行の並べ替えを行う。oxlint は、今の lint が見つける9つの決まりを引き続き見つける。

**呼び出し方**:

- コマンド `lint` は `oxlint --type-aware ./src`、`lint:fix` は `oxlint --type-aware --fix ./src`、`format` は `oxfmt --check ./src`、`format:fix` は `oxfmt ./src` にする
- `.oxlintrc.json` は、決まりの組(categories)を入れず、決まりを名前で1つずつ書く。今の決まりのうち oxlint に同じ決まりがある127の決まりを、今エラーにしている決まりはエラーに、今警告にしている決まりは警告にして書く。追加の決まりの仕組み(plugins)は、typescript、react、jsx-a11y、import、vitest を使う。jest-dom の決まりは、ESLint の追加の決まりを動かす仕組み(jsPlugins)で動かす
- 9つの決まりは、次のように書く
  - 配置の決まり: `no-restricted-imports` の `patterns` を、`overrides` でディレクトリごとに書く。機能のまとまりのファイルには、ほかの機能のまとまりを `@/features/<名前>` と相対のパス `^(\.\./)+<名前>(/|$)` で読み込むことを禁じる。共通の部分(`src/components`、`src/config`、`src/hooks`、`src/lib`、`src/providers`、`src/types`、`src/utils`)には、`src/features` を、`@/features` と相対のパス `^(\.\./)+features(/|$)` で読み込むことを禁じる。oxlint は読み込みの文字列を書いたとおりに照らすので、パスの照らし方は `regex` で書く
  - 入口のファイルを通さない読み込み: 機能のまとまりの外のファイルに、`^@/features/[^/]+/.+` の読み込みを禁じる
  - 確認の文の無いテスト: `vitest/expect-expect` をエラーにし、確認を中で行う手伝いの関数の名前に当てはまる形を、`assertFunctionNames` に書く。対象はテストのファイルだけにする
  - フックの決まり: `react/rules-of-hooks` をエラーに、`react/exhaustive-deps` を警告にする
  - 使いやすさ: jsx-a11y の今の推奨の決まりを、今エラーにしている決まりはエラーに、今警告にしている決まりは警告にして書く
  - 型だけの読み込み: `typescript/consistent-type-imports` をエラーにする
  - 使うのをやめる書き方: `typescript/no-deprecated` をエラーにする。型を使う決まりである
  - 使っていない変数と読み込み: `no-unused-vars` をエラーにする
  - console と debugger: `no-console` と `no-debugger` を警告にする
- `.oxfmtrc.json` は、今の Prettier の設定と同じ値にする: `printWidth` 120、`tabWidth` 4、`useTabs` false、`semi` true、`singleQuote` false、`jsxSingleQuote` false、`trailingComma` `all`、`bracketSpacing` true、`bracketSameLine` false、`arrowParens` `always`、`endOfLine` `lf`、`htmlWhitespaceSensitivity` `css`。読み込みの行の並べ替えは `sortImports` で行う
- orval が作ったファイルは、`.oxlintrc.json` と `.oxfmtrc.json` の `ignorePatterns` に `src/lib/api/generated/**` を書き、lint と書式の確認の対象から外す。要件14の受入基準8が外すことを認めている。orval が作るファイルは `.oxfmtrc.json` の書式にならないので、外さないとコマンド `format` が失敗する。作ったあとに書式を整える案は、作り直しの検査が、整える手順まで同じに動かさないと差分を見つけるので採らない。型のチェックは、作ったファイルも今と同じく調べる
- `frontend/pnpm-workspace.yaml` の `packageExtensions` で、jest-dom の追加の決まりが求める eslint を、任意の依存(`peerDependenciesMeta.eslint.optional: true`)にする

**失敗したとき**: jest-dom の決まりが、ESLint の追加の決まりを動かす仕組みで動かなくなることがある。そのときは、Claude は、jest-dom の決まりを消し、消す lint の決まりの一覧の節に足す。要件4の受入基準3は、この仕組みで動かない決まりを消してよいと決めている。

### lint の決まりの確認(反するコードの見本)

対応する要件: 8.2

**役割**: テスト `lintRules.test.ts` は、9つの決まりのそれぞれについて、反するコードを書くと lint が失敗すること、フックの依存の配列の決まりと console と debugger の決まりは警告を出して成功で終わることを確かめる。

**呼び出し方**: 決めることは、次の7つである。

- 見本のファイルを `frontend/lint-samples/src/` の下に、決まりの対象のパス(たとえば `features/<名前>/`)を再現したディレクトリの形で置く
- `.oxlintrc.json` の `overrides` の対象のパスは `**/src/features/**` のように `**/` から書き、`src/` の下のファイルと見本の両方に当たるようにする
- 配置の決まりの見本には、機能のまとまりの間の読み込みと、共通の部分から機能のまとまりへの読み込みを、`@/features` の形と相対のパスの形の両方で置く
- 型を使う決まりの見本のために、見本のディレクトリに型のチェックの設定 `frontend/lint-samples/tsconfig.json` を置く
- 確認は、見本のファイルを1つずつ `.oxlintrc.json` で oxlint にかけ、終わりの番号と出た決まりの名前を比べる Vitest のテスト `frontend/src/test/lintRules.test.ts` にする
- テストは、ブラウザの代わりの環境でなく Node.js の環境で流す
- 見本は `src/` の外にあるので、コマンド `lint`、`format`、`typecheck` の対象に入らない。対象から外す設定は足さない

### テストの道具(テストを流す道具と使われていないコードを見つける道具を最新の版に上げる手順)

対応する要件: 5.1

**役割**: Claude は、Vitest、その割合を測る追加の道具、happy-dom、Testing Library、jest-dom、user-event、Playwright、Stryker、knip を、どれも最新の版に上げる。

**呼び出し方**:

- Vitest の 5 の変更に合わせて、テストの書き方を変える。ブロックの中に書いた `vi.mock` を外に出す。待たずに書いた確認の文に `await` を付ける。`clearMocks` が初めから true になることに合わせ、呼ばれた回数を前のテストから引き継いで確かめるテストを直す。確認の文は消さない
- `vite.config.ts` のテストの設定は、`vitest/config` の `defineConfig` を使い、今の型の付け足しを消す。割合の下限は今の `thresholds: {` の形のまま書く。テストの結果の junit の出力先は今と同じにする
- jest-dom の 8 の読み込みは、今と同じく `@testing-library/jest-dom/vitest` を使う。8 で読み込みの形が変わっていれば、jest-dom の説明書の形に合わせる
- knip の設定は、入口から ESLint の設定のファイルを消し、orval の設定のファイルを足し、`src/lib/api/generated/` を対象から外す。lint の見本のディレクトリは、knip の対象 `src/**/*.{ts,tsx}` の外にあるので、外す設定は要らない

### 画面の部品の整理(残す画面の部品を最新の版に上げる手順)

対応する要件: 6.1, 6.2, 6.4, 6.5

**役割**: Claude は、MUI、Emotion、MUI の絵の記号、MUI X の日付の部品、dayjs、TanStack Query とその開発用の画面を最新の版に上げる。dnd-kit の4つの部品と mui-file-input を消す。

**失敗したとき**: 自前で作る途中で、部品を入れないと作れないと分かったときは、Claude は部品を入れずに止まり、自前で作れない理由と入れたい部品の名前を所有者に報告する。

### 状態の仕組み(Zustand の代わり)

対応する要件: 6.3

**役割**: 状態の仕組みは、画面の中の状態を持つ。React の画面のコードと、React の外のコード(apiClient)の両方から読み書きできる。

**呼び出し方**:

- `createStore<S>(initializer: (set, get) => S): Store<S>` は、`getState()`、`setState(partial | updater)`、`subscribe(listener)` と、React のフック `useStore(selector)` を持つ状態の置き場を作る。フックは `useSyncExternalStore` で作る
- 今の6つの状態の置き場は、外から見える名前(`useThemeStore`、`useUserAuthStore` のようなフックと、`getState` の使い方)を変えずに、この仕組みに移す
- `persist(name, store, pick)` は、ブラウザの localStorage に、名前 `name` で `{"state": <pick の値>, "version": 0}` を書く。状態が変わるたびに書く。関数は書かない。状態の置き場を作るときに、同じ形の値を同期で読んで戻す。読めない値と `version` が違う値は無視して初めの値を使う。localStorage を使えないときは、保存せずに続ける
- 保存する状態の置き場は、画面の色の設定(名前 `theme-storage`、値 `{mode}`)と、ログインの状態(名前 `auth-storage`、値 `{user, isAuthenticated}`)の2つだけにする。今と同じ名前と形である

### ファイルの保存(file-saver の代わり)

対応する要件: 1.5, 6.3

**役割**: `saveFile` は、Blob を、名前を付けて利用者に保存させる。

**呼び出し方**: `saveFile(blob: Blob, fileName: string): void`。`saveFile` は、Blob から URL を作り、`download` に名前、`rel` に `noopener` を付けたリンクを作って押す。URL は40秒後に解放する。ファイルの名前は、今と同じく答えのヘッダ Content-Disposition から取り、取れないときは `resume_backup.json`、`resume.pdf`、`resume.md` を使う。

### 2段階認証の番号の入力欄(react-verification-input の代わり)

対応する要件: 1.6, 6.3, 7.3

**役割**: `OtpInput` は、6桁の番号を、1つの入力欄で受け、6つの枠に1文字ずつ出す。

**呼び出し方**: `OtpInput({ value, onChange, length = 6, ... })`。Claude は、`OtpInput` を MUI の入力欄の上に作る。本物の入力欄は1つにし、`inputMode="numeric"`、`autoComplete="one-time-code"`、文字の大きさ 16px、`spellCheck` false にする。入力から空白を除き、`^[0-9]{0,6}$` に合わない入力は丸ごと受け付けない。6つの枠は飾りとして描き、押すと入力欄に移る。枠の大きさと間隔は、幅が 600px より狭いときは間隔 8px と枠 40px×48px、600px 以上のときは間隔 16px と枠 56px×56px と文字 1.5rem にする。入力欄の読み上げの名前は、今と同じ `verification input` にする。部品の中身を取り出す書き方は消す。

### Google Analytics の送信(react-ga4 の代わり)

対応する要件: 1.7, 6.3

**役割**: `analytics.ts` の処理は、測定の ID が設定されているときだけ、Google の測定の仕組みを読み込み、画面の移動を送る。

**呼び出し方**:

- `initAnalytics(measurementId)`: `<script async src="https://www.googletagmanager.com/gtag/js?id=<ID>">` を body に足し、`window.dataLayer` と `gtag` を用意し、`gtag("js", new Date())` と `gtag("config", <ID>, { send_page_view: false, page_location })` を呼ぶ
- `trackPageView(path)`: `gtag("set", { page_location })` を呼び、そのあと `gtag("event", "page_view", { page_path, page_location })` を呼ぶ。パスには問い合わせの文字列と `#` のあとを含めず、パスワードの再設定の画面のパスは `/password/reset/:token` に置き換える
- 画面の移動を送るのは、今と同じく、ログインが要る画面の枠と、ログインが要らない画面の枠の2か所だけにする

### エラーを受け止める部品(react-error-boundary の代わり)

対応する要件: 6.3

**役割**: `ErrorBoundary` は、画面のコードのエラーを受け止め、今と同じエラーの画面を出す。

**呼び出し方**: Claude は、`ErrorBoundary` を React の標準のクラスの部品で作り、`getDerivedStateFromError` と `componentDidCatch` を使う。出す画面は今と同じ部品 ErrorFallback にする。置く場所は今と同じく、画面の色、基本の見た目、日付の部品の設定の内側にする。

### 色を選ぶ欄(react-colorful の代わり)

対応する要件: 6.3

**役割**: `ColorPicker` は、色の濃さと明るさを選ぶ四角と、色合いを選ぶ帯で、色を `#rrggbb` の小文字で選ばせる。

**呼び出し方**: `ColorPicker({ color, onChange })`。四角と帯は、どちらも `role="slider"` と `tabIndex` 0 にする。帯の読み上げの名前は `Hue`、値は色合いの整数、最小 0、最大 360 にし、矢印のキーで 18 ずつ動かす。四角の読み上げの名前は `Color`、値の文は `Saturation X%, Brightness Y%` にし、矢印のキーで 5% ずつ動かす。ColorPicker は、マウスと指の操作を Pointer Events で受け、主のボタンだけを受け付け、なぞっている間は位置を0から1に収めて追う。Pointer Events は、マウス、指、ペンの操作を同じ形で受け取る、ブラウザの標準の仕組みである。`touch-action: none` にする。値が変わったときだけ `onChange` を呼ぶ。欄の幅は 100%、高さは 155px にする。

### ファイルのドロップの欄(react-dropzone の代わり)

対応する要件: 6.3

**役割**: `FileDropZone` は、バックアップの戻しで、JSON のファイルを1つだけ、ドラッグとドロップか、ファイルを選ぶ画面で選ばせる。

**呼び出し方**: `FileDropZone({ accept, onFile, onReject, ... })`。欄は `tabIndex` 0 にし、押すか、Enter かスペースを押すとファイルを選ぶ画面を開く。隠した入力欄は `accept="application/json,.json"`、複数の選択なしにする。FileDropZone は、拡張子か種類のどちらかが合うファイルを受け付ける。拡張子は、大文字と小文字を区別せずに比べる。2つ以上のファイルを落としたときは、すべて受け付けない。`.DS_Store` と `Thumbs.db` は無視する。ドラッグの間は種類だけを見て、受け付けない種類なら「JSONファイルのみ選択可能です」を出す。欄の外に落としたファイルは、ブラウザが開かないように止める。欄の役割の値は、今と同じ `presentation` にする。

### 入力が止まるまで待つ処理(use-debounce の代わり)

対応する要件: 6.3

**役割**: `useDebouncedCallback` は、呼ばれるたびに待ち直し、最後の呼び出しから決めた時間が経ったら、最新の関数を1回だけ動かす。

**呼び出し方**: `useDebouncedCallback(fn, delayMs)` は、待ってから動く関数と `cancel()` を返す。画面が消えたときは、待っている呼び出しを捨てる。`useDebouncedValue(value, delayMs)` は、`useDebouncedCallback` の上に作る。待つ時間は今と同じく、検索が500ミリ秒、自動の保存が5000ミリ秒、PDF のプレビューが500ミリ秒である。

### GitHub と Google の公式の記号(react-icons の代わり)

対応する要件: 6.3

**役割**: `BrandIcon` は、ログインのボタンと、利用者の設定の認証の方法の欄に、GitHub と Google が配る公式の記号を、形と色を変えずに出す。

**呼び出し方**: Claude は、GitHub の規約の頁と Google の規約の頁から入手した記号の SVG のファイルを、そのまま置く。GitHub の記号は、明るい画面の色の設定で黒の版、暗い設定で白の版を使う。Google の記号は、色の付いた版を使う。`BrandIcon({ brand, size })` が、画面の色の設定を読んで版を選び、`<img>` で出す。記号は飾りなので、`alt` を空にする。大きさは今と同じく、ログインのボタンでは文字と同じ大きさ、認証の方法の欄では 24px と 22px にする。

### 回り道の整理(要らなくなった部品の差分ファイルと版の上書きを消す手順)

対応する要件: 7.1, 7.2, 7.3, 7.6

**役割**: Claude は、入れ替えのあとに要らなくなった部品の差分ファイルと版の上書きを消す。テストのときの読み込み方の設定と、2段階認証の入力欄の部品の中身を取り出す書き方を消す。

**呼び出し方**: 5つの部品の差分ファイルは、書き換える相手の ESLint とその追加の決まりが無くなるので消す。版の上書きは、1つずつ外して `pnpm why` で上書きした版より古い版が入らないかを確かめ、入らなければ消す。follow-redirects の上書きは、axios が無くなるので消す。残るものは、残る回り道の一覧の節に書く。回り道を消すと利用者の操作の結果が今より悪くなるときは残し、一覧に理由を書く。

### 書き方の書き換え(画面のコードを公式の文書が勧める書き方に合わせる手順)

対応する要件: 7.4, 7.5

**役割**: Claude は、画面のコードを、残す部品と替えた道具の公式の文書が勧める書き方に書き換える。使うのをやめるよう示された書き方は、`typescript/no-deprecated` の決まりが見つける。書き換えるものは、公式の文書が勧める書き方の一覧の節に書く。

### 品質の基準(テストが通ったコードの割合の下限と、部品を安全に入れる pnpm の設定)

対応する要件: 8.1, 8.3, 8.4, 8.5

**役割**: Claude は、テストが通ったコードの割合の下限を、文 79%、分かれ道 59%、関数 80%、行 80% のまま保つ。pnpm の、公開から72時間が経っていない版を入れない設定(`minimumReleaseAge` 4320)と、部品を入れるときに部品の中のプログラムを動かさない設定を残す。Claude は、テストの確認の文を残す。Claude は、テストを飛ばす指定を足さない。Claude は、割合の計算から外すファイルを足さない。

**呼び出し方**: 割合の計算から外すのは、orval が作ったファイルの置き場 `src/lib/api/generated/` だけにする。消すテストの場合は、消すテストの場合の一覧の節に書いたものだけにする。

**失敗したとき**: 割合が下限に届かないときは、Claude は下限を下げずに止まり、所有者に報告する。

### 品質を守る検査の仕組みの書き換え(escape-hatch と設定のファイルの一覧を新しい道具に合わせる手順)

対応する要件: 9.1, 9.2, 9.3, 9.4, 9.5

**役割**: Claude は、escape-hatch が、`oxlint-disable`、`eslint-disable`、`oxfmt-ignore`、`prettier-ignore` の4つの注釈を見つけるようにする。Claude は、道具ごとの設定のファイルを、CODEOWNERS、escape-hatch が変更を見つける設定のファイルの一覧、Claude が自分で書き換えられないファイルの一覧、`frontend/CLAUDE.md` の品質チェックの設定のファイルの一覧、`.github/claude-auto-fix/prompt.md` の変えてはいけないファイルの一覧の5か所に足す。コマンドの名前 `format`、`lint`、`typecheck`、`coverage`、`build` と、マージの前に通らなければならない検査の名前は変えない。

**呼び出し方**: 変えるファイルは、道具ごとの設定のファイルの一覧の節と、変えるワークフローとスクリプトの一覧の節に書く。

### 比べる E2E のテスト(入れ替えの前とあとで、画面が送る要求と画面の写真を比べるテスト)

対応する要件: 1.1, 1.8, 1.9, 1.10, 1.11

**役割**: 比べる E2E のテストは、画面が backend に送る要求と、Google Analytics に送る情報を、API を呼ぶ操作ごとに記録し、入れ替えの前の記録と同じかを確かめる。19の行き先の画面の写真を、パソコンの幅(1280px)とスマートフォンの幅(390px)で撮る。

**いつ動くか**: CI の E2E のテストの中で、今の E2E のテストと一緒に動く。E2E のテストは本番の設定で組み立てた画面を使う。

**使う部品**: Playwright。比べる E2E のテストは、Playwright を使って、backend と Google の測定の仕組みの代わりに、決めた答えを返す。

**呼び出し方**:

- 比べる E2E のテストは、画面を、本番と同じ宛先 `https://app.keirekipro.click` で開く。比べる E2E のテストは、この宛先への要求のうち、`/api/` で始まるものに決めた答えを返し、その要求を記録する。ほかの要求には、比べる E2E のテストが、手元の 4173 番のポートで動かした組み立ての画面から取った答えを返す。本番と同じく画面と API を同じ宛先にし、CSRF の対策のヘッダの付き方を本番と同じにするためである
- Cookie `XSRF-TOKEN` を、決めた値でブラウザに入れておく
- 比べる E2E のテストは、Google の測定の仕組みの読み込みに空の答えを返して止め、`window.dataLayer` に入った値を読む
- 記録するのは、操作ごとに、要求の順番、方法、パス、問い合わせの文字列、ヘッダ Content-Type、Cookie、`X-XSRF-TOKEN`、Accept と、本文である。本文は、JSON なら値として、multipart なら部分ごとに名前、ファイルの名前、種類、値として記録する。multipart の境界の文字列は毎回変わるので記録しない
- 入れ替えの前の記録は、最初の PR で今の画面から作り、`baseline/requests.json` に置く。基準のファイルが無いときは、テストは記録を Playwright の報告に添えて失敗する。Claude は、最初の PR の CI の成果物から記録を取り出して基準のファイルにし、同じ PR に足す。あとの PR では、記録が基準と違えば、比べる E2E のテストは失敗する。Claude は、変わる動きの一覧に書いた動きを、基準を書き換えずに、その場合だけを確かめる別のテストで確かめる。たとえば、トークンの取り直しの間に届いた 401 の扱いである
- 写真は、Playwright の報告に添えて CI の成果物に入れる。CI の成果物は7日で消えるので、Claude は、最初の PR の成果物から写真を取り出し、入れ替えの前の写真として `baseline/screenshots/` に置いて同じ PR に足す。写真が違っても、テストは失敗しない。Claude は、あとの PR の成果物の写真を、入れ替えの前の写真と中身で比べ、違う画面の前とあとの写真を並べて所有者に示す

**失敗したとき**: 部品を消して自前で作ると今より悪い結果になり、自前のコードを直しても避けられないときは、Claude は部品を消さず、悪くなる操作と前とあとの動きを所有者に報告する。

### 時間の測り方(開発のコマンドの時間を入れ替えの前とあとで測る手順)

対応する要件: 10.1, 10.2, 10.3, 10.4

**役割**: Claude は、`build`、`format`、`lint`、`typecheck`、`coverage` の時間を、入れ替えの前とあとに、同じ PC の開発者のコンテナの中で測る。

**呼び出し方**: 決めることは、次の4つである。

- `run-check.sh` で、`bash -c 'TIMEFORMAT=%R; time pnpm run <コマンド>'` を、慣らしの1回のあとに5回ずつ打つ
- 毎回の前に、道具の作業のフォルダ(`node_modules/.vite`、`node_modules/.cache`、`.vitest`、`coverage`、`dist`、`tsconfig` の組み立ての記録のファイル)を消し、条件をそろえる
- 5回の値と真ん中の値を、前とあとを並べた表にし、測った PC の OS、CPU、メモリ、Docker に割り当てたメモリを添えて、`.kiro/specs/frontend-modernization/timing.md` と最後の PR の本文に書く
- 時間が長くなった項目には理由を添える

### 文書の書き換え(道具と部品の名前を書いた文書を書き換える手順)

対応する要件: 11.1, 11.2, 11.3, 11.4, 11.5, 11.6, 11.7, 14.7

**役割**: Claude は、道具と部品の名前を書いた文書を、書き換えるファイルの一覧の節のとおりに書き換える。型と関数を作る手順を `frontend/CLAUDE.md` と `.kiro/steering/tech.md` に書く。

### 画面の配信(本番に画面を配る仕組み)

対応する要件: 13.1, 13.2

**役割**: Claude は、本番に画面を配るワークフローを変えない。

**失敗したとき**: 配信の形を変えるべきだと分かったときは、Claude は変えずに止まり、当たった場合、変えた先の形、変える前とあとの AWS の月の料金の見込みを所有者に報告する。

### 作業中に見つけた不具合の扱い(すぐ直せるかどうかの分け方)

対応する要件: 15.1, 15.2, 15.3, 15.4

**役割**: Claude は、見つけた不具合を、すぐ直せるものと、すぐ直せないものに分ける。すぐ直せるものは、次の5つを満たす不具合である。1つ目に、原因をコードを読むだけで決められる。2つ目に、直すファイルが `frontend/` の下だけである。3つ目に、直してもほかの画面の動きが変わらない。4つ目に、直しても利用者の結果が悪くならない。5つ目に、直しても backend への要求と Google Analytics の情報が変わらない。すぐ直せるものは、その時に作っている PR で直し、直したことを確かめるテストを入れ、直す前とあとの動きを PR の本文に書く。すぐ直せないものは、Issue を起票する決まりに従って起票し、作業を続ける。今見つけている不具合は、すぐ直せる不具合の一覧の節に書く。

## データの形

### apiClient の引数と戻り値

```typescript
type ApiRequestInit = RequestInit & {
    accept?: string;
    responseType?: "json" | "blob";
    skipAuthRefresh?: boolean;
};

type ApiResponse<T> = {
    data: T;
    status: number;
    headers: Headers;
};

class ApiError extends Error {
    readonly status: number; // 答えが返らないときは 0
    readonly data: unknown; // 答えの本文。JSON として読めれば JSON の値
    readonly headers: Headers;
}
```

400 と 404 の答えの本文の形は、今と同じく `{ message?: string; errors?: Record<string, string[]> }` である。型は orval が OpenAPI の定義から作る。

### ブラウザに保存する値

- localStorage の `theme-storage`: `{"state":{"mode":"light"},"version":0}`。`mode` は `light` か `dark`
- localStorage の `auth-storage`: `{"state":{"user":<利用者の情報か null>,"isAuthenticated":<true か false>},"version":0}`
- sessionStorage の `global-toast`: `{"m":"<知らせの文>","t":"error"}`。ログインの画面が読んで知らせを出し、消す。今と同じ形である

### 比べる E2E のテストの記録

`baseline/requests.json` は、操作の名前ごとに、要求の記録の配列と、Google Analytics に送った情報の配列を持つ。

```typescript
type RecordedRequest = {
    method: string;
    path: string; // `/api/` から始まるパス
    query: string; // 問い合わせの文字列。無いときは空
    contentType: string | null; // multipart のときは境界の文字列を除いた `multipart/form-data`
    cookie: string | null; // ブラウザが送ったヘッダ Cookie の値
    xsrfToken: string | null;
    accept: string | null;
    body:
        | { kind: "none" }
        | { kind: "json"; value: unknown }
        | { kind: "text"; value: string }
        | { kind: "multipart"; parts: { name: string; fileName: string | null; type: string | null; value: string }[] };
};

type RecordedOperation = {
    requests: RecordedRequest[]; // 送った順。数が1つの操作の要求の回数になる
    analytics: unknown[][]; // `window.dataLayer` に入った呼び出しの引数。日時の値は除く
};

type Baseline = Record<string, RecordedOperation>; // 鍵は操作の名前
```

ファイルの中身を送る multipart の部分の `value` は、中身の SHA-256 にする。SHA-256 は、中身から計算する決まった長さの値で、中身が同じなら同じ値になり、中身が違えば違う値になる。

## 失敗したときの扱い

- 要求の失敗は、apiClient が1か所で扱う。画面のコードは `ApiError` を受け取り、今と同じく、TanStack Query の `onError` か、呼び出した処理の中で、画面に固有の扱いだけを書く。Claude は、共通の扱いを画面のコードに書かない
- 取り消しの失敗は、TanStack Query と画面のコードが、エラーとして画面に出さない。今の axios の取り消しの扱いと同じである
- 自前の部品は、ブラウザの機能が使えないときに、例外を画面に投げない。このとき、自前の部品は、今の部品と同じく、保存しないか何もしないで動き続ける。ブラウザの機能が使えないときとは、localStorage が使えないときと、Blob から URL を作れないときである
- 画面のコードの例外は、エラーを受け止める部品が受け、今と同じエラーの画面を出す

## テストの方針

### 単体テスト

- apiClient(要件1.2、1.3、1.4): ブラウザの fetch を差し替えて確かめる
  - ログインが要る要求とログインが要らない要求で、宛先、方法、Cookie を送る指定、Accept、Content-Type、本文、`X-XSRF-TOKEN` が、今の axios が送る形と同じになること。本文が FormData、無し、JSON の3つの場合と、`accept` を渡した場合と渡さない場合を含める
  - `X-XSRF-TOKEN` が、画面と同じ宛先のときと違う宛先のときで、要求の種類ごとに付くか付かないかが決めたとおりになること。Cookie の名前が `XSRF-TOKEN` で始まる別の名前のときは読まないこと
  - 401 のときにトークンを取り直す要求を1回だけ送り、元の要求を1回だけ送り直すこと。取り直しの間に別の要求が 401 を返したときも、取り直しの要求が1回であり、どちらの要求も送り直されること。取り直しの間に始まった要求が、取り直しを待ってから送られること
  - 取り直しに失敗したときに、共通のエラーの扱いのあとに、知らせの文を残し、ログアウトの状態にし、ログインの画面に移ること。待っていた要求が取り消しとして失敗し、画面にエラーを出さないこと
  - 送り直した要求が 401 を返したときに、もう取り直さないこと。`skipAuthRefresh` を付けた要求が 401 で取り直さないこと
  - 共通のエラーの扱いの6つの場合のそれぞれで、画面の移り先、エラーの文の状態、通知、ログインの状態が決めたとおりになること。本文が Blob で種類が JSON の 400 の答えで、エラーの文が入ること
  - 503 の答えと答えが返らない場合に、要求を送り直さないこと。答えを待つ時間に上限を設けていないこと
- orval が作った関数を呼ぶ画面のコード(要件14.2): 今のテストが axios の部品を差し替えて呼び方を確かめている箇所は、apiClient の `protectedFetch` と `publicFetch` を差し替え、宛先、方法、本文、Accept を確かめる形に書き直す。確認の文は減らさない
- 状態の仕組み(要件6.3): 保存の名前と形が今と同じであること。保存した値を同期で読んで戻すこと。読めない値と `version` が違う値を無視すること。localStorage が使えないときに続けて動くこと。React の外から `getState` と `setState` で読み書きでき、フックを使う画面が描き直されること
- ファイルの保存(要件1.5): ヘッダ Content-Disposition から取った名前と、取れないときの3つの既定の名前で保存させること
- 2段階認証の番号の入力欄(要件1.6): 6つの枠に1文字ずつ出ること、数字のほかを受け付けないこと、6桁の貼り付けと番号の候補の入力が6つの枠に入ること、7桁と数字でない文字を含む貼り付けを丸ごと受け付けないこと、`inputMode` と `autoComplete` と文字の大きさが部品の節で決めた値であること、6桁がそろうまで認証のボタンを押せないこと、画面の幅で枠の大きさと間隔が変わること
- Google Analytics の送信(要件1.7): 測定の ID が無いときに何も読み込まず何も送らないこと。読み込みの script の属性と、`gtag` の呼び出しの順と引数が今と同じであること。問い合わせの文字列と `#` のあとを送らないこと。パスワードの再設定の画面で `/password/reset/:token` を送ること
- 消す部品の動きの一覧の節の動きのうち、今のテストが確かめていない動き(要件1.10): 部品を消す前のコードでテストを書いて通し、部品を消したあとも同じテストを通す。テストは、利用者の操作(押す、なぞる、キーを押す、貼り付ける、ファイルを落とす)と、読み上げの名前と値で書き、部品の中の作りに頼らない
- lint の決まりの確認(要件8.2): 9つの決まりの見本のそれぞれで、lint の終わりの番号と出た決まりの名前が決めたとおりになること

### 結合テスト

- 今の結合テスト(経歴書の編集、経歴書のバックアップ、画面の行き先の切り替え、メニュー)は、差し替える相手を axios の部品と消す部品から apiClient と自前の部品に替えて流し、確認の文を減らさない
- 入れ替えの前とあとを比べる E2E のテストで、API を呼ぶ操作のすべてについて、要求の中身と回数と Google Analytics に送る情報が基準と同じことを確かめる(要件1.2、1.7、1.8)
- 作り直しの検査で、作ったファイルが `backend/api/openapi.yaml` と合っていることを確かめる(要件14.5)
- 開発者のコンテナを組み立て直し、コンテナの中の `pnpm --version` と CI の pnpm の版が、どちらも `packageManager` の版になることを確かめる(要件2.2、12.4)
- `pnpm-lock.yaml` を変えるすべての PR で、Claude は、ファイルに文書の区切りの行 `---` が無く、1つの文書であることを確かめる。今の Dependabot の設定のファイルの説明の文が書くとおり、部品の版の一覧が複数の文書になると、GitHub が先頭の文書しか読まず、脆弱性の警告が出なくなるためである(要件12.1)
- 5つ目の PR で、Claude は、`gh api repos/{owner}/{repo}/dependency-graph/compare/main...<PR のブランチ>` で、GitHub が読み取った部品の差分を取る。この API は、2つの版の間で変わった部品の行だけを返し、足した行と消した行のどちらにも `scope` を付ける。5つ目の PR は、`dependencies` の axios と axios-auth-refresh を消し、`devDependencies` に orval を足すので、本番で動く部品の消した行と、開発のときだけ使う部品の足した行が必ず出る。Claude は、`manifest` が `frontend/pnpm-lock.yaml` である行が出ることで、GitHub が書き直した部品の版の一覧を読めることを確かめる。axios と axios-auth-refresh の消した行の `scope` が `runtime` に、orval の足した行の `scope` が `development` になることで、本番で動く部品と開発のときだけ使う部品の分け方が今と同じことを確かめる(要件12.1、12.2)。この API の説明は https://docs.github.com/en/rest/dependency-graph/dependency-review にある
- pnpm を 11.29.0 に上げる2つ目の PR のマージのあと、Claude は、次の月曜の Dependabot の frontend の定期の実行のあとに、`gh pr list --author app/dependabot` で、Dependabot が frontend の部品の版を上げる PR を作ったことを確かめる。作られていなければ、所有者に報告する(要件12.1)

### 画面を通しで操作するテスト

- 今の E2E のテストを、入れ替えのあとに流して通す(要件1.8)
- 比べる E2E のテストは、19の行き先の画面のそれぞれを開き、パソコンの幅とスマートフォンの幅で写真を撮る。ログイン、2段階認証、会員の登録、パスワードの再設定、経歴書の作成と編集と保存、PDF と Markdown の書き出し、バックアップと戻し、利用者の設定、問い合わせの操作を、backend の代わりに決めた答えを返して動かし、要求を記録する
- 比べる E2E のテストは、ログインの期限切れの流れを動かす。401 を返したあとに取り直しが成功する場合と失敗する場合で、要求の順と、移り先の画面と、ログインの画面の知らせを確かめる(要件1.3)

### 性能と負荷のテスト

- 時間の測り方の部品の節のとおりに、5つのコマンドの時間を前とあとに測る(要件10)。負荷のテストは行わない。画面が backend に送る要求の回数を変えないためである

## 安全

- Claude は、トークンを、画面のコードの中と localStorage に置かない。localStorage に置くのは、今と同じく画面の色の設定とログインの状態だけである
- 比べる E2E のテストが、Google Analytics に送る情報を前とあとで比べる
- `BrandIcon` は、公式の記号の SVG のファイルを `<img>` で出し、画面の中に SVG の中身を書き込まない
- orval が作るファイルと比べる E2E のテストの記録には、秘密の値を書かない。比べる E2E のテストの Cookie は、テストのために決めた値である。測定の ID は、CI の E2E のテストが本番の設定で組み立てるので、`frontend/.env.production` の本番の値になる。この値は組み立てた画面に入って誰でも読める値で、秘密ではない
- 開発者のコンテナでは、pnpm を `--ignore-scripts` を付けて入れる

## 性能

- 画面の組み立ての分け方は、今の3つの組(MUI と Emotion、TanStack Query、そのほかの部品)を続ける。axios、Zustand と消す部品が無くなるので、組み立てたファイルは今より小さくなる見込みである

## 消す部品の動きの一覧

要件6の受入基準3で消す部品ごとに、今の画面がその部品から得ている、利用者に見える動きを並べる。それぞれの最後に、今の単体のテストが確かめている動きを書く。

### axios と axios-auth-refresh

- 要求の形: 処理の流れの節と、apiClient の部品の節に書いた、宛先、Cookie、Accept、Content-Type、本文、CSRF の対策のヘッダ
- ログインの期限切れ: 取り直しは同時に1つ。取り直しの間に始まった要求は待ち、取り直しに失敗したら取り消しとして失敗する。送り直しは1回で、送り直した要求の 401 では取り直さない
- エラーの答え: 共通のエラーの扱いの6つの場合
- 待つ時間の上限は無く、送り直しはトークンの取り直しのときだけである
- 今のテストが確かめている動き: 3つの要求の部品の作り方、エラーの扱いの6つの場合、トークンを取り直したあとの知らせとログアウト。テストは部品を差し替えて確かめているので、要求の形は比べる E2E のテストで確かめる

### react-verification-input

- キーボード: 数字だけを受け付け、空白を除く。矢印のキーで文字の間を動かず、文字を足す位置はいつも最後である
- 貼り付けと番号の候補: 6桁までの数字だけからなる入力を受け付け、それより長い入力と数字でない文字を含む入力は丸ごと受け付けない
- マウスと指: 6つの枠のどれを押しても入力欄に移る。スマートフォンで数字のキーボードと番号の候補が出て、触れても画面が拡大しない
- 読み上げの名前: 入力欄は `verification input`
- 見た目: 入力の位置の枠、入力の済んだ枠、入力欄に移っていない枠を分けて描く
- 今のテストが確かめている動き: 部品の中身を取り出す回り道だけ

### react-dropzone

- マウスと指: 欄を押すとファイルを選ぶ画面が開く。欄の上の消すボタンを押しても選ぶ画面は開かない
- キーボード: 欄は Tab で移れて、Enter かスペースでファイルを選ぶ画面が開く
- ドラッグとドロップ: ドラッグの間は種類だけを見て、受け付けない種類なら「JSONファイルのみ選択可能です」を出す。受け付ける種類なら「ファイルをドロップしてください」を出す。欄の外に落としたファイルをブラウザが開かない
- 受け付けないファイル: 拡張子も種類も JSON でないファイルは「JSONファイルのみ選択可能です。」を出す。2つ以上のファイルを落としたときは、すべてを受け付けない。`.DS_Store` と `Thumbs.db` は無視する
- 読み上げの名前: 欄の役割は `presentation`。隠した入力欄は Tab で移れない
- 今のテストが確かめている動き: 欄に JSON のファイルを落としたときと、JSON でないファイルを落としたとき

### react-colorful

- マウスと指: 四角と帯を押した位置となぞった位置に値が移る。主のボタンだけを受け付ける。なぞっている間は欄の外に出ても追い、位置を端で止める。触れたあとの短い間はマウスの動きを無視する
- キーボード: 四角と帯は Tab で移れる。矢印のキーで、帯は 18 ずつ、四角は 5% ずつ動く。矢印のほかのキーは受け付けない
- 読み上げの名前と値: 帯は `Hue`、値は色合いの整数、最小 0、最大 360。四角は `Color`、値の文は `Saturation X%, Brightness Y%`
- 値: `#rrggbb` の小文字で返し、値が変わったときだけ知らせる
- 見た目: 欄に移ったときに、つまみが少し大きくなる
- 今のテストが確かめている動き: 帯 `Hue` を右の矢印のキーで動かすと色が変わること

### file-saver

- 保存: 名前を付けて保存させる。名前は今と同じ取り方と既定の名前である
- 今のテストが確かめている動き: 呼び出す名前と Blob。部品を差し替えて確かめている

### react-ga4

- 測定の仕組みの読み込み: 測定の ID があるときだけ、Google の script を1つ足し、`gtag` の初めの呼び出しを今と同じ順で行う
- 画面の移動: ログインが要る画面の枠と、ログインが要らない画面の枠の中で画面を移るたびに、`set` と `event page_view` を今と同じ順と引数で呼ぶ。最初の画面、利用規約、個人情報の扱いの画面では送らない
- 今のテストが確かめている動き: 測定の ID があるときに初めの呼び出しをすることと、画面の移動を送ること。部品を差し替えて確かめている

### react-icons

- 見た目: GitHub の記号は文字の色で、Google の記号は4色で描く。大きさはログインのボタンで文字と同じ、認証の方法の欄で 24px と 22px
- 読み上げの名前: 記号は読み上げられない
- 今のテストが確かめている動き: 無い

### react-error-boundary

- 画面のコードのエラーを受け止め、役割 `alert` の画面に「Ooops, something went wrong :(」と、最初の画面を開き直すボタン Refresh を出す
- 今のテストが確かめている動き: エラーのときにこの画面を出すこと

### use-debounce

- 待つ時間: 検索は入力が500ミリ秒止まってから、自動の保存は5000ミリ秒止まってから、PDF のプレビューは500ミリ秒止まってから動く
- 待つ間に呼ばれると待ち直し、最後の呼び出しの最新の中身で1回だけ動く。画面が消えると待っている呼び出しは動かない。PDF のプレビューは、作り直し、元に戻す操作、画面を閉じるときに待っている呼び出しを取り消す
- 今のテストが確かめている動き: 部品を差し替えて、待たずにすぐ動く形で確かめている

### Zustand

- 保存: 画面の色の設定とログインの状態を、名前と形を変えずに保存し、開き直したときに最初の描画の前に戻す。読めない値は無視する。localStorage が使えないときは保存せずに動く
- 保存しない状態: エラーの文、通知、離れる前の確認、経歴書の編集中の状態
- 今のテストが確かめている動き: 状態の置き場ごとの読み書き。保存の名前と形は確かめていない

## 変わる動きの一覧

要件1の受入基準11のとおり、変わる動きの前とあとを並べる。どれも要件1の受入基準1の今より悪い結果に当たらない。

- ログインの期限切れの間に別の要求が 401 を返したとき: 前は、その要求を送り直さずに失敗させていた。あとは、取り直しを待って1回送り直す。要件1の受入基準3が求める動きである。送る要求は、取り直しが成功したときに1つ増える
- GitHub と Google の記号: 前は react-icons が描いた形だった。あとは GitHub と Google が配る公式の形になる
- 開発者の道具の Zustand の画面への状態の表示: 前は、開発者がブラウザの追加の道具で状態を見られた。あとは見られない。利用者には見えない

## 消す lint の決まりの一覧

要件4の受入基準3と受入基準4で消す決まりを並べる。

### テストの書き方の決まり(testing-library の追加の決まり)

消す理由: この追加の決まりは、読み込むときに ESLint の部品そのものを読み込む。ESLint を入れない構成では、oxlint は、この追加の決まりを、ESLint の追加の決まりを動かす仕組みで読み込めない。

- `await-async-events`: 待つ必要のある操作を待たずに書く書き方
- `await-async-queries`: 現れるのを待って探す関数を待たずに書く書き方
- `await-async-utils`: 条件がそろうまで待つ関数を待たずに書く書き方
- `no-await-sync-events`: 待つ必要の無い操作を待つ書き方
- `no-await-sync-queries`: 待つ必要の無い探す関数を待つ書き方
- `no-container`: 描いた結果の入れ物から要素を直接探す書き方
- `no-debugging-utils`: 描いた結果を書き出す関数を残す書き方
- `no-dom-import`: 画面の部品のための書き方でなく、DOM のための部品を直接読み込む書き方
- `no-global-regexp-flag-in-query`: 探す条件の正規表現に `g` を付ける書き方
- `no-manual-cleanup`: 後片付けの関数を手で呼ぶ書き方
- `no-node-access`: 要素の親や子を直接たどる書き方
- `no-promise-in-fire-event`: 操作の関数に Promise を渡す書き方
- `no-render-in-lifecycle`: テストの前の準備の中で描く書き方
- `no-unnecessary-act`: 要らない `act` で包む書き方
- `no-wait-for-multiple-assertions`: 待つ関数の中に確認の文を2つ以上書く書き方
- `no-wait-for-side-effects`: 待つ関数の中で操作する書き方
- `no-wait-for-snapshot`: 待つ関数の中で描いた結果の写しを比べる書き方
- `prefer-find-by`: 待つ関数と探す関数の組を、現れるのを待って探す関数にしない書き方
- `prefer-presence-queries`: 有ることと無いことを確かめるときに、探す関数の種類を取り違える書き方
- `prefer-query-by-disappearance`: 消えるのを待つときに、見つからないと失敗する探す関数を使う書き方
- `prefer-screen-queries`: 描いた結果の戻り値から探す書き方
- `render-result-naming-convention`: 描いた結果の戻り値に、決まりと違う名前を付ける書き方

### TanStack Query の使い方の決まり

消す理由: TanStack Query の使い方の決まりも、テストの書き方の決まりと同じく、読み込むときに ESLint の部品そのものを読み込む。

- `exhaustive-deps`: 問い合わせの関数が使う値を、`queryKey` に入れ忘れる書き方。今は `clearErrors` と `initializeResume` を例外にしている
- `no-rest-destructuring`: 問い合わせの結果を、残りをまとめて受け取る形で受け取る書き方
- `stable-query-client`: 描くたびに `QueryClient` を作り直す書き方
- `no-unstable-deps`: 問い合わせの結果そのものを、フックの依存の配列に入れる書き方
- `infinite-query-property-order`: 続きを読み込む問い合わせの設定の項目を、型が推し量れない順に書く書き方
- `mutation-property-order`: 書き換えの要求の設定の項目を、型が推し量れない順に書く書き方
- `no-void-query-fn`: 何も返さない問い合わせの関数を書く書き方

### そのほかの推奨の決まり

- `no-octal`: oxlint に同じ決まりが無い。TypeScript の構文の読み取りが、8進数の古い書き方を誤りにするので、型のチェックが見つける。見つけられなくなる書き方は無い
- `react/jsx-uses-react` と `react/jsx-uses-vars`: oxlint に同じ決まりが無い。この2つは、ESLint の使っていない変数の決まりが JSX の中の使い方を数えないのを補う決まりである。oxlint の使っていない変数の決まりは JSX の中の使い方を数えるので、見つけられなくなる書き方は無い
- `react/no-deprecated`: oxlint に同じ決まりが無い。使うのをやめる書き方の決まり `typescript/no-deprecated` が、型の定義で使うのをやめると示した React の関数を見つける。見つけられなくなる書き方は、型の定義に使うのをやめると示していない古い React の関数である
- `react-hooks/config` と `react-hooks/gating`: oxlint に同じ決まりが無い。React Compiler の設定を確かめる決まりで、React Compiler を入れないので、見つけられなくなる書き方は無い
- `linebreak-style`: oxlint に同じ決まりが無い。oxfmt の設定 `endOfLine` `lf` で、書式の確認が LF でない改行を見つける。見つけられなくなる書き方は無い

## 残る回り道の一覧

要件7の受入基準2で、入れ替えのあとも残る部品の差分ファイルと版の上書きを並べる。5つの部品の差分ファイルは、書き換える相手が無くなるので、どれも残らない。

- jest-dom の ESLint の追加の決まり `eslint-plugin-jest-dom` が求める eslint を、`packageExtensions` で任意の依存にする設定: 要る理由は、この追加の決まりが eslint を必ず要る相手として宣言し、ESLint を入れない構成では部品を入れるときに足りない相手として報告されるためである。この追加の決まりが eslint を任意の相手として宣言した版か、oxlint が jest-dom の決まりを自分で持った版が出たら消せる
- Stryker の設定 `"tsconfigFile": "no-tsconfig-rewrite"`: 要る理由は、Stryker が型のチェックの設定を書き換える処理が、TypeScript の 7 で失敗するためである。直す変更(stryker-js の変更 #6231)を含む版が出たら消せる
- 今の版の上書きのうち、外すと上書きした版より古い版が入るもの: 今の上書きは、follow-redirects、brace-expansion の 1 と 2、js-yaml の 3 と 4、postcss の 8、qs の 6、browserslist、minimatch の 11.0.1 より古い版の9つである。minimatch は、上書きの相手の ESLint とその追加の決まりが無くなるので、外しても古い版が入らなければ消す。残る上書きの要る理由は、今と同じく、古い版の脆弱性を、その部品を使う部品の版を上げても直せないことである。上書きした版より古い版を求める部品が無くなったら消せる

## 公式の文書が勧める書き方の一覧

要件7の受入基準5で、残す部品と替えた道具の公式の文書が勧める書き方のうち、今の画面のコードと違う書き方を並べる。

書き換える書き方:

- TypeScript: 設定に `verbatimModuleSyntax` と `erasableSyntaxOnly` を足す。型だけの読み込みに `import type` を使い、`enum` を使わない。今の `enum UserState` は、定数のオブジェクトとその値の型の組に書き換える
- TypeScript の 7: 初めの値が空になる `types` を設定に書く。`tsconfig.app.json` は `vite/client` と `vitest/globals`、`tsconfig.node.json` は `node` にする。`src/vite-env.d.ts` の三重のスラッシュの型の読み込みは消す。`tsconfig.node.json` の `module` を `nodenext`、`target` を `es2023` にする
- React の 19: `forwardRef` を使わず、`ref` を引数で受ける。今の3つの部品(入力欄、下のメニュー、エラーの帯)を書き換える。React の既定の読み込み `import React` を使わず、使う名前だけを読み込む。今の3つのファイルを書き換える
- MUI: 入力欄の部品に渡す `inputProps` を使わず、`slotProps.htmlInput` を使う。2段階認証の画面の1か所を書き換える
- Vitest の 5: 設定の `defineConfig` を `vitest/config` から読み込み、今の型の付け足しを消す。ブロックの中の `vi.mock` を外に出す
- Vite の 8: 組み立ての分け方を `manualChunks` から `build.rolldownOptions.output.codeSplitting.groups` に書き換える

書き換えない書き方: 次の書き方は、公式の文書が勧める書き方と今の画面のコードが同じなので、書き換えない。

- React Router: 画面の中で行き先を切り替える今の使い方は、公式の文書の使い方の1つで、今の画面のコードと同じである
- MUI の並べる部品: `size` の書き方は、今の画面のコードと同じである
- MUI の `slots` と `slotProps`: 入力欄のほかの部品は、今の画面のコードが既に使っている
- MUI の選ぶ欄 Autocomplete の `renderInput`: 今の画面のコードと同じである
- TanStack Query: `queryKey` と問い合わせの関数をまとめる今の書き方は、公式の文書の書き方と同じである

## 消すテストの場合の一覧

要件8の受入基準4で消すテストの場合を並べる。

- 2段階認証の画面のテストの「コード入力部品が包まれた形で届いても…」の場合: 消す相手は、2段階認証の入力欄の部品の中身を取り出す回り道である。この場合は、部品が包まれた形で読み込まれても入力欄が出ることだけを確かめていた

次のテストは、消さずに書き直す。

- axios の部品のテスト: apiClient のテストに書き直す。確かめていた3つの要求の部品の設定、エラーの扱い、トークンの取り直しは、apiClient のテストで確かめる
- file-saver、use-debounce、react-ga4、react-error-boundary を差し替えていたテスト: 自前の部品を差し替えるか、自前の部品のまま確かめる形に書き直す

## 道具ごとの設定のファイルの一覧

要件9の受入基準2で、道具ごとに、読む設定のファイルと検査の対象から外すファイルを書いたファイルの名前を並べる。名前は、それぞれの道具の公式の文書で確かめた。

- oxlint: `.oxlintrc.json`、`.oxlintrc.jsonc`、`oxlint.config.ts`、`oxlint.config.mts`、`.eslintignore`
- oxfmt: `.oxfmtrc.json`、`.oxfmtrc.jsonc`、`oxfmt.config.ts`、`oxfmt.config.mts`、`.prettierignore`、`.editorconfig`
- orval: `orval.config.*`
- TypeScript の 7: `tsconfig*.json`(今と同じ)
- Vite と Vitest: `vite.config.*`、`vitest.config.*`、`vitest.workspace.*`(今と同じ)
- Playwright: `playwright.config.*`(今と同じ)
- Stryker: `stryker.conf*`。今と同じである。今の設定のファイル `stryker.config.json` も、この名前に当たる
- knip: `knip.*`(今と同じ)

品質を守る検査の仕組みの書き換えの節に書いた5か所から消す名前は、`eslint.config.*`、`.prettierrc*`、`prettier.config.*` である。

## 変えるワークフローとスクリプトの一覧

要件9の受入基準5の5つの仕組みのうち、変えるワークフローとスクリプトを並べる。

- CI のワークフロー ci.yaml: lint の手順の名前を「Run lint」に変える。frontend の品質チェックに作り直しの検査を足す。frontend の品質チェックを動かす条件のパスに `backend/api/openapi.yaml` を足す。検査とジョブの名前は変えない
- 試しの PR を作るスクリプト: 試しの PR の文から道具の名前を消す
- escape-hatch のスクリプトとそのテスト: 設定のファイルの名前の一覧と、4つの注釈を見つける照らし方を書き換える
- 脆弱性を直すワークフローが呼ぶスクリプトとそのテスト: 部品を入れたあとに型と関数を作り直す手順を足す。テストの説明の文から道具の名前を消す
- frontend の準備の action、自動の直しの対象を決めるワークフロー、脆弱性を直すワークフロー: Node.js の版を 26.14.0 にする。版を書いた場所の一覧 `.github/ci-tool-versions.json` は版の値を持たないので変えない
- Dependabot の設定のファイル: pnpm に対する説明の文を書き直す
- `.claude/settings.json`: Claude が自分で書き換えられないファイルの一覧を、道具ごとの設定のファイルの一覧に合わせる
- frontend の品質チェックのスキル: 道具の名前を消す

変えないで同じに働くことを確かめたもの:

- 使われていないコードを見つける週1回の検査: knip を今と同じコマンドで動かす
- コードを少し壊してテストが気づくかを調べる週1回の報告: Stryker を今と同じコマンドで動かし、同じ場所に報告を書く
- 割合と下限を集めるスクリプト: `vite.config.ts` の下限の書き方 `thresholds: {` を今のまま残すので、変えない
- 本番に画面を配るワークフロー: CI が作った組み立ての成果物を使うので、変えない

ci.yaml を変えるので、README のワークフローの一覧の表とつながりの図と、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` も書き換える。

## 書き換えるファイルの一覧

要件11の受入基準6で、リポジトリの中で frontend の道具と消す部品の名前を書いたファイルを探した結果を並べる。

道具の名前を書いてよい文書(要件11の受入基準1):

- `frontend/CLAUDE.md`: 道具の名前、落とし穴、完了前のコマンド、品質チェックの設定のファイルの一覧、状態の置き場の決まり、型と関数を作る手順を書き換える
- `.kiro/steering/tech.md`: 道具と部品の名前、状態の置き場の決まり、型と関数を作る手順を書き換える
- `README.md`: 使う技術の表と、ワークフローの一覧の表とつながりの図を書き換える
- `doc/インフラ設計/Github Actions設計/ワークフロー設計.md`: ci.yaml の手順の名前を書き換える

道具の名前に依存しない書き方にする文書(要件11の受入基準2):

- `CLAUDE.md`: frontend の品質チェックの設定のファイルの一覧を `frontend/CLAUDE.md` に移し、`frontend/CLAUDE.md` を指す。CI の Node.js の版の決まりの文は、Node.js の名前を残す
- `.claude/skills/verify-frontend/SKILL.md`: 道具の名前を、コマンドの名前の説明に替える
- `.claude/skills/spec-review/rules/design.md`: 画面の中の状態の置き場の名前を、`frontend/CLAUDE.md` の決まりを指す書き方に替える

そのほかの文書と設定(要件11の受入基準5):

- `.kiro/steering/structure.md`: 道具の名前を新しい道具の名前に書き換える
- `REVIEW.md`: 道具の名前を消す
- `.kiro/settings/templates/specs/design.md` と `.kiro/settings/templates/steering/tech.md`: 道具の名前を消す
- `docker/frontend/.devcontainer/devcontainer.json`: ESLint と Prettier のエディタの拡張と設定を、oxc のエディタの拡張と設定に替える
- `.github/claude-auto-fix/prompt.md`: 道具ごとの設定のファイルの一覧に合わせる

探して見つかったが、書き換えないファイル:

- `.github/scripts/tests/` の下のテストと `.claude/scripts/vuln-watch/tests/` の下のテストの材料: axios と eslint を、部品の名前の例として使っているだけである
- `.github/scripts/check-dependency-additions.sh`: axios が改ざんされた過去の出来事を、検査の理由として書いている
- `.kiro/settings/rules/owner-writing.md` と `.kiro/settings/rules/owner-writing-examples.md`: 所有者に送る文の見本の中で、ESLint を過去の事実として書いている
- `doc/開発フロー/` と `.claude/skills/kiro-spec-design/rules/design-principles.md`: frontend の道具の名前を書いていない

## すぐ直せる不具合の一覧

要件15で、設計のときに見つけた、すぐ直せる不具合を並べる。どれも、原因をコードを読むだけで決められ、直すファイルが `frontend/` の下だけで、ほかの画面の動きを変えない。

- 今の lint の配置の決まりのうち、型の置き場 `src/types` に機能のまとまりを読み込ませない決まりが、型の置き場でなく `src/providers` を対象にしている。oxlint の設定では、`src/types` を対象に書く
- `frontend/.gitignore` に、Stryker の作業のフォルダ、Stryker の報告、Vitest の記録のフォルダが無い。足す
- 今の lint の設定に、どこからも使われていない全体の変数の名前 `myCustomGlobal` がある。oxlint の設定に写さない
- どこからも使われていないドラッグの記号の部品のファイルがある。消す。並べ替えの部品 dnd-kit と一緒に消す
- 経歴書の戻しの画面に、型を `any` にした配列がある。正しい型にする

## 移行

Claude は、入れ替えを8つの PR に分けて進める。どの PR も、PR の本文に `Spec: .kiro/specs/frontend-modernization` を書く。

```mermaid
flowchart TB
    P1[1 基準の記録と比べる E2E のテスト]
    P2[2 Node.js と pnpm]
    P3[3 oxlint と oxfmt]
    P4[4 TypeScript の 7 と道具の版の上げ]
    P5[5 orval と apiClient]
    P6[6 部品を消して自前で作る]
    P7[7 書き方と文書]
    P8[8 あとの時間の測定]
    P1 --> P2 --> P3 --> P4 --> P5 --> P6 --> P7 --> P8
```

- 1つ目: 比べる E2E のテストを入れ、CI の成果物から取り出した今の画面の記録 `baseline/requests.json` と写真 `baseline/screenshots/` を足す。消す部品の動きの一覧の動きのうち、今のテストが確かめていない動きのテストを、今のコードで書いて通す。前の時間を測って `timing.md` に書く
- 2つ目: Node.js を 26 に、pnpm を 11.29.0 に上げる。Dockerfile と `.github/` の下の3つのファイルを所有者のコマンドで書き換える
- 3つ目: oxlint と oxfmt に替え、ESLint、Prettier、5つの部品の差分ファイルを消す。lint の決まりの確認を入れる。escape-hatch、CODEOWNERS、Claude が自分で書き換えられないファイルの一覧、自動の直しの Claude に渡す文を、所有者のコマンドで書き換える
- 4つ目: TypeScript を 7 に替え、Vite、テストの道具、残す部品を最新の版に上げる。React と React Router は、実装のときに新しい版が出ていれば上げる
- 5つ目: orval の設定と作り直しの検査を入れ、apiClient を作り、axios、axios-auth-refresh と手で書いた API の関数と型を消す。比べる E2E のテストで、要求が基準と同じことを確かめる
- 6つ目: 消す部品を自前の部品に替え、使っていない部品を消す。要らなくなった版の上書きを消す
- 7つ目: 公式の文書が勧める書き方に書き換え、文書を書き換える
- 8つ目: あとの時間を測り、前とあとを並べた表を `timing.md` と PR の本文に書く。入れ替えの前の写真とあとの写真を比べ、違う画面の写真を並べて所有者に示す

すぐ直せる不具合は、その不具合のあるファイルを変える PR の中で直す。どの PR も、利用者の操作の結果が今より悪くならないことを、比べる E2E のテストと今のテストで確かめてからマージする。
