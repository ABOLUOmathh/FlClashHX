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

