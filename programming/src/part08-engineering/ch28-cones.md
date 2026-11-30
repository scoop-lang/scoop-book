# 第 28 章　从单文件到 Cone

到目前为止，本书的例子几乎都是单文件程序：一个 `.scoop` 文件，`scoop run` 一下就能运行。第 15、23、36 章用到过几个 Cone，但只讲了当时需要的部分。程序变大以后，就需要拆成多个源文件，引入第三方库，编写测试，这时就要用 Cone 来组织代码。

本章系统地介绍代码的组织方式，依赖的版本和来源放到第 29 章，测试放到第 30 章。本章介绍：

- 单文件程序默认能用哪些库，怎样用 `//! dep:` 声明其他依赖；
- 用 `scoop new` 创建 Cone，以及 Cone 的目录结构；
- `Cone.toml` 的各个字段；
- 依赖坐标和包名的区别；
- `package`、`import`、块级 import，以及名字的查找顺序；
- 用 `public import` 转发依赖中的名字；
- 多文件的组织方式，以及用 `[[sources]]` 按平台选择源码。

对应的离线示例是 `start/single-file`、`start/cone` 和 `language/imports`。

## 28.1　单文件程序的依赖

单文件程序默认依赖两个库：

- **core**：语言的核心库，`String`、`Array`、`Option`、`println` 等都在这里，它的常用名字不用 import 就能使用（附录 D）。
- **标准库 `scoop.std`**：集合、文本处理、时间等（第 23、24 章）。依赖已经声明好了，但它的名字分布在 `scoop.collections`、`scoop.text` 等包中，使用前要 import。

工具链还自带了很多其他的库，比如 `scoop.platform`（文件与进程）、`scoop.json`、`scoop.cli`、`scoop.asyncio`。单文件程序要用它们，需要在文件开头写**依赖头**：

```scoop
{{#include ../../examples/ch28/header.scoop}}
```

```sh
$ chmod +x header.scoop
$ ./header.scoop Scoop café 👍🏽
```

输出：

```text
{{#include ../../examples/ch28/header.expected}}
```

`//! dep: scoop:scoop.charset:0.1.0` 声明了对 `scoop.charset` 的依赖，`graphemes` 来自这个库。`linkedMapOf` 来自标准库，不用声明依赖，import 就够了。

依赖头的规则：

- **它必须写在第一个语言记号之前。** `#!` 开头的第一行、空行和普通注释可以出现在依赖头的前面或中间；`package`、`import` 和任何声明都算语言记号。
- **坐标要写完整：`group:name:version`。** 版本是精确版本，不能写范围。工具链自带的库都属于 `scoop` 组，目前版本都是 `0.1.0`。
- **每个依赖写一行**，同一个依赖写两次是错误。
- **依赖头只声明依赖，不引入名字。** 声明了依赖之后，仍然要 import 要用的名字。

依赖头一旦写在 import 之后，它就只是一行普通的注释，报错和完全没写一样：

```scoop
{{#include ../../examples/ch28/late_dep_fail.scoop}}
```

```text
{{#include ../../examples/ch28/late_dep_fail.error}}
```

“import target is not available” 的意思是：import 的目标不在这个编译单元能看到的库中。遇到这个报错，先检查依赖有没有声明，以及依赖头是不是在最前面。

### 单文件程序不声明 package

单文件程序的所有声明都在一个默认的根包中。如果文件里写了 `package`，编译器给出警告，然后忽略它：

```scoop
{{#include ../../examples/ch28/package_header.scoop}}
```

```text
warning[W2001]: package declaration is ignored in single-file mode; using the default root package
 --> package_header.scoop:1:1
  |
1 | package dev.example.tools
  | ^^^^^^^^^^^^^^^^^^^^^^^^^
```

### 什么时候该换成 Cone

单文件程序有一些做不到的事情：

- 不能有多个源文件；
- 依赖头只能引用**已经编译好**的库，实际上就是工具链自带的库；第三方库（registry、Git 仓库、本地的源码目录）都要在 Cone 里声明（第 29 章）；
- 不能写测试，`scoop test` 只接受 Cone（第 30 章）；
- 不能编译 C 源码（第 36 章），不能按平台选择源码（28.7 节），`scoop doc` 也只为 Cone 生成文档。

遇到其中任何一种需要，就该把程序改成 Cone 了。

> **深入一点：单文件程序也是一个 Cone**
>
> 编译器内部把单文件程序当作一个特殊的可执行 Cone 处理，它的坐标固定为 `scoop:single-file:0.0.0`，唯一的源文件的逻辑路径固定为 `main.scoop`。第 18 章看到的 `SourceLocation.file` 是 `scoop:single-file:0.0.0/main.scoop`，原因就在这里。编译单文件时不会读取同一目录下的 `Cone.toml` 或其他源文件，即使这个文件就在某个 Cone 的 `src/` 里，所以在 Cone 目录中执行 `scoop run src/main.scoop`，得到的是一个只有 `main.scoop` 的单文件程序。

## 28.2　用 `scoop new` 创建 Cone

**Cone** 是 Scoop 组织代码的基本单位：一个包含 `Cone.toml` 清单的目录。它同时是编译单位（一起编译成一个产物）、依赖单位（别的 Cone 依赖的是整个 Cone）和可见性边界（`internal` 的范围，第 15 章）。

第 2 章用 `scoop new` 创建过一个 Cone，这里详细看一下它生成了什么：

```text
{{#include ../../examples/ch28/new.expected:new-app}}
```

三个文件的内容：

```text
{{#include ../../examples/ch28/new.expected:app-files}}
```

- `Cone.toml` 是清单，下一节逐项介绍。模板的 `[test-dependencies]` 声明了测试库 `scoop.test`，它只在运行测试时使用。
- `src/` 放源码，`src/` 下的所有 `.scoop` 文件（包括子目录中的）都会参与编译。
- `tests/` 放测试，只有 `scoop test` 时才编译（第 30 章）。

在 Cone 目录中运行和测试：

```text
{{#include ../../examples/ch28/new.expected:app-run}}
```

在 Cone 里执行 `scoop run`、`scoop build`、`scoop check`、`scoop test` 时，不需要写文件名：命令从当前目录开始向上查找最近的 `Cone.toml`。也可以把 Cone 的目录（或者 `Cone.toml` 本身）作为参数传入，比如 `scoop run hello --release`。

运行之后，目录里多了两样东西：

- `target/`：构建输出。可执行文件在 `target/<目标平台>/<release 或 debug>/<group>/<name>/` 下，测试程序在其中的 `tests/` 子目录。`scoop clean` 删除整个 `target/`。它不需要提交到版本库。
- `Cone.lock`：第一次构建时自动生成，记录依赖图中每个 Cone 的精确版本和来源。它需要提交到版本库，第 29 章详细介绍。

`scoop new` 的选项：

| 选项 | 含义 |
| --- | --- |
| `--group` | 组名，必需，作用类似 Maven 的 groupId |
| `--name` | Cone 的名字，默认使用目录名 |
| `--kind` | `executable`（默认）或 `library` |
| `--version` | 初始版本，默认 `0.1.0` |
| `--package` | 源码的包名，默认与组名相同 |
| `--no-tests` | 不生成示例测试和 `[test-dependencies]` |

目标目录必须不存在，`scoop new` 不会覆盖已有的目录。

`--kind library` 生成一个库：

```text
{{#include ../../examples/ch28/new.expected:new-lib}}
```

库没有 `main`，所以不能 `run`，`scoop build` 生成的是供其他 Cone 依赖的 `.slib` 文件。注意模板中的 `greeting` 没有写 `public`，它是 `internal` 的：同一个 Cone 里的测试可以调用它，依赖这个库的其他 Cone 却看不到它（第 15 章）。真正对外提供的函数要加上 `public`。

## 28.3　`Cone.toml`

`Cone.toml` 使用 TOML 格式。最小的清单就是 `scoop new` 生成的那几行：`schema` 和 `[cone]` 中的四个字段。完整的字段如下：

| 位置 | 字段 | 含义 | 详见 |
| --- | --- | --- | --- |
| 顶层 | `schema` | 清单格式的版本，目前必须是 `1` | |
| `[cone]` | `group`、`name` | 坐标的前两段 | 28.4 节 |
| | `version` | 这个 Cone 自己的版本，完整的 SemVer，如 `0.1.0` | 第 29 章 |
| | `kind` | `library`、`executable` 或 `native-app` | |
| | `license`、`repository`、`description`、`readme` | 可选的元数据，不影响编译；`scoop doc` 会用到 `readme` | 第 30 章 |
| `[dependencies]` | | 依赖 | 第 29 章 |
| `[test-dependencies]` | | 只在测试时使用的依赖 | 第 30 章 |
| `[[sources]]` | | 显式选择要编译的源码 | 28.7 节 |
| `[test]` | `sources`、`isolate` | 测试源码的位置和运行方式 | 第 30 章 |
| `[native]` 等 | | C、C++、Objective-C 源码和系统库 | 第 36 章 |
| `[windows]` | `subsystem`、`rc` | Windows 可执行文件是控制台程序还是图形程序，以及资源脚本 | |
| `[registry]`、`[overrides]` | | 默认的 registry，以及替换依赖的来源 | 第 29 章 |
| `[workspace]` 等 | | 把多个 Cone 组织在一起 | 第 29 章 |
| `[tool.<名字>]` | | 留给外部工具的配置，普通编译会忽略它，比如打包工具 `scoop bundle` 读取 `[tool.bundle]` | |

三种 `kind`：

- `library`：库，编译成 `.slib`，只有它可以被其他 Cone 依赖；
- `executable`：可执行程序，必须有一个 `main` 函数（第 2 章）；
- `native-app`：编译成动态库，交给用其他语言写的宿主程序加载，比如 iOS 应用的外壳。普通的命令行和桌面程序用不到它。

`Cone.toml` 的检查很严格。写错的字段不会被静默忽略，坐标不合规范也会报错：

```text
{{#include ../../examples/ch28/new.expected:manifest-errors}}
```

坐标的规则：`group` 和 `name` 由一段或多段用 `.` 连接的名字组成，每一段以小写字母开头，只能包含小写字母、数字和连字符 `-`，所以 `my-app`、`dev.example` 合法，`MyApp`、`my_app` 不合法。`version` 必须是完整的 SemVer，`0.1` 和 `v0.1.0` 都不行。

## 28.4　坐标和包名

`group:name:version` 合起来叫 Cone 的**坐标**（coordinate），比如 `dev.example:hello:0.1.0`。坐标标识的是一个 Cone 的一个版本：依赖、下载、锁定版本，用的都是坐标。

源码中的 `package` 则是**名字空间**，只负责给名字分组，和 Java、Kotlin 的包一样。两者的关系可以对照 Maven：坐标相当于 `groupId:artifactId:version`，package 相当于 Java 的包名。

第 23 章已经见过一个例子：标准库的坐标是 `scoop:scoop.std:0.1.0`，代码中 import 的却是 `scoop.collections`、`scoop.text` 等包。**依赖写坐标，import 写包名**，两者不能互相推出。

普通的 Cone 对包名有一条要求：**每个源文件都必须声明 `package`，包名等于 Cone 的 group，或者是它的子包**。`scoop new --group dev.example` 生成的源码是 `package dev.example`，也可以用 `dev.example.render`、`dev.example.model` 等子包。不写 `package` 是错误：

```text
{{#include ../../examples/ch28/new.expected:missing-package}}
```

包名用错时的报错（E2007 的另一种形式）第 15 章已经见过。这条规则保证不同组织的代码不会互相冒用对方的包名；包本身并不授予访问权限，可见性的边界始终是 Cone（第 15 章）。

另外几点：

- group 中有连字符时，包名中的那一段要用反引号括起来：group 为 `dev.my-team` 的 Cone，源码写 ``package dev.`my-team` ``。`scoop new` 会自动生成这种写法。
- 一个 Cone 可以包含多个包；同一个包名也可以出现在多个 Cone 中，但它们的 `internal` 声明互相看不到。
- 文件所在的目录不决定包名。按包名组织目录是个好习惯，但编译器不检查。
- 只有 `scoop.core` 和 `scoop.std` 两个库不受“包名以 group 开头”的限制，所以标准库可以提供 `scoop.collections` 这样的包。

## 28.5　`package` 与 `import`

每个源文件的开头依次是：至多一个 `package`，然后是若干 `import`，最后是声明。下面这个 Cone 用几个包组织一个打印清单的小程序：

```text
notes/
  Cone.toml
  src/main.scoop             package book.notes
  src/text.scoop             package book.notes
  src/model/note.scoop       package book.notes.model
  src/render/plain.scoop     package book.notes.render
  src/render/markdown.scoop  package book.notes.render.markdown
```

数据和两种输出格式：

```scoop
{{#include ../../examples/ch28/notes/src/model/note.scoop}}
```

```scoop
{{#include ../../examples/ch28/notes/src/text.scoop}}
```

```scoop
{{#include ../../examples/ch28/notes/src/render/plain.scoop}}
```

```scoop
{{#include ../../examples/ch28/notes/src/render/markdown.scoop}}
```

`main`：

```scoop
{{#include ../../examples/ch28/notes/src/main.scoop}}
```

输出：

```text
{{#include ../../examples/ch28/notes/expected.txt}}
```

逐个看其中的规则：

- **同一个包的声明不需要 import。** `main.scoop` 和 `text.scoop` 都在 `book.notes` 包中，`main` 可以直接调用 `exportMarkdown`，也可以直接调用 `joinItems`。
- **不同包的声明要先 import，即使在同一个 Cone 中。** `plain.scoop` 在 `book.notes.render` 包中，所以要 `import book.notes.joinItems`。子包和父包之间没有特殊关系。import 管的是“能不能用短名字”，可见性管的是“能不能访问”：`joinItems` 是 `internal` 的，同一个 Cone 中的任何文件 import 之后都能用。
- **exact import** 导入一个名字：`import book.notes.model.Note`。
- **别名**：`import book.notes.render.markdown.render as markdown`。两个包都有 `render`，`main` 用别名区分它们。
- **star import** 导入一个包中的全部名字：`import book.notes.render.markdown.*`。star import 不能加别名。

有两种 Kotlin 中常见的写法在 Scoop 中不能用。一是 import 一个包，想导入其中的全部名字：

```scoop
{{#include ../../examples/ch28/import_package_fail.scoop}}
```

```text
{{#include ../../examples/ch28/import_package_fail.error}}
```

import 的目标必须是一个具体的声明，导入整个包要写 `import scoop.collections.*`。二是用全限定名调用函数：

```scoop
{{#include ../../examples/ch28/qualified_call_fail.scoop}}
```

```text
{{#include ../../examples/ch28/qualified_call_fail.error}}
```

包不是值，表达式中不能写包名。要先 import，再用短名字或别名调用。

### 块级 import

`exportMarkdown` 中的 `import book.notes.render.markdown.*` 写在函数体里，这是 Scoop 的**块级 import**：它从这条语句开始生效，到所在的块结束为止，嵌套的块也能看到它，离开这个块后，名字恢复成原来的含义。所以在 `exportMarkdown` 中，`render` 指 Markdown 版本，还能直接使用 `footer`；文件的其他地方，`render` 仍然是文件开头导入的纯文本版本。

块级 import 适合“只在一个函数里用到某个包”的情况，它不会让这些名字散布到整个文件中。函数体、lambda、`if`／`for` 的块、初始化块中都可以写。它在编译时生效，没有运行时开销。

因为是从 import 语句开始生效，写在使用之后就不起作用：

```scoop
{{#include ../../examples/ch28/block_import_fail.scoop}}
```

```text
error[E0401]: unknown function `listOf`
 --> block_import_fail.scoop:2:13
  |
2 |     println(listOf(1).size)
  |             ^^^^^^
```

（这里省略了报错后面的两条 `help`：一条建议 import `scoop.collections.listOf`，另一条与这个错误无关。）

### 名字的查找顺序

同一个名字可能同时来自局部变量、import 和当前包，编译器按下面的顺序分层查找，越靠前越优先：

1. 局部变量、参数、局部函数；
2. 当前类的成员（隐含的 `this`）；
3. 块级 import，内层的块先于外层；同一个块中，exact import 和别名先于 star import；
4. 文件开头的 exact import 和别名；
5. 当前包中的声明；
6. 文件开头的 star import；
7. core 默认提供的名字。

几个推论：

- `exportMarkdown` 中块级的 star import（第 3 层）优先于文件开头导入的 `render`（第 4 层），所以块内的 `render` 是 Markdown 版本。
- 显式导入的名字（第 4 层）优先于当前包中的同名声明（第 5 层），当前包又优先于 star import（第 6 层）。所以 star import 进来的名字不会意外地覆盖自己写的同名函数。
- 对于函数调用，编译器在第一个有**可用候选**的层中选择最合适的重载，不会跨层比较（第 6 章）。

同一层中出现两个同名的不同声明（比如两个 star import 都提供了 `render`）时，编译器报告二义性，这时用 exact import 或别名明确指定。

> **从 Kotlin 过来**
>
> Kotlin 默认导入了 `kotlin.*`、`kotlin.collections.*`、`kotlin.text.*` 等一大批包，所以 `listOf`、`mapOf` 不用 import。Scoop 默认可用的只有 core 中的名字，标准库的包都要 import。Kotlin 允许用全限定名调用，比如 `kotlin.math.max(1, 2)`，Scoop 不允许；Kotlin 也没有块级 import。`import ... as ...` 的写法两者相同。

## 28.6　转发依赖中的名字：`public import`

第 15 章讲过，一个 Cone 只能使用**直接依赖**的公开声明。看一个三层的例子：`money` 库定义金额类型 `Money`，`shop` 库依赖 `money`，`app` 只依赖 `shop`。

```text
reexport/
  money/   book.money:money   定义 Money
  shop/    book.shop:shop     依赖 money，提供 price 和 total
  app/     book.app:app       只依赖 shop
```

`money` 的源码：

```scoop
{{#include ../../examples/ch28/reexport/money/src/money.scoop}}
```

`shop` 的清单和源码：

```toml
{{#include ../../examples/ch28/reexport/shop/Cone.toml}}
```

```scoop
{{#include ../../examples/ch28/reexport/shop/src/shop.scoop}}
```

`app` 的源码：

```scoop
{{#include ../../examples/ch28/reexport/app/src/main.scoop}}
```

运行：

```text
{{#include ../../examples/ch28/reexport.expected:run}}
```

`shop` 中的 `public import book.money.Money` 有两个作用：在 `shop.scoop` 中，它和普通 import 一样，让这个文件可以使用 `Money`；同时，它把 `Money` 以 `book.shop.Money` 的名字公开给依赖 `shop` 的 Cone。所以 `app` 的 `import book.shop.*` 也导入了 `Money`。

把 `public import` 改成普通的 `import`，`app` 就看不到 `Money` 这个名字了：

```text
{{#include ../../examples/ch28/reexport.expected:no-reexport}}
```

注意报错的是 `val sum: Money` 中的类型名，而不是 `total(...)` 的调用。`total` 返回的仍然是 `Money`，如果写成 `val sum = total(...)`，让编译器推断类型，程序照样能编译，`sum.cents` 和字符串插值也都能用。没有转发时，下游能**使用**这个类型的值，只是不能**写出**它的名字。

`app` 也不能绕过 `shop`，直接 import `money` 中的名字，因为 `money` 只是它的间接依赖：

```text
{{#include ../../examples/ch28/reexport.expected:transitive}}
```

想要直接使用 `money`，就在 `app` 的 `Cone.toml` 中把它声明为直接依赖。

`public import` 的规则：

- 只能转发**依赖**中的公开声明。当前 Cone 自己的声明本来就可以用 `public` 公开，用 `public import` 转发它是错误。
- 转发的名字放在当前文件的包中：`shop.scoop` 在 `book.shop` 包，所以名字是 `book.shop.Money`。
- 转发的是同一个声明，不会生成新的类型或包装函数。`book.shop.Money` 和 `book.money.Money` 是同一个类型，同时依赖 `shop` 和 `money` 的代码可以混用两个名字。
- `public import a.b.*` 转发编译 `shop` 时这个包中的全部公开名字。
- 只能写在文件开头，块级 import 不能加 `public`。

什么时候需要转发？一个库的公开 API 中出现了另一个库的类型，而你希望使用者只依赖你的库就能写出这些类型的名字时。这相当于 Gradle 中用 `api(...)` 而不是 `implementation(...)` 声明的依赖。

## 28.7　多文件与源码选择

### 默认规则

没有特别配置时，Cone 编译 `src/` 下的全部 `.scoop` 文件（递归包括子目录），测试时再加上 `tests/` 下的文件。

- **一个 Cone 的所有源文件一起编译**，文件之间没有先后顺序，一个文件可以使用另一个文件后面才声明的东西。
- **`internal` 在整个 Cone 中可见**，顶层的 `private` 只在声明它的文件中可见（第 15 章）。
- 能不能用短名字，仍然由 package 和 import 决定（28.5 节）。

几条组织上的建议：按功能拆分文件和包；目录结构和包名保持一致；`main` 放在 `src/main.scoop`。

### 用 `[[sources]]` 按平台选择

有时同一个函数在不同平台上需要不同的实现。Scoop 没有 `#if` 这样的条件编译，而是按**文件**选择：在 `Cone.toml` 中用 `[[sources]]` 列出要编译的目录或文件，每一项可以带一个 `when` 条件。下面的例子中，路径分隔符在类 Unix 系统和 Windows 上各有一个版本：

```text
sources/
  Cone.toml
  src/common/main.scoop
  src/os/unix/separator.scoop
  src/os/windows/separator.scoop
  src/experimental/draft.scoop
```

```toml
{{#include ../../examples/ch28/sources/Cone.toml}}
```

```scoop
{{#include ../../examples/ch28/sources/src/common/main.scoop}}
```

```scoop
{{#include ../../examples/ch28/sources/src/os/unix/separator.scoop}}
```

```scoop
{{#include ../../examples/ch28/sources/src/os/windows/separator.scoop}}
```

```scoop
{{#include ../../examples/ch28/sources/src/experimental/draft.scoop}}
```

在 macOS 上运行：

```text
{{#include ../../examples/ch28/sources.expected:run}}
```

`main` 中的 `separator` 来自 `src/os/unix`；在 Windows 上编译时则选中 `src/os/windows`。`draft.scoop` 中有类型错误，但它没有被任何一项选中，不参与编译。

**一旦写了 `[[sources]]`，它就是完整的源码清单**，不再自动加入 `src/`。所以公共的 `src/common` 也必须列出来。反过来，删掉全部 `[[sources]]`，Cone 就回到默认规则，编译 `src/` 下的所有文件：两个平台的 `separator` 同时出现，草稿也被编译进来：

```text
{{#include ../../examples/ch28/sources.expected:default-mode}}
```

选中的目录不能重叠。在上面的清单后面再加一项 `path = "src"`，它和 `src/common` 等目录重叠了：

```text
{{#include ../../examples/ch28/sources.expected:overlap}}
```

其他规则：

- `path` 是相对于 Cone 根目录的路径，可以是目录，也可以是单个 `.scoop` 文件，不必在 `src/` 下。不支持通配符。
- `when` 可以使用三个键：`os`（`darwin`、`ios`、`linux`、`hmos`、`windows`）、`arch`（`aarch64`、`x86_64`）和 `env`（如 `gnu`、`musl`、`msvc-ucrt`）。值可以是字符串，也可以是字符串数组，数组表示“其中任何一个”；多个键要同时满足。`darwin` 指 macOS。
- 条件按**编译的目标平台**判断，而不是按运行编译器的机器判断。交叉编译（第 30 章）时，选中的是目标平台的文件。
- 所有条件都不满足、最终没有选中任何源文件，是构建错误。
- 测试源码用 `[test]` 中的 `sources` 选择，写法相同，默认是 `tests/`（第 30 章）。
- `when` 也可以用在 `[[native.sources]]`（第 36 章）和依赖声明（第 29 章）上，写法相同。

> **深入一点：Cone 是编译单位**
>
> 编译以 Cone 为单位进行：一个 Cone 的全部源文件一起编译，得到一个 `.slib` 产物，里面记录了它公开的声明（第 15 章）。依赖的 Cone 先编译，编译结果按输入缓存，源码和依赖都没有变化时直接复用；可执行程序最后把整个依赖图中的产物链接成一个文件。所以修改一个 Cone 中的文件时，这个 Cone 会整体重新编译，而没有改动的依赖直接使用缓存。

## 从 Kotlin 过来：对照表

| Kotlin / Gradle | Scoop |
| --- | --- |
| `.main.kts` 脚本、`@file:DependsOn("g:a:v")` | 单文件程序、`//! dep: group:name:version`；只能引用工具链自带的库 |
| Gradle 模块和 `build.gradle.kts` | Cone 和 `Cone.toml` |
| `groupId:artifactId:version` | `group:name:version` |
| `gradle init` | `scoop new` |
| `src/main/kotlin`、`src/test/kotlin` | `src/`、`tests/` |
| 包名与目录一致只是惯例 | 同样只是惯例；但包名必须是 group 或它的子包 |
| 默认导入 `kotlin.*`、`kotlin.collections.*` 等 | 只有 core 的名字默认可用，标准库的包要 import |
| `import a.b.C as D` | 相同 |
| 全限定调用 `kotlin.math.max(1, 2)` | 不支持，先 import |
| 没有块级 import | 块级 import，从语句处生效到块结束 |
| Gradle 的 `api(...)` 依赖 | 用 `public import` 转发下游需要写出的名字 |
| Kotlin Multiplatform 的 source set、`expect`／`actual` | `[[sources]]` 加 `when`，按平台选择整个文件 |

## 常见误用

- **在 Cone 目录中执行 `scoop run src/main.scoop`**：传入单个文件是单文件模式，`Cone.toml`、其他源文件和依赖都被忽略。在 Cone 中直接 `scoop run`，或者传入 Cone 的目录。
- **把 `//! dep:` 写在 import 之后**：它变成了普通注释，报错和没有声明依赖一样。
- **只写 import、不声明依赖**：import 只引入名字，不会自动添加依赖。单文件写依赖头，Cone 写 `Cone.toml`。
- **想在依赖头中写版本范围或第三方库**：依赖头只接受精确的坐标，只能引用已编译好的库；第三方库要用 Cone。
- **忘了写 `package`，或者包名不以 group 开头**：Cone 中的每个源文件都要声明符合规则的包名。
- **`import scoop.collections` 想导入整个包**：要写 `import scoop.collections.*`。
- **用全限定名调用函数**：先 import，再用短名字或别名。
- **以为子包能直接使用父包的声明**：不同的包之间都要 import，即使在同一个 Cone 中。
- **块级 import 写在使用之后**：它从 import 语句开始才生效。
- **直接 import 间接依赖中的名字**：要么把它声明为直接依赖，要么让中间的库用 `public import` 转发。
- **写了 `[[sources]]` 却漏掉公共目录**：显式清单不会自动加入 `src/`。
- **以为 `when` 按编译器所在的机器判断**：它按目标平台判断。

## 小结

- 单文件程序默认依赖 core 和标准库；其他自带的库用文件开头的 `//! dep: group:name:version` 声明，它必须在第一个语言记号之前。
- 需要多个文件、第三方依赖、测试、C 源码或按平台选择源码时，用 `scoop new` 创建 Cone。
- `Cone.toml` 的 `[cone]` 给出坐标 `group:name:version` 和 `kind`；未知字段和不合规范的坐标都是错误。
- 坐标标识 Cone，用于依赖；package 是名字空间，用于 import。Cone 中的每个源文件都要声明包名，包名是 group 或它的子包。
- import 可以导入一个声明、加别名或用 `.*` 导入整个包；块级 import 只在所在的块中生效；名字按“局部、成员、块级 import、文件 exact import、当前包、star import、core”的顺序查找。
- `public import` 把依赖中的公开名字转发给下游；没有转发时，下游能使用这个类型的值，但不能写出它的名字，也不能直接 import 间接依赖。
- 默认编译 `src/` 下的所有文件；`[[sources]]` 加 `when` 按目标平台选择整个文件或目录，写了它就要列出全部源码。

## 练习

1. 把第 24 章的某个单文件示例改写成 Cone：用 `scoop new` 创建项目，把代码移到 `src/` 中，补上 `package` 和 `Cone.toml` 中的依赖。改写前后各运行一次，比较输出。
2. 在 28.5 节的 `notes` 中再加一个 `book.notes.render.html` 包，提供 `render(note: Note): String`，输出 `<ul>` 列表。在 `main` 中用别名调用它，再写一个用块级 import 的 `exportHtml` 函数。
3. 在 `notes` 的 `main.scoop` 中，同时写 `import book.notes.render.*` 和 `import book.notes.render.markdown.*`，然后调用 `render(note)`，观察报错。怎样修改才能消除二义性？
4. 在 28.6 节的例子中，把 `app` 的源码改成 `val sum = total(["tea", "cake"])`，确认不转发 `Money` 时程序也能编译。再让 `app` 写一个参数类型为 `Money` 的函数，看看需要怎样修改 `shop` 或 `app` 的清单。
5. 给 28.7 节的 `sources` 增加两个目录，分别只在 `arch = "aarch64"` 和 `arch = "x86_64"` 时编译，各提供一个返回处理器名称的 `archName()`，在 `main` 中打印它。分别用 `scoop run --release` 和 `scoop run --release --target x86_64-apple-darwin`（需要先安装这个目标，见第 30 章）运行。
