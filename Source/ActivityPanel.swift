import SwiftUI
import AppKit

struct ActivityPanel: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var releases: UpdateMonitor
    @Environment(\.colorScheme) private var appearance

    private var accent: Color {
        appearance == .dark ? Color(red: 0.35, green: 0.90, blue: 0.72) :
            Color(red: 0.03, green: 0.44, blue: 0.34)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let agent = model.detail {
                detailHeader(agent)
                Divider()
                details(agent)
            } else {
                summary
                Divider()
                if model.feed.active.isEmpty {
                    empty
                } else {
                    list
                }
            }
            Divider()
            footer
            #if !TALK_PREVIEW
            Divider()
            if let issue = releases.issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 8)
            }
            releaseBar
            #else
            Text("AgentHQ Talk · Local preview").font(.caption).foregroundStyle(.secondary).frame(height: 35)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearance == .dark ? Color(red: 0.06, green: 0.07, blue: 0.085)
                                        : Color(nsColor: .windowBackgroundColor))
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text("AgentHQ").font(.system(size: 16, weight: .bold))
                let count = model.feed.active.count
                let threads = model.feed.threadCount
                if model.feed.date != nil {
                    Text("\(count) active · \(threads) \(threads == 1 ? "thread" : "threads")")
                        .foregroundStyle(.secondary)
                } else {
                    Text(model.feed.offline ? "Local data unavailable" : "Checking local records…")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(model.feed.date != nil ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(model.feed.date != nil ? "Live" : model.feed.offline ? "Offline" : "Connecting")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(model.feed.date != nil ? accent : .secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background((model.feed.date != nil ? accent : Color.orange).opacity(0.10), in: Capsule())
        }
        .padding(.leading, 12).padding(.trailing, 18)
        .frame(height: 68)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(model.feed.active) { agent in
                    Button { model.select(agent.id) } label: {
                        HStack(spacing: 11) {
                            CoworkerFace(agent: agent)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(agent.name).font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1).layoutPriority(1)
                                    Text(agent.role).font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary).lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(agent.duration)
                                        .monospacedDigit().foregroundStyle(.secondary)
                                        .font(.system(size: 11.5)).fixedSize()
                                }
                                Text(agent.thread).font(.system(size: 12.5))
                                    .foregroundStyle(.primary.opacity(0.83)).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 69, maxHeight: 69)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowHighlight())
                    .accessibilityLabel("\(agent.name), \(agent.role), \(agent.status), \(agent.thread), \(agent.duration)")
                    .accessibilityHint("Show details in the menu bar")
                    Divider().padding(.leading, 60).opacity(agent.id == model.feed.active.last?.id ? 0 : 1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            if model.feed.offline {
                Image(systemName: "exclamationmark.triangle").font(.title2).foregroundStyle(.orange)
                Text("Waiting for local Codex records").font(.headline)
                Text("Sign in and start a Codex task on this Mac.\nAgentHQ reconnects automatically.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                HStack {
                    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") {
                        Button("Open \(app.deletingPathExtension().lastPathComponent)") {
                            NSWorkspace.shared.open(app)
                        }
                    }
                    Link("Setup guide ↗", destination: URL(string: "https://developers.openai.com/codex/app/")!)
                    Button("Retry") { model.refresh?() }
                }
            } else if model.feed.date != nil {
                Image(systemName: "cup.and.saucer").font(.title).foregroundStyle(accent)
                Text("No active agents").font(.headline)
                let failed = model.feed.agents.filter { $0.state == "blocked" }.count
                let quiet = model.feed.agents.filter { $0.state == "stale" }.count
                if failed + quiet > 0 {
                    Text("\(failed) failed · \(quiet) quiet in the last 15 minutes").foregroundStyle(.secondary)
                } else {
                    Text("New Codex activity will appear here.").foregroundStyle(.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
                Text("Connecting to Codex…").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func detailHeader(_ agent: MenuAgent) -> some View {
        HStack(spacing: 10) {
            Button { model.select(nil) } label: {
                Label("Active agents", systemImage: "chevron.left").labelStyle(.iconOnly)
                    .frame(width: 22, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Back to active agents").keyboardShortcut("[")
            CoworkerFace(agent: agent)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(agent.role).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(agent.status).fontWeight(.semibold).foregroundStyle(agent.active ? accent : .secondary)
                Text(agent.duration).monospacedDigit().font(.caption).foregroundStyle(.secondary)
            }.fixedSize()
        }
        .padding(.leading, 10).padding(.trailing, 18).frame(height: 68)
    }

    private func details(_ agent: MenuAgent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    caption("Codex thread")
                    Text(agent.thread).font(.system(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !agent.note.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        caption(agent.lead ? "Latest update" : "Thread lead’s update")
                        Text(agent.note).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !agent.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        caption("Recorded activity")
                        ForEach(agent.steps.indices, id: \.self) { i in
                            let step = agent.steps[i]
                            HStack {
                                Circle().fill(i == 0 ? accent : Color.secondary.opacity(0.35)).frame(width: 6, height: 6)
                                Text(step.message)
                                Spacer()
                                Text(step.date, style: .time).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .textSelection(.enabled)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(0.65)
            .foregroundStyle(.secondary)
    }

    private var releaseBar: some View {
        HStack(spacing: 8) {
            Text("v\(ReleaseChecker.installedVersion)").foregroundStyle(.secondary)
            Spacer()
            Button {
                if releases.available != nil { releases.install() }
                else { releases.check() }
            } label: {
                Label(releases.checking ? "Checking…" : releases.notice,
                      systemImage: releases.available == nil ? "arrow.clockwise" : "arrow.down.circle.fill")
                    .fontWeight(.medium)
            }
            .buttonStyle(.plain)
            .disabled(releases.checking || releases.installing)
            .foregroundStyle(accent)
            .help(releases.available == nil ? "Check GitHub for updates" : "Install the signed update and restart AgentHQ")
            Menu {
                Button("Office Settings…") { model.showSettings?() }
                Divider()
                Button("Check for Updates…") { releases.check() }.disabled(releases.checking || releases.installing)
                Toggle("Check daily on GitHub", isOn: Binding(get: { releases.automatic },
                                                              set: { releases.setAutomatic($0) }))
                Divider()
                if let url = releases.available {
                    Link("Release notes ↗", destination: url)
                }
                Link("All releases on GitHub ↗", destination: ReleaseChecker.releasesURL)
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Settings")
            .help("Office and update settings")
        }
        .font(.system(size: 12))
        .frame(height: 35)
        .padding(.horizontal, 20)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button { model.showDashboard?(model.detail?.id) } label: {
                Label(model.detail == nil ? "Open dashboard" : "Show in dashboard", systemImage: "rectangle.split.2x1")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                    .padding(.vertical, 8).padding(.horizontal, 10)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).keyboardShortcut("o")
            Button { model.showTalk?(model.detail?.id) } label: {
                Label(model.chatCount > 0 ? "Chat (\(model.chatCount))" : "Chat", systemImage: "bubble.left.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain).keyboardShortcut("j").help("Chat or dictate a message")
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Label("Quit", systemImage: "power").font(.system(size: 12, weight: .medium))
                    .padding(7).contentShape(Rectangle())
            }
            .buttonStyle(.plain).keyboardShortcut("q").help("Quit AgentHQ")
            .accessibilityLabel("Quit AgentHQ")
        }
        .frame(height: 56).padding(.horizontal, 14)
    }
}

private struct RowHighlight: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.13 : hovered ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: 9))
            .onHover { hovered = $0 }
    }
}

@MainActor
private struct CoworkerFace: View {
    let agent: MenuAgent
    private static let icons = (0..<ActivityMonitor.coworkerCount).map { index -> NSImage? in
        guard let url = Bundle.main.url(forResource: "\(index)-face", withExtension: "webp",
                                        subdirectory: "Web/assets/people") else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.secondary.opacity(0.12))
            if Self.icons.indices.contains(agent.avatar), let icon = Self.icons[agent.avatar] {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "person.fill")
            }
        }
        .frame(width: 38, height: 38).clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Circle().fill(agent.active ? agent.lead ? Color.green : Color.purple : .gray)
                .frame(width: 10, height: 10)
                .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.6))
        }
        .accessibilityHidden(true)
    }
}
