import AVFoundation
import AppKit

/// The Dictate button and "Take a photo", with a sound file and a drawn page in place of the microphone and the camera.
extension FeatureTests {
    /// Nothing in a test may ever turn the real ones on, or make macOS ask.
    @MainActor
    static func noRealMicOrCamera() {
        Dictation.shared.source.access = { .denied }
        Camera.source.access = { .denied }
        Camera.source.lens = { FakeLens() }
        Dictation.shared.source.microphone = { FakeMic(nil) }
    }

    final class FakeMic: SoundSource {
        static private(set) var on = 0
        let file: URL?
        let atEnd: Bool
        let quiet: Bool
        private var stopped = true
        /// How long it takes to turn on, as earphones do.
        private let slow: TimeInterval
        /// `file` nil: a quiet room. `atEnd`: it "gets unplugged" after the last word.
        init(_ file: URL?, quiet: Bool = true, atEnd: Bool = false, slow: TimeInterval = 0) { (self.file, self.quiet, self.atEnd, self.slow) = (file, quiet, atEnd, slow) }

        func start(into run: SpeechRun, level: @escaping @Sendable (CGFloat) -> Void, ended: @escaping @Sendable () -> Void) async throws {
            if slow > 0 { try? await Task.sleep(for: .seconds(slow)) }
            Self.on += 1
            stopped = false
            guard let file else { return atEnd ? ended() : () }
            let quiet = quiet, atEnd = atEnd
            // On a thread of its own, as from the real microphone.
            Thread.detachNewThread {
                guard let audio = try? AVAudioFile(forReading: file) else { return }
                while audio.framePosition < audio.length {
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 2048), (try? audio.read(into: buffer)) != nil else { return }
                    run.hear(buffer)
                    level(SpeechRun.loudness(buffer))
                }
                // A second of quiet after the words, as when you stop talking.
                if quiet, let still = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.processingFormat.sampleRate * 1.5)) {
                    still.frameLength = still.frameCapacity // (a new buffer is all zeros)
                    run.hear(still)
                }
                if atEnd { ended() }
            }
        }
        func stop() {
            if !stopped { Self.on -= 1 }
            stopped = true
        }
    }

    final class FakeLens: Lens {
        static private(set) var on = 0
        nonisolated(unsafe) static var broken: Camera.Problem?
        nonisolated(unsafe) static var slow = false
        let choices = [Camera.Choice(id: "mac", name: "MacBook Camera"), .init(id: "phone", name: "iPhone Camera")]
        let preview = CALayer()
        private var running = false { didSet { if running != oldValue { Self.on += running ? 1 : -1 } } }

        func open(_ id: String?, done: @escaping @Sendable (Result<String, Camera.Problem>) -> Void) {
            if let why = Self.broken { return done(.failure(why)) }
            running = true
            DispatchQueue.global().async { done(.success(id ?? "mac")) } // as from the real camera's queue
        }
        func take(_ done: @escaping @Sendable (Data?) -> Void) {
            let page = FeatureTests.wordsPNG("Question 1", width: 4000, height: 3000)
            if Self.slow { DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { done(page) } } else { done(page) }
        }
        func pause() { running = false }
        func close() { running = false }
    }

    private static var blankSelection: Selection { Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero) }

    /// Someone reads these words out, into a file (no sound comes out of the Mac).
    private static func spoken(_ words: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-test-\(UUID().uuidString).aiff")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-v", "Samantha", "-o", url.path, words]
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        return p.terminationStatus == 0 ? url : nil
    }

    /// A piece of sound as macOS hands it over, and back again.
    private static func soundPiece() -> Bool {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let given = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160) else { return false }
        given.frameLength = 160
        for i in 0..<160 { given.floatChannelData![0][i] = Float(i) / 160 }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 16000), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
                             sampleCount: 160, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        guard let sample, CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0,
                                                                         bufferList: given.audioBufferList) == noErr, let back = Microphone.pcm(sample) else { return false }
        return back.frameLength == 160 && back.format.sampleRate == 16000 && (0..<160).allSatisfy { back.floatChannelData![0][$0] == Float($0) / 160 }
    }

    @MainActor
    static func voiceChecks(_ check: (String, Bool) -> Void) {
        let voice = Dictation.shared
        let kept = voice.source
        defer { voice.cancel(); voice.source = kept; FakeLens.broken = nil; noRealMicOrCamera() }

        check("dictate: words go after what is there, with one space",
              Dictation.joined("", " Hello") == "Hello" && Dictation.joined("Why", " does it") == "Why does it"
                && Dictation.joined("Why ", "does") == "Why does" && Dictation.joined("Why", "  ") == "Why" && Dictation.joined("a\n", "b") == "a\nb")

        var problems: [Dictation.Problem] = []
        let model = AskModel(selection: blankSelection, footnote: "")
        func toggle(_ m: AskModel? = nil) { voice.toggle(for: m ?? model) { problems.append($0) } }

        // macOS says no, or hasn't been asked.
        voice.source.access = { .denied }
        toggle()
        check("dictate: without permission it says so and is off", problems == [.denied] && voice.phase == .off && !model.dictating && FakeMic.on == 0)
        var answer: (@Sendable (Bool) -> Void)?
        voice.source.access = { .notDetermined }
        voice.source.ask = { answer = $0 }
        voice.source.microphone = { FakeMic(nil) }
        voice.source.locale = { Locale(identifier: "en_US") }
        toggle()
        check("dictate: it waits while macOS asks, with the microphone off", voice.phase == .starting && model.dictating && FakeMic.on == 0)
        toggle() // a second click while macOS asks: never mind
        answer?(true)
        pump(0.3) { false }
        check("dictate: a yes that comes after you gave up turns nothing on", voice.phase == .off && !model.dictating && FakeMic.on == 0)
        problems = []
        toggle()
        answer?(false)
        pump { voice.phase == .off }
        check("dictate: a no is a no", problems == [.denied] && FakeMic.on == 0)
        problems = []
        voice.source.access = { .authorized }
        voice.source.locale = { nil }
        toggle()
        pump { voice.phase == .off }
        check("dictate: no speech files for the language is said", problems == [.noLanguage] && FakeMic.on == 0)
        problems = []

        // The rest needs Apple's speech files, which a new Mac may not have yet.
        voice.source.locale = kept.locale
        var ready: Bool?
        Task { ready = await SpeechRun.locale() != nil }
        pump { ready != nil }
        guard ready == true, let file = spoken("Why does the integral need a constant?") else { return check("dictate: (no speech files on this Mac, so the rest is skipped)", true) }
        defer { try? FileManager.default.removeItem(at: file) }

        model.draft = "Please explain:"
        voice.source.microphone = { FakeMic(file) }
        toggle()
        pump(15) { model.draft.localizedCaseInsensitiveContains("constant") }
        check("dictate: spoken words show up in the box while you speak", model.draft.hasPrefix("Please explain: ") && model.draft.localizedCaseInsensitiveContains("integral need a constant"))
        check("dictate: the microphone is on meanwhile", voice.phase == .listening && FakeMic.on == 1 && model.dictating)
        toggle()
        check("dictate: a second click turns the microphone off at once", FakeMic.on == 0)
        pump { voice.phase == .off }
        check("dictate: then the words are settled and stay", voice.phase == .off && !model.dictating && model.draft.hasPrefix("Please explain: ") && model.draft.contains("constant") && problems.isEmpty)

        model.draft = ""
        toggle()
        pump(15) { model.draft.contains("constant") }
        model.draft += " Typed"
        model.draftChanged()
        check("dictate: a key you type stops it, and your words stay", voice.phase == .off && FakeMic.on == 0 && model.draft.hasSuffix(" Typed"))

        // Return right after the last word, which is still half heard.
        model.draft = ""
        voice.source.microphone = { FakeMic(file, quiet: false) }
        toggle()
        pump(15) { model.draft.contains("integral") }
        var asked: String?
        model.onAsk = { asked = $0 }
        model.submit()
        check("dictate: Return turns the microphone off and waits for the last word", asked == nil && FakeMic.on == 0)
        pump { asked != nil }
        check("dictate: then the whole question goes", asked == "Why does the integral need a constant?" && voice.phase == .off)
        pump(0.5) { false }
        check("dictate: nothing arrives in the empty box after that", model.draft.isEmpty)
        voice.source.microphone = { FakeMic(file, quiet: false) }
        asked = nil
        model.isStreaming = false
        toggle()
        pump(15) { model.draft.contains("integral") }
        model.submit()
        voice.cancel(for: model) // Esc
        pump(1) { false }
        check("dictate: Esc meanwhile calls the question off and keeps the words", asked == nil && model.draft.contains("integral"))

        let first = AskModel(selection: blankSelection, footnote: ""), second = AskModel(selection: blankSelection, footnote: "")
        voice.source.microphone = { FakeMic(nil) }
        toggle(first)
        pump { voice.phase == .listening }
        toggle(second)
        pump { voice.phase == .listening }
        check("dictate: only one chat listens", FakeMic.on == 1 && !first.dictating && second.dictating)
        voice.cancel(for: first)
        check("dictate: closing another chat doesn't stop it", voice.phase == .listening)
        voice.cancel(for: second)
        check("dictate: closing its chat does", voice.phase == .off && FakeMic.on == 0)

        toggle(first)
        pump { voice.phase == .listening }
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        pump(4) { voice.phase == .off }
        check("dictate: it goes off when the screen does", voice.phase == .off && FakeMic.on == 0)

        // Quick clicks, and a microphone that is slow to turn on.
        toggle(first)
        pump { voice.phase == .listening }
        toggle(first)
        let settling = voice.phase == .finishing
        toggle(first)
        check("dictate: a click while the last words settle turns it on again", settling && voice.phase == .starting && first.dictating)
        pump { voice.phase == .listening }
        check("dictate: then one microphone is on, not two", voice.phase == .listening && FakeMic.on == 1)
        voice.cancel(for: first)
        voice.source.microphone = { FakeMic(nil, slow: 0.3) }
        toggle(first)
        pump(0.15) { false }
        toggle(first)
        check("dictate: a click while the microphone gets ready calls it off at once", voice.phase == .off && !first.dictating)
        pump(0.6) { false }
        check("dictate: and it does not stay on afterwards", FakeMic.on == 0 && voice.phase == .off)
        toggle(first)
        pump(0.15) { false }
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        check("dictate: a screen that goes off while the microphone gets ready calls it off", voice.phase == .off && !first.dictating)
        pump(0.6) { false }
        check("dictate: and it stays off", FakeMic.on == 0 && voice.phase == .off)
        for _ in 0..<5 { toggle(first) }
        pump(2) { voice.phase == .listening }
        pump(0.6) { false }
        check("dictate: five quick clicks leave one microphone on", voice.phase == .listening && FakeMic.on == 1)
        voice.cancel(for: first)
        first.draft = "Why"
        toggle(first)
        pump(0.15) { false }
        first.draft = "Why does"
        first.draftChanged()
        pump { voice.phase == .listening }
        check("dictate: words typed while a slow microphone gets ready are kept", voice.phase == .listening && first.draft == "Why does")
        voice.cancel(for: first)
        first.draft = ""
        voice.source.microphone = { FakeMic(nil) }

        // The small box over a highlight has the button too.
        let box = AskBox()
        var sent: [String] = []
        box.onAsk = { _, question, _ in sent.append(question); return true }
        box.prepare(blankSelection, at: .zero, in: NSRect(x: 0, y: 0, width: 1000, height: 800))
        voice.source.microphone = { FakeMic(file, quiet: false) }
        box.dictate()
        pump(15) { box.model.draft.contains("integral") }
        check("dictate: spoken words go into the box over a highlight", box.model.dictating && box.model.draft.contains("integral") && FakeMic.on == 1)
        box.submit()
        check("dictate: …Return turns the microphone off first", FakeMic.on == 0 && sent.isEmpty)
        pump { !sent.isEmpty }
        check("dictate: …and then the whole question goes, once", sent == ["Why does the integral need a constant?"] && !box.isHolding && voice.phase == .off)
        voice.source.microphone = { FakeMic(nil) }
        box.prepare(blankSelection, at: .zero, in: NSRect(x: 0, y: 0, width: 1000, height: 800))
        box.dictate()
        pump { voice.phase == .listening }
        box.dismiss(.scroll)
        check("dictate: …a scroll doesn't close it while you speak", box.isHolding && voice.phase == .listening)
        box.dismiss(.click)
        check("dictate: …a click elsewhere closes it and turns the microphone off", !box.isHolding && FakeMic.on == 0 && voice.phase == .off)
        box.prepare(blankSelection, at: .zero, in: NSRect(x: 0, y: 0, width: 1000, height: 800))
        box.dictate()
        pump { voice.phase == .listening }
        box.prepare(blankSelection, at: .zero, in: NSRect(x: 0, y: 0, width: 1000, height: 800))
        check("dictate: …and so does the next highlight", FakeMic.on == 0 && voice.phase == .off && !box.model.dictating)
        box.hide()

        first.isStreaming = true
        toggle(first)
        first.draft = "typed early"
        pump { voice.phase == .listening }
        first.draftChanged()
        check("dictate: a key typed while it gets ready is kept", voice.phase == .listening && first.draft == "typed early")
        first.submit()
        check("dictate: Return during an answer turns the microphone off and keeps the words", FakeMic.on == 0 && first.draft == "typed early")
        pump(4) { voice.phase == .off }
        voice.source.quietLimit = 0.4
        toggle(first)
        pump { voice.phase == .listening }
        pump(6) { voice.phase == .off }
        check("dictate: a quiet room turns it off", voice.phase == .off && FakeMic.on == 0)
        voice.source.quietLimit = 10
        voice.source.microphone = { FakeMic(nil, atEnd: true) }
        toggle(second)
        pump { voice.phase == .listening || voice.phase == .finishing }
        pump(4) { voice.phase == .off }
        check("dictate: a microphone that stops while it turns on is not shown as listening", voice.phase == .off && FakeMic.on == 0)
        voice.source.microphone = { FakeMic(file, atEnd: true) }
        toggle(second)
        pump(10) { voice.phase == .off }
        check("dictate: an unplugged microphone keeps what was said", second.draft.contains("constant") && FakeMic.on == 0)
        check("dictate: a changed space or quote mark is no typing, a changed word is",
              Dictation.same("it's a  test ", "it’s a test") && !Dictation.same("it's a test", "it's a text") && Dictation.Source().quietLimit == 10)
        check("dictate: none of this was a problem", problems.isEmpty)
        check("dictate: the Mac's own microphone in place of Bluetooth earphones, unless the lid is closed",
              Microphone.prefersOwn(over: 0x626C_7565, lidOpen: true) && !Microphone.prefersOwn(over: 0x626C_7565, lidOpen: false)
                && !Microphone.prefersOwn(over: 0x626C_746E, lidOpen: true) && !Microphone.prefersOwn(over: 0x7573_6220, lidOpen: true))
        check("dictate: a piece of sound from the microphone arrives whole", soundPiece())
    }

    @MainActor
    static func cameraChecks(_ check: (String, Bool) -> Void) {
        defer { FakeLens.broken = nil; noRealMicOrCamera() }
        var problems: [Camera.Problem] = []
        var gone = 0
        func make() -> Camera {
            let c = Camera { problems.append($0) }
            c.onGone = { gone += 1 }
            return c
        }
        Camera.source.access = { .denied }
        let refused = make()
        refused.start()
        check("camera: without permission it says so and goes", problems == [.denied] && gone == 1 && FakeLens.on == 0)

        problems = []; gone = 0
        var answer: (@Sendable (Bool) -> Void)?
        Camera.source.access = { .notDetermined }
        Camera.source.ask = { answer = $0 }
        let early = make()
        early.start()
        early.stop()
        answer?(true)
        pump(0.2) { false }
        check("camera: a yes that comes after you closed it turns nothing on", FakeLens.on == 0 && problems.isEmpty)

        Camera.source.access = { .authorized }
        FakeLens.broken = .noCamera
        let missing = make()
        missing.start()
        pump { gone == 1 }
        check("camera: a Mac without one is told", problems == [.noCamera] && FakeLens.on == 0)
        FakeLens.broken = nil
        problems = []; gone = 0

        let camera = make()
        camera.start()
        pump { camera.phase == .live }
        check("camera: it shows, with the cameras to choose from", FakeLens.on == 1 && camera.cameras.count == 2 && camera.current == "mac" && camera.attachment == nil)
        camera.choose("phone")
        pump { camera.phase == .live }
        check("camera: another one can be chosen", camera.current == "phone" && FakeLens.on == 1)
        camera.take()
        pump { camera.phase == .taken }
        let size = camera.attachment.flatMap { NSBitmapImageRep(data: $0.images[0]) }.map { max($0.pixelsWide, $0.pixelsHigh) } ?? 0
        check("camera: the photo is a JPEG no larger than Claude looks at", camera.attachment?.images[0].starts(with: [0xFF, 0xD8]) == true && size == Int(ScreenCapture.maxEdgePixels))
        check("camera: it is off while you look at the photo", FakeLens.on == 0)
        camera.again()
        pump { camera.phase == .live }
        check("camera: “Take again” forgets the photo", camera.attachment == nil && camera.photo == nil && FakeLens.on == 1 && camera.current == "phone")

        // Return in the question box while a photo waits: it goes along.
        let model = AskModel(selection: blankSelection, footnote: "")
        model.camera = camera
        var used = 0, closed = 0
        model.onUsePhoto = { used += 1; model.camera = nil }
        model.onCloseCamera = { closed += 1; model.camera = nil }
        model.draft = "What is this?"
        model.submit()
        check("camera: a question goes without a photo you didn't take", used == 0 && closed == 1)
        model.isStreaming = false
        model.camera = camera
        model.draft = "And this?"
        FakeLens.slow = true
        camera.take()
        let before = model.turns.count
        model.submit()
        check("camera: Send waits for a photo that is on its way", camera.phase == .taking && used == 0 && closed == 1 && model.turns.count == before)
        pump { used == 1 }
        check("camera: then both go", used == 1 && closed == 1 && model.turns.count == before + 1)
        FakeLens.slow = false
        camera.stop()
        camera.stop()
        check("camera: closing it twice does no harm, and it is off", FakeLens.on == 0 && problems.isEmpty && gone == 0)

        // The time limit counts from the last time it went on; a locked screen turns it off too.
        Camera.source.longest = 0.6
        let forgotten = make()
        forgotten.start()
        pump { forgotten.phase == .live }
        forgotten.take()
        pump { forgotten.phase == .taken }
        pump(0.9) { false }
        check("camera: a photo you look at for long stays", forgotten.phase == .taken && gone == 0 && forgotten.attachment != nil)
        forgotten.again()
        pump { forgotten.phase == .live }
        pump(3) { gone == 1 }
        check("camera: “Take again” has a time limit as well", gone == 1 && FakeLens.on == 0)
        Camera.source.longest = 300
        gone = 0
        let left = make()
        left.start()
        pump { left.phase == .live }
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        pump(2) { gone == 1 }
        check("camera: it goes off when the screen does", gone == 1 && FakeLens.on == 0 && problems.isEmpty)
        for screen in [CGFloat(700), 850, 1100] {
            for size in ChatSize.allCases {
                let m = AskModel(selection: blankSelection, footnote: "")
                (m.size, m.screenHeight, m.camera) = (size, screen, camera)
                check("camera: on a \(Int(screen)) pt screen its button fits in a \(size) chat",
                      m.maxThreadHeight + CameraView.height(width: m.width, screen: screen) + 240 <= screen)
            }
        }
        check("camera: something that isn't a picture is no photo", FileAttach.photo(Data("no".utf8)) == nil)

        // The chat's own window (never shown): the camera goes off with it, and so does the microphone.
        let panel = AskPanelController(selection: blankSelection, iconFrame: .zero)
        let chat = panel.model
        chat.showsShelf = true
        panel.openCamera()
        pump { chat.camera?.phase == .live }
        check("camera: it takes the place of the Library list", chat.camera != nil && !chat.showsShelf && FakeLens.on == 1)
        chat.camera?.take()
        pump { chat.camera?.phase == .taken }
        chat.attachments = (0..<AskModel.maxAttachments).map { _ in .init(images: [], thumb: nil) }
        panel.usePhoto()
        check("camera: with no room for it the photo stays", chat.camera?.attachment != nil && chat.attachments.count == AskModel.maxAttachments)
        chat.attachments = []
        panel.usePhoto()
        check("camera: “Use photo” adds it to the question and puts the camera away", chat.camera == nil && chat.attachments.map(\.name) == ["Photo"] && FakeLens.on == 0)
        panel.openCamera()
        pump { chat.camera?.phase == .live }
        Dictation.shared.source.access = { .notDetermined }
        Dictation.shared.source.ask = { _ in }
        panel.dictate()
        check("dictate: the button in a chat's window works", chat.dictating && Dictation.shared.owner === chat)
        panel.close()
        check("camera and microphone: closing the chat turns both off", chat.camera == nil && FakeLens.on == 0 && !chat.dictating && Dictation.shared.phase == .off)

        // Without these words in Info.plist macOS stops the app at the first click.
        let info = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Info.plist"), encoding: .utf8)) ?? ""
        check("camera and microphone: Info.plist says what they are for",
              ["NSMicrophoneUsageDescription", "NSCameraUsageDescription", "NSSpeechRecognitionUsageDescription"].allSatisfy(info.contains))
    }
}
