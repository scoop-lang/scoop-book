# 第 30 章：scoop doc 生成 API 文档、文档警告与 --deny-doc-warnings
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .

section doc
show scoop doc
show ls target/doc/aarch64-apple-darwin
end_section doc

section deny
show scoop doc --deny-doc-warnings
end_section deny

# 逐条修正警告
sed -i.bak -e 's/面积见 \[Area\]/面积另见 `Area`/' -e 's/@param c 第二段/@param b 第二段/' -e '/@author/d' src/length.scoop
rm src/length.scoop.bak
mkdir docs && printf '# 使用指南\n' >docs/guide.md
section fixed
show scoop doc --deny-doc-warnings
end_section fixed
