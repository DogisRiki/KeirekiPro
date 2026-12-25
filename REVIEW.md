# Review instructions

`/code-review`(ローカル一次レビュー)のカスタマイズ。日本語で報告すること。

## Important(重大)と判定するもの

- ロジックバグ・データ破壊・リグレッション
- セキュリティ問題(認証・認可の欠落、シークレット露出、インジェクション)
- アーキテクチャ境界違反(backend のパッケージの依存の向きの逆流、frontend の feature間import。依存の向きの検査とlintで検出できない設計逸脱を含む)
- DBスキーマの後方非互換変更(expand-contract規約違反。`backend/CLAUDE.md` 参照)
- ゴールハックの兆候(テストskip・アサーション削除・カバレッジ/lint除外の追加・閾値緩和)
- 参照Issueの本文の「完了条件」「決定した方式」「対象外」の節との明確な不一致。2026-12-25 より前に起票されたIssueでは、この3つの節の名前が「どうなれば解決か」「決めた方式」「やらないこと」である

## Nit(軽微)の扱い

- スタイル・命名・コメントの改善提案はNitとし、1レビューあたり最大5件まで
- frontend と backend の書式の検査が強制済みの整形観点は報告しない

## レビュー対象外

- 生成物: `frontend/dist/` `frontend/coverage/` `frontend/playwright-report/` と、backend の品質チェックが書くファイル(`backend/.gitignore` に載せたもの)
- 自動生成されたロックファイル: `frontend/pnpm-lock.yaml`
- ドキュメントのみの変更におけるコード観点の指摘
