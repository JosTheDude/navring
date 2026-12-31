#!/bin/sh
# Prints the Homebrew cask for the zip build.sh made: navring, or navring@beta if given as $1. The release workflow pushes it to JosTheDude/homebrew-tap.
set -eu
cd "$(dirname "$0")/.."
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
SHA=$(shasum -a 256 "build/Navring-$VERSION.zip" | cut -d' ' -f1)
NAME=${1:-navring}
case $NAME in
navring) OTHER=navring@beta LIVECHECK='url :url
    strategy :github_latest' ;;
navring@beta) OTHER=navring LIVECHECK='skip "Updated by the release workflow"' ;;
*) echo "unknown cask $NAME" >&2; exit 1 ;;
esac
# A stapled app has Apple's ticket in this file, and opens without help
POSTFLIGHT=
if ! unzip -Z1 "build/Navring-$VERSION.zip" | grep -qx Navring.app/Contents/CodeResources; then
    POSTFLIGHT='
  # Release builds are not notarized, so Gatekeeper would block the first launch.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Navring.app"]
  end
'
fi
cat <<CASK
cask "$NAME" do
  version "$VERSION"
  sha256 "$SHA"

  url "https://github.com/JosTheDude/navring/releases/download/v#{version}/Navring-#{version}.zip"
  name "Navring"
  desc "Radial menu of file, media and system tools"
  homepage "https://github.com/JosTheDude/navring"

  livecheck do
    $LIVECHECK
  end

  auto_updates true
  conflicts_with cask: "$OTHER"
  depends_on macos: :sonoma

  app "Navring.app"
$POSTFLIGHT
  uninstall quit: "io.github.josthedude.Navring"

  # The folder in the trash list holds the note that sleep must be turned back on, so that happens first. The rule
  # installed for lid-closed mode allows exactly this command without a password.
  zap script: {
        executable: "/bin/sh",
        args:       ["-c", "! test -e /etc/sudoers.d/navring-\$(id -u) || sudo -n /usr/bin/pmset -a disablesleep 0"],
      },
      delete: "/etc/sudoers.d/navring-*",
      trash:  [
        "~/Library/Application Support/Navring",
        "~/Library/Preferences/io.github.josthedude.Navring.plist",
      ]
end
CASK
