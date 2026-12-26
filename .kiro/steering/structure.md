# プロジェクト構成

## 構成の考え方

- **backend**: 機能のまとまり(`announcement` / `auth` / `contact` / `resume` / `users`)ごとにパッケージを分ける。
  起動処理、HTTP のエンドポイント、機能のパッケージ、機能によらないパッケージの順に、一方向に依存する。
  パッケージの一覧と迷ったときの置き場所は `backend/CLAUDE.md` の「パッケージの分け方と依存の向き」に書いた
- **frontend**: feature-first。featureが縦に完結し、2つ以上のfeatureで必要になったものだけ
  共有層へ昇格させる。featureをまたぐ直接参照はしない
- ルールは文書ではなくテスト・lintで強制する(backend: 依存の向きの検査、frontend: oxlint)。
  新しいコードが既存パターンに従う限り、この文書の更新は不要

## ディレクトリパターン(代表例)

### backend(`backend/`)

| 場所 | 役割 | 例 |
|---|---|---|
| `cmd/keirekipro/` | 起動処理。設定を読み、各パッケージをつなぎ、HTTP のエンドポイントを開く | - |
| `internal/httpapi/` | ルートの登録と、HTTP のリクエストとレスポンスの変換 | `internal/httpapi/middleware/` |
| `internal/{機能}/` | 機能のまとまりごとの業務の処理 | `internal/resume/` |
| `internal/platform/{パッケージ}/` | 機能によらないパッケージ(設定、データベース、Redis、AWS、ログ、PDF) | `internal/platform/pdf/` |
| `api/openapi.yaml` | HTTP のエンドポイントの仕様書。エンドポイントの型はここから生成する | - |
| `db/queries/` | データベースへの問い合わせ。問い合わせのコードはここから生成する | `db/queries/resumes.sql` |
| `db/migrations/` | マイグレーション(expand-contract) | `V1__create_tables.sql` |

### frontend(`frontend/src/`)

| 場所 | 役割 | 例 |
|---|---|---|
| `features/{feature}/` | 機能単位の縦割り(`components/ hooks/ stores/ types/ utils/ constants/` のうち、要るもの) | `features/resume/` |
| `features/{feature}/index.ts` | featureの唯一の公開面(バレル) | 外部はここからのみimportできる |
| `components/{ui,layouts,errors}/` | feature非依存の共有UI | `ui/Button.tsx` |
| `pages/` | 薄いルーティングページ(featureのContainerを組むだけ) | `ResumeList.tsx` |
| `routes/` `providers/` | ルーター定義とプロバイダ合成 | `AppRouter.tsx`, `AppProvider.tsx` |
| `stores/` | アプリ全域の状態の保存先。`lib/store.ts` の `createStore` で作る | `userAuthStore.ts` |
| `lib/` | 外部ライブラリの設定 | `apiClient.ts`, `queryConfig.ts` |
| `config/` | パス・環境変数・テーマ・メッセージ | `paths.ts` |
| `test/` | 共有テストユーティリティ | `testUtils.tsx` |

## 命名規約

### backend

- マイグレーションは `V{n}__snake_case_description.sql`
- テストのファイルの名前と置き方は、`backend/CLAUDE.md` の「テスト方針」に書いた

### frontend

- コンポーネントはPascalCase `.tsx`。Container/Presentationalを
  サフィックスで分ける(`LoginContainer.tsx` + `LoginForm.tsx`)
- フックは `use〜` camelCaseで、フック名 = ファイル名(`useCreateCareer.ts`)。API の関数は orval が
  `src/lib/api/generated/` に作るので、名前を付けない。ストアは `〜Store.ts`、ユーティリティは `〜Utils.ts`
- コンポーネントのサブフォルダはkebab-case可(`components/resume-list/`)
- テストは `{対象}.test.ts(x)`。複数ユニットにまたがるものは `{トピック}.integration.test.tsx`
- 共有フォルダとfeatureは必ず `index.ts` のバレルを持つ

## import・依存ルール

### frontend(oxlintで機械強制)

- パスエイリアス `@/` → `src/`(tsconfigで定義、バレル内部でも使う)
- **feature → 他のfeature: 禁止**(エイリアス・相対パスの両方をoxlintが遮断)
- **featureへのdeep import: 禁止**。`@/features/{feature}` (index.ts経由)のみ許可
- **共有層(`components/` `config/` `hooks/` `lib/` `providers/` `types/` `utils/`)から
  featureへの参照: 禁止**

### backend(依存の向きの検査で機械強制)

- 依存の向きは、起動処理 → HTTP のエンドポイント → 機能のパッケージ → 機能によらないパッケージの一方向とする。
  機能のパッケージどうしの依存は、検査の許可に足したものだけを許す
- 依存の向きの検査の設定はゲート設定ファイルである。設定のファイルは `backend/CLAUDE.md` に、変更が要るときの決まりはルートの `CLAUDE.md` の「自律動作の境界」に書いた

## テストの配置

| 領域 | 場所 | 対応関係 |
|---|---|---|
| backend | 対象のコードと同じパッケージ | データベースと Redis を使うテストは、ほかのテストと別のファイルに置く |
| backendのテストのデータ | パッケージの `testdata/` と `backend/testdata/fixtures/` | 使い回すテストのデータ |
| frontend | 対象の隣の `__tests__/` | コロケーション。サブ構造もミラーする |
| 画面のテスト | `frontend/e2e/` | 画面だけを起動し、固定の応答を返す |
| 総合テスト | `frontend/e2e/system/` | PR ごとに実行するものは `every-pr/`、マージ後に main でだけ実行するものは `after-merge/` |

テスト戦略の対応: backend は、データベースと Redis を使う処理をコンテナで動かす結合テストで、
HTTP のエンドポイントをリクエストとレスポンスの取り決めのテストで確かめる。frontendの描画テストは `src/test/` の
`renderWithProviders` を使い、`resetStoresAndMocks` で後始末する。
