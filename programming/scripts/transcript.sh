# 演示脚本（examples/chNN/NAME.sh）的公共函数，由 check-examples.sh 通过 $TRANSCRIPT 提供：
#
#   . "$TRANSCRIPT"
#   section first-run          # 输出 “# ANCHOR: first-run”，书稿用 {{#include NAME.expected:first-run}} 引用
#   show scoop run app --release
#   end_section first-run
#
# show 先打印 “$ 命令”，再执行命令并规范化输出：
#   - 去掉 Compiling/Checking/Finished/Documenting 等带耗时的进度行；
#   - 临时工作目录写成相对路径，工具链目录写成 ~/.scoop/…；
#   - 测试报告中的耗时 “(12000 ns)” 去掉，归档摘要写成 “…”。
# 命令的退出码不为 0 时追加一行 “[退出码 N]”，并不中断脚本。
# show_as "显示的命令" 实际命令... 用于需要管道或排序的场合，例如 show_as "find app -type f" files app。
# 只想执行、不想展示的命令用 quiet。脚本可设置 NORMALIZE_EXTRA（一段 sed 脚本），它先于上述替换执行。

set -uo pipefail

WORK="$(pwd -P)"
WORK_ALIAS="${WORK#/private}"   # macOS 的 /var、/tmp 是 /private/var、/private/tmp 的符号链接

scoop() { "$SCOOP" "$@"; }
ls() { LC_ALL=C command ls "$@"; }   # 排序不受 locale 影响

normalize() {
    sed -E \
        ${NORMALIZE_EXTRA:+-e "$NORMALIZE_EXTRA"} \
        -e '/^ *(Compiling|Checking|Finished|Failed|Documenting) /d' \
        -e "s|${WORK}/||g" \
        -e "s|${WORK_ALIAS}/||g" \
        -e "s|${WORK}|.|g" \
        -e "s|${WORK_ALIAS}|.|g" \
        -e "s|${HOME}/\.scoop|~/.scoop|g" \
        -e 's/ \([0-9]+ ns\)//g' \
        -e 's/(sha256 = ")[0-9a-f]{64}"/\1…"/g'
}

section() { printf '# ANCHOR: %s\n' "$1"; }
end_section() { printf '# ANCHOR_END: %s\n' "$1"; }

show() {
    printf '$ %s\n' "$*"
    local status
    "$@" 2>&1 | normalize
    status=${PIPESTATUS[0]}
    [[ $status -ne 0 ]] && printf '[退出码 %s]\n' "$status"
    return 0
}

show_as() {
    local display="$1"; shift
    printf '$ %s\n' "$display"
    local status
    "$@" 2>&1 | normalize
    status=${PIPESTATUS[0]}
    [[ $status -ne 0 ]] && printf '[退出码 %s]\n' "$status"
    return 0
}

# 按名称排序列出目录中的文件，跳过构建输出
files() { find "$@" -type f -not -path '*/target/*' -not -name Cone.lock | LC_ALL=C sort; }

quiet() {
    local log
    log="$(mktemp)"
    if ! "$@" >"$log" 2>&1; then
        echo "命令失败：$*" >&2
        cat "$log" >&2
        rm -f "$log"
        exit 1
    fi
    rm -f "$log"
}
