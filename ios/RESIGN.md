# Resigning FlClashHX for iOS

`FlClashHX-ios.ipa` is the build to resign with your own certificate. It carries the standard entitlements only; the
TrollStore build adds one a certificate cannot grant.

- The certificate and its profiles must allow **Network Extension (Packet Tunnel)** and **App Groups** for both the app
  and its `PlugIns/Tunnel.appex`.
- Give the app and the extension **the same App Group**. The app reads the group from its own signature, so any name
  works; when it reads none, it guesses `group.<bundle id>` and shows a warning.
- The extension's bundle id must be the app's followed by `.tunnel`.
- The app reads the extension's App Group from the extension's signature and warns when it differs from its own.
- The keychain groups may differ: the app and the extension share their token through a file in the App Group.
- Without TrollStore the system keeps the extension at about 50 MiB. MITM still works, but a response over 1 MiB passes
  through unchanged, so some ads may get through.

Sideloadly, ESign and LCsign are the tools this aims at, but no resign with a real certificate has been tested yet:
the check so far is a TrollStore install renamed the way those tools rename, `FlClashHX-ios-resign-sim.ipa`. Reports
are welcome.

# 为 iOS 重签 FlClashHX

用自己的证书重签时用 `FlClashHX-ios.ipa`。它只带标准权限；巨魔版多一项证书拿不到的权限。

- 证书和描述文件要给主 App 和 `PlugIns/Tunnel.appex` 都开 **Network Extension（Packet Tunnel）** 和 **App Groups**。
- 主 App 和扩展要设成**同一个 App Group**。App 从自己的签名里读取 App Group，名字随意；读不到时按 `group.<Bundle ID>` 推算，并显示警告。
- 扩展的 Bundle ID 必须是主 App 的加上 `.tunnel`。
- App 会从扩展的签名里读取扩展的 App Group，和自己的不一致时显示警告。
- 钥匙串组可以不同：App 和扩展通过 App Group 里的一个文件共享令牌。
- 不用巨魔时，系统把扩展的内存上限固定在约 50 MiB。MITM 照常工作，但超过 1 MiB 的响应会原样放行，部分广告可能漏出来。

Sideloadly、ESign、LCsign 是目标工具，但还没有用真证书重签实测过：目前只用巨魔安装了按这些工具的方式改过名的 `FlClashHX-ios-resign-sim.ipa` 来验证。欢迎反馈。
