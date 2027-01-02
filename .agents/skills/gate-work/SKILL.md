---
name: gate-work
description: "Claude Code の設定とフック(.claude/settings.json、.claude/hooks/、フックが読み込むスクリプト、.github/labels.json、.github/audit/required-checks.json など)を変更して PR を作る手順。.claude/scripts/gate-guard/protected.json の protected に挙げたパスのファイルを1つでも変更するときに必ず使う。Claude Code の設定とフックを変更したブランチや、main より古いブランチをセッションの worktree で取り出す前と、gate-guard のプログラムに書き換えをブロックされたときにも使う。"
---

# gate-work

`.claude/skills/gate-work/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
