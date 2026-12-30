# Wuzzler Game Center Setup

Configure these records in App Store Connect before TestFlight scoring can work.

## Recurring Leaderboards

- `wuzzler.diagone.daily`
- `wuzzler.rhymeagrams.daily`
- `wuzzler.tumblepuns.daily`
- `wuzzler.sweep.daily`

Settings:

- Start the first occurrence at 00:00 UTC, aligned to the daily puzzle boundary. The first puzzle date is January 1, 2027. Ensure the boards are active before testing.
- Duration: `24h`
- Restart: `24h`
- Sort: low score wins
- Submission: best score
- Display elapsed time in minutes, seconds and hundredths.
- Submitted value: centiseconds as `Int64`
- Leaderboard artwork: none

## Achievements

- `wuzzler.achievement.first_solve`
- `wuzzler.achievement.first_daily_sweep`
- `wuzzler.achievement.streak_7`
- `wuzzler.achievement.streak_14`
- `wuzzler.achievement.streak_30`
- `wuzzler.achievement.diagone_first_solve`
- `wuzzler.achievement.rhymeagrams_first_solve`
- `wuzzler.achievement.tumblepuns_first_solve`

Settings:

- Visible and achievable once
- `first_solve`: 10 points
- `first_daily_sweep`: 25 points
- `streak_7`: 50 points
- `streak_14`: 75 points
- `streak_30`: 100 points
- Each game-specific first solve: 10 points
- Use distinct Wuzzler badge artwork for achievements only; do not add artwork to leaderboards.

## Test scoring and account changes

Validate the [local assets](../ReleaseAssets/GameCenter/) with `python3 ReleaseAssets/GameCenter/validate.py`. Compare identifiers, recurrence settings, time format and points against the live App Store Connect records. The script checks local files only.

- Sign in with one sandbox player and finish a daily. Check the friends and global views against the completion time. The app reads `.allTime` within the active recurring occurrence. A board with a non-UTC start or a duration other than 24 hours is unavailable.
- Retry an offline result on the same day. Sign out during another retry, then sign in as a second player. Verify that neither player inherits the other’s scores, achievements, streak or sweep. Device-wide puzzle history stays local and visible across players.
- Play as a guest. After signing in, try both **Keep Local** and **Share Results** on separate saves. Sharing imports earned guest achievements and eligible current-day times once. Old unowned upload queues are never assigned to a player.
- Complete all three daily games on one account. Check that Daily Sweep uses the sum of active times rounded to hundredths. Cross UTC midnight while offline. Elapsed scores for yesterday stay off today’s boards, while earned achievements can still sync. Practice never submits.

## Content Export

Before each TestFlight build:

```sh
Scripts/validate_puzzles.py --minimum-future-days 30
Scripts/export_content_manifest.py --minimum-future-days 30 --output build/content/v1/puzzles.json
```

After Pages publishes the [live schedule](https://arcrystal.github.io/Wuzzler/content/v1/puzzles.json), run `Scripts/check_content_endpoint.py --minimum-future-days 30 --match-source` from the published commit.
