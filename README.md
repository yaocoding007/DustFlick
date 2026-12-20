# DustFlick

**DustFlick（拂尘）** 是基于 [tw93/Mole](https://github.com/tw93/Mole) 的非官方 macOS 图形客户端。你可以在 SwiftUI 界面中查看系统状态、核对清理清单和管理磁盘空间。

DustFlick 的中文名是「拂尘」。**Dust** 意为灰尘，比喻 Mac 上日积月累的缓存、日志和构建产物。**Flick** 意为轻轻一弹。取这个名字，是希望整理 Mac 能像拂去桌上的灰尘一样轻松。

## 下载与安装

**[下载最新版 DustFlick.dmg](https://github.com/yaocoding007/DustFlick/releases/latest/download/DustFlick.dmg)**　·　[版本说明](https://github.com/yaocoding007/DustFlick/releases/latest)　·　[SHA-256 校验文件](https://github.com/yaocoding007/DustFlick/releases/latest/download/DustFlick.dmg.sha256)

适用于 **macOS 14 及以上**，同一份安装包支持 Apple Silicon 和 Intel Mac。打开 DMG，将 DustFlick 拖到「应用程序」文件夹，再从那里启动。

> 当前版本使用临时签名，未经 Apple 公证。macOS 可能会阻止首次启动。请确认下载来源，或按照下方步骤从源码构建。

<details>
<summary>如何核对下载文件</summary>

将安装包和校验文件保存到同一目录，在该目录打开终端，运行以下命令。成功时会显示 `DustFlick.dmg: OK`。

```bash
shasum -a 256 -c DustFlick.dmg.sha256
```

</details>

![DustFlick 浅色模式下的系统健康概览](docs/images/dashboard-day.png)

## 功能截图

以下截图由 SwiftUI 界面使用演示数据渲染。点击图片可查看大图。应用会跟随 macOS 切换浅色和深色外观。

### 监控与清理

| 系统健康概览 · 深色模式 | 深度清理 · 选择扫描范围 |
| --- | --- |
| ![健康分、处理器、内存、磁盘与进程](docs/images/dashboard-night.png) | ![常规扫描与扩展扫描](docs/images/clean.png) |
| **清理预览 · 核对路径与保护规则** | **磁盘分析 · 目录分布与大文件** |
| ![预计清理空间与逐项保护](docs/images/review.png) | ![分析目录使用情况并定位大文件](docs/images/analyze.png) |

### 应用与系统维护

| 智能卸载 · 应用与关联文件 | 开发产物 · 项目构建缓存 |
| --- | --- |
| ![选择应用并检查关联文件](docs/images/uninstall.png) | ![筛选并勾选开发项目中的构建产物](docs/images/purge.png) |
| **系统优化 · 维护任务预览** | **安装包清理 · 按文件夹查找** |
| ![预览系统维护任务](docs/images/optimize.png) | ![按文件夹筛选安装包](docs/images/installer.png) |
| **架构瘦身 · 通用应用评估** | **引擎与设置 · 权限与版本** |
| ![通用应用的架构和预计节省空间](docs/images/slim.png) | ![权限、引擎更新与偏好设置](docs/images/settings.png) |

### pack 缓存

按 `⌘0` 或在侧边栏打开「pack 缓存」，点击「开始扫描」。它与「开发产物」共用扫描目录，支持项目根目录及 `node_modules` 下的以下两类路径。

- `.cache/formula/default-development/`（开发环境）
- `.cache/formula/default-production/`（生产环境）

只列出 `.pack` 和 `.pack.old` 文件，例如 `2.pack` 和 `index.pack.old`。扫描会跳过 Git 仓库内部数据、符号链接和未完成的 `.pack_` 文件。查找项目时最多向下遍历 10 层，较深的项目可以单独添加。

清理前请先停止相关构建。按环境、项目或文件名筛选后，点击列表左上方的橙色「全选当前结果」按钮。按钮显示「已选数/结果数」，选满后可点「取消全选」。核对文件数和大小后，再点「移到废纸篓」。只处理当前可见且勾选的文件，保留依赖目录。扫描后发生变化的文件会跳过并提示重新扫描。

![按环境筛选 pack 缓存并批量移到废纸篓](docs/images/formula.png)

### 日常操作

| 快捷指令 · 搜索功能 | 终端抽屉 · 查看执行输出 |
| --- | --- |
| ![使用快捷指令切换模块](docs/images/commands.png) | ![实时查看 CLI 输出](docs/images/terminal.png) |

<details>
<summary>菜单栏速览与快捷入口</summary>

<img src="docs/images/menubar.png" alt="菜单栏中的健康分与快速入口" width="280">

</details>

## 主要功能

- **概览监控**　查看健康分、CPU、内存、磁盘和高占用进程。菜单栏可快速打开主要功能。
- **深度清理**　常规扫描检查用户日志、诊断报告、Chrome 和 Clang 缓存。扩展扫描可检查更多位置，系统缓存需另行勾选。修改保护规则或范围后需要重新扫描。
- **磁盘分析**　主动选择目录，查看空间分布和大文件。主目录扫描跳过下载、桌面、文稿、资源库和个人媒体库。移到废纸篓后，列表和空间统计会直接更新，并保留过滤条件。未完整扫描的目录会显示警告图标。移走整个目录前，需额外勾选确认，未扫描的内容也会一起移到废纸篓。
- **应用与文件管理**　查找应用关联文件、项目构建产物和遗留安装包，检测通用应用的架构与潜在节省空间。
- **系统优化与设置**　预览维护任务，管理 CLI 更新、隐私权限入口、保护规则、Touch ID 和操作日志。

> **清理前请核对范围。** 深度清理中的搜索和分类只影响显示。确认执行后，引擎会重新扫描整个选定范围，实际结果可能变化，部分文件可能被永久删除。

## 构建与启动

需要 macOS 14 或更高版本、Swift 6 工具链和 Python 3。首次打包会在缺少内置组件时下载上游 CLI。

```bash
git clone https://github.com/yaocoding007/DustFlick.git
cd DustFlick
bash scripts/build-app.sh release
open dist/DustFlick.app
```

如果旧版仍在运行，打包脚本会将新版放到 `dist/Next/DustFlick.app`，避免覆盖正在使用的可执行文件。退出旧版后再启动新版。

本地开发可单独准备内置组件并运行测试。

```bash
bash scripts/bundle-mole-cli.sh
python3 scripts/prepare-clean.py Resources/MoleCLI
swift test
swift run DustFlick
```

## 构建 DMG 与发布

**推送版本标签就会公开发布。** [构建工作流](.github/workflows/build.yml) 从标签读取应用版本号，自动生成发布说明并上传安装包。无需手动修改 `Info.plist`、上传 DMG 或更新 README 的最新版下载链接。

| 触发方式 | 结果 |
| --- | --- |
| 推送到 `main`、向 `main` 提交 PR 或手动运行 | 执行 Swift 测试，构建并验证 DMG，保存 `DustFlick-universal` 产物 14 天，跳过发布 |
| 推送 `v主版本.次版本.修订号` 标签 | 测试和打包通过后，校验 SHA-256，创建 GitHub Release 并上传 `DustFlick.dmg` 和 `DustFlick.dmg.sha256` |

### 发版流程

以下以 `v1.0.2` 为例。请在仓库根目录执行命令，并将示例版本替换为本次要发布的新版本。版本号使用三段数字，当前打包脚本不接受 `-beta` 或 `-rc.1` 等后缀。

**1. 确认待发布的提交。** 将改动合入 `main`，确认工作区干净、本地与远端的提交一致，并检查 [GitHub Actions](https://github.com/yaocoding007/DustFlick/actions/workflows/build.yml) 中这次提交的 `build` 已通过。

```bash
git switch main
git pull --ff-only origin main
git fetch origin --tags
git status -sb
git log -1 --oneline
git tag --sort=-version:refname | head -5
```

**2. 创建并推送标签。** 确认版本号尚未使用后，执行下面的命令。只推送本次发布的标签。

```bash
VERSION=1.0.2
git tag -a "v$VERSION" -m "DustFlick $VERSION" HEAD &&
  git push origin "refs/tags/v$VERSION"
```

**3. 核对发布结果。** 在 Actions 中打开对应标签的运行记录，确认 `build` 和 `release` 都成功。打开 [Releases](https://github.com/yaocoding007/DustFlick/releases)，确认新版本标为 `Latest`，并包含上述两个附件。可参考 [v1.0.0 的运行记录](https://github.com/yaocoding007/DustFlick/actions/runs/50565540478)。

**4. 验证用户下载入口。** 从 [下载与安装](#下载与安装) 下载 DMG 和校验文件，放入同一个空目录。在该目录执行以下命令，确认输出包含 `DustFlick.dmg: OK`，且镜像验证通过。打开镜像，检查其中的 `DustFlick.app` 和「应用程序」快捷方式。

```bash
shasum -a 256 -c DustFlick.dmg.sha256
hdiutil verify DustFlick.dmg
```

### 本地试打包

如需提前验证安装包，可在 Mac 上运行以下命令。版本号省略 `v` 前缀。此操作只生成本地文件，不会创建标签或发布 Release。

```bash
swift test
bash scripts/build-dmg.sh 1.0.2
(cd dist && shasum -a 256 -c DustFlick.dmg.sha256)
```

[打包脚本](scripts/build-dmg.sh) 校验固定版本的 Mole 下载文件，分别编译并合并两种架构，挂载镜像检查版本、签名和架构，最后将 DMG 和校验文件写入 `dist/`。

### 发版失败时

- **下载或构建临时失败**　查看失败步骤的日志。确认尚未创建 Release 后，在对应标签的原运行记录中重新运行失败的任务。手动启动新工作流只会构建。
- **需要修改代码或工作流**　将修复合入 `main`，验证通过后用新版本号重新发布，保留原标签指向的提交。
- **Release 已创建但附件不全**　从同一次运行的 `DustFlick-universal` 产物中取出安装包和校验文件，核对后补齐附件。避免混用不同构建生成的文件。

## 权限与引擎

- 切换页面不会自动扫描。安装包扫描只读取勾选的位置和下一层子目录。设置中的文件夹状态来自本次启动后的实际扫描结果。
- 常规使用无需开启完全磁盘访问权限。主动选择受保护的位置或使用扩展扫描时，macOS 可能请求授权。
- 非管理员清理使用固定版本的内置脚本，生成流程见 [prepare-clean.py](scripts/prepare-clean.py)。升级基线时需复核清理函数和范围。管理员扩展清理使用当前激活的 CLI。
- 打包优先使用 `CODE_SIGN_IDENTITY` 指定的签名身份，其次使用唯一可用的 Apple Development 身份。使用临时签名时，重新构建可能触发系统再次询问权限。

## 快捷键

| 快捷键 | 操作 |
| --- | --- |
| ⌘K | 打开快捷指令 |
| ⌘1 至 ⌘9 | 切换侧边栏功能 |
| ⌘L | 显示或隐藏 CLI 终端 |
| ⌘R | 刷新系统状态 |

## 项目来源与致谢

感谢 [Tw93](https://github.com/tw93) 创建并开源 [Mole](https://github.com/tw93/Mole)，也感谢[所有上游贡献者](https://github.com/tw93/Mole/graphs/contributors)持续维护清理规则、系统监控和命令行工具。

| 组成 | 来源与职责 |
| --- | --- |
| Mole CLI 和 Go 工具 | 来自 [Mole V1.77.0](https://github.com/tw93/Mole/tree/V1.77.0)，提供系统状态采集、清理规则和维护命令。 |
| macOS 图形界面 | 本项目实现侧边栏、概览图表、菜单栏、快捷指令、清理预览与确认流程。 |
| 扫描范围与文件操作 | 本项目增加按目录扫描、安装包筛选、应用残留查找及移到废纸篓等功能，并基于上游脚本生成限制扫描范围的清理入口。 |

本项目独立维护，与上游官方产品无隶属关系。上游 Mole 采用 [GPL-3.0](ThirdParty/Mole/LICENSE)，应用包中也附有该许可证。对外发布衍生版本前，请阅读上游的[许可说明](https://github.com/tw93/Mole/tree/V1.77.0#license)和[品牌使用说明](https://github.com/tw93/Mole/blob/V1.77.0/TRADEMARK.md)。

## 开源许可

DustFlick 采用 [GNU GPL v3.0](LICENSE) 开源。仓库提供桌面端源代码和构建脚本。构建时从上游获取 Mole CLI 与 Go 工具，保留上游许可证。
