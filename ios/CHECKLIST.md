# iOS 1a 真机验证清单

这一版只验证 App 本身和 App 里的内核，不含 VPN。设备：iPhone 12 Pro，iOS 16.3.1，巨魔。

## 安装

1. 在 GitHub Actions 的 `ios` 工作流里下载任一 `FlClashHX-ios-trollstore-<机器>` 产物，解压得到 `FlClashHX-ios-trollstore.ipa`。
2. 用巨魔安装。图标应为 FlClashHX 的图标，名称为 FlClashHX。
3. 与探路包（FlClashHX Probe）可以同时存在，互不影响。

## 检查项

| # | 操作 | 预期 |
|---|---|---|
| 1 | 打开 App（空配置和真实配置各看一次） | 不闪退；手机语言为简体中文时界面是中文；首页显示仪表盘卡片，不是整页灰色；状态卡能显示出口 IP、归属和组织；内网 IP 卡显示本机地址，没有网络时显示“无网络”，不会一直是占位条 |
| 2 | 首页点启动按钮（空配置和真实配置各点一次） | 1a 包：顶部提示“VPN 将在下一版 iOS 构建中接入……”，停留约 5 秒。1b 包起这条提示已去掉，改为下面 1b 第 2 项 |
| 3 | 配置页用链接导入订阅 | 导入成功，能看到节点数量 |
| 4 | 配置页从“文件”导入一个 YAML | 导入成功 |
| 5 | 从剪贴板导入链接 | 导入成功 |
| 6 | 扫码导入（首次会弹相机权限，说明文字为中文） | 能扫到二维码并导入 |
| 7 | 预览订阅，切换当前配置 | 预览能打开，切换后首页显示新配置名 |
| 8 | 策略组页 | 能列出策略组和节点（App 里的内核已加载配置） |
| 9 | 自定义配置里编辑一个节点，生成分享链接，再把链接粘贴导入 | 生成和解析都成功 |
| 10 | 设置里浏览各页面 | 不出现托盘、热键、开机自启、安卓 VPN 等不适用于 iOS 的入口；点开任何页面不闪退 |
| 11 | 退到后台 1 分钟再回来 | 不闪退，数据还在 |
| 12 | 工具 › 证书，点“安装到系统”，读完弹窗再点一次 | 跳到 Safari，提示“此网站正尝试下载一个配置描述文件”，点“允许”后显示“已下载描述文件” |
| 13 | 设置 › 已下载描述文件 › 安装；再到 设置 › 通用 › 关于本机 › 证书信任设置，打开这张证书的开关 | 描述文件名就是证书页上的证书名；回到 FlClashHX 后证书状态变为“已信任” |
| 14 | 证书页点“导出证书”，存到“文件” | 不报错，提示导出成功；“文件”里有 `FlClash CA.crt` |

## 回传

- 每一项是否符合预期；不符合的附截图。
- 若闪退：打开系统“设置 → 隐私与安全性 → 分析与改进 → 分析数据”，找 `Runner` 开头的最新记录，分享给我。
- 若某页报错或显示灰色：截图，并取 App 数据目录下的 `Library/Application Support/logs/flutter_errors.log`（满 256 KB 时旧内容移到 `flutter_errors.log.1`）。每条错误以 UTC 时间开头，后面是出错的位置、错误内容和调用栈。
- 证书：1a 还没有 VPN，这张 CA 现在不会被用来解密；它和探路包的 CA 不是同一张，两张可以同时装、同时信任，互不影响。

---

# iOS 1b 真机验证清单（接入 VPN）

这一版 App 会启动系统 VPN，流量走隧道扩展里的内核。1a 还没测完的项照常测，不受影响。

## 安装与准备

1. 下载 `ios` 工作流里最新的 `FlClashHX-ios-trollstore-<机器>` 产物，用巨魔**覆盖安装**（不要先删除旧版，否则测不到数据迁移）。
2. 找 App Group 目录（SSH 里执行）：
   `grep -l group.io.github.aboluomathh.flclashhx /var/mobile/Containers/Shared/AppGroup/*/.com.apple.mobile_container_manager.metadata.plist`
   输出所在的目录就是 `<App Group>`。App 数据在 `<App Group>/home/`，下文的日志和记录文件都在这里面。

## 检查项

| # | 操作 | 预期 |
|---|---|---|
| 1 | 覆盖安装后打开 App | 1a 导入的配置、当前配置、设置都还在。`<App Group>/home/.adopted` 存在；App 原来的 `Library/Application Support` 已改名为 `Application Support.1a-backup`（这是迁移前的备份，先不要删）。装包时 VPN 还连着的话，App 会把旧版隧道断开重连一次（`ios_start.log` 里有 `tunnel from another build, starting it again`），之后 `tunnel.log` 的 `tunnel start` 行里 `commit=` 和这次产物的提交号一致 |
| 2 | 第一次点启动 | 系统弹出“添加 VPN 配置”。选“允许”：状态变成运行中，Safari 能打开网页。再在“设置 → 通用 → VPN 与设备管理”里删掉 FlClashHX 的 VPN 配置，回 App 点启动并选“不允许”：顶部提示需要允许添加 VPN 配置，状态回到未运行，不会一直转圈 |
| 3 | 运行中看出口 IP；在策略组里换一个节点；测延迟 | 出口 IP 是节点的 IP；换节点后出口 IP 跟着变；延迟有数字 |
| 4 | 连接页、日志页、首页流量 | 连接页有连接，日志页有内容，流量数字在走；首页没有“未能启动的服务”的红色提示（例如 DNS 服务器地址已被占用） |
| 5 | 运行中退到后台 5 分钟再回来 | 状态仍是运行中，策略组能切换，切换后生效 |
| 6 | 在“设置 → VPN”里关掉 FlClashHX | App 在几秒内显示未运行，不报错。再在“设置”里打开它（不打开 App）：Safari 能上网。之后打开 App：显示运行中，策略组可操作 |
| 7 | App 里关掉 VPN 再打开；运行中切换到另一个配置 | 点停止后 VPN 一直保持断开，不会自己再连上；点启动后 `ios_start.log` 里只有一次 `vpn start asked`、一次 `core moving to the tunnel`（后面跟一次 `engine start asked` 是正常的），`flutter_errors.log` 没有新的 `the tunnel closed`。切换配置后新配置生效（策略组和出口 IP 跟着变） |
| 8 | 探路包和 FlClashHX 来回切换，**每个方向至少 3 次** | 用户决定不测（探路包不再测试），见下面的细项 |
| 9 | 内存峰值记录（连续使用 1 小时） | 见下面的细项。0e44ea18 实测 65 分钟通过：上限一直是 200，每分钟内存 17 MiB，没有被系统断开 |

### 第 8 项：两个 VPN 来回切换

> 用户决定不测：探路包不再测试，本项跳过。已观察到的现象：FlClashHX 接管 VPN 后，系统把探路包的 VPN 配置停用，再从探路包 App 里启动会直接失败，探路包的扩展不会被拉起。探路包不修。

- FlClashHX 运行中，打开探路包的 VPN：FlClashHX 在几秒内显示未运行，不报错。
- 再在 FlClashHX 里点启动：探路包的 VPN 被系统断开，FlClashHX 正常连上并能上网。
- 在“设置 → VPN”里直接在两者之间切换，结果和上面相同。
- 整个过程中两个 App 都不闪退；FlClashHX 的配置和策略组选择不丢。

### 第 9 项：内存峰值

- 连续使用 1 小时，其中看一段视频、测一次速，并在 VPN 连着时把 App 彻底关掉再打开一次（这时 App 会把配置重新下发给隧道，是内存的一个高点）；过程中 VPN 没有被系统断开。
- 结束后读 `<App Group>/home/ios/memory.json`（`peak_mib` 是隧道启动以来的峰值，取内核记录的值，包括两次采样之间和刚连上时的高点；`limit_mib` 是上限，单位 MiB），以及 `<App Group>/home/logs/tunnel.log` 里以 `memory` 开头的行（每分钟一行）。每分钟那行的 `limit` 应一直是 200；系统把上限改回 50 时，日志会出现 `memory limit reset by the system to 50; raised again result=.. readBack=..`，其中 `readBack=200` 表示已重新提升成功。隧道连上后的前 10 秒，内存每变化 4 MiB 记一行 `memory step footprint=.. limit=..`，用来对照 `ios_start.log` 看是哪一步让内存上涨。
- 如果中途 VPN 自己断了：到“设置 → 隐私与安全性 → 分析与改进 → 分析数据”，找 `JetsamEvent` 开头、时间对得上的记录，一并回传。

## 回传

- 每一项的编号和是否符合预期，不符合的附截图。
- `<App Group>/home/logs/tunnel.log`（满 1 MiB 时旧内容在 `tunnel.log.1`）、`<App Group>/home/ios/memory.json`、`<App Group>/home/logs/flutter_errors.log`。
- `<App Group>/home/logs/ios_start.log`：App 这边每次启动 VPN 的各步耗时（系统加载、保存、读回、发起连接，隧道连上，切到隧道内核，引擎启动），配上点启动到显示运行中大约几秒，一起回传。
- `tunnel.log` 和 `ios_start.log` 里出现的链接只保留协议和主机名（订阅令牌、节点密码会被去掉），也不记录通信令牌和配置内容；发之前仍建议扫一眼。


# iOS 1c 真机验证清单（日常可用）

这一版加了自动连接开关、中文的启动和停止原因、隧道设置改变后的重连提示，测延迟失败时日志里会写原因。安装方法同 1b：下载 `ios` 工作流里最新的 `FlClashHX-ios-trollstore-<机器>` 产物，覆盖安装。

## 检查项

| # | 操作 | 预期 |
|---|---|---|
| 1 | 自有协议逐个记录（用自己的节点） | 见下面的细项 |
| 2 | SOCKS5-over-WS | 用户决定跳过真机测试，以自动化测试为准，见细项 |
| 3 | 自动连接 | 见细项。启动一直失败时（例如配置有错），VPN 图标不会反复闪：App 会关掉按需连接 |
| 4 | 中文提示 | 在“设置 → 通用 → VPN 与设备管理”里删掉 FlClashHX 的 VPN 配置，回 App 点启动并选“不允许”：提示是中文。再允许并连上，然后打开飞行模式点停止：VPN 断开，如有提示也是中文 |
| 5 | 隧道设置改变的提示 | 运行中在“工具 → 网络”里改 MTU：顶部出现“隧道设置已改变，重新连接 VPN 后生效”；改回原值、或只改规则和节点时不出现。断开再连上后提示的设置生效。c0e195a0 实测通过：MTU 9000→1500 出现中文提示，快照的 revision 跟着增加，隧道没有被强制重启 |
| 6 | 内存跳变数据 | 一次正常启动后回传 `ios_start.log`，应有 `config sent to the tunnel` 和 `config applied on the tunnel after ..ms`；同时回传 `tunnel.log` 里隧道连上后前 10 秒的 `memory step` 行，以及 `memory.json`。c0e195a0 实测：跳变出现在 App 接管后第二次下发配置时（21→33 MiB，约 5 秒回落到 21），memory.json 峰值 39，上限 200；接管时跳过重复下发记作后续 |
| 7 | 正常使用 24 小时 | 见细项 |

### 第 1 项：自有协议

| 协议 | 配置里怎么认 | 记录 |
|---|---|---|
| VLESS-EH | `type: vless`，带 `e: true` 或 `h:`；两个都不带的是普通 VLESS | 17 个节点都带 `e: true` 和 `h:`。日本节点在 cfe50d14 上实测通过：切换后立即生效，没有报错，内存 18–20 MiB |
| SS2022 兼容扩展 | `type: ss`，2022 系列加密，带 `e: true` 或密码以 `#BLACKSTONE` 结尾（只看结尾，不用回传密码） | 8 个节点的密码都以 `#BLACKSTONE` 结尾。香港节点在 cfe50d14 上实测通过，结果同上 |
| 自定义 XHTTP | `type: xhttp` | 香港节点在 cfe50d14 上实测通过 |
| OneSocks | `type: os` | 埃及节点在 cfe50d14 上实测通过 |
| SOCKS5-over-WS | `type: socks5`，带 `network: ws` | 见第 2 项 |

- 怎么确认走的是扩展：日志里没有专门标明扩展的一行。扩展由配置字段直接选定，没有退回普通协议的分支：
  - `#BLACKSTONE` 在算密钥之前去掉，按普通 SS2022 去连，密钥对不上，服务器会拒绝；
  - VLESS-EH 的握手里多带一段，服务器只认这种握手。
  - 所以这类节点能连通、出口 IP 正确，就说明扩展生效了。
- 每个协议记三项：是否连通、出口 IP 是否正确、测延迟的数字或失败原因。
- 测延迟显示“失败”时（先打开“日志捕获”，日志等级不要设成只看错误），到日志页搜 `delay test failed`。这一行只在 App 的日志页里，不写文件；App 在后台时不收日志。复制 `type=` 和 `reason=` 两段回传。这一行里服务器地址、IP 和端口已替换成 `<server>`，其他域名（SNI、证书上的名字等）替换成 `<host>`。显示“超时”的不会记。
- 主流协议（trojan、AnyTLS、普通 VLESS 等）顺带各记一两个。

### 第 2 项：SOCKS5-over-WS

- 用户决定不在真机上测，记为“跳过”。
- 以自动化测试为准：Concord 的 `connect_over_ws_carries_socks5_and_data` 在进程内起一个走 WS 的 SOCKS5 服务端，经它收发数据。FlClashHX 的 build 工作流每次推送都会跑 Concord 的全部测试，其中就有这一项。
- 以后想补测：在同一局域网的电脑上运行 gost，执行 `gost -L "socks5+ws://:18080"`。然后在配置里加一个节点：`{name: ws-test, type: socks5, server: <电脑的局域网 IP>, port: 18080, network: ws, ws-opts: {path: /ws}}`。路径以 gost 启动时的输出为准。切到这个节点，看网页能不能打开。

### 第 3 项：自动连接

- “工具 → 常规”里，“自动运行”下面有“自动连接”，默认关。打开后点一次启动。
- 进出飞行模式不会拆掉隧道，测不到重连。改用结束扩展进程（越狱机，SSH 里执行）：
  `ps -ax | grep '[T]unnel.appex'` 找到隧道扩展的进程号，再 `kill -9 <进程号>`。同一轮最多做两三次，系统对反复崩溃的扩展会推迟重连。
  - App 在前台时：VPN 在几秒到十几秒内自己连上；App 先显示未运行，随后回到运行中。`ios_start.log` 依次有 `stop left to the system: the tunnel ended`、`vpn started outside the app`、`core moving to the tunnel`；`tunnel.log` 有新的 `---- tunnel start`。
  - App 彻底关掉时：VPN 同样自己连上，之后打开 App 显示运行中。
  - 关掉开关后再结束一次扩展进程：VPN 保持断开，App 显示未运行。
- 重启手机，不打开 App：VPN 自己连上（可选，不方便时跳过）。
- 在 App 里点停止：VPN 保持断开，1 分钟内不会自己连回来；再点启动后自动连接恢复。
- 系统行为：在“设置 → VPN”里手动断开时，iOS 会同时关掉按需连接，之后**预期不会**自己连上；App 里的开关仍显示打开，下次在 App 里点启动后恢复。请记下实际看到的结果。

### 第 7 项：正常使用 24 小时

- 正常用手机，不刻意操作。
- 结束后回传：
  - `tunnel.log` 里每分钟的 `memory` 行。最后 1 小时的平均值减去第 1 小时的平均值，超过 10 MiB 记为“持续上涨”；
  - 有没有意外出现 `stop reason=` 或 `---- tunnel start`；
  - `memory.json`；
  - “分析数据”里有没有 `JetsamEvent`，或 Tunnel、Runner 的崩溃记录；
  - 期间有没有感觉断线。

## 回传

- 同 1b：每一项的编号和是否符合预期；`tunnel.log`、`ios_start.log`、`memory.json`、`flutter_errors.log`。
- VPN 没启动时，App 会把扩展留下的错误码 `<App Group>/home/ios/last_failure.json` 翻成中文提示。这个文件只有错误码和时间，可以一起回传。

# iOS 2 真机验证清单（MITM 和脚本）

这一版的隧道里打开了 MITM：改写、脚本、定时任务都在隧道里跑，App 不开着也照常工作。脚本用 `$notification.post` 发的通知由隧道发成系统通知：点开时先回到 App，App 显示完整链接，确认后才打开。安装方法同 1b，覆盖安装，不要删 App，HTTPS 解密、证书和模块都会保留。

## 准备

- MITM 页的 HTTPS 解密保持打开，证书显示“已信任”。
- 自写的验证模块，Surge 版和 Loon 版内容相同，两个不要同时开，各测一轮：
  - Surge：`https://raw.githubusercontent.com/ABOLUOmathh/FlClashHX/feat/ios/ios/mitm-check/check.sgmodule`
  - Loon：`https://raw.githubusercontent.com/ABOLUOmathh/FlClashHX/feat/ios/ios/mitm-check/check.plugin`
  - 用“从链接添加”导入。脚本是同目录的 `check.js`：每 5 分钟计数一次，请求一次 `https://httpbin.org/get` 并发通知；同时把 `httpbin.org/get` 的返回改写成带 `"flclashhx": "rewritten"`。
- 验收样本。仓库里不写第三方模块的链接和作者，具体链接随出包说明给出：

| 类别 | 格式 | 模块 |
|---|---|---|
| 去广告 | 圈X | 微博、YouTube、高德各一个去广告模块 |
| 去广告 | Surge | 一个 YouTube 增强模块 |
| 改写和脚本 | Loon | 上面的 `check.plugin` |
| 签到（数据和持久化） | Surge、Loon、圈X | BoxJs 的三种格式 |
| 定时、通知、持久化 | Surge | 上面的 `check.sgmodule` |

- 按用户的决定，不用绕开平台限制的模块（包括 TestFlight 区域限制）做样本。

## 检查项

| # | 操作 | 预期 |
|---|---|---|
| 1 | 证书和通知权限 | MITM 页显示“已信任”。第一次有“已启用并且带脚本”的模块时，系统弹出通知权限，选“允许”。手机上已经开着带脚本的模块，所以升级后第一次打开 App 就会弹；之后不再弹 |
| 2 | YouTube（重点） | 见细项 |
| 3 | 验证模块 | 见细项 |
| 4 | 每个验收样本 | 导入成功；记下规则条数，以及 App 列出的不支持的行；在对应的 App 里生效（微博、高德没有开屏广告；BoxJs 打开 `http://boxjs.com` 能看到页面） |
| 5 | 运行中改模块 | VPN 连着时开一个模块、关一个模块：不重启 VPN 就生效（例如关掉验证模块后，httpbin 不再被改写） |
| 6 | 从“设置”打开 VPN | App 彻底关掉，在“设置 → VPN”里连上：httpbin 照样被改写，5 分钟内照样收到通知 |
| 7 | 重新生成证书 | VPN 连着时在 MITM 页重新生成证书，按引导安装并完全信任新证书，不重启 VPN：Safari 打开 httpbin 仍被改写，没有证书错误 |
| 8 | 内存 | 见细项 |
| 9 | 日志 | MITM 的改写日志里能看到接口的主机和路径（例如 `youtubei.googleapis.com/youtubei/v1/browse`），看不到 `?` 后面的内容；路径里像账号、编号、令牌的一段显示成 `<id>` |

### 第 2 项：YouTube

- 已有的 YouTube 模块保持打开，在 YouTube App 里播放几个视频：没有贴片广告；刷 Shorts 也没有广告。
- QUIC 必须被拦住（UDP 443），否则解密不到。MITM 的 `auto-quic-block` 默认开着：
  - 日志等级调成 debug 后，日志页里有 `--> s.youtube.com:443 failed: QUIC dropped for MITM`、`--> youtubei.googleapis.com:443 failed: QUIC dropped for MITM` 这样的行，说明 QUIC 被拦住了。同一个来源和目标 30 秒内只记一行，下一行末尾的 `(N more since the last such line)` 是这段时间里被合并的次数；
  - 日志里 `youtubei.googleapis.com` 的请求都经过 MITM；
  - 连接页里看不到 YouTube 相关主机（`googlevideo.com`、`youtubei.googleapis.com` 等）的 UDP 443 连接。
- 如果仍看到 UDP 443：把连接页截图回传，再临时在配置的规则最前面加一条 `AND,((NETWORK,UDP),(DST-PORT,443)),REJECT`，重测一次并记下结果。

### 第 3 项：验证模块

- Safari 打开 `https://httpbin.org/get`：返回里有 `"flclashhx": "rewritten"`。
- 5 分钟内收到标题为“FlClashHX 验证”的通知：副标题以脚本名开头，例如 `flclashhx-cron · 第 1 次`；正文是 `HTTP 200`。点开通知先回到 App，App 里没有要打开的链接。
- App 彻底关掉后，下一次通知照样到达。
- 次数一直往上加，重启 VPN 后不归零。
- 通知时间是北京时间的整 5 分钟（定时按本地时区）。
- App 在前台时只出现 App 顶部的横幅，不会再弹一条系统横幅；这条通知照样进通知中心。

### 第 8 项：内存

- `tunnel.log` 里有一行 `mitm on budgetMiB=`，数字应不小于 176，这样走的是宽松档（预算不到 176 MiB 时走严格档：单个响应体最多 1 MiB，脚本内存 16 MiB，jq 改写的解析树 8 MiB）。这台手机的预算应是 184。
- YouTube 连续播放 10 分钟，记下 `memory.json` 的 `peak_mib`。
- 模块里有 `http-response-jq` 改写的（导入后在模块详情里能看到），对着它改写的接口刷一会儿：VPN 不断开。日志里出现 `a jq parse tree of about ... passes on as it came` 时，说明这次响应太大没改写，记下次数。
- 如果顶部出现“内存不足”一类的横幅，记下时间和原文。

## 回传

- 同 1c：每一项的编号和是否符合预期；`tunnel.log`、`ios_start.log`、`memory.json`、`flutter_errors.log`。
- 另外回传：通知的截图；`<App Group>/home/mitm/store.json` 的大小（不用传内容）。

# iOS 3 真机验证清单（证书版和模拟重签）

同一次 CI 运行出三个包：`FlClashHX-ios-trollstore.ipa`（巨魔版）、`FlClashHX-ios.ipa`（证书版，不带放宽内存上限的权限）、`FlClashHX-ios-resign-sim.ipa`（模拟重签，换了 Bundle ID、App Group 和团队号）。手上没有签名证书，所以证书版用巨魔安装来测严格档，重签用模拟包来测。

## 第 1 项：严格档内存

- 用巨魔把 `FlClashHX-ios.ipa` 覆盖安装到现有的巨魔版上（同一个 Bundle ID，数据保留）。
- `tunnel.log` 里 `limit requested=... readBack=50`，接着是 `mitm on budgetMiB=default`，不再是 `budgetMiB=184`。
- 打开 MITM 页，区块底部有“这个版本的扩展内存上限约 50 MiB”的提示。
- 开着现有的模块，YouTube 连续播放 10 分钟、刷 Shorts；Safari 打开 `https://httpbin.org/get` 仍有 `"flclashhx": "rewritten"`；等到两次定时通知。
- 记下 `memory.json` 的 `peak_mib` 和 `limit_mib`（应是 50）；确认隧道 pid 没变、系统没有 jetsam 记录。
- 测完用巨魔版覆盖回来，`tunnel.log` 里回到 `budgetMiB=184`。

## 第 2 项：模拟重签

- 用巨魔安装 `FlClashHX-ios-resign-sim.ipa`，和巨魔版并存，桌面多一个 “FlClashHX Sim”。
- Sim 的 `ios_start.log` 里有 `app identity group=group.io.github.example.resigned derived=false tunnel=io.github.example.resigned.tunnel tunnelGroup=group.io.github.example.resigned`（`tunnelGroup` 是 App 从扩展的签名里读到的）；Sim 的 `tunnel.log` 里有 `app identity group=group.io.github.example.resigned keychain=RESIGNED01.io.github.example.resigned derived=false`。App 顶部没有 App Group 相关的横幅。
- 巨魔版升级到这个包后，首页照常能看到策略组（App 和扩展的令牌改为以 App Group 里的文件为准，第一次会从钥匙串里取原来的令牌写进文件）。
- 系统设置的 VPN 列表多一条 Sim 的配置，巨魔版的配置还在，两边都能各自连上。
- 在 Sim 里导入一个订阅，连上后能代理；首页能看到策略组和延迟（说明 App 和扩展之间的令牌正常）。
- 两个 App 的订阅、日志互不影响：巨魔版里看不到 Sim 导入的订阅，反过来也一样。

## 回传

- 每一项是否符合预期；两边的 `tunnel.log`、`ios_start.log`、`memory.json`。
- 严格档如果被系统杀掉，或 `peak_mib` 离 50 不到 6，单独说明，后面按设计文档的方案把脚本改成默认关闭。
