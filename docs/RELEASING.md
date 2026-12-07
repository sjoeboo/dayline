# Releasing

CI puts every green build of `main` on TestFlight. From there, a public TestFlight link and the App Store are
manual steps in App Store Connect: see [Public beta](#public-beta-testflight-link) and
[The App Store](#the-app-store).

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

## Automatic TestFlight uploads

The `testflight` job in `.github/workflows/ci.yml` runs after `build-and-test` (lint, package tests, the macOS build
and the iOS UI tests) passes on every push to `main` and
runs `scripts/release.sh all --upload` on a GitHub macOS runner, so merging a PR is all a release takes. Builds land
in TestFlight 10–30 minutes after the job finishes.

- Skip an upload: put `[skip testflight]` in the commit message (the merge commit's, for a merged PR).
- Upload a branch, or re-run after fixing a setting: Actions → CI → **Run workflow**.
- Still manual: deploying a CloudKit schema change to Production (step 2 above), bumping `MARKETING_VERSION`, and
  the CHANGELOG.

### One-time setup

An App Store Connect API key with the **Admin** role (step 5 above; the runner has no certificates, so it relies on
Apple's cloud signing, which needs Admin). Then, from the repo, with your values:

```bash
gh secret set ASC_KEY_P8 < ~/.appstoreconnect/AuthKey_XXXXXXXXXX.p8   # the key file's contents
gh secret set ASC_KEY_ID --body XXXXXXXXXX
gh secret set ASC_ISSUER_ID --body 00000000-0000-0000-0000-000000000000
```

The identifiers aren't secret, so they're repository variables (visible in logs). These copy them from your
`Config/Local.xcconfig`:

```bash
for name in DEVELOPMENT_TEAM DAYLINE_BUNDLE_ID DAYLINE_APP_GROUP DAYLINE_ICLOUD_CONTAINER; do
  gh variable set "$name" --body "$(sed -n "s/^ *$name *= *//p" Config/Local.xcconfig)"
done
```

If one is missing, the job's first step fails and names it.

### Server image

The `server-image` jobs publish Dayline Server to `ghcr.io/sjoeboo/dayline-server` on the same pushes, after the
server's Linux tests pass: amd64 and arm64 built natively, joined into one tag. Tags: `latest` (main only), the build
number (`git rev-list --count HEAD`, as for TestFlight) and `sha-<commit>`. No secrets: the job's `GITHUB_TOKEN`
has `packages: write`.

One-time: after the first publish, open the package (your profile → Packages → dayline-server) → Package settings →
Change visibility → **Public**, so people can pull it without signing in. New packages start private. The image's
source label links it to this repository.

### Pull request checks

Pull requests run `build-and-test` too, but nothing makes a merge wait for it. Hosted macOS runners can queue for
minutes ("not acquired by Runner … capacity constraints"), so a PR merged quickly may get its result after the merge,
or a run that never started. `main` re-runs everything before uploading, so a failure there stops the TestFlight
build either way. To block merges on it: Settings → Branches → add a rule for `main` → Require status checks →
`build-and-test`.

### If the job fails

- **"Cloud signing permission error"** or **"No Accounts"**: the key isn't Admin, or `ASC_KEY_ID` / `ASC_ISSUER_ID`
  don't match the `.p8`.
- **"The bundle version must be higher"**: a build with that number already exists (for example, one uploaded by hand
  from a commit that's ahead of `main`). Push another commit, or run the workflow after setting a higher
  `BUILD_NUMBER`.
- Signing on a fresh runner creates an *Apple Development* certificate through the API key on each run; it only signs
  the archive before export re-signs it for distribution. The `testflight` job revokes it afterwards
  (`scripts/revoke-run-certificates.swift`: only development certificates whose key is in that runner's keychain, and
  only when `CI=true`), so they don't pile up. If a run couldn't (a warning on the run), or the archive fails with
  **"Your account has reached the maximum number of certificates"**, revoke the stale *Apple Development*
  certificates under Certificates, Identifiers & Profiles (keep the one for your own Mac) and re-run the job.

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

## Public beta (TestFlight link)

The quickest way to let people try Dayline: a link anyone can open on their iPhone, iPad or Mac, no App Store
review of the listing, up to 10,000 testers. Builds expire after 90 days, and CI keeps uploading new ones.

1. App Store Connect → the app → **TestFlight** → **Test Information**: a beta description, a feedback email, and a
   privacy policy URL (`https://github.com/sjoeboo/dayline/blob/main/docs/PRIVACY.md` works). Do it for iOS and for
   macOS.
2. **External Testing → +** → a group, e.g. *Public*. Add the latest build (iOS and macOS separately).
3. The first build of each version goes to **Beta App Review** (usually under a day). Later builds of the same
   version usually go straight out.
4. In the group, **Enable Public Link**, optionally with a tester limit. Put the link in the README's *Install*
   section.

Turn on **Automatically distribute** builds in the group so each CI upload reaches testers without a click.

## The App Store

The app record already exists for TestFlight (both platforms, one record), so going to the App Store is filling in
the listing and submitting a build you've already tested. iOS and macOS are separate versions in the same record;
submit them together or one at a time.

### 1. Business and compliance (once)

- **Business → Agreements**: the *Free Apps* agreement is active (it is if TestFlight works). Paid apps would also
  need the *Paid Apps* agreement, banking and tax forms.
- **Business → Compliance → Digital Services Act**: declare whether you're a *trader*. A free hobby app is usually
  *not a trader*; if you are one, your address and phone number are shown on the EU store. Without a declaration
  the app isn't offered in the EU.
- Export compliance is answered already: `ITSAppUsesNonExemptEncryption = false` in `project.yml`, so builds don't
  ask.

### 2. App information (once, shared by both platforms)

App Store Connect → the app → **General → App Information**:

- **Name** (30 characters, unique on the store) and **Subtitle** (30), e.g. *Tasks, agenda and calendar*.
- **Category**: Productivity (secondary: maybe Utilities).
- **Content Rights**: no third-party content.
- **Age Rating**: answer the questionnaire; Dayline has no user-generated content shared with others, no web
  browsing, nothing mature, so it lands at the lowest rating.
- **Privacy Policy URL** (required): the PRIVACY.md link above.

**App Privacy** → *Get Started* → **"No, we do not collect data from this app"** (reasoning in
[PRIVACY.md](PRIVACY.md#app-store-privacy-answers)). This shows as *Data Not Collected* on the listing.

**Pricing and Availability**: Free, all territories (or pick). Decide whether to offer the iPad app on Apple Vision
Pro (it's on by default and untested there).

### 3. The version page (per platform)

**iOS App → 1.0 Prepare for Submission** (and the same under **macOS App**):

- **Screenshots** (up to 10 each; the largest size is required and scaled down for smaller devices):
  - iPhone 6.9": 1320 × 2868 (iPhone 17 Pro Max simulator, `xcrun simctl io booted screenshot`).
  - iPad 13": 2064 × 2752 (iPad Pro 13-inch simulator).
  - Mac: 16:10, e.g. 2880 × 1800 or 1440 × 900.
  The README images in `docs/images/` are a good shot list; capture them full size with
  `-DaylineInMemory -DaylineSeedSampleData` so no personal data shows.
- **Promotional text** (170, editable any time), **Description** (4000), **Keywords** (100 characters, comma
  separated, don't repeat the name: e.g. `todo,tasks,planner,agenda,calendar,reminders,checklist,gtd,habits,todoist`).
- **Support URL** (required): `https://github.com/sjoeboo/dayline/issues`. **Marketing URL**: the repo, optional.
- **Copyright**: `2026 <your name>`.
- **Build**: pick a TestFlight build (the one you've been testing; only builds of this version are offered).
- **App Review Information**: your contact details, **Sign-in required: off**, and notes, e.g.:

  > Dayline works without an account: tasks are stored on the device and synced through the user's own iCloud.
  > Calendar access is optional and read-only (Agenda). "Dayline Server" in Settings → Sync is an optional,
  > self-hosted alternative to iCloud; a demo server is at <url>, sign in as <user> / <password>.

  Reviewers test whatever they can see. If you can, run a small demo Dayline Server and give them an account;
  otherwise say plainly that it's for people who run their own server.
- **Version Release**: *Manually release this version* for the first one, so you choose launch day. On iOS you can
  also turn on **Phased Release** (7 days, for automatic updates only).

### 4. Submit

**Add for Review** → **Submit to App Review**. Review usually takes a day or two. If it's rejected, the message in
App Store Connect cites a guideline; reply there or fix and resubmit the same version with a new build.

Likely questions for Dayline:

- **5.1.1(v), account deletion**: the app can create a Dayline Server account (Settings → Sync, invite link), so it
  must also delete one. Settings → Sync → **Delete Account…** does (with the password). If a reviewer asks, point
  them there.
- **2.1, completeness**: every feature must work for the reviewer, which is why the demo server helps.
- **Purpose strings**: calendars and local network are in `project.yml`; notifications need none.

### 5. After approval

- **Release** (if manual), then share the App Store link. The TestFlight public link can stay up for betas.
- **Bump `MARKETING_VERSION`** in `project.yml` straight away (1.0.1 or 1.1.0). Once 1.0.0 is approved, App Store
  Connect rejects new uploads with that version, so CI's TestFlight job fails until you do.
- Each later release: bump the version, merge, let CI upload, then **+ Version or Platform** in App Store Connect,
  fill in **What's New** (from the CHANGELOG), pick the build and submit. Updates are reviewed too, usually faster.

## Troubleshooting

- **"Cloud signing permission error"**: the API key's role can't use Apple's cloud-managed distribution certificate.
  Use an *Admin* key, or sign in to Xcode and run without the key:
  `env -u ASC_KEY_PATH -u ASC_KEY_ID -u ASC_ISSUER_ID scripts/release.sh all --upload`.
- **"Failed to Use Accounts … App Store Connect access is required"**: Xcode's saved session for your Apple ID has
  expired, and the command line can't ask you to sign in. Xcode → Settings → Accounts → remove and re-add the
  account (check the team shows *Admin* or *Account Holder*), then run the script again.
- **"No Accounts"**: no Apple ID is signed in to Xcode and no API key is set.
- To upload by hand, open `build/release/<platform>/Dayline.xcarchive` and use the Organizer's **Distribute App**.
