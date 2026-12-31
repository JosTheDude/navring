# Switching to a Developer ID and notarization

The build is ready for this. It stays off until the values below exist, and it takes **two releases**, in this order.

Why two: the updater only installs an app that fits the signing rule of the copy that is running. In 0.2.2 and earlier that rule is the self-signed certificate alone, so those copies refuse anything signed with a Developer ID.

## 1. The bridge release, still self-signed

1. Find the Team ID under [Membership details](https://developer.apple.com/account#MembershipDetailsCard).
2. Put it in `scripts/build.sh`, as `APPLE_TEAM_ID=${APPLE_TEAM_ID:-TEAMID1234}`.
3. Release as usual. From this version on, the updater accepts both certificates.

Leave it out for a few weeks. People who skip it see "The download isn't signed by the maker of this copy" on the next update, and have to install the disk image or use `brew upgrade --greedy`.

## 2. The Developer ID release

1. Make a key and a request. Apple only takes RSA 2048 here.

   ```sh
   mkdir -p -m 700 ~/Keys/apple-developer-id && cd ~/Keys/apple-developer-id && umask 077
   openssl req -new -newkey rsa:2048 -nodes -keyout key.pem -out request.csr -subj "/CN=Navring"
   ```

2. As the Account Holder, create a **Developer ID Application** certificate (G2 Sub-CA) from `request.csr` at [Certificates](https://developer.apple.com/account/resources/certificates/add). Save it there as `developerID_application.cer`.
3. Put the key, the certificate and Apple's intermediate in one file. The Developer ID certificate has to come before the intermediate.

   ```sh
   curl -fO https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
   { cat key.pem; openssl x509 -inform der -in developerID_application.cer; openssl x509 -inform der -in DeveloperIDG2CA.cer; } > signing.pem
   ```

4. Create a **team** API key with the Developer role in [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api). The `.p8` downloads only once, so save it as `~/Keys/apple-developer-id/notary.p8`.
5. Try it on this Mac first. A new account's first submission can take hours, and the build gives up waiting after 30 minutes.

   ```sh
   security import signing.pem -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
   # then, in this repository:
   SIGN_IDENTITY="Developer ID Application: NAME (TEAMID1234)" NOTARY_KEY=~/Keys/apple-developer-id/notary.p8 \
     NOTARY_KEY_ID=... NOTARY_ISSUER=... ./scripts/build.sh
   spctl --assess --type execute -vv build/Navring.app   # source=Notarized Developer ID
   ```

   If Apple says no, `xcrun notarytool log SUBMISSION_ID --key ... --key-id ... --issuer ...` says why.

6. Set the secrets, which only `v*` tags can read. This replaces the self-signed certificate, which stays in `~/Keys/mac-codesign`.

   ```sh
   gh secret set SIGNING_CERTIFICATE --env release < ~/Keys/apple-developer-id/signing.pem
   gh secret set NOTARY_KEY --env release < ~/Keys/apple-developer-id/notary.p8
   gh secret set NOTARY_KEY_ID --env release
   gh secret set NOTARY_ISSUER --env release
   ```

7. In the same commit as the version, remove what is no longer true:
   - `scripts/disk-image.swift`: the two "If macOS blocks it" lines, then run it to redraw the picture
   - `README.md`: steps 2 and 3 of "Install without Homebrew"
   - `site/about.js`, `site/legal.js` and `site/public/index.html`: the notarization answer and sentence, then `bun pages.js` in `site`
   - `site/DESIGN.md`: the mention of no notarization
8. Release. The workflow fails before publishing if the app is not notarized, and the Homebrew cask stops removing the download mark by itself.
9. Change `SIGN_IDENTITY` in `~/.zshenv`, and add the new files to `~/Keys/README.md`.

macOS may ask people for Navring's permissions again after this release, because permissions are tied to the signature. Say so in the release notes.
