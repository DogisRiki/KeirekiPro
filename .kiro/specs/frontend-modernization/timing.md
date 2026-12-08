# 開発のコマンドの時間(入れ替えの前とあと)

Claude は、design.md の「時間の測り方」の節のとおりに、5つのコマンドの時間を、入れ替えの前とあとに同じ PC の開発者のコンテナの中で測る。この表の値は、下に書いた1台の PC での値である。

## 測った PC

| 項目 | 値 |
|---|---|
| OS | Windows 11 Home 10.0.26300 |
| CPU | 12th Gen Intel Core i7-12700(12コア、20スレッド) |
| メモリ | 16,839,327,744 バイト(約15.7GiB) |
| Docker に割り当てたメモリ | 前は 8,155,660,288 バイト、あとは 8,155,664,384 バイト(どちらも約7.6GiB)。`docker info --format '{{.MemTotal}}'` の値 |

## 測り方

- Claude は、`bash .claude/scripts/parallel/run-check.sh --wait frontend` で、コマンドごとに、慣らしの1回のあとに5回ずつ測った。表には慣らしの1回を入れない
- Claude は、毎回の前に、道具の作業のフォルダ(`node_modules/.vite`、`node_modules/.cache`、`node_modules/.tmp`、`.vitest`、`coverage`、`dist`)を消した。`node_modules/.tmp` には、`tsc -b` の組み立ての記録のファイルが入る
- Claude は、時間を、bash の `time pnpm run <コマンド>` が出す経過時間(`TIMEFORMAT` の `%R`)で測った。単位は秒である
- `run-check.sh` は毎回新しいコンテナを作り、そのたびに Corepack が pnpm を取り込む。取り込みの時間はネットワークで変わり、コマンドの時間ではないので、Claude は、`time` の前に `pnpm --version` を1回打って取り込みを済ませてから測った。入れ替えのあとは、pnpm が開発者のコンテナのイメージに入っていて取り込みが無いが、Claude は、同じく `pnpm --version` を1回打ってから測った
- 前の値は、コミット `de8ce1f9` の作業フォルダで測った。あとの値は、大タスク7の PR #1135 を main に入れたコミット `5532134e` の作業フォルダで、2026-12-08 に測った

## 時間の表(秒)

| コマンド | 時 | 1回目 | 2回目 | 3回目 | 4回目 | 5回目 | 真ん中の値 |
|---|---|---|---|---|---|---|---|
| `build` | 前 | 10.299 | 9.937 | 10.170 | 10.062 | 10.124 | 10.124 |
| `build` | あと | 4.275 | 4.264 | 3.655 | 3.765 | 4.129 | 4.129 |
| `format` | 前 | 12.836 | 12.917 | 13.287 | 13.207 | 13.461 | 13.207 |
| `format` | あと | 0.645 | 0.656 | 0.761 | 0.732 | 0.725 | 0.725 |
| `lint` | 前 | 66.551 | 65.878 | 65.895 | 65.566 | 62.931 | 65.878 |
| `lint` | あと | 2.381 | 2.339 | 2.334 | 2.486 | 2.382 | 2.381 |
| `typecheck` | 前 | 8.285 | 8.000 | 8.093 | 7.715 | 7.974 | 8.000 |
| `typecheck` | あと | 2.412 | 2.467 | 2.035 | 2.029 | 2.198 | 2.198 |
| `coverage` | 前 | 60.088 | 58.088 | 58.839 | 57.042 | 57.429 | 58.088 |
| `coverage` | あと | 53.657 | 53.725 | 53.654 | 53.554 | 53.729 | 53.657 |

5つのコマンドのどれも、真ん中の値が前より短くなった。前より長くなった項目は無い。

## コマンドの中身の前とあと

| コマンド | 前に動かした道具 | あとに動かした道具 |
|---|---|---|
| `build` | TypeScript 5 の `tsc -b` と Vite 8 | TypeScript 7 の `tsc -b` と Vite 8 |
| `format` | Prettier の `prettier --check ./src` | oxfmt の `oxfmt --check ./src` |
| `lint` | ESLint の `eslint ./src` | oxlint の `oxlint --type-aware ./src` |
| `typecheck` | TypeScript 5 の `tsc -b` | TypeScript 7 の `tsc -b` |
| `coverage` | Vitest 4 の `vitest run --coverage` | Vitest 5 の `vitest run --coverage` |
