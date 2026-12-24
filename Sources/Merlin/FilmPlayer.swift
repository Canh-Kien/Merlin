import AppKit
import AVFoundation
import SwiftUI

/// Plays one explainer video: the clock, the voice, and where it is. Nothing plays until you click.
@MainActor
final class FilmPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    let film: Film
    @Published private(set) var beat = 0
    /// Seconds into this beat.
    @Published private(set) var time: Double = 0
    @Published private(set) var playing = false
    /// It has been started, so the title page is gone.
    @Published private(set) var started = false
    @Published private(set) var muted: Bool
    @Published private(set) var captions: Bool

    private var timer: Timer?
    private var last = Date()
    private var voice: AVSpeechSynthesizer?
    /// The sentence being said now. Nil: it is finished, or there is none.
    private var saying: AVSpeechUtterance?
    /// The voice said this beat's sentence to its end. (Not so when it was turned off, or on again, in the middle.)
    private var said = false
    /// When it was said to its end.
    private var spoken = 0.0
    /// The lively voice of this scene (`Narrator`), and whether it has begun.
    private var clip: AVAudioPlayer?
    private var clipBegan = false
    /// The pictures of this scene go this much faster, to be done with the words.
    private var hurry = 1.0
    /// Its sounds are being made: the clock waits. How many of the film's scenes are there.
    @Published private(set) var waiting: (made: Int, of: Int)?
    private var waited = 0.0
    private var again = false
    /// Which voice speaks: one of `Narrator.voices`, or the Mac's own.
    @Published private(set) var speaker: String
    /// The lively voice did not come in time, or could not be made: the Mac's own voice speaks the rest of this film.
    private var plain = false
    private let narrator: Narrator?
    /// The sentences of this scene, as the voice has them, and the one it is at.
    private var queue: [ObjectIdentifier] = []
    @Published private var sentence: Int?
    /// Its pictures are drawn. The clock waits for them.
    @Published private(set) var ready: Bool
    /// The last few with drawn pictures: the pictures take memory.
    private static var loaded: [FilmPlayer] = []
    private let store: UserDefaults
    /// The window it was started in: a chat or the Library.
    weak var home: NSWindow?
    /// 0 in the test run, which must make no sound.
    var volume: Float = 1
    /// Only one plays at a time.
    private static weak var current: FilmPlayer?

    init(_ film: Film, store: UserDefaults = .standard, narrator: Narrator? = nil) {
        self.film = film
        self.narrator = Narrator.speaks(film.spoken) ? narrator ?? .shared : nil
        speaker = Self.speaker(store)
        ready = film.art.isEmpty
        self.store = store
        muted = store.bool(forKey: "filmMuted")
        captions = store.object(forKey: "filmCaptions") as? Bool ?? true
    }

    deinit { timer?.invalidate() }

    /// The voice you picked last, or the usual one.
    static func speaker(_ store: UserDefaults = .standard) -> String {
        let name = store.string(forKey: "filmVoice")
        return name == Narrator.mac ? Narrator.mac : Narrator.voices.first { $0.0 == name }?.0 ?? Narrator.voices[0].0
    }
    /// There is a choice of voices for this film.
    var hasVoices: Bool { narrator != nil }

    func setSpeaker(_ name: String) {
        guard name != speaker else { return }
        store.set(name, forKey: "filmVoice")
        (speaker, plain) = (name, false)
        hush()
        if started, !ended { go(to: beat) } // this scene again, in the new voice
    }

    /// The lively voice speaks this film.
    private var lively: Narrator? { muted || plain || speaker == Narrator.mac || Motion.still || AskPanelController.demoMode ? nil : narrator }
    private func lines(from i: Int) -> [Narrator.Line] { film.beats[i...].filter { !$0.say.isEmpty }.map { Narrator.Line($0, voice: speaker) } }

    var ended: Bool { started && !playing && beat == film.beats.count - 1 && time >= (film.beats.last?.length ?? 0) }
    /// The sentence for the captions: the one being said, or without a voice the one it would be at.
    var line: String {
        guard film.beats.indices.contains(beat) else { return "" }
        let all = film.beats[beat].sentences
        if let clip { // one sound for the whole scene: each sentence has its share of it, by its length
            let letters = Double(max(all.reduce(0) { $0 + $1.text.count }, 1))
            var gone = 0.0
            for s in all {
                gone += Double(s.text.count) / letters * Self.length(of: clip)
                if time / hurry < Film.lead(film.beats[beat].actions) + gone { return s.text }
            }
            return all.last?.text ?? ""
        }
        let at = sentence ?? all.lastIndex { $0.start <= time } ?? 0
        return all.indices.contains(at) ? all[at].text : ""
    }


    /// How full the bar of beat `i` is.
    func share(_ i: Int) -> Double {
        guard started, i <= beat else { return 0 }
        return i < beat ? 1 : min(time / film.beats[i].length, 1)
    }

    func toggle() { playing ? pause() : play() }

    func play() {
        guard !film.beats.isEmpty, !playing else { return }
        if Self.current !== self { Self.current?.pause() }
        Self.current = self
        if let app = NSApp, let w = app.currentEvent?.window ?? app.keyWindow, // (no app in a test without windows)
           !(w is FilmWindow) { home = w }
        if ended || !started { (beat, time, started, clip) = (0, 0, true, nil) }
        playing = true
        last = Date()
        if !ready { load() }
        if let clip { if clipBegan { clip.play() } }
        else if let voice, voice.isPaused, saying != nil, !muted { voice.continueSpeaking() } else if time < 0.05, ready { say() }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Draws the pictures (well under a second), then begins.
    private func load() {
        Self.loaded.removeAll { $0 === self }
        Self.loaded.append(self)
        if Self.loaded.count > 2 { Self.loaded.removeFirst().unload() }
        Task {
            for art in film.art.values { await art.load() }
            guard !ready else { return }
            ready = true
            last = Date()
            if playing, time < 0.05, saying == nil, clip == nil { say() }
        }
    }

    /// Gives the memory of its pictures back. They are drawn again as soon as it is used.
    func unload() {
        guard !playing else { return }
        film.art.values.forEach { $0.unload() }
        ready = false
    }

    func pause() {
        guard playing else { return }
        playing = false
        timer?.invalidate()
        timer = nil
        voice?.pauseSpeaking(at: .immediate)
        clip?.pause()
    }

    /// This window goes away: the film that was started in it stops. Films in other windows play on.
    static func pause(in window: NSWindow) {
        if let current, current.home == nil || current.home === window { current.pause() }
    }

    /// Whatever film plays, in any window.
    static func pauseAny() { current?.pause() }

    /// Someone watches a film that was started in this window (there, or on the full screen).
    static func isWatched(in window: NSWindow) -> Bool {
        guard let current, current.home === window else { return false }
        return current.playing || FilmWindow.isShowing(current)
    }

    func go(to i: Int) {
        guard film.beats.indices.contains(i) else { return }
        hush()
        (beat, time, started) = (i, 0, true)
        if !ready { load() } else if playing { say() }
    }

    /// For pictures: this many seconds into the scene.
    func jump(to t: Double) { time = t }

    func setMuted(_ on: Bool) {
        muted = on
        store.set(on, forKey: "filmMuted")
        if on { hush() } // the voice comes back with the next sentence
    }

    func setCaptions(_ on: Bool) {
        captions = on
        store.set(on, forKey: "filmCaptions")
    }

    private func tick() {
        let now = Date()
        advance(min(now.timeIntervalSince(last), 0.1))
        last = now
    }

    /// Moves the clock. A beat ends when its movement is over and its sentence is said.
    func advance(_ seconds: Double) {
        guard playing, ready else { return }
        if waiting != nil {
            waited += seconds
            say()
            return
        }
        let b = film.beats[beat]
        time += seconds * hurry
        if let clip {
            let lead = Film.lead(b.actions)
            if !clipBegan, time / hurry >= lead { clipBegan = true; clip.play() }
            guard time >= max(b.motion + Film.still, (lead + Self.length(of: clip) + b.rest) * hurry) else { return }
            return next()
        }
        if saying != nil, time > b.length * 2.5 + 6 { hush() } // the voice never said that it is done: go on without it
        guard saying == nil, time >= (said ? max(b.motion + Film.still, spoken + b.rest) : b.length) else { return }
        next()
    }

    private func next() {
        if beat + 1 < film.beats.count {
            (beat, time) = (beat + 1, 0)
            say()
        } else {
            time = max(time, film.beats[beat].length)
            pause()
        }
    }

    // MARK: The voice (this Mac's own; nothing is sent)

    private func say() {
        let b = film.beats[beat], words = b.say
        (said, sentence, queue) = (false, nil, [])
        (clip, clipBegan, hurry) = (nil, false, 1)
        if let lively, !words.isEmpty {
            if hold(lively) { return }
            if let url = lively.sound(Narrator.Line(b, voice: speaker)), let sound = try? AVAudioPlayer(contentsOf: url) {
                sound.enableRate = true
                sound.rate = Self.rate(b, seconds: sound.duration)
                sound.volume = volume
                sound.prepareToPlay()
                clip = sound
                hurry = b.hurry(Film.lead(b.actions) + Self.length(of: sound))
                return
            }
            plain = true // no sound for it, or a broken file
        }
        waiting = nil
        guard !muted, !words.isEmpty, !Motion.still, !AskPanelController.demoMode else { return }
        let voice = voice ?? {
            let v = AVSpeechSynthesizer()
            v.delegate = self
            self.voice = v
            return v
        }()
        let speaker = Self.best(for: words) // one for the whole scene
        for (i, part) in b.sentences.enumerated() {
            let utterance = Self.utterance(part.text, speaker, slow: b.slow)
            utterance.volume = volume
            utterance.preUtteranceDelay = i == 0 ? Film.lead(b.actions) : Film.breath
            queue.append(ObjectIdentifier(utterance))
            saying = utterance // the last one ends it
            voice.speak(utterance)
        }
    }

    /// Waits for the lively voice: this scene's sound must be there, and enough of the next ones that it does not stop again. True: not yet.
    private func hold(_ narrator: Narrator) -> Bool {
        let lines = lines(from: beat)
        let there = lines.prefix { narrator.sound($0) != nil }.count
        if waiting == nil { (waited, again) = (0, false); if there < lines.count { narrator.prepare(lines) } }
        // Four scenes are made at a time, somewhat faster than they are said.
        let enough = waiting == nil && beat > 0 && time == 0 && playing && there > 0 ? 1 : min(lines.count, 4)
        if there >= enough { waiting = nil; return false }
        if narrator.failed, !again { again = true; narrator.prepare(lines) } // once more
        if narrator.failed || waited > 90 { (waiting, plain) = (nil, true); return false }
        let all = self.lines(from: 0)
        let now = (made: all.filter { narrator.sound($0) != nil }.count, of: all.count)
        if waiting.map({ $0 != now }) ?? true { waiting = now }
        return true
    }

    /// The model speaks clearly but not fast; this makes it quicker, at the same pitch. A scene that it said slowly gets a little more, and
    /// a quick one a little less, so the speed stays even.
    static func rate(_ b: Film.Beat, seconds: Double) -> Float {
        let even = min(max((16 / (Double(b.say.count) / max(seconds, 0.1))).squareRoot(), 0.94), 1.07)
        return Float((b.slow ? 1 : 1.05) * even)
    }
    private static func length(of clip: AVAudioPlayer) -> Double { clip.duration / Double(clip.rate) }

    static func utterance(_ text: String, _ voice: AVSpeechSynthesisVoice?, slow: Bool) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.95 : 1.02)
        return u
    }

    private func hush() {
        saying = nil
        said = false
        (sentence, queue) = (nil, [])
        clip?.stop()
        (clip, clipBegan, hurry, waiting) = (nil, false, 1, nil)
        voice?.stopSpeaking(at: .immediate)
    }

    /// The best voice on this Mac for the language of the words.
    static func best(for words: String) -> AVSpeechSynthesisVoice? {
        let language = NSLinguisticTagger.dominantLanguage(for: words) ?? "en"
        let mine = AVSpeechSynthesisVoice.currentLanguageCode()
        let fits = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice) }
        let usual = AVSpeechSynthesisVoice(language: mine.hasPrefix(language) ? mine : fits.first?.language ?? language)
        // A downloaded better voice wins; the older robot voices never do.
        return fits.filter { $0.quality != .default }.max { ($0.quality.rawValue, $0.language == mine ? 1 : 0) < ($1.quality.rawValue, $1.language == mine ? 1 : 0) } ?? usual
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if let s = self.saying, ObjectIdentifier(s) == id { (self.saying, self.said, self.spoken) = (nil, true, self.time) } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if let i = self.queue.firstIndex(of: id) { self.sentence = i } }
    }
}

// MARK: - In a chat

/// An explainer video in an answer: a title page with a play button, then the video with its controls.
struct FilmCard: View {
    let script: String
    let done: Bool

    private var scenes: Int { script.components(separatedBy: "\"say\"").count - 1 }

    var body: some View {
        // The voice is made while Claude still writes, so it is there when you press play.
        card.onChange(of: done ? -1 : scenes) { was, now in if was != -1, was != now { prepare() } }
    }

    private func prepare() {
        guard let narrator = Narrator.shared, FilmPlayer.speaker() != Narrator.mac, !UserDefaults.standard.bool(forKey: "filmMuted") else { return }
        let beats = Film.lines(script, done: done)
        guard Narrator.speaks(beats.map(\.say).joined(separator: " ")) else { return }
        narrator.prepare(beats.map { Narrator.Line($0, voice: FilmPlayer.speaker()) })
    }

    @ViewBuilder private var card: some View {
        if done {
            let film = FilmCache.film(script)
            if film.beats.isEmpty {
                Text("This video could not be read. Ask for it again.").font(.geist(13)).foregroundStyle(Theme.inkSecondary.color)
            } else {
                FilmView(player: FilmCache.player(script))
            }
        } else {
            ZStack {
                FilmStage.ground
                ShimmerText(text: scenes == 0 ? (script.contains("<svg") ? "Drawing the picture…" : "Planning the video…") : "Making scene \(scenes)…")
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(maxWidth: FilmView.widest)
        }
    }
}

/// The films read lately, with their players: a chat that is drawn again goes on where it was.
@MainActor
enum FilmCache {
    private static var players: [(script: String, player: FilmPlayer)] = []

    static func film(_ script: String) -> Film { player(script).film }

    static func player(_ script: String) -> FilmPlayer {
        if let hit = players.first(where: { $0.script == script }) { return hit.player }
        let new = FilmPlayer(Film(script))
        players.append((script, new))
        if players.count > 6 { players.removeFirst().player.pause() }
        return new
    }
}

struct FilmView: View {
    @ObservedObject var player: FilmPlayer
    static let widest: CGFloat = 720

    var body: some View {
        VStack(spacing: 8) {
            FilmPicture(player: player)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
            FilmControls(player: player, full: false) { FilmWindow.show(player) }
        }
        .frame(maxWidth: Self.widest)
        .onDisappear { if !FilmWindow.isShowing(player) { player.pause() } }
    }
}

/// The picture, its captions, and the title page before it starts. A click plays or pauses.
struct FilmPicture: View {
    @ObservedObject var player: FilmPlayer

    var body: some View {
        FilmStage(things: player.started ? player.film.stage(beat: player.beat, at: player.time, still: Motion.reduceMotion) : [])
            .overlay(alignment: .bottom) {
                if player.started, player.captions, !player.line.isEmpty { FilmCaption(text: player.line) }
            }
            .overlay { if !player.started { cover } else if let w = player.waiting { waiting(w.made, w.of) } }
            .contentShape(Rectangle())
            .onTapGesture { player.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Video: \(player.film.title)")
            .accessibilityValue(player.line)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { player.toggle() }
    }

    private func waiting(_ made: Int, _ of: Int) -> some View {
        ZStack {
            FilmStage.ground.opacity(0.7)
            ShimmerText(text: "Getting the voice ready… \(made) of \(of)")
        }
    }

    private var cover: some View {
        GeometryReader { g in
            let u = g.size.width / 16
            VStack(spacing: 0.7 * u) {
                Text(player.film.title.isEmpty ? "Explainer video" : FilmStage.plain(player.film.title))
                    .font(.geist(0.8 * u, .semibold)).foregroundStyle(Theme.beingMerlin.color)
                    .multilineTextAlignment(.center).lineLimit(3)
                ZStack {
                    Circle().fill(Theme.beingYou.color)
                    Image(systemName: "play.fill").font(.system(size: 0.75 * u)).foregroundStyle(FilmStage.ground).offset(x: 0.06 * u)
                }
                .frame(width: 2 * u, height: 2 * u)
                Text(FilmControls.clock(player.film.length)).font(.geist(0.42 * u)).foregroundStyle(Theme.inkSecondary.color)
            }
            .padding(.horizontal, u)
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

struct FilmCaption: View {
    let text: String

    /// The voice says points one letter at a time ("angle A O B"); to read, they stand together: "angle AOB".
    static func shown(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=\b[A-Z]) (?=[A-Z]\b(?!'))"#, with: "", options: .regularExpression)
    }

    var body: some View {
        GeometryReader { g in
            let u = g.size.width / 16
            Text(Self.shown(text)).font(.geist(max(0.36 * u, 11))).foregroundStyle(.white)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 0.3 * u).padding(.vertical, 0.14 * u)
                .background(RoundedRectangle(cornerRadius: 0.18 * u, style: .continuous).fill(.black.opacity(0.72)))
                .frame(maxWidth: 14 * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 0.22 * u)
        }
        .allowsHitTesting(false)
    }
}

/// Play, one bar for each scene, the time, the voice, the captions, and the full screen.
struct FilmControls: View {
    @ObservedObject var player: FilmPlayer
    let full: Bool
    let onFull: () -> Void

    var body: some View {
        HStack(spacing: full ? 14 : 8) {
            button(player.playing ? "pause.fill" : player.ended ? "arrow.counterclockwise" : "play.fill",
                   player.playing ? "Pause" : player.ended ? "Play again" : "Play") { player.toggle() }
            HStack(spacing: 3) {
                ForEach(player.film.beats.indices, id: \.self) { i in
                    Button { player.go(to: i) } label: {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.2))
                                Capsule().fill(Theme.beingYou.color).frame(width: g.size.width * player.share(i))
                            }
                            .frame(height: 4).frame(maxHeight: .infinity)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable(false)
                    .help(player.film.beats[i].say)
                    .accessibilityLabel("Scene \(i + 1) of \(player.film.beats.count)")
                }
            }
            .frame(height: 24)
            Text(Self.clock(player.film.length)).font(.geist(full ? 13 : 11.5)).monospacedDigit().foregroundStyle(Theme.inkSecondary.color)
            button(player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", player.muted ? "Turn the voice on" : "Turn the voice off") { player.setMuted(!player.muted) }
            if player.hasVoices { voices }
            button(player.captions ? "captions.bubble.fill" : "captions.bubble", player.captions ? "Hide the captions" : "Show the captions") { player.setCaptions(!player.captions) }
            button(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", full ? "Leave the full screen (Esc)" : "Fill the screen", action: onFull)
        }
    }

    private var voices: some View {
        Menu {
            Picker("Voice", selection: Binding(get: { player.speaker }, set: { player.setSpeaker($0) })) {
                ForEach(Narrator.voices, id: \.0) { Text($0.1).tag($0.0) }
                Divider()
                Text("Mac voice").tag(Narrator.mac)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "person.wave.2.fill").font(.system(size: full ? 15 : 12, weight: .medium)).foregroundStyle(Theme.ink.color)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: full ? 32 : 24, height: full ? 32 : 24)
        .help("Pick the voice").accessibilityLabel("Pick the voice")
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: full ? 15 : 12, weight: .medium)).foregroundStyle(Theme.ink.color)
                .frame(width: full ? 32 : 24, height: full ? 32 : 24).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).focusable(false).help(help).accessibilityLabel(help)
    }

    static func clock(_ seconds: Double) -> String { String(format: "%d:%02d", Int(seconds.rounded()) / 60, Int(seconds.rounded()) % 60) }
}

// MARK: - The full screen

/// The video over the whole screen. Space plays, the arrows go one scene back or on, Esc leaves.
@MainActor
final class FilmWindow: NSPanel {
    private static var shown: FilmWindow?
    private let player: FilmPlayer
    /// The window to give the keyboard back to.
    private weak var before: NSWindow?

    static func isShowing(_ player: FilmPlayer) -> Bool { shown?.player === player }

    static func isOpen(from window: NSWindow) -> Bool { shown.map { $0.player.home === window } ?? false }

    static func show(_ player: FilmPlayer) {
        shown?.leave()
        let from = NSApp.keyWindow
        guard let screen = from?.screen ?? NSScreen.main else { return }
        let w = FilmWindow(player, on: screen, from: from)
        shown = w
        w.makeKeyAndOrderFront(nil)
        player.play()
    }

    private init(_ player: FilmPlayer, on screen: NSScreen, from: NSWindow?) {
        self.player = player
        before = from
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver // over the chat, the Dock and the menu bar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        backgroundColor = .black
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        contentView = NSHostingView(rootView: FilmTheatre(player: player) { [weak self] in self?.leave() })
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: leave()
        case 49: player.toggle()
        case 123: player.go(to: player.time > 1.5 ? player.beat : max(player.beat - 1, 0))
        case 124: player.go(to: player.beat + 1)
        default: super.keyDown(with: event)
        }
    }

    private func leave() {
        Self.shown = nil
        orderOut(nil)
        if before?.isVisible == true { before?.makeKey() } else { player.pause() }
    }
}

private struct FilmTheatre: View {
    @ObservedObject var player: FilmPlayer
    let onLeave: () -> Void
    @State private var controls = true
    @State private var moved = Date()

    var body: some View {
        ZStack(alignment: .bottom) {
            FilmStage.ground
            FilmPicture(player: player).padding(.bottom, 56)
            FilmControls(player: player, full: true, onFull: onLeave)
                .padding(.horizontal, 24).frame(height: 56)
                .background(FilmStage.ground)
                .opacity(controls || !player.playing ? 1 : 0)
        }
        .environment(\.colorScheme, .dark)
        .onContinuousHover { phase in
            guard case .active = phase else { return }
            moved = Date()
            if !controls { withAnimation(Motion.animation(Motion.small)) { controls = true } }
        }
        .task {
            while !Task.isCancelled { // the controls go when the mouse rests
                try? await Task.sleep(for: .seconds(0.5))
                if controls, player.playing, Date().timeIntervalSince(moved) > 2.5 { withAnimation(Motion.animation(Motion.functional)) { controls = false } }
            }
        }
    }
}
