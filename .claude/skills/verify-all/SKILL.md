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

   (未コミット変更とブランチ差分の両方を見る)

2. 変更されたパスに応じて、該当領域のverifyを**この順で直列**に実行する(並列実行禁止):
   - `.sh` のファイルに変更あり(消したファイルも含む) → 下の「シェルスクリプトの検査」の手順
   - `frontend/` に変更あり → `/verify-frontend` の手順
   - backend の品質チェックを動かすファイルに変更あり → `/verify-backend` の手順。コマンドは、`backend/CLAUDE.md` の「完了前コマンド」に書いた品質チェックの全体のコマンドの1つである
   - `terraform/` に変更あり → `/verify-terraform` の手順
   - 上記以外のみ(doc/.github等) → コマンド実行は不要。その旨を報告する

   backend の品質チェックを動かすファイルは、`/verify-backend` の「品質チェックを動かすファイル」の形で見分ける。この形は、`ci.yaml` の見分け `backend_go` と同じである。
   `backend/` の下でも、その形に当たらないファイル(`backend/CLAUDE.md` など)だけが変わったときは、backend のコマンドは動かさない

   各verifyの手順は、コマンドを `bash .claude/scripts/parallel/run-check.sh <領域> <コマンド>` で呼び、いまの worktree(worktree のセッションでは worktree の最上位)を1回きりのコンテナで検査する。
   変更領域の判定の `git` も、いまの worktree で実行する。

   **シェルスクリプトの検査**: Claude は、次のコマンドで、worktree のすべての `.sh` のファイルを、一度に shellcheck に渡す。

   ```bash
   cd "$(git rev-parse --show-toplevel)" && git ls-files -z --cached --others --exclude-standard -- '*.sh' | perl -0 -ne 'chomp; print "$_\0" if -f' | xargs -0 docker run --rm -v "$(pwd -W 2>/dev/null || pwd):/mnt" koalaman/shellcheck:v0.11.0
   ```

   - 終了コードが0なら通った、0でなければ通らなかったとする。CI のジョブ `shellcheck`(`.github/workflows/guardrails.yaml` の「Lint shell scripts (shellcheck)」)と同じく、info と style の警告も通らなかったとする
   - 変えたファイルだけでなく、すべての `.sh` のファイルを渡すのは、CI と同じ判定にするためである。変えたファイルだけを渡すと、shellcheck が `. "$LIB"` で読み込む先のファイルをたどらず、CI だけが警告を出す
   - `--others --exclude-standard` は、まだコミットしていない新しい `.sh` のファイルを検査に入れる。verify-all はコミットの前に動くので、入れないと新しいファイルの誤りを見落とす。`perl` は、worktree から消したファイルを渡さないために使う。消したファイルを渡すと、shellcheck がファイルを読めずに失敗する
   - shellcheck のイメージのバージョンは、`guardrails.yaml` のバージョンと同じにする。`guardrails.yaml` のバージョンを変えるときは、このコマンドのバージョンも同じ変更で変える。バージョンが違うと、ローカルと CI とで、どの書き方を誤りとするかが変わる
   - このコマンドは `run-check.sh` を通さない。shellcheck は数秒で終わり、compose のサービスも worktree のボリュームも使わないので、同時に実行する数を抑える必要が無いためである
   - Docker につながらずに失敗したとき(`docker run` が Docker のデーモンにつながらないという文を出したとき)は、コードを直しても解けない。Claude は、その文を所有者に報告し、修正の繰り返しに入らない

3. いずれかがFAILなら修正し、**修正した領域のverifyを最初から**やり直す。
   ただし、`run-check.sh` の終了コード69(検査の環境を用意できなかった)と75(待ちの上限に達した)によるFAILは、コードを直しても解けない。
   Claude は、そのFAILの理由を所有者に報告し、修正の繰り返しに入らない。終了コード10(順番待ち)の扱いは、各verifyの「順番待ちと検査できないとき」に従う。

## gate-work 用の worktree があるときの動かし方

gate-work 用の worktree とは、Claude Code の設定とフックを変えるために、gate-work のスキルの `gate-work.sh open` が作った worktree を指す。
gate-work 用の worktree で作業しているときは、検査する変更は gate-work 用の worktree にあるので、Claude は、上の Steps のコマンドを次の形に替えて動かす。順番と合否の決まりは変えない。

この節の `gate-work.sh` は、`bash .claude/scripts/gate-work/gate-work.sh` を指す。Claude は、`gate-work.sh` を、セッションの worktree の最上位で、単独のコマンドとして呼ぶ。

- 変更領域の判定: `gate-work.sh git status --porcelain` と `gate-work.sh git diff --name-only origin/main...HEAD`
- シェルスクリプトの検査: `gate-work.sh shellcheck`。このコマンドは、上の「シェルスクリプトの検査」と同じコマンドを、gate-work 用の worktree で動かす。上のコマンドの shellcheck のバージョンを変えるときは、`gate-work.sh` のバージョンも同じ変更で変える
- 各 verify の `run-check.sh`: `gate-work.sh run .claude/scripts/parallel/run-check.sh <領域> <コマンド>`。たとえば、`/verify-frontend` の `bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck` は、`gate-work.sh run .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck` になる。`gate-work.sh run` は `run-check.sh` の終了コードをそのまま返すので、Claude は、順番待ちと検査できないときの扱いを、各 verify のとおりにする

## Rules

- 各verify Skillのゴールハック禁止則をすべて適用する
- 「時間がかかるから」という理由でcoverage/checkを省略しない(buildでの代替も不可)

## Report

```
品質チェックの結果:
- 変更があった領域: frontend、backend
- シェルスクリプトの shellcheck による検査: <通った、または通らなかった、または .sh のファイルの変更が無いので動かしていない>
- /verify-frontend による frontend の品質チェック: <通った、または通らなかった>
- /verify-backend による backend の品質チェック: <通った、または通らなかった>
- /verify-terraform による terraform の品質チェック: 変更が無いので動かしていない
```

Claude は、領域ごとの詳しい結果を、その領域の verify のスキルの「Report」の節の形で添える。
