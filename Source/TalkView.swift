import AppKit
import SwiftUI

struct TalkView: View {
    @ObservedObject var host: TalkHost
    @ObservedObject var model: MenuModel
    @ObservedObject var store: TalkStore
    @ObservedObject var voice: TalkVoice
    @Environment(\.colorScheme) var appearance
    @State private var preferences = false
    private var accent: Color { appearance == .dark ? Color(red: 0.44, green: 0.90, blue: 0.74) : Color(red: 0.03, green: 0.42, blue: 0.34) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 17)).foregroundStyle(accent)
                    .frame(width: 36, height: 36).background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                Menu {
                    if !model.feed.agents.isEmpty {
                        Section("In the office") {
                            ForEach(model.feed.agents) { agent in
                                Button(row(agent.id, agent.name, agent.thread)) { host.choose(agent) }
                            }
                        }
                    }
                    Section("Recent chats") {
                        ForEach(store.sessions.filter { chat in !model.feed.agents.contains(where: { $0.id == chat.id }) }) { chat in
                            Button(row(chat.id, chat.name, chat.isDraft && !chat.draft.isEmpty ? "Draft · " + chat.draft : chat.title)) { store.select(chat) }
                        }
                    }
                    Divider()
                    Button("New Codex chat") { host.startChat() }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.openingTitle ?? store.selected?.name ?? "Choose an agent").font(.headline).lineLimit(1)
                        Text(store.starting ? "New chat" : store.selected?.title ?? "Local Codex")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.menuStyle(.borderlessButton).accessibilityLabel("Choose an agent")
                    .disabled(store.starting)
                Button(action: host.startChat) { Image(systemName: "square.and.pencil") }
                    .help("New Codex chat (⌘N)").accessibilityLabel("New Codex chat").disabled(store.starting)
                Button { preferences.toggle() } label: { Image(systemName: "slider.horizontal.3") }
                    .help("Voice settings").accessibilityLabel("Voice settings")
                    .popover(isPresented: $preferences) { settings }
            }
            .buttonStyle(.plain).padding(14)
            Divider()
            if let error = store.problem ?? voice.warning { banner(error) }
            if let title = store.openingTitle {
                ProgressView("Opening \(title)…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let chat = store.selected {
                ConversationView(store: store, chat: chat, voice: voice, accent: accent, chooseFolder: { host.chooseFolder(for: chat) }).id(chat.id)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        Text("Conversations").font(.system(size: 22, weight: .bold))
                        Text("Choose a recent agent to see its messages, or start a new chat.").foregroundStyle(.secondary)
                        ForEach(model.feed.agents) { agent in
                            Button { host.choose(agent) } label: {
                                HStack {
                                    Circle().fill(agent.active ? accent : Color.secondary).frame(width: 7, height: 7)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(agent.name).fontWeight(.semibold)
                                        Text(agent.thread).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if store.unread.contains(agent.id) { Text("New").foregroundStyle(accent) }
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }.padding(12).background(accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain)
                        }
                        ForEach(store.sessions.filter { chat in !model.feed.agents.contains(where: { $0.id == chat.id }) }) { chat in
                            Button(row(chat.id, chat.name, chat.isDraft && !chat.draft.isEmpty ? "Draft · " + chat.draft : chat.title)) { store.select(chat) }.buttonStyle(.link)
                        }
                        Button("New Codex chat", action: host.startChat).disabled(store.starting)
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 360, minHeight: 395)
    }

    private func row(_ id: String, _ name: String, _ title: String) -> String {
        (store.asking.contains(id) ? "? " : store.waiting.contains(id) ? "⚠ " : store.unread.contains(id) ? "● " : "") + name + " · " + String(title.prefix(44))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Voice & shortcuts").font(.headline)
            Picker("Language", selection: $voice.language) {
                Text("English").tag("en-US")
                Text("Türkçe").tag("tr-TR")
            }.pickerStyle(.segmented)
            Label(voice.localRecognition ? "On-device dictation available" : "On-device dictation unavailable",
                  systemImage: voice.localRecognition ? "checkmark.circle" : "info.circle")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Push to talk", selection: Binding(get: { host.hotkey }, set: host.setHotkey)) {
                ForEach(TalkShortcut.choices.indices, id: \.self) { i in Text(TalkShortcut.choices[i]).tag(i) }
            }
            Toggle("Read replies aloud while this chat is active", isOn: $voice.speakReplies)
            Toggle("Allow Apple online recognition if needed", isOn: $voice.allowCloud)
            Text("On-device dictation is preferred. Online recognition may send audio to Apple. Voice options reset when you quit. Your shortcut and language are saved.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Stop speaking") { voice.stopSpeaking() }
        }.padding(18).frame(width: 316)
    }
}

private func banner(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.circle").font(.callout)
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(Color.orange.opacity(0.13))
}

private struct ConversationView: View {
    @ObservedObject var store: TalkStore
    @ObservedObject var chat: Conversation
    @ObservedObject var voice: TalkVoice
    let accent: Color
    let chooseFolder: () -> Void
    @State private var pressing = false
    @State private var copied = false
    @FocusState private var editing: Bool
    private var disabled: Bool {
        !(chat.canSend || chat.canQueue) || voice.busy || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            chat.draft.utf8.count > 32000
    }
    private var status: String {
        if voice.listening { return "Listening…" }
        if chat.loading { return "Loading messages…" }
        if chat.sending { return "Sending…" }
        if store.waiting.contains(chat.id) { return "Needs approval" }
        if !chat.forms.isEmpty { return "Waiting for your answer" }
        if chat.active != nil { return "Working…" }
        if chat.external { return "Working in Codex" }
        if chat.isDraft { return chat.directory == nil ? "Chat · Read-only" : "Folder · Codex permissions" }
        if chat.leadID != nil { return "Delegated task" }
        if chat.ready && chat.readOnly { return "Ready · Read-only" }
        return chat.ready ? "Ready" : "Refresh to reconnect"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if chat.active != nil || chat.loading || chat.sending { ProgressView().controlSize(.small) }
                else { Circle().fill(chat.canSend ? accent : .orange).frame(width: 7, height: 7) }
                Text(status).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                if chat.active != nil {
                    Button("Stop task") { Task { await store.interrupt(chat) } }.disabled(chat.sending)
                } else if chat.isDraft {
                    Button(action: chooseFolder) {
                        Label(chat.directory?.lastPathComponent ?? "Add folder", systemImage: "folder")
                            .lineLimit(1).truncationMode(.middle)
                    }.help(chat.directory?.path ?? "Optional working folder").disabled(chat.sending || voice.busy)
                    if chat.directory != nil {
                        Button { chat.directory = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Remove folder").disabled(chat.sending)
                    }
                } else {
                    Button { Task { await store.refresh(chat) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                        .buttonStyle(.plain).disabled(chat.loading || chat.sending)
                }
            }.padding(.horizontal, 16).frame(height: 37)
            if !chat.isDraft {
                Text(verbatim: chat.directory?.path ?? chat.title)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 8).help(chat.directory?.path ?? chat.title)
            }
            if let issue = chat.notice { banner(issue) }
            if chat.heldByCodex && chat.canSend {
                Button("Continue in new chat") { Task { await store.continueInNewChat(chat) } }
                    .disabled(voice.busy).padding(8)
            }
            if chat.leadID != nil {
                HStack {
                    Text("Message this delegate through its lead. Review your draft there before sending.").font(.callout)
                }.padding(12).background(accent.opacity(0.09))
            } else if chat.external && chat.forms.isEmpty && chat.receipt == nil {
                Text("Queue a message here. Codex will read it after the current turn finishes.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true).padding(12).background(accent.opacity(0.09))
            }
            if let form = chat.forms.first {
                AnswerCard(form:form, chat:chat, store:store, accent:accent).id(form.id)
            } else {
                if let receipt = chat.receipt {
                    Label(receipt, systemImage: "checkmark.circle.fill")
                        .font(.callout).foregroundStyle(accent).fixedSize(horizontal:false, vertical:true)
                        .padding(12).frame(maxWidth:.infinity, alignment:.leading).background(accent.opacity(0.08))
                }
                transcript
                Divider()
                composer
            }
        }
        .onAppear { editing = true }
        .onChange(of: chat.draft) { _ in copied = false }
        .onChange(of: chat.sending) { busy in if !busy { editing = true } }
        .task(id: chat.external) {
            guard chat.external else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
                if store.visible && store.selected === chat && chat.forms.isEmpty && chat.external && chat.ready {
                    await store.refresh(chat, polling: true)
                }
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if chat.older {
                        Button("Earlier messages") { Task { await store.refresh(chat, older: true) } }
                            .buttonStyle(.link).disabled(chat.loading || chat.active != nil)
                    }
                    if chat.lines.isEmpty && !chat.loading {
                        VStack(spacing: 11) {
                            Image(systemName: chat.projectID == nil && chat.directory == nil ? "bubble.left.and.bubble.right.fill" : "folder.fill")
                                .font(.title).foregroundStyle(accent)
                            Text(chat.isDraft ? "What can I help with?" : chat.projectID == nil ? "Talk to \(chat.name)" : "Start work in \(chat.title)")
                                .font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
                            Text(chat.isDraft && chat.directory == nil
                                 ? "Ask Codex anything. Add a folder if you want to work on files."
                                 : "Describe a task or ask a question. Press ⌘Return to send.")
                                .multilineTextAlignment(.center).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }.padding(20).frame(maxWidth: .infinity)
                    }
                    ForEach(chat.lines) { line in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(line.user ? "You" : chat.name).foregroundStyle(line.user ? accent : Color.secondary)
                                    .font(.system(size: 11, weight: .semibold))
                                if !line.user {
                                    Button { voice.read(line.text) } label: { Image(systemName: "speaker.wave.2") }
                                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Read aloud")
                                }
                            }
                            Text(verbatim: line.text).textSelection(.enabled).font(.system(size: 13.5)).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }.padding(12)
                         .background(line.user ? accent.opacity(0.13) : Color(nsColor: .textBackgroundColor),
                                     in: RoundedRectangle(cornerRadius: 13))
                         .padding(line.user ? .leading : .trailing, 26)
                         .frame(maxWidth: .infinity, alignment: line.user ? .trailing : .leading)
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(14)
            }
            .onAppear { reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.lines.last?.text) { _ in reader.scrollTo("end", anchor: .bottom) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(chat.active == nil ? "Message \(chat.name)…" : "Add guidance to this turn…", text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...5).focused($editing)
                .disabled(voice.busy || chat.sending)
                .accessibilityLabel("Draft message")
            HStack {
                holdButton
                Text(voice.listening ? "Release to finish" : voice.busy ? "Preparing…" : "Hold to talk")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if chat.leadID != nil {
                    Button("Message lead") { store.route(chat) }.disabled(voice.busy)
                } else if !chat.ready && !chat.loading {
                    Button(copied ? "Copied" : "Copy draft") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(chat.draft, forType: .string)
                    }.disabled(chat.draft.isEmpty || voice.busy)
                } else {
                    Text("⌘↩").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    Button {
                        let queue = chat.external
                        Task {
                            if queue { await store.queueMessage(chat) }
                            else { await store.send(chat) }
                        }
                    } label: {
                        Label(chat.external ? "Queue message" : chat.active == nil ? "Send" : "Steer", systemImage: "arrow.up.circle.fill")
                    }
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.02, green: 0.43, blue: 0.34))
                    .keyboardShortcut(.return, modifiers: .command).help("⌘Return").disabled(disabled)
                }
            }
            if chat.draft.utf8.count > 32000 { Text("Shorten this message to 32 KB.").foregroundStyle(.orange).font(.caption) }
        }.padding(14).background(Color(nsColor: .textBackgroundColor))
    }

    private var holdButton: some View {
        Image(systemName: voice.listening ? "waveform" : "mic.fill")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(voice.listening ? Color.white : accent)
            .frame(width: 36, height: 36)
            .background(voice.listening ? Color.red : accent.opacity(0.14), in: Circle())
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in
                guard !pressing, !chat.sending, !voice.busy else { return }
                pressing = true
                voice.begin(chat)
            }.onEnded { _ in
                if pressing { pressing = false; voice.finish() }
            })
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(voice.listening ? "Finish dictation" : "Dictate message")
            .accessibilityAction { if voice.busy { voice.finish() } else { voice.begin(chat) } }
    }
}

private struct AnswerCard: View {
    @ObservedObject var form: AnswerForm
    @ObservedObject var chat: Conversation
    @ObservedObject var store: TalkStore
    let accent: Color
    @State private var context = false
    @State private var picked = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if form.route == .queue {
                        Label("Codex will receive your answer after this turn ends. A queued answer can’t unblock this turn.", systemImage: "clock")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                            .padding(12).background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if !chat.lines.isEmpty {
                        DisclosureGroup("Conversation context", isExpanded: $context) {
                            ForEach(chat.lines.suffix(6)) { line in
                                Text(verbatim: (line.user ? "You" : chat.name) + " · " + line.text)
                                    .font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                            }
                        }.foregroundStyle(.secondary)
                    }
                    ForEach(form.fields) { field in
                        fieldView(field)
                    }
                    if form.answers.values.reduce(0, { $0 + $1.utf8.count }) > 32000 {
                        banner("Please shorten your answers to 32 KB in total.")
                    }
                    if let error = form.error { banner(error) }
                }.padding(16).disabled(form.sending)
            }
            Divider()
            HStack {
                if form.sending { ProgressView().controlSize(.small) }
                Text(form.sending ? "Waiting for Codex…" : "\(form.answers.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count) of \(form.fields.count) answered")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await store.submit(form, in: chat) }
                } label: {
                    Label(form.route == .queue ? "Queue answer" : "Send answer",
                          systemImage: form.route == .queue ? "clock" : "arrow.up.circle.fill")
                }.buttonStyle(.borderedProminent).tint(Color(red: 0.02, green: 0.43, blue: 0.34))
                    .disabled(!form.valid || chat.loading || chat.sending)
            }.padding(14)
        }
    }

    private func fieldView(_ field: AnswerForm.Field) -> some View {
        let binding = Binding(get: { form.answers[field.id] ?? "" }, set: { form.answers[field.id] = $0 })
        return VStack(alignment: .leading, spacing: 9) {
            Text(verbatim: field.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            ForEach(field.choices.indices, id: \.self) { i in
                let choice = field.choices[i]
                let selected = binding.wrappedValue == choice
                Button {
                    picked.insert(field.id)
                    binding.wrappedValue = choice
                } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? accent : Color.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: choice).fontWeight(.medium)
                            if field.hints.indices.contains(i), !field.hints[i].isEmpty {
                                Text(verbatim: field.hints[i]).font(.callout).foregroundStyle(.secondary)
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(10).background(selected ? accent.opacity(0.13) : Color(nsColor: .textBackgroundColor),
                                             in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            if field.custom {
                if picked.contains(field.id) {
                    Button("Write a different answer") {
                        picked.remove(field.id)
                        binding.wrappedValue = ""
                    }
                        .buttonStyle(.link)
                } else if field.secret {
                    SecureField("Private answer", text: binding).accessibilityLabel(field.title)
                } else {
                    TextField(field.choices.isEmpty ? "Your answer" : "Choose above or type your own answer", text: binding, axis: .vertical)
                        .lineLimit(1...6).textFieldStyle(.roundedBorder).accessibilityLabel(field.title)
                }
            }
        }
    }
}
