# 第 33 章　打包与分发

`scoop build` 得到的是一个可执行文件。要交给别人使用，还差几步：macOS 用户期待一个能拖进“应用程序”文件夹的 `.app`，有图标、有名字；Linux 用户期待一个能用包管理器安装的 deb 或 rpm；Windows 用户期待一个安装程序。程序用到的资源文件要放在固定的位置，程序还要能找到它们。`scoop bundle` 负责把这些组装起来。读完本章，你会知道：

- `scoop build` 的产物运行时依赖什么，为什么资源要单独打包；
- 程序怎样找到打包进去的资源，为什么不能依赖当前目录；
- `scoop bundle` 能生成哪些格式，怎样写打包配置；
- 应用的标识、名称、版本、图标和附加文件分别影响什么；
- macOS 和 Windows 上的签名；
- 发布之前要检查哪些事情。

## 33.1　产物与运行依赖

本章的例子是一个很小的程序：它读取一个随程序打包的文本文件，显示在窗口中，并说明这个文件是从哪里读到的。项目的结构如下：

```text
greeter/
├── Cone.toml
├── assets/
│   └── welcome.txt
├── packaging/
│   └── icon.png
└── src/
    ├── main.scoop
    └── resources.scoop
```

先看看 `scoop build` 的产物。本书写作时，在 Apple Silicon 的 Mac 上，release 构建的 `greeter` 约 20 MB。用 `otool -L` 查看它依赖的动态库，列出的只有系统自带的库和 framework：`AppKit`、`Metal`、`QuartzCore`、`CoreText`、`CoreGraphics`、`Foundation`、`UniformTypeIdentifiers`、`Carbon`，以及 `libSystem`、`libc++` 和 `libz`。Scoop 的运行时、Skia 和 UI 库都已经静态地链接进了这个文件。

各个平台上，程序运行时需要的东西：

| 平台 | 运行时由系统提供的部分 | 需要注意的地方 |
| --- | --- | --- |
| macOS | 系统 framework 和 dylib | 最低系统版本，见下文 |
| Linux GNU | GTK 4.18 以上、libadwaita 1.4 以上等系统库 | 目标发行版要满足实际二进制的要求，deb、rpm 中声明依赖 |
| Windows | 系统 DLL、UCRT | 使用 MSVC 版工具链时，VC 运行库由系统提供还是随应用部署，要在打包配置中明确选择 |

**最低系统版本。** macOS 的可执行文件记录了它能运行的最低系统版本。本书写作时，工具链的发行基线是 macOS 27.0.1，`greeter` 的 `LC_BUILD_VERSION` 中 `minos` 为 27.0.1，打包后的 `Info.plist` 中 `LSMinimumSystemVersion` 也是 27.0.1，更早的 macOS 无法运行它。按工具链的实现规范，可以在构建时用环境变量 `MACOSX_DEPLOYMENT_TARGET` 选择一个明确的版本；本书没有尝试更低的版本，它们还受预编译运行库的版本限制。

**资源不在可执行文件里。** 程序用到的文本、图片、字体、翻译文件，都是另外的文件，要随程序一起分发，并放在程序找得到的位置。这就是打包要解决的第一个问题。

### 程序怎样找到资源

资源的位置**不能依赖当前目录**。从 Finder 双击打开一个应用时，它的当前目录是根目录 `/`；从终端启动时，当前目录是终端所在的目录。两者都和程序的安装位置无关。正确的做法是从**可执行文件的实际位置**出发，按各个平台固定的布局去找。`src/resources.scoop`：

```scoop
{{#include ../../examples/ch33/greeter/src/resources.scoop}}
```

`scoop.platform.env.executablePath()` 通过各个系统的原生接口返回主程序的真实路径，不受 `argv[0]`、符号链接和当前目录的影响。三个平台的安装包中，资源相对于程序的位置是：

| 格式 | 程序的位置 | 资源的位置 |
| --- | --- | --- |
| macOS `.app` | `Contents/MacOS/<name>` | `Contents/Resources/` |
| Linux deb、rpm、AppImage | `usr/lib/<identifier>/bin/<name>` | `usr/share/<identifier>/` |
| Windows NSIS、MSI | `<安装目录>/<name>.exe` | `<安装目录>/resources/` |

`findResource` 依次尝试这三个位置，都找不到时，再尝试当前目录下的相对路径。最后这一步只是为了开发时方便：在 Cone 的目录中用 `scoop run` 运行，程序直接读取源码树中的 `assets/welcome.txt`。

`src/main.scoop` 读取文件，并显示它来自哪里：

```scoop
{{#include ../../examples/ch33/greeter/src/main.scoop}}
```

在 `greeter` 目录中运行 `scoop run --release`，窗口的第二行是 `Loaded from the source tree.`。

## 33.2　scoop bundle 概览

`scoop bundle` 是工具链中的一个子命令（Windows 上是 `sco bundle`）。在 Cone 的目录中运行：

```sh
scoop bundle .
```

它先调用 `scoop build` 构建程序（默认 release），再部署程序、资源和需要的动态库，生成平台的元数据和安装包，最后按配置签名。各个平台能生成的格式：

| 宿主 | 格式 | 内容 |
| --- | --- | --- |
| macOS | `app` | 应用包，包括 `Info.plist`、图标、资源和 codesign |
| Linux | `deb`、`rpm` | 安装包，包括元数据、desktop 文件、图标、依赖声明 |
| Linux | `appimage` | 自带私有依赖、可以直接运行的单个文件 |
| Windows | `nsis` | exe 安装程序，支持快捷方式、升级和卸载 |
| Windows | `msi` | Windows Installer 安装包，支持安装、修复、升级和卸载 |

几点说明：

- **只能在对应的系统上打包。** 本书写作时，在 macOS 上用 `--format deb` 打包，报 `format "deb" is unavailable for aarch64-apple-darwin`。要发布三个平台的安装包，就在三个平台上分别打包。
- **`--format` 选择格式**，可以写多次；省略时使用配置中当前平台的 `formats`。没有配置时，macOS 默认 `app`，Linux 默认 `deb`，Windows 默认 `nsis`。
- **产物的位置**是 `target/bundle/<target>/<profile>/<identifier>/<format>/`，`--output-dir` 可以替换前面的 `target/bundle`。
- **输入没有变化时直接复用。** 本书写作时，第二次运行 `scoop bundle .` 输出 `reused ... Scoop Greeter.app (app)`，没有重新打包和签名；`--force` 强制重新生成。
- **`--message-format json`** 在标准输出给出一行 JSON，包含格式、target、主程序、产物路径和 `"reused"` 等字段，适合在发布脚本中使用。
- **打包已经构建好的程序**：`scoop bundle --executable <程序> --target <target> --config <配置>`，不调用构建，配置必须是完整的。第 28 章打包通知示例时用的就是项目模式。

Flatpak、MSIX、DMG、PKG、macOS 的公证（notarization）和 Universal 应用都不在当前的范围内，本书写作时，`--format dmg` 同样报“不可用”。

## 33.3　打包配置

打包配置可以直接写在 `Cone.toml` 的 `[tool.bundle]` 中，也可以放在单独的文件里，`Cone.toml` 中只写 `[tool.bundle] config = "Bundle.toml"`（第 28 章的 inbox 就是这样）。普通的构建不读取这些配置，只有 `scoop bundle` 读取。本章的例子写在 `Cone.toml` 中：

```toml
{{#include ../../examples/ch33/greeter/Cone.toml}}
```

### 公共字段

| 字段 | 含义 |
| --- | --- |
| `identifier` | 必填，稳定的反向域名标识，比如 `dev.scoop.book.greeter`；它是 macOS 的 Bundle ID、Linux 的资源目录名、Windows 的安装身份，也是通知等功能使用的应用标识（第 28 章） |
| `name` | 安装后的程序名，默认是 Cone 的 `name`；要能作为一个文件名 |
| `display-name` | 给用户看的名称，可以有空格和 Unicode，默认等于 `name` |
| `version` | 版本，默认是 Cone 的 `version` |
| `description`、`license`、`repository` | 默认取自 Cone 的同名字段 |
| `publisher`、`homepage` | 发布者和网址；MSI 必须有 `publisher` |
| `icons` | 图标文件（PNG、ICNS、ICO），按格式选择或转换尺寸 |
| `files` | 附加的文件和目录，见下文 |
| `macos`、`linux`、`windows` | 各平台的格式选择、元数据、依赖和签名 |

`identifier` 和各个格式的升级标识要在应用的整个生命周期中保持不变：改了它，系统就会把新版本当作另一个应用。

本书写作时生成的 `Scoop Greeter.app` 中，`Info.plist` 的主要内容是：

```text
CFBundleDisplayName        Scoop Greeter
CFBundleExecutable         greeter
CFBundleIdentifier         dev.scoop.book.greeter
CFBundleName               greeter
CFBundleShortVersionString 1.0.0
CFBundleIconFile           AppIcon
LSMinimumSystemVersion     27.0.1
```

`.app` 的文件名和 Dock 中显示的名字来自 `display-name`；macOS 菜单栏上的应用菜单使用 `CFBundleName`，也就是 `name`（第 27.4 节），本书写作时那里显示的是 greeter。

### 图标

`icons` 列出图标文件，打包器按格式转换。示例的 `packaging/icon.png` 是一张 1024 × 1024 的 PNG：

<img src="../images/ch33/icon.png" width="128" alt="应用图标：蓝色渐变的圆角方块，中间是一个白色的圆环">

本书写作时，它在 `.app` 中被转换为 `Contents/Resources/AppIcon.icns`。图标放在 `packaging/` 而不是 `assets/` 中，是为了不让它作为资源再被复制一份。

### 附加文件

每一项 `[[tool.bundle.files]]` 有三个必填的字段 `from`、`to`、`kind`，以及可选的 `when`（比如 `when = { os = "darwin" }`，只在某个平台上包含）：

- `from` 是源文件或目录，相对于声明它的文件；目录的内容被复制到 `to` 中。
- `to` 是包内的相对路径，基准由 `kind` 决定。
- `kind` 是文件的类型：

| kind | `.app` 中的基准 | Linux 中的基准 | Windows 中的基准 |
| --- | --- | --- | --- |
| `resource` | `Contents/Resources/` | `usr/share/<identifier>/` | `resources/` |
| `executable` | `Contents/MacOS/` | `usr/lib/<identifier>/bin/` | 安装目录 |
| `library` | `Contents/Frameworks/` | `usr/lib/<identifier>/lib/` | 安装目录 |
| `framework` | `Contents/Frameworks/` | 不适用 | 不适用 |
| `file` | `.app` 的根 | 包的根 | 安装目录 |

示例把 `assets` 目录作为资源，放进 `assets`。打包之后，`Scoop Greeter.app` 的内容是：

```text
Scoop Greeter.app/
  Contents/
    Info.plist
    MacOS/greeter
    Resources/AppIcon.icns
    Resources/assets/welcome.txt
    _CodeSignature/CodeResources
```

许可证文本、字体、图片、翻译都用同样的方式加入。程序实际加载的私有动态库，打包器会顺着依赖关系找到并部署，修正加载路径；系统库保留为系统依赖。

### 运行打包后的应用

```sh
open "target/bundle/aarch64-apple-darwin/release/dev.scoop.book.greeter/app/Scoop Greeter.app"
```

<img src="../images/ch33/greeter.png" width="480" alt="Greeter 窗口：两行文字 Welcome to Greeter. 和 This text is a resource file, packaged next to the program.，下面一行灰色的 Loaded from the installed package.">

本书写作时，用 `open` 启动后，进程的当前目录是 `/`，窗口的第二行是 `Loaded from the installed package.`：文本是从 `.app` 的 `Contents/Resources` 中读到的。Dock 中这个应用的名字是 Scoop Greeter。

### 平台专属的配置

Linux 和 Windows 的配置写在各自的子表中，下面是常用的几项（本书没有在这两个平台上打包）：

- **`[tool.bundle.linux]`**：`categories` 是 desktop 文件的分类；`[tool.bundle.linux.deb]` 的 `maintainer`、`depends`，`[tool.bundle.linux.rpm]` 的 `requires`，声明 GTK 等系统依赖，包名要按目标发行版的实际包数据库确认；`[[tool.bundle.linux.actions]]` 是 desktop 文件中的启动任务（第 28.7 节）。
- **`[tool.bundle.windows]`**：`install-mode` 是 `per-user`（默认，装到当前用户的目录）或 `per-machine`；`vc-runtime` 是 `system` 或 `app-local`；`notifications = true` 让安装程序登记系统通知需要的信息（第 28.8 节）；`[tool.bundle.windows.msi]` 必须有稳定的 `upgrade-code`。Windows 程序的图标和版本信息要通过 `[windows].rc` 编进 exe，安装包的图标只用于快捷方式。
- **`[windows] subsystem = "gui"`** 不属于打包配置，它是构建的选项：Windows 上启动 GUI 程序时不附带控制台窗口（第 3 章）。

## 33.4　签名

### macOS

`[tool.bundle.macos.signing]` 的 `mode` 有三种：

- **`ad-hoc`**（默认）：本地签名，不需要证书。本书写作时，`codesign -dv` 显示 `Signature=adhoc`，`codesign --verify --deep --strict` 报告 `valid on disk` 和 `satisfies its Designated Requirement`。ad-hoc 签名足够在本机运行，但从网上下载的 ad-hoc 应用会被 Gatekeeper 拦下。
- **`identity`**：用指定的 Developer ID 证书签名，默认打开 hardened runtime 和可信时间戳，可以指定 `entitlements`：

  ```toml
  [tool.bundle.macos.signing]
  mode = "identity"
  identity = "Developer ID Application: Example Company (TEAMID)"
  entitlements = "packaging/App.entitlements"
  ```

  找不到证书或签名失败时直接报错，不会退回 ad-hoc。
- **`none`**：不签名，留给后续的流程处理。

打包器在所有文件部署、加载路径修改完成之后，从内到外依次签名：先签内层的库和 framework，最后签外层的 `.app`。

**公证不在 `scoop bundle` 中。** 向 macOS 用户公开分发的应用，还需要用 Developer ID 签名后提交 Apple 公证，再把公证结果装订到应用上（`xcrun notarytool` 和 `xcrun stapler`）。这一步目前要自己完成，本书没有演示。

### Windows

`[tool.bundle.windows.signing]` 用 Windows 证书存储中的证书（`certificate-thumbprint`）和时间戳服务（`timestamp-url`）做 Authenticode 签名，按正确的顺序依次签署程序、DLL、NSIS 的卸载程序和最终的安装包。按工具链的实施记录，签名的流程已经实现，但还没有用受信任的证书完成验收；本书也没有在 Windows 上验证。

### Linux

deb 和 rpm 的签名通常由发布它们的软件仓库完成，`scoop bundle` 不涉及。

## 33.5　发布前的检查清单

打出来的包能在自己的机器上运行，不代表能在用户的机器上运行。发布之前逐项检查：

**所有平台：**

1. **在干净的环境中安装和运行。** 最好是一台没有安装 Scoop 工具链的机器或虚拟机，确认程序不依赖开发环境中的库和路径。
2. **从不同的当前目录启动。** 双击启动、从终端的其他目录启动，资源都要读得到（本章的 `findResource` 就是为此）。
3. **检查元数据。** 名称、显示名称、版本、图标、发布者是否正确；版本号是否比上一个发布更高。
4. **检查最低系统版本**是否符合你打算支持的范围。
5. **升级和卸载。** 安装旧版本，再安装新版本，确认升级正常；卸载后不留下安装器拥有的文件，用户自己的数据保留。

**macOS：**

- `codesign --verify --deep --strict --verbose=2 <应用>` 通过；
- 公开分发时，用 Developer ID 签名并完成公证；
- 用到系统通知时，确认 `applicationId` 与 `identifier` 一致，并在 `.app` 中实际发送一次（第 28.8 节）。

**Linux：**

- 在选定的最低发行版上安装 deb 或 rpm，确认依赖声明完整、桌面环境的菜单中出现了应用和图标；
- AppImage 在没有安装 Scoop 的系统上直接运行；
- 分别在 Wayland 和 X11 会话中运行一次（第 30.6 节）。

**Windows：**

- 在登录的桌面会话中安装 NSIS 或 MSI，确认开始菜单的快捷方式和图标；
- 确认 VC 运行库的选择与目标机器相符；
- 用到通知时，通过安装程序安装后再测试（第 28.8 节）。

## 常见误用

- **用当前目录或 `argv[0]` 定位资源。** 双击启动时当前目录是 `/`。用 `executablePath()` 加上平台的固定布局。
- **把资源放进源码目录就以为会被打包。** 只有 `[[tool.bundle.files]]` 中列出的文件才会进入安装包。
- **改了 `identifier`。** 系统会把新版本当作另一个应用，通知、升级、用户设置都会断开。
- **在 macOS 上打 Linux 或 Windows 的包。** 只能在对应的系统上打包。
- **以为 ad-hoc 签名可以公开分发。** 下载的应用会被 Gatekeeper 拦下，要用 Developer ID 签名并公证。
- **以为最低系统版本由打包配置决定。** 它首先由构建决定，打包配置只能声明更高的版本。
- **只在开发机上测试安装包。** 开发机上有工具链和各种库，掩盖了缺失的依赖。在干净的环境中测试。
- **在 MSI 中每个版本换一个 `upgrade-code`。** 它必须保持不变，否则无法升级。

## 小结

- `scoop build` 的产物把 Scoop 运行时和 UI 库静态地链接在一起，只依赖系统库；资源文件要单独打包。
- 资源从 `executablePath()` 出发，按平台的固定布局查找：`.app` 的 `Contents/Resources`，Linux 的 `usr/share/<identifier>`，Windows 安装目录下的 `resources`。
- `scoop bundle` 在 macOS 上生成 `.app`，在 Linux 上生成 deb、rpm、AppImage，在 Windows 上生成 NSIS、MSI；只能在对应的系统上打包；输入不变时复用。
- 配置写在 `[tool.bundle]` 中或单独的文件里：`identifier` 稳定且唯一，`display-name` 给用户看，`icons` 自动转换，`files` 按 `kind` 放到平台的固定位置。
- macOS 默认 ad-hoc 签名，公开分发要用 Developer ID 签名并自行公证；Windows 可以配置 Authenticode 签名。
- 发布前在干净的环境中安装、从不同的目录启动、检查元数据、升级和卸载。

## 练习

1. 在 `greeter` 的 `assets` 中再放一张图片，用第 20 章的方法读出来显示在窗口中。打包后它在 `.app` 中的什么位置？
2. 把 `Cone.toml` 中的打包配置移到 `packaging/Bundle.toml`，只在 `Cone.toml` 中保留 `config`。注意 `from` 和 `icons` 的相对路径要怎样改？
3. 修改 `assets/welcome.txt` 的内容，再运行 `scoop bundle .`，这次是重新打包还是复用？`scoop build` 有没有重新编译？
4. 用 `scoop bundle . --message-format json` 打包，写一个脚本从输出中取出产物的路径，再用 `codesign --verify` 检查它。
5. 把第 28 章的 inbox 和本章的 greeter 放进同一个工作区（workspace），用 `-p` 分别打包它们。
6. 如果你有 Linux 或 Windows 的机器，为 `greeter` 生成 deb 或 NSIS 安装包，安装后检查资源是否读得到。
