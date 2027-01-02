---
name: verify-terraform
description: "terraformの品質ゲート(fmt→validate→tflint→checkov)を順次実行し、結果を要約報告する。terraform配下を変更したら完了報告前に必ず実行する。"
---

# verify-terraform

`.claude/skills/verify-terraform/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
