# iOS memory probe (throwaway)

A one-off spike, not part of FlClashHX. It measures how much memory Concord
takes inside an iOS Packet Tunnel extension, with and without MITM and
scripts, and whether a TrollStore install can raise the extension's jetsam
limit. The branch is deleted once the numbers are in.

- `App/`: a SwiftUI page that imports a profile (subscription link, file,
  clipboard or a file shared to it) and Surge/Loon/Quantumult X modules,
  starts and stops the tunnel, hands out the MITM CA and the log, and shows
  the measured limit, budget and peak. While the tunnel runs it lists the
  profile's groups, switches and tests their nodes through the tunnel's app
  messages (`ProbeGroups.swift`); picks are kept per profile in the app
  group (`Shared/ProbeSelections.swift`) and sent with each apply.
  `ProbeMitm.swift` shows each module's files, the lines the core cannot read
  or does not take, and the CA's trust, and restarts the tunnel once the MITM
  switch or the modules differ from what the tunnel wrote it started with
  (`Shared/RunningSettings.swift`); a run that wrote nothing, as one an older
  build or the Settings app started, is offered a restart too.
- `Tunnel/`: the `NEPacketTunnelProvider` that raises its memory limit,
  starts `libconcord_ios.a` and samples its footprint every 2 seconds. It
  applies the imported profile with the probe's DNS, port and MITM limits
  laid over it (`ProbeProfile.swift`), so runs stay comparable. The core's
  own log goes to `core.log` (`CoreLog.swift`): debug until a minute after
  the tunnel is up, info after that. Before the core starts, the GeoIP and
  GeoSite files from `assets/data/` are copied into its home when it has
  none (`GeoData.swift`), as FlClash does, so a first start downloads
  nothing. The MITM limits follow the budget: with the raised TrollStore
  limit a script reads bodies up to 8 MiB, else 1 MiB as a certificate build
  would have to. `CATrust.swift` judges the CA as the system does, on a leaf
  the core issues; `ModuleRetry.swift` asks again for modules' missing files, and
  `ModuleProblems.swift` reads a module with `mitm.readModule` for the app.
  `LogLinks.swift` trims links in the core log to scheme and host; a
  `[MITM]` line also keeps the plain words its path starts with.
  A stop ends the core and the process, so the next start is a fresh one.
  With "strict" set the limit is left as the system gave it, as a
  certificate build gets it, so the strict MITM limits are measured too.
- `Check/`: CI writes the tunnel's `config.apply` requests on the macOS host
  (`main.swift`) and reads them with the core's `ConfigApplyParams`
  (`probe_apply.rs`), so a request the core refuses fails before the build.
  The same program checks the log link trimming and the run record.
- `project.yml`: XcodeGen; `.github/workflows/spike-ios.yaml` builds the IPA
  and fakesigns it with `entitlements/`. Both binaries carry an
  `application-identifier` and `com.apple.developer.team-identifier` under
  the same placeholder team: without them `nesessionmanager` drops the app's
  messages to the tunnel, so the group list never loads.

See `CHECKLIST.md` for the steps on the device.
