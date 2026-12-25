---
description: frontendの品質ゲート(format→lint→typecheck→テストを実行してcoverageを測る)を順次実行し、結果を要約報告する。frontend配下を変更したら完了報告前に必ず実行する。
---

# verify-frontend

## Job

frontendの品質ゲートを規定の順序で直列実行し、PASS/FAILを判定する。ループの検証端点。

## Steps

以下を**この順で1つずつ**実行する(並列実行禁止)。途中で失敗したら、Claude は、修正したあとに先に書式の自動修正(下の箇条の `format:fix` と `lint:fix`)を実行し、失敗したコマンドだけを再実行する。テストが失敗したときは、失敗したテストのファイルだけを再実行する。Claude は、失敗したコマンドが成功してから、**最初のコマンドから1回だけ再実行する**。

```
bash .claude/scripts/parallel/run-check.sh frontend pnpm run format
bash .claude/scripts/parallel/run-check.sh frontend pnpm run lint
bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck
bash .claude/scripts/parallel/run-check.sh frontend pnpm run coverage
```

- `pnpm run coverage` は、単体テストをすべて実行してカバレッジを測定する。Claude は、すべてのテストを実行する `pnpm test` を、別に実行しない。別に実行すると、同じテストが2回実行される

- `run-check.sh` は、現在の worktree(worktree のセッションでは worktree の最上位)を読み込んだ1回きりのコンテナで、コマンドを実行する。Claude は、起動したままの常駐コンテナの中で品質チェックを実行しない
- コンテナのイメージは、`docker/frontend/Dockerfile` と、Dockerfile がコピーするファイルの内容に合うものを使う。無ければ、`run-check.sh` がコマンドの前にビルドする
- format失敗時は `pnpm run format:fix`、lint失敗時は `pnpm run lint:fix` で自動修正を先に実行する。自動修正も `bash .claude/scripts/parallel/run-check.sh frontend pnpm run format:fix` のように `run-check.sh` で呼ぶ
- 単発のテストや検査(単体テストのコマンドにファイルを渡す `pnpm test <ファイル>` など)も、`bash .claude/scripts/parallel/run-check.sh frontend pnpm test <ファイル>` のように `run-check.sh` で実行する
- 単体テストのコマンド(`pnpm test` と `pnpm run coverage`)は、テストを実行するときに型を検査しない。型のエラーは `pnpm run typecheck`(CIの `pnpm run build` と同じ型検査)で検出する
- 4つのコマンドのそれぞれが終了コード0で終了したときに、`run-check.sh` は、検査を開始したときの `frontend/` の内容のハッシュ値とコミットを、worktree の `.claude/.state/gate-run-frontend-<コマンド>.txt` に書く。4つの記録がすべて現在の内容のハッシュ値と同じときだけ、`frontend/` は検査済みになる。検査の途中か検査のあとにファイルを修正するか、削除するか、名前を変更したときは、Claude は、最初のコマンドから再実行する

## 順番待ちと検査できないとき

`run-check.sh` は、コマンドの終了コードをそのまま返す。ただし、次の3つの終了コードのときは、`run-check.sh` はコマンドを実行していない。

- 終了コード10(同時に実行できる数に達していて待たなかった): Claude は、出力された `[parallel] 順番待ち:` の行(どのIssueのチェックを待つか)を所有者に伝え、同じコマンドに `--wait` を付けて(例 `bash .claude/scripts/parallel/run-check.sh --wait frontend pnpm run lint`)、Bash の `run_in_background` で再度呼ぶ。Claude は、このときの Bash の `timeout` を、待ちの上限(1800秒)とそのコマンドの実行時間の和より長くする(目安は3600000ミリ秒)。`--wait` は、待ったあとに同じ呼び出しの中でコマンドを実行するので、`run_in_background` の既定の30分では足りない。再度呼んだ結果の終了コードを、そのコマンドの結果として扱う
- 終了コード69(検査の環境を用意できなかった): Claude は、そのコマンドを不合格として扱い、出力された `[parallel] 検査できない:` の理由を所有者に報告する。コードを修正しても解消しないので、Claude は修正を繰り返さない
- 終了コード75(待ちの上限に達した): Claude は、そのコマンドを不合格として扱い、どのIssueのチェックを待っていたか(出力された `[parallel] 順番待ち:` の行)を所有者に報告する。Claude は修正を繰り返さない

これら以外の0でない終了コードは、コマンドそのものの失敗である。Claude は、上の手順のとおり修正してから再実行する。

## Rules(ゴールハック禁止則)

「見かけの合格」を作る次の行為を**絶対に行わない**(escape-hatch CIも機械検知する):

- テストへの `.skip` / `.only` / `.skipIf` / `.runIf` / `.todo` / `.fails` / `.fixme` / `xit` / `xdescribe` と、`{ skip: true }` のような設定の値の追加
- 既存テストのアサーション削除・弱体化(意図的な変更はPR本文に `Test-Change-Justification:` を記載)
- `@ts-ignore` / `@ts-expect-error` と、lint の検査を除外するコメントの注釈の追加(注釈の名前は `frontend/CLAUDE.md`)
- カバレッジの閾値と lint のルールを書いた設定のファイルの変更(CODEOWNERS保護対象。ファイルの一覧は `frontend/CLAUDE.md` の「品質チェックの設定のファイル」)
- カバレッジ不足を「テスト対象の削除」で解消すること

カバレッジ閾値を満たさない場合は、**テストを追加して**満たす。
新規テストは対象コードを一時的に壊して失敗することを確認してから元に戻す。壊す箇所の数と、壊したコピーの作成方法と実行方法は、`.kiro/steering/tech.md` の「テストの完全性」に従う。

## Report

```
frontend の品質チェックの結果:
- format による書式の検査: <成功、または失敗>
- lint による書き方の検査: <成功、または失敗>
- typecheck による型の検査: <成功、または失敗>
- coverage によるテストの実行とカバレッジの検査: <成功、または失敗>。テストの数は<数>件。カバレッジは、テストで実行されたコードの割合です
  - 文の割合: <数>%
  - 分岐の割合: <数>%
  - 関数の割合: <数>%
  - 行の割合: <数>%
```

Claude は、文の割合に Stmts の列の値を、分岐の割合に Branch の列の値を、関数の割合に Funcs の列の値を、行の割合に Lines の列の値を書く。

失敗したチェックがあるときは、Claude は、失敗したファイルとテストの名前と、エラーの要点と、修正方法を添える。
