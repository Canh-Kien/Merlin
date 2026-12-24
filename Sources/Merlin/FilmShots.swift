import AppKit
import AVFoundation
import SwiftUI

/// Pictures of an explainer video, drawn without a window: to check a script by eye.
@MainActor
enum FilmShots {
    static func frame(_ film: Film, beat: Int, at t: Double, width: CGFloat = 640) -> CGImage? {
        let view = FilmStage(things: film.stage(beat: beat, at: t)).frame(width: width, height: width * 9 / 16)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return renderer.cgImage
    }

    /// Draws the film's pictures and waits for them.
    static func load(_ film: Film) {
        var done = film.art.isEmpty
        Task {
            for art in film.art.values { await art.load() }
            done = true
        }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// Each scene half-way through its movement and at its end, on one sheet, two scenes in a row.
    @discardableResult
    static func sheet(_ film: Film, to url: URL) -> Bool {
        let w: CGFloat = 480, h = w * 9 / 16, gap: CGFloat = 26
        let rows = (film.beats.count + 1) / 2
        let size = CGSize(width: w * 4 + gap * 5, height: CGFloat(rows) * (h + gap) + gap)
        guard rows > 0, let rep = NSBitmapImageRep.rgba(pixelsWide: Int(size.width), pixelsHigh: Int(size.height)), let context = NSGraphicsContext(bitmapImageRep: rep) else { return false }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSColor(white: 0.3, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        for i in film.beats.indices {
            for (half, t) in [film.beats[i].motion * 0.5, film.beats[i].length].enumerated() {
                guard let image = frame(film, beat: i, at: t, width: w) else { return false }
                let x = gap + CGFloat(i % 2 * 2 + half) * (w + gap), y = size.height - CGFloat(i / 2 + 1) * (h + gap)
                context.cgContext.draw(image, in: CGRect(x: x, y: y, width: w, height: h))
            }
        }
        return (try? rep.representation(using: .png, properties: [:])?.write(to: url)) != nil
    }

    static func run(script: String, to directory: String) -> Never {
        let out = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        MerlinFonts.register()
        let film = Film((try? String(contentsOfFile: script, encoding: .utf8)) ?? "")
        print("“\(film.title)”: \(film.beats.count) scenes, \(FilmControls.clock(film.length))")
        load(film)
        for (id, art) in film.art { print("picture \(id): \(art.size.width) x \(art.size.height), layers \((art.layers ?? []).map(\.name))") }
        if CommandLine.arguments.contains("speed"), let b = film.beats.indices.max(by: { film.starts[$0].count < film.starts[$1].count }) {
            let begin = Date()
            for k in 0..<60 { _ = frame(film, beat: b, at: film.beats[b].motion * Double(k) / 60, width: 1440) }
            print(String(format: "one frame, 1440 wide: %.1f ms", Date().timeIntervalSince(begin) * 1000 / 60))
        }
        if CommandLine.arguments.contains("movie") { movie(film, out) }
        if CommandLine.arguments.contains("play") { play(film) }
        if CommandLine.arguments.contains("window") { window(film, out) }
        for (i, beat) in film.beats.enumerated() where CommandLine.arguments.contains("large") {
            if let image = frame(film, beat: i, at: beat.length, width: 1600) {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("scene-\(i + 1).png"))
            }
        }
        let ok = sheet(film, to: out.appendingPathComponent("frames.png"))
        exit(ok ? 0 : 1)
    }

    /// The film with its voice, as frames (`frames.rgba`, 1280 x 720, 24 a second) and sound (`voice.f32`, one channel), with the
    /// player's own times. No window and no sound from the speakers. ffmpeg makes a file of the two.
    private static func movie(_ film: Film, _ out: URL) -> Never {
        let speaker = AVSpeechSynthesizer(), rate = 24.0
        var sound: [Float] = [], hertz = 22050.0, now = 0.0, frames = 0
        let path = out.appendingPathComponent("frames.rgba").path // (or a pipe that is there already: the frames are large)
        guard FileManager.default.fileExists(atPath: path) || FileManager.default.createFile(atPath: path, contents: nil),
              let file = try? FileHandle(forWritingTo: out.appendingPathComponent("frames.rgba")) else { exit(1) }
        let lines = film.beats.map { Narrator.Line($0, voice: FilmPlayer.speaker()) }
        let narrator = CommandLine.arguments.contains("macvoice") || !Narrator.speaks(film.spoken) ? nil : Narrator.shared
        if let narrator { // the lively voice: `voice.txt` says which file begins when, and how fast it goes
            narrator.prepare(lines)
            while !narrator.failed, lines.contains(where: { !$0.text.isEmpty && narrator.sound($0) == nil }) { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        var files = ""
        for (i, b) in film.beats.enumerated() {
            let voice = FilmPlayer.best(for: b.say)
            var at = Film.lead(b.actions), captions: [(String, Double)] = []
            let clip = narrator?.sound(lines[i]).flatMap { url in (try? AVAudioPlayer(contentsOf: url)).map { (url, $0.duration / Double(FilmPlayer.rate(b, seconds: $0.duration)), FilmPlayer.rate(b, seconds: $0.duration)) } }
            if let clip {
                files += "\(now + at) \(clip.2) \(clip.0.path)\n"
                for part in b.sentences {
                    captions.append((part.text, at))
                    at += clip.1 * Double(part.text.count) / Double(b.sentences.reduce(0) { $0 + $1.text.count })
                }
                at += Film.breath
            }
            for part in b.sentences where clip == nil {
                let u = FilmPlayer.utterance(part.text, voice, slow: b.slow)
                var said: [Float] = [], done = false, news = Date()
                speaker.write(u) { buffer in
                    guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { done = true; return }
                    news = Date()
                    hertz = pcm.format.sampleRate
                    if let f = pcm.floatChannelData { said += UnsafeBufferPointer(start: f[0], count: Int(pcm.frameLength)) }
                    else if let n = pcm.int16ChannelData { said += UnsafeBufferPointer(start: n[0], count: Int(pcm.frameLength)).map { Float($0) / 32768 } }
                }
                let limit = Date().addingTimeInterval(20)
                while !done, Date() < limit, said.isEmpty || Date().timeIntervalSince(news) < 0.4 { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
                captions.append((part.text, at))
                let start = Int((now + at) * hertz)
                if sound.count < start { sound += [Float](repeating: 0, count: start - sound.count) }
                sound += said
                at += Double(said.count) / hertz + Film.breath
            }
            let words = b.sentences.isEmpty ? 0 : at - Film.breath, hurry = clip == nil ? 1 : b.hurry(words)
            let length = max((b.motion + Film.still) / hurry, b.sentences.isEmpty ? 0 : words + b.rest, 1)
            while Double(frames) / rate < now + length {
                let t = Double(frames) / rate - now
                let line = captions.last { $0.1 <= t }?.0 ?? captions.first?.0 ?? ""
                let view = FilmStage(things: film.stage(beat: i, at: t * hurry)).overlay(alignment: .bottom) { if !line.isEmpty { FilmCaption(text: line) } }.frame(width: 1280, height: 720)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                guard let image = renderer.cgImage, let c = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 5120, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
                c.draw(image, in: CGRect(x: 0, y: 0, width: 1280, height: 720))
                file.write(Data(bytes: c.data!, count: 5120 * 720))
                frames += 1
            }
            now += length
            print(String(format: "scene %d: %.1f s (planned %.1f)", i + 1, length, b.length))
        }
        try? files.write(to: out.appendingPathComponent("voice.txt"), atomically: true, encoding: .utf8)
        try? sound.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: out.appendingPathComponent("voice.f32"))
        print("sound \(Int(hertz)) Hz")
        exit(0)
    }

    /// The full screen for a few seconds, without sound: its keys, and a picture of it.
    private static func window(_ film: Film, _ out: URL) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "merlin.film.play", store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        let player = FilmPlayer(film, store: store)
        player.volume = 0
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print((ok ? "ok   " : "FAIL ") + name); if !ok { failures += 1 } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func key(_ code: UInt16) {
            guard let w = NSApp.windows.first(where: { $0 is FilmWindow }), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else { return }
            w.sendEvent(e)
            wait(0.1)
        }
        FilmWindow.show(player)
        wait(1.5)
        let w = NSApp.windows.first { $0 is FilmWindow }
        check("the video fills the screen", w?.isVisible == true && w?.frame == w?.screen?.frame)
        check("it plays", player.playing && player.time > 0.5)
        key(49)
        check("Space pauses", !player.playing)
        key(124)
        check("the right arrow goes on to the next scene", player.beat == 1)
        player.jump(to: film.beats[1].length)
        wait(0.3)
        if let view = w?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("window.png"))
        }
        key(123)
        key(123)
        check("the left arrow goes back", player.beat == 0)
        key(49)
        check("Space plays again", player.playing)
        key(53)
        check("Esc closes it and stops the video", !FilmWindow.isShowing(player) && w?.isVisible == false && !player.playing)
        exit(failures == 0 ? 0 : 1)
    }

    /// Plays the first scenes with the real voice at volume 0, and says how long each took. No window.
    private static func play(_ film: Film) -> Never {
        let suite = "merlin.film.play", store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        let player = FilmPlayer(film, store: store)
        player.volume = 0
        print("voice: \(FilmPlayer.best(for: film.beats[0].say)?.identifier ?? "none")")
        player.play()
        let begin = Date()
        var beat = 0, since = Date()
        while Date().timeIntervalSince(begin) < 45, player.playing {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            if player.beat != beat {
                print(String(format: "scene %d: %.1f s (planned %.1f)", beat + 1, Date().timeIntervalSince(since), film.beats[beat].length))
                (beat, since) = (player.beat, Date())
            }
        }
        player.pause()
        exit(beat >= 2 ? 0 : 1)
    }
}
