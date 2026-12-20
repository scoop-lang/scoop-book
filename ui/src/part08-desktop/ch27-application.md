# 第 27 章　应用、窗口与应用根

到目前为止，每个示例都用 `runUiApplication(title, create)` 启动：一个窗口，关掉就退出。真正的桌面应用常常不止于此：可以同时打开几个文档窗口，菜单栏属于整个应用而不是某个窗口，关闭窗口之前要先问一句，退出之后还要收拾后台线程。这些都需要你自己写出 `runUiApplication` 替你做的那几步。读完本章，你会知道：

- `runUiApplication` 背后做了什么，什么时候需要自己写；
- `Application`、`ActiveApplication` 和 `UiHost` 各管什么，应用事件怎样到达你的代码；
- 怎样打开多个窗口，哪些状态所有窗口共享，哪些每个窗口各有一份；
- 为什么点击关闭按钮只是一个“请求”，应用在什么时候退出；
- 怎样在运行中修改某一个窗口的显示偏好，怎样登记在整个应用中有效的快捷键；
- 菜单栏这类不属于任何窗口的东西放在哪里；
- 一个窗口出了错，怎样不让整个程序跟着崩溃。

## 27.1　runUiApplication 做了什么

`runUiApplication` 是 `scoop.ui` 中一个很短的函数。用 `scoopup show` 可以看到当前工具链的根目录 `Root`。在本书使用的版本中，打开 `<Root>/src/scoop.ui/platform/desktop/application.scoop` 就能看到这个函数的完整实现。

```scoop
public fun <C: Component> runUiApplication(
    title: String,
    create: (ComponentScope) -> C,
    fonts: FontCollection? = None,
    preferences: UiPreferences = uiPreferences()
) {
    val application =
        Application(applicationOptions { this.lastWindowPolicy = LastWindowPolicy.Exit })
    UiHost(onRootError = { _, error -> throw error }) {
        host,
        active,
        event -> when (event) {
            case Resumed -> host.attach(
                active.createWindow(windowAttributes { this.title = title }),
                create,
                fonts,
                preferences
            )
            case Window(val id, WindowEvent.CloseRequested) -> active.requestExit()
            else -> {}
        }
    }.use { host -> application.run(host) }
}
```

一共四步：

1. **创建 `Application`**，选项是“最后一个窗口销毁之后退出”；
2. **创建 `UiHost`**，它的处理函数在应用启动的事件 `Resumed` 中新建一个窗口，再用 `host.attach(window, create)` 把根组件挂上去；
3. **用户点击窗口的关闭按钮时**（`CloseRequested`），请求退出整个应用；
4. **运行事件循环**：`application.run(host)` 一直运行到应用退出才返回，外面的 `use` 随后关闭宿主，卸载其中所有的界面。

只要需求超出了“一个窗口，关掉就退出”，就要自己写这几步：多个窗口、应用级的菜单栏、托盘图标、关闭前的确认、退出之后的清理、在运行中修改显示偏好、整个应用有效的快捷键，或者需要协程（第 29 章）。本章的示例就是这样一个程序。

## 27.2　Application、ActiveApplication 与 UiHost

这几步涉及三个对象：

| 对象 | 来自 | 职责 |
| --- | --- | --- |
| `Application` | `scoop.window` | 一个进程只能创建一个，负责运行系统的事件循环 |
| `ActiveApplication` | `scoop.window` | 事件循环运行期间才有，用来创建窗口、请求退出 |
| `UiHost` | `scoop.ui` | 接收应用事件，把组件树挂到窗口上，或者挂到应用本身上 |

**`Application`** 用 `Application(applicationOptions { ... })` 创建，常用的选项有两个：`lastWindowPolicy` 决定最后一个窗口销毁之后是退出（`LastWindowPolicy.Exit`）还是继续运行（`KeepRunning`，这是默认值）；`applicationId` 是应用的标识，系统通知等功能需要它（第 28 章）。创建第二个 `Application` 会抛出 `IllegalStateException`，事件循环也只能运行一次。`application.proxy()` 在 `run` 之前就可以调用，它返回一个可以在其他线程使用的“信箱”，第 29 章再介绍。

**`ActiveApplication`** 只在事件循环运行期间存在，每个应用事件都会带上它。`createWindow(attributes)` 创建一个原生窗口，`requestExit()` 开始有序地退出。它还有一些扩展函数，比如查询平台能力的 `desktopCapabilities()`、打开文件面板的 `openFile(...)`，第 28 章介绍。

**`UiHost`** 实现了 `ApplicationHandler`，所以可以直接交给 `application.run(host)`。它的构造函数有三个参数：

- `handler`：`(UiHost, ActiveApplication, ApplicationEvent) -> Unit`，所有的应用事件都经过它，包括每个窗口的事件；
- `onRootError` 和 `onApplicationError`：界面出错时调用，见 27.5 节。

宿主收到事件后，先把属于窗口的事件交给窗口中的界面，再调用你的 `handler`。指针、键盘、重绘这些事件，界面已经处理了，`handler` 中通常只关心少数几种：

| 事件 | 什么时候发生 |
| --- | --- |
| `Resumed` | 事件循环开始运行，从这时起才能创建窗口 |
| `Window(id, event)` | 编号为 `id` 的窗口发生了 `event`，比如 `WindowEvent.CloseRequested`（用户要求关闭）、`Destroyed`（窗口已经销毁）、`Focused(Boolean)`（获得或失去焦点） |
| `ExitRequested(reason)` | 用户或系统请求退出，比如选择了 Quit 菜单项；`reason` 是 `ExitReason.User` 或 `System` |
| `Exiting` | 应用正在退出 |
| `MonitorsChanged` | 显示器的连接或排列变化 |

此外还有 `Menu`、`PopupCompleted`、`ModalCompleted`、`FileDialogCompleted` 等原生资源的结果，控件库的包装（第 28 章）已经替你处理了，直接使用 `scoop.window` 时才需要关心。

**窗口。** `active.createWindow(windowAttributes { ... })` 返回一个 `Window`。常用的属性：

| 属性 | 默认值 | 说明 |
| --- | --- | --- |
| `title` | `"Scoop"` | 标题 |
| `size` | 800 × 600 | 内容区的逻辑尺寸，`LogicalSize(width, height)` |
| `visible` | `true` | 是否立即显示；先隐藏、挂好内容再显示，可以避免闪一下空白 |
| `resizable` | `true` | 用户能否改变大小；`constraints` 给出最小和最大尺寸 |
| `position` | 由系统决定 | 窗口在桌面上的位置 |
| `level` | `WindowLevel.Normal` | 叠放层级，`AlwaysOnTop` 置顶 |
| `frame`、`transparent` | 系统窗框 | 自绘窗框和透明窗口，第 28 章 |
| `relation`、`role` | 独立的普通窗口 | 从属窗口和工具窗口，第 28 章 |

创建之后，`setTitle`、`setVisible`、`requestFocus`、`requestSize`、`setWindowLevel` 等方法修改窗口，`isFocused`、`isVisible` 等属性读取它的状态。名字以 `request` 开头的方法返回 `RequestStatus`：`Requested` 只表示请求已经提交给系统，系统不一定照办，比如焦点请求不保证一定能拿到焦点，实际的结果要看之后的事件或属性。

## 27.3　多窗口：共享状态与各自的状态

下面的程序可以打开任意多个文档窗口。每个窗口显示两个计数：所有窗口共享的点击数，以及本窗口自己的点击数；每个窗口还可以单独调整文字的大小。它在 Scoop 官网教程的示例上增加了文字大小的调整和应用级的快捷键。保存为 `windows.scoop`：

```scoop
{{#include ../../examples/ch27/windows.scoop}}
```

```sh
scoop run windows.scoop --release
```

启动后出现 Document 1 窗口。点 New Window 打开 Document 2，在 Document 2 中点一次 Click，再点一次 A+。两个窗口是这样的：

<img src="../images/ch27/windows-1.png" width="400" alt="Document 1 窗口：Shared clicks: 2，Clicks in this window: 1，下面是 Click、New Window、Fail 三个按钮，以及 A−、Text size 100%、A+"> <img src="../images/ch27/windows-2.png" width="400" alt="Document 2 窗口：内容与 Document 1 相同，但文字明显更大，Shared clicks: 2，Clicks in this window: 1，Text size 125%">

两个窗口的 `Shared clicks` 都是 2，`Clicks in this window` 各是 1；Document 2 的文字放大到了 125%，Document 1 没有变化。菜单栏的 Window 菜单中有一项灰色的 `Open windows: 2`，它随窗口的数量变化。关闭所有窗口之后，程序退出。

本书写作时，这些都用自动化工具核对过：对按钮执行 `AXPress` 之后，两个窗口中的文字如上所述；打开 Window 菜单，读到的是一个禁用的 `Open windows: 2`；在应用菜单中选 New Window，出现了 Document 3；对最后一个窗口的关闭按钮执行 `AXPress`，进程随即退出。

这个程序的结构是本章的重点：

- **业务对象持有共享的状态。** `Workspace` 是一个普通的类，`clicks` 和 `windowCount` 是它的 State。每个窗口的根组件读取的是同一个 `workspace.clicks`，所以一处修改，所有的窗口都更新。这和第 10 章的业务 Store 是同一种做法，只是读取它的组件分布在不同的窗口中。
- **每个窗口自己的东西，各有一份。** `DocumentView` 的 `local` 是组件自己的 State，每个窗口的根组件各有一个。`Document` 是每个窗口对应的一个普通对象，保存窗口的编号、原生窗口、挂载得到的 `UiWindow` 和文字比例，`Workspace` 用它找到某个窗口。
- **在 `Resumed` 中创建窗口。** 窗口只能在事件循环开始运行之后创建。`active.createWindow(...)` 返回原生的 `Window`，`host.attach(window, create)` 在上面挂载组件，返回 `UiWindow?`（挂载失败时为 `None`，见 27.5 节）。同一个 `UiHost` 可以挂载任意多个窗口。新窗口不会自动错开位置，示例的几个窗口都叠在同一个地方，需要时用 `position` 指定。
- **关闭按钮只是一个请求。** 用户点击关闭按钮时，应用收到 `Window(id, WindowEvent.CloseRequested)`，窗口并不会自己消失。怎么做由应用决定：这里调用 `window.requestDestroy()` 销毁它；也可以先问用户（第 28 章），或者只是把它隐藏起来。原生窗口销毁时，挂在上面的界面自动卸载。
- **收到 `Destroyed` 之后再整理记录。** 销毁是异步完成的，最终会收到 `WindowEvent.Destroyed`，这时才把窗口从列表中移除。
- **退出的策略。** `lastWindowPolicy = LastWindowPolicy.Exit` 表示最后一个窗口真正销毁之后，事件循环结束。`Application()` 的默认值是 `KeepRunning`：所有的窗口都关闭之后程序仍然在运行，这适合托盘应用（第 28 章），但普通的应用忘了设置，就会留下一个看不见的进程。
- **Quit 菜单项。** `MenuRole.Quit` 是一个标准角色，它不调用你的回调，而是产生 `ApplicationEvent.ExitRequested`。应用在这里调用 `requestExit()`，也可以先弹出确认。本书写作时，在应用菜单中选 Quit，进程随即退出。

> **从其他框架过来**
>
> 在 Android 中，系统管理 Activity 的生命周期，应用一般不决定“什么时候退出”。桌面应用正好相反：进程的生死、窗口关闭后是否保留、退出前要不要确认，全都由应用自己决定。`Application` 和 `UiHost` 就是把这些决定交还给你的地方。

### 每个窗口自己的显示偏好

第 21 章讲过，`runUiApplication` 和 `host.attach` 都可以接收一组显示偏好的覆盖 `uiPreferences { ... }`，比如放大文字、打开高对比度。`attach` 返回的 `UiWindow` 有一个可以随时赋值的 `preferences` 属性，示例的 A+ 和 A− 按钮就是靠它调整文字大小的：

```scoop
ui.preferences =
    uiPreferences {
        textScaleFactor =
            if (scale == 1.0)
                None
            else
                Some(scale)
    }
```

几点规则：

- **每次赋值替换全部的覆盖。** 没有写的字段都是 `None`，表示跟随系统。要保留其他覆盖，用 `ui.preferences.copy { ... }` 在原有的值上修改。
- **只影响这一个窗口。** 偏好是挂在每个根上的，所以 Document 2 放大了，Document 1 不受影响。
- **组件用 `theme.read(scope)` 读取主题**，读到的是应用了这个窗口偏好之后的主题，文字大小、对比度随之变化（第 21.6 节）。
- **不能在 `render` 中赋值。** 和请求焦点一样，`preferences` 只能在事件回调等普通的代码中修改，在 `render`、`measure`、`scene`、`draw` 中修改会抛出异常。

### 整个应用的快捷键

第 14 章的 `ShortcutScope` 在一个窗口中登记快捷键。示例中放大、缩小文字的快捷键要在每个窗口中都有效，于是在 `Resumed` 中用 `host.shortcutScope(bindings)` 登记在宿主上：

```scoop
host.shortcutScope(
    shortcuts {
        binding(primaryKey("="), { workspace.zoomFocused(0.25) })
        binding(primaryKey("-"), { workspace.zoomFocused(-0.25) })
        binding(primaryKey("0"), { workspace.zoomFocused(0.0) })
    }
)
```

`shortcuts { binding(chord, action) }` 构造一组 `ShortcutBinding`，和第 14 章 `ShortcutScope` 使用的是同一种绑定。宿主的快捷键是最后的退路：一次按键先交给窗口中获得焦点的控件，再交给这个窗口中登记的 `ShortcutScope`，都没有处理，才轮到宿主的绑定；窗口中打开了模态弹层时，按键不会再落到宿主上。

回调不知道按键来自哪个窗口，所以 `zoomFocused` 查看每个窗口的 `window.isFocused`，只调整获得焦点的那一个。

`shortcutScope` 返回一个 `HostShortcutScope`，可以修改它的 `bindings` 和 `enabled`，也可以 `close()` 注销。每个 `UiHost` 同一时刻只有一组宿主快捷键；关闭某一个窗口不影响它，关闭宿主时它随之停用。在窗口创建之前就可以登记。

> **注意：** 本书写作时，快捷键没有用自动化工具核对：工具无法向后台窗口发送按键，按 ⌘= 之后文字大小没有变化。示例中的 A+、A− 按钮调用的是同一个 `setScale`，这部分是核对过的。

### 每个窗口自己的依赖

第 10 章用 `context(value) { ... }` 把业务 Store 交给组件。示例把主题来源装在最外层，`context(themes) { UiHost(...).use { ... } }`，所以所有的窗口都能查到它。不同的窗口需要不同的依赖时，把 `context` 装在 `attach` 的外面：

```scoop
context(documentStore) {
    host.attach(window, { scope -> DocumentView(scope) })
}
```

这样只有这个窗口中的组件能查到 `documentStore`。本书写作时用一个小程序验证过：只在 `attach` 外面安装的 Context，不仅根组件在构造时能查到，之后按下按钮才挂载的子组件也能查到。另一种做法是像示例这样，把 `Workspace` 和 `Document` 通过构造参数直接交给根组件，依赖关系一目了然。

## 27.4　应用根：ApplicationComponent

菜单栏不属于任何一个窗口：在 macOS 上它显示在屏幕的顶部，所有窗口都关闭了它也可能还在。这类属于整个应用的原生资源由**应用根**描述。

示例中的 `AppMenu` 继承 `ApplicationComponent`，用 `host.attachApplication(application) { scope -> AppMenu(this, scope) }` 挂载。它和普通的组件很像：

- **有 `render()`。** 读取 State 时同样登记依赖，State 变化之后重新 render。菜单项的文字 `Open windows: N` 就是这样随 `windowCount` 更新的。
- **有生命周期。** `onMount`、`onUnmount` 和 `scope`（`ApplicationScope`）的 `application`、`resource`、`onDispose` 都和普通组件的一样。

区别在于它没有窗口、布局和字体，`render()` 返回的不是 View，而是 `ApplicationContent`，其中列出若干应用级的条目：

| 条目 | 作用 | 来源 |
| --- | --- | --- |
| `nativeApplicationMenuBar(menu, key)` | 应用的菜单栏 | `scoop.ui.component`，第 28 章 |
| `nativeTrayIcon(image, key)` | 托盘图标 | `scoop.ui.component.tray`，第 28 章 |
| `nativeDesktop(controller, key)` | Dock 和任务栏 | `scoop.ui.component.desktop`，第 28 章 |
| `applicationElement(props, create, key)` | 自己编写的应用级资源 | `scoop.ui` |

每个 `UiHost` 至多挂载一个应用根，可以同时有任意多个窗口根。`attachApplication` 返回 `UiApplication?`，需要时调用它的 `close()`，只卸载应用根，窗口不受影响。

**菜单栏的平台差异。** macOS 只有一条屏幕顶部的全局菜单栏，菜单中的第一个子菜单作为“应用菜单”显示，它的标题是程序的名字，不是你写的 `File`。本书写作时，用 `scoop run` 运行的示例，菜单栏上是 windows（可执行文件的名字）和 Window 两项，New Window 和 Quit 在 windows 菜单中；打包成 `.app` 之后，这个名字来自打包配置（第 33 章）。所以在 macOS 上，把 Quit 放在第一个子菜单中符合习惯。Windows 和 Linux 没有全局的菜单栏，同一份应用菜单会附着到每个窗口上。

## 27.5　错误隔离：onRootError 与 onApplicationError

某个窗口的组件抛出异常时，要不要连带整个程序一起崩溃？`UiHost` 的两个参数决定这件事：

- `onRootError = { id, error -> ... }`：某个**窗口根**在挂载、render、事件回调等过程中失败时调用，参数是窗口的 id 和异常；
- `onApplicationError = { error -> ... }`：**应用根**（菜单、托盘）失败时调用。

框架先清理失败的根：卸载它的组件树，注销输入和资源，然后才调用处理函数。处理函数正常返回，其他窗口和应用根继续工作；处理函数重新抛出，整个 `UiHost` 关闭，异常从 `use` 中传出。两个参数的默认值都是重新抛出，所以不写的时候，任何一处界面的异常都会结束程序，`runUiApplication` 就是这样。

示例中每个窗口都有一个 Fail 按钮，它直接抛出异常。`onRootError` 打印一条消息，然后调用 `workspace.closeWindow(id)`：失败的只是界面，原生窗口还在，要由应用自己销毁它。本书写作时，打开三个窗口，对 Document 3 的 Fail 执行 `AXPress`：Document 3 关闭了，在 Document 1 中再点 Click，计数照常增加，程序退出时终端中有一行 `Window failed: demo failure`。

几点补充：

- **初次挂载就失败时**，`host.attach` 在处理函数返回之后得到 `None`。
- **不是所有失败都能隔离。** 宿主自身的事件处理、共享的渲染器或者错误处理函数本身失败时，仍然会关闭整个宿主。
- **`Throwable` 不一定是 `Exception`。** 示例的 `describe` 先判断类型，再读取 `message`。

## 常见误用

- **点关闭按钮，窗口没有反应。** `CloseRequested` 只是请求。在处理函数中调用 `window.requestDestroy()` 或 `requestExit()`，或者先打开确认窗口。
- **关掉所有的窗口之后，进程还在运行。** `Application()` 的默认值是 `LastWindowPolicy.KeepRunning`。普通应用设为 `Exit`；托盘应用要提供明确的 Quit。
- **Quit 菜单项或 ⌘Q 没有效果。** `MenuRole.Quit` 产生 `ExitRequested`，处理函数中要调用 `requestExit()`。
- **在 `main` 中、`run` 之前创建窗口。** 窗口只能在 `Resumed` 之后创建。
- **收到 `CloseRequested` 就把窗口从列表中删掉。** 销毁是异步的，等 `Destroyed` 再删；也不要在销毁之后继续使用这个 `Window`。
- **在 `render` 中给 `UiWindow.preferences` 赋值。** 会抛出异常。在回调中修改，组件用 `theme.read(scope)` 读到新的结果。
- **一个窗口出错，整个程序都退出了。** `onRootError` 默认重新抛出。提供处理函数，并销毁出错的窗口。
- **创建第二个 `Application`。** 一个进程只能有一个，事件循环也只能运行一次。

## 小结

- `runUiApplication` 等于：创建 `Application`（最后一个窗口销毁后退出），创建 `UiHost`，在 `Resumed` 中创建窗口并 `attach`，`CloseRequested` 时请求退出，`use` 包住 `run`。需求超出单窗口时，自己写这几步。
- `Application` 每个进程一个，运行事件循环；`ActiveApplication` 在运行期间创建窗口、请求退出；`UiHost` 接收应用事件，`attach` 挂载窗口根，`attachApplication` 挂载应用根。
- 多窗口共享的状态放在业务对象中，窗口自己的状态放在根组件或每个窗口的对象中。关闭按钮只是请求，`Destroyed` 之后再整理记录；`lastWindowPolicy` 决定最后一个窗口销毁之后是否退出。
- `UiWindow.preferences` 在运行中替换某个窗口的显示偏好；`host.shortcutScope` 登记整个应用的快捷键，它在控件和窗口的快捷键之后才生效。
- 应用根 `ApplicationComponent` 的 `render` 返回 `ApplicationContent`，描述菜单栏、托盘、Dock 等应用级资源，每个宿主至多一个。
- `onRootError` 和 `onApplicationError` 在清理失败的根之后调用；正常返回则其他部分继续工作，默认重新抛出。

## 练习

1. 修改 `windows.scoop`，让每个新窗口相对上一个向右下方错开 30 点。提示：`windowAttributes` 的 `position`，以及 `Window.desktopPosition`。
2. 去掉 `applicationOptions { lastWindowPolicy = LastWindowPolicy.Exit }`，关闭所有窗口之后会怎样？怎样才能让程序退出？
3. 在 Window 菜单中列出所有打开的窗口，选中一项时让那个窗口获得焦点。菜单项的 key 应该用什么？
4. 让 `CloseRequested` 不销毁窗口，而是隐藏它；再在菜单中加一项 Show Hidden Windows 把它们重新显示出来。这时 `LastWindowPolicy.Exit` 还会让程序退出吗？
5. 给 `DocumentView` 加一个 High contrast 复选框，打开时设置 `highContrast = Some(true)`，同时不丢失已经设置的文字比例。
6. 让 `AppMenu` 的 `render` 抛出异常（比如窗口数达到 3 时），观察 `onApplicationError` 被调用之后菜单栏和各个窗口的状态。
