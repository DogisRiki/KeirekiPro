---
description: 変更領域を判定して該当するverify(shellcheck/frontend/backend/terraform)を直列実行する。コミット・PR作成前の標準ゲート。
---

# verify-all

## Job

`git diff` から変更領域を判定し、該当する verify Skill を直列実行する。
コミット前・PR作成前(/ship-it)の標準ゲート。

## Steps

1. 変更領域を判定する:

```
git status --porcelain
```

```
git diff --name-only origin/main...HEAD
```

   (未コミット変更とブランチ差分の両方を確認する)

2. 変更されたパスに応じて、該当領域のverifyを**この順で直列**に実行する(並列実行禁止):
   - `.sh` のファイルに変更あり(削除したファイルも含む) → 下の「シェルスクリプトの検査」の手順
   - `frontend/` に変更あり → `/verify-frontend` の手順
   - backend の品質チェックを実行するファイルに変更あり → `/verify-backend` の手順。コマンドは、`backend/CLAUDE.md` の「完了前コマンド」に書いた品質チェックの全体のコマンドの1つである
   - `terraform/` に変更あり → `/verify-terraform` の手順
   - 上記以外のみ(doc/.github等) → コマンド実行は不要。その旨を報告する

   backend の品質チェックを実行するファイルは、`/verify-backend` の「品質チェックを実行するファイル」の形で判定する。この形は、`ci.yaml` のフィルター `backend_go` と同じである。
   `backend/` の下でも、その形に一致しないファイル(`backend/CLAUDE.md` など)だけが変わったときは、backend のコマンドは実行しない

   各verifyの手順は、コマンドを `bash .claude/scripts/parallel/run-check.sh <領域> <コマンド>` で呼び、現在の worktree(worktree のセッションでは worktree の最上位)を1回きりのコンテナで検査する。
   変更領域の判定の `git` も、現在の worktree で実行する。

   **シェルスクリプトの検査**: Claude は、次のコマンドで、worktree のすべての `.sh` のファイルを、まとめて shellcheck に渡す。

   ```bash
   cd "$(git rev-parse --show-toplevel)" && git ls-files -z --cached --others --exclude-standard -- '*.sh' | perl -0 -ne 'chomp; print "$_\0" if -f' | xargs -0 docker run --rm -v "$(pwd -W 2>/dev/null || pwd):/mnt" koalaman/shellcheck:v0.11.0
   ```

   - 終了コードが0なら成功、0でなければ失敗とする。CI のジョブ `shellcheck`(`.github/workflows/guardrails.yaml` の「Lint shell scripts (shellcheck)」)と同じく、info と style の警告も失敗とする
   - 変更したファイルだけでなく、すべての `.sh` のファイルを渡すのは、CI と同じ判定にするためである。変更したファイルだけを渡すと、shellcheck が `. "$LIB"` で読み込む先のファイルをたどらず、CI だけが警告を出力する
   - `--others --exclude-standard` は、まだコミットしていない新しい `.sh` のファイルを検査に含める。verify-all はコミットの前に実行されるので、含めないと新しいファイルの問題を見落とす。`perl` は、worktree から削除したファイルを渡さないために使う。削除したファイルを渡すと、shellcheck がファイルを読めずに失敗する
   - shellcheck のイメージのバージョンは、`guardrails.yaml` のバージョンと同じにする。`guardrails.yaml` のバージョンを変更するときは、このコマンドのバージョンも同じ変更で変更する。バージョンが違うと、ローカルと CI とで、どの書き方をエラーとするかが変わる
   - このコマンドは `run-check.sh` を使わない。shellcheck は数秒で終わり、compose のサービスも worktree のボリュームも使わないので、同時に実行する数を抑える必要が無いためである
   - Docker に接続できずに失敗したとき(`docker run` が Docker のデーモンに接続できないという文を出力したとき)は、コードを修正しても解消しない。Claude は、その文を所有者に報告し、修正を繰り返さない

3. いずれかがFAILなら修正し、**修正した領域のverifyを最初から**再実行する。
   ただし、`run-check.sh` の終了コード69(検査の環境を用意できなかった)と75(待ちの上限に達した)によるFAILは、コードを修正しても解消しない。
   Claude は、そのFAILの理由を所有者に報告し、修正を繰り返さない。終了コード10(順番待ち)の扱いは、各verifyの「順番待ちと検査できないとき」に従う。

## gate-work 用の worktree があるときの実行方法

gate-work 用の worktree とは、Claude Code の設定とフックを変更するために、gate-work のスキルの `gate-work.sh open` が作った worktree を指す。
gate-work 用の worktree で作業しているときは、検査する変更は gate-work 用の worktree にあるので、Claude は、上の Steps のコマンドを次の形に変更して実行する。順番と合否のルールは変更しない。

この節の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、セッションの worktree の最上位で、単独のコマンドとして呼ぶ。

- 変更領域の判定: `gate-work.sh git status --porcelain` と `gate-work.sh git diff --name-only origin/main...HEAD`
- シェルスクリプトの検査: `gate-work.sh shellcheck`。このコマンドは、上の「シェルスクリプトの検査」と同じコマンドを、gate-work 用の worktree で実行する。上のコマンドの shellcheck のバージョンを変更するときは、`gate-work.sh` のバージョンも同じ変更で変更する
- 各 verify の `run-check.sh`: `gate-work.sh run .claude/scripts/parallel/run-check.sh <領域> <コマンド>`。たとえば、`/verify-frontend` の `bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck` は、`gate-work.sh run .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck` になる。`gate-work.sh run` は `run-check.sh` の終了コードをそのまま返すので、Claude は、順番待ちと検査できないときの扱いを、各 verify のとおりに行う

## Rules

- 各verify Skillのゴールハック禁止則をすべて適用する
- 時間がかかることを理由にcoverage/checkを省略しない(buildでの代替も不可)

## Report

```
品質チェックの結果:
- 変更があった領域: frontend、backend
- シェルスクリプトの shellcheck による検査: <成功、または失敗、または .sh のファイルの変更が無いので実行していない>
- /verify-frontend による frontend の品質チェック: <成功、または失敗>
- /verify-backend による backend の品質チェック: <成功、または失敗>
- /verify-terraform による terraform の品質チェック: 変更が無いので実行していない
```

Claude は、領域ごとの詳しい結果を、その領域の verify のスキルの「Report」の節の形で添える。
