# Courtside

An iPhone and iPad app for tracking basketball stats during a live game. It works with no internet connection.

- **Track live.** Tap a player and a stat, in either order. Undo takes back your last tap, and any play can be edited later.
- **Stats.** 2PT, 3PT and free throws (made and attempted), offensive and defensive rebounds, assists, steals, blocks, turnovers and fouls.
- **Second tracker (optional).** Someone else tracks the opponent on their own phone, and both phones show both teams.
- **Recaps.** By quarter, half or game, with a halftime recap when the second quarter ends.
- **History and season totals.** Per team and per player, as totals or per game.
- **Import.** Bring in the season so far from a CSV of totals.
- **Export.** Box score, play by play and season as CSV.

Screenshots from the latest build are on the [`screenshots`](../../tree/screenshots) branch.

## Using a second phone

1. On the first phone, start the game, then open **••• > Second tracker > Share this game**. It shows a six digit code.
2. On the second phone, tap **Join** on the Games tab, pick the game and enter the code.

The phones connect directly to each other, encrypted with a key made from the code. Both need Wi-Fi turned on, but not a Wi-Fi network. If they lose touch, both keep recording and catch up when they reconnect. Keep the app open on both phones after the game until the scores match.

If nobody is tracking the opponent, tap **+** by their score to add points.

## Importing the season so far

On the Season tab, pick the team and open **••• > Import totals (CSV)**. Check the players and the number of games, then tap **Import**. Nothing is saved before that.

The file needs a row of column names, then one row per player. Columns can be in any order, and any that are missing count as 0:

| Stat | Column names, for example |
| --- | --- |
| Player | `Player` or `Name`, and `No` for the jersey number |
| Games played | `GP` |
| 2-pointers | `2PM` and `2PA`, or `FGM` and `FGA` (threes are taken out) |
| 3-pointers | `3PM` and `3PA` |
| Free throws | `FTM` and `FTA` |
| Rebounds | `OREB` and `DREB`, or `REB` alone |
| The rest | `AST`, `STL`, `BLK`, `TOV`, `PF` |

Spelled-out names such as "Free Throws Made" and `two_point_attempts` work too, and so does a single column with "5-10". The numbers have to be totals, not averages.

- Imported totals are added to the games finished in the app, so leave those games out of the file.
- One file can cover any number of games, and several files add up.
- An import can be removed again at the bottom of the Season tab.
- Imports stay on the phone they were made on. They are not sent to the second tracker.

## How stats are counted

- Every tap is stored as its own event, and every number is counted from those events.
- Field goals are twos and threes together.
- Overtime counts toward the game but toward neither half.
- A game counts toward the season once it is finished. A win or loss needs stats for both teams.
- Games played counts games where the player has at least one stat.
- A season runs from July to June.

## Building without a Mac

Nothing is built locally. Pushing to `main` runs [`ci.yml`](.github/workflows/ci.yml), which tests the app on iPhone and iPad simulators and publishes the screenshots. If it fails, the errors are on the run's summary page.

### TestFlight setup, once

This needs a paid Apple Developer membership.

1. At [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list), register an App ID with the bundle ID `com.devjared1.courtside`. To use a different one, change it in `project.yml` too.
2. In [App Store Connect](https://appstoreconnect.apple.com/apps), create a new iOS app with that bundle ID. The name has to be unique across the App Store, but it does not have to be "Courtside".
3. In App Store Connect, under **Users and Access > Integrations > App Store Connect API**, create a team key with the **Admin** role. Signing in the cloud needs Admin. The `.p8` file can only be downloaded once.
4. In this repo, under **Settings > Secrets and variables > Actions**, add:

| Secret | Value |
| --- | --- |
| `ASC_KEY_ID` | The key's ID |
| `ASC_ISSUER_ID` | The issuer ID shown above the list of keys |
| `ASC_KEY_P8` | The full text of the `.p8` file |
| `APPLE_TEAM_ID` | The ten character Team ID, from Membership details at developer.apple.com |

Then run **Actions > TestFlight > Run workflow**. Once Apple has processed the build, add yourself and your second tracker as testers in App Store Connect. TestFlight builds expire after 90 days.

## Code

| Folder | What it holds |
| --- | --- |
| `CourtsideKit/Sources/StatKit` | Games, box scores, season totals, CSV, storage and merging. No UI. |
| `CourtsideKit/Sources/PeerSync` | The encrypted connection between two phones. |
| `App` | The SwiftUI app. `Model/AppModel.swift` is the only place that changes data. |
| `UITests` | Plays a whole game with made-up data and takes the screenshots. |
| `project.yml` | The Xcode project, generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen). |

This repo is public. Keep real rosters, stats, exports and signing files out of it.
