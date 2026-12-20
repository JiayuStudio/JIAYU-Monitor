# JIAYU 系统监控 1.0.3

Apple Silicon / macOS 14+ 原生菜单栏工具，Swift + AppKit + SwiftUI，无第三方运行依赖。

## 下载与安装

在本仓库 Releases 下载 PKG 或 ZIP，支持 Apple Silicon、macOS 14+。PKG 安装至 `/Applications/JIAYU 系统监控.app`，ZIP 解压后可拖入「应用程序」。更新前先退出旧版。

## 使用

默认显示 CPU 和内存，两项共约 80 点宽；每项包含数值和 12 点迷你趋势图。
点击菜单栏打开完整面板，查看 CPU、GPU、内存、温度、磁盘读写、启动数据卷剩余空间。更多数据包括各核心负载、CPU/GPU 温度、内存压缩和交换空间。
设置中可选择常驻的任意项目，或折叠为单图标。面板受当前屏幕可用区域约束，更多内容在内部滚动，不越过菜单栏顶部。

异常持续 4 秒后自动添加相应红色项目，恢复 10 秒后隐藏：
- 内存占用默认 ≥ 85%，或 macOS 真实内存压力为警告/严重。
- 磁盘剩余空间默认 < 5%。
- CPU/GPU 较高平均温度 ≥ 90°C。

内存占用率与内存压力分别展示，不将百分比冒充系统压力。GPU/温度依赖设备和 macOS 暴露的接口，不可读时显示「—」，不使用历史值冒充当前读数。磁盘 IO 是可读物理设备的合计，容量是启动数据卷。

## 两个独立清理入口

**释放内存**：列出正在运行的普通应用及主进程驻留内存，用户选择后正常退出；不强退、不执行 purge，不保证固定释放量，保留应用保存文稿的机会。

**清理硬盘**：扫描 7 天前的帮助、Quick Look 缩略图、Xcode DerivedData 缓存。选择类别并确认后永久删除，删除前再次校验路径、inode、大小和修改时间；拒绝符号链接。Xcode 运行时跳过其构建缓存。不扫描个人文档、下载、浏览器数据。显示逻辑文件大小，APFS 快照可能导致实际空闲空间增加小于该数值。扫描最多 50,000 项并报告跳过/截断。

## 字体

GitHub 公开版不包含第三方字体，默认使用系统字体，保留自选本机字体功能。个人含字体版的内置字体仅限非商业使用，版权归原权利人，具体以字体授权条款为准，不适用项目 MIT 源码许可。

## 实际复用及许可

主要来源：**inequitas/performancemonitor**（MIT）：https://github.com/inequitas/performancemonitor
基准提交：`f8bf133446ad4323bdafe6eb4816a76e6e4b1a80`。
实际复用了 CPUSampler、GPUSampler、SMCReader、FourCC、SMCSensorCatalog、SMCPowerCatalog；改编了内存和磁盘采样。
SMC 结构和传感器知识也来自 **exelban/stats**：https://github.com/exelban/stats 。两份上游 MIT 版权文件均保留在 ThirdParty 和应用资源中。
修正 CPU 采样 Mach 端口释放、温度失败时沿用旧值；重写精简界面、阈值逻辑、常驻/折叠显示和清理流程。
未复用上游联网查询、自动更新、SQLite 历史数据库、蓝牙/Wi-Fi 等其他模块，避免引入额外后台工作。

## 构建和验证

`./build.sh` 编译 Apple Silicon macOS 14+ 应用并执行逻辑/文件安全自检；`./package.sh` 打包 PKG 与 ZIP。
`JIAYUMonitor --sample` 进行三次真实采样，不清理文件。
`--preview` 打开界面开发预览，`--show-panel` 在启动后打开真实菜单栏面板。
普通启动只显示菜单栏。

包为 ad-hoc 签名，未 Developer ID 公证。登录启动默认关闭，可在设置中开启；macOS 可能要求系统设置批准。


## 1.0.1 低余量闪烁提醒

内存估算剩余（100% 减占用率）或启动数据卷剩余不足 5% 时，该项目自动显示并以 1 Hz 红色明暗闪烁，占位不增加。点击对应菜单栏项目停止该项本次闪烁；面板「停止闪烁」可静音全部。低余量期间仍保持红色，恢复到 5% 及以上后再次不足 5% 才重新闪烁。系统开启减少动态效果时显示静态红色。
状态机七项新增自检及包内回归检查通过；没有实际填满内存或磁盘来制造告警。

## 1.0.2 自定义菜单

右键菜单栏或面板「自定义…」打开原生子菜单：布局（数值+曲线/仅数值/仅曲线）、常驻项目、刷新间隔、菜单与面板字体及字号、菜单栏数字字体、提醒阈值、停止闪烁、登录启动、关于、退出。布局与字体偏好本地持久化。登录启动默认保持原设置，可能需要 macOS 系统设置批准。

## 1.0.3 内容自适应面板

面板按 SwiftUI 内容实际测量高度伸缩，展开详情或设置时自动增高，折叠后自动缩短。高度受当前显示器可用区域限制，只有超过屏幕空间才滚动。实际设置展开验证：常驻项目、刷新间隔、字体和登录启动均完整显示，无需滚动。

## 许可

源码按 [MIT License](LICENSE) 发布，第三方版权声明保留于 [ThirdParty](ThirdParty)。这是独立衍生项目，不代表上游作者背书。

免责声明：这个工具是通过 **AI 与人工协作**完成的。它原本只是我根据自己的需求制作的一个个人小工具。我保留这个代码仓库主要是为了方便以后备份和使用，同时也分享给社区，希望它能对其他同样在寻找简单实用工具的人有所帮助。

## 后续版本许可 / License for future releases

自下一正式版本起，JIAYU STUDIO 拥有且有权授权的原创部分，默认采用 [MIT + NO CLAUDE License（MITNC-1.0）](https://github.com/the-shop/mitnc/blob/main/LICENSE)。实际适用范围以各版本随附的许可文件和权利声明为准。此前已发布版本的许可不变，第三方材料继续适用各自的许可。本公告本身不改变当前版本的许可。

Starting with the next formal release, original material that JIAYU STUDIO owns and is authorized to license will default to [MITNC-1.0](https://github.com/the-shop/mitnc/blob/main/LICENSE). The license and notices shipped with each release define its scope. Prior releases and third-party material retain their existing licenses. This notice does not relicense the current version.
