---
name: vuln-watch
description: "直近7日に公表された脆弱性を4つの情報源から収集し、このリポジトリのライブラリと開発者の PC のソフトへの影響を提示する手順。開発者が /vuln-watch と入力したときだけ動作する。"
disable-model-invocation: true
---

# vuln-watch

所有者か開発者が、このスキルの名前を書いて依頼したときだけ実行する。

`.claude/skills/vuln-watch/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
