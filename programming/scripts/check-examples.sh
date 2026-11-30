#!/usr/bin/env bash
# 用本机 Scoop 工具链校验 examples/ 下的全部示例。
#
# 约定：
#   examples/chNN/NAME.scoop           单文件示例
#   examples/chNN/NAME.expected        （可选）NAME.scoop 的预期 stdout
#   examples/chNN/NAME.args            （可选）运行时传给程序的参数，空白分隔
#   examples/chNN/NAME/Cone.toml       Cone 示例；可执行 Cone 的预期 stdout 放在 NAME/expected.txt
#   名字以 _fail 结尾的示例预期编译失败，用于演示错误写法；
#   NAME_fail.error（可选）每行是报错中必须出现的一段文字
#   NAME.warning（可选）每行是 NAME.scoop 编译警告中必须出现的一段文字
#   NAME.status（可选）NAME.scoop 运行时的预期退出码，默认 0
#   NAME.stderr（可选）每行是 NAME.scoop 运行时 stderr 中必须出现的一段文字
#   examples/chNN/NAME.sh              演示脚本：在新建的临时目录中用 bash 运行，退出码必须为 0；
#                                      NAME.expected（可选）是它的预期 stdout。与脚本同名的目录 NAME/
#                                      是脚本的素材，其中的 Cone 和 .scoop 文件不单独校验。
#                                      脚本可用的环境变量：SCOOP、EXAMPLE_DIR（素材目录的绝对路径）、
#                                      TRANSCRIPT（scripts/transcript.sh，提供 show、section 等函数）
#
# 用法：scripts/check-examples.sh [examples/chNN ...]
# 环境变量 SCOOP 可覆盖工具链路径，默认 ~/.scoop/bin/scoop。
set -uo pipefail

SCOOP="${SCOOP:-$HOME/.scoop/bin/scoop}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ ! -x "$SCOOP" ]]; then
    echo "找不到 Scoop 工具链：$SCOOP" >&2
    exit 2
fi
echo "工具链：$("$SCOOP" --version)"

targets=("$@")
[[ ${#targets[@]} -eq 0 ]] && targets=(examples)

passed=0
failed=()
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

step() {  # step 名称 命令...
    local name="$1"; shift
    if ! "$@" >"$log" 2>&1; then
        echo "  ✗ $name"
        sed 's/^/    /' "$log"
        return 1
    fi
}

compare() {  # compare 预期文件 预期退出码 stderr片段文件 命令...
    local expected="$1" want_status="$2" stderr_needles="$3"; shift 3
    local actual status
    actual="$(mktemp)"
    "$@" >"$actual" 2>"$log"
    status=$?
    if [[ "$status" != "$want_status" ]]; then
        echo "  ✗ 退出码为 $status，预期 $want_status"
        sed 's/^/    /' "$log"
        rm -f "$actual"; return 1
    fi
    if [[ -n "$stderr_needles" && -f "$stderr_needles" ]]; then
        while IFS= read -r needle; do
            [[ -z "$needle" ]] && continue
            if ! grep -qF -- "$needle" "$log"; then
                echo "  ✗ stderr 中没有找到：$needle"
                sed 's/^/    /' "$log"
                rm -f "$actual"; return 1
            fi
        done < "$stderr_needles"
    fi
    if [[ -f "$expected" ]] && ! diff -u "$expected" "$actual" >"$log"; then
        echo "  ✗ 输出与 $expected 不一致"
        sed 's/^/    /' "$log"
        rm -f "$actual"; return 1
    fi
    rm -f "$actual"
}

check_single() {
    local file="$1" base="${1%.scoop}"
    echo "• $file"
    if [[ "$base" == *_fail ]]; then
        if "$SCOOP" check "$file" --release >"$log" 2>&1; then
            echo "  ✗ 预期编译失败，实际通过"; return 1
        fi
        if [[ -f "$base.error" ]]; then
            while IFS= read -r needle; do
                [[ -z "$needle" ]] && continue
                if ! grep -qF -- "$needle" "$log"; then
                    echo "  ✗ 报错中没有找到：$needle"
                    sed 's/^/    /' "$log"
                    return 1
                fi
            done < "$base.error"
        fi
        return 0
    fi
    step "格式" "$SCOOP" fmt "$file" --check || return 1
    step "检查" "$SCOOP" check "$file" --release || return 1
    if [[ -f "$base.warning" ]]; then
        while IFS= read -r needle; do
            [[ -z "$needle" ]] && continue
            if ! grep -qF -- "$needle" "$log"; then
                echo "  ✗ 警告中没有找到：$needle"
                sed 's/^/    /' "$log"
                return 1
            fi
        done < "$base.warning"
    fi
    local args=()
    [[ -f "$base.args" ]] && read -r -a args < "$base.args"
    local status=0
    [[ -f "$base.status" ]] && read -r status < "$base.status"
    compare "$base.expected" "$status" "$base.stderr" "$SCOOP" run "$file" --release -- ${args[@]+"${args[@]}"}
}

check_script() {
    local script="$1" base="${1%.sh}"
    echo "• $script"
    local work status actual
    work="$(mktemp -d)"
    actual="$(mktemp)"
    (
        cd "$work" &&
        SCOOP="$SCOOP" EXAMPLE_DIR="$ROOT/$base" TRANSCRIPT="$ROOT/scripts/transcript.sh" \
            bash "$ROOT/$script"
    ) >"$actual" 2>"$log"
    status=$?
    if [[ "$status" != 0 ]]; then
        echo "  ✗ 脚本退出码为 $status"
        sed 's/^/    /' "$log"
        rm -rf "$work" "$actual"; return 1
    fi
    if [[ -f "$base.expected" ]] && ! diff -u "$base.expected" "$actual" >"$log"; then
        echo "  ✗ 输出与 $base.expected 不一致"
        sed 's/^/    /' "$log"
        rm -rf "$work" "$actual"; return 1
    fi
    rm -rf "$work" "$actual"
}

check_cone() {
    local dir="$1"
    echo "• $dir"
    step "格式" "$SCOOP" fmt "$dir" --check || return 1
    step "检查" "$SCOOP" check "$dir" --release || return 1
    if [[ -d "$dir/tests" ]]; then
        step "测试" "$SCOOP" test "$dir" --release || return 1
    fi
    if grep -Eq '^kind *= *"executable"' "$dir/Cone.toml" || ! grep -Eq '^kind *=' "$dir/Cone.toml"; then
        compare "$dir/expected.txt" 0 "" "$SCOOP" run "$dir" --release || return 1
    fi
}

# 演示脚本的素材目录 NAME/（与 NAME.sh 同名）
in_fixture() {
    local parent="$(dirname "$1")"
    while [[ "$parent" != "." && "$parent" != "/" ]]; do
        [[ -f "$parent.sh" ]] && return 0
        parent="$(dirname "$parent")"
    done
    return 1
}

while IFS= read -r item; do
    in_fixture "$item" && continue
    if [[ "$item" == *.sh ]]; then
        check_script "$item" && passed=$((passed + 1)) || failed+=("$item")
    elif [[ "$item" == */Cone.toml ]]; then
        dir="$(dirname "$item")"
        check_cone "$dir" && passed=$((passed + 1)) || failed+=("$dir")
    else
        # 跳过 Cone 内部的源码
        parent="$(dirname "$item")"
        while [[ "$parent" != "." && "$parent" != "/" ]]; do
            [[ -f "$parent/Cone.toml" ]] && continue 2
            parent="$(dirname "$parent")"
        done
        check_single "$item" && passed=$((passed + 1)) || failed+=("$item")
    fi
done < <(find "${targets[@]}" \( -name Cone.toml -o -name '*.scoop' -o -name '*.sh' \) -not -path '*/target/*' | sort)

echo
echo "通过 $passed 个，失败 ${#failed[@]} 个"
if [[ ${#failed[@]} -gt 0 ]]; then
    for f in "${failed[@]}"; do echo "  - $f"; done
fi
[[ ${#failed[@]} -eq 0 ]]
