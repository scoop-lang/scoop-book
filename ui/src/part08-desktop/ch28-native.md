# 第 28 章　原生桌面能力

Scoop UI 的控件都是自己画的，外观跟随主题，在各个平台上一致。但桌面应用还有一些东西不在窗口的画面里：屏幕顶部的菜单栏、系统的文件面板、托盘图标、Dock 上的数字角标、系统通知中心里的一条消息。这些必须交给操作系统去显示，Scoop 为它们提供了一组“原生”的包装。读完本章，你会知道：

- 为什么要先查询平台的能力，不支持时会发生什么；
- 怎样描述一份原生菜单，把它放到菜单栏、按钮和右键菜单上；
- 怎样去掉系统的标题栏、自己画一个，怎样进入和退出全屏；
- 工具窗口、原生模态窗口和系统文件面板怎样打开，结果怎样回来；
- 托盘图标怎样让程序在没有窗口时继续运行；
- 怎样设置 Dock 和任务栏上的角标、菜单和进度；
- 怎样发送系统通知，为什么它需要打包之后的应用。

这些包装分散在几个库中：

| 库 | 内容 |
| --- | --- |
| `scoop.ui.component` | 原生菜单、窗框、工具窗口、模态窗口、文件面板（只在桌面平台上编译） |
| `scoop.ui.component.tray` | 托盘图标，底层是 `scoop.tray` |
| `scoop.ui.component.desktop` | Dock 与任务栏、系统通知，底层是 `scoop.desktop` |

后两个是独立的库，不用托盘或通知的程序不会引入它们的依赖。

## 28.1　先查询能力

不同的平台、不同的窗口后端支持的能力不一样。比如 macOS 支持完全自绘的窗框，却不支持从窗口的内容区发起缩放，也不支持非矩形的原生窗口。**明确请求一项不支持的能力会抛出 `WindowException`**，而不是悄悄地忽略。所以用到这些能力之前，先查询：

```scoop
val caps = application.desktopCapabilities()
if (caps.frame.beginResize || caps.frame.resizeHitRegions) {
    // A windowResizeRegion can work on this platform.
}
```

`desktopCapabilities()` 是 `ActiveApplication` 的扩展函数，组件中通过 `scope.application.desktopCapabilities()` 调用。返回值按类别分组：

| 分组 | 内容举例 |
| --- | --- |
| `menus` | 应用菜单栏 `applicationMenuBar`、窗口菜单栏 `windowMenuBar`、弹出菜单 `popup` |
| `frame` | 自绘窗框 `client`、拖动 `beginMove`、缩放 `beginResize`、原生形状 `windowRegion`、阴影 `shadow` |
| `windows` | 工具窗口 `toolWindow`、置顶 `alwaysOnTop`、模态 `modal` |
| `positioning` | 窗口的全局位置、显示器的工作区 |
| `fileDialogs` | 打开、保存、选择目录，以及各个选项 |

能力为 true 也不代表请求一定成功：窗口的状态、桌面服务都可能让它失败，所以失败的回调同样要处理。

## 28.2　一个使用原生能力的编辑器

下面的 Notes 程序把本章的前半部分放进一个窗口：自绘的标题栏、全屏、原生的弹出菜单和右键菜单、文件面板、工具窗口，以及关闭前的确认窗口。它来自 Scoop 官网的教程，本书加上了全屏的切换，给标题栏加了背景，并修正了关闭工具窗口时也会弹出退出确认的问题（见 28.5 节）。保存为 `notes.scoop`：

```scoop
{{#include ../../examples/ch28/notes.scoop}}
```

```sh
scoop run notes.scoop --release
```

<img src="../images/ch28/notes.png" width="640" alt="自绘窗框的 Notes 窗口：顶部是浅灰色的自绘标题栏，左边是最小化、最大化、关闭三个按钮，然后是标题 Notes 和蓝色的 Actions 按钮；下面是一个白色的多行文本框，写着 Right-click here for a native context menu.，再下面是 Open… 和 Close… 两个按钮，以及一行 Ready">

窗口没有系统的标题栏，顶部是自绘的一行：窗口按钮、标题 Notes 和 Actions 按钮。macOS 上不支持从内容区发起缩放，所以示例末尾那行 Drag to resize 没有出现。

本书写作时，用自动化工具核对了下面这些行为：

- 点 Actions，弹出一个原生菜单，有 Keep on top、Enter Full Screen、Statistics… 三项，一条分隔线和 Edit 子菜单；
- 选 Statistics…，打开一个标题为 Statistics 的小窗口，系统把它报告为浮动窗口，显示 `43 characters`；把文本框的内容改为 `Hello from Scoop`，它随即变为 `16 characters`；再打开 Actions 菜单，Statistics… 变成了灰色；
- 选 Enter Full Screen，窗口进入全屏，标题栏中的三个窗口按钮不见了，菜单项变为 Exit Full Screen；选它退出全屏，窗口回到原来的位置和大小，按钮重新出现；
- 点 Open…，出现系统的打开面板，`Cone.toml` 这类文件是灰色的，不能选；取消，下面的文字变为 `Open cancelled`；再打开，选一个 `README.md`，文字变为 `Picked` 加上它的完整路径；
- 点 Close… 或者标题栏中的关闭按钮，确认窗口从 Notes 窗口的中央出现，背后的窗口变暗；选 Cancel，文字变为 `Close cancelled`；选 Quit，程序退出。

<img src="../images/ch28/notes-confirm.png" width="640" alt="确认窗口：Notes 窗口整体变暗，中央是一张浅灰色的圆角卡片，写着 Quit Notes? Unsaved text will be lost.，下面是 Quit 和 Cancel 两个蓝色按钮">

在文本框上点右键弹出同一个菜单。自动化工具无法向后台窗口发送真实的右键，本书写作时改用辅助功能的“显示菜单”动作（AXShowMenu）：`nativeContextMenu` 包住的正文在辅助功能树中是一个分组，带有这个动作，执行之后，同一个原生菜单在文本框下方弹出。拖动标题栏移动窗口、双击最大化需要真实的指针，没有核对。

下面几节分别解释其中的各个部分。

## 28.3　原生菜单

原生菜单由系统绘制，外观和键盘行为与其他应用一致。菜单的内容用 `nativeMenu { ... }` 描述，得到一个不可变的 `NativeMenuContent`。builder 提供六种条目：

| 条目 | 用途 |
| --- | --- |
| `item(key, label, onSelect) { ... }` | 普通动作，回调的参数是 `MenuActivation` |
| `role(key, label, MenuRole.X)` | 标准角色：`Quit`、`Minimize`、`Zoom`、`Undo`、`Redo`、`Cut`、`Copy`、`Paste`、`SelectAll`、`DeleteSelection` |
| `checkboxItem(key, label, binding, onCheckedChange)` | 勾选项，读写一个 `Binding<Boolean>` |
| `radioItem(key, label, value, binding)` | 单选项，选中时把 `value` 写入 `binding` |
| `submenu(key, label, content)` | 子菜单 |
| `separator(key)` | 分隔线 |

几条规则：

- **每个条目都要有明确的 key**，比如 `ViewKey.Text("copy")`，同一级中不能重复。原生菜单不接受按位置匹配的 `ViewKey.Position`。菜单内容变化时，框架靠 key 保留原生条目的身份。
- **条目的 builder 中可以设置 `enabled`、`shortcut` 和 `image`。** 快捷键是 `ShortcutChord`，`ShortcutModifiers(primary = true)` 就是 Primary。按工具链的菜单规范，原生菜单栏中的快捷键是真正的绑定：按键先交给菜单栏，命中了就不再交给窗口中的内容，同一棵菜单中的重复绑定会报错。这和第 18 章自绘菜单中“只是一个标签”的 `shortcut` 不同。本书没有用按键核对这一点（自动化工具无法向后台窗口发送按键）。
- **编辑角色作用于当前的焦点。** `Cut`、`Copy`、`Paste` 等角色不需要回调，它们作用于当前获得焦点的文本框，可用状态也随选区、只读状态和撤销历史自动更新。本书写作时，没有任何输入框获得焦点时打开 Edit 菜单，Undo 到 Select All 全是灰色的；macOS 还在名为 Edit 的菜单末尾自动加上了“自动填充”“开始听写”“表情与符号”几项。第 12 章说过，`runUiApplication` 启动的程序在 macOS 上没有编辑菜单，这里的 `editMenu()` 就是补上它的办法。
- **勾选项直接读写 Binding。** 示例中 Keep on top 绑定到组件的 `pinned` State，`onCheckedChange` 在值实际改变之后调用，这里用它设置窗口的层级。
- **菜单的文字、`enabled` 等在所属组件的 render 中求值**，读到的 State 同样登记依赖。Statistics… 的 `enabled = !view.tool.isOpen`，工具窗口打开后它自动变灰；全屏菜单项的文字随 `fullscreen` 变化。

同一份菜单内容可以交给四种包装：

| 包装 | 位置 | 说明 |
| --- | --- | --- |
| `nativeApplicationMenuBar(menu, key)` | 应用根的 `ApplicationContent` 中 | 应用默认的菜单栏，根条目必须都是 `submenu`（第 27.4 节） |
| `nativeWindowMenuBar(content, menu)` | 包住某个窗口的正文 | 这个窗口专用的菜单栏，覆盖应用默认的菜单 |
| `nativeMenuButton(text, menu)` | 普通的 View | 外观和键盘行为同按钮，点击时弹出原生菜单 |
| `nativeContextMenu(content, menu)` | 包住任意 View | 右键、菜单键或 Shift+F10 弹出，触摸屏上长按弹出；读屏器通过“显示菜单”动作打开 |

在 macOS 上，窗口专用的菜单栏在这个窗口获得焦点时替换屏幕顶部的菜单；在 Windows 和 Linux 上，它就是这个窗口自己的菜单栏。弹出菜单的打开和取消也可以由程序控制：在 builder 中设置 `handle = Some(NativePopupHandle())`，之后调用它的 `requestOpen()` 或 `cancel()`；`onClosed` 回调收到这一次菜单的结果。原生菜单的条目由系统的辅助功能接口发布，读屏器看到的是系统的菜单，示例在辅助功能树中读到的也正是这些条目。

**为什么要导入 `labelView`？** 在 `column { ... }` 等块中，`label(...)`、`textarea(...)` 是“追加一个子项”的成员函数，返回 `Unit`；而 `nativeContextMenu`、`windowResizeRegion` 需要一个 View 参数。示例在文件开头用 `import scoop.ui.component.textarea as textareaView` 给顶层函数起了别名，在块中就能得到 View 了（第 5.7 节）。

## 28.4　自绘窗框与全屏

### 窗框的三种模式

窗口的边框和标题栏由 `WindowFrame` 决定：

| 模式 | 效果 |
| --- | --- |
| `WindowFrame.System(WindowContentMode.Standard)` | 系统的标题栏和边框，内容在它的下方（默认） |
| `WindowFrame.System(WindowContentMode.Extended)` | 保留系统的窗口按钮，内容延伸到标题栏的区域 |
| `WindowFrame.Client` | 没有系统的标题栏，整个窗口由应用绘制 |

示例在创建窗口时设置 `frame = WindowFrame.Client`，又在根组件中用 `windowChrome(body) { ... }` 声明同样的模式。`windowChrome` 是窗口内容的根包装，每个窗口只能有一个，它负责：

- 把 `titleBar` 放在顶部，高度为 `titleBarHeight`，正文放在它的下方；`Extended` 模式下按系统按钮的实际位置留出空间；
- 运行中修改窗框：`frame` 等属性变化时更新原生窗口，切换模式不会重建正文；
- 可选的 `transparent`、`shadow`，以及下面的形状。

标题栏本身只是普通的 View，要让它能拖动窗口，用 `windowDragRegion(content)` 包住。拖动区域只处理“没有被子项消费”的输入：标题栏中的按钮、输入框照常工作，在空白处按下才开始移动窗口；双击默认切换最大化，右键在平台支持时弹出系统的窗口菜单。`windowControls()` 提供最小化、最大化（还原）、关闭三个按钮，外观跟随主题。它的关闭按钮调用 `window.requestClose()`，和系统的关闭按钮一样只产生 `CloseRequested`，所以示例的退出确认仍然生效。

自绘的标题栏要记得**给它一个背景**。示例的标题栏铺了 `palette.muted.background`；没有背景时，标题栏露出的是窗口的清除色，在 macOS 上是黑色，深色的窗口按钮和标题几乎看不见。官网原版的截图就是这样。

`windowResizeRegion(edge, content)` 把一块区域变成缩放的把手。macOS 不支持从内容区发起缩放（`beginResize` 和 `resizeHitRegions` 都是 false），所以示例先检查能力再添加它；`Client` 窗口在 macOS 上仍然可以从窗口的边缘缩放。

### 异形窗口

`windowChrome` 的三个形状属性彼此独立：

- `clip`：只裁剪本组件的绘制；
- `windowShape`：设置原生窗口的形状；
- `inputShape`：设置接收鼠标的区域。

形状是 `WindowChromeShape` 的 `Bounds`、`Rounded(radius)`、`Ellipse` 或 `Path(path)`。原生的形状需要平台支持（能力 `frame.windowRegion`、`frame.inputRegion`），macOS 上目前都不支持；但透明窗口加上视觉裁剪在各个平台上都能用。官网教程中有一个椭圆形窗口的片段：

```scoop
// Draw only inside the ellipse; the transparent window shows the desktop elsewhere.
return windowChrome(body) {
    frame = WindowFrame.Client
    transparent = Some(true)
    clip = Some(WindowChromeShape.Ellipse)
}
```

创建窗口时同样要在 `windowAttributes { ... }` 中设置 `frame = WindowFrame.Client` 和 `transparent = true`。这样椭圆之外是透明的，但在不支持 `inputShape` 的平台上，椭圆外透明的部分仍然会接收鼠标。本书没有为它编写示例，工具链附带的 `native-desktop` 示例演示了椭圆和圆角窗口。

### 全屏

普通的独立窗口用 `window.requestFullscreen(true)` 进入全屏，`requestFullscreen(false)` 退出。全屏使用窗口当前所在的显示器，退出后恢复原来的位置和大小。这两个函数是 `scoop.window` 中的扩展，`import scoop.window.*` 已经包含了它们。

请求是异步的：返回 `RequestStatus.Requested` 只表示请求已经提交，实际的状态要读 `window.isFullscreen`。示例在 `onMount` 中登记了 `scope.observeFrameMetrics { ... }`，它立即交付一次当前的窗框，之后每当窗框变化（包括进入和退出全屏）都再交付一次，回调中把 `isFullscreen` 写进 State，菜单项的文字和标题栏随之更新。

几条规则：

- **工具窗口和有父窗口的窗口返回 `RequestStatus.Unsupported`**，示例把它显示在状态行上。
- **窗口正被模态窗口阻塞时抛出 `WindowException`。** 在 macOS 上，进入或退出全屏的动画完成之前请求相反的状态，也会抛出 `WindowException`。所以按钮要等 `isFullscreen` 更新之后再切换，不要自己维护一个“我以为”的状态。
- **全屏期间隐藏拖动和窗口按钮。** 全屏的窗口没有可以拖动的地方，示例把 `windowDragRegion` 的 `enabled` 设为 `!isFullscreen`，并去掉了 `windowControls()`。

## 28.5　工具窗口、模态窗口与文件面板

这三类窗口都由**控制器**管理。控制器在组件的字段中创建，属于这个组件的 scope，组件卸载时自动关闭它拥有的窗口，迟到的回调也不再执行：

```scoop
val tool = scope.nativeToolWindowController()
val confirm = scope.nativeDialogController<Boolean>(DialogTarget.Owner(scope.nativeWindow))
```

它们的 `open(...)` 都返回 `Boolean`：已经有一个活动的请求或者组件已经卸载时返回 false，不会重复打开。`isOpen`、`isPending` 可以在 render 中读取，用来禁用按钮或菜单项。

### 工具窗口

`nativeToolWindowController()` 打开一个属于当前窗口的非模态窗口：它不阻塞父窗口，随父窗口最小化和恢复。`open(create, onClosed, attributes, appearance)` 的 `create` 为新窗口创建根组件。`appearance` 是 `RequireTool`（默认，平台不支持工具窗口的外观时报错）、`PreferTool`（不支持时使用普通的外观）或 `Normal`。示例的统计窗口直接读取主窗口的 `TextEditorState`，两个窗口自动同步，这和第 27 章多个窗口读取同一个业务对象是一样的。

**每个窗口的事件都经过同一个处理函数。** 官网的原版在 `CloseRequested` 中不分窗口地调用 `confirmClose()`。本书写作时发现，点统计窗口的关闭按钮，统计窗口关闭了，同时还弹出了 Quit Notes? 的确认窗口。工具窗口由控制器负责关闭，但它的 `CloseRequested` 仍然会送到应用的处理函数中。示例因此记下主窗口的 id，只在主窗口请求关闭时才询问：

```scoop
case Window(val id, WindowEvent.CloseRequested) ->
    if (main == Some(id)) editor?.confirmClose()
```

修改之后再关闭统计窗口，就不会弹出确认了。

### 模态窗口

`nativeDialogController<T>(target)` 打开一个返回类型为 `T` 的模态窗口：

- `target` 是 `DialogTarget.Owner(window)` 时只阻塞那个窗口，同一应用的其他窗口仍然可以操作；是 `DialogTarget.Application` 时阻塞整个应用。
- `create` 接收 `(NativeDialogResponse<T>, ComponentScope)`。对话框的内容调用 `reply.accept(value)` 或 `reply.cancel()` 结束。
- `onResult` 收到 `NativeDialogResult<T>`：`Accepted(value)`、`Cancelled(reason)` 或 `Failed(error)`。窗口的关闭按钮相当于取消。

在 macOS 上，`Owner` 模态默认显示为附着在父窗口上的 sheet：示例的确认窗口出现在 Notes 窗口的中央，背后的窗口变暗，系统报告的窗口位置正好在 Notes 的正中。和第 18 章同一窗口内的 `dialog` 相比，它是一个真正的原生窗口，适合退出确认这类要阻塞原生关闭流程的场合；普通的表单对话框用 `dialog` 就够了。

### 文件面板

最简单的方式是 `nativeOpenFileButton(text, target, onResult)` 和 `nativeSaveFileButton(...)`：它们就是普通的按钮，点击时打开系统的面板，面板打开期间按钮自动禁用。在 builder 中用 `options = OpenFileOptions(types = FileTypes.Extensions(["txt", "md"]))` 限制文件类型，用 `SaveFileOptions(suggestedName = ...)` 给出默认的文件名。

不想用按钮时，在组件中创建 `scope.fileDialogController()`，然后调用：

| 方法 | 结果的类型 |
| --- | --- |
| `openFile(target, onResult)` | `FileDialogResult<Path>` |
| `openFiles(target, onResult)` | `FileDialogResult<Array<Path>>` |
| `saveFile(target, onResult)` | `FileDialogResult<Path>` |
| `selectDirectory(target, onResult)` | `FileDialogResult<Path>` |

结果同样分为 `Accepted`、`Cancelled`、`Failed` 三种。`target` 必须明确地给出：`DialogTarget.Owner(window)` 附着在某个窗口上，`DialogTarget.Application` 不属于任何窗口，没有窗口的托盘应用也能用。路径是 `scoop.platform.fs.Path`，界面上用 `path.display()` 显示。

注意两点：

- **保存面板只选择路径**，不会创建或写入文件，写文件是应用自己的事。
- **选中的文件不等于读到的内容。** 读取一个大文件、解析它，都可能很慢，应该放到后台去做（第 29 章）。第 16 章的拖放也是一样。

## 28.6　托盘图标

托盘图标是 macOS 菜单栏右侧的状态项、Windows 通知区域的图标、Linux 的 StatusNotifierItem。下面的提醒程序关闭窗口之后仍然留在托盘中。它来自官网的教程，本书改用 `theme.read(scope)` 读取主题，并给窗口加了内边距。保存为 `tray.scoop`：

```scoop
{{#include ../../examples/ch28/tray.scoop}}
```

```sh
scoop run tray.scoop --release
```

<img src="../images/ch28/tray.png" width="360" alt="Reminders 窗口：Reminders sent: 1，Paused from the tray menu，下面是一个变灰的 Send reminder 按钮，最后一行是 Close this window: the app keeps running in the tray.">

启动后出现 Reminders 窗口，菜单栏的右侧多了一个实心圆点的图标，鼠标悬停时提示 `Reminders: 0`。本书写作时，用自动化工具核对了下面的过程：点 Send reminder，图标的提示变为 `Reminders: 1`；关闭窗口，进程仍在运行，只剩下托盘图标；打开托盘菜单，有 Show Window、Pause Reminders、Quit 三项，选 Pause Reminders，提示变为 `Reminders (paused)`；选 Show Window，窗口重新打开，按钮变灰，就是上图的样子；最后选 Quit，进程退出。

要点：

- **托盘是应用级的资源**，所以 `nativeTrayIcon(image, key) { ... }` 写在应用根的 `ApplicationContent` 中，和菜单栏并列。`tooltip`、`menu` 在 render 中求值，读取的 State 变化之后，托盘自动更新，**不需要任何窗口**。
- **图标是 `DesktopImage`**：给出逻辑尺寸（16 × 16）和一份或多份 RGBA 像素（这里是 32 × 32，供高分辨率的屏幕使用）。`template = true` 表示模板图像，macOS 只使用它的不透明度，按菜单栏的明暗自动着色。用 SVG 做图标时，`scoop.ui.component.desktop` 的 `SvgAsset.toDesktopImage(...)` 可以一次生成几种尺寸，生成之后复用，不要每帧转换。
- **`onActivated` 收到 `TrayActivation`。** 示例在主点击（`TrayActivationKind.Primary`）时打开窗口；设置了菜单时，平台可能直接弹出菜单，不报告主点击。
- **托盘应用要用 `LastWindowPolicy.KeepRunning`**，并提供明确的退出入口，这里是菜单中的 Quit。
- **重新打开窗口时，先看看窗口还在不在。** `showWindow` 在窗口存在时只请求焦点，不存在时才创建；`Destroyed` 时把记录清掉。

平台的差异：Linux 的托盘需要桌面提供 StatusNotifierItem 的宿主（有些桌面要安装扩展），菜单由宿主显示，所以程序化地弹出菜单（`NativeTrayHandle.requestMenu()`）不受支持；注册成功也不代表图标一定看得见，它可能被收进了溢出区。Wayland 下普通窗口不能定位到托盘图标的旁边。更完整的组合，包括查询托盘图标的位置、在图标旁边显示面板，见工具链附带的示例 `<Root>/src/scoop.ui.component/examples/native-desktop`。

## 28.7　Dock 与任务栏

macOS 的 Dock 和 Windows 的任务栏可以显示应用的状态：图标上的数字角标、右键菜单、任务栏按钮上的进度条。`scoop.ui.component.desktop` 把它们做成两种应用级的条目：

- `nativeDesktop(controller, key) { ... }` 描述**整个应用**的状态，每个控制器同一时刻只能有一个；
- `nativeDesktopWindow(controller, window, key) { ... }` 描述**某一个窗口**的状态。

它们需要一个 `NativeDesktopController`，在应用根的字段中用 `scope.desktopController()` 创建，随应用根关闭。

### 各个平台能做什么

这一部分的平台差异很大。下表来自工具链中 `scoop.desktop` 的说明：

| 属性 | 所在的条目 | macOS | Windows | Linux |
| --- | --- | --- | --- | --- |
| `icon` | 应用 | Dock 图标 | 没有对应的入口 | 没有对应的入口 |
| `badgeText` | 应用 | Dock 上的文字角标 | 没有对应的入口 | 没有对应的入口 |
| `dockMenu` | 应用 | Dock 的右键菜单 | 没有对应的入口 | 在打包配置中静态声明 |
| `jumpListTasks` | 应用 | 没有对应的入口 | Jump List 中的任务 | 同上 |
| `icon` | 窗口 | 最小化窗口的图标 | 窗口图标 | X11 的图标列表 |
| `overlayIcon`、`progress` | 窗口 | 没有对应的入口 | 任务栏按钮上的小图标和进度 | 没有对应的入口 |
| `miniwindowCaption` | 窗口 | 最小化窗口在 Dock 中的名字 | 没有对应的入口 | 没有对应的入口 |
| `thumbnailTooltip` | 窗口 | 没有对应的入口 | 任务栏预览的提示文字 | 没有对应的入口 |

**没有原生的入口时，什么也不会发生。** 底层的设置函数返回 `RequestStatus.Unsupported`，Scoop 不会自己画一个替代的进度条或角标。所以可以放心地把各个平台的属性都写上，再用 `controller.application.capabilities()` 查询应用级的能力（`badgeText`、`dockMenu`、`jumpListTasks` 等），决定界面上要不要提示用户。窗口的标题仍然用 `Window.setTitle` 设置；安装之后的显示名称和默认图标来自打包配置（第 33 章）。

### 一个收件箱

下面的程序模拟一个收件箱：点 Simulate New Message 收到一条消息，Dock 上的角标显示未读的数量，Dock 的右键菜单可以模拟新消息、全部标为已读，最小化之后，Dock 中的窗口显示未读的数量。它同时发送系统通知，这部分在下一节讲。因为系统通知需要打包，它是一个 Cone 项目（第 3 章），目录结构如下：

```text
inbox/
├── Cone.toml
├── Bundle.toml
└── src/
    ├── main.scoop
    ├── inbox.scoop
    ├── inbox_view.scoop
    └── desktop.scoop
```

`Cone.toml` 多了 `scoop.ui.component.desktop` 和 `scoop.desktop` 两个依赖，`[tool.bundle]` 指向打包配置：

```toml
{{#include ../../examples/ch28/inbox/Cone.toml}}
```

`inbox.scoop` 是业务对象，窗口、Dock 和通知都读它：

```scoop
{{#include ../../examples/ch28/inbox/src/inbox.scoop}}
```

`desktop.scoop` 是应用根，菜单栏、Dock 和通知都在这里：

```scoop
{{#include ../../examples/ch28/inbox/src/desktop.scoop}}
```

窗口 `inbox_view.scoop` 和入口 `main.scoop` 都很短：

```scoop
{{#include ../../examples/ch28/inbox/src/inbox_view.scoop}}
```

```scoop
{{#include ../../examples/ch28/inbox/src/main.scoop}}
```

先直接运行它：

```sh
scoop run inbox --release
```

<img src="../images/ch28/inbox.png" width="460" alt="Inbox 窗口：粗体标题 Unread messages: 3，下面是蓝色的 Simulate New Message 和白色的 Mark All as Read 按钮，然后是 Notified: message from Linus，最后一行灰色的小字 Dock badge: yes · Dock menu: yes · Jump List: no">

最后一行是 `capabilities()` 查到的结果：在 macOS 上，角标和 Dock 菜单可用，Jump List 不可用。本书写作时，点两次 Simulate New Message，用辅助功能接口读取 Dock 上这个应用的图标，角标是 `2`；打开它的 Dock 菜单，最上面是 Simulate New Message 和 Mark All as Read 两项，下面是系统自己的“选项”“显示所有窗口”“隐藏”“退出”等；选 Mark All as Read，窗口中的计数变为 0，角标消失。把窗口最小化，Dock 中这个窗口的名字是 `Inbox — 0 unread`，而不是窗口的标题 `Inbox`，这就是 `miniwindowCaption`。

几点说明：

- **应用根在窗口之后挂载。** `nativeDesktopWindow` 需要业务窗口，而 `inbox.window` 不是 State，应用根读不到它后来的变化，所以 `Inbox.event` 先创建窗口，再挂载应用根。
- **绑定不拥有窗口。** `nativeDesktopWindow` 卸载时只清除自己设置的桌面状态，业务窗口保持打开；业务窗口关闭时，绑定自动释放。
- **能力放进 State。** 窗口先于应用根挂载，第一次 render 时还没有能力的结果，所以应用根在 `onMount` 中把它写进 `inbox.capabilities`，窗口随之更新。

> **注意：角标与通知授权**
>
> macOS 用通知设置管理已注册通知的应用的图标角标：系统设置中这个应用的“标记应用程序图标”关闭时，`badgeText` 不会显示。`requestPermission` 同时请求提醒、声音和角标的权限，本书写作时，系统日志中的授权请求是 `[badge, sound, alert]`；打包后授权，再收到三条消息，Dock 上的角标显示 `3`。用户在授权提示中允许之后，也可以随时在系统设置中单独关掉角标，应用不应假定角标一定可见。

### 进度与 Jump List

Windows 的任务栏按钮可以显示进度，`progress` 是一个 `DesktopProgress`：

| 值 | 含义 |
| --- | --- |
| `DesktopProgress.None` | 不显示进度（默认） |
| `Indeterminate` | 不确定的进度，来回滚动 |
| `Normal(completed, total)` | 正常的进度，两个参数是 `ULong` |
| `Paused(completed, total)` | 暂停，通常显示为黄色 |
| `Error(completed, total)` | 出错，通常显示为红色 |

和 Dock 角标一样，把它写在 `nativeDesktopWindow` 的块中，绑定到一个 State，任务的进度变化时任务栏自动更新（后台任务的写法见第 29 章）。

Jump List 是 Windows 任务栏按钮右键菜单中的“任务”，选中一项会**启动一个新的进程**，带上指定的参数，即使应用当前没有运行：

```scoop
jumpListTasks =
    Some([JumpListTask("New document window", ["--new-document"], Some("Open a new document"))])
```

`None` 表示不发布，空数组 `[]` 表示明确清空。Jump List 是持久的配置，应用退出、组件卸载都不会删除已经发布的任务；它还要求设置了 `applicationId`。Linux 没有运行中修改的入口，同样的启动任务写在打包配置 `[bundle.linux]` 的 `actions` 中，由 `scoop bundle` 写进 desktop 文件。本书只在 macOS 上验证，进度和 Jump List 没有核对，写法参考了工具链的 `native-desktop` 示例。

## 28.8　系统通知

系统通知显示在系统的通知中心中：应用在后台、窗口被遮住甚至已经最小化，用户都能看到；点击通知还可以把应用带到前台，或者执行通知上的按钮。第 18 章的 Toast 是窗口内的通知，只在窗口可见时有意义；两者常常配合使用。

### 准备与授权

通知比其他原生能力多几个步骤：

1. **在 `Application` 创建之前调用 `prepareNotifications(applicationId)`。** 用户点击通知时，系统可能为此启动一个新的进程，这个入口要在事件循环开始之前准备好。它返回一个 `NotificationLaunch`，用 `use` 包住整个程序。
2. **应用标识要一致。** 传给 `prepareNotifications` 的标识、`applicationOptions` 的 `applicationId` 和打包配置的 `identifier` 必须相同，示例中都是 `dev.scoop.book.inbox`。
3. **在应用根中接管。** `scope.desktopController(Some(launch))` 打开通知中心，`desktop.notifications` 是一个 `NotificationCenter?`；再用 `scope.notificationController(center)` 得到这个 scope 自己的控制器，它的请求和订阅随 scope 卸载而关闭。
4. **先查询设置，需要时再请求授权。** `settings(callback)` 只查询，`requestPermission(callback)` 在系统需要授权时弹出询问。结果中的 `availability` 有五种：

| 值 | 含义 |
| --- | --- |
| `Available` | 可以发送 |
| `PermissionRequired` | 需要用户授权 |
| `Disabled` | 用户在系统设置中关闭了通知 |
| `NotConfigured` | 应用没有按要求打包或安装 |
| `ServiceUnavailable` | 系统的通知服务暂时不可用 |

示例启动时只查询，状态为 `PermissionRequired` 时才显示 Allow Notifications… 按钮，由用户决定要不要授权。不要在启动时直接弹出授权询问：用户还不知道这个应用为什么要发通知。

**macOS 要求打包之后的 `.app`。** 直接运行可执行文件时，示例显示 `Notifications need the packaged application.`，也就是 `NotConfigured`。用 `scoop bundle` 打包，再打开生成的应用（打包的详细说明见第 33 章）：

```sh
scoop bundle inbox --profile release
open "inbox/target/bundle/aarch64-apple-darwin/release/dev.scoop.book.inbox/app/Scoop Inbox.app"
```

Windows 要在打包配置中设置 `[bundle.windows] notifications = true`，并通过生成的安装程序安装，安装程序写入开始菜单快捷方式和激活所需的注册；运行时不会自己注册。Linux 使用当前会话的通知服务，进程退出之后就收不到通知上的点击了。

### 发送、替换与撤回

```scoop
center.post(id, NotificationContent(title, body, payload, sound, actions)) { result -> ... }
```

- **同一个 `NotificationId` 再次发送会替换前一条。** 示例总是用 `latest-message`，通知中心里只留最新的一条，而不是一串。
- **`payload` 是一段原样保留的字符串**，用户点击时随事件交回，用来找到对应的数据。
- **`actions` 是通知上的按钮**，每个有自己的 `NotificationActionId`。
- **回调中的 `Submitted` 只表示系统接受了请求。** 通知是否真的弹出横幅，取决于用户的设置、专注模式等，应用无法得知。
- **`withdraw(id, callback)` 撤回**一条已经发出的通知。关闭控制器只停止本地的回调，不会撤回系统中的通知。
- **只在明确的动作中发送**，不要在 render 中发送：render 可能执行任意多次。

`observe { event -> ... }` 接收后续的事件：`Activated(id, action, payload)` 是用户点击了通知（`action` 为 `None`）或者它上面的某个按钮，`Closed` 是通知被关闭，`Failed` 是之后的失败。示例在 `Activated` 中把窗口带到前台，点的是 Mark as Read 按钮时还会清空未读。

本书写作时，在打包之后的应用中点 Allow Notifications…，系统弹出了询问“Scoop Inbox”通知的提示，选“允许”之后，状态变为 `System notifications are on.`。点 Simulate New Message，状态变为 `Notified: message from Ada`；系统日志显示通知已经投递，再次发送时，同一 ID 的旧通知被移除、换成了新的一条；点 Mark All as Read，日志显示这条通知被撤回。当时系统处于专注模式，通知没有弹出横幅，直接进入了通知中心，这正是“`Submitted` 不代表显示”的例子。点击通知和通知上的按钮需要真实的操作，没有核对。

## 常见误用

- **不查询能力，直接请求。** 不支持的能力会抛出 `WindowException`。先查 `desktopCapabilities()`，Dock 与任务栏查 `capabilities()`。
- **原生菜单条目用 `ViewKey.Position`，或者同一级中 key 重复。** 原生菜单要求明确且唯一的 key。
- **在 `column` 块中直接写 `label(...)` 作为 `nativeContextMenu` 的参数。** 块中的 `label` 返回 `Unit`。用 `import ... as labelView` 引入顶层函数。
- **自绘的标题栏没有背景。** 露出黑色的清除色，窗口按钮看不见。
- **在全屏的动画完成之前切换回去。** macOS 上会抛出 `WindowException`。读 `isFullscreen`，用窗框变化的通知更新界面。
- **`CloseRequested` 不分窗口地处理。** 工具窗口、对话框的关闭请求也会到达，只对需要的窗口做出反应。
- **以为保存面板会写文件。** 它只给出路径。
- **托盘应用用了 `LastWindowPolicy.Exit`。** 关掉窗口，托盘也随之消失。用 `KeepRunning`，并提供 Quit。
- **以为没有原生入口的属性会有某种替代。** 角标、进度、Jump List 在不支持的平台上什么也不做。
- **在 `Application` 创建之后才调用 `prepareNotifications`，或者三处的应用标识不一致。** 通知的激活无法送达。
- **在 macOS 上直接运行可执行文件测试通知。** 结果总是 `NotConfigured`，要打包成 `.app`。
- **把 `Submitted` 当作“用户已经看到”。** 它只说明系统接受了请求。

## 小结

- 原生能力因平台而异：先用 `desktopCapabilities()` 查询，不支持的明确请求会抛出 `WindowException`。
- `nativeMenu { ... }` 描述菜单，条目需要明确的 key；同一份内容可以放进应用菜单栏、窗口菜单栏、菜单按钮和右键菜单。编辑角色作用于当前焦点，原生菜单栏的快捷键是真正的绑定。
- `WindowFrame.Client` 加 `windowChrome` 实现自绘窗框，`windowDragRegion` 让标题栏可以拖动，`windowControls()` 提供窗口按钮；`requestFullscreen` 是异步的请求，状态以 `isFullscreen` 为准。
- 工具窗口、模态窗口和文件面板由组件 scope 中的控制器管理；所有窗口的 `CloseRequested` 都经过同一个处理函数；保存面板只选择路径。
- `nativeTrayIcon` 是应用根中的条目，不需要窗口；托盘应用用 `KeepRunning` 并提供 Quit。
- `nativeDesktop` 描述应用的角标、Dock 菜单和 Jump List，`nativeDesktopWindow` 描述窗口的图标、进度和平台专用的文字；没有原生入口时什么也不做。
- 系统通知要在 `Application` 之前 `prepareNotifications`，标识与打包配置一致，macOS 上要运行打包后的 `.app`；先查询设置，在用户的动作中请求授权；同一 ID 替换，`Submitted` 不代表显示。

## 练习

1. 在 `notes.scoop` 中给 Actions 菜单加一个 Appearance 子菜单，用两个 `radioItem` 在 Light 和 Dark 之间切换，并让窗口的主题随之变化（第 21 章）。
2. 把 Open… 按钮换成 `scope.fileDialogController()` 的 `openFiles`，状态行显示选中了几个文件。
3. 给 `notes.scoop` 加一个 Save… 按钮，用 `nativeSaveFileButton` 选择路径，再把文本框的内容写进这个文件。写文件失败时怎样提示用户？
4. 在 `tray.scoop` 中，让托盘图标在暂停时换成一个空心的圆。提示：再生成一个 `DesktopImage`，在 render 中根据 State 选择。
5. 给 `inbox` 的 `nativeDesktopWindow` 加上 `progress`：每收到一条消息，进度前进 10%，满了之后归零。在 macOS 上运行，会发生什么？
6. 在 `inbox` 中，让通知的 `payload` 记下发件人，用户点击通知时在窗口中显示 `Opened message from …`。
7. 在 `inbox` 中，当窗口获得焦点时不再发送系统通知，改用第 18 章的 Toast。怎样知道窗口是否获得了焦点？
