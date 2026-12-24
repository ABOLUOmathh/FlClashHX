# iOS memory probe (throwaway)

A one-off spike, not part of FlClashHX. It measures how much memory Concord
takes inside an iOS Packet Tunnel extension, with and without MITM and
scripts, and whether a TrollStore install can raise the extension's jetsam
limit. The branch is deleted once the numbers are in.

- `App/`: a SwiftUI page that installs the VPN profile, starts and stops it,
  and shows the last lines of `probe.log`.
- `Tunnel/`: the `NEPacketTunnelProvider` that raises its memory limit,
  starts `libconcord_ios.a` and samples its footprint every 2 seconds.
- `project.yml`: XcodeGen; `.github/workflows/spike-ios.yaml` builds the IPA.

See `CHECKLIST.md` for the steps on the device.
