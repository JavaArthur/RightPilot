<img src="Resources/AppIcon.png" width="88" alt="RightPilot 图标">

# RightPilot

原生 macOS Finder 右键工具。支持 macOS 13 及以上，使用 Swift、AppKit、SwiftUI 和 FinderSync，无第三方运行时依赖。

[下载最新版](https://github.com/JavaArthur/RightPilot/releases/latest) · [验证记录](VERIFICATION.md)

## 安装与使用

打开 DMG，将 RightPilot 拖到“应用程序”，再启动。升级前请等任务完成并退出旧版，替换原位置的应用，避免保留两份正在使用的副本。预编译包包含 Apple Silicon 和 Intel 架构，使用 ad-hoc 签名，未做 Apple 公证。若系统拦截，请先核对下载来源和 SHA-256，参照 [Apple 的说明](https://support.apple.com/102445) 操作。

1. 从菜单栏进入“RightPilot 设置”，点击“打开扩展设置”，确认 RightPilot 的 Finder 扩展已启用。
2. 打开一个新的 Finder 窗口，在空白处、文件或文件夹上右键，进入 **RightPilot**。设置概览显示菜单同步回执。
3. 直接点右键第一层的 **复制路径**。要调整第一层，打开 **RightPilot 设置 → 右键菜单**。

## 1.5.1 图标与快捷操作

- 新图标以白色指针和金色菜单行为主体。小尺寸图标单独绘制。构建和安装脚本会刷新应用与扩展的修改时间，避免系统在升级后沿用旧图标。
- 点菜单栏图标可查看运行版本，选择 **自定义右键菜单…** 直接调整第一层操作。在“任务与结果”旁可查看进度和排队数量。
- 在设置中按 **⌘F** 搜索，按回车进入第一项。搜索“版本”进入 **通用设置 → 关于 RightPilot**，可查看构建号和路径。点 **显示当前应用** 可在 Finder 中定位运行中的副本。

## 1.5 自定义右键第一层

- 点功能旁边的图钉即可移到 Finder 右键第一层。蓝色表示已固定，再点一下就回到原分组。左侧勾选框单独控制开关，关闭时隐藏该功能，重新开启会保留固定位置。
- 在“第一层顺序”用上下箭头排序。固定后不会在子菜单里重复显示。不适用于当前选择的功能会跳过。可在右侧预览文件、文件夹、图片和空白处。
- 新建文件、图片转换等多选项功能保留子菜单。固定“复制到指定目录或常用目录”时，有收藏且已开启常用目录会同时显示两个复制入口。
- 扩展将 RightPilot 放在本组首位，整组相对系统菜单的位置由 Finder 决定。使用 Finder 工具栏上的 RightPilot 按钮可以直接展开完整功能列表。
- 从菜单栏“选择目录进行操作…”或“选择文件进行操作…”可试用相同的菜单布局。

## 1.4 新设计

- 概览显示 Finder 同步时间、已开启的功能数和模板数。点“选择目录…”或“选择文件…”可直接试用对应菜单。
- 在“右键菜单”中切换文件、文件夹、图片和空白处的预览。菜单图标随系统外观和选中状态变化。
- “新建模板”把添加与导入放在顶部。常用文档和代码配置分组显示，后缀单独对齐。
- 新建面板把保存路径、名称和格式提示分开。模板编辑器支持 Tab 前进、⇧Tab 返回。
- 设置可按自定义模板扩展名搜索。按 Esc 清空搜索，清空目录筛选后即可排序。复制任务报告时会显示成功或失败。

### 输入与重名处理

- 新建文件、文件夹或 PDF 时，按 ⌘V 或点击“粘贴名称”。可粘贴单行名称，也可在 Finder 里复制一个项目来取它的名称。粘贴多行名称或多个项目时保留原输入并显示提示。粘贴名称不会读取源文件内容。
- 在“复制到目录…”中点“粘贴目录路径”，可使用复制的文件夹、绝对路径、`~/` 路径或本机文件链接。确认目录正确后再点“复制到这里”。
- 编辑模板时，从名称连续按两次 Tab 可进入正文。粘贴多行文本会保留换行。保存期间暂停编辑，失败后可保留输入继续修改。
- 图片存为 PDF 遇到重名时可直接改名或使用编号建议。文件信息中小文件的字节数只显示一次。

## 功能一览

| 使用场景 | 操作 |
|---|---|
| 新建文件与文件夹 | 默认选中文件名主体。可直接粘贴名称，粘贴包含相同后缀的完整名称时只保留一份后缀。切到其他应用复制内容后仍保留面板。重名时保留输入，可采用编号建议。 |
| 空白文档 | TXT、Markdown、Word、Excel、PowerPoint、RTF、CSV，以及可输入任意扩展名的空白文件，如 `.env` 和 `Makefile`。Office 文档使用内置的空白 OOXML 结构。 |
| 代码与配置 | JSON、YAML、XML、HTML、CSS、JavaScript、TypeScript、Swift、Java、Python、Shell、SQL。新建脚本不会执行。 |
| 自定义模板 | 添加、导入、编辑、排序和停用 UTF-8 模板，最多 30 个，单个 64 KiB、合计 1 MiB。模板正文按原文写入。正文中按回车换行，⌘Return 保存。 |
| 剪贴板存为文件 | 在目标目录中把纯文本存为 TXT，或把截图和 PNG／TIFF 图像内容存为 PNG。输入名称后确认写入。文本上限 8 MiB。请复制内容，Finder 复制的文件对象会被拒绝。 |
| 更多复制 | 路径、Shell 引用路径、文件链接、名称、去扩展名的名称、扩展名、上级目录路径、Markdown 链接。多选保留顺序。 |
| 快捷打开 | Terminal、iTerm2 和自定义常用目录。菜单自动识别 VS Code、Cursor、Zed、Sublime Text、BBEdit 及文本编辑。安装编辑器后可在设置中点击“重新同步”。 |
| 文件操作 | 在原处创建编号副本，复制到任选目录或常用目录，查看文件大小、权限及时间，批量计算 SHA-256。复制到已有同名目标时保留原件和目标并报告冲突。 |
| 隐藏与恢复 | 确认后只修改隐藏标记，跳过点号文件和符号链接。要恢复隐藏的项目，在所在目录空白处选择“文件操作 → 取消隐藏当前目录中的项目”。操作仅覆盖直接子项。 |
| 图片转换 | 转 PNG、白底 JPEG、HEIC，生成最长边 1920 像素的压缩 JPEG 或 512 像素的透明 PNG 缩略图，小图不放大。支持单图转 PDF，或将多图按 Finder 提供的顺序合并成 PDF，每页一图，默认写入第一张图所在目录。 |

在新建面板中可以使用 ⌘A、⌘C、⌘X、⌘V、⌘Z、⇧⌘Z，回车创建，Esc 取消。输入法组字时先由输入法处理确认与取消。设置窗口支持 ⌘1–⌘5 切页及 ⌘W 关闭。

### 范围和限制

- 在文件夹上右键会在该文件夹内新建。在文件或应用包上右键会使用其上级目录。空白处使用当前目录。跨目录多选时不猜测统一目标。一次最多 100 项，路径总长度超过传输限制时请分批。
- 图片仅处理单帧、100 MiB 以内、不超过 4000 万像素的文件，按 EXIF 方向处理。所有转换保留原图。HEIC 编码取决于系统能力。
- 任务窗口显示进度、排队和逐项结果，支持停止、复制报告和定位文件。历史仅在内存中保留最近 10 份，按文本总量 8 MiB 淘汰旧记录，保留最新完整报告。
- 停止操作可能需要等待当前文件或系统调用完成。已完成的结果保留，复制失败可能留下不完整副本。计算哈希时如果剪贴板被更新，结果留在任务窗口，不覆盖刚复制的内容。
- 不执行自定义命令，不申请辅助功能、输入监听、网络或管理员权限。移动、删除和更改权限继续使用 Finder。

## 从源码构建

需要 macOS Command Line Tools（`xcode-select --install`），不依赖完整 Xcode。

```sh
bash scripts/check.sh
bash scripts/build-app.sh
bash scripts/install.sh
open "$HOME/Applications/RightPilot.app"
```

构建产物为 `dist/RightPilot.app`，安装脚本默认安装到 `~/Applications/RightPilot.app`，仅更新同 Bundle ID 的已有应用，先暂存并验签，再替换、注册并启用自己的 Finder 扩展。旧应用保留在安装目录内的隐藏备份目录，路径由脚本输出。备份名为 `Previous.app.backup`，以免系统将其识别为另一份应用。替换失败时脚本会恢复旧应用。系统如未加载，请在 RightPilot 设置页点击“打开扩展设置”检查开关，再新开 Finder 窗口。脚本不会关闭 Finder 或改动其他扩展。升级会请求主程序正常退出，若主程序仍在运行会停止替换。升级后需重新打开主程序。安装前请等待任务和设置保存结束。

默认使用本机 ad-hoc 签名；可用 `SIGNING_IDENTITY='证书名称' bash scripts/build-app.sh` 选择已有证书。不是公证发布包。`ARCH=universal bash scripts/build-app.sh` 同时编译 arm64 和 x86_64。Intel 仅在 Rosetta 下做过流程验证。

`check.sh` 包含 Foundation 核心测试、AppKit 原生适配测试，主程序配置与任务队列检查、AppKit 编辑快捷键回归和 Office 包结构检查；使用独立断言运行器，无需 XCTest。CI 在 macOS 上运行相同检查并构建、验签；CI 不验证 Finder 宿主菜单和真实终端窗口。

## 使用与数据

配置保存在 `~/Library/Application Support/RightPilot/config.json`。配置损坏或版本未知时保留原文件并暂停保存，界面显示错误。可在设置中定位文件，修复后点击“重新读取配置”；不会用默认设置覆盖原文件。可用 `--config /absolute/path.json` 指定隔离测试配置，此模式不向 Finder 广播菜单设置，也使用独立的窗口尺寸记录。

主程序为普通本机应用，文件访问仍受系统权限与 TCC 限制；扩展启用 App Sandbox，仅负责读取 Finder 上下文并生成菜单。不申请辅助功能、输入监听、网络或管理员权限。终端与 Finder 由系统 API 打开，不运行文件内容。

主程序保持运行时，菜单设置立即同步到扩展；扩展保留上次配置快照。主程序退出后，点击操作会唤起它，新启动的扩展要等主程序运行后才能收到最新常用目录。首次启用请打开主程序检查同步回执。设置通知是本机同一登录会话的协调机制，不是秘密传输通道：只发送菜单设置和常用目录路径，不广播文件内容或命令。

1.5 可读取版本 1–4 的配置，首次修改设置并成功保存时升级到版本 5。旧开关、常用目录、自定义模板和默认终端保持不变，新增功能默认启用。首次保存时生成对应版本的 `config.json.v4.backup` 等备份，不覆盖已有备份。菜单快照只包含模板名称、扩展名等元数据，不包含正文。

## 实现结构

| 路径 | 职责 |
|---|---|
| `Sources/RightPilotCore` | 配置、请求协议、菜单策略、独占文件创建 |
| `Sources/RightPilot` | 设置与编辑器、异步弹窗、独立任务队列、结果窗口及系统适配 |
| `Sources/RightPilotFinder` | FinderSync 扩展、上下文快照、设置同步 |
| `Shared` | NSMenu 渲染、跨进程 tag 映射、剪贴板、终端、图片与 PDF 适配 |
| `Tests` | 文件、路径、协议、配置、菜单和原生适配回归检查 |

扩展通过带 UUID 的 `rightpilot://action` 请求将每次操作送到固定的主应用路径，主程序校验协议、大小、路径和动作参数，排队并去重。Finder 会跨进程重建菜单项，因此以 tag 映射不可变操作快照，不依赖自定义 representedObject。常用目录和自定义模板请求只传 ID，由主程序解析自己的配置。

本项目根据公开系统 API 与行为研究重新实现；未复制商业程序的源码、反编译伪代码、图标、模板或二进制。原研究证据不在此仓库。

## 验证

本机验证结果与未覆盖范围见 [VERIFICATION.md](VERIFICATION.md)。接口依据：[Apple Finder Sync 指南](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html)、[分布式通知说明](https://developer.apple.com/documentation/foundation/distributednotificationcenter/post(name:object:userinfo:))。

### 性能复现

正确性检查不自动运行重负载。按需执行以下命令，在指定测试目录创建 1 GiB 稀疏哈希文件、100 张普通图片转换产物以及 4 张 4000 万像素转换产物：

```sh
xcrun swiftc -O -swift-version 5 Sources/RightPilotCore/*.swift Shared/ImageConverter.swift Tests/PerformanceChecks/main.swift -o .build/checks/PerformanceChecks
.build/checks/PerformanceChecks "$PWD/verification/performance"
```

输出各阶段 RSS。峰值需配合进程采样；RSS 含系统框架映射，应同时记录 `vmmap -summary <pid>` 的 physical footprint，不能将两者混为同一指标。实测结果与未达预算见验证记录。

隔离界面验证可添加 `--compact --light --verify-lifecycle`，分别检查最小窗口、浅色外观和窗口创建／释放次数；这些参数只有同时指定 `--config` 才生效。
