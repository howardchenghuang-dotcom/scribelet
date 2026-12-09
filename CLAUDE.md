
## 提交规矩（pr-flow，12/06 起所有项目统一）

改代码一律走 PR，不直接推默认分支（本机 pre-push 钩子会拦）：

1. 在独立 worktree 里开分支改：`git worktree add -b fix/xxx <目录> origin/<默认分支>`；别在主副本上直接改，别的会话也在用。
2. 一个分支只做一件事；能拆就拆成几个小 PR，按顺序一个个合。
3. 提交后运行 `scripts/ship_pr.sh`：本机跑 `scripts/ship_checks.sh` → 推分支 → 开 PR（附检查结果）→ 通过就自动 squash 合并；不过就留草稿 PR，修好再跑一次。要先审核再合并时用 `SHIP_NO_MERGE=1 scripts/ship_pr.sh`。
4. 修完 bug 能写成检查的，加进 `scripts/ship_checks.sh` 或全仓规则，先确认它在故意写错的拷贝上报红。
5. 部署只发已经合进默认分支的版本。
6. 检查都在 Mac 本机跑，不用 GitHub Actions（不占额度）。

### 多模型审核（土豆姐原版）

不是一两行的改动，合并前请另一家模型用同一份说明挑刺：Gemini 4 Neon、推理中（用户定：12/06 不用 Codex，12/09 推理改中），用 agy 命令行跑，不点桌面 App；只收跑出来的问题（附命令、实际输出、应有结果）。其余照土豆姐原文 `~/.claude/skills/poteto-mode/SKILL.md`，不自己加步骤（2026-12-09 用户令）。
