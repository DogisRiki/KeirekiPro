# 承認を残して直した前の段階の記録

## 1. design を承認を残して直した(2026-12-05T11:19:36Z)

- 直した段階: design
- 見つけたレビュー: tasks のサイクル1 往復1
- もとになった穴: T1-1-4
- 直しをレビューする往復: tasks のサイクル1 往復2

### design.md「テストの方針」

直す前:

> Claude は、テストのファイルを、`.github/CLAUDE.md` のとおり、`alpine:3` のコンテナに写して流し、PR の前に CI の環境変数を入れた形でも流す。Claude は、場合の名前を環境変数 `KP_TEST_CASE` に入れて、直した場合だけを選んで流す。`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh` の3つは、場合を選ぶ形を持たない。そのため、Claude は、この3つのファイルを全体で流す。

直した後:

> Claude は、テストのファイルを、`.github/CLAUDE.md` のとおり、`alpine:3` のコンテナに写して流し、PR の前に CI の環境変数を入れた形でも流す。Claude は、場合の名前を環境変数 `KP_TEST_CASE` に入れて、直した場合だけを選んで流す。`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh`、`test-sync-labels.sh`、`test-report.sh`、`test-github.sh` の6つは、場合を選ぶ形を持たない。そのため、Claude は、この6つのファイルを全体で流す。

### 差分

```diff
diff --git a/.claude/.state/spec-review/replace-codex-review-with-code-review__design.kept-fix-before.md b/.kiro/specs/replace-codex-review-with-code-review/design.md
index f162c2f2..464eae25 100644
--- a/.claude/.state/spec-review/replace-codex-review-with-code-review__design.kept-fix-before.md
+++ b/.kiro/specs/replace-codex-review-with-code-review/design.md
@@ -419,7 +419,7 @@ Claude は、1行の作業を終えるごとに、Issue #1080 に、終えた作
 
 ## テストの方針
 
-Claude は、テストのファイルを、`.github/CLAUDE.md` のとおり、`alpine:3` のコンテナに写して流し、PR の前に CI の環境変数を入れた形でも流す。Claude は、場合の名前を環境変数 `KP_TEST_CASE` に入れて、直した場合だけを選んで流す。`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh` の3つは、場合を選ぶ形を持たない。そのため、Claude は、この3つのファイルを全体で流す。
+Claude は、テストのファイルを、`.github/CLAUDE.md` のとおり、`alpine:3` のコンテナに写して流し、PR の前に CI の環境変数を入れた形でも流す。Claude は、場合の名前を環境変数 `KP_TEST_CASE` に入れて、直した場合だけを選んで流す。`test-collect-inventory.sh`、`test-check-canary-results.sh`、`test-check-audit-skipped-required.sh`、`test-sync-labels.sh`、`test-report.sh`、`test-github.sh` の6つは、場合を選ぶ形を持たない。そのため、Claude は、この6つのファイルを全体で流す。
 
 - 期待一覧から `codex-review` を消す要件1.5と、カナリアの PR の種類から Codex の審査の種類を外す要件1.7と、残る検査とテストが今と同じに通る要件1.9の単体テスト:
   - `test-check-canary-results.sh` で、5種のカナリアが期待する検査に対応し、`known-bug` の PR を探さないことと、止めた検査を停止中として扱う処理が `escape-hatch` を止めた見本で動き続けることを確かめる
```
