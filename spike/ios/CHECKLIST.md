# 真机验证清单（iPhone 12 Pro，iOS 16.3.1，巨魔 + 越狱）

每一步都记下 `probe.log` 里的这几行：`limit requested=…`、`budget limit=…`，以及 `mem … peak=…` 的最大值。

## 准备

1. 从 Actions 页面下载 `FlClashHX-probe-trollstore.ipa`，用巨魔安装。
2. 复制 `config-template.yaml`，填入你自己的节点，改名为 `config.yaml`。
   通过“文件 → 我的 iPhone → FlClashHX Probe”放进去。
3. 打开 App，点“安装 VPN 配置”，系统弹窗选“允许”。

## 第 1 轮：不开 MITM

4. 关闭“开启 MITM”，点“启动”，静置 2 分钟。
5. 正常浏览网页 5 分钟，再看 3 分钟视频。
6. 点“停止”。

## 第 2 轮：开启 MITM 和脚本

7. 第一次开启 MITM 时，内核会生成 CA。用 Filza 打开
   `/var/mobile/Containers/Shared/AppGroup/<FlClashHX Probe 的目录>/mitm/ca.crt`，
   分享 → 安装描述文件。然后在“设置 → 通用 → 关于本机 → 证书信任设置”里开启完全信任。
8. 在 `config.yaml` 的 `mitm` 段里，填入一个你常用的带脚本模块的 `hostname`、`url-rewrite`、`script` 行。
   重新放入后，打开“开启 MITM”，点“启动”。
9. 重复第 5 步，期间访问会触发这些脚本的网站或 App。
10. 点“停止”。

## 如果中途断连或 VPN 自己掉了

11. 通过 SSH 收集下面两样，发给我：
    - `/var/mobile/Library/Logs/CrashReporter/` 下最新的 `JetsamEvent-*.ips`；
    - App Group 目录下的 `probe.log`。

## 回传

把两轮的 `limit`、`budget` 两行和 `peak` 最大值，以及是否断连发给我。直接发整份 `probe.log` 也可以。
