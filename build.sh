#!/bin/bash
# Assembles a double-clickable .app around the SwiftPM binary — and, when
# asked, the disk image people install it from and the ZIP the updater
# fetches.
#
#   ./build.sh                 debug-free release build, ad-hoc signed: runs here
#   SEARCH_DEV=1 ./build.sh    the same as a dev build: yellow icon, named for
#                              the branch (Search-split-view from
#                              claude/split-view-4a6927)
#   SEARCH_DEV=1 SEARCH_FEATURE=name ./build.sh
#                              the same, named Search-name
#   ./build.sh release dmg     + build/Search.dmg, build/Search.zip and
#                                build/appcast.json, signed with Developer ID
#                                if there is one in the keychain
#                                [savannah]: the DMG is the Savannah volume with
#                                [savannah].app in it, copied to
#                                build/Savannah-<version>-<arch>.dmg # [savannah]
#   ./build.sh release ship    + both notarised, the DMG stapled
#
#   SEARCH_ARCH=x86_64 ./build.sh release ship
#                              the same for Intel Macs, into build/intel/
#
# Same shape as the one next door: SwiftPM builds the executable, and a macOS
# app bundle is just a folder with a plist and the binary in the right place.
#
# The three files keep the same names from release to release, so the site
# links to them once and the updater reads one address forever. ./publish.sh
# copies them into the site.
#
# Two builds from 1.0.5, each for one kind of Mac: Apple Silicon, in build/,
# and Intel, in build/intel/, served from the site's search/intel/ folder
# with an appcast of its own. A single universal app would have weighed
# twice as much for everyone (10.9 MB of binary instead of 5.4). The app's
# updater reads the feed for the chip it was built for (Updater.feed).
# SEARCH_ARCH picks the chip; without it, the Mac's own.
#
# "dmg" lays the disk image's window out with dmgbuild, installed into .build
# on first use (Python 3 and a network, once).
#
# What "ship" needs, once:
#   - a Developer ID Application certificate in the login keychain
#     (SEARCH_SIGN_IDENTITY names it; otherwise the first one found is used)
#   - a notarytool profile: xcrun notarytool store-credentials "search"
#     (SEARCH_NOTARY_PROFILE names it; default "search")
#   - SEARCH_DOWNLOAD_URL, the https folder the three files are served from,
#     for the appcast. Default https://officecommun.com/search, which is
#     where Updater.feed in Updater.swift looks.
#
# NOTES.md, next to this script, is what's new: newest release first, one
# paragraph each. The first paragraph goes into the appcast, and from there
# under the version line in Settings.
set -euo pipefail

cd "$(dirname "$0")"
CONFIG="${1:-release}"
STEP="${2:-app}"
ARCH="${SEARCH_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64) OUT="build"; SUBFOLDER="" ;;
  x86_64) OUT="build/intel"; SUBFOLDER="/intel" ;;
  *) echo "SEARCH_ARCH is arm64 or x86_64, not “$ARCH”" >&2; exit 1 ;;
esac
APP="$OUT/Search.app"
NAME="Search"
BRAND="[savannah]" # [savannah] the name people see; Search's NAME stays for paths
# [savannah] A dev build keeps savannah's own icon: no yellow plate.
# Asked for with SEARCH_DEV=1, a dev build, on a yellow plate and named for
# the feature it's built from: "Search-split-view" in the menu bar, the Dock
# and ⌘Tab, so it's never taken for the installed app beside it, or for the
# dev build from another worktree. Only the name people see changes. The
# bundle id stays, so it shares the real app's settings, and so does the
# folder, build/Search.app, which fresh.sh and the tests open. Not by
# default: a plain ./build.sh is also the Search people here use every day
# and the release candidates. What goes in a DMG or a ZIP is never one.
case "${SEARCH_DEV:-}" in
  0|1) DEV="$SEARCH_DEV" ;;
  "") DEV=0 ;;
  *) echo "SEARCH_DEV is 0 or 1, not “$SEARCH_DEV”" >&2; exit 1 ;;
esac
[ "$STEP" != "app" ] && [ "$DEV" = 1 ] && { echo "a dev build doesn't go in a DMG" >&2; exit 1; }
SHOWN="$BRAND" # [savannah]
if [ "$DEV" = 1 ]; then
  # The feature: SEARCH_FEATURE, or the branch's last part, without the
  # six-character hash a worktree's name ends in (claude/split-view-4a6927
  # is split-view). A hash has a digit in it; a word like "decade" doesn't.
  FEATURE="${SEARCH_FEATURE:-$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)}"
  FEATURE="${FEATURE##*/}"
  if [[ "$FEATURE" =~ ^(.+)-([0-9a-f]{6})$ ]]; then
    STEM="${BASH_REMATCH[1]}" HASH="${BASH_REMATCH[2]}"
    [[ "$HASH" =~ [0-9] ]] && FEATURE="$STEM"
  fi
  # Only what's safe in a name and in InfoPlist.strings.
  FEATURE="$(printf '%s' "$FEATURE" | tr -cd 'A-Za-z0-9._-')"
  case "$FEATURE" in
    ""|HEAD) SHOWN="$BRAND Dev" ;;   # no branch to name it for [savannah]
    *) SHOWN="$BRAND-$FEATURE" ;; # [savannah]
  esac
fi
VERSION="$(tr -d '[:space:]' < VERSION)"
# A build number that only ever goes up, so the updater can tell newer from
# older without parsing version strings.
BUILD="$(date +%Y%m%d%H%M)"
# The oldest macOS this runs on — in the plist, and in the appcast so an
# older Mac is not handed a build it can't open.
MINIMUM="14.0"

# -Osize for a release: 14% less binary (5.39 → 4.65 MB) at the same speed —
# launch 337 against 338 ms, a scroll frame 0.26 against 0.25 ms, a key typed
# 0.41 ms either way, measured interleaved on 1.0.4 (27 Sep 2026).
SWIFTFLAGS=(-c "$CONFIG" --arch "$ARCH")
[ "$CONFIG" = "release" ] && SWIFTFLAGS+=(-Xswiftc -Osize)

# Developer tools packages (DevToolsPackages.swift): never in the app, each
# a bundle Search downloads when asked, built for this chip like the app
# and signed the same way (Developer ID with the hardened runtime, or
# ad-hoc), for its own identifier, which Search checks before every load.
# Each is a SwiftPM dynamic library product with a package.json beside its
# sources (what the feed says of it); this makes, under $OUT/devtools/,
# <Product>.bundle, its ZIP and <Product>.entry.json, the feed entry less
# its address (write_devtools adds that). `./build.sh release devtools`
# makes only these.
DEVTOOLS_PACKAGES=(DevToolsLite DevToolsFull)
build_devtools() {
  local PRODUCT="$1"
  local META="Sources/$PRODUCT/package.json"
  local ID PVERSION API IDENT LIB DEST BUNDLE ZIP SIGNER
  ID="$(plutil -extract id raw -o - "$META")"
  PVERSION="$(plutil -extract version raw -o - "$META")"
  API="$(plutil -extract api raw -o - "$META")"
  IDENT="com.officecommun.search.devtools.$ID"
  swift build "${SWIFTFLAGS[@]}" --product "$PRODUCT"
  LIB="$(swift build "${SWIFTFLAGS[@]}" --show-bin-path)/lib$PRODUCT.dylib"
  [ "$(lipo -archs "$LIB")" = "$ARCH" ] || { echo "$LIB is not a $ARCH library" >&2; exit 1; }
  DEST="$OUT/devtools"
  BUNDLE="$DEST/$PRODUCT.bundle"
  rm -rf "$BUNDLE" "$DEST/$PRODUCT"-*.zip "$DEST/$PRODUCT.entry.json"
  mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
  cp "$LIB" "$BUNDLE/Contents/MacOS/$PRODUCT"
  if [ "$CONFIG" = "release" ]; then
    dsymutil "$LIB" -o "$DEST/$PRODUCT.bundle.dSYM" 2>/dev/null || true
    strip -x "$BUNDLE/Contents/MacOS/$PRODUCT"
  fi
  cp THIRD_PARTY_NOTICES.md "$BUNDLE/Contents/Resources/"
  cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$IDENT</string>
  <key>CFBundleExecutable</key><string>$PRODUCT</string>
  <key>CFBundleName</key><string>$PRODUCT</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$(plutil -extract display raw -o - "$META")</string>
  <key>CFBundleVersion</key><string>$PVERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MINIMUM</string>
  <key>NSPrincipalClass</key><string>$(plutil -extract principal raw -o - "$META" 2>/dev/null || echo SearchDevToolsLite)</string>
  <key>SearchDevToolsAPI</key><integer>$API</integer>
</dict>
</plist>
PLIST
  SIGNER="${SEARCH_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)}"
  # A release package is the Developer ID's or nothing: an ad-hoc one only
  # when asked for by name (SEARCH_SIGN_IDENTITY=-, for the tests), never
  # because no certificate was found. (A `release dmg` on a Mac without one
  # stays a local try, unsigned feed and all, as the app beside it.)
  if [ "$CONFIG" = "release" ] && [ "$STEP" != "dmg" ] && [ -z "$SIGNER" ]; then
    echo "no Developer ID Application certificate for $PRODUCT — SEARCH_SIGN_IDENTITY=- for an ad-hoc test package" >&2
    exit 1
  fi
  if [ -n "$SIGNER" ] && [ "$SIGNER" != "-" ]; then
    codesign --force --timestamp --options runtime --identifier "$IDENT" --sign "$SIGNER" "$BUNDLE"
  else
    codesign --force --identifier "$IDENT" --sign - "$BUNDLE"
  fi
  codesign --verify --strict "$BUNDLE"
  ZIP="$DEST/$PRODUCT-$ARCH-$PVERSION.zip"
  # No resource forks, attributes or ACLs: Search refuses a package with
  # any hidden entry, AppleDouble "._" files included.
  ditto -c -k --norsrc --noextattr --noacl --keepParent "$BUNDLE" "$ZIP"
  cp "$META" "$DEST/$PRODUCT.entry.json"
  plutil -remove principal "$DEST/$PRODUCT.entry.json" 2>/dev/null || true
  plutil -insert file -string "$(basename "$ZIP")" "$DEST/$PRODUCT.entry.json"
  plutil -insert sha256 -string "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" "$DEST/$PRODUCT.entry.json"
  plutil -insert size -integer "$(stat -f%z "$ZIP")" "$DEST/$PRODUCT.entry.json"
  plutil -insert binary -string "$(shasum -a 256 "$BUNDLE/Contents/MacOS/$PRODUCT" | cut -d' ' -f1)" "$DEST/$PRODUCT.entry.json"
  echo "devtools: $ZIP ($(stat -f%z "$ZIP") bytes)"
  BUILT_DEVTOOLS="$BUILT_DEVTOOLS $PRODUCT "
}
# The packages built by this run: the feed only ever names those, never an
# entry.json left in build/ by an earlier one.
BUILT_DEVTOOLS=""
if [ "$STEP" = "devtools" ]; then
  for PACKAGE in "${DEVTOOLS_PACKAGES[@]}"; do build_devtools "$PACKAGE"; done
  exit 0
fi

swift build "${SWIFTFLAGS[@]}" --product Search
# [savannah] begin: reuse SwiftPM's .build/$CONFIG/$NAME symlink on native arch instead of invoking swift build a second time
if [ "$ARCH" = "$(uname -m)" ] && [ -x ".build/$CONFIG/$NAME" ]; then
  BINARY=".build/$CONFIG/$NAME"
else
  BINARY="$(swift build "${SWIFTFLAGS[@]}" --show-bin-path)/$NAME"
fi
# [savannah] end
[ "$(lipo -archs "$BINARY")" = "$ARCH" ] || { echo "$BINARY is not a $ARCH binary" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$NAME"
# The binary says which SDK it was built with, and AppKit draws the app the
# way that SDK's macOS drew it: built with the macOS 27 SDK, a Mac on 27 gets
# 27's window buttons and controls; said to be built with an older one, it
# gets that one's. Swift Build, SwiftPM's default since Xcode 27, writes the
# oldest macOS the app runs on in both places (minos 14.0, sdk 14.0 — the
# native build system wrote sdk 27.0 from the same sources), and the app came
# out in macOS 14's looks on every Mac. The SDK it really was built with is
# put back; the oldest macOS stays as it is.
SDK="$(xcrun --sdk macosx --show-sdk-version)"
vtool -set-build-version macos "$MINIMUM" "$SDK" -replace \
  -output "$APP/Contents/MacOS/$NAME.sdk" "$APP/Contents/MacOS/$NAME"
mv "$APP/Contents/MacOS/$NAME.sdk" "$APP/Contents/MacOS/$NAME"
# The AppleScript dictionary (Scripting.swift): read-only, tabs' addresses
# and titles. The plist below points to it.
cp Search.sdef "$APP/Contents/Resources/"

# Symbols stay out of the app. The linker leaves every function's name and a
# map back to the source in the binary — 15,000 entries, more than half of
# what the app weighed (6.5 MB of binary, 2.7 without them), and nothing the
# app reads while it runs. They are kept beside the build instead, as a dSYM
# that turns the addresses in a crash report back into names (Console, or
# atos -o build/Search.app.dSYM/Contents/Resources/DWARF/Search).
if [ "$CONFIG" = "release" ]; then
  rm -rf "$APP.dSYM"
  dsymutil "$BINARY" -o "$APP.dSYM" 2>/dev/null || echo "no dSYM this time" >&2
  strip -x "$APP/Contents/MacOS/$NAME"
fi

# [savannah] begin: savannah's own icon, kept in Icon/ (AppIcon.icon and
# its flattened AppIcon.icns), where Search draws its own fresh each time
# with Icon/icon.swift. The rest, actool's catalog for macOS 26's Dark,
# Clear and Tinted Dock styles, is Search's.
ICONDOC="Icon/AppIcon.icon"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# [savannah] end
ICONNAME=""
# [savannah] begin: cache the compiled Assets.car in .build so actool only runs when Icon/AppIcon.icon changes
CACHED_CAR=".build/savannah-AppIcon-$MINIMUM.car"
if [ ! -f "$CACHED_CAR" ] || [ -n "$(find "$ICONDOC" -newer "$CACHED_CAR" -print -quit 2>/dev/null)" ]; then
  ICONCAR="build/AppIcon.car"
  rm -rf "$ICONCAR"
  mkdir -p "$ICONCAR"
  # Full paths: actool hands the document to a helper that runs elsewhere, and
  # with "build/…" it finds nothing ("Icon export exited with status 255").
  if xcrun actool "$PWD/$ICONDOC" --compile "$PWD/$ICONCAR" --platform macosx \
       --minimum-deployment-target "$MINIMUM" --app-icon AppIcon --optimization space \
       --output-partial-info-plist "$PWD/$ICONCAR/partial.plist" > /dev/null 2>&1 \
     && [ -f "$ICONCAR/Assets.car" ]; then
    mkdir -p .build
    cp "$ICONCAR/Assets.car" "$CACHED_CAR"
  else
    echo "note: actool from Xcode 26 didn't compile the icon — no Dark or Tinted style this time" >&2
  fi
  rm -rf "$ICONCAR" # [savannah] Search: and "$ICONDOC", a build file there
fi
if [ -f "$CACHED_CAR" ]; then
  cp "$CACHED_CAR" "$APP/Contents/Resources/Assets.car"
  ICONNAME="<key>CFBundleIconName</key><string>AppIcon</string>"
fi
# [savannah] end

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$BRAND</string> <!-- [savannah] -->
  <key>CFBundleDisplayName</key><string>$BRAND</string> <!-- [savannah] -->
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>com.officecommun.search</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  $ICONNAME
  <key>LSMinimumSystemVersion</key><string>$MINIMUM</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHumanReadableCopyright</key><string>Based on Search by Office Commun</string> <!-- [savannah] -->
  <key>SearchAllowsUpstreamUpdates</key><false/> <!-- [savannah] -->
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleScriptEnabled</key><true/>
  <key>OSAScriptingDefinition</key><string>Search.sdef</string>
  <!-- Handoff of web pages (Handoff.swift): a page picked up from another
       device opens here when Search is the default browser. -->
  <key>NSUserActivityTypes</key>
  <array><string>NSUserActivityTypeBrowsingWeb</string></array>
  <!-- Owning http and https is what sends a link clicked in Mail here.
       Appearing in Desktop & Dock → Default web browser also needs the
       XHTML document type below. -->
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>Web address</string>
      <key>CFBundleURLSchemes</key>
      <array><string>http</string><string>https</string></array>
    </dict>
    <!-- mailto, so Search can be the Mac's email app: an email link then
         opens the webmail chosen in Settings › General › Email links open
         in (Webmail.swift). Only ever made the default from that page's
         button; with no webmail chosen, a link that comes anyway goes on to
         the next mail app. -->
    <dict>
      <key>CFBundleURLName</key><string>Email address</string>
      <key>CFBundleURLSchemes</key>
      <array><string>mailto</string></array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Web page</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key>
      <array><string>public.html</string><string>com.apple.web-internet-location</string></array>
    </dict>
    <!-- macOS only lists an app under Desktop & Dock → Default web browser
         when it claims public.xhtml as well as public.html. http and https
         alone, which Search already had, are not enough. -->
    <dict>
      <key>CFBundleTypeName</key><string>XHTML page</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key>
      <array><string>public.xhtml</string></array>
    </dict>
    <!-- What a browser shows besides pages, listed under the Finder's Open
         With (#524): a PDF, a picture, plain text (code and logs conform to
         it), JSON. Alternate, so Search is offered there and never becomes
         what opens them on a double-click. Pictures by name rather than
         public.image, which takes in SVG: an SVG can carry a script, and
         opened from the Finder it would run with its folder to read. -->
    <dict>
      <key>CFBundleTypeName</key><string>Document</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array><string>com.adobe.pdf</string><string>public.png</string><string>public.jpeg</string><string>com.compuserve.gif</string><string>public.heic</string><string>org.webmproject.webp</string><string>public.tiff</string><string>public.plain-text</string><string>public.json</string></array>
    </dict>
  </array>
  <!-- A browser goes wherever it is pointed, including at http sites and at
       whatever is running on localhost. -->
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsArbitraryLoads</key><true/></dict>
  <!-- Since macOS 15, reaching a device on the local network (a .local
       name, a router's or a printer's address) needs the user's yes, and
       an app without this sentence is refused without being asked (#1348).
       No NSBonjourServices: a page at printer.local is looked up by name,
       not browsed for, and that list is only for browsing. Chrome lists
       one, _googlecast._tcp, for casting; Safari, part of macOS, needs none. -->
  <key>NSLocalNetworkUsageDescription</key>
  <string>$BRAND uses the local network to open pages on devices and servers in your home or office, such as .local addresses.</string> <!-- [savannah] -->
  <!-- A browser is asked for these by the pages it shows, not by itself. macOS
       still wants a sentence to put in its own prompt, and touching the APIs
       without one is a crash rather than a refusal. -->
  <key>NSCameraUsageDescription</key>
  <string>Websites you visit can ask to use your camera. $BRAND asks you the first time each site does and keeps your answer; Settings › Privacy forgets them.</string> <!-- [savannah] -->
  <key>NSMicrophoneUsageDescription</key>
  <string>Websites you visit can ask to use your microphone. $BRAND asks you the first time each site does and keeps your answer; Settings › Privacy forgets them.</string> <!-- [savannah] -->
  <!-- Location: the first key is the one macOS has always read; the second
       is the one CoreLocation's requestWhenInUseAuthorization documents.
       Same sentence in both. -->
  <key>NSLocationUsageDescription</key>
  <string>Websites you visit can ask for your location. $BRAND asks you each time a site does, unless you choose Always allow for it; Settings › Privacy forgets those choices.</string> <!-- [savannah] -->
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>Websites you visit can ask for your location. $BRAND asks you each time a site does, unless you choose Always allow for it; Settings › Privacy forgets those choices.</string> <!-- [savannah] -->
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Files you download are saved to your Downloads folder.</string>
  <!-- Only once you turn on Settings › Passwords › Fill in your contact
       details: your own card, never anyone else's (MeCard.swift). -->
  <key>NSContactsUsageDescription</key>
  <string>$BRAND fills in forms with the details on your own card in Contacts, once you pick them under a box. It reads no one else's card and saves no copy of yours.</string> <!-- [savannah] -->
</dict>
</plist>
PLIST
# A dev build's name, as a localised one: under the icon in the Dock, in
# ⌘Tab and in Finder, macOS shows the bundle's folder name otherwise. The
# plain names above stay "Search", matching the folder, since a folder named
# otherwise reads to macOS as renamed by hand, and then the folder wins.
# [savannah] The plain names above are savannah's; the folder and the
# executable stay Search, stable for the probes. # [savannah]
if [ "$DEV" = 1 ]; then
  mkdir -p "$APP/Contents/Resources/en.lproj"
  printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$SHOWN" "$SHOWN" \
    > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
  /usr/libexec/PlistBuddy -c "Add :LSHasLocalizedDisplayName bool true" "$APP/Contents/Info.plist"
fi

# Signing. A Developer ID certificate, when there is one, with the hardened
# runtime Gatekeeper insists on for anything notarised; otherwise ad-hoc,
# which is enough for the app to run on the machine that built it — and
# which the updater refuses to swap anything in under.
IDENTITY="${SEARCH_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)}"
# Passkeys need an entitlement Apple grants to browsers on request, and a
# Developer ID provisioning profile that carries it. With the profile next to
# this script, both go in; without it, the app is signed as before, because
# a restricted entitlement with no profile behind it is an app that won't open.
ENTITLEMENTS="Search.entitlements"
# A release that ships without it loses passkeys and the keychain items the
# entitled builds saved (1.0.6, build 202610241534, went out that way from a
# worktree the git-ignored profile hadn't been copied into): ship refuses.
if [ "$STEP" = "ship" ] && [ ! -f "Search.provisionprofile" ] && [ -z "${SEARCH_ALLOW_NO_PASSKEYS:-}" ]; then
  echo "ship: Search.provisionprofile is missing here (it's git-ignored: copy it from the main checkout)" >&2
  exit 1
fi
if [ -f "Search.provisionprofile" ]; then
  cp "Search.provisionprofile" "$APP/Contents/embedded.provisionprofile"
  ENTITLEMENTS="Search.passkeys.entitlements"
  echo "passkeys: profile embedded"
  # Sync with iCloud (ICloudSync.swift) needs the iCloud entitlements, and
  # those only open with a profile that carries the container: signed with
  # them and a profile from before, the app would not start. So they go in
  # only when the profile names iCloud.com.officecommun.search; otherwise
  # the build is as before and Settings says it needs a new one. Of the
  # two keys a profile may or may not carry (the container's environment,
  # the pushes), only what it does carry is kept.
  PROFILE_PLIST="$(mktemp -t search-profile)"
  security cms -D -i "Search.provisionprofile" > "$PROFILE_PLIST" 2>/dev/null || true
  profile_has() { /usr/libexec/PlistBuddy -c "Print :Entitlements:$1" "$PROFILE_PLIST" >/dev/null 2>&1; }
  if /usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.developer.icloud-container-identifiers" "$PROFILE_PLIST" 2>/dev/null \
      | grep -q "iCloud.com.officecommun.search"; then
    ENTITLEMENTS="build/Search.icloud.entitlements"
    mkdir -p build
    cp "Search.icloud.entitlements" "$ENTITLEMENTS"
    for key in com.apple.developer.icloud-container-environment com.apple.developer.aps-environment; do
      profile_has "$key" || /usr/libexec/PlistBuddy -c "Delete :$key" "$ENTITLEMENTS" >/dev/null
    done
    echo "iCloud: the profile carries iCloud.com.officecommun.search, Sync with iCloud is in"
  else
    echo "iCloud: the profile has no iCloud container, built without Sync with iCloud (Settings says it needs a new build)"
  fi
  rm -f "$PROFILE_PLIST"
fi
if [ -n "$IDENTITY" ]; then
  codesign --force --deep --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" \
    --sign "$IDENTITY" "$APP"
  echo "signed as: $IDENTITY"
else
  # A build that cannot sign at all is not a build: `|| true` here let one
  # through as though it had finished, leaving a bundle that would not open.
  # set -e stops it now, with codesign's own words above.
  codesign --force --deep --sign - "$APP"
  [ "$STEP" != "app" ] && echo "no Developer ID certificate found — the DMG will only open on this Mac" >&2
fi

echo "built: $APP as $SHOWN ($VERSION, $ARCH, build $BUILD)"
[ "$STEP" = "app" ] && exit 0

# The disk image: the app beside a shortcut to Applications, on a white
# window with an arrow between them — drawn by Installer/background.swift and
# laid out by Installer/dmg.py through dmgbuild, which writes the Finder's
# layout file itself, so no Finder is scripted and no window opens mid-build.
# dmgbuild is installed into .build the first time, and needs Python 3 and a
# network then; without it the image is the plain one it always was.
DMG="$OUT/$NAME.dmg"
ART="build/installer"
# [savannah] begin: the feed's signing, checked before anything of the last
# release is replaced: what is asked for and can't be signed stops here.
# Then the last feed goes with the payloads it names, never left beside new
# ones (publish.sh checks their hashes against the feed too).
if [ -n "$IDENTITY" ]; then
  PQ_PUBLIC="$(sed -n 's/.*static let postQuantumKey = "\([A-Za-z0-9+/=]*\)".*/\1/p' Sources/Search/Updater.swift)"
  if [ -n "${SEARCH_MLDSA_KEY_FILE:-}" ] || [ -n "${SEARCH_MLDSA_KEYCHAIN:-}" ]; then
    [ -n "$PQ_PUBLIC" ] || { echo "asked to sign the feed with ML-DSA, but Updater.postQuantumKey is empty" >&2; exit 1; }
    # A trial signature: the key there, and the one whose public half the
    # app carries (mldsa.swift sign refuses another), before anything goes.
    PQ_TRIAL="$(mktemp -d)"
    echo '{}' > "$PQ_TRIAL/feed.json"
    if [ -n "${SEARCH_MLDSA_KEY_FILE:-}" ]; then
      [ -r "$SEARCH_MLDSA_KEY_FILE" ] || { echo "SEARCH_MLDSA_KEY_FILE: can't read $SEARCH_MLDSA_KEY_FILE" >&2; exit 1; }
      swift scripts/mldsa.swift sign "$PQ_TRIAL/feed.json" "$PQ_TRIAL/feed.sig" "$PQ_PUBLIC" < "$SEARCH_MLDSA_KEY_FILE" >/dev/null \
        || { rm -rf "$PQ_TRIAL"; echo "SEARCH_MLDSA_KEY_FILE doesn't sign for Updater.postQuantumKey — nothing replaced" >&2; exit 1; }
    else
      security find-generic-password -s "$SEARCH_MLDSA_KEYCHAIN" -w \
        | swift scripts/mldsa.swift sign "$PQ_TRIAL/feed.json" "$PQ_TRIAL/feed.sig" "$PQ_PUBLIC" >/dev/null \
        || { rm -rf "$PQ_TRIAL"; echo "SEARCH_MLDSA_KEYCHAIN doesn't sign for Updater.postQuantumKey — nothing replaced" >&2; exit 1; }
    fi
    rm -rf "$PQ_TRIAL"
  elif [ -n "$PQ_PUBLIC" ] && [ "$STEP" = "ship" ]; then
    echo "Updater.postQuantumKey is set: ship signs the feed with ML-DSA too — set SEARCH_MLDSA_KEY_FILE or SEARCH_MLDSA_KEYCHAIN" >&2
    exit 1
  fi
fi
rm -f "$OUT/appcast.json" "$OUT/appcast.json.zip"
# [savannah] end
rm -rf "$ART" "$DMG"
# [savannah] begin: the disk image wears the brand, not Search's name — a volume
# called Savannah holding [savannah].app, as it lands in Applications. The
# bundle is only renamed, so its signature holds; the file keeps its fixed
# name for the appcast, with a copy named for the version beside it.
VOLUME="Savannah"
mkdir -p "$ART"
BRANDED="$ART/$BRAND.app"
ditto "$APP" "$BRANDED"
# [savannah] end
DMGBUILD=".build/dmgbuild/bin/dmgbuild"
if [ ! -x "$DMGBUILD" ]; then
  { python3 -m venv .build/dmgbuild && .build/dmgbuild/bin/pip install --quiet "dmgbuild==1.6.7"; } >/dev/null 2>&1 || true
fi
if [ -x "$DMGBUILD" ] \
  && swift Installer/background.swift "$ART" >/dev/null \
  && tiffutil -cathidpicheck "$ART/background.png" "$ART/background@2x.png" -out "$ART/background.tiff" >/dev/null 2>&1
then
  # [savannah] begin: $BRANDED, $VOLUME
  "$DMGBUILD" -s Installer/dmg.py \
    -D app="$BRANDED" -D background="$ART/background.tiff" -D icon="$APP/Contents/Resources/AppIcon.icns" \
    "$VOLUME" "$DMG" >/dev/null
  # [savannah] end
else
  echo "note: no dmgbuild — a plain disk image, without its window laid out" >&2
  STAGE="build/dmg"
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  ditto "$BRANDED" "$STAGE/$BRAND.app" # [savannah]
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDZO -quiet "$DMG" # [savannah] $VOLUME
  rm -rf "$STAGE"
fi
rm -rf "$ART"
[ -n "$IDENTITY" ] && codesign --force --timestamp --sign "$IDENTITY" "$DMG"
echo "packed: $DMG"
# [savannah] The copy named for the version, made once the DMG is final
# [savannah] begin
# (stapled, for ship).
BRANDED_DMG="$OUT/$VOLUME-$VERSION-$ARCH.dmg"
# [savannah] end

# The ZIP is what the updater fetches, and its hash is what the updater
# checks before opening it.
ZIP="$OUT/$NAME.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
echo "packed: $ZIP"

# What the updater reads. The first paragraph of NOTES.md, with the two
# characters JSON minds escaped, is the line under the version in Settings.
# Written last — after notarisation has stapled its ticket to the DMG, which
# changes it — so the DMG's hash is the one people download.
BASE="${SEARCH_DOWNLOAD_URL:-https://officecommun.com/search}"
BASE="${BASE%/}$SUBFOLDER"
NOTES=""
if [ -f NOTES.md ]; then
  NOTES="$(awk 'NF { printf "%s%s", (n++ ? " " : ""), $0; next } n { exit }' NOTES.md \
    | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
fi
# The AI add-on's engine (engine.sh), when this release offers one: Apple
# Silicon only for now. SEARCH_AI_ENGINE_VERSION names it — a number that
# only goes up, as Search never takes a lower one — and the signed,
# notarised binary in build/engine/ goes beside the other files, under ai/,
# with its hash and size in the feed. The feed's own signature is what
# vouches for them; Search then checks the engine's signature itself.
AIBLOCK=""
write_engine() {
  local ENGINE="build/engine/search-ai-engine-arm64"
  [ "$ARCH" = "arm64" ] && [ -n "${SEARCH_AI_ENGINE_VERSION:-}" ] || return 0
  [[ "$SEARCH_AI_ENGINE_VERSION" =~ ^[0-9]+$ ]] || { echo "SEARCH_AI_ENGINE_VERSION is a whole number" >&2; exit 1; }
  [ -f "$ENGINE" ] || { echo "$ENGINE is missing — ./engine.sh arm64 makes it" >&2; exit 1; }
  codesign --verify --strict -R='anchor apple generic and identifier "com.officecommun.search.ai-engine" and certificate leaf[subject.OU] = "7BYKA895MC"' "$ENGINE" \
    || { echo "$ENGINE isn't signed with the Developer ID as com.officecommun.search.ai-engine" >&2; exit 1; }
  local FILE="search-ai-engine-arm64-$SEARCH_AI_ENGINE_VERSION"
  mkdir -p "$OUT/ai"
  cp "$ENGINE" "$OUT/ai/$FILE"
  AIBLOCK=",
  \"ai\": {\"engine\": {\"version\": $SEARCH_AI_ENGINE_VERSION, \"url\": \"$BASE/ai/$FILE\", \"sha256\": \"$(shasum -a 256 "$ENGINE" | cut -d' ' -f1)\", \"size\": $(stat -f%z "$ENGINE")}}"
  echo "engine: $OUT/ai/$FILE"
}
# The developer tools packages for this chip, built and signed by
# build_devtools, each served from devtools/ beside the other files, with
# its hash, size and its executable's hash in the feed. As for the engine,
# the feed's signature vouches for them; Search checks each package's own
# signature before every load.
DEVBLOCK=""
write_devtools() {
  local ENTRIES="" PACKAGE ENTRY
  for PACKAGE in "${DEVTOOLS_PACKAGES[@]}"; do
    case "$BUILT_DEVTOOLS" in *" $PACKAGE "*) ;; *) build_devtools "$PACKAGE" ;; esac
    ENTRY="$OUT/devtools/$PACKAGE.entry.json.feed"
    cp "$OUT/devtools/$PACKAGE.entry.json" "$ENTRY"
    plutil -insert url -string "$BASE/devtools/$(plutil -extract file raw -o - "$ENTRY")" "$ENTRY"
    plutil -remove file "$ENTRY"
    plutil -convert json -r "$ENTRY"
    ENTRIES="$ENTRIES${ENTRIES:+,}
$(cat "$ENTRY")"
    rm -f "$ENTRY"
  done
  [ -n "$ENTRIES" ] && DEVBLOCK=",
  \"devtools\": [$ENTRIES]"
  echo "devtools: ${#DEVTOOLS_PACKAGES[@]} package(s) in the feed"
}
# ML-DSA-65, on top of the Developer ID signature (idea 1722): the private
# key from SEARCH_MLDSA_KEY_FILE (a file scripts/mldsa-keygen wrote) or
# SEARCH_MLDSA_KEYCHAIN (the service of a generic password holding the same
# text), never from the repo. Asked for and not possible → stop. Once
# Updater.postQuantumKey is set, ship insists on it.
sign_postquantum() {
  local PUBLIC
  PUBLIC="$(sed -n 's/.*static let postQuantumKey = "\([A-Za-z0-9+/=]*\)".*/\1/p' Sources/Search/Updater.swift)"
  if [ -n "${SEARCH_MLDSA_KEY_FILE:-}" ] || [ -n "${SEARCH_MLDSA_KEYCHAIN:-}" ]; then
    [ -n "$PUBLIC" ] || { echo "asked to sign the feed with ML-DSA, but Updater.postQuantumKey is empty — paste the key scripts/mldsa-keygen printed" >&2; exit 1; }
    if [ -n "${SEARCH_MLDSA_KEY_FILE:-}" ]; then
      [ -r "$SEARCH_MLDSA_KEY_FILE" ] || { echo "SEARCH_MLDSA_KEY_FILE: can't read $SEARCH_MLDSA_KEY_FILE" >&2; exit 1; }
      swift scripts/mldsa.swift sign "$1/appcast.json" "$1/appcast.json.mldsa65" "$PUBLIC" < "$SEARCH_MLDSA_KEY_FILE"
    else
      security find-generic-password -s "$SEARCH_MLDSA_KEYCHAIN" -w \
        | swift scripts/mldsa.swift sign "$1/appcast.json" "$1/appcast.json.mldsa65" "$PUBLIC"
    fi
    [ -s "$1/appcast.json.mldsa65" ] || { echo "no ML-DSA signature came out — not packing the feed" >&2; exit 1; }
    echo "signed (ML-DSA-65): $1/appcast.json.mldsa65"
  elif [ -n "$PUBLIC" ] && [ "$STEP" = "ship" ]; then
    echo "Updater.postQuantumKey is set: ship signs the feed with ML-DSA too — set SEARCH_MLDSA_KEY_FILE or SEARCH_MLDSA_KEYCHAIN" >&2
    exit 1
  fi
}
write_appcast() {
  local DMGSHA
  DMGSHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
  write_engine
  write_devtools
  # [savannah] begin: written beside the last feed, put in its place only
  # once signed: a signing that fails leaves the last release set whole.
  rm -f "$OUT/appcast.json.next" "$OUT/appcast.json.zip.next"
  cat > "$OUT/appcast.json.next" <<JSON
{
  "version": "$VERSION",
  "build": $BUILD,
  "url": "$BASE/$NAME.zip",
  "dmg": "$BASE/$NAME.dmg",
  "sha256": "$SHA",
  "dmgSha256": "$DMGSHA",
  "notes": "$NOTES",
  "minimumSystemVersion": "$MINIMUM"$AIBLOCK$DEVBLOCK
}
JSON
  # [savannah] end
  # The same file, signed with the Developer ID that signs the app (codesign
  # keeps the signature in the file's extended attributes, ditto carries them
  # in the ZIP). Builds from 1.0.4 read only this one; older ones read the
  # plain file beside it. No key of its own to keep, or to lose.
  # [savannah] Search: rm -f "$OUT/appcast.json.zip" here; now below, once signed
  if [ -n "$IDENTITY" ]; then
    local SIGNED
    SIGNED="$(mktemp -d)"
    cp "$OUT/appcast.json.next" "$SIGNED/appcast.json" # [savannah]
    codesign --force --timestamp --sign "$IDENTITY" --identifier com.officecommun.search.appcast "$SIGNED/appcast.json"
    sign_postquantum "$SIGNED"
    ditto -c -k --sequesterRsrc "$SIGNED" "$OUT/appcast.json.zip.next" # [savannah]
    rm -rf "$SIGNED"
  fi # [savannah]
  # [savannah] begin: all signed: the new set in place of the last
  mv -f "$OUT/appcast.json.next" "$OUT/appcast.json"
  echo "wrote: $OUT/appcast.json ($VERSION, $ARCH, build $BUILD)"
  if [ -f "$OUT/appcast.json.zip.next" ]; then
    mv -f "$OUT/appcast.json.zip.next" "$OUT/appcast.json.zip"
    echo "signed: $OUT/appcast.json.zip"
  else
    rm -f "$OUT/appcast.json.zip"
  fi
  # [savannah] end
}
if [ "$STEP" = "dmg" ]; then write_appcast; cp "$DMG" "$BRANDED_DMG"; echo "copied: $BRANDED_DMG"; exit 0; fi # [savannah] the copy

# Notarisation: Apple looks both over. The ticket is stapled to the image,
# so it opens on a Mac that has never seen this app and is offline; the ZIP
# is fetched by an app that already trusts it, and is left as hashed.
[ -z "$IDENTITY" ] && { echo "can't ship without a Developer ID certificate" >&2; exit 1; }
for PACKAGE in "${DEVTOOLS_PACKAGES[@]}"; do build_devtools "$PACKAGE"; done
for FILE in "$DMG" "$ZIP" "$OUT"/devtools/*.zip; do
  xcrun notarytool submit "$FILE" --keychain-profile "${SEARCH_NOTARY_PROFILE:-search}" --wait
done
xcrun stapler staple "$DMG"
cp "$DMG" "$BRANDED_DMG" # [savannah]
write_appcast
echo "shipped: $DMG, $ZIP, $OUT/appcast.json and its signed ZIP — ./publish.sh <folder> puts them on the site"
