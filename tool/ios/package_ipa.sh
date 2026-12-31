#!/bin/bash
# Checks, fakesigns and zips Runner.app as one of three IPAs:
#   trollstore  the TrollStore build, with the raised memory limit
#   standard    standard entitlements only, for the user to resign
#   resign-sim  standard, renamed as a resigning tool would, to test that on TrollStore
set -euo pipefail
src=$1 mode=$2
out="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
pb() { /usr/libexec/PlistBuddy "$@"; }

work=$(mktemp -d)
cp -R "$src" "$work/"
app="$work/$(basename "$src")"
appex="$app/PlugIns/Tunnel.appex"
id=$(pb -c 'Print :CFBundleIdentifier' "$app/Info.plist")
team=FLCLASHHX0
app_ent=ios/Runner/Runner.entitlements
tunnel_ent=ios/Tunnel/Tunnel.standard.entitlements
case "$mode" in
  trollstore) tunnel_ent=ios/Tunnel/Tunnel.entitlements ;;
  standard) ;;
  resign-sim)
    id=io.github.example.resigned
    team=RESIGNED01
    rename() {
      cp "$1" "$2"
      pb -c "Set :application-identifier $team.$id$3" "$2"
      pb -c "Set :com.apple.developer.team-identifier $team" "$2"
      pb -c "Set :com.apple.security.application-groups:0 group.$id" "$2"
      pb -c "Set :keychain-access-groups:0 $team.$id" "$2"
    }
    rename "$app_ent" "$work/app.entitlements" ""
    rename "$tunnel_ent" "$work/tunnel.entitlements" ".tunnel"
    app_ent="$work/app.entitlements"
    tunnel_ent="$work/tunnel.entitlements"
    pb -c "Set :CFBundleIdentifier $id" "$app/Info.plist"
    pb -c "Set :CFBundleIdentifier $id.tunnel" "$appex/Info.plist"
    name=$(pb -c 'Print :CFBundleDisplayName' "$app/Info.plist" 2>/dev/null || echo FlClashHX)
    pb -c "Delete :CFBundleDisplayName" "$app/Info.plist" 2>/dev/null || true
    pb -c "Add :CFBundleDisplayName string $name Sim" "$app/Info.plist"
    ;;
  *) echo "::error::unknown mode $mode"; exit 1 ;;
esac

exe="$app/$(pb -c 'Print :CFBundleExecutable' "$app/Info.plist")"
# Dart looks these up in the app with DynamicLibrary.process().
for symbol in concord_init_dart_api concord_open concord_send concord_close concord_start; do
  nm -gU "$exe" | grep -q " _${symbol}$" || { echo "::error::$exe does not export _$symbol"; exit 1; }
done
embedded=$(grep -a -c 'BEGIN CERTIFICATE' "$exe" || true)
echo "$embedded certificates in $exe"
test "$embedded" -ge 100
tunnel="$appex/$(pb -c 'Print :CFBundleExecutable' "$appex/Info.plist")"
test "$(pb -c 'Print :NSExtension:NSExtensionPointIdentifier' "$appex/Info.plist")" = com.apple.networkextension.packet-tunnel
test "$(pb -c 'Print :CFBundleIdentifier' "$appex/Info.plist")" = "$id.tunnel"
for symbol in concord_start concord_listen concord_adopt_fd concord_open_callback; do
  nm -gU "$tunnel" | grep -q " _${symbol}$" || { echo "::error::$tunnel does not export _$symbol"; exit 1; }
done

signed() {
  local binary=$1 entitlements=$2 suffix=$3 read="$work/read.plist"
  ldid -S"$entitlements" "$binary"
  ldid -e "$binary" > "$read"
  test "$(pb -c 'Print :application-identifier' "$read")" = "$team.$id$suffix"
  test "$(pb -c 'Print :com.apple.developer.team-identifier' "$read")" = "$team"
  test "$(pb -c 'Print :com.apple.developer.networking.networkextension:0' "$read")" = packet-tunnel-provider
  test "$(pb -c 'Print :com.apple.security.application-groups:0' "$read")" = "group.$id"
  test "$(pb -c 'Print :keychain-access-groups:0' "$read")" = "$team.$id"
  if [ "$mode" = trollstore ] && [ -n "$suffix" ]; then
    test "$(pb -c 'Print :com.apple.private.memorystatus' "$read")" = true
  elif pb -c 'Print :com.apple.private.memorystatus' "$read" >/dev/null 2>&1; then
    echo "::error::$mode carries the memorystatus entitlement in $binary"
    exit 1
  fi
}
signed "$tunnel" "$tunnel_ent" .tunnel
for framework in "$app"/Frameworks/*.framework; do
  ldid -S "$framework/$(pb -c 'Print :CFBundleExecutable' "$framework/Info.plist")"
done
signed "$exe" "$app_ent" ""

mkdir -p "$work/ipa/Payload"
cp -R "$app" "$work/ipa/Payload/"
rm -f "$out"
(cd "$work/ipa" && zip -qry "$out" Payload)
ls -lh "$out"
