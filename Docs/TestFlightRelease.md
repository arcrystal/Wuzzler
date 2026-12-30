# Wuzzler Daily TestFlight release

Use an enrolled Apple Developer team with access to signing and the Wuzzler Daily record in App Store Connect. The release gate builds an **unsigned** archive for inspection. Only the signed export can go to TestFlight.

## 1. Check the app record

- Confirm the explicit App ID `CotterCrystal.Wuzzler`, Game Center capability, app record and availability of the name **Wuzzler Daily**. Use English (U.S.), Games → Word and SKU `wuzzler-daily-ios` for a new record.
- Match [Game Center setup](GameCenterSetup.md) and [the artwork and metadata](../ReleaseAssets/GameCenter/) against the four recurring leaderboards and eight achievements. Include new components with the [first App Review submission](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-game-center-components/).
- Enter the [support URL](https://arcrystal.github.io/Wuzzler/support/), [privacy URL](https://arcrystal.github.io/Wuzzler/privacy/) and private feedback and review contacts in App Store Connect. Assign someone to monitor [public issues](https://github.com/arcrystal/Wuzzler/issues) and TestFlight feedback. Leave private contact information out of git.
- Review the age rating, privacy disclosures, export compliance and [screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) for the actual build. The project declares `ITSAppUsesNonExemptEncryption = NO`. Reassess before submitting if the app's use of encryption changes.
- Compare the archived privacy report to [Apple’s disclosure guidance](https://developer.apple.com/app-store/app-privacy-details/) and the actual services before certifying App Privacy. The manifest covers Gameplay Content and User ID for [Game Center scores and players](https://developer.apple.com/help/app-store-connect/configure-game-center/manage-scores-and-players). It conservatively treats [GitHub Pages security logs](https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages#data-collection) as linked Other Data Types because IP addresses are retained. Verify the category and linkage with the hosting arrangements. These declarations use App Functionality with tracking off.

## 2. Choose the candidate

Confirm the highest previously uploaded build number for version 1.0. Choose a greater, unused positive integer. The checked-in number alone cannot establish availability.

From a clean `main` synchronized with `origin/main`, set `BUILD_NUMBER` to that confirmed value, then run the following.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version
Scripts/prepare_testflight_build.sh "$BUILD_NUMBER" --app-store-confirmed
```

Commit and push any resulting build-number change. If the number already matches, use the clean commit. Run the checks below on that exact revision. Keep local notes outside source control.

## 3. Verify the exact commit

The release toolchain is **Xcode 27.3 (27C47)** and **iphoneos27.3**. Keep the iOS 17 deployment target and Swift 5 language mode. The [iOS workflow](../.github/workflows/ios-ci.yml) also checks Xcode 26.6 (17F113, iphoneos26.5). Resolve failures on either lane before distributing. Check the [runner inventory](https://github.com/actions/runner-images) before changing toolchain pins.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
GATE_DIR="$(mktemp -d)/release"
Scripts/run_release_gate.sh \
  --lane xcode27-release --output-dir "$GATE_DIR" \
  --expected-xcode-build 27C47 --expected-sdk iphoneos27.3
Scripts/check_content_endpoint.py --minimum-future-days 30 --match-source
```

The gate checks the puzzle files and Game Center assets, runs unit and UI tests on a primary iPhone, repeats gameplay checks on a compact iPhone and iPad, analyzes Release and audits an unsigned arm64 archive. It checks packaged content, metadata, launch screen, iPad orientations, privacy manifest, icon sources and dSYM. For duplicate simulator installations, pass `--simulator-runtime` with the desired installed OS version or build number. The gate creates and deletes its own simulators.

Check the live site, Pages deployment and published content check. Tag the passing commit as `testflight/1.0.<build-number>` and push that tag only after confirming the build number. Never move or reuse it.

## 4. Make a signed export and upload

Sign in to the enrolled team in Xcode. Set `TEAM_ID` to that team's identifier. Use a new directory outside the checkout.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
EXPORT_DIR="$(mktemp -d)/Wuzzler"
Scripts/export_testflight_build.sh "$TEAM_ID" "$BUILD_NUMBER" "$EXPORT_DIR"
```

The script checks the toolchain, version, local files and live schedule. It archives, exports for App Store Connect and audits the exported IPA against the archive. Xcode can apply the distribution signature at export. The audit checks Apple Distribution signing, profile expiry, application and team identifiers, Game Center, debugger restrictions and TestFlight eligibility. It records the commit and logs locally. It never uploads. Add `--allow-provisioning-updates` only if you want Xcode to provision the app using your developer account.

[Upload the audited IPA with Transporter](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/). Resolve validation warnings. If using Xcode Cloud instead, choose the same commit and toolchain, Apple-managed signing and the Wuzzler iOS archive scheme. Keep the build eligible for external testing. Check the processed build's version, build number, symbols and compliance status in App Store Connect.

## 5. Test and roll out

Start with the internal **Release QA** group. Test the processed build on a physical iPhone and iPad, including the minimum supported OS where available. Use a fresh install and an upgrade with saved progress. The first puzzles unlock on January 1, 2027 at 00:00 UTC. Before then, a production build shows the launch date and locks all three games.

- Finish all three games from cold launch. The first time you tap Share Results after each solve, check that the preview names the game. Cancel and verify that you can return to Play. Also check the full share text for the time, site link and absence of answers.
- Check first haptic, light and dark appearance, large text, Reduce Motion and Reduce Transparency. Solve Diagone using VoiceOver and Chip positions. Interrupt a drag and resume.
- Keep the iPhone in portrait. On iPad, rotate both ways while typing, then resize the window and verify that letters, chip positions, the clock and controls remain accessible. A single game window owns the local save. See [Apple’s guidance on resizable scenes](https://developer.apple.com/documentation/technotes/tn3192-Migrating-your-app-from-the-deprecated-UIRequiresFullScreen-key).
- Background and relaunch mid-game. Clear a daily board and confirm the clock retains active time. Cross midnight UTC and continue yesterday's board as practice. Confirm practice leaves daily scores and streaks unchanged.
- Launch offline, reconnect, and check content and score retries. Test reminders with permission allowed and denied. Confirm the chosen local reminder time and cancellation.
- Test guest play, both guest-sharing choices and two Game Center sandbox accounts. Verify friend permission, friends and global rankings, daily reset, centiseconds, Daily Sweep and achievements. Confirm sign-out during a retry cannot credit a different player.

Use [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) to add the same build to **Public Beta** after internal acceptance. Start with the planned iOS 17+ public link limit of 100. Complete Beta App Review and verify the link installs. Resolve any blocker before expanding the group.

### Suggested beta copy

**Description**

Play three daily word puzzles. Fit diagonal chips in Diagone, find four rhymes in RhymeAGram and solve a pun from scrambled words in TumblePun. Practice older puzzles or compare daily times with friends in Game Center.

**What to Test**

Try each game, pause partway through and reopen the app. Try a puzzle without a connection and check your results after reconnecting. Test the Archive, reminders, larger text and sharing. If something goes wrong, send the game, puzzle date and steps through TestFlight.

**Review notes**

No account is required. Play as a guest from the Play tab. Game Center adds optional friends, leaderboards and achievements. New puzzles unlock at midnight UTC. Archive offers earlier puzzles for practice.

## Content replenishment

The first 271 entries retain their original order and answers. The engines accept reviewed alternatives. Published dates must stay stable. The bundle wins on existing dates and a validated download can add dates. Earlier beta results stay on their original dates.

| Game | Entries | Last scheduled puzzle | Replenish before (UTC) |
| --- | ---: | --- | --- |
| Diagone | 70 | March 11, 2027 | February 10, 2027 |
| TumblePun | 80 | March 21, 2027 | February 20, 2027 |
| RhymeAGram | 121 | May 1, 2027 | April 2, 2027 |

The [published content check](https://github.com/arcrystal/Wuzzler/actions/workflows/content-health.yml) is scheduled daily at 12:17 UTC. It checks each day from launch or today, whichever is later, through 30 days ahead. The dates above mark the first failures without new entries. Assign an owner to watch for failed or missed runs and verify that this workflow stays enabled.

Append reviewed puzzles under `Wuzzler/Games/<game>/Puzzles/`. Run `Scripts/validate_puzzles.py --minimum-future-days 30`. Publish through the Pages workflow on `main`. Recheck the live endpoint with `--match-source` after deployment. A new binary includes the added dates for offline first launches.

## Rollback

Restore the last valid schedule by reverting a faulty content change and verifying the redeployed endpoint. If the bundle is affected, ship a corrected build. Remove a faulty build from tester groups and expire it in TestFlight. Keep the previous good build until the replacement passes smoke testing.
