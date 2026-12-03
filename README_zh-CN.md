# ToneZero（原 ToneFit）

> [English](README.md) | 简体中文

ToneZero 用**根据设备本机原始提示音生成**的静音文件，静音 iPhone/iPad 的通话录音提示音——优先同格式，无法复刻时退回“容器、采样率、声道、时长一致”的静音件。它是 [AirBeep](https://github.com/LinkPass888/AirBeep) 的 GPL-3.0 改造版：保留配对／隧道／容器访问管线，把内置的固定静音件换成参考自 [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence) 的动态生成方式。

> **状态** —— 配对、静音、通话录音正常三者已在真机同时成立。可从 [Releases](https://github.com/GeekinGH/ToneZero/releases) 下载 unsigned IPA，或在签名工具里添加[源](#安装)后更新。

## 功能特色

- **动态同规格静音**：读取设备上的原始提示音，优先生成同格式静音件；同格式做不到时，生成容器、采样率、声道、时长一致的静音件；正常写入路径不会使用一刀切的固定文件。
- **原件始终有退路**：静音件按设备上的原件规格生成，不会破坏通话录音。备份是可选的：存了就能一键恢复；没存也能改一次系统语言，让 iOS 重新生成原件。
- **按波形检查**：检查时把文件解码成波形、测峰值，因此别的工具写的静音、重装前写的静音同样会被认出来。
- **可选备份与恢复**：原件可复制到 App 的 Documents 目录，点一下写回。没有这份副本时，任何操作都不会被拦住。
- **Siri 与快捷指令**：说「ToneZero 静音」「ToneZero 检查」「ToneZero 恢复」就行。**静音跑在后台**，锁屏、充电、定时都能自动执行，约 4 秒；检查和恢复要读文件，仍需前台。拼法见[快捷指令](docs/SHORTCUTS_zh-CN.md)。装进 LiveContainer 时 App 不向 iOS 注册，Siri 与快捷指令看不到这些动作，只能用[容器链接](#容器里怎么用)。
- **一行看清就绪状态**：首页直接告诉你此刻锁屏运行能不能成功——缓存何时生成、几个文件，或者不能用的原因。
- **日志就在手机上**：可在 App 内查看、复制、分享、清空运行日志；默认不落盘，导出的文件名是 `tonezero-log-<日期>-<时间>.txt`。
- **首次使用向导**：分步引导完成环境检查、配对、静音，最后可以选做一次检查。
- **App 内法律与许可提示**：免责声明、GPLv3 署名、仓库与源地址随 App 一起分发，IPA 被转发也不会丢。

## 系统要求

- **iPhone 或 iPad**，支持范围为 **iOS/iPadOS 18.0 – 27.2 beta 2**。27.2 beta 1（`24B5084k`）与 beta 2（`24B5089g`）按构建号精确放行；从 beta 3（`24B5099f`）起，包括正式版 `24B119` 与 27.2.1 `24B156`，Apple 关掉了本 App 依赖的 AirTraffic 文件通道：写向 Media 之外的操作会被静默跳过，符号链接也无法再暂存，因此 ToneZero 在这些版本上拒绝所有设备操作。范围内未验证的更早版本仍只显示软警告，可点一次仅本次会话放行。
- 每次提示音操作都需要 **Wi-Fi** 和已连接的**回环隧道（LocalDevVPN）**，不只是首次设置；LocalDevVPN 无法在蜂窝网络下工作。
- 与 App **配对**：iOS 27+ 可在机上配对（设置 › 开发者模式）；否则用 [iloader](https://github.com/nab138/iloader) 或 [idevice_pair](https://github.com/jkcoxson/idevice_pair) 生成配对文件后导入。
- 用自有证书侧载 **unsigned IPA**（SideStore、LiveContainer 等）。

## 安装

### 方式一：添加源（推荐）

在 SideStore、AltStore、Feather 或 LiveContainer 的源列表中添加：

```
https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json
```

之后 ToneZero 会出现在签名工具里，仓库发布新版本时会直接显示更新。源文件在每次发版后由 CI 自动重写。

### 方式二：手动下载

1. 从 [Releases](https://github.com/GeekinGH/ToneZero/releases) 下载最新的 `ToneZero-v*-unsigned.ipa`。
2. 用自有证书侧载。
3. 打开 ToneZero。bundle id 为 `com.tonezero.app`，与 ToneFit（`com.tonefit.app`）是两个不同的 App，不会继承旧备份与状态。首次打开会出现分步向导。

该构建为 **unsigned**：未经公证，也不在 App Store 上架；签名工具会用你的证书重新签名。

### 从 ToneFit 迁移

ToneZero 用了新的 bundle id，iOS 会把它当成新 App。一次性交接步骤见[使用指南](USER_GUIDE_zh-CN.md#从-tonefit-迁移)。

## 定时／锁屏自动静音

重启或系统更新后回来的提示音，可以让快捷指令自己再静掉。三步：

```
① 打开 App   →  LocalDevVPN
② 等待       →  2 秒
③ 静音提示音 →  ToneZero
```

前提是先在 App 里解锁静音过一次（首页那行变绿才说明缓存建好了）。之后挂到「特定时间」或「充电器」自动化即可，勾「立即运行」，锁屏也会跑。

详细步骤、几张截图和常见坑：[快捷指令](docs/SHORTCUTS_zh-CN.md)。

### 容器里怎么用

装进 LiveContainer 时 App 不向 iOS 注册，Siri 和快捷指令看不到那三个动作，改用链接直接叫它起来：

```
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9zaWxlbmNl
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9jaGVjaw%3D%3D
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9yZXN0b3Jl
```

三条依次是**静音 / 检查 / 恢复**。链接一定会打开 App，所以只能解锁时用，锁屏下系统不会启动它；放进快捷指令的「打开 URL」可以挂充电自动化，也可以加进 Siri。

## 限制

- **只静音开始与结束提示音**，长通话中途的周期性提示无法消除；可行办法是把单次录音控制在 4 分钟以内。[技术原因](TECHNICAL_DESIGN_zh-CN.md#系统卷与用户域)。
- **重启手机或切换系统语言会恢复原件。** 重启后重新静音一次即可——在 App 里点，或用快捷指令，锁屏也能跑。重启不会让缓存的静音件失效，所以这次重做只是一次写入（约 4 秒）；但**切换系统语言或更新 iOS 会让它失效**，此后的锁屏运行会直接拒绝，需要在解锁状态跑一次重建缓存。重启后的第一次自动化还可能晚几分钟执行，因为 iOS 会把错过的触发推迟到设备下次活跃。ToneZero 会自己发现重启并在首页说明。
- **更高版本的 iOS 可能关闭文件访问通道。** 从 iOS 27.2 beta 3 起通道已关闭，ToneZero 会硬拦所有设备操作；范围内未验证的更早版本只显示软警告，可点一次仅本次会话放行。
- **法律提示。** 静音提示音后，对方将不再被告知通话正在录音。仅在法律允许且获得必要同意的前提下使用。这段提示也固定在 App 首页。

## 进一步阅读

- [中文界面图文指引](docs/SCREENSHOTS_GUIDE_zh-CN.md) —— 真机截图走完五步向导与日常操作。
- [快捷指令](docs/SHORTCUTS_zh-CN.md) —— 定时／锁屏自动静音怎么拼，怎么确认它跑了。
- [使用指南](USER_GUIDE_zh-CN.md) —— 安装、配对、日常操作、恢复、设置与故障排查。
- [技术设计](TECHNICAL_DESIGN_zh-CN.md) —— 音频处理、文件访问、备份策略、验证机制、构建与发布。
- [Releases](https://github.com/GeekinGH/ToneZero/releases) · [AltStore/SideStore 源](https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json)

## 许可与致谢

本工程衍生自 [AirBeep](https://github.com/LinkPass888/AirBeep)（GPL-3.0），保留原始 `LICENSE`。动态生成本机同规格静音件参考自 [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence)。Siri 短语、AppIntents、`tonezero://` URL Scheme 与配对码通知的实现改编自 [AirliftSilence-iOS](https://github.com/YiHoooong/AirliftSilence-iOS)（MIT；完整声明见 [Vendor/AirliftSilence-iOS/LICENSE](Vendor/AirliftSilence-iOS/LICENSE)）。对 AirBeep、AirCard、AirliftSilence 与 Placard 贡献者的完整致谢见[技术设计](TECHNICAL_DESIGN_zh-CN.md#许可与致谢)及 App 内 **设置 › 关于与许可**。ToneZero 采用 GPL-3.0 许可，见 [LICENSE](LICENSE)。
