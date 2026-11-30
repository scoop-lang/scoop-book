# 第 29 章：workspace 的成员、继承与成员选择
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .

section files
show_as "find . -type f" files .
show cat Cone.toml
show cat libs/money/Cone.toml apps/report/Cone.toml
end_section files

section members
show scoop pm members
end_section members

section select
show scoop run --release
show scoop run -p book.shop:report --release
show scoop run --workspace --release
cd apps/report
show scoop run --release
cd ../..
end_section select

section build
show scoop build --workspace --release
show scoop test -p book.shop:money --release
show ls
show_as "grep -E '^(root|purpose) =' Cone.lock" grep -E '^(root|purpose) =' Cone.lock
end_section build

# workspace 目录里新建的 Cone 不会自动成为成员
section not-member
show scoop new --group book.shop --no-tests tools/seed
show scoop pm members
end_section not-member

# 要求继承一个 [workspace.dependencies] 中没有的依赖
section missing-key
printf '"scoop:scoop.json" = { workspace = true }\n' >> apps/report/Cone.toml
show scoop run -p book.shop:report --release
end_section missing-key
