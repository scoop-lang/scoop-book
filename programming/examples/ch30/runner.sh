# 第 30 章：运行测试、阅读报告、选择用例与进程隔离
. "$TRANSCRIPT"
cp -R "$(dirname "$EXAMPLE_DIR")/cart"/. .

section pass
show scoop test --release
end_section pass

section list
show scoop test --release --list
end_section list

cp "$EXAMPLE_DIR/tests/failing.scoop" tests/
section fail
show scoop test --release
end_section fail

section filter
show scoop test --release --filter fresh
show scoop test --release --filter Fresh
show scoop test --release --ignored
end_section filter

section nocapture
show scoop test --release --filter quantity --nocapture
end_section nocapture
rm tests/failing.scoop

cp "$EXAMPLE_DIR/tests/process.scoop" tests/
section exit
show scoop test --release --filter exit
end_section exit

# 只给调用 exit 的用例加上 useProcess = true
python3 - <<'PY'
from pathlib import Path
path = Path("tests/process.scoop")
path.write_text(path.read_text().replace("    @Test\n    fun `calls exit`", "    @Test(useProcess = true)\n    fun `calls exit`"))
PY
section use-process
show_as "grep -A3 useProcess tests/process.scoop" grep -A3 useProcess tests/process.scoop
show scoop test --release --filter exit
end_section use-process
rm tests/process.scoop

cp "$EXAMPLE_DIR/tests/kotlin_style.scoop" tests/
section top-level
show scoop test --release
end_section top-level
