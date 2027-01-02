---
name: start
description: "Issueに着手するときに使うスキル。所有者が `/start` にIssue番号を付けて実行したときも、「#N をやって」のように言葉で着手を依頼したときも、Issueへの着手を依頼されたら必ず使う。AIがIssueの本文とその時点のコードを調査し、所有者に確認することがあるときと、大きな変更の方針を HTML で提示したときだけ停止し、どちらも無ければそのまま実装し、PR を作ってマージまで進める。"
---

# start

`.claude/skills/start/SKILL.md` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。

このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。
