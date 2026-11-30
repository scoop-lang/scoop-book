# 第 30 章　测试 UI

第 3 章已经给计数器写过测试：把状态和规则放进模型类，测试就不需要打开窗口。这一章沿着这个方向继续往下走：先说明怎样组织代码，让绝大多数行为都能这样测试；再在隐藏的原生窗口中测试组件的挂载、更新和卸载；然后等待一帧真实的绘制；最后从程序外部，通过系统的辅助功能接口驱动真实的窗口。读完本章，你会知道：

- 为什么业务类和薄薄的组件是可测试的 UI 的关键；
- `scoop.test` 的常用写法和 `scoop test` 的常用选项；
- 怎样在隐藏的窗口中确认组件挂载了、随状态更新了、卸载了；
- 为什么每个创建 `Application` 的测试要运行在独立的进程中；
- 等待真实的帧需要什么前提，怎样让这类测试在没有桌面的环境中跳过；
- 怎样用系统的辅助功能接口做端到端的冒烟测试。

## 30.1　先把逻辑放进业务类

UI 测试最省事的做法，是让大部分逻辑根本不需要窗口。`state(initial)` 创建的 State 是普通的对象，可以放在任何类中，在测试里直接创建、读写和断言（第 8 章）。所以建议这样组织代码：

- **业务规则写在普通的类中**，比如校验、增删、派生的文字，State 也放在这里；
- **组件的 render 只读取这些 State、组合控件**，回调只调用业务类的方法，不在回调中写规则。

这样，绝大多数行为都可以用几微秒的纯状态测试覆盖；只有“组件能不能正确挂载、是否随状态更新”这类问题才需要原生窗口。这也是测试没有公开的“模拟点击”也不要紧的原因：回调只是一行 `list.add("milk")`，测试直接调用同一个方法即可。

## 30.2　一个可测试的 Cone

本章的例子是一个购物清单，它来自 Scoop 官网的测试教程。测试库 `scoop.test` 要写进 `Cone.toml` 的 `[test-dependencies]`，测试代码放在 `tests/` 目录中，所以它是一个 Cone 项目：

```text
shopping/
├── Cone.toml
├── src/
│   ├── main.scoop
│   └── shopping.scoop
└── tests/
    ├── list.scoop
    └── window.scoop
```

`Cone.toml` 把正式代码的依赖放在 `[dependencies]` 中，只供测试使用的库放在 `[test-dependencies]` 中，它们不会进入正式构建的程序：

```toml
{{#include ../../examples/ch30/shopping/Cone.toml}}
```

`src/shopping.scoop` 包含业务类 `ShoppingList` 和组件 `ShoppingView`：

```scoop
{{#include ../../examples/ch30/shopping/src/shopping.scoop}}
```

`ShoppingList` 的规则：去掉首尾的空白，拒绝空项和重复项，最多 5 项；`summary` 是由 `items` 派生的文字。`ShoppingView` 只负责显示和转发点击。`src/main.scoop` 是普通的入口：

```scoop
{{#include ../../examples/ch30/shopping/src/main.scoop}}
```

在 Cone 目录的上一级运行 `scoop run shopping --release`，点 Add milk 之后：

<img src="../images/ch30/shopping.png" width="360" alt="购物清单窗口：第一行 1 item，第二行 • milk，下面是 Add milk、Add bread、Clear 三个按钮">

源码和测试的 `package` 必须是 Cone 的 group 或它的子包。这里 group 是 `example.app`，所以用 `package example.app.shopping`；测试文件使用同一个包，可以直接访问 `src` 中的声明。

## 30.3　纯状态测试

`tests/list.scoop` 直接测试 `ShoppingList`，不创建任何窗口：

```scoop
{{#include ../../examples/ch30/shopping/tests/list.scoop}}
```

```sh
scoop test shopping --release
```

`scoop test` 构建并运行 `tests/` 中的测试，参数是 Cone 目录，省略时使用当前目录的 `Cone.toml`。本书写作时，输出中的这一组是：

```text
shopping
  example.app.shopping.ShoppingListTests [passed]
    adding trims text and updates the summary (tests/list.scoop:9:5) passed (69000 ns)
    empty and duplicate items are rejected (tests/list.scoop:17:5) passed (2000 ns)
    the list stops at its limit (tests/list.scoop:25:5) passed (3000 ns)
    a binding writes through to the same state (tests/list.scoop:35:5) passed (1000 ns)
```

第 3 章介绍过 `@Test` 和断言，这里补充几点：

- **每个测试方法使用一个新的类实例。** 字段 `private val list = ShoppingList()` 在每个测试开始时都是空的，测试之间互不影响。需要公共的准备和收尾时，分别用 `@BeforeTest`、`@AfterTest` 标注方法；收尾在测试失败时也会执行。
- **断言**有 `assertEquals(expected, actual)`、`assertNotEquals`、`assertTrue`、`assertFalse`、`assertSame`（同一个引用）、`assertFailsWith<E> { ... }`（代码块应该抛出 `E` 类型的异常，返回捕获到的异常）和直接失败的 `fail(Some("message"))`。
- **最后一个测试说明 Binding 不保存副本。** 通过 `list.items.binding()` 写入，读到的仍然是同一个 State。控件的 Binding 参数也可以这样在测试中替代用户的操作。
- **常用选项**：`--filter <文字>` 只运行完整名称（含类名）包含这段文字的测试；`--list` 只列出测试；`--no-run` 只构建不运行；`@Ignore("原因")` 标注的测试默认跳过，`--ignored` 只运行它们。

## 30.4　在隐藏窗口中测试组件

纯状态测试回答不了这些问题：组件能不能正常挂载？render 是否真的读取了正确的 State，从而在数据变化之后更新？窗口关闭时组件是否卸载了？这需要真实的 `Application` 和 `UiHost`，但窗口不必显示出来。`tests/window.scoop`：

```scoop
{{#include ../../examples/ch30/shopping/tests/window.scoop}}
```

先看第一个测试 `a hidden window follows shared state`，它的思路是：

**隐藏的窗口照样更新。** 窗口用 `visible = false` 创建。隐藏的窗口不绘制，但挂载、render、State 的更新和卸载照常进行，不需要等待任何帧，所以这部分测试既快，又不依赖桌面的可见状态。本书写作时，它用时约 0.15 秒，断言 `acceptedFrames == 0` 也确认了始终没有画过一帧。

**用探针组件记录 render 的结果。** View 是不透明的描述，测试不能直接读取“界面上显示了什么”。`SummaryProbe` 是只在测试中使用的根组件：它在 render 中读取 `probe.list.summary`，把读到的值和 render 的次数记在普通的字段中，再把真正的 `ShoppingView` 作为子组件渲染出来。真实的组件因此也完整地挂载和更新了一遍。

**每一步是一次独立的投递。** 测试在 `Resumed` 中挂载窗口之后，用 `active.proxy().post { ... }` 安排第一步（第 29 章介绍过这个信箱）。修改 State 之后，框架会安排一次更新；随后投递的下一步排在这次更新之后执行，所以在下一步中就能断言 render 已经发生：第 0 步确认初次挂载 render 了一次、显示 `Nothing to buy`，然后调用 `list.add("milk")`；第 1 步确认 render 的次数变为 2、显示 `1 item`。在修改 State 的同一个回调中立即断言是不行的，那时更新还没有执行。

**不要让测试挂起。** 如果某一步因为程序的错误永远不会到来，事件循环会一直等下去。`created.createDeadline { ... }.schedule(...)` 登记了一个 10 秒的截止时间，到期时 `fail(...)` 让测试失败。回调中的断言失败会结束事件循环，测试报告会指出失败的断言和它所在的行。

**结束之后检查清理。** 最后一步调用 `requestExit()`。`Application.run` 返回之后，`UiHost.use` 关闭宿主，所有组件卸载。测试在 `run` 返回之后断言 `unmounts == 1`，确认 `onUnmount` 恰好执行了一次。

### 每个窗口测试一个进程

`Application` 每个进程只能创建、运行一次（第 27 章），而同一个 Cone 的测试默认运行在同一个进程中。官网的教程因此建议把所有需要窗口的检查集中在一个测试里。

现在有更好的办法：`@Test(useProcess = true)`。标注了它的测试方法，连同 `@BeforeTest` 和 `@AfterTest`，在一个新的进程中运行，两个方法分别得到两个进程；标在测试类上，则对类中的每个方法生效。示例的两个窗口测试都这样标注，各自创建自己的 `Application`。

本书写作时试过去掉 `useProcess`，第二个窗口测试失败了：

```text
    a shown window presents a frame (tests/window.scoop:26:5) failed (205000 ns)
      body at example.app:shopping:0.1.0/tests/window.scoop:26:5
      one Application per process
```

独立的进程有启动的开销，纯状态测试不需要它，只给创建 `Application` 的测试加上。

## 30.5　等待真实的帧

有时需要确认窗口真的画出来了，比如检查第一帧是否成功提交。第二个测试 `a shown window presents a frame` 在第 1 步之后调用 `window.setVisible(true)` 和 `requestFocus()` 显示窗口，然后等待第一帧：

- `FrameProbe` 是一个透传的自绘元素（第 23 章），它原样测量、放置唯一的子项；
- 它在 `scene` 中用 `context.onFrameComplete { frame -> ... }` 登记本帧完成之后的一次性通知（第 23.9 节），`frame.submission` 为 `Accepted` 表示这一帧已经被系统接受；
- 收到第一个 Accepted 帧之后，测试进入第 3 步，退出应用。

这类测试有几个前提：

- **需要真实的桌面会话。** 被遮挡、没有显示的窗口，以及锁屏或者没有显示器的会话，系统可能不为窗口安排绘制，测试就会等到截止时间后失败。示例给它加上了 `@Ignore("needs a visible desktop session")`，默认的 `scoop test` 跳过它，在有桌面的机器上用 `--ignored` 单独运行：

  ```sh
  scoop test shopping --release --ignored
  ```

  本书写作时，在 macOS 的桌面上，这个测试用时约 0.3 秒通过。

- **读回像素不在公开接口中。** 工具链自身的测试会读取窗口的像素、模拟点击和输入法，它们使用的是工具链源码中的内部测试辅助库（比如 `scoop.tests:surface-native`），这些库不随正式的库发布，接口也不保证稳定，应用不应该依赖它们。
- **没有公开的输入模拟。** 测试不能替用户“点击按钮”。这正是 30.1 节建议让回调保持简单的原因。需要真实的点击时，用下面 30.7 节的外部工具。

## 30.6　在 Linux 和 Windows 上运行窗口测试

**Linux**（GNU，x86_64）的 Wayland 和 X11 后端都使用 GTK 4 与 libadwaita，测试需要一个有效的显示会话。用环境变量 `SCOOP_WINDOW_BACKEND` 选择后端：

```sh
SCOOP_WINDOW_BACKEND=wayland scoop test shopping --release
SCOOP_WINDOW_BACKEND=x11 scoop test shopping --release
```

不设置时，存在 `WAYLAND_DISPLAY` 就使用 Wayland，否则使用 X11。所选的显示服务连接失败时直接报错，不会自动改用另一个。两个后端的行为有少量差异（比如 Wayland 不提供窗口的全局位置），涉及这些能力的测试应该在两个后端上各运行一次。

**Windows** 上，通过 SSH 等非交互的会话运行时无法创建原生的 `Application`。在这种环境中用 `sco test shopping --release --no-run` 只检查测试能否构建，在登录的桌面会话中再实际运行；也可以把窗口测试标注为 `@Ignore`，在桌面上用 `--ignored` 运行。

本节的内容来自官网教程，本书只在 macOS 上运行过这些测试。

## 30.7　从外部驱动真实的窗口

上面的测试都在程序内部进行。要确认“用户点了按钮之后界面真的变了”，还可以从程序外部，通过系统的辅助功能接口操作真实的窗口。Scoop UI 把控件的语义发布给系统（第 31 章），读屏器能看到的，自动化工具也能看到、能操作。本书各章的“本书写作时核对过”，大多就是这样做的。

在 macOS 上，最简单的工具是 AppleScript 的 System Events。下面的脚本启动购物清单，点几个按钮，检查第一行文字的变化。保存为 `smoke.sh`：

```sh
{{#include ../../examples/ch30/smoke.sh}}
```

```sh
scoop build shopping --release
./smoke.sh shopping/target/aarch64-apple-darwin/release/example.app/shopping/shopping
```

本书写作时的输出：

```text
ok: Nothing to buy
ok: 1 item
ok: 2 items
ok: Nothing to buy
smoke test passed
```

几点说明：

- **按名称找控件。** 按钮在辅助功能树中的名称就是它的文字，`button "Add milk"` 直接找到它；`click` 对它执行按下的动作（AXPress），和读屏器用户“激活”这个按钮是同一条路径。所以给图标按钮写一个好的名称（第 31 章），既帮助了读屏器用户，也让自动化测试更容易写。
- **结构来自控件的语义。** 示例的内容在窗口的第一个 group 中，文字是 static text，按钮是 button。结构会随界面改变，按名称查找比按位置查找稳定。
- **需要授权。** 运行脚本的终端要在“系统设置 › 隐私与安全性 › 辅助功能”中获得授权，第一次运行时系统会提示。
- **更新是异步的。** 点击之后等一小会儿再读，脚本中的 `sleep 0.3` 就是为此。等待真实绘制的场合，用轮询加上限，不要只靠固定的等待。
- **其他平台**有对应的接口：Windows 的 UI Automation（比如 PowerShell 的 `System.Windows.Automation`）和 Linux 的 AT-SPI（比如 Python 的 `pyatspi`）。本书没有在这两个平台上编写脚本。

这种测试有它的边界：工具无法向在后台、被遮挡的窗口发送按键，所以键盘操作、拖动、悬停要在前台由人或更完整的 GUI 自动化工具来验证。**截图能证明外观，操作之后的状态才能证明交互**：一张“按钮看起来是对的”的截图，不能说明点了它会发生什么。

## 常见误用

- **把规则写在回调里。** 测试无法替用户点击，只好去启动窗口。把规则放进业务类，回调只调用它。
- **源码或测试的 `package` 与 Cone 的 group 不符。** 报 `package … must equal Cone group …`。用 group 或它的子包。
- **`import scoop.test.*` 找不到。** `scoop:scoop.test` 没有写进 `[test-dependencies]`。
- **两个窗口测试，第二个报 `one Application per process`。** 给创建 `Application` 的测试加上 `@Test(useProcess = true)`。
- **修改 State 之后立即断言，render 的次数没有变。** 更新是异步安排的，在下一次 `proxy.post` 的步骤中再断言。
- **窗口测试一直不结束。** 某一步没有被安排，或者条件永远不满足。用 `createDeadline` 设一个截止时间。
- **等待帧的测试偶尔超时。** 窗口被遮挡、没有聚焦或者会话锁屏。在可见的桌面上运行，或者标注 `@Ignore`，用 `--ignored` 单独运行。
- **测试之间互相影响。** 不要在顶层对象中保存可变的状态；每个测试方法都会得到新的类实例，状态放在字段中。
- **用截图证明交互。** 截图只证明外观，交互要看操作之后的状态。

## 小结

- 业务规则和 State 放在普通类中，组件只读取和转发；绝大多数行为用不需要窗口的纯状态测试覆盖。
- `scoop test` 运行 `tests/` 中的测试；每个测试方法一个新实例；`--filter`、`--list`、`--no-run`、`--ignored` 是常用的选项。
- 隐藏的窗口照样挂载、render、更新和卸载；用探针组件记录 render 的结果，用 `proxy.post` 分步推进，用 `createDeadline` 防止挂起，在 `run` 返回之后检查卸载。
- 创建 `Application` 的测试标注 `@Test(useProcess = true)`，每个方法一个进程。
- 等待 Accepted 帧需要真实的桌面会话，用 `@Ignore` 加 `--ignored` 隔开。
- 系统的辅助功能接口可以从外部驱动真实的窗口，做端到端的冒烟测试；截图证明外观，操作之后的状态证明交互。

## 练习

1. 给 `ShoppingList` 加一个 `remove(name)` 方法，并为它写测试：删除不存在的项会怎样？删除之后 `summary` 是什么？
2. 在 `ShoppingView` 中给每一项加一个删除按钮。按 30.1 节的建议，回调应该写成什么样？
3. 在隐藏窗口测试中再加一步：调用 `list.clear()`，确认 render 的次数变为 3、显示 `Nothing to buy`。
4. 把 `a hidden window follows shared state` 中的 `assertEquals(2, renders)` 故意改成 3，运行测试，看失败报告指出了哪一行。
5. 写一个窗口测试，确认第 27 章 `windows.scoop` 中的 `Workspace` 在窗口销毁之后把 `windowCount` 减一。提示：`window.requestClose()` 会产生 `CloseRequested`；`Workspace.event` 可以直接作为测试中 `UiHost` 的处理函数。
6. 扩展 `smoke.sh`：添加 5 项之后，检查第 6 项不会被加入，再检查 Clear 按钮在清空之后变为不可用（`get enabled of button "Clear"`）。
