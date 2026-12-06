#!/usr/bin/env bash
# 本仓库合并前在 Mac 本机跑的检查（pr-flow 技能装的，按本仓库改）。
# 每项用：run "名字" 命令…   ——输出「RESULT ✅/❌ 名字」给 ship_pr.sh 汇总。
# 环境变量：CHANGED=改动文件列表（一行一个）；BASE=origin/默认分支；SHIP_FULL=1 时跑全套。
# 原则：只放机器能判对错的检查；一个 PR 的检查尽量 2 分钟内跑完，慢的放到 SHIP_FULL。
set -u
cd "$(git rev-parse --show-toplevel)"
run() { local n=$1; shift; echo "== ${n}"; if "$@"; then echo "RESULT ✅ ${n}"; else echo "RESULT ❌ ${n}"; fi; }
has() { grep -qE "$1" <<<"$CHANGED"; }
files() { grep -E "$1" <<<"$CHANGED" | while IFS= read -r f; do [[ -f $f ]] && printf '%s\n' "$f"; done; }

# ---- 通用检查（所有仓库都有）----
run "无冲突标记/行尾空白" git diff --check "${BASE}...HEAD"
if has '\.(sh|bash)$|(^|/)\.githooks/'; then
  run "shell 语法 + 变量紧跟中文要加花括号" bash -c '
    bad=0
    while IFS= read -r f; do
      bash -n "$f" || bad=1
      if LC_ALL=C grep -nE "\\\$[A-Za-z_][A-Za-z0-9_]*[^ -~[:space:]]" "$f"; then echo "↑ ${f}：变量后面紧跟中文时要写成 \${var} 形式（Mac bash 3.2 会把中文读进变量名）"; bad=1; fi
    done < <(grep -E "\.(sh|bash)$|(^|/)\.githooks/" <<<"$CHANGED" | while IFS= read -r f; do [[ -f $f ]] && echo "$f"; done)
    exit $bad'
fi
if has '\.json$'; then
  run "JSON 能解析" bash -c 'for f in $(grep -E "\.json$" <<<"$CHANGED"); do [[ -f $f ]] || continue; python3 -m json.tool "$f" >/dev/null || { echo "坏 JSON：$f"; exit 1; }; done'
fi
if has '\.py$'; then
  run "Python 语法" bash -c 'for f in $(grep -E "\.py$" <<<"$CHANGED"); do [[ -f $f ]] || continue; python3 -m py_compile "$f" || exit 1; done'
fi

# ---- 本仓库专属检查（安装时按项目填写）----
# Python 环境放在主副本的 .venv（已在 .gitignore，所有 worktree 共用；没有就按 README 建）
MAIN=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
PY="${MAIN}/.venv/bin/python"
if [[ ! -x $PY ]]; then python3 -m venv "${MAIN}/.venv" && "$PY" -m pip install -q -r requirements-dev.txt; fi
# Node 依赖在本 worktree 按锁文件装（软链的 node_modules 不被 .gitignore 的 node_modules/ 挡住，会被误提交）
[[ -d node_modules/fake-indexeddb ]] || npm ci --silent >/dev/null

run "服务端测试（pytest）" "$PY" -m pytest -q -p no:cacheprovider tests
run "浏览器行为测试（npm test：IndexedDB、上传队列）" npm test --silent
