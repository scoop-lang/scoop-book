# 第 30 章：诊断的文本与 JSON 两种格式
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .

section human
show cat area.scoop
show scoop check area.scoop
end_section human

section json
show_as "scoop check area.scoop --message-format json 2> diagnostics.jsonl" \
    sh -c '"$SCOOP" check area.scoop --message-format json 2>diagnostics.jsonl'
show jq . diagnostics.jsonl
end_section json

section jq
show_as "jq -r '.. | objects | select(has(\"code\")) | \"\\(.kind) \\(.code) \\(.display.line):\\(.display.column)\"' diagnostics.jsonl" \
    jq -r '.. | objects | select(has("code")) | "\(.kind) \(.code) \(.display.line):\(.display.column)"' diagnostics.jsonl
end_section jq

sed -i.bak 's/area(size, 4)/area(size.toInt(), 4)/' area.scoop && rm area.scoop.bak
section warning
show scoop check area.scoop
end_section warning
