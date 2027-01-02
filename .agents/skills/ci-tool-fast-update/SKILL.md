---
name: ci-tool-fast-update
description: "CI の Node.js・Trivy・Terraform のバージョンを、公開から72時間経っていないバージョンに変更するときの Claude の手順。脆弱性を修正したバージョンを72時間待たずに導入するよう所有者が会話で指示したときに必ず使う。配布元の署名でバージョンを確認し、確認できなければバージョンを変更しない。"
---

# ci-tool-fast-update

`.claude/skills/ci-tool-fast-update/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
