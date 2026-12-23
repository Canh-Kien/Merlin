import AppKit

extension FeatureTests {
    static let sampleFilm = #"""
        {"title":"Areas grow"}
        {"say":"A square with side x has the area x squared.","do":[{"show":"rect","id":"sq","at":[-3,0.4],"w":3,"h":3,"fill":0.3,"color":"blue"},{"show":"math","id":"m","tex":"\frac{x^2}{1} \times 1","at":[-3,0.4]}]}
        {"say":"Now it grows.","do":[{"change":"sq","w":4,"h":4,"for":2},{"flash":"m","with":true},{"hide":["m"]}]}
        {"say":"The graph shows it.","do":[{"hide":"all"},{"show":"axes","id":"ax","at":[0,0.5],"w":8,"h":5,"x":[0,4,1],"y":[0,16,4],"xlabel":"Side","ylabel":"Area"},{"show":"plot","id":"f","on":"ax","y":"x^2","color":"blue"},{"show":"dot","id":"d","at":[-4,-2],"color":"yellow"},{"move":"d","along":"f","x":[0,4],"for":4}]}
        """#

    /// Explainer videos: formulas, reading a script (also a damaged one), what is on the stage at each moment, and the player's clock.
    @MainActor
    static func filmChecks(_ check: (String, Bool) -> Void) {
        func value(_ s: String, _ x: Double) -> Double { FilmFormula(s)?(x) ?? .nan }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
        check("formula: order, powers and signs", near(value("2 + 3*x^2", 2), 14) && near(value("-x^2", 3), -9) && near(value("2^3^2", 0), 512) && near(value("8/4/2", 0), 1) && near(value("2^-1", 0), 0.5))
        check("formula: 2x, 3(x+1) and (x+1)(x-1)", near(value("y = 2x + 1", 3), 7) && near(value("3(x+1)", 1), 6) && near(value("(x+1)(x-1)", 3), 8) && near(value("2sin(x)", .pi / 2), 2))
        check("formula: functions and constants", near(value("exp(0) + cos(pi) + sqrt(x) + ln(e)", 4), 3) && near(value("0.5*abs(-x)", 4), 2))
        check("formula: anything else is refused", ["", "x +", "import os", "sin x", "2..3", "foo(x)", "x;1", "(x", String(repeating: "(", count: 200)].allSatisfy { FilmFormula($0) == nil })
        check("formula: no value is no crash", !value("1/x", 0).isFinite && value("sqrt(x)", -1).isNaN)

        let film = Film(sampleFilm)
        check("film: title and scenes", film.title == "Areas grow" && film.beats.count == 3 && film.beats[1].say == "Now it grows.")
        let first = film.stage(beat: 0, at: 99)
        check("film: LaTeX with single backslashes is read", first.last?.words == #"\frac{x^2}{1} \times 1"#)
        check("film: …and with double ones", (Film.object(#"{"tex":"\\frac{1}{2} \\times x"}"#)?["tex"] as? String) == #"\frac{1}{2} \times x"#)
        check("film: steps follow each other, `with` runs beside", film.beats[0].actions[1].start == film.beats[0].actions[0].length && film.beats[1].actions[1].start == 0 && film.beats[1].actions[2].start == 2)
        check("film: a scene lasts at least as long as its movement", film.beats.allSatisfy { $0.length > $0.motion })
        let half = film.stage(beat: 1, at: 1).first { $0.id == "sq" }
        check("film: half-way through a change it is half-way", half.map { near($0.width, 3.5) } == true)
        check("film: what is hidden is gone", film.stage(beat: 1, at: 99).map(\.id) == ["sq"] && film.starts[2].map(\.id) == ["sq"])
        let last = film.stage(beat: 2, at: 99)
        check("film: a dot runs along its curve to the end", last.first { $0.id == "d" }.map { near($0.at.x, 4) && near($0.at.y, 3) } == true)
        let still = film.stage(beat: 1, at: 1, still: true)
        check("film: with Reduce Motion nothing travels", still.first { $0.id == "sq" }?.width == 4)

        let damaged = Film("Here it is:\n{\"title\":\"T\"}\n{\"say\":\"One.\",\"do\":[{\"show\":\"plot\",\"id\":\"p\",\"on\":\"none\",\"y\":\"rm -rf\"},{\"show\":\"dot\",\"at\":[1]},{\"move\":\"ghost\",\"to\":[1,1]},{\"show\":\"line\",\"from\":[1,1],\"to\":[1,1]}]}\n{\"say\":\"Two\"\n{\"say\":\"Three.\"}")
        check("film: a damaged line is left out, the rest plays", damaged.beats.map(\.say) == ["One.", "Three."] && damaged.stage(beat: 0, at: 9).map(\.kind) == [.dot])
        let wild = Film(#"{"say":"x","do":[{"show":"circle","r":1e300,"at":[1e9,2]},{"show":"text","text":"a","size":-4,"for":-3},{"show":"axes","id":"a","x":[1,1],"y":[0,0]},{"show":"plot","on":"a","y":"1/x"}]}"#)
        check("film: wild numbers stay in bounds and can be drawn", wild.beats.count == 1 && wild.stage(beat: 0, at: 9).allSatisfy { $0.radius <= 12 && $0.size >= 0.2 } && FilmShots.frame(wild, beat: 0, at: 9) != nil)
        check("film: nothing to read gives no scene", Film("sorry").beats.isEmpty && Film("").stage(beat: 0, at: 0).isEmpty)

        // In an answer.
        let answer = "<film>\n\(sampleFilm)\n</film>\nLook again at the square."
        check("film: an answer has it as its own piece", Answer.pieces(answer) == [.film(sampleFilm.trimmingCharacters(in: .whitespacesAndNewlines), done: true), .text("\nLook again at the square.")])
        check("film: while it is written, no code shows", Answer.pieces(String(answer.prefix(300)), hidePartial: true).allSatisfy { if case .film(_, false) = $0 { return true } else { return false } })
        let plain = Answer.plainText(answer)
        check("film: copied text is what the voice says", plain.contains("**Video: Areas grow**") && plain.contains("Now it grows.") && !plain.contains("{") && plain.hasSuffix("Look again at the square."))
        check("film: a kept note still plays", Answer.isLive(Answer.plainText(answer, keepCovers: true)))

        // The player's clock, without a voice.
        let suite = "merlin.film.test.\(UUID().uuidString)", store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let player = FilmPlayer(film, store: store)
        player.setMuted(true)
        check("player: nothing plays by itself", !player.playing && !player.started && player.share(0) == 0)
        player.play()
        player.advance(film.beats[0].length + 0.01)
        check("player: one scene after the other", player.beat == 1 && player.time == 0 && player.share(0) == 1)
        player.pause()
        player.advance(5)
        check("player: paused is paused", player.time == 0 && player.beat == 1)
        player.go(to: 2)
        player.play()
        player.advance(film.beats[2].length + 0.01)
        check("player: it stops at the end", !player.playing && player.ended && player.share(2) == 1)
        player.play()
        check("player: and starts again from the beginning", player.beat == 0 && player.playing)
        let other = FilmPlayer(film, store: store)
        other.play()
        check("player: only one plays at a time, and the voice stays off", !player.playing && other.playing && other.muted)
        let chat = NSWindow(), elsewhere = NSWindow()
        other.home = chat
        FilmPlayer.pause(in: elsewhere)
        check("player: another window that goes away does not stop it", other.playing && FilmPlayer.isWatched(in: chat) && !FilmPlayer.isWatched(in: elsewhere))
        FilmPlayer.pause(in: chat)
        check("player: it stops when its own chat goes", !other.playing && !FilmPlayer.isWatched(in: chat))
        // The voice was turned off and on in the middle: the scene keeps its full time.
        let talk = FilmPlayer(Film(#"{"say":"This sentence has rather many words, so it takes much longer to say than the dot takes to show.","do":[{"show":"dot"}]}"#), store: store)
        talk.setMuted(true)
        talk.play()
        talk.advance(1.2)
        talk.setMuted(false)
        talk.advance(0.01)
        check("player: the voice back on in mid-scene does not cut it short", talk.playing && !talk.ended)
        talk.setMuted(true)
        talk.pause()

        // What a review found.
        let zoom = Film(#"""
        {"say":"a","do":[{"show":"axes","id":"ax","x":[0,10,1],"y":[0,10,1]},{"show":"plot","id":"p","on":"ax","y":"x"}]}
        {"say":"b","do":[{"change":"ax","x":[0,20,2]},{"change":"p","x":[0,5]},{"change":"p","dashed":true}]}
        """#)
        check("film: a change of the axes, the span or the dashes is seen", (0..<3).allSatisfy { i in zoom.stage(beat: 1, at: Double(i) + 0.01) != zoom.stage(beat: 1, at: Double(i) + 1) })
        let tan = FilmStage.runs(from: 0, to: 10, steps: 240, bottom: -5, top: 5) { Foundation.tan($0) }
        check("film: tan x is not joined across its poles", tan.count == 4 && tan.allSatisfy { r in zip(r, r.dropFirst()).allSatisfy { $1.y > $0.y - 0.001 } })
        let steep = FilmStage.runs(from: 0, to: 10, steps: 240, bottom: -1, top: 1) { 1000 * ($0 - 5.01) }
        let step = FilmStage.runs(from: 0, to: 10, steps: 240, bottom: 0, top: 10) { $0 < 5.01 ? 0 : 9 }
        check("film: a steep line and a step stay whole", steep.count == 1 && step.count == 1)
        let gap = FilmStage.runs(from: -2, to: 2, steps: 240, bottom: 0, top: 2) { ($0 * $0 - 1).squareRoot() }
        let far = FilmStage.runs(from: 0, to: 9, steps: 90, bottom: 0, top: 1) { exp($0) }
        check("film: a gap makes two pieces, and far values stay near the picture", gap.count == 2 && far.count == 1 && far[0].allSatisfy { $0.y <= 2 })
        let chinese = Film(#"{"say":"导数告诉我们曲线在每一点上有多陡，这个数字就是切线的斜率，也就是变化的速度。"}"#)
        check("film: a sentence without spaces gets time to be read", chinese.length > 5 && chinese.length < 20)
        let loose = Film.object(#"{"text":"$\pi r^2$ \times 2","xlabel":"\theta","title":"\\alpha","say":"a\nb \"c\" \u00e9 50\% \{"}"#)
        check("film: LaTeX in plain words does not lose the scene", loose?["text"] as? String == #"$\pi r^2$ \times 2"# && loose?["xlabel"] as? String == #"\theta"#
              && loose?["title"] as? String == #"\alpha"# && loose?["say"] as? String == "a\nb \"c\" é 50\\% \\{")
        check("film: a command without dollar signs reads as its sign", FilmStage.plain(#"\theta in $\pi$ and \tan x"#) == "θ in π and tan x")
        let many = (0..<20).map { #"{"show":"plot","id":"p\#($0)","on":"a","y":"1000*sin(1000x)","dashed":true}"# }.joined(separator: ",")
        let heavy = Film(#"{"say":"x","do":[{"show":"axes","id":"a"},"# + many + "]}")
        let begin = Date(), drawn = FilmShots.frame(heavy, beat: 0, at: 99) != nil, took = Date().timeIntervalSince(begin)
        check("film: a script that asks for far too much is still drawn quickly (\(Int(took * 1000)) ms)", drawn && took < 1)
    }
}
