# FlClashHX iOS 设计

日期：2026-12-24
状态：已吸收用户对审阅问题的回答，待用户最终确认

## 1. 意图

用户希望在 iPhone / iPad 上使用 FlClashHX，并获得和小火箭（Shadowrocket）、圈X（Quantumult X）、Surge 相当的体验：

- 主流协议都能用，并且包括我方的五个魔改协议（VLESS-EH、SS2022 兼容扩展、SOCKS5-over-WS、自定义 XHTTP、OneSocks）；
- 尽可能完整的 MITM：重写、脚本（JS）、插件 / 模块，能直接导入 Surge、Loon、圈X、Stash 的模块；
- 可以用巨魔（TrollStore）安装，也可以用自己的证书签名安装；
- 对不同 iOS 版本支持良好，最低 iOS 16。

上游 FlClash 目前没有 iOS 版本，所以 iOS 这部分由我方自己维护。

## 2. 目标、非目标、反目标

**目标**

1. 巨魔版 IPA：在 iOS 16.0 到 17.0 的巨魔设备上安装即用，VPN、MITM、脚本完整可用。
2. 证书签名版 IPA：同一份代码。用户用带 Network Extension（Packet Tunnel）权限的证书重签后可用；MITM 和脚本在 50 MB 内存限制内尽量完整。
3. 界面沿用 FlClashHX 现有的 Flutter 界面，并适配 iPhone 和 iPad。
4. 配置用法和安卓版一致：同一份 mihomo 订阅或配置，同一套模块格式。
5. 安卓、桌面、iOS 共用 Concord 的同一套 MITM、模块和脚本实现。

**非目标**（这次不做）

- 上架 App Store、TestFlight；
- 免费 Apple ID 侧载（拿不到 Network Extension 权限）；
- iOS 16 以下的系统；
- 桌面小组件、Apple Watch、tvOS、macOS 的 Network Extension 版本；
- 越狱 deb 包（可以以后再加，见第 9 节）。

**反目标**（做出来但出现这些情况就算失败）

- 影响安卓或桌面版的构建、功能、追更；
- iOS 版的插件和脚本另起一套实现，和其他平台行为不一致；
- 扩展因为超出内存被系统反复杀掉、断网，而用户不知道原因；
- 发布产物或发布说明里出现私有协议名、本机路径、用户名或邮箱。

## 3. 约束

- **内存：** iOS 规定 Packet Tunnel 扩展超过约 50 MiB 就会被系统杀掉（jetsam）。Concord 的 iOS 静态库默认把内存看门狗设在 44 MiB（另留 6 MiB 安全余量），并且编译时不带脚本引擎、强制关闭 MITM（`HostProfile::ios()` 里 `mitm: false`）。
- **巨魔的覆盖范围：** iOS 14.0 到 16.6.1、16.7 RC、17.0。超出这个范围的设备只能用证书版。
- **构建：** iOS 的编译和打包只能在 macOS 上做，全部放在 GitHub Actions 的 macOS 机器上。arm64 机器经常排不上，要能切换到 `macos-15-intel`。本机是 Linux，只能做 Rust 层面的编译检查和测试。
- **测试设备：** 用户的 iPhone 12 Pro，iOS 16.3.1，已装巨魔并且已越狱，可以用 SSH 看日志和内存。每一轮真机验证都依赖用户。
- **下载：** 大流量下载只在每天 19:00 到次日 06:00（北京时间）进行。
- **仓库规则：**
  - Concord 改动放在 hx-dev 一侧，遵守 `.agents/rules.md`：每个常量都要登记依据，ratchet 计数只许减；
  - FlClashHX 提交用 Conventional Commits 并带 scope，不加署名尾注。
- **追更：** 上游没有 iOS，所以 iOS 相关代码要尽量放在独立的目录和文件里，减少以后每次合并上游时的冲突。

## 4. 方案

| 方案 | 做法 | 取舍 |
|---|---|---|
| **A：全部放在扩展里**（已选） | 内核、MITM、QuickJS 脚本都运行在 Packet Tunnel 扩展内。巨魔版借助特殊权限调高内存上限；证书版用同一套代码，换严格的内存配置 | 只有一条代码路径，各平台共用插件实现，App 关掉后功能照常。代价是要在真机上反复测内存，证书版能做到多“全”要实测 |
| B：巨魔版另起 root 后台进程 | 借巨魔启动一个不受 50 MB 限制的 root 进程跑 MITM 和脚本 | 证书版做不到，等于两套架构；进程保活和重启比较脆弱 |
| C：脚本改用系统的 JavaScriptCore | 像 Surge、圈X 一样用 JavaScriptCore | 要重写 Concord 的整个脚本层，和安卓、桌面脱节，追更成本高 |

用户选择 A，理由是架构统一、各平台共用一套插件实现、追更成本最低。

## 5. 设计

### 5.1 组成部分

```
┌──────────── FlClashHX.app（Flutter 界面）────────────┐
│ Dart：现有界面和状态管理                              │
│ libconcord_ios.a（App 内一份）：配置处理和离线功能      │
│ iOS 平台通道（Swift）：开关隧道、读写 App Group 目录   │
│ 连接扩展：Unix socket + 握手令牌（复用桌面端协议）     │
└──────────────┬──────────────────────────────────────┘
               │ App Group 共享目录：配置、模块、证书、socket、日志
┌──────────────┴──── PacketTunnel.appex（Swift）───────┐
│ NEPacketTunnelProvider：建立隧道，把 TUN 交给内核      │
│ libconcord_ios.a（Rust）：Concord 内核 + MITM + 脚本   │
│ 内存压力事件 → concord_memory_pressure                 │
└───────────────────────────────────────────────────────┘
```

- **两份内核（用户决定，2026-12-28）：** App 里也链接一份内核，接法和安卓一样，在 App 进程里通过 FFI 调用，不建隧道。
  - 原因：FlClashHX 默认只要 App 开着就有内核可用。导入和预览订阅、自定义配置、分享链接的解析和生成、订阅转换，在 VPN 关着时也要用内核。
  - 请求怎么分：VPN 没连上时，所有请求都走 App 里的内核，VPN 关着也能看策略组和测延迟，和安卓一致。VPN 连上、和扩展的会话建立后，除了离线功能（预览、解密、转换、链接编解码、校验、规则集导出），其他请求都走扩展里的内核。
  - 原因：VPN 开着时，App 进程自己的连接也会进隧道，所以实时数据（策略组、切换节点、测延迟、连接、日志、流量、MITM）都要以扩展为准。
  - 代价：IPA 里有两份内核，体积大约多 20–30 MB。
  - App 里的内核不受 50 MiB 限制，内存预算按 App 设定，不用扩展的严格档。
- **App 和扩展之间的通信**直接用 Concord 已有的“内核在扩展里监听、App 去连接”方式：
  - 扩展调用 `concord_listen(path, token)`，在 App Group 目录里开一个 Unix socket。路径要在 103 字节以内，App Group 目录约 85 字节，所以 socket 用很短的文件名。
  - 令牌是 32 位十六进制数，由 App 第一次启动时生成，存进 App 和扩展共享的钥匙串。不能只随启动参数传：从系统“设置 → VPN”、按需连接或开机后拉起的隧道没有启动参数。
  - **共享钥匙串在证书版重签后可能不可用（用户提醒）。** 第 3 阶段要在 Sideloadly、ESign、LCsign 重签后再确认。不可用时退回到 App Group 目录里的令牌文件：这个目录只有 App 和扩展能读。
  - Dart 端用 `dart:io` 直接连 Unix socket，之上复用桌面端已有的 `SocketFrameChannel`。桌面端的 `IpcHandshake` 现在只有应答方，iOS 要补上发起方：内核在 `concord_listen` 里是应答方。
  - App 退到后台时连接可能断开，内核在扩展里照常运行，App 回到前台后重连。
  - 不用 `sendProviderMessage`：它只能一问一答，没有事件流。
- **开关隧道**用 `NETunnelProviderManager`：由一个 Swift 写的 iOS 平台插件实现，在 Dart 端接到现有的 `CoreController`，作为新的 iOS 分支。
- **配置和模块文件**放在 App Group 共享目录里。扩展启动时就能读到，所以 App 不在前台时隧道也能独立启动。
- **独立启动：** App 每次下发配置时，把这次 `config.apply` 的参数和隧道的网络设置（路由、DNS、MTU）存一份进 App Group。扩展启动时按这份记录加载，App 连上后发现版本不同再重新下发。第 0 阶段的探路包已经这样从 App Group 加载过配置。
- **扩展自己记下启动时用的设置**（第 0 阶段验证过）：App 用这份记录判断运行中的隧道要不要重启。没有记录时，比如旧版拉起的隧道，也提示重启。

### 5.2 Concord 侧的改动（hx-dev）

1. `concord-ios` 开启 `concord-engine` 的 `script` 特性。
2. 拆分 iOS 宿主配置，给出两档：
   - `ios`（证书版，严格档）：`mitm: true`，内存预算仍按 50 MiB 设计，同时收紧 MITM 限额：脚本并发数、脚本内存、单次处理的最大报文、证书缓存条数、抓包上限；
   - `ios_extended`（巨魔版，扩展档）：在系统确实放宽了内存上限时使用，预算和限额按放宽后的值设定。
   - 具体数值要在第 0 阶段实测后登记进 `.agents/reference-choices` 的 Tunables 表。
3. 由宿主选择用哪一档：`ConcordIosOptions` 增加一个字段，或者由扩展根据实际拿到的内存上限传入。
4. **降级而不是被杀：** 内存逼近上限时，按顺序依次暂停新脚本、跳过 MITM 解密（直接透传）、收紧连接表。这些动作通过 events 流通知 App，界面上给出提示。Concord 已有内存看门狗（`crates/engine/src/oom.rs`），这里是在它上面接入 MITM 的分级降级。
5. 所有新逻辑都要有在 macOS 或 Linux 主机上可以运行的测试，和 `bins/ios` 现在的做法一致。
6. 五个魔改协议都已在 hx-dev 实现并启用（见 FlClashHX 0.9.6-hx.1 起的 Concord 内核线）。`HostProfile::ios()` 只限制连接表、缓冲区、窗口和内存预算，不会关闭任何协议，所以第 1 阶段对协议只需接线和验证，不需要新写协议代码。
7. 注意：MITM 的默认限额是按桌面定的，远超 50 MiB。例如脚本内存默认约为 12 × 4 × 10 MiB，报文缓冲 80 MiB，抓包 64 MiB。两档 iOS 配置都必须显式给出自己的限额，不能沿用默认值。
8. 联动方式（实现者的决定）：Concord 改动先合进 fork 的 hx-dev 并推送，FlClashHX 再更新 `concord` 子模块指针，和现在的做法一致，不单独打 Concord tag。第 0 阶段的探路代码放在两个仓各自的临时分支上，不合入 hx-dev 或 main。

### 5.3 巨魔版放宽内存上限

- 思路：巨魔允许写入任意权限，扩展可以借助私有的内存管理权限（例如 `com.apple.private.memorystatus`），调用 `memorystatus_control` 调高自己的 jetsam 上限。
- **这一点必须先在用户设备上验证**（第 0 阶段）：权限名、调用方式、能调到多少，以及在 iOS 16.3.1 上是否真的生效。
- **用户决定：** 巨魔版 IPA 必须在未越狱的巨魔设备上也能用。越狱只是额外的加强手段：设备已越狱时，可以用越狱的方式把上限调得更高，以后也可以单独出越狱 deb 包。
- **达标线（用户决定）：** 扩展档的内存上限要能放宽到 **100 MiB 以上**。
- 如果巨魔自身的手段放不到 100 MiB，就回到用户那里重新确认目标，届时再讨论越狱方案或降低目标。
- **第 0 阶段实测（2026-12-26，iPhone 12 Pro，iOS 16.3.1，巨魔 + 越狱）：**
  - 放宽上限成功，已达标：扩展用 `memorystatus_control` 申请 200 MiB，返回 0，回读也是 200 MiB（`limit requested=200 result=0 readBack=200`）。
  - 交给 Concord 的预算：`memory_limit` 为 192937984 字节（回读值减 16 MiB，约 184 MiB），安全余量 8 MiB。
  - 扩展启动到加载配置之前，footprint 为 2.9–3.3 MiB。
  - 从“文件”导入配置正常（实测文件 361 KB）。
  - **第 1 轮（MITM 关，2026-12-27）：**
    - 加载完整配置后约 14 MiB；
    - 连续运行约 1 h 56 min（6943 s），峰值 23.0 MiB；
    - 另外几次较短的运行，峰值在 19.2–28.2 MiB 之间；
    - 没有出现 Jetsam 或断连。
  - **第 2 轮（MITM 开，2026-12-28）：**
    - 启用 5 个圈X 去广告模块（微博、网易云音乐、高德、什么值得买、YouTube），带脚本；
    - 峰值 27.1 MiB，远低于 184 MiB 的预算。
    - 这一轮报文上限只有 1 MiB。YouTube 的 `/player`、`/next`、`/browse` 响应经常超过 1 MiB，脚本跳过了这些响应，广告就漏了出来。
    - 把报文上限提到 8 MiB 之后的峰值还要复测。
  - 结论：50 MiB 对证书版来说可以撑住规则和小报文脚本，但处理不了大报文。巨魔版的内存余量很大，限额由报文大小决定，而不是由内存决定。

### 5.3a 证书版的功能下限（用户决定）

- 证书版必须守住 50 MiB，以不被系统杀掉为第一优先。
- 尽量让脚本默认可用。如果实测放不下，证书版默认只开启规则类功能：重写、拒绝、重定向、改请求头；脚本由用户在设置里手动开启，开启时提示可能断连。

### 5.3b 脚本接口范围（用户决定）

- 第 2 阶段必须支持：`$notification` 系统通知（扩展发本地通知，App 首次启动时申请通知权限）、`cron` 定时脚本（VPN 开着时执行，不另做后台保活）、`$persistentStore` 持久化，以及 Concord 现有的 `$httpClient`、`$done` 等接口。
- 以后再做：Surge 风格的面板（Panel）和快捷开关（Tile）。
- 验收样本：用户没有给出具体清单，由实现者挑选一组常见的公开模块，覆盖去广告、解锁、签到三类，Surge、Loon、圈X 格式各至少一个。清单写进第 2 阶段的验证清单，用户可以随时补充或替换。

### 5.3c 两档的 MITM 限额与取舍（第 0 阶段实测后定）

探路包按 Concord 拿到的内存预算选档：预算达到 128 MiB 时用扩展档，否则用严格档。第 1 阶段的 `ios` 和 `ios_extended` 沿用这两组值，并登记进 Tunables 表。

| 限额 | 严格档（证书版，50 MiB） | 扩展档（巨魔版，约 184 MiB） |
|---|---|---|
| 单次处理的最大报文 `max-body-size` | 1 MiB | 8 MiB |
| 报文缓冲 `body-buffer`（2 × 报文 × 并发） | 2 MiB | 16 MiB |
| 脚本内存 `script-memory` | 16 MiB | 96 MiB（12 × 报文） |
| 脚本并发 | 1 | 1 |
| 证书缓存 | 64 | 64 |
| 会话上限 | 64 | 64 |
| 抓包 | 1 条，64 KiB | 1 条，64 KiB |

**严格档的真机验证：** 第 0 阶段补测一轮。在巨魔包里关掉放宽内存上限，内存上限保持系统给扩展的值，MITM 用严格档限额，看峰值离上限还有多远、会不会被系统杀掉。结果出来后补进这里。

**取舍：**

- **证书版保守：** 证书版只有约 50 MiB，第 2 轮的峰值已经到 27 MiB。再给一次 8 MiB 的报文，加上解码和脚本里的副本，就可能被系统杀掉，所以严格档保持 1 MiB。代价是 YouTube 这类大响应会被跳过：请求原样放行，广告可能漏出来，日志会写明跳过原因、报文长度和 Content-Encoding。证书版要在界面或说明里告诉用户这一点。
- **巨魔版放宽：** 8 MiB 能覆盖实测里 YouTube 的响应。脚本内存按 12 倍报文估算，留给 JSON 解析和修改后的副本。扩展档合计不超过 120 MiB，在 184 MiB 的预算里仍留有余量。
- **以后可以按余量动态调整**，比如根据当前占用决定这次是否处理大报文。第 1 阶段先用固定的两档，不做动态调整。
- **压缩：** Concord 只解码 identity、gzip、deflate。需要改写报文时，内核会把请求的 Accept-Encoding 改成 identity，所以 br 压缩的响应一般不会出现；真出现时按“编码不支持”跳过并记日志。

### 5.4 MITM 证书

- CA 证书由 Concord 生成，App 负责导出。
- 安装走标准流程：用户下载描述文件，在“设置”里安装，再到“关于本机 → 证书信任设置”里开启完全信任。App 内提供分步引导，并能检测证书是否已经被信任。
- 检测方法（第 0 阶段验证过的做法）：让 Concord 用 CA 签一张测试主机的叶证书，再在扩展里用 `SecPolicyCreateSSL` 和 `SecTrustEvaluateWithError` 评估。系统信任这张叶证书，就说明 CA 已经开启完全信任。

### 5.5 打包与分发

由 GitHub Actions 在 macOS 机器上构建，产出两个 IPA，跟随 FlClashHX 的正常发版一起发布：

- `FlClashHX-<版本>-ios-trollstore.ipa`：
  - 用 ldid 伪签名，写入完整权限：Packet Tunnel、App Group、Keychain 共享，以及第 5.3 节验证过的内存权限；
  - 做法参考我方 sing-box 的 `package_ipa.sh`。
- `FlClashHX-<版本>-ios.ipa`：
  - 不签名或临时签名，只带标准权限，供用户自己重签；
  - 发布说明里写明重签要求：证书必须带 Network Extension 权限；App Group 和 Bundle ID 会被重签工具改写，App 运行时要读取实际的 App Group 名称，不能写死。
  - **要兼容的重签工具（用户决定）：** Sideloadly、ESign 和 LCsign 是必测组合（三个都是用户常用的工具）。App 和扩展在运行时从自身签名的权限里读取实际的 App Group，读不到时退回到按 Bundle ID 推算的约定名称，并在界面上提示重签可能有问题。其他工具（AltStore、zsign 等）尽量兼容，但不列入必测。
- **内置根证书（第 0 阶段发现）：** Concord 在 iOS 上读不到系统根证书，只信任编译时嵌入的 `concord/assets/ca-certificates.crt`。这个文件在仓库里是空的占位文件，所以 iOS 构建必须像 `build.yaml` 那样先取回固定版本的证书包（`CA_BUNDLE` 加 sha256 校验）。证书包为空时构建要直接失败，否则 GeoIP 下载、带 TLS 的节点和订阅下载都会报 UnknownIssuer。
- **权限文件（第 0 阶段发现）：** App 和扩展的权限都必须带 `application-identifier` 和 `com.apple.developer.team-identifier`，值与 Bundle ID 对应。缺了这两项，nesessionmanager 会丢弃 App 发给扩展的消息（`sendProviderMessage`），策略组读不出来。巨魔版用占位团队号，证书版由签名替换成真实值。
- **内核静态库的构建（第 1 阶段定）：** 由脚本用 cargo 预先编译，打包成 xcframework，扩展直接链接，不在 Xcode 的构建阶段里调用 cargo。
  - 脚本做的事：开启 `script` 特性；设置 `IPHONEOS_DEPLOYMENT_TARGET=16.0`；给 QuickJS 的 bindgen 指定 iPhoneOS 的系统头文件目录；取回根证书包并校验，取不到就失败。
  - CI 按内核子模块的提交号缓存这个 xcframework。只改 Dart 或 Swift 的构建可以跳过 20 多分钟的 Rust 编译，这在 macOS 机器紧张时最管用。
  - App 和扩展链接同一个 xcframework。Dart 通过 `DynamicLibrary.process()` 查找 `concord_open` 等符号，链接时要防止这些只被 Dart 动态查找的符号被裁掉。
  - 现有的 `setup` 构建钩子在 iOS 上不再编译内核，改用这个 xcframework；`native` 插件里只能在桌面用的部分要跳过。
- 使用独立的 Bundle ID 前缀，可以和 SFI-HX 同时安装。
- 最低版本 iOS 16.0，设备支持 iPhone 和 iPad。
- 发布说明保持现有规则：英文加中文，不出现私有协议名。

### 5.6 版本兼容

- 部署目标是 iOS 16.0。用到 16 以上才有的 API 时，必须按系统版本判断、提供降级。
- 巨魔版只能在巨魔支持的系统上安装，这一点写进发布说明。
- 界面在 iPhone 和 iPad 上都要可用：iPad 用现有的宽屏布局，支持横屏和分屏。

## 6. 分阶段

| 阶段 | 内容 | 完成标志 |
|---|---|---|
| 0 探路（一次性代码） | 最小的 Packet Tunnel 扩展 + `libconcord_ios.a`（开启脚本）；在用户设备上测基础内存、开启 MITM 和脚本后的内存，并验证巨魔版能否放宽内存上限 | 得到实测数据，确定严格档和扩展档的数值；不保留这部分代码 |
| 1 巨魔版：代理可用 | iOS 工程、扩展、平台插件、App 和扩展通信、订阅、节点切换、五个魔改协议，暂不开 MITM | 用户设备上能正常代理，日常可用 |
| 2 巨魔版：MITM 和脚本 | 开启 MITM、证书引导、模块导入、脚本、内存降级 | 常用的 Surge、Loon、圈X 模块能在设备上跑通 |
| 3 证书版 | 严格档、可重签的 IPA、运行时读取 App Group | 用户重签后可用，在严格档下不会被系统杀掉 |
| 4 打磨 | iPad 适配、发布流程合并进 build.yaml、文档 | 跟随正式版一起发布 |

每个阶段结束都要经过用户真机验证，才进入下一阶段。

## 7. 测试

- **Concord：** iOS 宿主配置、限额和降级逻辑的单元测试，在 Linux 上离线运行，沿用现有的验证流程（fmt、clippy、`cargo test -p`、xtask）。
- **Dart：** 新的 iOS 分支沿用现有的测试框架，测试由 CI 跑。
- **真机：** 用户设备，借越狱环境通过 SSH 查看扩展日志、jetsam 记录和内存曲线。每个阶段给出一份验证清单。
- **回归：** 每次改动 Concord 都要确认安卓和桌面的 CI 仍然全部通过。

## 8. 留给实现者决定的

- Swift 平台插件的具体结构和命名；
- iOS 工程放在 `ios/` 目录，采用 Flutter 的标准布局；
- 构建 `libconcord_ios.a` 的方式：Xcode 构建阶段调用 cargo，或者在 CI 里预先编译成 xcframework，二选一；
- 发布产物在 build.yaml 里的具体接入方式，前提是保持 macOS 机器排不上时能切换；
- 第 0 阶段测量的具体方法。

## 9. 以后可以再加的

- 越狱 rootless deb 包：用户设备已越狱，越狱环境可以更容易地放宽内存上限；
- 桌面小组件、快捷指令；
- 把 iOS 构建并入每次正式发版的固定流程。
