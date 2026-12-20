# ClaySweep

**ClaySweep 是基于 [tw93/Mole](https://github.com/tw93/Mole) 的非官方 macOS 套壳应用。** 它用 SwiftUI 把 Mole 的命令行功能做成了图形界面，方便查看系统状态、核对清理清单和管理磁盘空间。

## 下载与安装

**[下载最新版 ClaySweep.dmg](https://github.com/yaocoding007/ClaySweep/releases/latest/download/ClaySweep.dmg)**　·　[版本说明](https://github.com/yaocoding007/ClaySweep/releases/latest)　·　[SHA-256 校验文件](https://github.com/yaocoding007/ClaySweep/releases/latest/download/ClaySweep.dmg.sha256)

适用于 **macOS 14 及以上**，同一份安装包支持 Apple Silicon 和 Intel Mac。打开 DMG，将 ClaySweep 拖到「应用程序」文件夹，再从那里启动。

> 当前版本使用临时签名，未经 Apple 公证。macOS 可能会阻止首次启动。请确认下载来源，或按照下方步骤从源码构建。

<details>
<summary>如何核对下载文件</summary>

将安装包和校验文件保存到同一目录，在该目录打开终端，运行以下命令。成功时会显示 `ClaySweep.dmg: OK`。

```bash
shasum -a 256 -c ClaySweep.dmg.sha256
```

</details>

![ClaySweep 浅色模式下的系统健康概览](docs/images/dashboard-day.png)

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
- **磁盘分析**　主动选择目录，查看空间分布和大文件。主目录扫描跳过下载、桌面、文稿、资源库和个人媒体库。未完整统计的目录无法直接从分析页移到废纸篓。
- **应用与文件管理**　查找应用关联文件、项目构建产物和遗留安装包，检测通用应用的架构与潜在节省空间。
- **系统优化与设置**　预览维护任务，管理 CLI 更新、隐私权限入口、保护规则、Touch ID 和操作日志。

> **清理前请核对范围。** 深度清理中的搜索和分类只影响显示。确认执行后，引擎会重新扫描整个选定范围，实际结果可能变化，部分文件可能被永久删除。

## 构建与启动

需要 macOS 14 或更高版本、Swift 6 工具链和 Python 3。首次打包会在缺少内置组件时下载上游 CLI。

```bash
git clone https://github.com/yaocoding007/ClaySweep.git
cd ClaySweep
bash scripts/build-app.sh release
open dist/ClaySweep.app
```

如果旧版仍在运行，打包脚本会将新版放到 `dist/Next/ClaySweep.app`，避免覆盖正在使用的可执行文件。退出旧版后再启动新版。

本地开发可单独准备内置组件并运行测试。

```bash
bash scripts/bundle-mole-cli.sh
python3 scripts/prepare-clean.py Resources/MoleCLI
swift test
swift run ClaySweep
```

## 构建 DMG 与发布

本地可用 `bash scripts/build-dmg.sh 1.0.0` 构建通用安装包。脚本会校验固定版本的 Mole 下载文件，合并两种架构，挂载镜像检查应用签名和版本，并生成 `dist/ClaySweep.dmg` 与 `dist/ClaySweep.dmg.sha256`。

[GitHub Actions](https://github.com/yaocoding007/ClaySweep/actions/workflows/build.yml) 会在以下情况下运行。

| 触发方式 | 结果 |
| --- | --- |
| 推送到 `main`、向 `main` 提交 PR 或手动运行 | 执行 Swift 测试，构建并验证 DMG，保存构建产物 14 天 |
| 推送 `v主版本.次版本.修订号` 标签 | 以标签中的版本号打包，验证通过后创建 GitHub Release，附带 DMG 和校验文件 |

维护者发布新版本时，在要发布的提交上创建并推送新标签。例如发布 1.0.1 可执行以下命令。

```bash
git tag -a v1.0.1 -m "ClaySweep 1.0.1"
git push origin v1.0.1
```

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

ClaySweep 采用 [GNU GPL v3.0](LICENSE) 开源。仓库提供桌面端源代码和构建脚本。构建时从上游获取 Mole CLI 与 Go 工具，保留上游许可证。
