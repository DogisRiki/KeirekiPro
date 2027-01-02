---
name: request
description: "要望の壁打ちを開始するスキル。所有者が実行した時点から、AIが聞き取りと決定の記録を行い、別の Claude に考慮漏れを探させてから、最後に file-issue スキルで要望のIssueを起票する。人間が実行する。"
disable-model-invocation: true
---

# request

所有者か開発者が、このスキルの名前を書いて依頼したときだけ実行する。

`.claude/skills/request/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
