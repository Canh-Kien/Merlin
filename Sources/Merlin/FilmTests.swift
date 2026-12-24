import AppKit

extension FeatureTests {
    static let sampleArt = #"""
        {"title":"Hot tea"}
        <svg id="cup" viewBox="0 0 800 600">
          <defs><linearGradient id="blue"><stop stop-color="#4488ff"/><stop offset="1" stop-color="#3366ee"/></linearGradient></defs>
          <g id="body"><rect x="200" y="100" width="400" height="400" fill="url(#blue)"/></g>
          <g id="tea"><rect x="250" y="150" width="300" height="60" fill="#aa5500"/></g>
          <circle cx="700" cy="300" r="40" fill="#fff"/>
        </svg>
        <svg id='drop' viewBox='0 0 100 100'><g id='d'><circle cx='50' cy='50' r='40' fill='#0ff'/></g></svg>
        {"say":"A cup.","do":[{"show":"picture","id":"c","svg":"cup","parts":["body"]}]}
        {"say":"With tea.","do":[{"change":"c","add":["tea"]},{"change":"c","focus":["tea"]}]}
        {"say":"Look closer.","do":[{"change":"c","focus":[],"zoom":2},{"show":"path","id":"way","points":[[0,0],[2,1]]},{"show":"picture","id":"d","svg":"drop","at":[0,0]},{"move":"d","along":"way","for":2}]}
        """#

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
        check("film: steps follow each other, `with` runs beside", film.beats[0].actions[1].start == film.beats[0].actions[0].length && film.beats[1].actions[1].start == 0 && near(film.beats[1].actions[2].start, 2 / Film.pace))
        check("film: a scene lasts at least as long as its movement", film.beats.allSatisfy { $0.length > $0.motion })
        let half = film.stage(beat: 1, at: 1 / Film.pace).first { $0.id == "sq" }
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

        // Drawn pictures.
        let cupFilm = Film(sampleArt)
        check("film: a picture stands before the scenes, with quotes and line breaks of its own", cupFilm.beats.count == 3 && cupFilm.title == "Hot tea" && Set(cupFilm.art.keys) == ["cup", "drop"] && !cupFilm.spoken.contains("svg"))
        check("film: 100 units are 1 on the stage, and nothing is larger than the stage", cupFilm.art["cup"]?.size == CGSize(width: 8, height: 6) && cupFilm.art["drop"]?.size == CGSize(width: 1, height: 1)
              && FilmArt("<svg viewBox='0 0 9000 700'></svg>").size.width == 14.8 && FilmArt("<svg viewBox='0 0 nan 0'></svg>").size.height == 7)
        let cup = { (beat: Int, t: Double) in cupFilm.stage(beat: beat, at: t).first { $0.id == "c" } }
        check("film: only the parts it names, then more, then one in the light", cup(0, 99)?.seen["body"] == 1 && cup(0, 99)?.seen["tea"] == 0 && near(cup(1, 0.5 / Film.pace)?.seen["tea"] ?? 0, 0.5)
              && cup(1, 99)?.light["tea"] == 1 && cup(1, 99)?.light["body"] == FilmThing.dim && cup(2, 99)?.light["body"] == 1 && cup(2, 99)?.zoom == 2)
        check("film: a thing runs along a path, half-way at half its length", cupFilm.stage(beat: 2, at: 99).first { $0.id == "d" }.map { near($0.at.x, 2) && near($0.at.y, 1) } == true
              && FilmThing(["show": "path", "points": [[0, 0], [2, 0], [2, 2]]], id: "p")?.point(along: 0.5) == CGPoint(x: 2, y: 0))
        check("film: a picture that is not there is no thing", Film(#"{"say":"a","do":[{"show":"picture","id":"x","svg":"none"}]}"#).stage(beat: 0, at: 9).isEmpty)
        let open = Film("<svg id=\"a\" viewBox=\"0 0 10 10\"><g id=\"x\">\n{\"say\":\"One.\"}\n{\"say\":\"Two.\"}")
        check("film: a picture that never ends does not take the scenes along", open.beats.count == 2)
        let split = FilmArt.split(cupFilm.art["cup"]!.svg)
        check("film: one layer for each part, with the shared colours in all", split.map(\.name) == ["body", "tea", ""] && split.allSatisfy { $0.svg.contains("linearGradient") && $0.svg.components(separatedBy: "display:none").count == 3 })
        check("film: a group round everything is opened", FilmArt.split("<svg viewBox='0 0 10 10'><g><g id='a'><path d='M0 0'/></g><g id='b'><path d='M0 0'/></g></g></svg>").map(\.name) == ["a", "b"])
        check("film: nothing in a picture reaches out", FilmArt.split("<svg viewBox='0 0 10 10'><script>x</script><g id='a' onclick='x'><image href='https://a.b/c.png'/></g></svg>").allSatisfy { !$0.svg.contains("https") && !$0.svg.contains("script") && !$0.svg.contains("onclick") })
        FilmShots.load(cupFilm)
        let layers = cupFilm.art["cup"]?.layers ?? []
        check("film: its layers are drawn without paper, and cut to size", layers.map(\.name) == ["body", "tea", ""] && layers[0].box.width < 0.6 && abs(layers[0].box.minX - 0.25) < 0.02 && layers[0].image.width < 900) // (half of 800 points, on a Retina screen)
        func pixel(_ beat: Int, _ t: Double, _ x: Double, _ y: Double) -> NSColor? {
            FilmShots.frame(cupFilm, beat: beat, at: t, width: 640).flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: Int((x + 8) * 40), y: Int((4.5 - y) * 40)) }
        }
        check("film: the picture stands on the dark stage where it should", (pixel(0, 99, 0, 0.6)?.blueComponent ?? 0) > 0.6 && (pixel(0, 99, -3.5, 0.6)?.brightnessComponent ?? 1) < 0.15)

        let whole = "<film>\n\(sampleArt)\n</film>\nLook again at the tea.", script = sampleArt.trimmingCharacters(in: .whitespacesAndNewlines)
        check("film: in an answer it is one piece, pictures and all", Answer.pieces(whole) == [.film(script, done: true), .text("\nLook again at the tea.")])
        check("film: while its pictures are written, no code and no picture shows", stride(from: 8, to: whole.count - 40, by: 23).allSatisfy { n in
            Answer.pieces(String(whole.prefix(n)), hidePartial: true).allSatisfy { if case .film(_, false) = $0 { return true } else { return false } }
        })
        check("film: search, cards and later questions get its words only", [Answer.plainText(whole), Drawing.withoutPictures(whole)].allSatisfy { $0.contains("With tea.") && $0.contains("Look again") && !$0.contains("<") && !$0.contains("{") })
        check("film: kept, it still has its pictures", Film(Answer.pieces(Answer.plainText(whole, keepCovers: true)).compactMap { if case .film(let s, _) = $0 { return s } else { return nil } }.first ?? "").art.count == 2)
        let quiet = MemoryDefaults()
        let art = FilmPlayer(cupFilm, store: quiet)
        art.setMuted(true)
        func settle(_ p: FilmPlayer) { let end = Date().addingTimeInterval(10); while !p.ready, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        art.play()
        settle(art)
        art.pause()
        art.unload()
        let gone = !art.ready && cupFilm.art["cup"]?.layers == nil
        art.go(to: 1)
        settle(art)
        check("player: a paused video that gave its pictures back draws them again", gone && art.ready && cupFilm.art["cup"]?.layers?.count == 3 && !art.playing)

        // The pace.
        let calm = Film(#"{"say":"It costs 3.5 pounds. Why is that?","pause":1.5,"slow":true,"do":[{"show":"dot"}]}"#).beats[0]
        let brisk = Film(#"{"say":"It costs 3.5 pounds. This is why.","do":[{"show":"dot"}]}"#).beats[0]
        check("pace: one sentence after the other, and 3.5 stays whole", calm.sentences.map(\.text) == ["It costs 3.5 pounds.", "Why is that?"] && calm.sentences[0].start == Film.lead(calm.actions) && calm.sentences[1].start > 1.1)
        check("pace: a question gets time to think, but nobody waits long", calm.rest > brisk.rest + 0.6 && calm.rest < 1.2 && calm.length > brisk.length + 0.8)
        let chain = Film("{\"say\":\"The angle at the edge is half of it.\"}\n{\"say\":\"So the middle is double.\"}\n{\"say\":\"Look at the other side of the circle now, where the same thing happens again.\"}\n{\"say\":\"Done.\"}").beats
        check("pace: a scene that goes on with the thought comes sooner, and the breaths differ", chain[0].flows && !chain[1].flows && !chain[2].flows && chain[0].rest == 0.22 && chain[2].rest > chain[1].rest && chain[2].rest < 0.42)
        let busy = Film(#"{"say":"Look.","do":[{"show":"dot","for":6}]}"#).beats[0]
        check("pace: pictures that need longer than the words go faster, never more than half as fast again", busy.hurry(1) == 1.5 && busy.hurry(4) > 1 && busy.hurry(4) < 1.5 && busy.hurry(9) == 1)

        // In an answer.
        let answer = "<film>\n\(sampleFilm)\n</film>\nLook again at the square."
        check("film: an answer has it as its own piece", Answer.pieces(answer) == [.film(sampleFilm.trimmingCharacters(in: .whitespacesAndNewlines), done: true), .text("\nLook again at the square.")])
        check("film: while it is written, no code shows", Answer.pieces(String(answer.prefix(300)), hidePartial: true).allSatisfy { if case .film(_, false) = $0 { return true } else { return false } })
        let plain = Answer.plainText(answer)
        check("film: copied text is what the voice says", plain.contains("**Video: Areas grow**") && plain.contains("Now it grows.") && !plain.contains("{") && plain.hasSuffix("Look again at the square."))
        check("film: a kept note still plays", Answer.isLive(Answer.plainText(answer, keepCovers: true)))

        // The player's clock, without a voice.
        let store = MemoryDefaults()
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
        check("film: a change of the axes, the span or the dashes is seen", (0..<3).allSatisfy { i in zoom.stage(beat: 1, at: (Double(i) + 0.01) / Film.pace) != zoom.stage(beat: 1, at: (Double(i) + 1) / Film.pace) })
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
        narratorChecks(check)
    }

    /// The lively voice, with a stand-in for the program that makes it: a small shell script, no model and no sound.
    @MainActor
    private static func narratorChecks(_ check: (String, Bool) -> Void) {
        let files = FileManager.default, home = files.temporaryDirectory.appendingPathComponent("merlin-voice-\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: home) }
        func voice(_ name: String, _ program: String) -> Narrator? {
            let at = home.appendingPathComponent(name, isDirectory: true), bin = at.appendingPathComponent("env/bin", isDirectory: true)
            try? files.createDirectory(at: bin, withIntermediateDirectories: true)
            try? files.createDirectory(at: at.appendingPathComponent("model"), withIntermediateDirectories: true)
            try? Data("{}".utf8).write(to: at.appendingPathComponent("model/config.json"))
            files.createFile(atPath: bin.appendingPathComponent("python").path, contents: Data(("#!/bin/sh\n" + program).utf8), attributes: [.posixPermissions: 0o755])
            return Narrator(home: at, sounds: at.appendingPathComponent("sounds", isDirectory: true))
        }
        func wait(_ seconds: Double = 10, _ done: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            return done()
        }
        // One second of silence, 24000 a second.
        try? files.createDirectory(at: home, withIntermediateDirectories: true)
        var wav = Data("RIFF".utf8)
        func add(_ n: Int, _ bytes: Int) { for i in 0..<bytes { wav.append(UInt8(n >> (8 * i) & 255)) } }
        add(36 + 48000, 4); wav += Data("WAVEfmt ".utf8); add(16, 4); add(1, 2); add(1, 2); add(24000, 4); add(48000, 4); add(2, 2); add(16, 2)
        wav += Data("data".utf8); add(48000, 4); wav += Data(count: 48000)
        let second = home.appendingPathComponent("second.wav")
        try? wav.write(to: second)
        let copies = #"while read -r job; do out=$(printf '%s' "$job" | sed 's/.*"out":"\([^"]*\)".*/\1/; s/\\//g'); cp "\#(second.path)" "$out"; basename "$out"; done"#

        let film = Film(#"""
        {"say":"This is the first scene of the film. It has two sentences!"}
        {"say":"And this is the second scene.","slow":true}
        """#)
        check("voice: while the script is written, only whole lines count", Film.lines("{\"title\":\"T\"}\n{\"say\":\"One.\"}\n{\"say\":\"Tw", done: false).map(\.say) == ["One."] && Film.lines("{\"say\":\"One.\"}\n{\"say\":\"Two.\"}", done: true).count == 2)
        let quick = film.beats[0], length = Double(quick.say.count) / 16
        check("voice: a scene that was said slowly goes a little faster, never much", FilmPlayer.rate(quick, seconds: length) == 1.05 && FilmPlayer.rate(quick, seconds: length * 1.1) > 1.05 && FilmPlayer.rate(quick, seconds: length * 9) < 1.13 && FilmPlayer.rate(quick, seconds: length / 9) > 0.98)
        check("voice: letters said one by one are read together", FilmCaption.shown("Angle A O B, not O A or a P. A and B?") == "Angle AOB, not OA or a P. A and B?")
        check("voice: English only, for now", Narrator.speaks(film.spoken) && !Narrator.speaks("Das Herz hat zwei Seiten und schlägt jeden Tag sehr oft."))
        check("voice: a Mac without it has none", Narrator(home: home.appendingPathComponent("nothing"), sounds: home.appendingPathComponent("x")) == nil && Narrator.shared == nil)

        guard let good = voice("good", copies) else { return check("voice: the stand-in is there", false) }
        let store = MemoryDefaults(), player = FilmPlayer(film, store: store, narrator: good)
        player.volume = 0
        player.play()
        check("voice: the clock waits until the sounds are made", player.waiting?.made == 0 && player.waiting?.of == 2 && player.time == 0)
        check("voice: then the scene plays", wait { player.waiting == nil } && good.made.count == 2)
        player.pause() // from here on the test moves the clock
        let one = 1 / Double(FilmPlayer.rate(film.beats[0], seconds: 1))
        player.play()
        player.advance(0.1 + one * 0.3)
        let early = player.line
        player.advance(one * 0.5)
        check("voice: each sentence has its caption", early == film.beats[0].sentences[0].text && player.line == film.beats[0].sentences[1].text)
        check("voice: a scene is as long as its sound and a short rest", player.beat == 0)
        player.advance(one * 0.3 + film.beats[0].rest + 0.1)
        check("voice: …and then comes the next, without a wait", player.beat == 1 && player.waiting == nil)
        player.advance(1 / Double(FilmPlayer.rate(film.beats[1], seconds: 1)) + film.beats[1].rest + 0.4)
        let over = player.ended
        player.play()
        check("voice: played again, it begins with the first scene's sound", over && player.beat == 0 && player.line == film.beats[0].sentences[0].text && player.playing)
        player.pause()
        player.setSpeaker("ryan")
        check("voice: another voice is remembered, and is another sound", store.string(forKey: "filmVoice") == "ryan" && good.sound(Narrator.Line(film.beats[0], voice: "ryan")) == nil && good.sound(Narrator.Line(film.beats[0], voice: "aiden")) != nil)
        player.setMuted(true)
        player.play()
        check("voice: without sound nothing waits", player.waiting == nil && player.playing)
        player.pause()

        guard let bad = voice("bad", "exit 1") else { return }
        let other = FilmPlayer(film, store: MemoryDefaults(), narrator: bad)
        other.volume = 0
        other.play()
        check("voice: when it fails the Mac's own voice speaks", wait { other.waiting == nil } && bad.failed && other.playing)
        other.pause()
    }
}
