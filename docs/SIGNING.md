# Signing and CloudKit

Local source builds require no Gumpli credentials. Cloud sync is disabled by default to avoid instantiating CloudKit from an unprovisioned process.

1. Install full Xcode and select it with `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.
2. Copy `Config/Signing.example.xcconfig` to ignored `Config/Signing.local.xcconfig`.
3. Register your own Mac app, mobile app, share-extension identifiers, App Group, and private CloudKit container with your Apple Developer team. Replace the example identifiers; they are not a claim of domain or bundle-ID ownership.
4. Enable the same App Group for the mobile app and extension. Enable CloudKit and remote notifications for the main applications. Never reuse Pesty's container, certificate, provisioning profile, or keys.
5. Set `GUMPLI_CLOUD_ENABLED = YES` only in a properly provisioned build, then regenerate with `xcodegen generate`.
6. Build and run the mobile app and share extension using your team in Xcode. Initialize the development CloudKit schema and test Mac → iPhone → iPad and offline reconciliation before deploying the schema to production.

For a direct Mac build, pass `GUMPLI_MAC_BUNDLE_ID`, `GUMPLI_CLOUD_CONTAINER`, and `GUMPLI_CLOUD_ENABLED=YES` to `scripts/build_app.sh`. Embed your own matching provisioning profile in `Contents/embedded.provisionprofile`, then sign using your Developer ID and an entitlements plist containing that profile's permitted CloudKit container, team/application identifier, iCloud environment, and push entitlements. The exact values must match YOUR profile; no signing material is supplied by this repository.

`scripts/sign_notarize.sh` requires explicit `SIGN_IDENTITY`, `ASC_KEY`, `ASC_KEY_ID`, and `ASC_ISSUER`. For a cloud-enabled Mac app, provide the matching profile-derived entitlements through `GUMPLI_ENTITLEMENTS`. Set `CONFIGURATION=release UNIVERSAL=1` when building release binaries. Never commit your profile, API key, certificate, or local signing file.

**Unverified release gates:** Developer ID CloudKit provisioning, real-device push delivery, production schema deployment, App Store review, notarization, and Intel hardware validation. A local ad hoc signature is not a public release signature. No release is published automatically by the workflows.
