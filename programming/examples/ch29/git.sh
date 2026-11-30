# 第 29 章：Git 依赖。
# 清单中写的是 file:///srv/git/greet.git；仓库实际建在临时目录中，
# 通过 Git 的 url.<base>.insteadOf 配置（环境变量 GIT_CONFIG_*）把这个地址映射过去。
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .
export SCOOP_PACKAGE_CACHE_DIR="$WORK/cache"

# 固定作者和时间，让每次生成的 commit 完全相同
export GIT_AUTHOR_NAME=book GIT_AUTHOR_EMAIL=book@example.org GIT_AUTHOR_DATE=2026-12-01T00:00:00Z
export GIT_COMMITTER_NAME=book GIT_COMMITTER_EMAIL=book@example.org GIT_COMMITTER_DATE=2026-12-01T00:00:00Z
g() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C greet.git "$@"; }
release() {  # release 版本号 [标签]
    mkdir -p greet.git/cones/greet/src
    sed "s/@VERSION@/$1/" greet/Cone.toml >greet.git/cones/greet/Cone.toml
    sed "s/@VERSION@/$1/" greet/src/greet.scoop >greet.git/cones/greet/src/greet.scoop
    quiet g add -A
    quiet g commit -q -m "greet $1"
    [[ $# -gt 1 ]] && quiet g tag "$2"
    return 0
}
mkdir greet.git && quiet g init -q -b main
release 1.0.0 v1.0.0
release 1.1.0 v1.1.0

REPO="file:///srv/git/greet.git"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$WORK/greet.git.insteadOf" GIT_CONFIG_VALUE_0="$REPO"
set_spec() { sed -i.bak "s|^\"org.acme:greet\" = .*|\"org.acme:greet\" = { git = \"$REPO\", $1 }|" app/Cone.toml && rm app/Cone.toml.bak; }

section tag
show cat app/Cone.toml
show scoop run app --release
show scoop pm deps app
end_section tag

section branch
set_spec 'branch = "main", subdir = "cones/greet"'
show scoop run app --release
release 1.2.0
show scoop run app --release
show scoop pm update app --package org.acme:greet
show scoop run app --release
end_section branch

section rev
set_spec 'rev = "'"$(g rev-parse --short=10 v1.0.0)"'", subdir = "cones/greet"'
show_as "grep greet app/Cone.toml" grep greet app/Cone.toml
show scoop run app --release
show_as "grep -A4 'kind = \"git\"' app/Cone.lock" grep -A4 'kind = "git"' app/Cone.lock
end_section rev

section version
set_spec 'tag = "v1.1.0", subdir = "cones/greet", version = "2.0.0"'
show scoop run app --release
end_section version
