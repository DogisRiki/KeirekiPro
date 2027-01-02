---
name: memory-inspect-now
description: "Claude のメモリを、会話の中で1つずつ開発者に提示し、削除するかどうかを質問して点検する手順。次の2つの場面で必ず使う。開発者が /memory-inspect-now と入力したとき。開発者が「メモリを点検して」のように、会話でメモリの点検を依頼したとき。"
---

# memory-inspect-now

`.claude/skills/memory-inspect-now/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
