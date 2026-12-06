#!/usr/bin/env bash
# 一键把当前分支变成 PR 并合进默认分支：本机检查 → 推分支 → 开 PR（附检查结果）→ 通过就 squash 合并。
# 检查在本机跑（scripts/ship_checks.sh），不占 GitHub Actions 额度。由 pr-flow 技能安装，通用版。
#
# 用法（在分支上、改动已提交）：scripts/ship_pr.sh ["PR 标题"]
#   检查不过：照样开 PR，但标成草稿、写上失败原因，不合并。
#   SHIP_NO_MERGE=1：只开 PR 不合并（先走多模型审核/独立验收，再跑一次本脚本合并）。
#   SHIP_FULL=1：传给 ship_checks.sh，跑全套检查。
set -euo pipefail

die() { echo "ship_pr: $*" >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
base=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##') || true
if [[ -z ${base:-} ]]; then
  git remote set-head origin --auto >/dev/null 2>&1 || true
  base=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##') || base=main
fi
branch=$(git symbolic-ref --short HEAD 2>/dev/null) || die "不在分支上（detached HEAD）"
[[ $branch != "$base" ]] || die "你在 ${base} 上。先开分支：git switch -c fix/xxx（或用独立 worktree）"
[[ -z $(git status --porcelain --untracked-files=no) ]] || die "有没提交的改动，先 commit（只提交自己这件事的文件）"

# 推送账号要和仓库主人一致（gh 有多个账号时）
owner=$(git remote get-url origin | sed -E 's#.*github\.com[:/]([^/]+)/.*#\1#')
prev=$(gh api user --jq .login 2>/dev/null || true)
if [[ -n $prev && $prev != "$owner" ]] && gh auth status 2>/dev/null | grep -q "account ${owner} "; then
  gh auth switch -u "$owner" >/dev/null 2>&1 && trap 'gh auth switch -u "$prev" >/dev/null 2>&1 || true' EXIT
fi

git fetch -q origin "$base"
if ! git rebase -q "origin/${base}"; then
  git rebase --abort || true
  die "和 ${base} 有冲突，先手动 git rebase origin/${base} 解决"
fi
changed=$(git diff --name-only "origin/${base}...HEAD")
[[ -n $changed ]] || die "和 ${base} 比没有改动"

log=$(mktemp -t ship_pr.XXXXXX)
results=()
ok=1
checks=scripts/ship_checks.sh
[[ -x $checks ]] || die "缺 ${checks}（本仓库的检查命令），用 pr-flow 技能补上"
t0=$SECONDS
# ship_checks.sh 每项检查输出一行「RESULT ✅|❌ 名字」，其余输出进日志
while IFS= read -r line; do
  case $line in RESULT\ *) results+=("- ${line#RESULT }"); [[ $line == *❌* ]] && ok=0 ;; *) printf '%s\n' "$line" >>"$log" ;; esac
done < <(CHANGED="$changed" BASE="origin/${base}" SHIP_FULL="${SHIP_FULL:-}" "$checks" 2>&1; echo "RESULT_EXIT $?")
if grep -q "RESULT_EXIT [1-9]" "$log" 2>/dev/null; then ok=0; fi
(( ${#results[@]} > 0 )) || { results+=("- ❌ ship_checks.sh 没报告任何检查"); ok=0; }
results+=("- 共 $((SECONDS - t0)) 秒")

title=${1:-$(git log --reverse --format=%s "origin/${base}..HEAD" | head -1)}
body=$(printf '%s\n' "## 本机检查（scripts/ship_pr.sh）" "${results[@]}" "" "## 改动文件" "$(sed 's/^/- /' <<<"$changed")")
if (( ! ok )); then body+=$'\n\n## 失败输出（最后 60 行）\n```\n'"$(tail -60 "$log")"$'\n```'; fi

git push -q --force-with-lease -u origin "HEAD:refs/heads/${branch}"
if url=$(gh pr view "$branch" --json url --jq .url 2>/dev/null); then
  gh pr edit "$branch" --title "$title" --body "$body" >/dev/null
else
  draft=()
  (( ok )) || draft=(--draft)
  url=$(gh pr create --base "$base" --head "$branch" --title "$title" --body "$body" ${draft[@]+"${draft[@]}"})
fi
printf '%s\n' "${results[@]}"
(( ok )) || die "检查没过，PR 留着没合：${url}（完整日志 ${log}）"
if [[ ${SHIP_NO_MERGE:-} == 1 ]]; then echo "已开 PR，按要求不合并：${url}"; exit 0; fi

gh pr ready "$branch" >/dev/null 2>&1 || true
gh pr merge "$branch" --squash >/dev/null
[[ $(gh pr view "$branch" --json state --jq .state) == MERGED ]] || die "合并命令返回了，但 PR 没显示已合并：${url}"
git push -q origin --delete "$branch" 2>/dev/null || true
echo "已合并：${url}"
