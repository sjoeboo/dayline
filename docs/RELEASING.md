# Releasing to TestFlight

TestFlight and App Store builds sync with CloudKit's **Production** environment. Every Debug build you run from Xcode
syncs with **Development**. They're separate databases: data from one doesn't appear in the other.

## One-time setup

1. **App Store Connect → Apps → + → New App.** Platforms iOS and macOS, bundle ID = `DAYLINE_BUNDLE_ID` from
   `Config/Local.xcconfig`, SKU anything (e.g. `dayline`). The name must be unique on the App Store; the home-screen
   name stays "Dayline" either way. Accept any pending agreements under Business.
2. **Deploy the CloudKit schema** (docs/SYNC.md → *Deploy Schema to Production*): CloudKit Console → the container →
   Development → **Deploy Schema Changes…**. Check that the diff has `CD_Completion` and `CD_TaskList.CD_kind`. Do
   this again after every schema version.
3. **Move your own data across:** in the current build, Settings → Import & Export → **Export**. After installing the
   TestFlight build, **Import** that file there.
4. Install **TestFlight** on each device.
5. **Give the script a way to sign in**, one of:
   - Xcode → Settings → Accounts → **+** → Apple ID (simplest; the script then just works), or
   - an App Store Connect API key: App Store Connect → Users and Access → Integrations → **Team Keys** → +, role
     **Admin**. Cloud signing (Apple's managed distribution certificate, used when this Mac has none) needs it: an
     *App Manager* key fails the export with "Cloud signing permission error". Download the `.p8` (once only) somewhere outside the repo, e.g. `~/.appstoreconnect/`,
     and set `ASC_KEY_PATH`, `ASC_KEY_ID` (the key's ID) and `ASC_ISSUER_ID` (shown above the keys list) in your shell
     profile. Never commit the key.

## Each release

```bash
scripts/release.sh all --upload     # or: ios / mac; drop --upload to archive and export locally only
```

- Needs a clean working tree (the build must match a commit). Run it from `main`.
- The build number is the commit count, so each new commit gets a higher one. To re-upload the same commit, set
  `BUILD_NUMBER=<higher number>`.
- Bump `MARKETING_VERSION` in `project.yml` for a new version (1.0.1, 1.1.0, …).
- Signing is automatic. The first run creates an Apple Distribution certificate and App Store profiles if they
  don't exist.
- Builds show up in App Store Connect → TestFlight 10–30 minutes after uploading. Internal testers (your team, up to
  100) get them without review. External testers need Beta App Review, a beta description and a privacy policy URL.

Before a release, also check:

- The CHANGELOG `[Unreleased]` section is up to date. Move it under the new version.
- A schema change since the last release has been deployed to Production (step 2).

## Troubleshooting

- **"Cloud signing permission error"**: the API key's role can't use Apple's cloud-managed distribution certificate.
  Use an *Admin* key, or sign in to Xcode and run without the key:
  `env -u ASC_KEY_PATH -u ASC_KEY_ID -u ASC_ISSUER_ID scripts/release.sh all --upload`.
- **"Failed to Use Accounts … App Store Connect access is required"**: Xcode's saved session for your Apple ID has
  expired, and the command line can't ask you to sign in. Xcode → Settings → Accounts → remove and re-add the
  account (check the team shows *Admin* or *Account Holder*), then run the script again.
- **"No Accounts"**: no Apple ID is signed in to Xcode and no API key is set.
- To upload by hand, open `build/release/<platform>/Dayline.xcarchive` and use the Organizer's **Distribute App**.
