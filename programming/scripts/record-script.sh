#!/usr/bin/env bash
# 运行演示脚本 examples/chNN/NAME.sh，把输出写入 NAME.expected。
# 用法：scripts/record-script.sh examples/chNN/NAME.sh ...
# 录下的输出要人工检查一遍再提交：它就是书中展示的命令行记录。
set -uo pipefail

SCOOP="${SCOOP:-$HOME/.scoop/bin/scoop}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

for script in "$@"; do
    base="${script%.sh}"
    work="$(mktemp -d)"
    if (cd "$work" && SCOOP="$SCOOP" EXAMPLE_DIR="$ROOT/$base" TRANSCRIPT="$ROOT/scripts/transcript.sh" \
        bash "$ROOT/$script") >"$base.expected"; then
        echo "已录制 $base.expected"
    else
        echo "✗ $script 退出码非 0，$base.expected 可能不完整" >&2
    fi
    rm -rf "$work"
done
