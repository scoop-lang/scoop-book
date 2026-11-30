#!/usr/bin/env bash
# End-to-end smoke test for the shopping window, driven through the macOS
# accessibility tree. Usage: smoke.sh path/to/shopping
# The terminal running it needs Accessibility permission (System Settings ›
# Privacy & Security › Accessibility).
set -euo pipefail

"$1" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT

# Ask System Events about the window's first group, where the view's content lives.
ax() {
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to $1 of group 1 of window 1"
}

# Wait up to 10 seconds for the window and its accessibility tree.
for _ in $(seq 1 50); do
    ax 'get value of static text 1' >/dev/null 2>&1 && break
    sleep 0.2
done

expect() {  # expect <wanted> <what the first text reads>
    local actual
    actual="$(ax 'get value of static text 1')"
    if [[ "$actual" != "$1" ]]; then
        echo "FAIL: expected \"$1\", got \"$actual\""
        exit 1
    fi
    echo "ok: $1"
}

expect "Nothing to buy"
ax 'click button "Add milk"' >/dev/null
sleep 0.3
expect "1 item"
ax 'click button "Add milk"' >/dev/null    # duplicates are rejected
ax 'click button "Add bread"' >/dev/null
sleep 0.3
expect "2 items"
ax 'click button "Clear"' >/dev/null
sleep 0.3
expect "Nothing to buy"
echo "smoke test passed"
