import AppKit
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
