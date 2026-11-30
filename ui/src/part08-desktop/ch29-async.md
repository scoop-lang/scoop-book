# 第 29 章　异步与后台任务

界面的所有工作，包括事件回调、render、State 的读写，都在同一个线程上进行，第 4 章称它为 UI 线程（文档中也叫 owner 线程）。回调中做了耗时的事，这个线程就腾不出手来处理输入和绘制，窗口会卡住。本章介绍两种把耗时的工作移出回调的办法，以及怎样把结果安全地送回界面。读完本章，你会知道：

- 哪些工作应该用协程，哪些应该放到后台线程；
- 后台线程怎样把进度和结果送回 UI 线程，为什么它不能直接写 State；
- 怎样取消一个后台任务，怎样让新任务替换旧任务，而不被旧任务迟到的结果干扰；
- 程序退出时，怎样确保后台线程已经停下；
- 怎样在 UI 线程上运行协程，怎样取消它；
- 怎样发起网络请求、显示下载进度。

## 29.1　UI 线程模型：等待用协程，计算用线程

耗时的工作分两类，处理办法不同：

| 类型 | 例子 | 办法 | 结果怎样回到界面 |
| --- | --- | --- | --- |
| **等待** | 网络请求、读写文件、定时 | asyncio 协程 | 协程挂起时不占用线程，恢复后仍在 UI 线程上执行，直接写 State |
| **计算** | 压缩、校验、解析大文件、统计 | 后台线程 | 后台线程不能访问 State、组件和窗口，结果经 `ApplicationProxy` 投递回 UI 线程再写 |

区分的关键是：工作的时间花在哪里。等待网络的几秒钟里，CPU 其实无事可做，协程在等待时让出线程，UI 线程照常处理输入和绘制；而计算一个大文件的摘要，CPU 一直在忙，放在任何一个协程中都会占住 UI 线程，必须换一个线程。

第 8 章说过，State 绑定创建它的线程。后台线程读写 State 会报错，这不是限制，而是保护：框架的依赖追踪、合并写入和一帧的管线都假定只有一个线程在修改界面的数据。

> **从其他框架过来**
>
> Kotlin 协程中常见的做法是 `withContext(Dispatchers.Default) { ... }` 切到后台计算，再切回 `Dispatchers.Main` 更新界面。Scoop 的协程总是运行在 UI 线程上，没有“切换调度器”这一步；计算密集的工作直接交给一个原生线程，结果用 `proxy.post` 投递回来，相当于手动的 `withContext(Main)`。

## 29.2　后台线程与进度

下面的程序在后台线程中统计两千万以内的素数。界面显示进度条，可以取消、重新开始，计算期间其他按钮照常响应；右下角的 Toast（第 18.6 节）显示任务的状态，任务结束后原地更新。它在官网教程示例的基础上加了 Toast，并修正了取消之后状态停在 `Cancelling…` 的问题（见后文）。保存为 `primes.scoop`：

```scoop
{{#include ../../examples/ch29/primes.scoop}}
```

```sh
scoop run primes.scoop --release
```

点 Start，文字变为 `Counting primes below 20000000…`，进度条开始前进，右下角出现一条带旋转图标的 `Counting primes…`：

<img src="../images/ch29/primes-running.png" width="560" alt="计算中的窗口：Counting primes below 20000000…，进度条走了约四分之三，下面是 Restart、Cancel、Clicks: 1 三个按钮，右下角是一条带加载图标的 Toast：Counting primes…">

几秒钟之后（本书写作时，在 Apple M 系列芯片上约 3 秒），最后显示 `Found 1270607 primes below 20000000.`，Toast 变为带对勾的 `Counting finished`：

<img src="../images/ch29/primes-done.png" width="560" alt="计算完成的窗口：Found 1270607 primes below 20000000.，进度条走满，Start 按钮可用，Cancel 变灰，右下角的 Toast 带对勾图标，标题 Counting finished，说明 Found 1270607 primes below 20000000.">

本书写作时，用自动化工具核对了这些行为：计算进行到 55% 时点 `Clicks: N`，计数照常增加；中途点 Cancel，进度条停在 21%，文字变为 `Cancelled.`，Toast 变为 `Counting cancelled`；计算中关掉 Toast，计算完成后不再出现新的 Toast。重新开始时旧进度不会再出现、计算中关闭窗口时程序立即退出，这两点需要在一秒之内完成操作，自动化工具来不及，没有核对。

示例中各部分的分工如下。

### 后台线程只做计算

`Thread.start { ... }`（`scoop.platform.concurrent`）在一个新的原生线程上运行代码块。块中只读写局部变量和 `task.cancelled`（一个 `AtomicBoolean`），从不碰 `model` 中的 State。需要通知界面时调用 `proxy.post { _ -> ... }`：块中的代码排进 UI 线程的队列，稍后在 UI 线程上执行，所以 `worker.progress(...)`、`worker.finish(...)` 可以安全地写 State。

**`ApplicationProxy` 在启动前取得。** `application.proxy()` 在调用 `run` 之前就可以使用，组件中也可以用 `scope.application.proxy()` 取得。`post` 返回 false 表示应用已经在退出，投递没有被接受；即使返回 true，退出时还没有执行的任务也可能被丢弃，所以必需的清理不能依赖投递。

### 取消是协作式的

`cancel()` 只是把 `cancelled` 设为 true，后台的循环每一步都检查它，看到之后尽快结束。线程不能被强行终止，所以计算的代码要在合适的位置检查取消标志：太稀疏，取消要等很久；太频繁（比如原子读取放在最内层的循环里），会拖慢计算。

### 新任务替换旧任务

重新开始时，旧线程可能还在运行，或者它投递的进度还在队列中。`progress` 和 `finish` 先用 `isCurrent(task)` 判断结果是否来自当前的任务，过期的结果直接丢弃。每个任务对象就是它自己的身份，`===` 比较的是引用，不需要额外的编号。

这里有一个容易出错的地方。官网原版的 `cancel()` 在设置取消标志之后立即执行 `current = None`。本书写作时发现，这样一来，后台线程看到标志、投递回来的 `finish` 被当作过期的结果丢掉了，界面一直停在 `Cancelling…`，永远不会变成 `Cancelled.`。示例改为：取消时任务仍然是“当前”的，直到它的 `finish` 送回来才清除；`start()` 创建新任务时，旧任务才变成过期的。

```scoop
// The task stays current until its finish arrives, so finish can report "Cancelled.".
fun cancel() {
    when (current) {
        case Some(val task) -> if (!task.cancelled.load(MemoryOrder.Acquire)) {
            ...
        }
        case None -> {}
    }
}
```

“过期”和“取消”是两件不同的事：被取消的任务仍然要汇报“我停下了”，被替换的任务则什么都不应该再说。

### Toast：先显示 Loading，再原地更新

第 18 章提到，Toast 常见的用法是先显示一条 `Loading`，任务完成后更新为 `Success` 或 `Error`。示例在 `start()` 中显示一条 `duration = None` 的 Loading 通知，把 `ToastId` 记在任务上；`finish` 和 `cancel` 调用 `settle`，用 `toasts.update(id, title) { ... }` 原地换成结果，并恢复 5 秒的自动关闭。

`update` 在通知已经被关闭时返回 false，什么也不做。所以用户在计算中关掉了 Toast，迟到的结果不会让它重新出现，这正是上面核对过的行为。Toast 的更新同样只能在 UI 线程上进行，示例是在投递回来的 `finish` 中调用的。

### 进度不要投递得太频繁

示例每完成 1% 投递一次，总共约 100 次。如果每处理一个元素就投递一次，队列会被大量的任务塞满，反而拖慢界面。State 的多次写入会合并到一帧中渲染，但投递本身的开销不会合并。

更好的做法是**只保留最新的一份进度，至多排一个待执行的通知**。工具链附带的下载示例（`<Root>/src/scoop.ui.component/examples/download`）的 `ChecksumMailbox` 就是这样做的：

- 后台线程调用 `publish(value)`：在锁中把 `latest` 换成新的值；如果已经有一个通知在排队，就不再投递；
- 排队的通知在 UI 线程上执行 `deliver()`：取出 `latest`，清除“已排队”的标记，交给回调；
- 取消时 `stop()` 清掉尚未交付的进度，已经排队的通知变成空操作。

这样无论后台线程报告得多频繁，UI 线程每一轮最多只处理一次进度，而且总是最新的那一份。界面一侧还可以再按时间节流，比如两次显示至少间隔 33 毫秒（示例中的 `ProgressCadence`）。

### 退出时回收线程

原生线程不会随窗口关闭而结束。`PrimeWorker` 实现了 `Closeable`，`main` 用 `PrimeWorker(...).use { ... }` 包住整个界面：`application.run` 返回之后，`close()` 设置所有任务的取消标志，再 `join()` 每一个线程，确保进程退出之前后台工作已经停下。任务正常结束时，`finish` 也会 `join()` 一次，这时线程已经执行到最后一行，等待几乎是瞬时的。

注意 `running` 和 `current` 是两份记录：`current` 只有一个，决定哪些结果有效；`running` 记下所有还没有回收的线程，包括被替换、被取消但还没有结束的线程，退出时一个都不能漏。

## 29.3　协程：在 UI 线程上等待

需要协程时，把 `application.run(host)` 换成 `application.runWithAsyncio(host)`。它来自 `scoop.window.asyncio`，另外需要依赖 `scoop.asyncio`。这样窗口的事件循环和 asyncio 的事件循环合为一个，在应用事件中可以取得两个对象：

- `currentApplicationScope()`：应用的协程作用域，用它的 `launch { ... }` 启动协程；应用退出时，其中没有完成的协程会被取消。
- `currentEventLoop()`：当前的 asyncio 事件循环，提供 `sleep(duration)` 等挂起操作。

下面的组件是一个倒计时：点 Start 10 s 从 10 秒开始倒数，再点一次重新开始，点 Stop 停下，每完成一次倒数，计数加一。保存为 `countdown.scoop`：

```scoop
{{#include ../../examples/ch29/countdown.scoop}}
```

```sh
scoop run countdown.scoop --release
```

<img src="../images/ch29/countdown.png" width="360" alt="倒计时窗口：粗体的 Remaining: 6s，下面是 Start 10 s 和 Stop 两个按钮，最后一行 Finished countdowns: 0">

要点：

- **协程运行在 UI 线程上。** `jobs.launch { ... }` 启动的协程在 `sleep` 处挂起，挂起期间 UI 线程照常工作；恢复之后仍在 UI 线程上，可以直接写 `seconds`。
- **在构造时取得事件循环。** `currentEventLoop()` 通过 Context 查找（第 10 章）。组件在 `Resumed` 事件中挂载，这时能查到它。示例在构造时取得一次，保存在字段中，这是第 10 章推荐的写法。
- **`launch` 返回 `Job`，`cancel()` 取消它。** 协程在下一个挂起点结束，这里是 `sleep`。重新开始之前先取消旧的 Job，就不会有两个倒计时同时运行；示例用 `scope.onDispose { stop() }` 在窗口关闭时取消还在运行的协程。
- **应用的作用域在 `Resumed` 中取得**，作为构造参数交给组件。

本书写作时，点 Start 10 s，四秒之后读到 `Remaining: 6s`；倒数中点 Stop，数字停在 7 秒，之后不再变化，完成计数也没有增加。为了确认取消的时机，本书还写了一个打印日志的版本：倒数到 6 时点 Start 10 s，日志显示旧的协程打印了 `cancelled`，没有执行到循环之后的 `finished.value += 1`，新的协程从 9 数到 0 后才打印 `finished`。

> **深入一点：协程和 createDeadline**
>
> 只是需要“过一会儿做某件事”时，不一定要引入 asyncio。第 23.8 节的 `scope.createDeadline { ... }` 创建一个定时回调，`schedule(time)` 安排时间，`cancel()` 取消，组件卸载时自动关闭，文字光标的闪烁就是这样实现的。协程的优势在于把“等待—处理—再等待”写成顺序的代码，并且能组合网络、文件等其他挂起操作。

## 29.4　网络请求与下载进度

HTTP 请求属于“等待”，用协程完成。下面的程序下载一个文件并显示进度，可以取消和重新开始。保存为 `fetch.scoop`：

```scoop
{{#include ../../examples/ch29/fetch.scoop}}
```

它从命令行参数读取下载地址，默认是 `http://127.0.0.1:8000/sample.bin`，文件保存到系统临时目录中的 `scoop-fetch.bin`：

```sh
scoop run fetch.scoop --release -- https://example.com/some-file.zip
```

<img src="../images/ch29/fetch-running.png" width="520" alt="下载窗口：第一行是地址 http://127.0.0.1:8000/sample.bin，下面是走了一部分的进度条和下载的字节数，然后是 Restart 和 Cancel 两个按钮，最后一行 Downloading…">

本书写作时，用一个本地的 HTTP 服务（以每秒约 8 MiB 的速度提供一个 40 MiB 的文件）核对：点 Download，进度条前进，下面的数字从 `22608 / 40960 KiB` 增加到 `40960 / 40960 KiB`，最后显示 `Saved 41943040 bytes to` 加上文件的路径；再下载一次，中途点 Cancel，数字停在 `5296 / 40960 KiB`，显示 `Cancelled.`，而临时目录中上一次下载的文件仍然完整，没有留下下载了一半的文件。

几点说明：

- **一个应用共用一个客户端。** `HttpClient.open(jobs)` 是挂起函数，要在协程中调用。示例在 `Resumed` 中启动一个协程，在 `coroutineScope { ... }` 中打开客户端，再创建窗口，最后用 `suspendCancellableCoroutine<Unit> { _ -> }` 一直挂起，让客户端保持打开，直到应用退出、作用域被取消，`useAsync` 才关闭它。这是工具链下载示例的写法；`HttpClient` 要求在所属作用域的正文结束之前关闭。
- **`download` 原子地提交。** `client.download(request, destination, options)` 先把响应写进一个临时文件，完整地下载之后才替换目标文件，`replaceExisting = true` 允许覆盖已有的文件。所以取消或失败不会破坏原来的文件，上面核对的正是这一点。
- **进度回调运行在 UI 线程上。** `onProgress` 收到 `HttpDownloadProgress`，`bytesWritten` 是已经写入的字节数，`totalBytes` 在服务器给出长度时才有值，否则是 `None`，界面显示“大小未知”，不要把它当作 0 来算百分比。回调中可以直接写 State。
- **用身份判断过期的结果。** 和 29.2 节一样，每次下载创建一个新的 `Attempt` 对象，`owns(attempt)` 判断回调是否来自当前的下载，旧下载迟到的进度和结果都被丢弃。
- **取消就是取消 Job。** 协程在挂起点收到 `CancellationException`，示例在 `catch` 中更新状态之后重新抛出它：吞掉取消异常会让作用域以为协程正常结束了。
- **其他失败**，比如连接被拒绝、服务器返回错误，进入第二个 `catch`，显示错误的消息。非 2xx 的响应在 `download` 中同样作为错误报告。

### 下载之后还要计算

下载完成后常常还要对文件做计算，比如校验 SHA-256，这又回到了 29.2 节的“计算”：交给后台线程。工具链的下载示例完整地演示了这种组合：下载用协程，进度在 UI 线程上更新；下载完成后启动一个校验线程，它在每个文件块之间检查取消，用 `ChecksumMailbox` 只投递最新的进度；界面分别显示 Downloading 和 Verifying 两个阶段，摘要算完才显示 Completed；组件卸载时取消下载和校验，应用退出之后再 `join` 尚未回收的线程。它需要网络或者本地的 HTTP 服务，运行方式见该目录的 README。

## 常见误用

- **在回调中做耗时的计算或者同步的等待。** 窗口会卡住。等待用协程，计算用后台线程。
- **后台线程读写 State。** State 只能在 UI 线程上访问，经 `proxy.post { ... }` 投递回去再写。
- **把 State、组件或窗口交给后台线程使用。** 后台线程只应该看到局部变量、不可变的输入和原子变量。
- **每处理一个元素就投递一次进度。** 队列被塞满，界面反而变慢。按比例投递，或者只保留最新的一份。
- **取消时立即清除“当前任务”。** 被取消的任务汇报“已取消”时会被当作过期的结果丢掉，界面停在中间状态。替换时才让旧任务过期。
- **重新开始之后进度条来回跳。** 旧任务的进度仍在投递，按任务的身份丢弃过期的结果。
- **程序退出时不管后台线程。** 在 `run` 返回之后取消并 `join()` 所有线程。
- **在 `catch` 中吞掉 `CancellationException`。** 处理完之后要重新抛出。
- **把未知的总长度当作 0。** `totalBytes` 是 `None` 时显示“大小未知”。
- **以为取消下载会留下半个文件，或者会破坏原来的文件。** `download` 完整之后才原子地提交。

## 小结

- 等待（网络、文件、定时）用协程，计算用后台线程；State 只能在 UI 线程上读写。
- 后台线程用 `Thread.start` 启动，经 `ApplicationProxy.post` 把进度和结果投递回 UI 线程；取消是协作式的，靠原子标志；新任务替换旧任务时，按任务的身份丢弃过期的结果，被取消的任务仍要汇报结果；退出时取消并 `join` 所有线程。
- 进度只需要最新的一份：按比例投递，或者用“最新值加至多一个排队通知”的信箱；Toast 可以先显示 Loading，再用 `update` 原地更新，关掉的 Toast 不会被迟到的结果唤醒。
- `runWithAsyncio` 合并窗口和 asyncio 的事件循环；`currentApplicationScope()` 启动协程，`currentEventLoop()` 提供 `sleep`；协程运行在 UI 线程上，`Job.cancel()` 在下一个挂起点结束它。
- `HttpClient.open` 在应用的协程作用域中打开一个共用的客户端；`download` 的进度回调运行在 UI 线程上，完整下载之后才原子地提交；取消时重新抛出 `CancellationException`。

## 练习

1. 在 `primes.scoop` 中把进度的投递改为“只保留最新一份”的信箱，比较改动前后在计算期间点击按钮的响应。
2. 给 `primes.scoop` 加一个输入框，让用户输入上限。输入的值在什么时候交给后台线程？为什么不能让后台线程直接读 `TextEditorState`？
3. 让 Toast 显示计算的百分比：每次 `progress` 时用 `toasts.update` 更新 Loading 通知的说明。用户关掉通知之后会怎样？
4. 把 `countdown.scoop` 改为同时运行多个独立的倒计时，每个都有自己的 Stop 按钮。`Job` 应该保存在哪里？
5. 在 `fetch.scoop` 中，下载完成后启动一个后台线程统计文件中值为 0 的字节数，把结果显示在窗口中。取消和重新开始时，要怎样处理这个线程？
6. 让 `fetch.scoop` 在服务器没有返回长度时显示一个不确定的进度条。提示：第 20 章的 `progress(None)`。
