# Xcode and Mac App Store distribution

Open `BurnInspector.xcodeproj` (Xcode with Swift 6 tools), select the **Burn Inspector** scheme and **My Mac**, then use Product → Run. The shared scheme uses Release for Run, Profile, Analyze, and Archive. The app supports macOS 14+; archives contain both Apple silicon and Intel code.

The native application target compiles the existing `Sources/BurnInspector` files and links the four libraries from the local Swift package. There are no remote packages or project-generation tools to install. When adding a GUI Swift file outside Xcode, also add it to the app target's Compile Sources. Library sources remain managed by `Package.swift`. Run the existing tests with `./scripts/test.sh`; the application scheme does not contain a separate test target.

## Configure your release

1. Add your Apple Developer account in Xcode Settings → Accounts. In the **Burn Inspector** target's Signing & Capabilities, select your paid developer **Team** and keep automatic signing enabled. No personal team or signing identity is committed.
2. Confirm the bundle identifier (`com.makevoid.burn-inspector`) is available in your account and matches the macOS app record you create in App Store Connect. Change it in the target's build settings if needed.
3. Set **Marketing Version** and **Current Project Version** in the target's build settings. Increment the build number for each upload.
4. Fill `Xcode/Assets.xcassets/AppIcon.appiconset` in Xcode with your production icon, including the 512 pt @2x (1024 × 1024 px) image. The committed catalog contains empty slots; an unsigned archive builds without artwork, but App Store submission still needs an icon.
5. Run the signed, sandboxed app. Check Open, Finder Open With, image save, video playback, video export to a new file, replacement of an existing export, and cancellation. Choose files and destinations through the app's panels; command-line paths alone do not grant sandbox access.
6. Use Product → Archive, then **Distribute App → App Store Connect** in Organizer. After Apple processes the upload, manage TestFlight testing or submit the version for review in App Store Connect. Complete the store listing, screenshots, support/privacy URLs, and privacy answers there.

The target enables App Sandbox, user-selected read/write file access, and Hardened Runtime. It has no network, camera, microphone, or broad folder permissions. Selected input URLs stay accessible while a document is open; video exports stage in a Foundation-provided replacement directory on the destination volume. The privacy manifest declares no tracking or collected data and explains the app's own preference storage using UserDefaults reason `CA92.1`.

See Apple's [App Sandbox configuration](https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox), [distribution preparation](https://developer.apple.com/documentation/xcode/preparing-your-app-for-distribution), and [required-reason API guidance](https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest).

## Verify an archive without signing credentials

```sh
xcodebuild -project BurnInspector.xcodeproj \
  -scheme 'Burn Inspector' -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath DerivedData \
  -archivePath 'artifacts/xcode/Burn Inspector.xcarchive' \
  CODE_SIGNING_ALLOWED=NO archive

./scripts/verify-app-bundle.sh \
  'artifacts/xcode/Burn Inspector.xcarchive/Products/Applications/Burn Inspector.app'
```

This checks compilation and packaging, not distribution signing or Apple's upload validation. Use Xcode with your selected team to produce the signed archive for uploading.

## Bundle contents

The app includes only its executable, app metadata/signature, production icon assets, privacy manifest, MIT license notice, and the `BurnInspector_BurnProcessing.bundle` containing `Bilateral.metal`. The local libraries link into the executable. Debug symbols remain outside the `.app` in the archive. The CLI, tests, `tmp/`, `artifacts/`, reference checkout, demo inputs/outputs, docs, and screenshots are not resources of the app target.

`verify-app-bundle.sh` rejects files outside this explicit allowlist. Run it against the application in each release archive. It also runs automatically in `scripts/build.sh`, which packages only the named shader bundle into a fresh staging app, avoiding wildcard copies and stale assets from earlier builds. The script-built app remains an ad-hoc-signed local development build; use the Xcode project for App Store distribution.
