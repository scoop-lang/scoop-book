# 第 29 章：在本机搭一个静态 registry，观察版本选择、Cone.lock、更新、撤回与冲突。
# 需要 python3 和 zstd。registry 用 python3 -m http.server 提供，端口随机选择，输出中统一写成 8765。
. "$TRANSCRIPT"

cp -R "$EXAMPLE_DIR"/. .
PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
find . -name Cone.toml -exec sed -i.bak "s/127.0.0.1:8765/127.0.0.1:${PORT}/" {} \;
NORMALIZE_EXTRA="s/127\.0\.0\.1:${PORT}/127.0.0.1:8765/g"

# 独立的包缓存，不影响 ~/.scoop/packages；本机回环地址不走代理
export SCOOP_PACKAGE_CACHE_DIR="$WORK/cache"
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1

python3 -m http.server "$PORT" --bind 127.0.0.1 --directory site >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT

publish() { quiet python3 publish.py site "$@"; }
for v in 1.0.0 1.1.0 1.1.1 1.2.0 2.0.0; do publish greet --version "$v"; done
publish alpha
publish beta
for _ in $(seq 50); do
    curl -s --noproxy '*' -o /dev/null "http://127.0.0.1:${PORT}/config.json" && break
    sleep 0.1
done

section site
show_as "find site -type f" files site
end_section site

section first-run
show cat app/Cone.toml
show scoop run app --release
end_section first-run

section lock
show cat app/Cone.lock
end_section lock

section deps
show scoop pm deps app
show scoop pm deps app --why org.acme:greet
end_section deps

# 不同的版本要求选中哪个版本：每次都删掉 Cone.lock，从头解析
section requirements
cp app/Cone.toml app/Cone.toml.orig
for requirement in '"1.0.0"' '"~1.1.0"' '"=1.1.0"' '">=1.0.0, <1.2.0"' '"2.0.0"'; do
    sed -i.bak "s/^\"org.acme:greet\" = .*/\"org.acme:greet\" = ${requirement}/" app/Cone.toml
    rm -f app/Cone.lock
    printf '%-20s %s\n' "$requirement" "$("$SCOOP" run app --release 2>/dev/null)"
done
cp app/Cone.toml.orig app/Cone.toml
rm -f app/Cone.lock
quiet scoop pm resolve app
end_section requirements

section bad-requirement
sed -i.bak 's/^"org.acme:greet" = .*/"org.acme:greet" = "1.2"/' app/Cone.toml
show scoop run app --release
cp app/Cone.toml.orig app/Cone.toml
end_section bad-requirement

# 发布新版本后，已有的 Cone.lock 不会自动跟进
publish greet --version 1.3.0
section sticky
show scoop run app --release
end_section sticky

section update
show scoop pm update app --package org.acme:greet
show scoop run app --release
end_section update

# 撤回 1.3.0
publish greet --version 1.3.0 --yank
section yank
show scoop run app --release
show scoop pm update app --package org.acme:greet
end_section yank

section precise
show scoop pm update app --package org.acme:greet --precise 1.1.0
show scoop run app --release
show scoop pm update app --package org.acme:greet --precise 2.0.0
end_section precise

# Cone.toml 改了版本要求，而 Cone.lock 没有更新
section locked
sed -i.bak 's/^"org.acme:greet" = .*/"org.acme:greet" = "=1.0.0"/' app/Cone.toml
show scoop build app --release --locked
cp app/Cone.toml.orig app/Cone.toml
end_section locked

# 换一个空的包缓存，模拟一台新机器
section frozen
export SCOOP_PACKAGE_CACHE_DIR="$WORK/cache-new"
show scoop run app --release --frozen
show scoop pm fetch app
show scoop run app --release --frozen
export SCOOP_PACKAGE_CACHE_DIR="$WORK/cache"
end_section frozen

section conflict
show cat conflict/Cone.toml
show scoop run conflict --release
end_section conflict

section overrides
show cat patched/Cone.toml
show scoop run patched --release
show scoop pm deps patched --why org.acme:greet
end_section overrides

# 用命令编辑依赖声明：保留注释和原有顺序，不改动 Cone.lock
section edit
cp -R app edit && rm -rf edit/Cone.lock edit/Cone.toml.* edit/target
sed -i.bak 's/^"org.acme:greet" = "1.0.0"$/# 问候语\
"org.acme:greet" = "1.0.0" # 兼容 1.x/' edit/Cone.toml && rm edit/Cone.toml.bak
cd edit
show scoop pm add org.acme:alpha --version 1.0.0
show scoop pm add scoop:scoop.test --version 0.1.0 --purpose test
show_as 'scoop pm add org.acme:greet --version "~1.1.0"' scoop pm add org.acme:greet --version "~1.1.0"
show cat Cone.toml
show scoop pm remove org.acme:alpha
show scoop pm remove org.acme:alpha
show ls
cd ..
end_section edit
