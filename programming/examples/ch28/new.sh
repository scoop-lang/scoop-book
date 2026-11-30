# 第 28 章：scoop new 生成的可执行与库 Cone
. "$TRANSCRIPT"

section new-app
show scoop new --group dev.example hello
show_as "find hello -type f" files hello
end_section new-app

section app-files
show cat hello/Cone.toml
show cat hello/src/main.scoop
show cat hello/tests/basic.scoop
end_section app-files

section app-run
cd hello
show scoop run --release
show scoop test --release
show ls
cd ..
end_section app-run

section new-lib
show scoop new --group dev.example --kind library --no-tests textkit
show_as "find textkit -type f" files textkit
show cat textkit/Cone.toml textkit/src/lib.scoop
show scoop run textkit --release
end_section new-lib

# Cone.toml 中写错的字段和名字
cp hello/Cone.toml hello/Cone.toml.orig
section manifest-errors
sed -i.bak 's/^kind = "executable"/kind = "executable"\
author = "Ada"/' hello/Cone.toml
show scoop check hello
cp hello/Cone.toml.orig hello/Cone.toml
sed -i.bak 's/^name = "hello"/name = "Hello"/' hello/Cone.toml
show scoop check hello
cp hello/Cone.toml.orig hello/Cone.toml
end_section manifest-errors

# 源文件必须声明 package
section missing-package
printf 'fun helper(): Int = 1\n' >hello/src/helper.scoop
show cat hello/src/helper.scoop
show scoop check hello
rm hello/src/helper.scoop
end_section missing-package
