# 第 32 章　性能

前面各章在讲到具体的机制时，已经陆续提过性能：依赖追踪只更新读了变化的 State 的组件，虚拟列表只构建看得见的行，`drawLayer` 缓存绘制的结果，静止的窗口不画帧，后台任务只投递最新的进度。这一章把它们串起来，先讲怎样测量，再按“render、挂载、数据量、绘制、后台”的顺序，说明每一层的常见问题和办法。读完本章，你会知道：

- 怎样测量实际的帧率，怎样知道一个组件 render 了多少次；
- 为什么一个 State 装下所有数据，会让所有读者一起重新 render；
- 父组件重新 render 时，子组件为什么也跟着 render，怎样用 `InputComparison` 跳过；
- 不稳定的 key 为什么既丢状态又费时间；
- 数据量大、绘制贵、后台任务多的时候，分别该用什么手段；
- 静止的窗口应该是什么样子。

## 32.1　先测量

性能问题凭感觉判断，很容易改错地方。测量之前先确认两件事：

- **用 release 构建。** 本书的示例都用 `--release` 运行（第 2 章）；没有优化的构建和发布出去的程序不是一回事，用它测出的数字没有意义。
- **在真实的窗口中测。** 隐藏、被遮挡或最小化的窗口不画帧（第 23.8 节），测到的帧率是 0。

下面的程序有三组行，每行有一个 +1 按钮，文字中显示这一行的值和它被 render 的次数；底部的按钮开关一个转圈的 Spinner。保存为 `renders.scoop`：

```scoop
{{#include ../../examples/ch32/renders.scoop}}
```

用环境变量 `SCOOP_SURFACE_FPS=1` 运行：

```sh
SCOOP_SURFACE_FPS=1 scoop run renders.scoop --release
```

<img src="../images/ch32/renders.png" width="520" alt="三组行：Coarse row 0 到 2 显示 rendered 3×，Fine row 0 到 2 显示 rendered 3×，Skipping row 0 和 2 显示 rendered 1×，Skipping row 1 的值为 1、rendered 2×；底部是 Stop spinner 按钮和一个转圈的图标">

### 帧率报告

`main` 在创建窗口之前调用了 `configureFpsReportingFromEnvironment()`（`scoop.surface`），它读取 `SCOOP_SURFACE_FPS`；值为 `1` 时，每个窗口每秒向标准错误输出一行实际呈现的帧数。本书写作时，点 Start spinner 之后的输出是：

```text
scoop-surface-fps window=16544 start=503025.689039 end=503026.689058 frames=142 seconds=1.000018 fps=142.00
scoop-surface-fps window=16544 start=503026.689058 end=503027.689076 frames=144 seconds=1.000018 fps=144.00
```

这台机器的显示器是 144 Hz，转圈的动画每一次刷新都画了一帧。点 Stop spinner 之后，输出就停了：接下来的几秒钟里没有任何新的一行。**静止的窗口不画帧**，这正是我们想要的：没有动画、没有输入、没有状态变化时，帧率应该是 0，CPU 和 GPU 都在休息。如果一个“什么都没在动”的窗口持续地输出帧率，说明有什么东西在不停地请求重绘，比如一个永不结束的动画，或者在 `scene` 中写了 State。

几点说明：

- 帧数来自 Metal 的呈现回执，是系统实际显示出来的帧，不是程序“想要”画的帧。
- 窗口关闭时还会输出累计的 `presented_total` 等统计。
- **这个函数只在 macOS 上提供。** 示例因此只能在 macOS 上构建；跨平台的程序要把这一行放进只在 macOS 上编译的源码中（Cone.toml 中带平台条件的 `[[sources]]`）。
- 没有调用 `configureFpsReportingFromEnvironment()` 时，环境变量不起作用。

### 数一数 render 了多少次

帧率说明“画得够不够快”，render 的次数说明“做了多少不必要的工作”。示例的每一行在 `render()` 中给一个普通的字段加一，再把它显示出来。这是一个只用于调查的小技巧：计数器是普通的 `var`，不是 State，读写它不会引起新的更新。

要分析 CPU 时间花在哪里，用平台的性能分析工具，比如 macOS 的 Instruments，在 release 构建上采样。

## 32.2　减少重新 render

### 依赖的粒度

第 8 章说过，组件在 render 中读了哪些 State，就依赖哪些 State；只有它们变化时，这个组件才重新 render。示例的前两组正好对比了两种组织数据的方式：

- **Coarse**：`CoarseList` 用一个 `state<Array<Int>>` 装下所有的值。每一行读取 `list.values.value[index]`，读的是整个数组，所以每一行都依赖全部的值。
- **Fine**：`FineList` 给每一行一个自己的 `State<Int>`。每一行只读自己的那一个。

本书写作时，用自动化工具按下 Coarse row 0 的 +1，三个 Coarse 行的计数都从 2× 变为 3×，而只有第 0 行的值变了；按下 Fine row 0 的 +1，只有 Fine row 0 变为 3×，其他两行仍是 2×。

行数少的时候，多 render 几行无关紧要；一个几百行的表格，每改一个单元格就全部重新 render，就是明显的浪费了。几条建议：

- **会单独变化的数据，放进单独的 State。** 列表中每一项的勾选、计数、编辑状态，适合作为每一项自己的 State（第 10 章的 Store 示例中，每本书的进度就是单独的 State）。
- **整体替换的数据，用一个 State。** 比如一次加载进来、整体刷新的搜索结果，拆开反而麻烦。
- **在最需要的地方读取。** 只有一个子组件用到的 State，就让那个子组件去读，而不是在父组件中读出来再通过 Props 传下去。读的位置决定了谁会重新 render。
- **同一个回调中的多次写入只引起一次 render**（第 8 章）。不需要为了“少写几次”而手动合并。

### 父组件重新 render 时

示例启动后，每个 Coarse 和 Fine 行都显示 2×，而不是 1×：父组件 `RendersDemo` 在启动时 render 了两次（第二次是它读取的主题和显示偏好到达之后），**子组件跟着父组件一起 render**。点 Start spinner 也一样：父组件读了 `spinning`，它重新 render，Coarse 和 Fine 的六行都从 2× 变为 3×，尽管它们的 Props（行号）根本没有变。

这是 Scoop UI 有意的默认行为（第 4 章）：父组件产生新的子描述时，框架总是先替换子组件的 Props，再让它 render。不做自动比较，就不会因为“以为相等”而漏掉更新。

需要跳过时，给 `component(...)` 提供一个 `InputComparison<P>`，明确写出“新旧 Props 怎样算等价”。示例的第三组就是这样：

```scoop
// One shared rule instance: the framework skips a row only when both descriptions use it.
val sameIndex = InputComparison<Int> { before, after -> before == after }
```

```scoop
component(
    index,
    { props, mount -> FineRow(props, skipping, "Skipping", mount) },
    ViewKey.Text(f"skipping-${index}"),
    comparison = Some(sameIndex)
)
```

本书写作时，第三组的三行在启动后显示 1×：父组件的第二次 render 被跳过了。点 Start spinner，Coarse 和 Fine 行都变为 3×，Skipping 行保持不变；按下 Skipping row 1 的 +1，这一行照样变为 2×，因为它自己读的 State 变了。跳过只针对“父组件给的输入没变”，不会挡住组件自己的依赖。

使用 `InputComparison` 要注意：

- **同一个比较规则的实例。** 只有前后两次描述持有**同一个**规则实例，并且它判定等价，才会跳过。示例把它放在顶层的 `val` 中；如果在 render 中每次 `InputComparison { ... }` 新建一个，每次都是新的实例，永远不会跳过。
- **比较要覆盖 render 用到的全部输入。** 漏掉一个字段，那个字段变了也不会更新。
- **回调和 Binding 通常无法比较。** Props 中含有每次 render 都新建的 lambda 时，要么不比较它（并保证组件总是通过稳定的入口读取最新的 Props，第 9 章），要么干脆不跳过。
- **先测量，再优化。** 第 9 章说过，只有确认某个子组件的 render 确实是瓶颈时才使用它。多数情况下，调整依赖的粒度比加比较规则更简单、更不容易出错。

> **从其他框架过来**
>
> React 中父组件重新渲染，子组件默认也重新渲染，`memo` 让它在 Props 相等时跳过，这和 Scoop 一致；`InputComparison` 相当于 `memo` 的第二个参数 `arePropsEqual`。Jetpack Compose 会对“稳定”的参数自动跳过，Scoop 不做这种推断，要跳过就写出规则。

## 32.3　避免重新挂载

render 只是重新生成描述；**重新挂载**则要销毁旧的组件实例、创建新的实例，丢掉它的全部本地状态、焦点和动画，代价大得多。第 11 章讲过，框架按位置和 key 匹配新旧的子项，匹配不上就重新挂载。和性能有关的几种情况：

- **列表没有 key，或者用下标作 key。** 在列表头部插入一项，后面每一行都和“上一个位置”的旧行匹配，所有行的内容都变了；更糟的是，用错误的 key 会把旧行的状态串到新行上。用数据自己的稳定标识作 key，示例的每一行都用 `ViewKey.Text(f"coarse-${index}")` 这样的 key。
- **在两个分支之间切换时改变了结构。** `if (a) column { ... } else row { ... }` 每次切换都重新挂载整个子树。只是外观不同时，保持结构不变，改它的参数。
- **故意丢弃状态才换 key**（第 11.4 节）。换 key 是重置一块界面最直接的办法，但不要在每次 render 时都生成新的 key。

## 32.4　大量的数据

数据多到几千、几万行时，问题不再是 render 的次数，而是“构建和测量了多少东西”：

- **长列表用 `virtualList`**（第 17 章）。它只构建、测量看得见的行（加上少量预留），一亿行的列表也能流畅滚动，读屏器看到的也是分页的集合。
- **表格用 `dataTable`**（第 20 章），它只挂载看得见的行。更大的数据集可以参考第 26.6 节介绍的 scoop-grid，它在两个方向上都只构建看得见的部分，进度文档记录了十万行的表格以每秒 600 点滚动时约 60 帧每秒，高速滚动时 44 到 48 帧每秒，瓶颈在新行的布局、挂载和无障碍几何的发布。
- **特殊的布局自己写 `LazyElement`**（第 26.4 节），只测量和放置需要的条目，记得处理 `pinnedItems`。
- **派生的数据不要在 render 中重复计算。** 筛选、排序几万条数据，放在业务对象中，数据变化时算一次，结果存进 State；render 只读结果。

## 32.5　绘制

render 和布局之后，每一帧还要执行 `scene` 和 `draw`。大多数界面的绘制成本很低，下面几种情况值得注意：

- **持续的动画。** 每个正在运行的动画都让窗口每一次刷新都画一帧，示例的 Spinner 就让帧率达到了 144。动画结束后要真的结束：Spinner 用 `running = false` 停下，自己写的动画在完成时不再请求帧（第 23.8 节）。不需要动画的地方，比如加载完成之后的进度指示，要及时移除。
- **昂贵而少变的绘制。** 复杂的路径、大量的图形、自绘的图表，用 `drawLayer(key, bounds, revision)` 缓存（第 24.6 节）；内容变了才改变 `revision`。`cachedScene` 可以缓存整个子树的场景。
- **图片。** 图片解码一次、反复使用（第 20 章），不要在 render 或 draw 中解码。
- **文字。** 自绘的文字持有 `TextLayout`，只在文字或宽度变化时重新排版（第 24.5 节）。
- **背景效果。** 毛玻璃等背景效果（第 22 章、第 25.4 节）要读取背后已经画好的画面再处理，比普通的填充贵得多，面积越大越明显。
- **在绘制的过程中写 State。** 这会让每一帧都引起新的更新，窗口再也停不下来。在 `render()` 中写入会直接抛出异常（第 8.7 节），`scene` 和 `draw` 中也不要写；需要根据一帧的结果更新状态时，放在 `onFrameComplete` 中（第 23.9 节）。

## 32.6　后台任务

第 29 章已经详细讨论过，这里只列出与性能有关的要点：

- **耗时的工作不要放在 UI 线程上。** 回调中的同步计算或等待会直接卡住窗口；等待用协程，计算用后台线程。
- **进度不要投递得太频繁。** 按比例投递，或者用“最新值加至多一个排队通知”的信箱（第 29.2 节）；界面一侧再按时间节流，比如两次显示至少间隔 33 毫秒。
- **大块的结果一次交回。** 后台解析了一万条记录，一次投递整批结果，而不是投递一万次。
- **只保留需要的结果。** 被替换、被取消的任务，结果直接丢弃，不要再写进 State。

## 常见误用

- **用 debug 构建或者隐藏的窗口测性能。** 用 release 构建，在可见的窗口中测。
- **一个 State 装下所有可以单独变化的数据。** 任何一项变化，所有读者一起重新 render。
- **在父组件中读出 State，再通过 Props 传给每个子组件。** 父组件和所有子组件一起 render。让真正用到的子组件自己读。
- **在 `render()` 中新建 `InputComparison`。** 每次都是新的实例，永远不会跳过。放在顶层或者组件的字段中。
- **比较规则漏掉了某个输入。** 那个输入变了，界面却不更新。
- **用下标或每次新建的值作 key。** 子项被不必要地重新挂载，状态也可能串到别的行上。
- **长列表用 `column` 加 `for` 循环。** 几千行都被构建和测量。用 `virtualList`。
- **静止的窗口仍在持续地画帧。** 找出没有停下的动画，或者在 `scene` 中写 State 的地方。
- **在 render 中做大量的计算。** render 可能执行很多次，把计算移到数据变化的地方。

## 小结

- 先测量：release 构建、可见的窗口；macOS 上调用 `configureFpsReportingFromEnvironment()` 并设置 `SCOOP_SURFACE_FPS=1` 查看实际的帧率；临时的计数器可以统计 render 的次数。静止的窗口帧率应该是 0。
- 依赖的粒度决定谁会重新 render：可以单独变化的数据放进单独的 State，在最需要的地方读取。
- 父组件重新 render 时，子组件默认也 render；`InputComparison` 在 Props 等价时跳过，规则要共用同一个实例并覆盖全部输入，只在测量确认有必要时使用。
- 稳定的 key 避免不必要的重新挂载。
- 大量数据用 `virtualList`、虚拟表格或 `LazyElement`；派生的数据在数据变化时计算一次。
- 绘制：动画结束要真的停下，昂贵的绘制用 `drawLayer` 缓存，图片和文字排版不要重复做。
- 后台任务：不阻塞 UI 线程，投递有节制，过期的结果丢弃。

## 练习

1. 把 `renders.scoop` 中的 `rowCount` 改为 300，分别按 Coarse 和 Fine 的 +1，感受一下差别。这时用 `column` 放 900 行合适吗？应该怎样改？
2. 在示例中把 `sameIndex` 改成在 `RendersDemo.render()` 中创建，点 Start spinner，Skipping 行的计数会怎样变化？为什么？
3. 给 `FineRow` 的 Props 加上一个每次 render 都新建的回调，`InputComparison` 应该怎样写？如果只比较行号，会出什么问题？
4. 用 `SCOOP_SURFACE_FPS=1` 运行第 17 章的 `huge_list.scoop`，快速滚动时的帧率是多少？停下来之后呢？
5. 给 `renders.scoop` 加一个每秒更新一次的时钟（第 29 章的协程或第 23.8 节的 `createDeadline`），观察静止时的帧率变成了多少。
6. 第 29 章的 `primes.scoop` 每 1% 投递一次进度。把它改为每个数都投递一次，再用帧率报告和点击 `Clicks` 按钮的响应比较两者。
