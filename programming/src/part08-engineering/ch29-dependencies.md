# 第 29 章　依赖管理

上一章的 Cone 只依赖了两种东西：工具链自带的库，以及用 `path` 指定的本地目录。实际项目还会用到别人发布的库，这时就要考虑：依赖哪个版本？从哪里下载？换一台机器、过半年再构建，用的还是不是同一个版本？

Scoop 的包管理器 `scoop-pm` 负责回答这些问题。它读取 `Cone.toml` 中的依赖声明，为整个依赖图选出版本，下载源码，把结果写进 `Cone.lock`；编译器只使用锁定后的精确结果。平时你不需要直接调用它：`scoop build`、`scoop run` 会在需要时自动完成解析和下载。

本章介绍：

- 依赖的写法：key、版本要求和来源；
- 版本要求的几种形式，以及版本是怎样选出来的；
- `Cone.lock` 记录了什么，`--locked`、`--offline`、`--frozen` 的含义；
- 更新依赖、撤回的版本；
- path、Git 和 registry 三种来源；
- 版本冲突，以及用 `[overrides]` 替换依赖的来源；
- `scoop pm` 的常用命令；
- 用 workspace 管理多个 Cone；
- 目前还没有提供的发布流程。

Scoop 目前没有官方的公共 registry。为了演示，本章在本机用 Python 的 HTTP 服务搭了一个 registry，用本地目录建了一个 Git 仓库。书中的命令记录都由 `examples/ch29/` 下的脚本生成，你可以自己运行一遍。

## 29.1　声明依赖

依赖写在 `Cone.toml` 的 `[dependencies]` 表中，每一项的 key 是依赖的 `group:name`，值是版本要求，或者一个指定了来源的表：

```toml
[registry]
default = "https://packages.example.org/scoop/"

[dependencies]
"scoop:scoop.std" = "0.1.0"
"org.acme:greet" = "1.2.0"
"org.acme:http" = { version = "~2.1.0", registry = "https://mirror.example.com/scoop/" }
"book.shop:money" = { path = "../money" }
"org.acme:json" = { github = "acme/json", tag = "v3.0.1", version = "3.0.0" }
"org.acme:codec" = { git = "https://git.example.com/acme/libs.git", rev = "4f1c2a9", subdir = "codec" }
"org.vendor:fast" = { version = "=1.0.0", artifact = "../artifacts/fast.slib" }
"scoop:scoop.json" = { version = "0.1.0", when = { os = "linux" } }
```

一项依赖恰好有一种来源：

| 写法 | 来源 |
| --- | --- |
| 只写版本，key 属于 `scoop` 组 | 工具链自带的系统库 |
| 只写版本，其他 key | 默认的 registry（`[registry]` 中的 `default`） |
| `registry = "URL"` | 指定的 registry |
| `path = "目录"` | 本地的 Cone 目录 |
| `git = "URL"` 或 `github = "owner/repo"` | Git 仓库 |
| `artifact = "文件"` | 已经编译好的 `.slib`，版本必须用 `=` 精确指定 |

几条基本规则：

- key 必须写完整的 `group:name`，不支持别名。同一个 key 在一张表中只能出现一次。
- 每个 Cone 都隐式依赖 core，不用声明。标准库 `scoop.std` 要显式声明（第 23 章）。
- 依赖只让一个 Cone 的公开声明变得可用，用的时候仍然要 import（第 28 章）。
- 只能使用**直接依赖**的名字：依赖的依赖会参与编译和链接，但它的包不能 import。
- 只在测试中使用的依赖写在 `[test-dependencies]` 中，写法相同（第 30 章）。
- `when` 让依赖只在某些目标平台上生效，条件的写法和 `[[sources]]` 相同（第 28 章）。上例中，`scoop.json` 只在 Linux 上是依赖；在其他平台上，它不参与解析，代码中也不能 import 它。

## 29.2　一个本机的 registry

registry 是 Scoop 包的发布地点。它就是一组普通的静态文件，可以放在任何能用 HTTP(S) 访问的地方：

```text
{{#include ../../examples/ch29/registry.expected:site}}
```

- `config.json` 说明格式版本；
- `packages/<group>/<name>.json` 是一个包的索引，列出所有已发布的版本、每个版本的依赖、归档的位置和 SHA-256 摘要，以及是否已被撤回；
- `archives/` 下是每个版本的源码，格式是 zstd 压缩的 tar 包。

registry 发布的是**源码**，下载后由你本机的工具链编译。包管理器只需要普通的 GET 请求：先读取索引选出版本，再下载选中版本的归档。

演示用的 registry 中发布了 `org.acme:greet` 的 1.0.0、1.1.0、1.1.1、1.2.0 和 2.0.0 五个版本，每个版本的 `greeting` 都会说出自己的版本号。另有两个依赖 `greet` 的库 `alpha` 和 `beta`，29.6 节会用到。下面这个程序依赖 `greet`：

```text
{{#include ../../examples/ch29/registry.expected:first-run}}
```

第一次 `scoop run` 时，包管理器读取 `greet` 的索引，选中 1.2.0，下载并校验归档，生成 `Cone.lock`，然后才编译和运行。不需要先执行别的命令。

### 指定 registry

上面的清单用 `[registry]` 的 `default` 指定了默认的 registry，没有写来源的普通依赖都从这里获取。也可以在单个依赖上用 `registry = "URL"` 指定。

没有显式来源的普通依赖，依次查找：当前 Cone 的 `[registry]`；所属 workspace 根清单中的 `[registry]`（29.8 节）；用户配置文件中的 `[registry]`。用户配置文件的位置是：

| 平台 | 位置 |
| --- | --- |
| macOS | `~/Library/Application Support/scoop/config.toml` |
| Linux | `$XDG_CONFIG_HOME/scoop/config.toml`，默认是 `~/.config/scoop/config.toml` |
| Windows | `%APPDATA%\scoop\config.toml` |

写法和清单中的相同：

```toml
[registry]
default = "https://packages.example.org/scoop/"
```

三处都没有配置时，报错并提示你指定 registry，包管理器不会去猜测一个官方地址：

```text
error[E2116]: no default registry for org.acme:greet
  --> Cone.toml:10:20
   |
10 | "org.acme:greet" = "1.0.0"
   |                    ^^^^^^^
help[H2103]: declare registry.default or an explicit registry URL
```

registry 的地址是 HTTP(S) 的目录 URL，建议以 `/` 结尾；不接受 `file://` 地址，本地目录也要通过 HTTP 提供。地址本身就是来源的一部分：同一个包从两个不同的 registry 获取，被视为两个不同的来源，即使内容相同也不会合并。

## 29.3　版本要求

Scoop 的版本号遵循语义化版本（SemVer）：`主版本.次版本.修订号`。主版本变化表示有不兼容的改动，次版本表示向后兼容的新功能，修订号表示向后兼容的修复。`1.0.0` 之前的版本没有兼容性承诺，次版本的变化也可能不兼容。

依赖的版本要求有以下几种：

| 写法 | 允许的版本 | 说明 |
| --- | --- | --- |
| `"1.4.0"` 或 `"^1.4.0"` | `>=1.4.0, <2.0.0` | 默认写法，允许兼容的更新 |
| `"0.3.2"` 或 `"^0.3.2"` | `>=0.3.2, <0.4.0` | 主版本为 0 时，次版本视为不兼容 |
| `"0.0.3"` | `>=0.0.3, <0.0.4` | 只允许这一个修订号 |
| `"~1.4.2"` | `>=1.4.2, <1.5.0` | 只允许修订号的更新 |
| `"=1.4.2"` | 只有 `1.4.2` | 精确固定 |
| `">=1.4.0, <1.8.0"` | 两个条件的交集 | 可以使用 `>`、`>=`、`<`、`<=`、`=`，用逗号连接 |

**注意不带符号的 `"1.4.0"` 不是“只要 1.4.0”**，而是“1.4.0 或者更新的兼容版本”，和 Cargo 相同，和 Gradle、Maven 不同。要固定一个版本，写 `=`。

在演示 registry 上，不同的要求选中的版本（每次都删除 `Cone.lock` 重新解析）：

```text
{{#include ../../examples/ch29/registry.expected:requirements}}
```

版本号必须写完整的三段。`latest`、通配符（`1.*`）、`v1.0.0` 和只写两段的 `1.2` 都不支持：

```text
{{#include ../../examples/ch29/registry.expected:bad-requirement}}
```

预发布版本（如 `1.4.0-rc.1`）默认不会被选中。只有当版本要求中写了同一个 `主.次.修订` 的预发布版本时才会考虑，比如 `^1.4.0-rc.1` 可以选中 `1.4.0-rc.2` 和 `1.4.0`。

### 版本是怎样选出来的

包管理器为整个依赖图选择版本：

- **同一个程序的依赖图中，每个 `group:name` 只能有一个版本。** 一个程序中不会同时链接 `greet` 1.2.0 和 2.0.0。
- 在满足所有要求的前提下，**优先选较新的版本**。注意是“全图”满足：如果 `alpha` 的最新版本要求的 `greet` 和其他依赖冲突，而 `alpha` 的旧一点的版本可以与其他依赖共存，包管理器会退回去选那个旧版本，而不是直接报错。
- 已有 `Cone.lock` 时，**优先保留锁定的版本**（下一节）。
- 找不到满足所有要求的组合时，报错并说明冲突（29.6 节）。没有“离根最近的优先”或“强制使用最高版本”这类规则。

> **从 Kotlin 过来**
>
> Gradle 遇到两个依赖要求同一个库的不同版本时，默认选择较高的那个，即使它和另一方并不兼容（比如一方要 1.x、另一方要 2.x）；Maven 则选择依赖树中离根最近的声明。Scoop 只接受同时满足所有要求的版本，满足不了就报错，让你明确地处理冲突。

## 29.4　`Cone.lock`

第一次构建生成的 `Cone.lock`：

```text
{{#include ../../examples/ch29/registry.expected:lock}}
```

（归档的 SHA-256 摘要在这里省略了，实际文件中是完整的 64 位十六进制数。）

`Cone.lock` 记录的是一个或多个**解析结果**，每个解析结果对应一个根 Cone 的一种用途（`production` 是普通构建，`test` 是测试）在一个目标平台上的完整依赖图：图中每个 Cone 的精确版本、来源，以及它们之间的依赖关系。registry 来源还记下了归档的位置和摘要，Git 来源记下了完整的 commit。

**应该把 `Cone.lock` 提交到版本库**，应用和库都是如此：

- 有了它，团队成员和 CI 构建时都使用同样的版本；
- 半年后重新构建，用的仍然是当时的版本，不会因为某个依赖发布了新版本而突然出问题；
- 库的 `Cone.lock` 只在开发这个库时使用。别的项目依赖这个库时，用的是自己的 `Cone.lock`，不会读取库的。

不要手工编辑 `Cone.lock`。合并分支时如果它出现冲突，不要手工拼接两边的内容：先保留其中一方的版本，再运行 `scoop pm resolve`，让包管理器按当前的 `Cone.toml` 重新补全。

`Cone.lock` 不记录绝对路径、下载缓存的位置或编译结果。用 `path` 引用的本地目录也不会被它“冻结”：修改本地依赖的源码后，下次构建会直接使用新的内容。

### 锁定的版本不会自动更新

在 registry 中发布 `greet` 1.3.0 之后，再次运行：

```text
{{#include ../../examples/ch29/registry.expected:sticky}}
```

仍然是 1.2.0，因为 `Cone.lock` 中的选择依然满足 `Cone.toml` 的要求。这次构建也没有访问 registry：锁定的结果有效时，普通构建不检查是否有新版本。只有在 `Cone.toml` 的要求改变、`Cone.lock` 中缺少需要的记录时，才会重新解析。

### 查看依赖图

`scoop pm deps` 打印 `Cone.lock` 中的依赖图，`--why` 说明某个依赖为什么是现在这个版本：

```text
{{#include ../../examples/ch29/registry.expected:deps}}
```

`--why` 列出了这个依赖的每一条“入边”：谁依赖了它，要求的版本范围，以及这条要求在 `Cone.toml` 中的位置（字节偏移）。依赖层次较深时，它会给出从根到这条要求的完整路径。测试依赖的图要加 `--purpose test`。这两个命令只读取 `Cone.lock`，不下载任何东西；缺少锁定记录时会提示先运行 `scoop pm resolve`。

## 29.5　更新依赖

`scoop pm update` 主动寻找更新的版本。`--package` 指定要更新的依赖：

```text
{{#include ../../examples/ch29/registry.expected:update}}
```

输出列出了每个改变的依赖，以及约束它的要求。不加 `--package` 时，更新所有依赖。更新时其他依赖尽量保持原来的版本，必要的连带变化会显示出来。

### 撤回的版本

已经发布的版本不能修改，发现严重问题时，发布者可以把它标记为**撤回**（yanked）。在 registry 中撤回 1.3.0 之后：

```text
{{#include ../../examples/ch29/registry.expected:yank}}
```

- 已经锁定了 1.3.0 的项目仍然可以继续构建，撤回不会让已有的构建突然失败；
- 新的解析和更新不会再选择撤回的版本，所以 `update` 退回到 1.2.0。

### 指定精确的版本

`--precise` 把一个依赖改成指定的版本（registry 依赖）或 commit（Git 依赖）。它只修改 `Cone.lock`，不修改 `Cone.toml`，指定的版本仍然必须满足清单中的要求：

```text
{{#include ../../examples/ch29/registry.expected:precise}}
```

2.0.0 不满足 `"1.0.0"`（即 `>=1.0.0, <2.0.0`），所以失败，`Cone.lock` 保持不变。报错中的每个候选版本后面都写明了它被排除的原因：`excluded by lock, update, or yank policy` 是因为这次 `--precise` 只允许 2.0.0，`does not satisfy` 是不满足版本要求。要升级到 2.0.0，应该修改 `Cone.toml` 中的要求。`--precise` 也不能选择撤回的版本。

## 29.6　`--locked`、`--offline` 与 `--frozen`

构建命令和 `scoop pm` 的解析命令都接受三个控制依赖解析的选项：

| 选项 | 行为 |
| --- | --- |
| 不加 | 优先使用 `Cone.lock`；清单的要求改变或缺少记录时重新解析，并更新 `Cone.lock` |
| `--locked` | 必须使用 `Cone.lock` 中已有的记录，不改变任何版本和来源；本机缺少锁定的源码时可以下载 |
| `--offline` | 不访问网络，只用本机已有的索引、Git 对象和源码 |
| `--frozen` | 同时 `--locked` 和 `--offline` |

`--locked` 用来保证“构建用的就是提交的 `Cone.lock`”。修改了 `Cone.toml` 却忘了更新 `Cone.lock` 时，它会报错：

```text
{{#include ../../examples/ch29/registry.expected:locked}}
```

`--frozen` 还不允许下载。下面换了一个空的包缓存，模拟一台刚克隆代码的新机器：

```text
{{#include ../../examples/ch29/registry.expected:frozen}}
```

`scoop pm fetch` 按 `Cone.lock` 下载需要的源码，不改变任何选择，之后就可以离线构建了。

在 CI 中，构建和测试命令通常加上 `--locked`。需要完全离线构建时（比如在隔离的网络中），先用 `scoop pm fetch` 准备好源码，再用 `--frozen`。测试用的依赖图是单独锁定的，要用 `scoop pm fetch --purpose test` 单独准备。

`Cone.lock` 中的记录还和**目标平台**有关。为另一个平台构建（第 30 章的交叉编译），或者 CI 机器与开发机的平台不同时，`Cone.lock` 中可能没有那个平台的记录，`--locked` 会报 “no locked resolution for … / x86_64-apple-darwin” 这样的错误。这时先在能构建该平台的机器上运行 `scoop pm resolve --target <平台>`（测试再加 `--purpose test`），把新增了记录的 `Cone.lock` 提交上去。为一个平台解析需要本机装有这个平台的系统库，所以有的记录只能在对应的机器上生成：比如 macOS 上无法安装 Linux 目标，也就无法为 Linux 生成记录。

下载的源码放在 `~/.scoop/packages/` 中，所有项目共用：同一个 registry 的同一个版本、同一个 Git commit，只下载和解压一次。可以用环境变量 `SCOOP_PACKAGE_CACHE_DIR` 换一个位置。不要直接修改这里的源码，需要修改依赖时，用下面介绍的 `path` 或 `[overrides]`。

## 29.7　path 与 Git 来源

### path

```toml
"book.shop:money" = { path = "../money" }
```

`path` 指向一个本地的 Cone 目录，相对路径以声明它的 `Cone.toml` 所在的目录为基准。`version` 可以省略，省略时使用那个目录中 Cone 的版本，写了就必须满足。path 依赖适合同时开发的几个 Cone，第 15、28 章的例子都是这样组织的。多个 Cone 放在同一个仓库中时，通常用 workspace 来管理（29.8 节）。

### Git

Git 依赖从一个 Git 仓库获取源码：

```text
{{#include ../../examples/ch29/git.expected:tag}}
```

演示中，仓库地址写的是 `file:///srv/git/greet.git`，实际的仓库建在临时目录中，脚本用 Git 的 `url.<base>.insteadOf` 配置把这个地址映射了过去。

Git 依赖的字段：

| 字段 | 含义 |
| --- | --- |
| `git` | 仓库地址，系统的 `git` 支持的任何形式都可以，比如 `https://…`、`git@host:…`、`file://…` |
| `github` | `github = "owner/repo"` 是 `git = "https://github.com/owner/repo.git"` 的简写 |
| `tag`、`branch`、`rev` | 三选一：标签、分支或 commit。都不写时使用远端的默认分支 |
| `subdir` | Cone 在仓库中的子目录，默认是仓库根目录。一个仓库可以包含多个 Cone |
| `version` | 可选。只**检查**那个 commit 中 Cone 的版本是否满足要求 |

注意最后一点：`version` 只做检查，包管理器**不会**根据它去寻找合适的标签。要换版本，就改 `tag` 或 `rev`。版本不满足时：

```text
{{#include ../../examples/ch29/git.expected:version}}
```

`Cone.lock` 总是记录完整的 commit。依赖一个分支时，日常构建不会去拉取分支的最新提交，要用 `scoop pm update` 才会移动到分支的最新位置：

```text
{{#include ../../examples/ch29/git.expected:branch}}
```

`rev` 可以写缩写的 commit，`Cone.lock` 中记录的是完整的 commit，以及声明时使用的形式：

```text
{{#include ../../examples/ch29/git.expected:rev}}
```

包管理器调用系统的 `git` 命令，所以 SSH 密钥、credential helper 等现有的 Git 配置都会生效，私有仓库不需要额外设置。仓库的 submodule 会按 commit 中记录的版本一起获取；不支持 Git LFS。

> **深入一点：来源也是身份的一部分**
>
> 包管理器区分“同一个包的同一个版本，但来源不同”。比如同一个依赖图中，一处要求 `greet` 来自 registry，另一处要求它来自某个 Git 仓库，即使版本号相同，也是来源冲突，不会静默地选一个。Git 地址只合并写法完全相同的情况，HTTPS 和 SSH 两种地址、一个仓库和它的 fork，都被视为不同的来源。需要统一时，用 29.9 节的 `[overrides]`。

## 29.8　workspace

一个仓库中有多个相关的 Cone 时，可以用 **workspace** 把它们组织在一起。下面的 workspace 中有一个库和两个应用：

```text
{{#include ../../examples/ch29/workspace.expected:files}}
```

根目录的 `Cone.toml` 只有 `[workspace]` 而没有 `[cone]`，这叫 **virtual workspace**：它自己不是一个 Cone，只负责组织成员。可以用 `scoop pm new --workspace <目录>` 创建一个空的 virtual workspace。根清单中也可以同时有 `[cone]`，这时根目录自己也是一个成员。

- `members` 列出成员的目录，相对于根目录。必须逐个列出，不支持通配符。
- `default-members` 是在根目录执行命令时默认选择的成员；省略时，virtual workspace 选择全部成员。
- `[workspace.cone]` 中的 `group`、`version`、`license`、`repository` 可以被成员继承，成员写 `group = { workspace = true }`。`name` 和 `kind` 不能继承，每个成员自己写。
- `[workspace.dependencies]` 集中声明依赖的版本和来源，成员写 `"book.shop:money" = { workspace = true }` 来使用。它只是一份“依赖目录”，不会自动给成员添加依赖。成员之间的依赖也要这样显式声明。
- 继承来的相对路径以定义它的清单为基准：`path = "libs/money"` 是相对于根目录的。

`scoop pm members` 列出所有成员，`*` 标出默认选中的：

```text
{{#include ../../examples/ch29/workspace.expected:members}}
```

### 选择成员

命令作用于哪些成员，按以下规则决定：

```text
{{#include ../../examples/ch29/workspace.expected:select}}
```

- 在根目录执行时，使用 `default-members`；
- `-p group:name` 选择指定的成员，可以重复；`--workspace` 选择全部成员；
- 在某个成员的目录中执行时，只选择这个成员；
- `run` 必须最终只选中一个可执行的 Cone。

`build`、`test`、`check`、`doc`、`fmt` 都可以作用于多个成员：

```text
{{#include ../../examples/ch29/workspace.expected:build}}
```

整个 workspace 共用根目录下的一个 `Cone.lock` 和一个 `target/` 目录，输出按 `<group>/<name>` 分开存放。`Cone.lock` 中每个成员、每种用途分别有自己的解析结果：**每个可执行程序独立选择依赖的版本**。比如 `cli` 依赖 `greet` 的 1.x、`report` 依赖 `greet` 的 2.x，两者可以共存于同一个 workspace；但如果同一个程序同时需要两者，就是冲突。

### 成员必须登记

只是放在 workspace 目录下的 Cone 不会自动成为成员，`scoop new` 也不会替你修改 `members`：

```text
{{#include ../../examples/ch29/workspace.expected:not-member}}
```

要把 `tools/seed` 加入 workspace，就把它写进根清单的 `members`。没有登记的 Cone 是独立的，在它里面写 `{ workspace = true }` 会报错。继承一个 `[workspace.dependencies]` 中没有的依赖，同样报错：

```text
{{#include ../../examples/ch29/workspace.expected:missing-key}}
```

`[registry]` 和 `[overrides]` 也可以写在 workspace 的根清单中，对所有成员生效。

## 29.9　版本冲突与 `[overrides]`

`alpha` 1.0.0 要求 `greet` 的 1.x，`beta` 1.0.0 要求 `greet` 的 2.x。一个程序同时依赖这两个库：

```text
{{#include ../../examples/ch29/registry.expected:conflict}}
```

这条报错很长，可以这样读：前两段是求解器的推理过程，可以先跳过；接下来以 `dev.demo:conflict -> …` 开头的几段，每段是一条从根出发的依赖路径，后面是这条路径上的版本要求和每个候选版本的情况。这里关键的是最后两段：经由 `alpha` 要求 `greet` 的 `1.0.0`（即 1.x），经由 `beta` 要求 `2.0.0`（即 2.x），没有一个版本能同时满足两者。

解决冲突的办法：

- 升级或降级其中一个库，找到两者要求相容的版本组合；
- 请库的作者放宽版本要求；
- 如果确实需要，把其中一个功能换成别的库。

### 替换依赖的来源

有时你需要临时替换依赖图中某个包的来源，比如某个间接依赖有 bug，你在本地修复了它，在新版本发布之前先用自己的修复版本。这时在根 Cone（或 workspace 的根清单）中写 `[overrides]`：

```text
{{#include ../../examples/ch29/registry.expected:overrides}}
```

`patched` 只直接依赖 `alpha`，`greet` 是间接依赖。`[overrides]` 把整个依赖图中的 `greet` 都换成了本地的 `../greet-fix`（版本 1.2.1）。规则：

- override 只替换**来源**，原有的版本要求仍然有效。`alpha` 要求 `greet` 的 1.x，所以替换成的版本也必须是 1.x；把 `greet-fix` 的版本改成 2.1.0，解析就会失败。
- 来源可以是 path、Git、registry 或 artifact，写法和依赖相同。
- 只有根清单中的 `[overrides]` 生效。依赖自己的 `[overrides]` 和 `Cone.lock` 都会被忽略。

## 29.10　`scoop pm` 命令

除了构建时自动进行的解析，`scoop pm` 还提供了一组命令：

| 命令 | 作用 |
| --- | --- |
| `scoop pm resolve` | 解析依赖、下载源码，写入 `Cone.lock`；已有满足要求的记录时直接使用 |
| `scoop pm fetch` | 按 `Cone.lock` 下载源码，不改变任何选择 |
| `scoop pm update` | 尝试更新版本；`--package` 指定要更新的依赖，`--precise` 指定版本 |
| `scoop pm deps` | 打印锁定的依赖图；`--why` 解释某个依赖的选择 |
| `scoop pm add`、`scoop pm remove` | 添加、替换或删除一条依赖声明 |
| `scoop pm members` | 列出 workspace 的成员 |
| `scoop pm new --workspace` | 创建一个空的 virtual workspace |

这些命令默认处理生产用途的依赖，`--purpose test` 改为测试依赖；`--target` 指定目标平台，默认是本机。注意两个容易混淆的选项：在 `resolve`、`fetch`、`update` 中，`-p` 选择 workspace 的**成员**，而 `update` 的 `--package` 选择要更新的**依赖**。

`add` 和 `remove` 编辑 `Cone.toml`：

```text
{{#include ../../examples/ch29/registry.expected:edit}}
```

- `--version` 是版本要求；`--path`、`--git`、`--github`、`--registry`、`--artifact` 指定来源，Git 来源还可以加 `--tag`、`--branch`、`--rev`、`--subdir`。在 workspace 成员中，`--inherit` 写入 `{ workspace = true }`。
- `--purpose test` 写入 `[test-dependencies]`。
- `add` 一个已经存在的依赖时，整条替换。
- 它们保留文件中的注释和其他内容的顺序。
- 它们只编辑清单，不检查依赖能否获取，不修改 `Cone.lock`。下一次构建或 `scoop pm resolve` 时才会解析。

## 29.11　尚未提供的功能

Scoop 的包管理器目前只实现了**使用**依赖的部分。以下功能已有设计，但在本书使用的工具链中还不能使用：

- 没有官方的公共 registry，也没有 `scoop publish` 这样的上传命令和账号体系。
- 打包命令 `scoop pm package`（生成源码归档和发布用的清单）和维护 registry 目录的 `scoop pm registry add/yank/unyank` 还没有实现。

现在发布一个库，需要手工准备：把 workspace 继承的字段和 path 依赖都改写成独立的形式，打包成 tar.zst 归档，计算摘要，写入包索引，部署到静态网站。本章的演示脚本 `examples/ch29/registry/publish.py` 就是这样做的，完整的说明见 Scoop 网站上的[如何组织和发布 registry](https://scoop-lang.org/registry.html)。团队内部共享代码，用 Git 依赖通常更简单。

## 从 Kotlin 过来：对照表

| Gradle / Maven | Scoop |
| --- | --- |
| `implementation("g:a:1.4.0")` | `"g:a" = "1.4.0"`，表示 `>=1.4.0, <2.0.0` |
| 写 `1.4.0` 表示“优先 1.4.0” | 写 `=1.4.0` 才固定版本 |
| `testImplementation(...)` | `[test-dependencies]` |
| 冲突时选较高版本（Gradle）、离根最近（Maven） | 必须同时满足所有要求，否则报错 |
| 依赖锁定需要额外开启 | 总是生成 `Cone.lock`，建议提交 |
| `--refresh-dependencies` | `scoop pm update` |
| Maven Central | 没有官方公共 registry；静态 registry、Git 或本地目录 |
| `includeBuild`、`mavenLocal()` | `path` 依赖，或用 `[overrides]` 替换来源 |
| 多项目构建、`settings.gradle.kts` | workspace 的 `members` |
| version catalog（`libs.versions.toml`） | `[workspace.dependencies]` 加 `{ workspace = true }` |
| `api(...)` 传递依赖 | 间接依赖不能直接 import；需要时由库 `public import` 转发（第 28 章） |

## 常见误用

- **以为 `"1.4.0"` 表示只要 1.4.0**：它允许所有兼容的更新，固定版本要写 `=1.4.0`。
- **写不完整的版本**：`"1.4"`、`"1"`、`"latest"`、`"1.*"`、`"v1.4.0"` 都不合法。
- **没有配置 registry 就声明第三方依赖**：要在清单中写 `[registry]`，或在依赖上写 `registry = "URL"`，或配置用户级的默认值。
- **不提交 `Cone.lock`**，或者手工编辑它。
- **期望新版本发布后自动用上**：锁定的版本不会自动更新，要 `scoop pm update`。
- **用 `--precise` 升级到不满足要求的版本**：它只能在清单允许的范围内选择，跨主版本要修改 `Cone.toml`。
- **以为 Git 依赖的 `version` 会选择标签**：它只检查版本，选择版本要改 `tag` 或 `rev`。
- **依赖分支却期望每次构建拉取最新提交**：分支解析一次后就锁定在 commit 上，用 `scoop pm update` 移动。
- **修改 `~/.scoop/packages` 中下载的源码**：这些目录被所有项目共用；修改依赖用 `path` 或 `[overrides]`。
- **在 `resolve` 中用 `--package` 选择成员**：选择成员用 `-p`；`--package` 是 `update` 中“要更新的依赖”。
- **在 workspace 目录下 `scoop new` 之后，以为它自动成了成员**：要手工加进 `members`。
- **在 CI 中只为开发机的平台生成了 `Cone.lock` 记录**：CI 的平台不同时，`--locked` 会因缺少记录而失败。

## 小结

- 依赖的 key 是 `group:name`，值是版本要求，或者带来源的表；来源可以是系统库、registry、path、Git 或预编译的 artifact，还可以用 `when` 限定平台。
- 版本要求默认是兼容范围（`^`），`~` 只允许修订号更新，`=` 精确固定；版本号要写完整的三段。
- 包管理器为整个依赖图选择满足所有要求的较新版本，同一个程序中每个包只有一个版本，冲突时报错。
- `Cone.lock` 按根、用途和目标平台记录精确的依赖图，应该提交到版本库；锁定的版本不会自动更新。
- `scoop pm update` 更新版本，`--precise` 在允许的范围内指定版本；撤回的版本不会被新选中，但已锁定的可以继续使用。
- `--locked` 禁止改变 `Cone.lock`，`--offline` 禁止联网，`--frozen` 两者兼有；`scoop pm fetch` 预先下载锁定的源码。
- Git 依赖用 `tag`、`branch` 或 `rev` 选择 commit，`version` 只做检查；锁定的总是完整的 commit。
- workspace 用 `members` 组织多个 Cone，共用 `Cone.lock` 和 `target/`；字段和依赖通过 `{ workspace = true }` 显式继承；每个程序独立选择依赖版本。
- `[overrides]` 在根清单中替换依赖的来源，原有的版本要求仍然有效。
- 打包、发布命令和公共 registry 目前还没有提供。

## 练习

1. 运行 `examples/ch29/registry.sh`（需要 `python3` 和 `zstd`），对照输出阅读脚本。然后修改它：在 registry 中再发布 `greet` 1.2.1，观察 `"~1.2.0"`、`"=1.2.0"` 和 `">=1.2.0, <1.3.0"` 各选中哪个版本。
2. 在演示 registry 中给 `alpha` 发布一个 1.1.0 版本，让它依赖 `greet` 的 2.x。`conflict` 程序现在能解析了吗？选中的是 `alpha` 的哪个版本？用 `scoop pm deps --why` 验证。
3. 把第 28 章 28.6 节的三个 Cone 改成一个 workspace：根目录用 `[workspace.cone]` 统一 `group` 前缀和版本，`[workspace.dependencies]` 声明 `money` 和 `shop`。注意 `group` 继承后，三个 Cone 的包名需要怎样调整。
4. 自己建一个本地 Git 仓库，放两个 Cone（用 `subdir` 区分），给第一个打上标签 `v0.1.0`。在另一个项目中分别用 `tag` 和 `branch` 依赖它们，修改仓库后比较两种写法在 `scoop run` 和 `scoop pm update` 后的行为。
5. 在一个有依赖的项目中，先 `scoop run`，再修改 `Cone.toml` 中的版本要求，然后分别运行 `scoop build --locked` 和 `scoop build`。两次的结果有什么不同？`Cone.lock` 发生了什么变化？
