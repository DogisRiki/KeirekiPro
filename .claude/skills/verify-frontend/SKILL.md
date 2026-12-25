---
description: frontendの品質ゲート(format→lint→typecheck→テストを実行してcoverageを測る)を順次実行し、結果を要約報告する。frontend配下を変更したら完了報告前に必ず実行する。
---

# verify-frontend

## Job

frontendの品質ゲートを規定の順序で直列実行し、PASS/FAILを判定する。ループの検証端点。

## Steps

以下を**この順で1つずつ**実行する(並列実行禁止)。途中で失敗したら、Claude は、直したあとに先に書式の自動修正(下の箇条の `format:fix` と `lint:fix`)をかけ、失敗したコマンドだけを実行し直す。テストが失敗したときは、失敗したテストのファイルだけを実行し直す。Claude は、失敗したコマンドが通ってから、**最初のコマンドから1回だけやり直す**。

```
bash .claude/scripts/parallel/run-check.sh frontend pnpm run format
bash .claude/scripts/parallel/run-check.sh frontend pnpm run lint
bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck
bash .claude/scripts/parallel/run-check.sh frontend pnpm run coverage
```

- `pnpm run coverage` は、単体テストを全部実行してカバレッジを測る。Claude は、全部のテストを実行する `pnpm test` を、別に実行しない。別に実行すると、同じテストが2回実行される

- `run-check.sh` は、いまの worktree(worktree のセッションでは worktree の最上位)を読み込んだ1回きりのコンテナで、コマンドを動かす。Claude は、起動したままの常駐コンテナの中で品質チェックを動かさない
- コンテナのイメージは、`docker/frontend/Dockerfile` と、Dockerfile がコピーするファイルの中身に合うものを使う。無ければ、`run-check.sh` がコマンドの前にビルドする
- format失敗時は `pnpm run format:fix`、lint失敗時は `pnpm run lint:fix` で自動修正を先に試す。自動修正も `bash .claude/scripts/parallel/run-check.sh frontend pnpm run format:fix` のように `run-check.sh` で呼ぶ
- 単発のテストや検査(単体テストのコマンドにファイルを渡す `pnpm test <ファイル>` など)も、`bash .claude/scripts/parallel/run-check.sh frontend pnpm test <ファイル>` のように `run-check.sh` で実行する
- 単体テストのコマンド(`pnpm test` と `pnpm run coverage`)は、テストを実行するときに型を検査しない。型の誤りは `pnpm run typecheck`(CIの `pnpm run build` と同じ型検査)で検出する
- 4つのコマンドのそれぞれが終了コード0で終わったときに、`run-check.sh` は、検査を始めたときの `frontend/` の中身の値とコミットを、worktree の `.claude/.state/gate-run-frontend-<コマンド>.txt` に書く。4つの記録がすべていまの中身の値と同じときだけ、`frontend/` は検査済みになる。検査の途中か検査のあとにファイルを直すか、消すか、名前を変えたときは、Claude は、最初のコマンドからやり直す

## 順番待ちと検査できないとき

`run-check.sh` は、コマンドの終了コードをそのまま返す。ただし、次の3つの終了コードのときは、`run-check.sh` はコマンドを動かしていない。

- 終了コード10(同時に実行できる数に達していて待たなかった): Claude は、出された `[parallel] 順番待ち:` の行(どのIssueのチェックを待つか)を所有者に伝え、同じコマンドに `--wait` を付けて(例 `bash .claude/scripts/parallel/run-check.sh --wait frontend pnpm run lint`)、Bash の `run_in_background` で呼び直す。Claude は、このときの Bash の `timeout` を、待ちの上限(1800秒)とそのコマンドの実行時間の和より長くする(目安は3600000ミリ秒)。`--wait` は、待ったあとに同じ呼び出しの中でコマンドを動かすので、`run_in_background` の既定の30分では足りない。呼び直した結果の終了コードを、そのコマンドの結果として扱う
- 終了コード69(検査の環境を用意できなかった): Claude は、そのコマンドを不合格として扱い、出された `[parallel] 検査できない:` の理由を所有者に報告する。コードを直しても解けないので、Claude は修正の繰り返しに入らない
- 終了コード75(待ちの上限に達した): Claude は、そのコマンドを不合格として扱い、どのIssueのチェックを待っていたか(出された `[parallel] 順番待ち:` の行)を所有者に報告する。Claude は修正の繰り返しに入らない

これら以外の0でない終了コードは、コマンドそのものの失敗である。Claude は、上の手順のとおり修正してからやり直す。

## Rules(ゴールハック禁止則)

「見かけの合格」を作る次の行為を**絶対に行わない**(escape-hatch CIも機械検知する):

- テストへの `.skip` / `.only` / `.skipIf` / `.runIf` / `.todo` / `.fails` / `.fixme` / `xit` / `xdescribe` と、`{ skip: true }` のような設定の値の追加
- 既存テストのアサーション削除・弱体化(意図的な変更はPR本文に `Test-Change-Justification:` を記載)
- `@ts-ignore` / `@ts-expect-error` と、lint の検査を外すコメントの注釈の追加(注釈の名前は `frontend/CLAUDE.md`)
- カバレッジの閾値と lint の決まりを書いた設定のファイルの変更(CODEOWNERS保護対象。ファイルの一覧は `frontend/CLAUDE.md` の「品質チェックの設定のファイル」)
- カバレッジ不足を「テスト対象の削除」で解消すること

カバレッジ閾値に届かない場合は、**テストを追加して**満たす。
新規テストは対象コードを一時的に壊して失敗することを確認してから戻す。壊す箇所の数と、壊したコピーの作り方と実行のしかたは、`.kiro/steering/tech.md` の「テストの完全性」に従う。

## Report

```
frontend の品質チェックの結果:
- format による書式の整え: <通った、または通らなかった>
- lint による書き方の検査: <通った、または通らなかった>
- typecheck による型の検査: <通った、または通らなかった>
- coverage によるテストの実行とカバレッジの検査: <通った、または通らなかった>。テストの数は<数>件。カバレッジは、テストで動いたコードの割合です
  - 文の割合: <数>%
  - 分岐の割合: <数>%
  - 関数の割合: <数>%
  - 行の割合: <数>%
```

Claude は、文の割合に Stmts の列の値を、分岐の割合に Branch の列の値を、関数の割合に Funcs の列の値を、行の割合に Lines の列の値を書く。

通らなかったチェックがあるときは、Claude は、失敗したファイルとテストの名前と、エラーの要点と、どう直すかを添える。
