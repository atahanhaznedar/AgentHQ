# AgentHQ for Mac

See your local Codex agents at work. A menu bar robot shows the active count. Open the office to follow individual tasks, inspect recent steps and see which agents share a thread.

**[Download for Apple silicon](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip)** · [Releases and checksums](https://github.com/atahanhaznedar/AgentHQ/releases/latest) · [Türkçe kurulum](KURULUM.md)

![AgentHQ’s night office with Studio North selected, four active agents and the project floors sidebar](Docs/project-floors.png)

*The screenshot uses synthetic tasks. The installed app displays activity recorded on your Mac.*

## Install

1. Use an Apple silicon Mac with macOS 13 or later. Follow the [OpenAI desktop setup guide](https://developers.openai.com/codex/app/), sign in and start a Codex task on this Mac. The host app has its own system requirements.
2. Download `AgentHQ-Mac-arm64.zip` from [Releases](https://github.com/atahanhaznedar/AgentHQ/releases/latest). Unzip it and move `AgentHQ.app` to Applications.
3. Open AgentHQ. Look for a robot at the top of the screen. Click it for active tasks or choose **Open dashboard** for the animated office. Closing the window keeps the menu bar running. **Quit** ends monitoring and leaves Codex running.
4. Optionally add AgentHQ to **System Settings → General → Login Items → Open at Login**. This setting is local to your Mac.

**Signing** · The ZIP contains an ad hoc signed build without Apple Developer ID signing or notarization. macOS may block it. Read [Apple’s security guidance](https://support.apple.com/102445) before opening downloaded software. You can also review the source and build locally.

## First connection

AgentHQ independently monitors local Codex activity in read-only mode. Opening Chat adds an optional connection to your signed-in Codex CLI. AgentHQ does not install Codex or sign you in. It checks for compatible records under the current macOS user’s home directory. If no records are available, use **Setup guide** in the menu and start a local Codex task. AgentHQ retries every two seconds, even with its dashboard closed.

The connection is scoped to the local data directory. Users sharing a macOS login can see activity in that directory. Cloud-only tasks and clients using different storage formats may be absent. No Terminal or local server is required to run the packaged app.

## Project floors in 1.8

Each local Codex project has a floor, even before anyone starts work. Choose a project in **Project floors** or click the floor name above the office. **Others** stays at the top for unassigned work and for conversations that could belong to more than one project.

- **Manage** chooses which projects appear in the dashboard, search and totals. Save the changes to remember them on this Mac. Hidden projects keep running in Codex and still count in the menu bar.
- **Start work** opens an empty Codex chat in the selected project folder. Choose a folder if the project has several. Review your prompt and send it when ready. The agent appears once Codex records activity. **No folder** means there is no accessible local folder for that project. On **Others**, **New chat** opens a blank composer.
- **Agents** searches saved, unarchived chats on the current floor, including older sessions. The map shows recent activity and splits large teams into rooms. A green dot with 4/8 means four of eight recent agents are active. **Threads** and **Activity** follow the floor.

AgentHQ uses the working directory to start a Codex session and remembers its floor on this Mac. It leaves Codex’s project settings untouched, so the chat may be grouped differently in the Codex desktop sidebar.

## Walk around the office

The manager with the gold star is you. Click **You** under the floor to choose your character. AgentHQ saves your selection on this Mac and excludes you from the agent count.

1. In **1.7.1**, hold **← ↑ ↓ →** to walk and release to stop. Follow the dotted paths and turn at intersections. With motion off, tap to take individual steps. A direction key also interrupts an automatic visit. Press **Esc** to leave search before walking.
2. Walk up to a colleague. When they light up, press **Enter** or click **Chat with** their name to open their Codex conversation. Walking past someone never starts a chat. You decide when to send a message.

You can also use the mouse.

1. Turn on **Paths** and click a marked walkway. The same routes keep colleagues clear of desks and tables in all four workspaces.
2. Click **Visit & chat**, then a colleague. You can also choose **Walk over & chat** in their details. Your character walks to their seat and opens the corresponding chat. **Esc** cancels the visit. Arrival never sends a message.
3. Click the espresso machine or **Café**. Choose yourself or a colleague and select **Espresso** or **Granola**. The grinder, espresso pour, milk steam and breakfast are visual effects. Codex tasks continue during breaks.

![The office manager using the espresso machine in AgentHQ](Docs/barista.png)

## When someone needs you

On the visible floor, agents take turns walking over to your character. They stay beside you and follow you while a question is pending. Press **Enter** or use **Chat with…** to open the conversation. Opening chat or typing a draft keeps the agent waiting. Choose **Answer question** in the inspector or press **Enter** beside a visitor. In AgentHQ Chat, select an option or type your own answer for each question. Review permission prompts separately. Once the request clears, the agent walks back to their desk and shows the actual Codex work state. Use **×** to dismiss a failed task or optional follow-up. A visit never sends a message, grants permission or retries a failed task.

- **Send answer** replies to the exact pending request or live turn started by AgentHQ. For immediate answers, use **Start work** on your project floor.
- **Queue answer** sends a follow-up to the same Codex thread when another client owns the live turn. Codex processes it after that turn finishes. A queued answer cannot unblock a paused request or authorize an action in another app. Requests that require the owning client still need to be handled there.
- Choosing an option never sends it. Existing chat drafts remain separate. The agent heads back after Codex accepts the answer or confirms it was queued. The displayed work state comes from Codex.

Look for **?** on other floors or select a marked agent to review details. The markers also work with motion disabled. Failed turns trigger visits. A failed tool call alone does not. A final message ending in a question mark may prompt a follow-up visit even when the turn is complete.

## Talk to an agent

Chat is built into **AgentHQ 1.6**. If you have 1.5, open the robot menu, choose **Check for Updates** and click **Update & Restart**. The update keeps your office preferences. If you tried the separate Talk preview, quit it and use Chat from the main robot menu. Your Codex conversations stay in Codex. Set your preferred language and shortcut in AgentHQ.

1. Choose **Chat** in the menu bar, press **⌘J** in the dashboard or select a colleague and choose **Open chat**.
2. Press **⌘N** or click the chat icon beside **All agents** to start typing immediately. Codex creates the conversation when you send. By default, the chat starts read-only in a dedicated AgentHQ directory. To work on files, choose **Add folder** before sending or use **Start work** on a project floor. Read the thread title before sending. Use **Earlier messages** for older history.
3. Type or hold the microphone to dictate. Release it and edit the draft. **Send** or **⌘Return** sends the message. **Steer** adds instructions to the current turn owned by AgentHQ. **Stop task** requests interruption.
4. Choose the sliders for English or Turkish, optional spoken replies and a global hold-to-talk shortcut. Choose a chat before using the shortcut. Grant macOS Microphone and Speech Recognition permissions when prompted, then hold again. Dictation stops on release, when the chat loses focus or after 45 seconds. Audio is never stored by AgentHQ. On-device recognition is preferred. If unavailable, online transcription via Apple needs an explicit opt-in. The keyboard works without speech permissions.
5. The menu bar shows an extra dot and count for chats needing attention. Review any permission request in the focused chat. Unsupported or background permission requests are declined. Never grant a request you do not understand.

AgentHQ uses the [Codex App Server](https://developers.openai.com/codex/app-server/) protocol over local standard input and output. Chat requires a compatible, signed-in Codex CLI. Messages use your normal Codex account and usage limits. The selected folder and Codex permissions matter because sending a message can start real work. The monitor continues independently if chat is unavailable.

AgentHQ can resume saved, idle local threads. For live turns running in another client, **Queue message** adds your message to that thread for its next turn. Keep Chat in focus to see updates. If Codex still holds an idle conversation open, retry after it releases the chat or use **Continue in new chat**. The latter copies the history to a separate read-only thread and moves your draft there for review. Press **Send** to start the new turn. For delegates, **Message lead** prepares an editable draft in their lead thread. Review it before sending. AgentHQ never automatically retries an unconfirmed send. Refresh the conversation before resending. Only the current AgentHQ process receives live reply notifications for conversations it controls.

History is provided by Codex. AgentHQ remembers recent lead IDs, language and shortcut in macOS preferences. Drafts are held in memory. The native chat can display full messages. The WebKit dashboard receives status cues and a short filtered reply preview. Be mindful when screen sharing. Finish active chats and save drafts before quitting or updating AgentHQ.

## Get updates

AgentHQ checks GitHub Releases on launch and every 24 hours while running. **↑** beside the count means a newer version is available. Open the robot menu and choose **Update & Restart**. AgentHQ verifies the signed release, downloads the ZIP, verifies it and restarts in the menu bar. Codex keeps running. macOS may ask for permission to replace the application.

**Coming from 1.4 or earlier?** Install [the latest ZIP](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip) manually once. Quit AgentHQ, unzip the download, replace the app in its existing folder and reopen it. One-click updates are available from 1.5 onward.

The gear menu includes release notes, **Check for Updates** and a switch for daily checks. Checks alone never install an update. After a network failure choose **Retry & Restart**. If the release changed, check again. If verification keeps failing, keep using the installed copy and check the release notes.

The release check contacts the public GitHub API using an anonymous request. GitHub receives ordinary network metadata, including your IP address. No Codex data or GitHub credentials are attached. A failed check leaves monitoring available.

## Workspaces, lighting and movement

Open **Settings → Office design** using the gear or **⌘,**. The menu bar gear also has **Office Settings**. **Codex Office** has maple desks and a coffee corner. **Nordic Office** looks out on snow-covered peaks and the northern lights. **Kyoto Garden** brings the team outdoors among flowering trees. **Orbit Station** overlooks Earth. Your selection is saved on this Mac. Changing scenes keeps the same agents, filters, zoom level and activity.

![The four workspace previews in AgentHQ](Docs/workspaces.png)

**Automatic** follows your Mac’s local time. Day starts at 07:00 and night starts at 19:00. The office, title bar and activity panel switch together, even when the dashboard is paused. The schedule adjusts after sleep, clock changes, daylight saving and travel. No location access is needed.

Open the **sun or moon menu** above the office to select **Always Day**, **Always Night** or **Automatic**. The app remembers your choice. The walking figure toggles office animations independently of your live data. macOS Reduce Motion takes precedence on launch.

The small badges show the latest recorded action, such as a file edit, search, update or command. Click any colleague to inspect the actual record. Pausing the dashboard freezes the view while the menu stays live. With office motion off, visits skip the walk.

## Reading the number

Working and Team agents count toward the total. Team means multiple turns are active in a thread. Finished, interrupted and failed turns are excluded. Open turns without an update for five minutes are marked Quiet and excluded. Sessions usually leave the office after 15 minutes without activity. While open, the dashboard keeps observed questions and permission requests visible through longer waits. A delayed thread index can hide newer activity outside this window.

A **0** means there are no active agents in the available records. A **–** means AgentHQ can’t read the data. It retries automatically. A **…** means the first read is pending. The app checks every two seconds while your Mac is awake. Local recording and macOS scheduling can introduce delays.

## Dashboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘J | Open Agent Chat |
| ⌘N | Start a new Codex chat |
| ⌘K | Search agents and tasks |
| ⌘1 | Show all agents |
| ⌘2 | Show the activity feed |
| ⌘, | Open Settings for office design and lighting |
| ⌘R | Request a fresh snapshot while live |
| Esc | Close a panel, cancel an activity or exit expanded view |
| ⌘W | Close the dashboard and continue monitoring |
| ⌘Q | Quit AgentHQ |

## Implementation and privacy

- `Source/ReleaseChecker.swift` reads [GitHub’s latest published release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release). `Source/UpdateMonitor.swift` handles scheduling and preferences. Version tags use `v1.4` or `v1.4.1`. Drafts, pre-releases and commits to main do not trigger updates.
- `Source/UpdateInstaller.swift` starts [Sparkle](https://sparkle-project.org/documentation/) on request. The signed feed must match AgentHQ’s bundle ID and the selected version, with a higher build number and the expected ZIP URL. The feed and archive use a dedicated EdDSA key. Apple code signing and notarization are separate.
- `Source/App.swift` owns the native menu item and creates the dashboard only on request. `Source/MenuBar.swift` and `Source/ActivityPanel.swift` implement the menu and its SwiftUI popover.
- `Source/OfficeLighting.swift` schedules a single timer at the next local switch. The menu and WebKit dashboard share this state. Manual modes cancel the timer.
- `Source/ActivityMonitor.swift` coordinates a single snapshot reader, refreshing after wake and clearing stale menu counts on failure. Pausing the dashboard leaves the menu live.
- `Source/CodexFeed.swift` reads `state_5.sqlite`, `thread_history_1.sqlite` and three project membership settings from `.codex-global-state.sqlite` in read-only mode under `~/.codex` or the process’s `CODEX_HOME` directory. This internal Codex format can change. Sessions unavailable on this Mac are outside its scope.
- While the dashboard is open, `Source/CodexFeed.swift` checks up to the last 1 MiB of each active lead’s local session file for structured questions and matching replies in the current turn. Older or unrecorded prompts can be missed. Only the first filtered question title (up to 115 characters) is previewed. It can contain sensitive project details. Final replies are checked for a question mark in SQLite without extracting the message body. The menu-only monitor skips this check.
- `Web/floors.js` groups leads and delegates by project and requests older chats on demand. The feed checks the thread’s project ID, local chat binding and desktop assignments before falling back to the deepest unambiguous folder match. The Mac stores selected and hidden project IDs and the thread IDs mapped to projects in local preferences. A launch request carries a project ID, folder position and revision. Native code rechecks the folder against Codex before opening chat.
- `Source/OfficeView.swift` loads the bundled office in nonpersistent WebKit. It receives the shared data through a local message handler. AgentHQ opens no network port. No credentials, full prompts, private reasoning, raw commands or tool outputs are included in the projection. Thread names and progress updates can still be sensitive when screen sharing.
- `Web/paths.js` defines the floor graph and routes from intermediate positions. `Web/motion.js` coordinates visits, seats and the café. The native bridge validates a visited session against the latest snapshot before opening chat. The manager appears only on the local dashboard.
- `Source/CodexClient.swift` owns the local JSON-RPC transport. `Source/TalkStore.swift` owns session history, turn IDs, delivery and approval handling. `Source/TalkHost.swift`, `Source/TalkView.swift` and `Source/TalkVoice.swift` implement the chat panel, voice controls and global shortcut. The web view can request a new chat or open a verified local session. It cannot supply an arbitrary working path, send a prompt or approve actions.

## Build from source

The local build is for Apple silicon, tested on macOS 15.7.7 with deployment target 13. It has an ad hoc signature and has not been notarized for external distribution. Use `./build.sh` with Apple’s command line tools to rebuild for the host architecture. It prints the temporary output path. You can also specify a local destination directory outside cloud sync. Existing apps are left untouched. `BuildTools/Icon.swift` draws the included icon.

The first build fetches a SHA-256 pinned Sparkle 2.11.0 from its official GitHub release. For offline builds, point `SPARKLE_DIR` at the matching extracted kit. The framework and its license are bundled in the app.

The app bundles the art. Blender sources in `BuildTools` use bpy 5.3.1 and share camera and geometry helpers in `miniature.py`. For example, `NIGHT=1 python3 BuildTools/nordic.py` renders Nordic Office at night. Use `MASK=1 NIGHT=1 SIZE=1536 DEST=nordic-mask.webp python3 BuildTools/nordic.py` to rebuild the foreground layer. The café is rendered separately with `BuildTools/cafe.py`.

The characters are original articulated 3D models. The app plays pre-rendered animations in a fixed camera view. The five monitors face their chairs and the characters look left or right toward the display at their desk. To regenerate all 17 portraits and animation sheets, install `three@0.160.1` and `playwright-core@1.60.0` for Node.js, then run `CHROMIUM=/path/to/chrome-headless-shell node BuildTools/people.cjs`. These tools are optional for artwork changes. The macOS build and app run without them.

Run the developer tests from this directory. The onboarding test simulates an empty home, a separate profile and a return to the original profile. The release checker test intercepts requests in memory.

```sh
node Tests/paths.cjs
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
python3 -B Tests/menu_fixture.py "$dir/fixture" floors
CODEX_HOME="$dir/fixture" EXPECT_ACTIVE=2 TEST_FLOORS=1 "$dir/AgentHQ.app/Contents/MacOS/AgentHQ"
python3 -B Tests/menu_fixture.py "$dir/fixture" busy
CODEX_HOME="$dir/fixture" EXPECT_ACTIVE=12 "$dir/AgentHQ.app/Contents/MacOS/AgentHQ"
python3 -B Tests/menu_fixture.py "$dir/fixture" small
CODEX_HOME="$dir/fixture" EXPECT_ACTIVE=2 TEST_THEME=1 TEST_MOTION=1 TEST_VISITS=1 TEST_UPDATES=1 "$dir/AgentHQ.app/Contents/MacOS/AgentHQ"
```

The smoke test checks the menu-only launch, dashboard actions, background updates, and window reopening. Test builds keep the panel pinned so changing fixtures from a different app won't dismiss it. The release dismisses it on a click outside. Set `TEST_MANUAL=1` for interactive fixture tests, then switch the fixture between `small`, `empty`, `offline` and `busy` using the same directory. To test offline startup automatically, use the offline fixture with `TEST_OFFLINE=1` and omit `EXPECT_ACTIVE`.

WebKit suspends animation in a fully covered window. Keep the synthetic test window visible during motion, lighting and visit checks. Set `TEST_KEEP_VISIBLE=1` to float that window above others during the run. With Playwright Core and Chromium installed as above, `CHROMIUM=/path/to/chrome-headless-shell node Tests/floor.cjs` runs an additional headless walkthrough using a simulated clock. It checks arrow keys, focus changes, nearby chat, all eight seats on a populated floor, monitor orientation, cancellation, café service and a session leaving mid-visit. Both tests intercept chat requests before they reach Codex.

Run `CHROMIUM=/path/to/chrome-headless-shell node Tests/visitors.cjs` for the incoming visit queue, moving manager, approvals, cancellation and reduced motion. Run `CHROMIUM=/path/to/chrome-headless-shell node Tests/project-floors.cjs` to check project switching, hidden floors, older chats, multi-folder launches and live activity in a newly opened project. The native `TEST_FLOORS` checks exercise SQLite, WebKit and saved preferences, intercepting new and resumed chats before a real Codex connection.

The installer test requires a logged-in Apple silicon Mac. It serves synthetic releases on loopback and updates a temporary application with a disposable signing key. It checks refusal of altered feeds, altered ZIPs, mismatched versions and mismatched bundle identifiers, then simulates a failed download, retry, installation and relaunch.

## Publishing an update

1. Increase both `CFBundleShortVersionString` and the integer `CFBundleVersion` in `Info.plist`. Run the tests on macOS and commit the source.
2. On the release Mac, use `./build.sh "$dir/release"` followed by `./BuildTools/package-release.sh "$dir/release/AgentHQ.app" "$dir/dist"` with a fresh `dir=$(mktemp -d)`. The script expects the matching `local.agenthq.office` Sparkle key in Keychain. Keep this key private. Losing it requires a manual installation to establish a new key.
3. Create a GitHub release for the tested commit, using a tag such as `v1.5` that matches the version. Attach **all three** files from `dist` before making it the latest stable release. They are `AgentHQ-Mac-arm64.zip`, `appcast.xml` and `SHA256SUMS.txt`. Do not modify the XML or repackage the ZIP after signing.

## Chat test commands

Run `python3 -B Tests/test_questions.py` with the installed Codex CLI. It uses isolated temporary profiles and a loopback test provider to verify same-turn replies, duplicate protection and queue delivery to a separate client.

Run the following offline checks from the source directory. The optional preview build uses its own bundle ID and disables release updates so it can run alongside AgentHQ.

```sh
dir=$(mktemp -d)
xcrun swiftc -swift-version 5 -parse-as-library Source/CodexClient.swift Source/TalkStore.swift Tests/TalkOffline.swift -o "$dir/offline"
"$dir/offline"
./build.sh "$dir/preview" --talk-preview
```

These **optional live checks** use your Codex account and consume usage. Each creates its own read-only test thread in an empty temporary folder and requests archival of that thread only. The GUI check needs a logged-in Mac and never activates the microphone.

```sh
xcrun swiftc -swift-version 5 -parse-as-library Source/CodexClient.swift Source/TalkStore.swift Tests/TalkLive.swift -o "$dir/live"
"$dir/live" --live
./build.sh "$dir/ui" --talk-ui-test
"$dir/ui/AgentHQ.app/Contents/MacOS/AgentHQ" --live
```

## Credits

[DM Sans and icon licenses](Web/assets/LICENSES.txt) are included in the app. AgentHQ is an independent project with no affiliation with OpenAI.
