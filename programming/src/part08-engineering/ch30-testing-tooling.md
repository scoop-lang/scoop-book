# 第 30 章　测试、格式化与文档

前两章讲了怎样组织代码和管理依赖。一个能长期维护的项目还需要几样东西：自动运行的测试、统一的代码格式、和代码放在一起的 API 文档，以及一套能在 CI 中重复执行的检查。本章介绍工具链为这些工作提供的命令，最后讨论 debug 与 release 构建的区别，以及怎样为其他平台交叉编译。

本章介绍：

- 用 `scoop.test` 编写测试：测试类、断言和生命周期；
- `scoop test` 的报告和选项，以及测试的进程隔离；
- 测试依赖和测试源码怎样与生产代码隔离；
- `scoop fmt --check`；
- 用 `scoop doc` 生成 API 文档；
- 读懂诊断：编号、附属信息和 JSON 格式；
- debug 与 release；
- 用 `--target` 交叉编译；
- 把这些命令放进 CI。

对应的离线示例是 `test/assertions`。

## 30.1　第一个测试

测试写在 Cone 的 `tests/` 目录中，用 `scoop test` 运行。下面是一个购物车库：

```toml
{{#include ../../examples/ch30/cart/Cone.toml}}
```

```scoop
{{#include ../../examples/ch30/cart/src/cart.scoop}}
```

测试：

```scoop
{{#include ../../examples/ch30/cart/tests/cart.scoop}}
```

运行：

```text
{{#include ../../examples/ch30/runner.expected:pass}}
```

（报告中每个用例后面原本还有耗时，比如 `passed (3000 ns)`，书中的记录省略了它。另一个测试文件 `quote.scoop` 在 30.3 节介绍。）

要点：

- 测试库是 `scoop:scoop.test`，写在 `[test-dependencies]` 中，只在测试时使用。`scoop new` 生成的模板已经声明了它。
- 测试源码和生产源码属于同一个 Cone，所以要声明同样的包名（第 28 章），也能直接使用 `internal` 的声明，比如 `discounted`。
- 用例写在**测试类**中：类上标 `@Test`，类中要运行的方法也标 `@Test`。测试类通常写成 `private`，它只给测试运行器使用。
- 用例的名字常用反引号写成一句话（第 3 章），报告里显示的就是这句话。
- `@Ignore("原因")` 跳过一个用例，报告中显示原因。

> **从 Kotlin 过来**
>
> kotlin.test 和 JUnit 5 允许把 `@Test` 函数直接写在文件顶层或任意类中。Scoop 要求用例写在标了 `@Test` 的类中，顶层的 `@Test` 函数是编译错误（见 30.2 节）。另一个区别是断言的消息参数：Kotlin 写 `assertEquals(4, sum, "message")`，Scoop 的消息是 `String?` 类型，要写 `Some("message")`（30.3 节）。

## 30.2　测试类与生命周期

测试类和用例方法的规则：

- 测试类是顶层的、有名字的普通 class，不能是泛型、抽象类、`object`、struct 或嵌套类。它要能不带参数地构造（可以有默认参数）。可见性不限，`private` 最常见。
- 用例方法直接声明在测试类中，没有参数，返回 `Unit`，不能是 `suspend` 函数。
- 类上的 `@Test` 不会把所有方法都当作用例，只有标了 `@Test` 的方法才是。其他方法是普通的辅助函数。
- `@Test`、`@BeforeTest`、`@AfterTest`、`@Ignore` 只能用在测试源码中。

照搬 Kotlin 的写法，把 `@Test` 函数写在顶层：

```text
{{#include ../../examples/ch30/runner.expected:top-level}}
```

在生产代码（或者单文件程序）中使用测试注解：

```scoop
{{#include ../../examples/ch30/marker_fail.scoop}}
```

```text
{{#include ../../examples/ch30/marker_fail.error}}
```

### 每个用例一个新实例

每个用例运行时，都会重新创建一个测试类的实例，然后依次执行：

1. 构造实例，包括属性的初始化和 `init` 块；
2. 标了 `@BeforeTest` 的方法（如果有）；
3. 用例本身；
4. 标了 `@AfterTest` 的方法（如果有）。

所以 `CartTests` 中的 `cart` 属性对每个用例都是新的购物车，`fillCart` 在每个用例之前都放进两件商品。用例 `each case starts with a fresh cart` 加入第三件商品后数量是 3，说明其他用例的修改没有遗留下来。用例之间不应该依赖执行顺序。

每个测试类至多有一个 `@BeforeTest` 方法和一个 `@AfterTest` 方法，名字随意。它们出错时的规则：

- 构造实例时抛出异常，跳过后面的所有步骤；
- `@BeforeTest` 抛出异常，跳过用例本身，但仍然执行 `@AfterTest`；
- 用例抛出异常，仍然执行 `@AfterTest`；
- `@AfterTest` 也抛出异常时，报告中同时保留两次失败，清理的失败不会掩盖先前的失败。

`@AfterTest` 适合释放用例中申请的资源，比如删除临时文件。不过多数资源用 `use` 管理（第 21 章）更直接。

## 30.3　断言

断言函数都在 `scoop.test` 包中：

| 函数 | 检查 |
| --- | --- |
| `assertTrue(condition)`、`assertFalse(condition)` | 条件为真、为假 |
| `assertEquals(expected, actual)` | `expected.equals(actual)` 为真 |
| `assertNotEquals(expected, actual)` | `expected.equals(actual)` 为假 |
| `assertSame(expected, actual)`、`assertNotSame(...)` | 是否是同一个对象（只用于引用类型） |
| `assertFailsWith<E> { ... }` | 代码块抛出 `E` 或它的子类，返回这个异常 |
| `fail()` | 无条件失败 |

它们最后都有两个可选参数：`message: String?` 是附加的说明；`location` 默认是调用处的源码位置（第 18 章的 `SourceLocation`），报告用它指出失败的那一行。

几点说明：

- **消息的类型是 `String?`**，要写 `Some("one cake")` 或 `message = Some("one cake")`。直接传字符串会编译失败：

```scoop
{{#include ../../examples/ch30/message_fail.scoop}}
```

```text
{{#include ../../examples/ch30/message_fail.error}}
```

报错中的同一条原因出现了两次，因为 `assertEquals` 有两个重载（见下一条），两个候选都因为同样的原因不适用。

- **`assertEquals` 先写期望值，再写实际值**，失败报告中的 `expected` 和 `actual` 据此显示。它接受实现了 `Equals` 的类型，也接受具有 `equals` 方法的类型，所以 struct、enum、tuple 和 `Option` 都可以直接比较（`lines compare by value` 用例），不需要为测试额外声明接口。值不相等时，报告中显示两边的值，前提是它们能转成字符串。
- **`assertFailsWith`** 运行代码块，确认它抛出了指定类型的异常，并把异常返回，可以继续检查它的内容，比如 `error.message`。代码块正常结束，或者抛出了其他类型的异常，都算失败。
- **断言失败时抛出 `AssertionFailure`**。它是 `Throwable` 的子类，但**不是** `Exception` 的子类，所以被测代码中的 `catch (e: Exception)` 不会意外地吞掉断言失败。
- 断言是普通的函数，release 构建中同样执行，也可以在普通程序中使用：失败时抛出的 `AssertionFailure` 和其他未捕获的异常一样，让程序以退出码 1 结束。

### 测试挂起函数

用例方法不能是 `suspend` 函数。要测试挂起函数，就在用例中启动一个事件循环（第 25 章），在里面调用它：

```scoop
{{#include ../../examples/ch30/cart/tests/quote.scoop}}
```

`eventLoop` 来自 `scoop.asyncio`。生产代码 `quote` 只是一个挂起函数，并不依赖 `scoop.asyncio`，所以这个库只写在 `[test-dependencies]` 中。

## 30.4　运行测试

### 读懂失败的报告

再加一个会失败的测试文件：

```scoop
{{#include ../../examples/ch30/runner/tests/failing.scoop}}
```

```text
{{#include ../../examples/ch30/runner.expected:fail}}
```

失败的用例下面依次是：

- 失败发生在哪个阶段、哪个位置：`body` 表示用例本身（其他阶段是 `before-test`、`after-test` 等），位置是断言所在的行；
- 断言的名字和附加的消息；
- 期望值和实际值；
- 这个用例运行期间输出到标准输出（以及标准错误）的内容。

测试运行时，每个用例的输出都被单独捕获，只有失败的用例才显示出来，通过的用例的输出不显示。只要有用例失败，`scoop test` 的退出码就是 1。

这个用例的问题在于期望值写错了：两块蛋糕的总价是 2410 分，用例的作者只算了一块。修复失败的测试时，先判断错的是代码还是测试。

### 选择用例

```text
{{#include ../../examples/ch30/runner.expected:list}}
```

`--list` 只列出用例，不运行它们。默认不列出被忽略的用例。

```text
{{#include ../../examples/ch30/runner.expected:filter}}
```

- `--filter` 选择**完整名字**中包含指定文字的用例。完整名字包括包名、测试类名和用例名，比较区分大小写，所以 `Fresh` 什么也没有选中。
- 注意，什么都没选中时，`scoop test` 的退出码仍然是 0，报告最后写着 `(no matching tests)`。在 CI 中使用 `--filter` 时要留意，拼错的过滤条件不会让构建失败。
- `--ignored` 只运行被忽略的用例，可以用来检查它们现在的状态。

`--nocapture` 不捕获输出，让用例的输出直接显示在终端上，调试时有用：

```text
{{#include ../../examples/ch30/runner.expected:nocapture}}
```

`--no-run` 只编译测试程序，不运行。

`scoop test` 和 `scoop run` 一样默认使用 debug 构建，本书统一加上 `--release`。两种构建中测试的行为相同，debug 构建编译更快，失败时还能看到调用栈；release 构建运行更快，也更接近交付的程序。

### 进程隔离

所有用例默认在同一个测试进程中依次运行。如果某个用例让整个进程结束了，比如调用了 `exit`，或者发生了运行时不能恢复的错误：

```scoop
{{#include ../../examples/ch30/runner/tests/process.scoop}}
```

```text
{{#include ../../examples/ch30/runner.expected:exit}}
```

`calls exit` 结束了整个测试进程，之后的 `after exit` 没有运行，`scoop test` 的退出码是进程的退出码 3。

给这样的用例加上 `useProcess = true`，它就在一个单独的子进程中运行：

```text
{{#include ../../examples/ch30/runner.expected:use-process}}
```

这次只有 `calls exit` 失败，其他用例照常运行。隔离的用例在新进程中完成整个生命周期：构造实例、`@BeforeTest`、用例本身和 `@AfterTest`。

- 写在测试类上的 `@Test(useProcess = true)` 对类中的每个用例生效，每个用例各用一个进程。
- 在 `Cone.toml` 中写 `[test]` 下的 `isolate = true`，所有用例都在单独的进程中运行。
- 适合隔离的是会改变**进程级状态**的用例：调用 `exit`、修改当前目录或环境变量、创建进程中只能有一个的对象（比如图形程序的 `Application`）。普通的用例不需要隔离，单独的进程会让测试变慢。

## 30.5　测试代码与生产代码的隔离

测试源码和测试依赖完全不进入生产构建：

- `scoop build`、`scoop run`、`scoop check` 只编译 `src/`（或 `[[sources]]` 选中的源码），不读取测试源码，也不解析测试依赖。即使 `tests/` 中有语法错误，生产构建照样成功。
- 生产代码看不到测试源码中的声明，也不能 import 只在 `[test-dependencies]` 中的库；测试源码可以使用两者。
- 同一个依赖不能同时写在 `[dependencies]` 和 `[test-dependencies]` 中。测试可以直接使用生产依赖，不需要重复声明。
- `scoop check --tests` 检查测试源码，不运行测试。
- 测试依赖图单独锁定，`Cone.lock` 中对应 `purpose = "test"` 的记录（第 29 章）。

测试源码默认是 `tests/` 目录，不存在时表示没有测试。可以在 `Cone.toml` 中用 `[[test.sources]]` 指定，写法和第 28 章的 `[[sources]]` 相同，也可以带 `when` 条件：

```toml
[[test.sources]]
path = "tests/common"

[[test.sources]]
path = "tests/linux"
when = { os = "linux" }
```

目前的测试都是**单元测试**：测试和被测的代码在同一个 Cone 中。还不支持把集成测试写成一个单独的 Cone。

## 30.6　格式化

`scoop fmt` 第 2 章已经介绍过。在 Cone 中执行时，它格式化选中成员的全部源码，包括测试源码；`--check` 只检查、不修改：

```text
{{#include ../../examples/ch30/fmt.expected:check}}
```

`--check` 发现需要格式化的文件时，列出它们，退出码为 1。有语法错误、无法格式化的文件同样让 `--check` 失败：

```text
{{#include ../../examples/ch30/fmt.expected:failed}}
```

格式化的风格是固定的，没有配置文件，也没有选项可以调整，所以团队中不需要讨论代码风格。在 workspace 中，`scoop fmt --workspace` 处理全部成员。也可以传入单个 `.scoop` 文件。

## 30.7　用 `scoop doc` 生成文档

第 18 章介绍了文档注释的写法。`scoop doc` 把 Cone 中的文档注释生成一个离线的 API 文档网站。下面这个库故意留了几处文档问题：

```scoop
{{#include ../../examples/ch30/doc/src/length.scoop}}
```

```text
{{#include ../../examples/ch30/doc.expected:doc}}
```

- 生成的网站在 `target/doc/<目标平台>/` 下，用浏览器打开 `index.html` 即可；`--open` 生成后直接打开它。网站的首页列出生成了文档的 Cone，每个 Cone 有自己的首页，下面是每个包、类型和函数的页面，以及源码页面，还可以搜索。
- Cone 的首页显示 Cone 目录中的 `README.md`。也可以在 `Cone.toml` 中用 `readme` 指定别的文件。
- 默认只为 `public` 的声明生成文档；`--document-private-items` 也包括非公开的声明。
- 默认同时为依赖中的源码 Cone（比如 path 依赖）生成文档，`--no-deps` 只生成选中的 Cone。工具链自带的库已经在安装时生成了离线文档（第 2 章），不会重复生成。
- 在 workspace 中，`scoop doc --workspace` 为全部成员生成一个共同的网站。

文档中的问题以警告的形式报告，不影响普通的编译：

| 编号 | 问题 |
| --- | --- |
| `W1806` | 不认识的标签，比如 KDoc 的 `@author` |
| `W1810` | 方括号引用找不到对应的声明 |
| `W1812` | 标签的目标不存在，比如 `@param` 写了一个没有的参数 |
| `W1813` | README 中链接的本地文件不存在 |

只想看文档质量时，可以要求“有警告就失败”：

```text
{{#include ../../examples/ch30/doc.expected:deny}}
```

`--deny-doc-warnings` 有警告时退出码为 1，并且保留上一次生成的网站，不用有问题的新版本替换它。逐条修正之后：

```text
{{#include ../../examples/ch30/doc.expected:fixed}}
```

## 30.8　读懂诊断

第 2 章介绍了诊断的编号：`E` 是错误，`W` 是警告，`N`（note）和 `H`（help）是附属信息，`ICE` 是编译器的内部错误。这一节进一步看怎样阅读和处理它们。

### 一条诊断的结构

```text
{{#include ../../examples/ch30/diagnostics.expected:human}}
```

这是一棵树：主诊断 `E0711` 说 `area` 没有适用的候选；`note[N0002]` 列出一个候选的签名和位置；`cause[E0501]` 说明这个候选为什么不适用。`cause` 复用实际规则的 E 编号，所以 `E0501` 和单独出现的类型不匹配是同一条规则。终端输出把这棵树按顺序展开成平铺的几段，遇到长的诊断时：

1. 先看第一行的主诊断和它的位置；
2. 候选多的时候，找到你本来想调用的那个候选，看它下面的 `cause`；
3. 最后看 `help`，它给出可以采取的修改，比如应该 import 的名字。

编号按问题分类，看编号的前两位就能大致知道是哪一类问题：

| 编号 | 分类 |
| --- | --- |
| `E01`–`E03` | 词法、语法、声明与修饰符 |
| `E04` | 名称、import 与可见性 |
| `E05`–`E07` | 类型、泛型、调用与重载 |
| `E08`–`E18` | 控制流、模式、类、FFI、注解、属性、编译期输入、入口与测试、文档等 |
| `E20` | 命令、项目与源码输入，比如 `Cone.toml` 写错 |
| `E21` | 依赖与包管理 |
| `E22`–`E25` | 文件与进程、目标平台与链接、编译产物、工具协议 |

包管理器的诊断（`E21` 开头）同样指向源码位置，只不过位置在 `Cone.toml` 中，比如第 29 章中依赖冲突和版本要求的报错。完整的编号目录见 Scoop 仓库中的[诊断规则目录](https://github.com/scoop-lang/scoop/blob/main/docs/diagnostics/RULES.md)。

### 警告

修正上面的错误（把 `size` 换成 `size.toInt()`）后再检查：

```text
{{#include ../../examples/ch30/diagnostics.expected:warning}}
```

`W0801` 指出写进变量的值从来没有被读取：`"面积"` 被 `"area"` 覆盖了，而 `"area"` 也没有被用到。警告不会让 `check`、`build` 失败。目前编译器的警告不多，除了这一条，还有第 11 章的 `W0901`（模式中的绑定遮蔽了同名的 enum 变体）、第 28 章的 `W2001` 和上一节的文档警告。

### ICE

`ICE` 开头的诊断表示编译器自己出了问题，而不是你的代码有错。遇到它时，请连同 `scoop --version` 的输出、完整的诊断和能复现问题的最小程序一起报告给 Scoop 项目。

### JSON 格式

编辑器、脚本和 CI 需要处理诊断时，用 `--message-format json`：

```text
{{#include ../../examples/ch30/diagnostics.expected:json}}
```

（`path` 原本是文件的绝对路径，这里省略了目录。）

- 诊断写到**标准错误**，每条主诊断一行 JSON，`schema` 是格式版本，目前为 `2`。
- `kind` 区分主诊断（`diagnostic`）和附属信息（`cause`、`note`、`help`）；`severity` 是 `error` 或 `warning`。
- `display` 是给人看的位置：路径、行列号和字节范围。`origin` 是与机器无关的逻辑位置：`cone` 是 Cone 身份的哈希，`path` 是 Cone 内的相对路径。
- `notes` 递归地保存附属信息。从 JSON 中可以看到终端输出看不出来的结构：`cause[E0501]` 挂在 `note[N0002]` 下面，表示它是**这个候选**失败的原因。

用 `jq` 列出所有的编号和位置：

```text
{{#include ../../examples/ch30/diagnostics.expected:jq}}
```

构建成功时，`--message-format json` 同样在标准错误中写一条 JSON 记录，内容是产物的路径、依赖等构建结果。`scoop pm` 的命令用另一个选项 `--diagnostic-format json`，它要写在子命令之前，比如 `scoop pm --diagnostic-format json resolve`。

## 30.9　debug 与 release

`scoop build`、`scoop run`、`scoop test` 默认使用 debug 构建，加上 `--release`（等同于 `--profile release`）使用 release 构建：

| | debug（默认） | release（`--release`） |
| --- | --- | --- |
| 优化 | 不优化，编译快 | 优化，编译慢一些，程序快得多 |
| 调试信息 | 完整（`--debug-info full`） | 没有（`--debug-info none`） |
| 未捕获异常的调用栈 | 采集 | 不采集，`--enable-stack-trace` 打开 |
| 可执行文件中的符号 | 保留 | 去除，`--keep-symbols` 保留 |
| 输出目录 | `target/<平台>/debug/` | `target/<平台>/release/` |

两种构建的**程序语义相同**：整数照样回绕，断言照样执行，异常照样传播，区别只在速度和调试支持。各项可以单独调整，比如 `--release --debug-info line-tables` 让 release 程序带上行号信息；`--emit-debug-file` 把调试信息另存为单独的文件（macOS 上是 `.dSYM`）。

怎样选择：

- 开发时用 debug：编译快，出错时有调用栈（第 19 章），可以用调试器单步执行（第 2 章的 VS Code 扩展、工具链中的 `scoop-lldb`）。
- 测量性能必须用 release（第 37 章），交付给用户的程序也用 release。
- 测试两种都可以。CI 中常用 release，它更接近交付的程序。

## 30.10　交叉编译

`--target` 为其他平台编译。默认安装只包含本机平台的库，先用 `scoop-install` 安装目标平台。以下是在一台 Apple Silicon 的 Mac 上，为 Intel Mac 编译第 28 章 `scoop new` 生成的 `hello`：

```text
$ scoop-install target list
aarch64-apple-darwin (installed)
x86_64-apple-darwin
aarch64-apple-ios (installed)
aarch64-apple-ios-sim (installed)
aarch64-unknown-linux-ohos
$ scoop build --release --target x86_64-apple-darwin
error[E2201]: ~/.scoop/toolchains/0.0.0-dev.20261201-aarch64-apple-darwin/lib/x86_64-apple-darwin/scoop.core.slib: No such file or directory (os error 2)
$ scoop-install target add x86_64-apple-darwin
$ scoop build --release --target x86_64-apple-darwin
built target/x86_64-apple-darwin/release/dev.example/hello/hello (release)
$ file target/x86_64-apple-darwin/release/dev.example/hello/hello
target/x86_64-apple-darwin/release/dev.example/hello/hello: Mach-O 64-bit executable x86_64
$ ./target/x86_64-apple-darwin/release/dev.example/hello/hello
Hello, Scoop!
```

（`scoop-install target add` 下载目标平台的库，它的输出这里省略了。）

- 没有安装目标平台时，报错只说找不到 `scoop.core.slib`，并没有提示要安装目标。看到 `lib/<平台>/` 下的文件不存在，就用 `scoop-install target add` 安装。
- 能安装哪些目标取决于工具链运行的宿主平台，用 `scoop-install target list` 查看。上面的 Mac 可以为 macOS（两种处理器）、iOS 及其模拟器和 HarmonyOS 编译，不能为 Linux 和 Windows 编译。
- 输出放在 `target/<目标平台>/` 下，不同平台的产物互不覆盖。
- 第 28 章 `[[sources]]` 的 `when` 和第 29 章依赖上的 `when` 都按目标平台判断。
- `Cone.lock` 中会增加这个平台的记录（第 29 章）。
- 在 Apple Silicon 的 Mac 上，x86_64 的程序可以通过 Rosetta 直接运行，`scoop run --target x86_64-apple-darwin` 和 `scoop test --target x86_64-apple-darwin` 也能工作。其他平台的程序要复制到对应的机器上运行。
- iOS 和 HarmonyOS 的程序通常编译成 `native-app`，再由各自平台的宿主工程打包，这超出了本书的范围。

## 30.11　放进 CI

把前面的命令组合起来，就是一套 CI 检查：

```sh
scoop fmt --check --workspace
scoop test --workspace --release --locked
scoop doc --workspace --deny-doc-warnings --locked
```

- `--workspace` 也适用于不是 workspace 的单个 Cone，这时它选择的就是这个 Cone。
- `--locked` 保证使用提交的 `Cone.lock`（第 29 章）。`scoop test` 需要测试用途的记录，`Cone.lock` 中没有时会报 “no locked resolution for … / test / …”。在本机运行一次 `scoop test`（或 `scoop pm resolve --purpose test`）后提交 `Cone.lock` 即可。
- 编译需要下载依赖的源码，CI 机器要能访问依赖的 registry 和 Git 仓库。

用 GitHub Actions 时，配置大致如下。安装脚本的参数与 `scoop-install toolchain install` 相同，这里指定了工具链版本（应与项目的 `scoop-toolchain.toml` 一致，第 2 章），`--skip-docs` 跳过生成离线文档以节省时间：

```yaml
name: ci
on: [push, pull_request]

jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: 安装 Scoop
        run: |
          curl -fsSL https://scoop-lang.org/install.sh | SCOOP_NO_MODIFY_PATH=1 sh -s -- 0.0.0-dev.20261201 --skip-docs
          echo "$HOME/.scoop/bin" >> "$GITHUB_PATH"
      - run: scoop fmt --check --workspace
      - run: scoop test --workspace --release --locked
      - run: scoop doc --workspace --deny-doc-warnings --locked
```

这份配置没有在本书的 CI 中实际运行过，使用前请按自己的项目调整。需要注意平台：GitHub 的 `ubuntu-latest` 是 x86_64 的 Linux，工具链支持这个宿主，但 `Cone.lock` 中要有 `x86_64-unknown-linux-gnu` 的记录才能使用 `--locked`。如果团队成员都用 Mac 开发，这样的记录无法在本机生成（第 29 章），可以先去掉 `--locked` 在 Linux 上运行一次，或者在一台 Linux 机器上运行 `scoop pm resolve --target x86_64-unknown-linux-gnu` 和 `scoop pm resolve --target x86_64-unknown-linux-gnu --purpose test`，把更新后的 `Cone.lock` 提交上去。

## 从 Kotlin 过来：对照表

| Kotlin / JUnit / Gradle | Scoop |
| --- | --- |
| kotlin.test、JUnit | `scoop:scoop.test`，写在 `[test-dependencies]` 中 |
| `testImplementation(...)` | `[test-dependencies]` |
| `src/test/kotlin` | `tests/` |
| 顶层或任意类中的 `@Test fun` | 只能写在标了 `@Test` 的类中 |
| `@BeforeEach`、`@AfterEach` | `@BeforeTest`、`@AfterTest`；每个用例都创建新的实例 |
| `@BeforeAll`、`@AfterAll` | 没有对应物 |
| `@Disabled`、`@Ignore` | `@Ignore("原因")`，原因必须写 |
| `assertEquals(expected, actual, "message")` | `assertEquals(expected, actual, Some("message"))` |
| `assertFailsWith<E> { }`、`assertThrows<E> { }` | `assertFailsWith<E> { }`，返回异常 |
| `runTest { }`（kotlinx-coroutines-test） | 在用例中用 `eventLoop().run { }` |
| `gradle test --tests "*cart*"` | `scoop test --filter cart`，区分大小写的子串匹配 |
| `forkEvery`、`maxParallelForks` | `@Test(useProcess = true)`、`[test] isolate = true`；用例依次运行 |
| ktlint、ktfmt | `scoop fmt`，没有配置项 |
| KDoc + Dokka | 文档注释 + `scoop doc` |
| debug／release 构建类型 | 默认 debug，`--release` |

## 常见误用

- **把 `@Test` 函数写在文件顶层**：用例必须是 `@Test` 类中的方法。
- **断言消息直接写字符串**：消息是 `String?`，写 `Some("...")`。
- **把 `assertEquals` 的两个参数写反**：先期望值，后实际值，否则报告中的 `expected` 和 `actual` 也是反的。
- **让用例依赖执行顺序或共享状态**：每个用例都有新的实例，用 `@BeforeTest` 准备数据。
- **把用例写成 `suspend` 函数**：在用例中用 `eventLoop().run { }` 调用挂起函数。
- **在被测代码中 `catch (e: Throwable)`**：会把 `AssertionFailure` 也捕获掉。
- **把测试库写进 `[dependencies]`**：它会变成生产依赖；测试专用的库放在 `[test-dependencies]`。
- **在 CI 中使用拼错的 `--filter`**：没有选中任何用例时退出码仍然是 0。
- **调用 `exit` 或修改进程级状态的用例没有隔离**：它会影响同一进程中的其他用例，用 `useProcess = true`。
- **在 debug 构建中测量性能**：用 `--release`。
- **交叉编译前没有安装目标平台**：报错是找不到 `scoop.core.slib`，用 `scoop-install target add` 安装。
- **CI 的平台和开发机不同，`Cone.lock` 中却只有开发机平台的记录**：`--locked` 会失败。

## 小结

- 测试写在 `tests/` 中，依赖 `scoop.test`；用例是 `@Test` 类中的 `@Test` 方法，没有参数，返回 `Unit`，不能是 `suspend`。
- 每个用例创建一个新的测试类实例，依次执行构造、`@BeforeTest`、用例、`@AfterTest`；准备失败时跳过用例但仍然清理，清理的失败单独报告。
- 断言的消息是 `String?`；`assertEquals` 接受具有 `equals` 的类型，struct、enum、tuple 和 `Option` 都能直接比较；`assertFailsWith` 返回捕获的异常；`AssertionFailure` 不是 `Exception`。
- `scoop test` 只显示失败用例的输出；`--list`、`--filter`、`--ignored`、`--nocapture`、`--no-run` 控制运行哪些用例和怎样运行；`useProcess` 和 `[test] isolate` 让用例在单独的进程中运行。
- 测试源码和测试依赖不进入生产构建，测试依赖图单独锁定。
- `scoop fmt --check` 不修改文件，发现需要格式化或无法解析的文件时失败；风格没有配置项。
- `scoop doc` 生成离线的 API 文档网站，文档问题以 `W18xx` 警告报告，`--deny-doc-warnings` 让警告导致失败。
- 诊断是一棵树：主诊断、`note`、`cause` 和 `help`；`--message-format json` 在标准错误中输出 schema 2 的逐行 JSON，`notes` 递归保存附属信息。
- debug 和 release 的语义相同，区别在优化、调试信息、调用栈和符号；开发用 debug，测量和交付用 release。
- `--target` 交叉编译，目标平台要先用 `scoop-install target add` 安装；`Cone.lock` 按平台分别记录。

## 练习

1. 给 30.1 节的 `Cart` 增加一个 `remove(item: String)` 方法，先写测试：删除存在的商品、删除不存在的商品（应该抛出什么异常？）、删除后总价的变化。运行测试，看到它们失败，再实现这个方法。
2. 写一个测试，在 `@BeforeTest` 中创建一个临时目录（第 21 章的 `scoop.platform`），在 `@AfterTest` 中删除它。让其中一个用例故意失败，确认临时目录仍然被删除了。
3. 故意让 `@AfterTest` 抛出异常，同时让用例本身的断言失败，观察报告怎样同时呈现两次失败。
4. 用 `scoop check --message-format json` 检查一个有多处错误的文件，用 `jq` 统计每种编号出现的次数。
5. 为第 29 章 29.8 节的 workspace 写一份 CI 脚本：检查格式，运行全部成员的测试，生成文档并拒绝文档警告。在本机运行一遍，再故意弄乱一个文件的格式，确认脚本会失败。
6. 用 `--release` 和不加 `--release` 分别构建同一个程序，比较 `target/` 下两个可执行文件的大小。再给 release 构建加上 `--debug-info full` 和 `--keep-symbols`，大小又有什么变化？
