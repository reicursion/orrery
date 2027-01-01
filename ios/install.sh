#!/bin/bash
# Builds Orrery on this Mac and puts it on every iPhone and iPad that is plugged in. Run it again to renew it; nothing in Orrery is lost.
main() {
  cd "$(dirname "$0")" || exit 1
  say() { printf '\n%s\n' "$*"; }
  stop() { say "$*"; exit 1; }
  LOG="$HOME/Library/Logs/orrery-install.log"; : > "$LOG"
  HOST="${1:-hello-orrery.web.app}"; HOST="${HOST#https://}"; HOST="${HOST%%/*}"
  TMP="$(mktemp -d)" || exit 1; trap 'rm -rf "$TMP"' EXIT

  XC="$(xcode-select -p 2>/dev/null)"
  case "$XC" in *.app/*) ;; *) XC="$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" | head -1)/Contents/Developer";; esac
  [ -x "$XC/usr/bin/xcodebuild" ] || stop "Couldn't find Xcode. Open Xcode once, then run this again."
  export DEVELOPER_DIR="$XC"
  VER="$(xcodebuild -version 2>>"$LOG" | head -1)"
  [ -n "$VER" ] || stop "Xcode isn't ready yet. Open Xcode, accept what it asks, then run this again."
  say "Using $VER on macOS $(sw_vers -productVersion)"
  xcrun --find devicectl >/dev/null 2>&1 || stop "This needs Xcode 15 or newer. Send Claude the line above."

  # The free team that Xcode makes for your Apple Account.
  TEAMS="$(defaults export com.apple.dt.Xcode - 2>/dev/null | /usr/bin/grep -A1 '<key>teamID</key>' | sed -n 's/.*<string>\([A-Z0-9]\{10\}\)<\/string>.*/\1/p' | sort -u)"
  TEAM="${ORRERY_TEAM:-$(echo "$TEAMS" | head -1)}"
  [ -n "$TEAM" ] || stop "Xcode has no Apple Account yet. In Xcode choose Xcode > Settings > Accounts, press +, sign in, then run this again."
  [ -n "$ORRERY_TEAM" ] || [ "$(echo "$TEAMS" | wc -l)" -eq 1 ] || stop "Xcode has more than one team: $(echo $TEAMS). Send Claude this line."

  # The devices that are plugged in, one per line: devicectl's id, the device's own id, its name.
  xcrun devicectl list devices --json-output "$TMP/devices.json" >>"$LOG" 2>&1
  IDS="$(/usr/bin/osascript -l JavaScript - "$TMP/devices.json" <<'JS'
function run(a) {
  const t = $.NSString.stringWithContentsOfFileEncodingError(a[0], 4, null).js, l = (JSON.parse(t).result || {}).devices || [];
  return l.filter((d) => ((d.hardwareProperties || {}).platform === 'iOS' || /iPhone|iPad/.test((d.hardwareProperties || {}).deviceType || '')) && (d.connectionProperties || {}).tunnelState !== 'unavailable').map((d) => [d.identifier, d.hardwareProperties.udid, d.deviceProperties.name].join('\t')).join('\n');
}
JS
)"
  [ -n "$IDS" ] || stop "No iPhone or iPad was found. Plug it in, unlock it, tap Trust, then run this again."

  # A signing lasts 7 days. One with less than 6 days left is set aside, so Xcode makes a new one.
  OUT="$HOME/Library/Caches/orrery-build"; OLD="$OUT/old-profiles"; APPID="$TEAM.app.hello-orrery.$TEAM"
  field() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }
  ends() { date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$(plutil -extract ExpirationDate raw "$1")" +%s; }
  : > "$TMP/moved"
  for P in "$HOME/Library/MobileDevice/Provisioning Profiles"/*.mobileprovision "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision; do
    [ -f "$P" ] && security cms -D -i "$P" > "$TMP/one.plist" 2>/dev/null || continue
    case "$(field "$TMP/one.plist" Entitlements:application-identifier)" in "$APPID") ;; *) continue;; esac
    [ $(( $(ends "$TMP/one.plist") - $(date +%s) )) -lt $((6 * 86400)) ] || continue
    mkdir -p "$OLD" && mv "$P" "$OLD/" && printf '%s\n' "$P" >> "$TMP/moved"
  done
  putback() { while IFS= read -r P; do [ -e "$P" ] || cp "$OLD/$(basename "$P")" "$P"; done < "$TMP/moved"; }

  say "Building Orrery for $HOST. The first time takes a few minutes..."
  if ! xcodebuild -project Orrery.xcodeproj -scheme Orrery -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$OUT" \
      -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$TEAM" ORRERY_HOST="$HOST" build >>"$LOG" 2>&1; then
    putback
    grep -E 'error:|is not installed' "$LOG" | sort -u | head -12
    grep -q 'is not installed' "$LOG" && stop "Xcode is missing its iOS part. In Xcode choose Settings > Platforms (or Components), get iOS, then run this again."
    grep -q 'no devices' "$LOG" && stop "Apple needs to see your iPhone first. Plug it in, unlock it and tap Trust, then run this again."
    grep -qi 'maximum App ID' "$LOG" && stop "Apple lets a free account make 10 app names a week, and they are used up. Try again in a few days."
    stop "The build stopped. Copy the lines above and send them to Claude."
  fi
  APP="$OUT/Build/Products/Release-iphoneos/Orrery.app"
  security cms -D -i "$APP/embedded.mobileprovision" > "$TMP/app.plist" 2>>"$LOG" || stop "Couldn't read the app's signing. Send Claude this line."

  # Older Xcodes can't install on newer iPhones by themselves. This tool, kept next to this folder or with Orbit or Comet, can.
  TOOL="$(cd .. && pwd)/tools/venv/bin/pymobiledevice3"
  for T in "$HOME/Documents/Orbit/tools" "$HOME/Documents/Comet/tools"; do [ -x "$TOOL" ] || TOOL="$T/venv/bin/pymobiledevice3"; done
  BAD=0; PUT=0
  while IFS=$'\t' read -r ID UDID NAME; do
    say "Putting Orrery on $NAME..."
    if ! field "$TMP/app.plist" ProvisionedDevices | grep -qF "$UDID"; then
      BAD=1; echo "$NAME isn't on your Apple team's list yet. Open Orrery.xcodeproj in Xcode, choose $NAME at the top of the window, open Signing & Capabilities and wait a minute. Then run this again."; continue
    fi
    if xcrun devicectl device install app --device "$ID" --timeout 120 "$APP" </dev/null >>"$LOG" 2>&1; then PUT=1; echo "Done."; continue; fi
    if [ ! -x "$TOOL" ]; then BAD=1; tail -6 "$LOG"; continue; fi
    echo "Xcode couldn't do it, so trying the other way..."
    if [ ! -f "$TMP/Orrery.ipa" ]; then
      mkdir -p "$TMP/Payload" && ditto "$APP" "$TMP/Payload/Orrery.app" && (cd "$TMP" && zip -qry Orrery.ipa Payload) || stop "Couldn't pack the app. Send Claude this line."
    fi
    if "$TOOL" apps install --developer --udid "$UDID" "$TMP/Orrery.ipa" </dev/null >"$TMP/tool" 2>&1; then PUT=1; echo "Done."
    # Xcode also lists devices that it only remembers.
    elif grep -qi 'device not found' "$TMP/tool"; then echo "$NAME isn't plugged in, so it was skipped."
    else BAD=1; tail -6 "$TMP/tool"; fi
    cat "$TMP/tool" >> "$LOG"
  done <<< "$IDS"
  [ "$BAD" = 0 ] || stop "Not every device got Orrery. If it mentions Developer Mode, turn it on under Settings > Privacy & Security on the device. Otherwise send Claude the lines above."
  [ "$PUT" = 1 ] || stop "No iPhone or iPad was plugged in. Plug it in, unlock it, then run this again."
  say "Orrery is on your device. It works until $(date -r "$(ends "$TMP/app.plist")" '+%A %-d %B %Y, %H:%M'). Run this again before then to renew it."
}
main "$@"
