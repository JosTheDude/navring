#!/bin/sh
# Prints the Homebrew cask for the zip build.sh made. The release workflow pushes it to JosTheDude/homebrew-tap.
set -eu
cd "$(dirname "$0")/.."
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
SHA=$(shasum -a 256 "build/Navring-$VERSION.zip" | cut -d' ' -f1)
cat <<CASK
cask "navring" do
  version "$VERSION"
  sha256 "$SHA"

  url "https://github.com/JosTheDude/navring/releases/download/v#{version}/Navring-#{version}.zip"
  name "Navring"
  desc "Radial menu of file, media and system tools"
  homepage "https://github.com/JosTheDude/navring"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Navring.app"

  # Release builds are not notarized, so Gatekeeper would block the first launch.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Navring.app"]
  end

  uninstall quit: "io.github.josthedude.Navring"

  zap trash: [
    "~/Library/Application Support/Navring",
    "~/Library/Preferences/io.github.josthedude.Navring.plist",
  ]
end
CASK
