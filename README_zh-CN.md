# ToneFit

> [English](README.md) | 简体中文

用**根据设备本机原始提示音生成**的静音文件，静音 iPhone/iPad 的通话录音提示音——编码、采样率、声道、时长都与原件一致。

ToneFit 是 [AirBeep](https://github.com/LinkPass888/AirBeep) 的改造版。它保留了 AirBeep 的机上配对／隧道／容器访问管线，但替换了核心思路：不再写入 App 内置的固定静音文件，而是读取你设备上的原始提示音、探测其精确音频格式，用 iOS 系统音频 API 生成规格一致的静音件，并且只有在 SHA-256 安全闸门确认原件仍与备份一致后才写入。

> **状态：v1.0** —— 已在真机验证：配对、静音、通话录音正常三者可同时成立。unsigned IPA 发布在 [Releases 页面](https://github.com/GeekinGH/ToneFit/releases/tag/v1.0)。

---

## 目录

- [为什么有 ToneFit](#为什么有-tonefit)
- [ToneFit 与 AirBeep 的不同](#tonefit-与-airbeep-的不同)
  - [流程对比图](#流程对比图)
  - [差异对照表](#差异对照表)
  - [为什么格式如此重要](#为什么格式如此重要)
- [工作原理](#工作原理)
- [系统要求](#系统要求)
- [安装](#安装)
- [使用说明（按顺序）](#使用说明按顺序)
  - [第 0 步 —— Wi-Fi](#第-0-步--wi-fi)
  - [第 1 步 —— 发起提示音操作，触发 Airlift 设置](#第-1-步--发起提示音操作触发-airlift-设置)
  - [第 2 步 —— 连接 LocalDevVPN 并在 App 内验证](#第-2-步--连接-localdevvpn-并在-app-内验证)
  - [第 3 步 —— 备份原件](#第-3-步--备份原件)
  - [第 4 步 —— 静音提示音](#第-4-步--静音提示音)
  - [第 5 步 —— 检查结果](#第-5-步--检查结果)
  - [第 6 步 —— 随时恢复](#第-6-步--随时恢复)
  - [高级设置](#高级设置)
- [限制与须知](#限制与须知)
- [故障排查](#故障排查)
- [隐私](#隐私)
- [从源码构建](#从源码构建)
- [许可与致谢](#许可与致谢)

---

## 为什么有 ToneFit

AirBeep 静音通话录音提示音的方式，是把 App 内**预先做好的固定静音文件**写进系统。这些文件的编码、采样率和时长都是固定的。在制作它们的那台设备上没问题，但 iOS 在不同语言、不同版本上附带的提示音资产并不相同。当内置文件与设备上的实际提示音不匹配时——比如把 PCM 文件写到 Opus 提示音上，或时长不符——提示音可能不再播放，**通话录音也随之失效**。

ToneFit 消除这种不匹配的方式是：真正的写入环节绝不依赖"一刀切"的静音文件。它根据刚读出的原件生成替换件，因此格式和时长永远适配这台设备。

## ToneFit 与 AirBeep 的不同

### 流程对比图

```mermaid
flowchart TB
    subgraph A["AirBeep —— 内置固定静音件"]
        A1["读取原始提示音"] --> A2["忽略其格式"]
        A2 --> A3["取 App 内置<br/>固定静音文件"]
        A3 --> A4["写入固定文件"]
        A4 --> A5{"格式与本机<br/>匹配?"}
        A5 -- 是 --> A6["提示音静音"]
        A5 -- 否 --> A7["提示音静音，但<br/>录音可能失效"]
    end

    subgraph T["ToneFit —— 动态生成同规格静音"]
        T1["读取原始提示音"] --> T2["探测编码 / 采样率 /<br/>声道 / 时长"]
        T2 --> T3["用 iOS 系统音频 API<br/>生成静音"]
        T3 --> T4["SHA-256 闸门：<br/>原件仍与备份一致?"]
        T4 -- 是 --> T5["写入同规格静音件"]
        T4 -- 否 --> T6["拒绝写入"]
        T5 --> T7["提示音静音，<br/>录音保持正常"]
    end
```

### 差异对照表

| | AirBeep | ToneFit |
|---|---|---|
| 静音件来源 | App 内置固定文件（`*.caf` / `*.m4a`） | 在设备上根据原件动态生成 |
| 格式探测 | 无 | 运行时探测编码、采样率、声道、时长 |
| 多语言支持 | 需要为每种已知资产准备静音件 | 自动适配设备实际使用的格式 |
| 时长 | 由内置文件决定 | 与原件帧数一致 |
| 写入安全 | 先备份再写；备份不完整也继续写 | **SHA-256 闸门**——原件变化或格式不支持时拒绝写入 |
| 判断"已静音" | 与内置固定文件比对 | 用自己生成的静音件指纹识别 |
| 通话录音 | 固定文件不匹配时可能失效 | 通过保持完全相同的格式，设计上保证录音不受影响 |
| 配对／隧道／文件访问 | AirTraffic + Airlift | 沿用同一管线，继承自 AirBeep |
| 备份与恢复 | 自动备份、一键恢复 | 相同，并增加备份不完整的保护 |

### 为什么格式如此重要

两个提示音并不是同一种音频：

- **开始提示音**（`StartDisclosureWithTone.m4a`）—— M4A 容器中的 AAC。
- **结束提示音**（`StopDisclosure.caf`）—— 在当前设备上是 Opus 格式的 CAF。

把 PCM 的 CAF 写到 Opus 提示音上，会改变系统预期的编码方式。这正是 ToneFit 要避免的故障：生成的静音会重新编码成原件使用的相同格式（Opus CAF 或 AAC M4A），并保持相同的帧数。

## 工作原理

```mermaid
flowchart LR
    A["iPhone 与 App<br/>配对"] --> B["连接<br/>LocalDevVPN"]
    B --> C["读取原始<br/>录音提示音"]
    C --> D["备份原件到<br/>App Documents"]
    D --> E["探测格式<br/>与时长"]
    E --> F["生成<br/>同规格静音"]
    F --> G{"SHA-256 闸门"}
    G -- 一致 --> H["写入静音件"]
    G -- 不一致 --> I["报错中止"]
    H --> J["检查状态"]
    J --> K["随时从备份恢复"]
```

1. 从设备备份原始提示音。
2. 读取每个原件，探测编码／采样率／声道／时长。
3. 生成规格完全一致的静音文件（Opus CAF 或 AAC M4A）。
4. 校验每个必需原件仍与备份一致（SHA-256），然后写入。
5. 随时可从备份恢复原件。

## 系统要求

- **iPhone 或 iPad**，系统 **iOS/iPadOS 18.0 – 27.2 B2**。更高版本可能关闭底层文件访问通道，不要升级到支持范围之外。
- 必须开启 **Wi-Fi** —— LocalDevVPN 无法在蜂窝网络下工作。
- 与 App **配对**：
  - **iOS 27+**：可在设备上直接配对（开发者模式）。
  - **iOS 18–26**：需在电脑上用 [iloader](https://github.com/nab138/iloader) 或 [idevice_pair](https://github.com/jkcoxson/idevice_pair) 生成配对文件后导入。
- 连接 **LocalDevVPN**（设置流程中会跳转到该 App）。
- 用自有证书侧载 unsigned IPA（SideStore、LiveContainer 等）。

## 安装

1. 从 [v1.0 Release](https://github.com/GeekinGH/ToneFit/releases/tag/v1.0) 下载 `ToneFit-v1.0-unsigned.ipa`。
   直链：`https://github.com/GeekinGH/ToneFit/releases/download/v1.0/ToneFit-v1.0-unsigned.ipa`
2. 用自有证书侧载（如 SideStore / LiveContainer）。
3. 打开 ToneFit。bundle id 为 `com.tonefit.app`，覆盖安装会保留配对文件和备份。

该构建为 **unsigned**，未经公证，也不在 App Store 上架。

## 使用说明（按顺序）

首页有三个主要操作：**Silence recording tone**（静音提示音）、**Back Up Original Tones**（备份原件，备份后变为 **Restore original tone** 恢复原件），以及 **Check tone status**（检查提示音状态）。请按下面的顺序使用。

> **重要：设置页里没有 Airlift 入口。** Airlift 设置只会在**某个操作因缺少配对而失败之后**才出现在首页。仅连接 Wi-Fi 不会让它出现。正常的进入方式是：点 **Back Up Original Tones**（或其他提示音操作）——如果 App 没有配对记录，首页就会出现 **Airlift Setup Required** 卡片，在那里点 **Open Airlift Setup**。（**About** 页只有高级设置和日志导出，没有 Airlift 入口。）

### 第 0 步 —— Wi-Fi

将 iPhone 连接到 Wi-Fi。LocalDevVPN 无法在蜂窝网络下工作，Airlift 设置在没有 Wi-Fi 时也会显示 "Wi-Fi Required" 拒绝继续。但**仅有 Wi-Fi 并不会触发 Airlift 卡片**——仍需先发起一个提示音操作（第 1 步）。

### 第 1 步 —— 发起提示音操作，触发 Airlift 设置

在首页点 **Back Up Original Tones**。如果 iPhone 尚未与 App 配对，操作会失败，首页随即出现 **Airlift Setup Required** 卡片。点 **Open Airlift Setup** 进入配对。

**配对方式（推荐）：导入配对文件**

机上 PIN 配对不可靠——真机上 PIN 始终没有出现（见下方说明）。请改用电脑生成的配对文件：

1. 在电脑上用 iloader 或 `idevice_pair`（1.2.0 可用）生成**纯配对文件**。
2. 在 Airlift 设置中点 **Import pairing file**，选择该文件。
3. App 会将该文件纳入沙盒并继续。

**机上 PIN 配对（iOS 27+，可能无法工作）：**

1. 点 **Start pairing**。App 开始广播并等待，按钮显示 "Waiting for pairing…"。
2. 打开 **设置 › 隐私与安全性 › 开发者模式 › Pair with ToneFit**。
3. 理论上握手开始后 PIN 会显示在 **ToneFit App 内**（不是设置里），再到设置中输入。

> **真机实测发现：** 测试设备上 PIN **始终没有出现**——App 一直停在 "Waiting for pairing…"。不要浪费时间等待，直接按上面的方式导入配对文件。

### 第 2 步 —— 连接 LocalDevVPN 并在 App 内验证

LocalDevVPN 显示 "Connected" **不等于** ToneFit 能使用隧道。ToneFit 通过隧道实际读取 PosterBoard 容器来验证连接，只有这个检查通过，App 才会进入"已连接"状态。

1. 在 Airlift 设置中点 **Open LocalDevVPN**，在其中点 **Connect**。
2. 返回 ToneFit，点 **Check and enter**。页面会显示 Wi-Fi 与隧道地址，便于确认隧道已建立。
3. 如果 LocalDevVPN 已显示 Connected，但 ToneFit 仍报告连不上，**重启 iPhone** 后重试该检查——后台隧道状态残留是常见原因。真机上导入配对文件后正是靠重启解决的。
4. 出现 "Airlift Ready" 后点 **Done**。

### 第 3 步 —— 备份原件

在首页点 **Back Up Original Tones**，将当前的开始／结束提示音复制到 App 的 Documents 目录（`AirBeepBackups` —— 该名称保留以兼容已有备份）。

请在静音**之前**完成这一步。静音时 ToneFit 也会自动备份，但先手动备份一次最稳妥。

### 第 4 步 —— 静音提示音

点 **Silence recording tone**。ToneFit 会依次：

- 读取原件；
- 探测其精确格式与时长；
- 生成同规格静音；
- 校验原件仍与备份一致（SHA-256）；
- 写入静音件。

若原件在备份后发生变化，或格式无法安全匹配，ToneFit **拒绝写入**并提示错误——绝不会冒破坏通话录音的风险。操作完成前请勿退出 App。

### 第 5 步 —— 检查结果

点 **Check tone status**，会返回三种结果之一：

- 提示音已静音；
- 原件仍在（静音未生效）；
- 静音已写入，但该 iOS 版本无法自动校验——此时请打一通测试电话确认，并检查通话录音是否正常。

### 第 6 步 —— 随时恢复

备份存在后，第二个按钮变为 **Restore original tone**，点它即可写回原件。

若备份丢失，将系统语言切换一次（设置 › 通用 › 语言与地区），iOS 会重新生成原始提示音，之后再打开 ToneFit 即可。

### 高级设置

**About › Advanced Settings** 可设置回环连接的自定义 **Device IP**（默认 `10.7.0.1`），并查看实时网络接口。仅当你的 LocalDevVPN 使用不同设备 IP 时才需要修改。**About › Runtime Log › Export Log** 可导出配对／隧道／文件操作日志用于排障。

## 限制与须知

- **仅处理开始与结束提示音。** 长时间通话录音中周期性播放的提示音位于只读系统卷，无法替换。
- **等长静音。** 生成的静音时长与原件帧数一致，不会写入更短或更长的文件。
- **切换系统语言会恢复原件。** 语言变化时 iOS 会重新生成录音提示音。
- **不要将 iOS 升级到支持范围之外。** 新版本可能关闭文件访问通道。
- **法律提示。** 静音提示音后，对方将不再被告知通话正在录音。许多司法辖区要求录音前告知所有参与方。仅在法律允许且获得必要同意的前提下使用。

## 故障排查

| 现象 | 处理方式 |
|---|---|
| 一直 "Waiting for pairing…" 且无 PIN | 不要等 PIN——机上配对不可靠，PIN 可能始终不出现。改用电脑生成的配对文件导入。 |
| 显示 "Wi-Fi Required" | 连接 Wi-Fi；LocalDevVPN 无法在蜂窝网络下工作。仅有 Wi-Fi 不会打开 Airlift 设置，需先发起提示音操作。 |
| 设置里找不到 Airlift | 设置页没有该入口。它只会在提示音操作因缺少配对而失败后，作为首页卡片出现。 |
| LocalDevVPN 显示已连接但 ToneFit 报告连不上 | 在 Airlift 设置中点 **Check and enter**——ToneFit 通过实际读取容器来验证隧道，而非看 LocalDevVPN 的状态。仍失败则**重启 iPhone** 后重试。若隧道地址网段异常，在 **Advanced Settings** 中设置正确的 Device IP。 |
| 提示 "Refusing to write: … does not match its backup" | 原件在备份后发生变化。先恢复原件，再重新备份。 |
| 状态检查显示 "unverifiable" | 该 iOS 版本不支持可靠的回读校验。请打测试电话确认，并检查通话录音是否正常。 |
| 备份丢失 | 切换一次系统语言让 iOS 重新生成原件，然后重新备份。 |

## 隐私

本仓库不包含个人信息、设备标识符、设备型号、真实姓名或本地文件路径。诊断输出与设备无关。Airlift 静态库在 CI 中从上游源码编译，不入库。仓库中保留的旧版静音文件仅作为"原件无法读取"时的兜底，正常写入路径不会使用它们。

## 从源码构建

GitHub Actions 工作流从源码构建 unsigned IPA：

- Airlift 静态库在 CI 中由上游源码编译（不入库，避免约 128 MB 的二进制文件进入仓库）；
- `xcodebuild archive` 在关闭代码签名的情况下运行；
- IPA 打包后上传为 artifact，并发布到 Releases。

在本仓库运行 **Release unsigned IPA** 工作流即可生成新构建。

## 许可与致谢

本工程衍生自 [AirBeep](https://github.com/LinkPass888/AirBeep)（GPL-3.0），保留原始 `LICENSE`。感谢 AirBeep、AirCard、AirliftSilence 与 Placard 贡献者在配对、隧道、沙盒文件访问以及录音提示音研究方面的工作。

ToneFit 的改动是动态的同规格静音生成，以及基于备份哈希的安全闸门。项目采用 GPL-3.0 许可，见 [LICENSE](LICENSE)。
