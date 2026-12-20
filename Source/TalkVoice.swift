import AppKit
import AVFoundation
import Speech
import Carbon.HIToolbox

/// Recording is always bounded and only edits a draft. The Send button is separate.
@MainActor
final class TalkVoice: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var busy = false
    @Published var warning: String?
    @Published var language = UserDefaults.standard.string(forKey: "TalkLocale") ?? "en-US" {
        didSet { UserDefaults.standard.set(language, forKey: "TalkLocale") }
    }
    @Published var speakReplies = false {
        didSet { if !speakReplies { stopSpeaking() } }
    }
    @Published var allowCloud = false
    var localRecognition: Bool {
        SFSpeechRecognizer(locale: Locale(identifier: language))?.supportsOnDeviceRecognition == true
    }
    var state: ((Conversation, String) -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recipient: Conversation?
    private var generation = 0

    func read(_ text: String) {
        guard !busy, !text.isEmpty else { return }
        stopSpeaking()
        let speech = AVSpeechUtterance(string: String(text.prefix(5000)))
        speech.voice = AVSpeechSynthesisVoice(language: language)
        synthesizer.speak(speech)
    }

    func stopSpeaking() { synthesizer.stopSpeaking(at: .immediate) }

    func begin(_ chat: Conversation) {
        guard !busy else { return }
        warning = nil
        stopSpeaking()
        busy = true
        generation += 1
        let key = generation
        recipient = chat
        Task {
            let mic = await AVCaptureDevice.requestAccess(for: .audio)
            guard generation == key else { return }
            guard mic else { return fail("Enable Microphone for AgentHQ in Privacy & Security.") }
            let auth = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard generation == key else { return }
            guard auth == .authorized else { return fail("Enable Speech Recognition in Privacy & Security.") }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.isAvailable
            else { return fail("Speech recognition is unavailable for this language. You can still type.") }
            self.recognizer = recognizer
            guard recognizer.supportsOnDeviceRecognition || allowCloud else {
                return fail("On-device speech is unavailable. Use Voice settings to allow Apple online recognition or type.")
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.shouldReportPartialResults = true
            let engine = AVAudioEngine()
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { return fail("No microphone available.") }
            self.request = request
            self.engine = engine
            let prefix = chat.draft + (chat.draft.isEmpty || chat.draft.last?.isWhitespace == true ? "" : " ")
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true
                DispatchQueue.main.async {
                    guard let self, self.generation == key else { return }
                    if let words, !words.isEmpty { chat.draft = prefix + words }
                    if error != nil && self.listening {
                        self.fail("Dictation stopped. Check the draft or try again.")
                    } else if finished || error != nil { self.cancel() }
                }
            }
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            engine.prepare()
            do { try engine.start() }
            catch { return fail("Unable to start the microphone.") }
            listening = true
            state?(chat, "listening")
            DispatchQueue.main.asyncAfter(deadline: .now()+45) { [weak self] in
                if self?.generation == key { self?.finish() }
            }
        }
    }

    private func fail(_ message: String) { cancel(); warning = message }

    private func stopInput() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        request?.endAudio()
        request = nil
        if let recipient, listening { state?(recipient, recipient.active == nil ? "chat" : "thinking") }
        listening = false
    }

    func finish() {
        guard listening else { cancel(); return }
        stopInput()
        let key = generation
        DispatchQueue.main.asyncAfter(deadline: .now()+1.5) { [weak self] in
            if self?.generation == key { self?.cancel() }
        }
    }

    func cancel() {
        generation += 1
        stopInput()
        task?.cancel()
        task = nil
        recognizer = nil
        recipient = nil
        busy = false
        stopSpeaking()
    }
}

/// Register a single chosen shortcut. Never monitors other keystrokes.
@MainActor
final class TalkShortcut {
    static let choices = ["Off", "⌃⌥Space", "⌃⌥V", "⌃⌥T"]
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var action: ((Bool) -> Void)?

    init() {
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, opaque in
            guard let event, let opaque else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x41485154 else { return OSStatus(eventNotHandledErr) }
            let target = Unmanaged<TalkShortcut>.fromOpaque(opaque).takeUnretainedValue()
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            Task { @MainActor in target.action?(down) }
            return noErr
        }, 2, &specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func set(_ index: Int) -> Bool {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        guard (1...3).contains(index) else { return true }
        let code = [kVK_Space, kVK_ANSI_V, kVK_ANSI_T][index-1]
        return handler != nil && RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey),
                    EventHotKeyID(signature: 0x41485154, id: 1), GetApplicationEventTarget(), 0, &ref) == noErr
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
