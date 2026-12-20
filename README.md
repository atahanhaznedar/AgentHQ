# AgentHQ for Mac

See your local Codex agents at work. A menu bar robot shows the active count. Open the office to follow individual tasks, inspect recent steps and see which agents share a thread.

**[Download for Apple silicon](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip)** · [Releases and checksums](https://github.com/atahanhaznedar/AgentHQ/releases/latest) · [Türkçe kurulum](KURULUM.md)

![AgentHQ’s night office with sample agents at desks, in a meeting and walking through the office](Docs/office.png)

*The screenshot uses synthetic tasks. The installed app displays activity recorded on your Mac.*

## Install

1. Use an Apple silicon Mac with macOS 13 or later. Follow the [OpenAI desktop setup guide](https://developers.openai.com/codex/app/), sign in and start a Codex task on this Mac. The host app has its own system requirements.
2. Download `AgentHQ-Mac-arm64.zip` from [Releases](https://github.com/atahanhaznedar/AgentHQ/releases/latest). Unzip it and move `AgentHQ.app` to Applications.
3. Open AgentHQ. Look for a robot at the top of the screen. Click it for active tasks or choose **Open dashboard** for the animated office. Closing the window keeps the menu bar running. **Quit** ends monitoring and leaves Codex running.
4. Optionally add AgentHQ to **System Settings → General → Login Items → Open at Login**. This setting is local to your Mac.

**Signing** · The ZIP contains an ad hoc signed build without Apple Developer ID signing or notarization. macOS may block it. Read [Apple’s security guidance](https://support.apple.com/102445) before opening downloaded software. You can also review the source and build locally.

## First connection

AgentHQ is an independent, read-only viewer. It does not install Codex, sign you in, create tasks or require a separate API key. It checks for compatible records under the current macOS user’s home directory. If no records are available, use **Setup guide** in the menu and start a local Codex task. AgentHQ retries every two seconds, even with its dashboard closed.

The connection is scoped to the local data directory. Users sharing a macOS login can see activity in that directory. Cloud-only tasks and clients using different storage formats may be absent. No Terminal or local server is required to run the packaged app.

## Get updates

AgentHQ checks GitHub Releases on launch and every 24 hours while running. **↑** beside the count means a newer version is available. Open the robot menu and choose **Update & Restart**. AgentHQ verifies the signed release, downloads the ZIP, verifies it and restarts in the menu bar. Codex keeps running. macOS may ask for permission to replace the application.

**Coming from 1.4 or earlier?** Install [the latest ZIP](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip) manually once. Quit AgentHQ, unzip the download, replace the app in its existing folder and reopen it. One-click updates are available from 1.5 onward.

The gear menu includes release notes, **Check for Updates** and a switch for daily checks. Checks alone never install an update. After a network failure choose **Retry & Restart**. If the release changed, check again. If verification keeps failing, keep using the installed copy and check the release notes.

The release check contacts the public GitHub API using an anonymous request. GitHub receives ordinary network metadata, including your IP address. No Codex data or GitHub credentials are attached. A failed check leaves monitoring available.

## Workspaces, lighting and movement

Click the workspace name at the top left of the floor or press **⌘3** to choose a scene. **Codex Office** has maple desks and a coffee corner. **Nordic Office** looks out on snow-covered peaks and the northern lights. **Kyoto Garden** brings the team outdoors among flowering trees. **Orbit Station** overlooks Earth. Your selection is saved on this Mac. Changing scenes keeps the same agents, filters, zoom level and activity.

![The four workspace previews in AgentHQ](Docs/workspaces.png)

**Automatic** follows your Mac’s local time. Day starts at 07:00 and night starts at 19:00. The office, title bar and activity panel switch together, even when the dashboard is paused. The schedule adjusts after sleep, clock changes, daylight saving and travel. No location access is needed.

Open the **sun or moon menu** above the office to select **Always Day**, **Always Night** or **Automatic**. The app remembers your choice. The walking figure toggles office animations independently of your live data. macOS Reduce Motion takes precedence on launch.

The illustrated walks follow paths between desks, the team table and coffee area. They do not create tasks or change agent state. Props represent the latest recorded action, such as a file edit, search, update or command. Select any moving robot to inspect the actual record. Pausing the dashboard freezes the view while the menu stays live.

## Reading the number

Working and Team agents count toward the total. Team means multiple turns are active in a thread. Finished, interrupted and failed turns are excluded. Open turns without an update for five minutes are marked Quiet and excluded. Sessions leave the office after 15 minutes without activity. A delayed thread index can hide newer activity outside this window.

A **0** means there are no active agents in the available records. A **–** means AgentHQ can’t read the data. It retries automatically. A **…** means the first read is pending. The app checks every two seconds while your Mac is awake. Local recording and macOS scheduling can introduce delays.

## Dashboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘K | Search agents and tasks |
| ⌘1 | Show all agents |
| ⌘2 | Show the activity feed |
| ⌘3 | Choose a workspace |
| ⌘R | Request a fresh snapshot while live |
| Esc | Close a panel or exit expanded view |
| ⌘W | Close the dashboard and continue monitoring |
| ⌘Q | Quit AgentHQ |

## Implementation and privacy

- `Source/ReleaseChecker.swift` reads [GitHub’s latest published release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release). `Source/UpdateMonitor.swift` handles scheduling and preferences. Version tags use `v1.4` or `v1.4.1`. Drafts, pre-releases and commits to main do not trigger updates.
- `Source/UpdateInstaller.swift` starts [Sparkle](https://sparkle-project.org/documentation/) on request. The signed feed must match AgentHQ’s bundle ID and the selected version, with a higher build number and the expected ZIP URL. The feed and archive use a dedicated EdDSA key. Apple code signing and notarization are separate.
- `Source/App.swift` owns the native menu item and creates the dashboard only on request. `Source/MenuBar.swift` and `Source/ActivityPanel.swift` implement the menu and its SwiftUI popover.
- `Source/OfficeLighting.swift` schedules a single timer at the next local switch. The menu and WebKit dashboard share this state. Manual modes cancel the timer.
- `Source/ActivityMonitor.swift` coordinates a single snapshot reader, refreshing after wake and clearing stale menu counts on failure. Pausing the dashboard leaves the menu live.
- `Source/CodexFeed.swift` reads `state_5.sqlite` and `thread_history_1.sqlite` in read-only mode under `~/.codex` or the process’s `CODEX_HOME` directory. This internal Codex format can change. Sessions unavailable on this Mac are outside its scope.
- `Source/OfficeView.swift` loads the bundled office in nonpersistent WebKit. It receives the shared data through a local message handler. AgentHQ opens no network port. No credentials, full prompts, private reasoning, raw commands or tool outputs are included in the projection. Thread names and progress updates can still be sensitive when screen sharing.

## Build from source

The local build is for Apple silicon, tested on macOS 15.7.7 with deployment target 13. It has an ad hoc signature and has not been notarized for external distribution. Use `./build.sh` with Apple’s command line tools to rebuild for the host architecture. It prints the temporary output path. You can also specify a local destination directory outside cloud sync. Existing apps are left untouched. `BuildTools/Icon.swift` draws the included icon.

The first build fetches a SHA-256 pinned Sparkle 2.11.0 from its official GitHub release. For offline builds, point `SPARKLE_DIR` at the matching extracted kit. The framework and its license are bundled in the app.

The workspace art and walking cycles are included. Optional Blender sources in `BuildTools` use bpy 5.3.1 and Pillow. The scenes share camera and geometry helpers in `miniature.py`. For example, `NIGHT=1 python3 BuildTools/nordic.py` renders Nordic Office at night. No rendering software is needed to build or use the app.

Run the developer tests from this directory. The onboarding test simulates an empty home, a separate profile and a return to the original profile. The release checker test intercepts requests in memory.

```sh
python3 -B Tests/test_feed.py
python3 -B Tests/test_onboarding.py
python3 -B Tests/test-installer.py
dir=$(mktemp -d)
xcrun swiftc -swift-version 5 -parse-as-library Source/ReleaseChecker.swift Tests/ReleaseCheckerSmoke.swift -o "$dir/releases"
"$dir/releases"
xcrun swiftc -swift-version 5 -parse-as-library Source/OfficeLighting.swift Tests/LightingSmoke.swift -o "$dir/lighting"
"$dir/lighting"
xcrun swiftc -swift-version 5 -parse-as-library Source/ActivityMonitor.swift Source/CodexFeed.swift Tests/MonitorSmoke.swift -lsqlite3 -o "$dir/check"
"$dir/check"
./build.sh "$dir" --smoke-test
python3 -B Tests/menu_fixture.py "$dir/fixture" busy
CODEX_HOME="$dir/fixture" EXPECT_ACTIVE=12 "$dir/AgentHQ.app/Contents/MacOS/AgentHQ"
python3 -B Tests/menu_fixture.py "$dir/fixture" small
CODEX_HOME="$dir/fixture" EXPECT_ACTIVE=2 TEST_THEME=1 TEST_MOTION=1 TEST_UPDATES=1 "$dir/AgentHQ.app/Contents/MacOS/AgentHQ"
```

The smoke test checks the menu-only launch, dashboard actions, background updates, and window reopening. Test builds keep the panel pinned so changing fixtures from a different app won't dismiss it. The release dismisses it on a click outside. Set `TEST_MANUAL=1` for interactive fixture tests, then switch the fixture between `small`, `empty`, `offline` and `busy` using the same directory. To test offline startup automatically, use the offline fixture with `TEST_OFFLINE=1` and omit `EXPECT_ACTIVE`.

The installer test requires a logged-in Apple silicon Mac. It serves synthetic releases on loopback and updates a temporary application with a disposable signing key. It checks refusal of altered feeds, altered ZIPs, mismatched versions and mismatched bundle identifiers, then simulates a failed download, retry, installation and relaunch.

## Publishing an update

1. Increase both `CFBundleShortVersionString` and the integer `CFBundleVersion` in `Info.plist`. Run the tests on macOS and commit the source.
2. On the release Mac, use `./build.sh "$dir/release"` followed by `./BuildTools/package-release.sh "$dir/release/AgentHQ.app" "$dir/dist"` with a fresh `dir=$(mktemp -d)`. The script expects the matching `local.agenthq.office` Sparkle key in Keychain. Keep this key private. Losing it requires a manual installation to establish a new key.
3. Create a GitHub release for the tested commit, using a tag such as `v1.5` that matches the version. Attach **all three** files from `dist` before making it the latest stable release. They are `AgentHQ-Mac-arm64.zip`, `appcast.xml` and `SHA256SUMS.txt`. Do not modify the XML or repackage the ZIP after signing.

## Credits

[DM Sans and icon licenses](Web/assets/LICENSES.txt) are included in the app. AgentHQ is an independent project with no affiliation with OpenAI.
