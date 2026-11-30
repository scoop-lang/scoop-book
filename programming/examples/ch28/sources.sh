# 第 28 章：用 [[sources]] 按目标平台选择源码
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .

section run
show scoop run --release
end_section run

# 删除全部 [[sources]]，回到默认模式：递归收集 src/ 下的所有 .scoop 文件
cp Cone.toml Cone.toml.orig
sed -i.bak '/^\[\[sources\]\]/,$d' Cone.toml
section default-mode
show cat Cone.toml
show scoop check
end_section default-mode
cp Cone.toml.orig Cone.toml

# 再加一项覆盖整个 src/ 的选择
printf '\n[[sources]]\npath = "src"\n' >> Cone.toml
section overlap
show scoop check
end_section overlap
