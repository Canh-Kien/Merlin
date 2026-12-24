import AVFoundation
import Combine
import CoreAudio
import IOKit
import Speech
import SwiftUI

/// What Dictate writes into: a chat's question box, or the small one over a highlight.
protocol DictationOwner: AnyObject {
    var draft: String { get set }
    var dictating: Bool { get set }
}

/// The Dictate button's engine: your voice becomes words in the question box. Everything stays on this Mac: Apple's own
/// speech engine does the work, and no sound is kept or sent.
///
/// The microphone is on only between a click on the button and the next click, Return, a key you type, 10 quiet seconds,
/// or the chat going away. Only one chat listens at a time.
@MainActor
final class Dictation: ObservableObject {
    static let shared = Dictation()

    enum Phase { case off, starting, listening, finishing }
    @Published private(set) var phase = Phase.off
    /// How loud you are, 0...1, for the bars in the button.
    @Published private(set) var level: CGFloat = 0
    private(set) weak var owner: (any DictationOwner)?

    /// The Mac's microphone and its permission. Tests put a sound file here, so they never touch the real one.
    struct Source {
        var access: () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .audio) }
        var ask: (@escaping @Sendable (Bool) -> Void) -> Void = { AVCaptureDevice.requestAccess(for: .audio, completionHandler: $0) }
        var microphone: () -> SoundSource = { Microphone() }
        var locale: () async -> Locale? = { await SpeechRun.locale() }
        /// It stops by itself after this many seconds with no new word, and after this many in all.
        var quietLimit: TimeInterval = 10
        var longest: TimeInterval = 300
    }
    var source = Source()

    enum Problem: Error {
        case denied, noMicrophone, noLanguage, failed

        var message: String {
            switch self {
            case .denied: return "Turn on Microphone for \(AppName.inSystemSettings) in System Settings, Privacy & Security, then click Dictate again."
            case .noMicrophone: return "No microphone found."
            case .noLanguage: return "This Mac has no speech files for English yet. Turn on Dictation in System Settings, Keyboard."
            case .failed: return "Couldn't listen. Try again."
            }
        }
    }

    private var run: SpeechRun?
    private var mic: SoundSource?
    private var watch: Timer?
    private var away: AwayWatch?
    /// Each start gets a number; what an older one still sends is dropped.
    private var turn = 0
    /// The words that were in the box before, those that are settled, and those that may still change.
    private var before = "", settled = "", guess = ""
    /// The microphone stopped by itself before it was quite on.
    private var endedEarly = false
    /// What the box should say now. Anything else means that you typed.
    private var written = ""
    private var heardAt = Date(), startedAt = Date()

    /// The second click of a double-click would turn it off again at once.
    static var isSecondClick: Bool {
        guard let click = NSApp?.currentEvent, click.type == .leftMouseUp || click.type == .leftMouseDown else { return false }
        return click.clickCount > 1
    }

    /// A click on the button: start, or stop and keep the words. `problem` is told what went wrong, in the chat's own way.
    func toggle(for model: any DictationOwner, problem: @escaping (Problem) -> Void) {
        // While the last words settle the button shows "off" already, so a click then means "on again".
        if owner === model, phase == .starting || phase == .listening { return finish() }
        cancel()
        turn += 1
        let mine = turn
        owner = model
        set(.starting)
        switch source.access() {
        case .authorized: Task { await begin(mine, problem) }
        case .notDetermined:
            source.ask { ok in
                Task { @MainActor in
                    guard self.turn == mine else { return }
                    if ok { await self.begin(mine, problem) } else { self.fail(mine, .denied, problem) }
                }
            }
        default: fail(mine, .denied, problem)
        }
    }

    private func begin(_ mine: Int, _ problem: @escaping (Problem) -> Void) async {
        guard let locale = await source.locale() else { return fail(mine, .noLanguage, problem) }
        guard turn == mine else { return }
        do {
            let run = try await SpeechRun(locale: locale)
            guard turn == mine else { return await run.cancel() }
            self.run = run
            try await run.start { [weak self] words, final in
                guard let self, self.turn == mine else { return }
                self.heard(words, final: final)
            } failed: { [weak self] in
                guard let self, self.turn == mine, self.phase != .finishing else { return }
                self.fail(mine, .failed, problem)
            }
            guard turn == mine, let owner else { return } // `cancel` has ended this run
            (settled, guess, endedEarly) = ("", "", false)
            startFrom(owner.draft)
            // Before the microphone goes on, which can take seconds: a screen that is locked meanwhile calls it off.
            away = AwayWatch { [weak self] in
                if let self, self.turn == mine, self.phase != .finishing { self.finish() }
            }
            let mic = source.microphone()
            self.mic = mic
            try await mic.start(into: run) { [weak self] loud in
                Task { @MainActor in
                    guard let self, self.turn == mine, self.phase == .listening else { return }
                    self.level = loud
                }
            } ended: { [weak self] in
                Task { @MainActor in
                    guard let self, self.turn == mine else { return }
                    if self.phase == .starting { self.endedEarly = true } // seen to when the start is done
                    if self.phase == .listening { self.finish() } // the microphone was unplugged: keep what was said
                }
            }
            guard turn == mine else { return mic.stop() } // called off while the microphone got ready
            if settled.isEmpty, guess.isEmpty { startFrom(self.owner?.draft ?? "") } // with what you typed meanwhile
            (heardAt, startedAt) = (Date(), Date())
            set(.listening)
            if endedEarly { return finish() }
            watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.phase == .listening else { return }
                    let now = Date()
                    if now.timeIntervalSince(self.heardAt) > self.source.quietLimit || now.timeIntervalSince(self.startedAt) > self.source.longest { self.finish() }
                }
            }
        } catch {
            fail(mine, error as? Problem ?? .failed, problem)
        }
    }

    private func startFrom(_ draft: String) { (before, written) = (draft, draft) }

    private func heard(_ words: String, final: Bool) {
        guard let owner else { return cancel() }
        if phase == .starting, settled.isEmpty, guess.isEmpty { startFrom(owner.draft) }
        guard Self.same(owner.draft, written) else { return cancel() } // you typed: your words count
        heardAt = Date()
        if final { settled += words; guess = "" } else { guess = words }
        written = Self.joined(before, settled + guess)
        owner.draft = written
    }

    /// The spoken words after the ones that were there, with one space between them.
    static func joined(_ before: String, _ spoken: String) -> String {
        let spoken = spoken.trimmingCharacters(in: .whitespaces)
        if spoken.isEmpty { return before }
        if before.isEmpty || before.last?.isWhitespace == true { return before + spoken }
        return before + " " + spoken
    }

    /// The box changed. If it wasn't by the voice, you are typing: stop listening.
    func boxChanged(_ model: any DictationOwner) {
        if owner === model, phase != .off, phase != .starting, !Self.same(model.draft, written) { cancel() }
    }

    /// The text box may change a space, a quote mark or a dash by itself. That isn't typing.
    static func same(_ a: String, _ b: String) -> Bool {
        a == b || a.filter { $0.isLetter || $0.isNumber } == b.filter { $0.isLetter || $0.isNumber }
    }

    /// Return: the last words settle (a moment), and then the question goes. A key typed meanwhile, or Esc, calls it off.
    /// False: nothing is being said yet, so the question can go now.
    func finish(for model: any DictationOwner, then send: @escaping () -> Void) -> Bool {
        guard owner === model, phase == .listening || phase == .finishing else {
            cancel(for: model)
            return false
        }
        afterwards = send
        if phase == .listening { finish() }
        return true
    }
    private var afterwards: (() -> Void)?

    /// Stop, and let the last words settle.
    func finish() {
        guard phase == .listening else { return cancel() }
        silence()
        set(.finishing)
        let mine = turn
        let run = run
        Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await run?.finish() }
                group.addTask { try? await Task.sleep(for: .seconds(3)) }
                await group.next() // whichever is first: a stuck engine doesn't hold the button
                group.cancelAll()
                guard self.turn == mine else { return }
                let send = self.afterwards
                self.cancel()
                send?()
            }
        }
    }

    /// Stop now. The words that are in the box stay.
    func cancel() {
        guard phase != .off || run != nil || mic != nil else { return }
        turn += 1
        afterwards = nil
        silence()
        if let run { Task { await run.cancel() } }
        run = nil
        set(.off)
        owner = nil
    }

    /// The chat is sent, closed or put away.
    func cancel(for model: any DictationOwner) { if owner === model { cancel() } }

    private func silence() {
        watch?.invalidate()
        watch = nil
        away = nil
        mic?.stop()
        mic = nil
        level = 0
    }

    private func fail(_ mine: Int, _ why: Problem, _ problem: (Problem) -> Void) {
        guard turn == mine else { return }
        cancel()
        problem(why)
    }

    private func set(_ next: Phase) {
        withAnimation(Motion.animation(Motion.small)) {
            phase = next
            owner?.dictating = next != .off
        }
    }
}

/// Tells when nobody sits at the Mac any more: the screen is locked or asleep, or another user came.
/// Neither the microphone nor the camera stays on then.
@MainActor
final class AwayWatch {
    private let ends: [() -> Void]
    static let locked = Notification.Name("com.apple.screenIsLocked")

    init(_ left: @escaping @MainActor () -> Void) {
        func watch(_ center: NotificationCenter, _ name: Notification.Name) -> () -> Void {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { left() } }
            return { center.removeObserver(token) }
        }
        let desk = NSWorkspace.shared.notificationCenter
        ends = [watch(DistributedNotificationCenter.default(), Self.locked), watch(desk, NSWorkspace.screensDidSleepNotification),
                watch(desk, NSWorkspace.sessionDidResignActiveNotification)]
    }

    deinit { ends.forEach { $0() } }
}

/// Where the sound comes from: the microphone, or a file in tests.
protocol SoundSource: AnyObject {
    /// Returns when the sound comes in. `ended`: it stopped by itself.
    func start(into run: SpeechRun, level: @escaping @Sendable (CGFloat) -> Void, ended: @escaping @Sendable () -> Void) async throws
    /// No sound arrives after this, also when it is still starting.
    func stop()
}

/// The Mac's microphone. It is open only while it listens, so the orange dot in the menu bar goes out with it.
///
/// Turning a microphone on or off can take macOS seconds (earphones that are in a call), so all of that is done on a queue of
/// its own and never on the main thread. There is one queue for all: a new microphone starts only when the last one is off.
final class Microphone: NSObject, SoundSource, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private static let queue = DispatchQueue(label: "merlin.microphone", qos: .userInitiated)
    private let sound = DispatchQueue(label: "merlin.microphone.sound", qos: .userInitiated)
    private let lock = NSLock()
    /// Guarded by `lock`.
    private var stopped = false
    private var isStopped: Bool { lock.withLock { stopped } }
    /// Used on `queue`.
    private var session: AVCaptureSession?
    private var observers: [NSObjectProtocol] = []
    /// Set before the sound starts, then used on `sound`.
    private var run: SpeechRun?
    private var level: (@Sendable (CGFloat) -> Void)?
    private var loudest: CGFloat = 0, toldAt = ContinuousClock.now

    func start(into run: SpeechRun, level: @escaping @Sendable (CGFloat) -> Void, ended: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            Self.queue.async { done.resume(with: Result { try self.open(run, level, ended) }) }
        }
    }

    private func open(_ run: SpeechRun, _ level: @escaping @Sendable (CGFloat) -> Void, _ ended: @escaping @Sendable () -> Void) throws {
        guard !isStopped else { return }
        guard let device = Self.device() else { throw Dictation.Problem.noMicrophone }
        let session = AVCaptureSession(), output = AVCaptureAudioDataOutput()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Dictation.Problem.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
        output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
                                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: true]
        (self.run, self.level) = (run, level)
        output.setSampleBufferDelegate(self, queue: sound)
        let center = NotificationCenter.default
        observers = [center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { _ in ended() },
                     center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: device, queue: nil) { _ in ended() }]
        self.session = session
        guard !isStopped else { return close() }
        session.startRunning()
        if isStopped { return close() }
        guard session.isRunning else {
            close()
            throw Dictation.Problem.failed
        }
    }

    func stop() {
        lock.withLock { stopped = true }
        Self.queue.async { self.close() }
    }

    private func close() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        session?.stopRunning()
        session = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !isStopped, let run, let buffer = Self.pcm(sample) else { return }
        run.hear(buffer)
        // The sound comes in very small pieces. The bars need to hear of it about 12 times a second, not 100.
        loudest = max(loudest, SpeechRun.loudness(buffer))
        guard ContinuousClock.now - toldAt > .milliseconds(80) else { return }
        level?(loudest)
        (loudest, toldAt) = (0, .now)
    }

    static func pcm(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0, let description = CMSampleBufferGetFormatDescription(sample),
              let out = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(cmAudioFormatDescription: description), frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        out.frameLength = AVAudioFrameCount(frames)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: out.mutableAudioBufferList) == noErr else { return nil }
        return out
    }

    // MARK: Which microphone

    /// The one chosen in macOS. In place of Bluetooth earphones: the Mac's own, if there is one and the lid is open. Earphones
    /// need up to 3 seconds to turn their microphone on, and what you listen to sounds like a phone call meanwhile.
    private static func device() -> AVCaptureDevice? {
        guard let chosen = AVCaptureDevice.default(for: .audio) else { return nil }
        guard prefersOwn(over: chosen.transportType, lidOpen: lidOpen()) else { return chosen }
        let all = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        return all.first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) } ?? chosen
    }

    static func prefersOwn(over transport: Int32, lidOpen: Bool) -> Bool {
        lidOpen && [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(UInt32(bitPattern: transport))
    }

    /// A closed MacBook's own microphone hears nothing. A Mac without a lid counts as open.
    private static func lidOpen() -> Bool {
        let power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard power != 0 else { return true }
        defer { IOObjectRelease(power) }
        return IORegistryEntryCreateCFProperty(power, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool != true
    }
}

/// One stretch of listening: sound goes in, words come out.
final class SpeechRun: @unchecked Sendable {
    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let sound: AsyncStream<AnalyzerInput>
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private var reading: Task<Void, Never>?
    /// Only used where the sound arrives.
    private var converter: AVAudioConverter?

    /// The language to listen for: the Mac's own if its speech files are here, or American English. Nothing is downloaded.
    static func locale() async -> Locale? {
        let here = await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }
        for wanted in [Locale.current, Locale(identifier: "en_US")] {
            if let near = await SpeechTranscriber.supportedLocale(equivalentTo: wanted), here.contains(near.identifier(.bcp47)) { return near }
        }
        return nil
    }

    init(locale: Locale) async throws {
        transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Dictation.Problem.noLanguage }
        self.format = format
        (sound, feed) = AsyncStream<AnalyzerInput>.makeStream()
    }

    func start(words: @escaping @MainActor (String, Bool) -> Void, failed: @escaping @MainActor () -> Void) async throws {
        let transcriber = transcriber
        reading = Task {
            do {
                for try await result in transcriber.results { await words(String(result.text.characters), result.isFinal) }
            } catch {
                if !Task.isCancelled { await failed() }
            }
        }
        try await analyzer.start(inputSequence: sound)
    }

    /// Called where the sound arrives (never the main thread).
    func hear(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter, buffer.frameLength > 0 else { return }
        let room = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        if error == nil, out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
    }

    /// No more sound: the last words settle, and then this returns.
    func finish() async {
        feed.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        await reading?.value
    }

    func cancel() async {
        reading?.cancel()
        feed.finish()
        await analyzer.cancelAndFinishNow()
    }

    /// 0 for a quiet room, 1 for a loud voice.
    static func loudness(_ buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let decibels = 10 * log10(max(sum / Float(buffer.frameLength), 1e-9))
        return CGFloat(min(1, max(0, (decibels + 50) / 35)))
    }
}

/// The button left of Send. Off: a plain microphone. While it listens: a wide yellow pill whose bars move with your voice.
struct DictateButton: View {
    let on: Bool
    var level: CGFloat = 0
    let action: () -> Void

    /// How loud it was in the last moments, newest first: the middle bar shows now, the outer ones a moment ago.
    @State private var recent: [CGFloat] = []
    private static let tall: [CGFloat] = [0.5, 0.85, 1, 0.75, 0.5]

    private func height(_ bar: Int) -> CGFloat {
        let back = abs(bar - 2)
        let loud = Motion.reduceMotion ? 0.4 : recent.indices.contains(back) ? recent[back] : level
        return 5 + 13 * loud * Self.tall[bar]
    }

    var body: some View {
        Button(action: action) {
            // The bars and the pill are always there and only fade. If they came and went, quick clicks would lay an old pair
            // that still fades out over the new one.
            HStack(spacing: 7) {
                Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(on ? Self.dark : Theme.inkSecondary.color)
                    .frame(width: 14)
                HStack(spacing: 4.5) {
                    ForEach(0..<5, id: \.self) { Capsule().fill(Self.dark).frame(width: 2.5, height: height($0)) }
                }
                .animation(Motion.animation(.easeOut(duration: 0.12)), value: recent)
                .opacity(on ? 1 : 0)
            }
            .fixedSize()
            .padding(.leading, on ? 11 : 7)
            .frame(width: on ? 74 : 28, height: 28, alignment: .leading)
            .background(Capsule().fill(Self.yellow).opacity(on ? 1 : 0))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: on ? 0.97 : 0.92))
        .onChange(of: level) { _, now in recent = on ? [now] + recent.prefix(2) : [] }
        .help(on ? "Stop listening. Your words stay in the box." : "Dictate: speak your question. The sound stays on this Mac.")
        .accessibilityLabel("Dictate")
        .accessibilityValue(on ? "Listening" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// The same in light and dark: it says that the microphone is on.
    private static let yellow = Color(red: 1, green: 0.851, blue: 0.231), dark = Color(red: 0.102, green: 0.098, blue: 0.09)
}

/// The button, wired to the one engine. (On its own, so that only it redraws with your voice, not the whole chat.)
struct DictateControl<Owner: DictationOwner & ObservableObject>: View {
    @ObservedObject var model: Owner
    @ObservedObject var dictation = Dictation.shared
    let action: () -> Void

    var body: some View {
        // While the last words settle the microphone is off already, and the button shows that.
        let on = model.dictating && (dictation.phase != .finishing || Motion.still)
        DictateButton(on: on, level: on ? (Motion.still ? 0.8 : dictation.level) : 0, action: action)
    }
}
