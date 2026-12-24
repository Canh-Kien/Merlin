import AppKit
import SwiftUI

/// `Merlin --uishots <dir>`: headless pictures of the main surfaces in light and dark, for design reviews. Nothing is shown on
/// screen (no window is ever ordered in front), no Claude is called, and the library is a throwaway one with made-up chats.
///
/// What cannot be photographed headlessly (and the stand-in used here, in this harness only):
/// - NSVisualEffectView / `.regularMaterial` render blank offscreen, so each frosted surface sits on a flat colour that
///   approximates the blurred material (light 0.96 white, dark 0.20 white). The tint on top is the app's real one.
/// - The real panels' mask, shadow and rim glow are not part of the SwiftUI views, so the harness clips and strokes them.
/// - Animations never run: every picture is the first, static frame.
@MainActor
enum UIShots {
    private struct Mode {
        let name: String
        let scheme: ColorScheme
        let appearance: NSAppearance
        var dark: Bool { scheme == .dark }
    }

    private static let modes = [
        Mode(name: "light", scheme: .light, appearance: NSAppearance(named: .aqua)!),
        Mode(name: "dark", scheme: .dark, appearance: NSAppearance(named: .darkAqua)!),
    ]

    static func run(directory: String) -> Never {
        _ = NSApplication.shared
        Motion.still = true // every animation drawn at its final frame
        let out = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        // A throwaway library, set before anything touches Library.shared.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-uishots-\(UUID().uuidString)")
        Library.overrideDirectory = tmp
        defer { try? FileManager.default.removeItem(at: tmp) }
        var saved = 0
        var failed: [String] = []

        for mode in modes {
            NSApp.appearance = mode.appearance
            func save(_ name: String, _ image: CGImage?) {
                let file = out.appendingPathComponent("\(name)-\(mode.name).png")
                guard let image, (try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)) != nil else {
                    failed.append("\(name)-\(mode.name)")
                    return
                }
                saved += 1
            }
            /// SwiftUI view -> PNG, at scale 2, resolved in this mode's appearance, on a neutral desktop-ish backdrop.
            func shot<V: View>(_ name: String, margin: CGFloat = 28, hostedSize: CGSize? = nil, scrolled: CGFloat = 0, _ view: V) {
                let framed = view
                    .padding(margin)
                    .background(backdrop(mode))
                    .environment(\.colorScheme, mode.scheme)
                var image: CGImage?
                if let hostedSize {
                    var img: CGImage?
                    mode.appearance.performAsCurrentDrawingAppearance {
                        img = hosted(framed, size: CGSize(width: hostedSize.width + margin * 2, height: hostedSize.height + margin * 2), mode, scrolled: scrolled)
                    }
                    return save(name, img)
                }
                mode.appearance.performAsCurrentDrawingAppearance {
                    let renderer = ImageRenderer(content: framed)
                    renderer.scale = 2
                    image = renderer.cgImage
                }
                save(name, image)
            }

            fillLibrary() // the full-screen chat shows the Library beside it
            // A picture Claude drew: finished (drawn before the photo is taken), and still being written.
            drawNow(DrawingTests.cat)
            for (name, state, width, height) in [("chat-11a-picture", ChatState.picture, AskPanelController.width, CGFloat(560)),
                                                 ("chat-11b-drawing", .drawing, AskPanelController.width, 480), ("chat-11c-picture-wide", .picture, 1200, 860)] {
                let model = chatModel(state)
                if width > 1000 { fill(model) }
                shot(name, hostedSize: CGSize(width: width, height: height),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: width, height: height)))
            }
            // The logo: every state at the sizes the app uses, the menu bar's one-colour version and the app icon.
            if mode.dark {
                shot("beings", margin: 0, beingsSheet)
                save("logo-a-512", LogoA.tileRep(pixels: 512)?.cgImage)
            }
            // A question that failed, with some words already there; the chat with the Library open above the question.
            do {
                let model = chatModel(.answer)
                model.autoTitle = "Closures in Swift"
                model.turns[model.turns.count - 1].failure = Internet.offMessage
                model.onRetry = {}
                shot("chat-12-failed", hostedSize: CGSize(width: model.width, height: 620),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: model.width, height: 620)))
                let picking = chatModel(.empty)
                picking.showsShelf = true
                picking.learnMode = true
                shot("chat-13-library", hostedSize: CGSize(width: picking.width, height: 470),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: picking).frame(width: picking.width, height: 470)))
            }
            // The chat popup, three states.
            shot("chat-1-empty", hostedSize: CGSize(width: AskPanelController.width, height: 240), panel(mode, radius: AskPanelController.cornerRadius, AskView(model: chatModel(.empty)).frame(width: AskPanelController.width, height: 240)))
            shot("chat-2-thinking", hostedSize: CGSize(width: AskPanelController.width, height: 290), panel(mode, radius: AskPanelController.cornerRadius, AskView(model: chatModel(.thinking)).frame(width: AskPanelController.width, height: 290)))
            shot("chat-3-answer", hostedSize: CGSize(width: AskPanelController.width, height: 560), panel(mode, radius: AskPanelController.cornerRadius, AskView(model: chatModel(.answer)).frame(width: AskPanelController.width, height: 560)))
            // The header's buttons in full (star, size, close; no bookmark): the 380-wide pictures above crop their right edge.
            shot("chat-3b-header", hostedSize: CGSize(width: 640, height: 150), panel(mode, radius: AskPanelController.cornerRadius, AskView(model: chatModel(.answer)).frame(width: 640, height: 150)))

            // The highlight-type icon: a link, code, maths and a snip (chat-1-empty above is plain text).
            for (name, state) in [("chat-4-link", ChatState.link), ("chat-5-code", .code), ("chat-6-maths", .maths), ("chat-7-snip", .snip)] {
                shot(name, hostedSize: CGSize(width: AskPanelController.width, height: 240), panel(mode, radius: AskPanelController.cornerRadius, AskView(model: chatModel(state)).frame(width: AskPanelController.width, height: 240)))
            }

            // Tables (R1): Merlin's economics terms table at the normal and the wide answer width, half-streamed, with the
            // Copy table button showing, and inside a normal and a wide chat. Hosted, because a ScrollView may be inside.
            let narrow = AskPanelController.width - 32, wide = ChatSize.large.width - 32
            func tableShot(_ name: String, width: CGFloat, height: CGFloat, _ view: some View) {
                shot(name, hostedSize: CGSize(width: width + 32, height: height),
                     panel(mode, radius: AskPanelController.cornerRadius,
                           view.frame(width: width).padding(16).frame(width: width + 32, height: height, alignment: .top)))
            }
            tableShot("table-1-narrow", width: narrow, height: 760, MarkdownText(text: MarkdownTable.economicsSample))
            tableShot("table-2-wide", width: wide, height: 470, MarkdownText(text: MarkdownTable.economicsSample))
            let halfway = MarkdownTable.economicsSample.components(separatedBy: "willing")[0] + "wil"
            tableShot("table-3-streaming", width: narrow, height: 420, MarkdownText(text: halfway, streaming: true))
            if let table = MarkdownTable.blocks(MarkdownTable.economicsSample).compactMap({ if case .table(let t) = $0 { return t } else { return nil } }).first {
                tableShot("table-4-copy", width: wide, height: 450, TableCard(table: table, forceHover: true))
            }
            for (name, large) in [("table-5-chat", false), ("table-6-chat-wide", true)] {
                let model = tableChatModel(large: large)
                shot(name, hostedSize: CGSize(width: model.width, height: large ? 700 : 560),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: model.width, height: large ? 700 : 560)))
            }
            // The small size: the answer area scrolls inside.
            do {
                let model = tableChatModel(large: false)
                model.size = .small
                shot("table-8-chat-small", hostedSize: CGSize(width: model.width, height: 480),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: model.width, height: 480)))
            }
            // The study tools: one on, in each small size; practice questions; the toolbox on the full screen.
            do {
                drawNow(ToolShots.graph)
                for (name, size, tool) in [("tools-1-practice", ChatSize.regular, StudyTool.practice), ("tools-2-simplify", .regular, .simplify),
                                           ("tools-3-small", .small, .practice), ("tools-4-mark", .regular, .mark)] {
                    let model = chatModel(.empty)
                    model.size = size
                    model.pick(tool)
                    shot(name, hostedSize: CGSize(width: size.width, height: 240),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: size.width, height: 240)))
                }
                for (name, id) in [("style-1-why", "why"), ("style-2-hints", "hints")] {
                    let model = chatModel(.empty)
                    model.pickStyle(id)
                    if id == "hints" {
                        model.debugInject(question: "Solve 2x² - 7x + 3 = 0", answer: "**Hint 0:** Look at the left side: can you split it into two brackets multiplied together?")
                    }
                    shot(name, hostedSize: CGSize(width: AskPanelController.width, height: id == "hints" ? 380 : 240),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: AskPanelController.width, height: id == "hints" ? 380 : 240)))
                }
                // Your voice, and the camera above the question: looking, and the photo it took.
                FeatureTests.noRealMicOrCamera()
                Camera.source.access = { .authorized }
                let listening = chatModel(.empty)
                listening.dictating = true
                listening.draft = "Why does the integral need a"
                shot("dictate-1", hostedSize: CGSize(width: AskPanelController.width, height: 240),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: listening).frame(width: AskPanelController.width, height: 240)))
                for (name, taken) in [("camera-1-live", false), ("camera-2-taken", true)] {
                    let model = chatModel(.empty)
                    model.pick(.mark)
                    let camera = Camera { _ in }
                    camera.start()
                    FeatureTests.pump { camera.phase == .live }
                    if taken { camera.take(); FeatureTests.pump { camera.phase == .taken } }
                    model.camera = camera
                    shot(name, hostedSize: CGSize(width: AskPanelController.width, height: 640),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: AskPanelController.width, height: 640)))
                    camera.stop()
                }
                shot("tools-5-questions", hostedSize: CGSize(width: ChatSize.large.width, height: 860),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: ToolShots.practised()).frame(width: ChatSize.large.width, height: 860)))
                let filled = ToolShots.practised()
                fill(filled)
                shot("tools-6-full", hostedSize: CGSize(width: 1200, height: 860),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: filled).frame(width: 1200, height: 860)))
                // A question about a part of the answer before it.
                let about = chatModel(.empty)
                let part = "Drag grows with speed until it balances the weight, so $F = 0$."
                about.turns = [AskModel.Turn(question: "Why does it stop speeding up?", answer: part, done: true),
                               AskModel.Turn(question: AnswerPart.lead(part) + "What is drag?", answer: "Drag is the push of the air against something that moves through it.", done: true, part: part)]
                shot("part-1-quote", hostedSize: CGSize(width: AskPanelController.width, height: 420),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: about).frame(width: AskPanelController.width, height: 420)))
                // An explainer video: its title page, playing, and still being written.
                for (name, answer, start) in [("film-1-title", "<film>\n\(FeatureTests.sampleFilm)\n{\"say\":\"The end.\"}\n</film>\nLook again at the square.", false),
                                              ("film-2-playing", "<film>\n\(FeatureTests.sampleFilm)\n \n</film>", true), ("film-3-writing", "<film>\n" + FeatureTests.sampleFilm.prefix(420), false)] {
                    let model = chatModel(.empty)
                    model.pick(.video)
                    model.turns = [AskModel.Turn(question: "Make a video that explains this.", answer: answer, done: name != "film-3-writing", tool: "Explainer video")]
                    model.isStreaming = name == "film-3-writing"
                    if start, case .film(let script, _)? = Answer.pieces(answer).first {
                        let player = FilmCache.player(script)
                        player.go(to: 2)
                        player.jump(to: 6)
                    }
                    shot(name, hostedSize: CGSize(width: ChatSize.regular.width, height: 520),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: ChatSize.regular.width, height: 520)))
                }
                // The lively voice: its menu, and the moment while it is made (a stand-in that never gets ready).
                let voice = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-shot-voice", isDirectory: true)
                try? FileManager.default.createDirectory(at: voice.appendingPathComponent("env/bin"), withIntermediateDirectories: true)
                try? FileManager.default.createDirectory(at: voice.appendingPathComponent("model"), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: voice.appendingPathComponent("model/config.json").path, contents: Data("{}".utf8))
                FileManager.default.createFile(atPath: voice.appendingPathComponent("env/bin/python").path, contents: Data("#!/bin/sh\nexec sleep 3\n".utf8), attributes: [.posixPermissions: 0o755])
                let talker = FilmPlayer(Film(FeatureTests.sampleFilm), store: MemoryDefaults(), narrator: Narrator(home: voice, sounds: voice.appendingPathComponent("sounds")))
                talker.play()
                shot("film-4-voice", hostedSize: CGSize(width: 560, height: 370), FilmView(player: talker).frame(width: 520).padding(20).background(Theme.card.color))
                talker.pause()
                try? FileManager.default.removeItem(at: voice)
                shot("tools-7-open", hostedSize: CGSize(width: 520, height: 260),
                     CoveredAnswer(text: ToolShots.worked, done: true, open: true).frame(width: 480).padding(20).background(Theme.card.color))
            }
            // A longer chat: your questions in bubbles, in the small card and filling the screen; and things waiting to be sent.
            do {
                let small = longChatModel()
                shot("chat-8-long", hostedSize: CGSize(width: AskPanelController.width, height: 620),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: small).frame(width: AskPanelController.width, height: 620)))
                let screen = CGSize(width: 1200, height: 860)
                let filled = longChatModel()
                fill(filled)
                shot("chat-9-filled", hostedSize: screen,
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: filled).frame(width: screen.width, height: screen.height)))
                // The same chat dragged wide, and on a large screen: the header's buttons get more room with the width.
                for (name, width) in [("chat-9c-wide", CGFloat(960)), ("chat-9d-large-screen", 1920)] {
                    let model = longChatModel()
                    fill(model)
                    shot(name, hostedSize: CGSize(width: width, height: 860),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: width, height: 860)))
                }
                // The panels beside it: a passage as the source, something from the Library waiting; and a small laptop's screen.
                for (name, width, state) in [("chat-9e-passage", CGFloat(1200), ChatState.answer), ("chat-9f-small-laptop", 1100, .code)] {
                    let model = chatModel(state)
                    fill(model)
                    if let shot = Library.shared.screenshots.first, let read = try? ShelfItem.loader(for: ItemRef(kind: .screenshot, id: shot.id), in: .shared)?.read() {
                        model.attachments = [read]
                    }
                    if let note = Library.shared.notes.first { model.sentItems = [note.id] }
                    if state == .code { model.zoomed = model.attachments.first?.thumb } // and a picture shown large
                    shot(name, hostedSize: CGSize(width: width, height: 860),
                         panel(mode, radius: AskPanelController.cornerRadius, AskView(model: model).frame(width: width, height: 860)))
                }
                let table = tableChatModel(large: false)
                fill(table)
                table.turns.append(AskModel.Turn(question: "Which one matters most?"))
                table.isStreaming = true
                shot("chat-9b-filled-table", hostedSize: screen,
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: table).frame(width: screen.width, height: screen.height)))
                let adding = chatModel(.snip)
                let picture = adding.snipImage
                adding.attachments = [.init(images: [], thumb: nil, name: "Physics chapter 4 notes.pdf", text: "x"), .init(images: [], thumb: nil, name: "Drag worksheet answers.docx", text: "x"), .init(images: [Data()], thumb: picture, name: "photo.jpg")]
                shot("chat-10-attached", hostedSize: CGSize(width: AskPanelController.width, height: 260),
                     panel(mode, radius: AskPanelController.cornerRadius, AskView(model: adding).frame(width: AskPanelController.width, height: 260)))
            }
            // The ask box that appears over a highlight: empty, and with a question typed.
            for (name, draft) in [("askbox-1-empty", ""), ("askbox-2-typed", "What does this mean?")] {
                let box = AskBoxModel()
                box.draft = draft
                shot(name, hostedSize: AskBox.size,
                     panel(mode, radius: AskBox.size.height / 2, AskBoxView(model: box, dictate: {}, submit: {})))
            }
            do { // while you speak: the newest words show
                let box = AskBoxModel()
                (box.draft, box.dictating) = ("Why does the pressure rise when a gas gets hotter", true)
                shot("askbox-2b-dictating", hostedSize: AskBox.size, panel(mode, radius: AskBox.size.height / 2, AskBoxView(model: box, dictate: {}, submit: {})))
            }
            shot("askbox-3-logo", hostedSize: AskBox.logoSize, AskLogoView {})
            shot("askbox-4-places", HStack(alignment: .top, spacing: 16) {
                ForEach(FeatureTests.highlightPictures(), id: \.name) { p in
                    VStack(alignment: .leading) { Text(p.name).font(.geist(13)); Image(nsImage: p.image) }
                }
            })

            // The chat dock as it stands on the right screen edge, with the logo and, over a chat, its card: seven chats as in the
            // drawing, one beside the logo, one chat, none, twenty (at the top and scrolled), a long title, saved chats; and its
            // handle, plain and with a new answer.
            let tokens = (0..<20).map { _ in NSObject() }
            func live(_ i: Int, _ title: String, _ phase: AgentPhase = .done, _ activity: String? = nil, isOpen: Bool = false, isNew: Bool = false) -> DockChat {
                DockChat(id: ObjectIdentifier(tokens[i]), title: title, phase: phase, activity: activity, isOpen: isOpen, isNew: isNew)
            }
            let seven = [live(0, "Why the integral needs + C", isNew: true), live(1, "Closures capture by reference", isOpen: true),
                         live(2, "Supply shift effects"), live(3, "Stress in замок", .working, "Searching the web"),
                         live(4, "Write a poem about rain", .failed), live(5, "Vectors in three dimensions"), live(6, "Enzymes and temperature")]
            let saved = DockSaved.rows(Library.shared.chats, live: [])
            func dock(_ name: String, _ live: [DockChat], _ saved: [DockSaved] = [], hovered: Int? = nil, scrolled: CGFloat = 0) {
                let model = ChatDockModel()
                (model.live, model.saved) = (live, saved)
                let item = hovered.flatMap(model.item)
                model.hovered = item?.id
                let height = DockLayout.height(model.count, room: 875), size = CGSize(width: 420, height: height + 60)
                let screen = NSRect(origin: .zero, size: size), edge = DockLayout.Edge(frame: screen, visible: screen)
                let panel = DockLayout.panel(height: height, on: edge)
                func put(_ r: NSRect, _ view: some View) -> some View {
                    view.frame(width: r.width, height: r.height).offset(x: r.minX, y: size.height - r.maxY)
                }
                shot(name, margin: 0, hostedSize: size, scrolled: scrolled, ZStack(alignment: .topLeading) {
                    Color.clear
                    put(panel, ChatDockView(model: model))
                    put(DockLayout.logoFrame(stripWidth: DockLayout.stripWidth(model.count), on: edge), DockLogoButton {})
                    if let hovered, let item {
                        put(DockLayout.card(DockCard.size(item), atY: panel.maxY - DockLayout.middle(hovered, offset: scrolled), panel: panel, on: edge),
                            DockCard(item: item))
                    }
                })
            }
            dock("dock-1-seven", seven, hovered: 0)
            dock("dock-2-beside-logo", seven, hovered: 3)
            dock("dock-3-one", [seven[0]], hovered: 0)
            dock("dock-4-none", [])
            let more = ["What is the difference between mitosis and meiosis?", "Photosynthesis in the leaves of plants", "Newton's second law",
                        "How does Bayes' theorem work?", "Thermodynamics", "Derivatives of sin and cos", "Explain recursion in Python",
                        "The causes of the First World War", "Snip from Safari", "Electronegativity", "Price elasticity of demand", "Что такое падеж?", "C++ or Rust?"]
            let twenty = seven + more.enumerated().map { live($0 + 7, $1) }
            dock("dock-5-twenty", twenty, hovered: 8)
            dock("dock-6-twenty-scrolled", twenty, hovered: 14, scrolled: 260)
            dock("dock-8-long-title", [seven[1], live(8, "Why does the price of electricity go up in the evening even when the wind blows and nobody in the whole street has switched anything on yet, and who decides it?", isNew: true)] + seven.dropFirst(2), hovered: 1)
            dock("dock-9-saved", Array(seven.prefix(3)), Array(saved.prefix(5)), hovered: 4)
            shot("dock-7-handle", margin: 20, HStack(spacing: 40) {
                ForEach([DockEdgeView.Handle.plain, .newAnswer], id: \.self) { handle in
                    let view = DockEdgeView(frame: NSRect(origin: .zero, size: DockLayout.zone))
                    let _ = view.show(handle)
                    if let picture = view.snapshotRep()?.cgImage { Image(decorative: picture, scale: 2) }
                }
            })
            withExtendedLifetime(tokens) {}

            // The Library, with a made-up library (mostly screenshots, whose pictures are drawn here). Hosted, because it has scroll
            // views and a search field; the window's three buttons are drawn where macOS puts them.
            fillLibrary()
            let size = LibraryPanel.usual
            let smallest = CGSize(width: LibraryPanel.floor.width, height: LibraryPanel.floor.height)
            let shotDefaults = UserDefaults(suiteName: "com.kien.merlin.uishots.library") // "Last used" never goes to your preferences
            defer { shotDefaults?.removePersistentDomain(forName: "com.kien.merlin.uishots.library") }
            func library(_ name: String, size: CGSize = size, _ set: (LibraryState) -> Void) {
                let state = LibraryState()
                if let shotDefaults { state.lastViewStore = Settings(defaults: shotDefaults) }
                set(state)
                shot(name, margin: 16, hostedSize: size,
                     LibraryView(state: state, onAsk: { _, _ in }).frame(width: size.width, height: size.height)
                        .defaultAppStorage(shotDefaults ?? .standard) // the usual settings, not yours
                        .libraryLook(frost: false)
                        .background(Color(white: 0.16)) // stand-in for the blurred dark material behind the tint
                        .overlay(alignment: .topLeading) { windowButtons(size: size) })
            }
            let chats = Library.shared.chats, shots = Library.shared.screenshots // newest first
            func chat(_ i: Int) -> ItemRef { ItemRef(kind: .chat, id: chats[i].id) }
            func screenshot(_ i: Int) -> ItemRef { ItemRef(kind: .screenshot, id: shots[i].id) }

            library("library-all") { _ in }
            library("library-smallest", size: smallest) { _ in }
            library("library-sector") { $0.openSector("Economics", holding: [.chat, .note, .screenshot]) }
            library("library-screenshots") { $0.mode = .screenshots }
            library("library-notes") { $0.mode = .notebook }
            library("library-item-screenshot") { $0.open(screenshot(1)) }
            library("library-item-chat") { $0.open(chat(0)) }
            library("library-item-smallest", size: smallest) { $0.open(screenshot(1)) }
            library("library-item-note") { $0.selectedNote = Library.shared.notes.first?.id }
            // A card under the pointer, and the keyboard's highlight on another.
            library("library-hover") { $0.selection = screenshot(0); $0.debugHover = screenshot(1) }
            // A drag on its way to "Math": the lifted card, and the sector that is glowing.
            library("library-drag") { $0.debugLift = screenshot(2); $0.debugDropTarget = "Math" }
            library("library-select") { $0.selecting = true; $0.picked = [screenshot(0), screenshot(2)] }
            library("library-select-smallest", size: smallest) { $0.selecting = true; $0.picked = [screenshot(0), screenshot(2)] }
            library("library-multi") { $0.selection = screenshot(1); $0.multi = [screenshot(0), screenshot(1), chat(0)] }
            library("library-search") { $0.query = "price" }
            library("library-search-empty") { $0.openSector("Physics", holding: [.chat]); $0.query = "zzqx" }
            // The two settings that change a card: smaller cards, and a line of the answer under the title.
            for (name, key, value) in [("library-compact", "libraryRowDensity", "compact" as Any), ("library-previews", "libraryShowPreviews", true as Any)] {
                shotDefaults?.set(value, forKey: key)
                library(name) { _ in }
                shotDefaults?.removeObject(forKey: key)
            }
            library("library-toast") { $0.toast = .init(text: "Screenshot moved to the Bin", undo: [UUID()]) }
            library("library-bin") { $0.mode = .bin }
            library("library-bin-item") { state in
                state.mode = .bin
                if let first = Library.shared.binned.first { state.open(ItemRef(kind: first.kind, id: first.id)) }
            }
            // Nothing in the Bin, and nothing in the Library at all: an empty folder for a moment.
            let filled = Library.shared.directory
            Library.shared.directory = tmp.appendingPathComponent("empty-library-\(mode.name)")
            library("library-bin-empty") { $0.mode = .bin }
            library("library-empty") { _ in }
            Library.shared.add(Note(title: "One note", sector: "Math", app: "Safari", quote: "", question: "One note?", body: "Yes."))
            library("library-sector-empty") { $0.sector = "Physics" }
            Library.shared.directory = filled

            // Every default sector mark at 16 pt (the size it has in lists), on the surface and on a selected row.
            shot("math-plain-text", margin: 20, VStack(alignment: .leading, spacing: 10) {
                MathLine(text: "Your answer is correct. To write x^(-3/2) in normal form, move the power to the bottom: x^(-3/2) = 1/x^(3/2) = 1/(x√x).")
                MathLine(text: "So dy/dx = 3/(2√x) + 2/(x√x).")
                MathLine(text: "If you want one fraction, write both terms over 2x√x to get (3x + 4)/(2x√x).")
                MathLine(text: "Careful: I/O, 24/7 and 3/4/2026 stay as plain text.")
                MathLine(text: "Differentiate A with respect to r: dA/dr = 40 – (4 + π)r = 0, so r = 40/(4+π) ≈ 5.60 cm.")
                MathLine(text: "The products are x^(1/2)·x^(−1/2) = 1 and −1·x^(−1/2) = −x^(−1/2). Leaving **x^(1/2) – x^(−1/2).**")
            }.frame(width: 560, alignment: .leading).padding(24).background(Theme.canvas.color))

            shot("tick-preview", margin: 20, HStack(spacing: 28) {
                MerlinDoneBadge(on: false, size: 56)
                MerlinDoneBadge(on: true, size: 56)
                MerlinDoneBadge(on: true, size: 56, ink: Theme.accent.color, mark: Theme.onAccent.color)
                MerlinDoneBadge(on: true, size: 16)
                Glyph(kind: .check, size: 48, color: Theme.ink.color)
            }.padding(24).background(Theme.surface.color))

            shot("sector-glyphs-16", margin: 16, VStack(spacing: 10) {
                ForEach([false, true], id: \.self) { sel in
                    HStack(spacing: 14) {
                        ForEach(GlyphKind.sectorDefaults, id: \.self) { Glyph(kind: $0, size: 16, color: Theme.ink.color) }
                    }
                    .padding(12).background(sel ? Theme.surfaceSelected.color : Theme.surface.color)
                }
            })

            // The settings page inside the Library window (in the Library's place), with its "‹ Library" button and the window's
            // three buttons drawn where macOS puts them; at the usual size and at the window's smallest. Throwaway stores only.
            let settingsSectors = SectorStore(directory: tmp.appendingPathComponent("settings-sectors"), library: Library.shared)
            let answersSuite = "com.kien.merlin.uishots.answers"
            if let answers = UserDefaults(suiteName: answersSuite) {
                for (name, section, sz) in [("library-settings", LibrarySettingsView.Section.general, size),
                                            ("library-settings-min", LibrarySettingsView.Section.general, CGSize(width: 920, height: 520))] {
                    shot(name, margin: 16, hostedSize: sz,
                         LibrarySettingsView.inWindowShot(section: section, size: sz, dark: mode.dark, data: LibrarySettingsView.sampleData(),
                                                          sectorStore: settingsSectors, answersStore: answers))
                }
                UserDefaults.standard.removePersistentDomain(forName: answersSuite)
            }

            // The sector editor's glyph picker (a throwaway store; nothing real is touched).
            let editorDir = tmp.appendingPathComponent("sector-editor")
            let editorStore = SectorStore(directory: editorDir, library: Library.shared)
            if let math = editorStore.sector(named: "Math") {
                shot("sector-glyph-picker", margin: 16, hostedSize: CGSize(width: 580, height: 900),
                     SectorEditorView(store: editorStore, expanded: math.id).frame(width: 580, height: 900)
                        .libraryLook(frost: false).background(Theme.cardSolid.color))
            }
        }

        print("UISHOTS saved \(saved) pictures to \(directory)")
        if !failed.isEmpty { print("UISHOTS failed: \(failed.joined(separator: ", "))") }
        exit(failed.isEmpty ? 0 : 1)
    }

    // MARK: Harness pieces

    /// Real AppKit controls (TextField, ScrollView) render as "no entry" placeholders in ImageRenderer, so views that have them
    /// are hosted in an NSHostingView that is never put in a window and drawn with cacheDisplay (nothing appears on screen).
    private static func hosted<V: View>(_ view: V, size: CGSize, _ mode: Mode, scrolled: CGFloat = 0) -> CGImage? {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, mode.scheme))
        host.appearance = mode.appearance
        host.frame = NSRect(origin: .zero, size: size)
        host.settleLayout(passes: 4, interval: 0.12) // let state-driven layout (the thread's height, focus) settle
        if scrolled > 0, let list = firstScrollView(in: host) {
            list.contentView.scroll(to: NSPoint(x: 0, y: scrolled))
            list.reflectScrolledClipView(list.contentView)
            host.settleLayout(passes: 4, interval: 0.12)
        }
        return host.snapshotRep()?.cgImage
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { firstScrollView(in: $0) }.first
    }

    /// Draws an SVG and waits for it, so the photo shows the picture and not its placeholder.
    private static func drawNow(_ svg: String) {
        var done = false
        Task { _ = await DrawingRenderer.shared.image(for: svg); done = true }
        let limit = Date().addingTimeInterval(20)
        while !done && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        if DrawingRenderer.shared.cached(svg) == nil { print("UISHOTS: the picture was not drawn") }
    }

    /// A neutral desktop stand-in, so frosted and translucent surfaces read.
    private static func backdrop(_ mode: Mode) -> some View {
        LinearGradient(colors: mode.dark ? [Color(white: 0.22), Color(white: 0.30)] : [Color(white: 0.74), Color(white: 0.84)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A frosted panel photographed without its blur: a flat colour where the material would be, clipped and rimmed like the real one.
    private static func panel<V: View>(_ mode: Mode, radius: CGFloat, _ view: V) -> some View {
        view
            .background(Color(white: mode.dark ? 0.16 : 0.24)) // stand-in for the blurred dark material behind the card's tint
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(mode.dark ? 0.5 : 0.22), radius: 14, y: 6)
    }

    /// The window's close, minimize and zoom buttons, drawn where the real ones float.
    private static func windowButtons(size: CGSize) -> some View {
        let frames = LibrarySettingsView.windowButtonFrames(size: size)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(frames, [Color.red, .yellow, .green]).enumerated()), id: \.offset) { _, b in
                Circle().fill(b.1).frame(width: 12, height: 12).position(x: b.0.midX, y: b.0.midY)
            }
        }
        .allowsHitTesting(false)
    }

    /// The chat in the big window.
    private static func fill(_ model: AskModel) {
        model.size = .full
        model.takesWindowSize = true
    }

    private static var beingsSheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach([CGFloat(20), 24, 64, 160], id: \.self) { size in
                HStack(spacing: 24) {
                    ForEach(BeingsState.allCases, id: \.self) { BeingsMark(state: $0, size: size) }
                }
            }
            HStack(spacing: 24) {
                Image(nsImage: LogoA.menuBarImage()).renderingMode(.template).foregroundStyle(.white)
                Image(nsImage: LogoA.menuBarImage()).renderingMode(.template).foregroundStyle(.black).padding(6).background(.white)
                Image(nsImage: LogoA.menuBarImage()).renderingMode(.template).resizable().frame(width: 100, height: 90).foregroundStyle(.white)
                ForEach([CGFloat(20), 24, 64], id: \.self) { LogoATile(size: $0) }
                if let icon = Beings.appIconPNG(pixels: 256).flatMap(NSImage.init(data:)) {
                    Image(nsImage: icon).resizable().frame(width: 128, height: 128)
                    Image(nsImage: icon).resizable().frame(width: 32, height: 32)
                }
            }
        }
        .padding(24)
        .background(Theme.beingGround.color)
    }

    // MARK: Fake chats

    private enum ChatState { case empty, thinking, answer, link, code, maths, snip, picture, drawing }

    /// A finished chat whose answer is the economics terms table; `large` is the wide (1.5×) chat. Settings are not touched.
    private static func tableChatModel(large: Bool) -> AskModel {
        let selection = Selection(text: "Price elasticity of demand measures how responsive quantity demanded is to price.",
                                  appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        let model = AskModel(selection: selection, footnote: "Sonnet · sees your screen")
        model.size = large ? .large : .regular
        model.turns = [AskModel.Turn(question: "Make a table of 5 microeconomics terms with definitions and formulas.",
                                     answer: MarkdownTable.economicsSample, done: true)]
        return model
    }

    private static func longChatModel() -> AskModel {
        let model = chatModel(.snip)
        model.turns = [
            AskModel.Turn(question: "summarize", answer: """
                **Drag** is a frictional force from a fluid that **opposes motion**.

                - It depends on **speed**, **cross-sectional area**, shape and fluid density
                - For most objects, drag grows with the square of the speed
                - So 2 × speed gives **4 × drag**
                """, done: true),
            AskModel.Turn(question: "Is it the same in water? · with Physics chapter 4 notes.pdf", answer: "Yes, only larger.", done: true,
                          added: [.init(name: "Physics chapter 4 notes.pdf", thumb: nil)], suffix: " · with Physics chapter 4 notes.pdf"),
            AskModel.Turn(question: "Why does a skydiver stop speeding up after a while, even though gravity keeps pulling them down the whole time?",
                          answer: "Because drag grows as they speed up. At some speed it is as large as their weight, so the forces **balance** and the speed stays the same. That speed is the **terminal velocity**, about 55 m/s for a person falling flat.",
                          done: true),
        ]
        return model
    }

    private static func chatModel(_ state: ChatState) -> AskModel {
        var text = "A closure captures the variables around it by reference, so a later change is visible inside it."
        var app = "Safari"
        switch state {
        case .link: text = "https://docs.swift.org/swift-book/documentation/the-swift-programming-language/closures"
        case .code: (text, app) = ("let doubled = numbers.map { $0 * 2 }", "Xcode")
        case .maths: (text, app) = ("x^2 - 5x + 6 = 0", "Preview")
        default: break
        }
        var selection = Selection(text: text, appName: app, context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        if state == .snip { // a plain block of colour stands in for the picture of the screen
            selection = Selection(text: "", appName: "Preview", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
            selection.regionImage = NSImage(size: NSSize(width: 112, height: 68), flipped: false) { rect in
                NSColor.systemTeal.setFill(); rect.fill(); return true
            }.tiffRepresentation
        }
        let model = AskModel(selection: selection, footnote: "Sonnet · web search on · sees your screen")
        switch state {
        case .empty, .link, .code, .maths, .snip:
            break
        case .picture:
            model.turns = [AskModel.Turn(question: "can you make another cat in this style?",
                                         answer: "```svg\n\(DrawingTests.cat)\n```\n\nThis one holds a heart.", done: true)]
        case .drawing:
            model.turns = [AskModel.Turn(question: "can you make another cat in this style?", answer: "```svg\n" + DrawingTests.cat.prefix(220))]
            model.isStreaming = true
        case .thinking:
            model.turns = [AskModel.Turn(question: "Can you give me an example?")]
            model.isStreaming = true
            model.status = "Searching “swift closures capture list”"
        case .answer:
            model.turns = [AskModel.Turn(
                question: "Can you give me an example?",
                answer: """
                A closure **keeps the variable alive** and sees later changes to it. With `var count = 0`, a closure that prints `count` shows the new value each time you call it.

                - Captured variables are shared, not copied
                - A capture list like `[count]` freezes the value instead
                - Use `[weak self]` to avoid a retain cycle

                ```
                var count = 0
                let show = { print(count) }
                ```

                Sources: [Swift book](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/closures), [Apple Developer](https://developer.apple.com/documentation/swift)
                """,
                done: true)]
        }
        return model
    }

    // MARK: Fake library

    private static func fillLibrary() {
        let library = Library.shared
        guard library.chats.isEmpty else { return }
        let hour = 3600.0, day = 86_400.0
        // (title, sector, app, hours ago, highlighted text, question, answer)
        let chats: [(String, String, String, Double, String, String, String)] = [
            ("Closures capture by reference", "Computer Science", "Safari", 0.4, "A closure captures the variables around it by reference, so a later change is visible inside it.",
             "Can you give me an example?", "A closure **keeps the variable alive** and sees later changes to it.\n\n- Captured variables are shared\n- `[count]` freezes the value instead\n- Use `[weak self]` to avoid a retain cycle"),
            ("Why a negative a flips the parabola", "Math", "Preview", 1.5, "y = a(x − h)² + k", "Why does a negative a flip it?",
             "Because **a** sets the direction: a negative value reflects the curve over the x-axis, so the vertex becomes a maximum."),
            ("Supply shifts right, price falls", "Economics", "Safari", 3, "supply shifts right", "What happens when supply shifts right?",
             "The equilibrium price falls and the quantity traded rises, as the new curve crosses demand lower down."),
            ("how to do 10 b", "Math", "Preview", 5, "Solve for x: 3x² − 12 = 0", "How do I do 10 b?",
             "Add 12 to both sides, divide by 3, then take both square roots: x = 2 or x = −2."),
            ("Stress in замок: lock or castle", "Language", "Safari", 20, "замок", "How do I pronounce this?",
             "замо́к (lock) is stressed on the second syllable; за́мок (castle) on the first."),
            ("Newton's third law, simply", "Physics", "Safari", 26, "action and reaction", "Simpler?", "Every force has an equal and opposite partner force, acting on the other object."),
            ("Opportunity cost and trade-offs", "Economics", "Notes", 30, "opportunity cost", "Define terms", "The value of the next best thing you give up when you choose."),
            ("What the Treaty of Versailles changed", "History", "Safari", 44, "The Treaty of Versailles was signed on 28 June 1919.", "What did it actually change?",
             "Germany lost territory, accepted blame for the war and agreed to pay reparations; the army was capped at 100,000."),
            ("Binary search off-by-one errors", "Computer Science", "Xcode", 50, "while low <= high", "Why <= and not <?", "With `<=` you still check the last remaining element; with `<` it gets skipped when low == high."),
            ("Elasticity of demand, intuitively", "Economics", "Preview", 72, "price elasticity of demand", "Give me an everyday example",
             "Petrol is inelastic in the short run (you still need to drive); a particular brand of cereal is elastic."),
            ("Why the sky is blue", "Physics", "Safari", 96, "Rayleigh scattering", "Why blue and not violet?",
             "Violet scatters even more, but the sun emits less of it and our eyes are less sensitive to it."),
            ("Derivative of x squared from first principles", "Math", "Preview", 100, "lim h→0 (f(x+h) − f(x)) / h", "Walk me through it",
             "Expand (x+h)², subtract x², divide by h, then let h go to zero. You are left with 2x."),
            ("Passive voice in academic writing", "Language", "Pages", 120, "The experiment was conducted by the team.", "When is passive fine?",
             "When the actor is unknown or unimportant, or the result is what matters. Otherwise prefer the active voice."),
            ("Recursion base cases", "Computer Science", "Xcode", 150, "func fact(_ n: Int) -> Int", "Why does it need a base case?", "Without one the calls never stop and the stack overflows."),
            ("Causes of the French Revolution", "History", "Safari", 24 * 9, "the Estates-General", "What was the Estates-General?",
             "An assembly of the three estates: clergy, nobility and everyone else, last called in 1614 before 1789."),
            ("Conservation of momentum in collisions", "Physics", "Preview", 24 * 12, "p = mv", "Does it hold in inelastic collisions?", "Yes: momentum is conserved, kinetic energy is not."),
            ("Hash tables and collisions", "Computer Science", "Safari", 24 * 15, "load factor", "What is a good load factor?", "Around 0.7 for open addressing; chaining tolerates higher."),
            ("Integration by parts", "Math", "Preview", 24 * 18, "∫ u dv = uv − ∫ v du", "How do I pick u?", "Use LIATE: logarithmic, inverse trig, algebraic, trig, exponential."),
            ("Comparative advantage", "Economics", "Safari", 24 * 22, "comparative advantage", "Is it the same as absolute advantage?", "No: it is about lower opportunity cost, not about being better at everything."),
            ("Aspect in Russian verbs", "Language", "Safari", 24 * 26, "делать / сделать", "Which one do I use?", "Imperfective for the process or habit, perfective for a finished result."),
            ("The Silk Road's decline", "History", "Safari", 24 * 38, "Silk Road", "Why did it decline?", "Sea routes got cheaper and the Mongol peace that protected the overland routes ended."),
            ("Big O of nested loops", "Computer Science", "Safari", 24 * 45, "O(n²)", "Is this always quadratic?", "Only if both loops run to n; if the inner one halves each time it is O(n log n)."),
            ("Entropy and the second law", "Physics", "Preview", 24 * 52, "ΔS ≥ 0", "What does it mean in plain words?", "In an isolated system disorder never decreases on its own."),
            ("Normal distribution and the 68–95–99.7 rule", "Math", "Safari", 24 * 60, "μ ± σ", "Where does 95% come from?", "About two standard deviations either side of the mean hold 95% of the data."),
            ("Inflation and interest rates", "Economics", "Safari", 24 * 70, "central bank", "Why raise rates to fight inflation?", "Higher rates make borrowing dearer, cooling spending and demand."),
        ]
        for (i, c) in chats.prefix(12).enumerated() { // (mostly screenshots, like a real library)
            var chat = ChatRecord(title: c.0, sector: c.1, app: c.2, quote: c.4, turns: [.init(question: c.5, answer: c.6)])
            chat.created = Date().addingTimeInterval(-c.3 * hour - 300)
            chat.updated = Date().addingTimeInterval(-c.3 * hour)
            if i == 0 { chat.quizzes = [QuizResult(title: "Closures", correct: 2, total: 3, missed: [.init(question: "What does a closure capture?", answer: "The variable itself", why: "By reference.")])] }
            if i == 2 { chat.quizzes = [QuizResult(title: "Aspect", correct: 1, total: 2, date: Date().addingTimeInterval(-3 * 86_400), missed: [.init(question: "q", answer: "a", why: "w")])] }
            if i == 3 { // missed once, then retaken all right: not in the review list
                chat.quizzes = [QuizResult(title: "Silk", correct: 1, total: 2, date: Date().addingTimeInterval(-5 * 86_400), missed: [.init(question: "q", answer: "a", why: "w")]),
                                QuizResult(title: "Silk", correct: 2, total: 2, date: Date().addingTimeInterval(-86_400))]
            }
            library.save(chat, touch: false)
        }
        let notes: [(String, String, String, Double, Note.Kind)] = [
            ("Why does a negative a flip it?", "Math", "Negative a reflects the parabola over the x-axis.", 2, .answer),
            ("What is the difference between a stack and a heap?", "Computer Science", "The stack holds call frames and is freed automatically; the heap holds long-lived objects.", 30, .answer),
            ("Which is stressed in замок (lock)?", "Language", "The second syllable: замо́к.", 5, .missed),
            ("When does the second derivative test fail?", "Math", "When f″(x) = 0 it tells you nothing; check the sign change of f′.", 28, .missed),
            ("Define marginal cost", "Economics", "The extra cost of producing one more unit.", 80, .answer),
        ]
        for n in notes {
            var note = Note(title: n.0, sector: n.1, app: "Safari", quote: "", question: n.0, body: n.2)
            note.kind = n.4
            note.created = Date().addingTimeInterval(-n.3 * hour)
            library.add(note)
        }
        let shots: [(String, String, String, Double)] = [
            ("Pricing page, three tiers", "Economics", "Safari", 0.2), ("Supply and demand, price ceiling", "Economics", "Preview", 0.6),
            ("Xcode build error, missing module", "Computer Science", "Xcode", 0.9), ("Lecture slide: Fourier series", "Math", "Preview", 1.2),
            ("One line of a long article", "Language", "Safari", 2.2), ("Free body diagram on a slope", "Physics", "Preview", 4),
            ("Chat about the group project", "Other", "Messages", 7), ("Trig identities on one page", "Math", "Preview", 22),
            ("Revision timetable for the winter mocks, week by week", "Other", "Numbers", 25), ("Terminal: tests pass", "Computer Science", "Terminal", 27),
            ("Elasticity table with worked examples", "Economics", "Safari", 29), ("Wave interference pattern", "Physics", "Safari", 31),
            ("Grocery list in Notes", "Other", "Notes", 52), ("Binary tree rotations", "Computer Science", "Safari", 60),
            ("Map of the Silk Road", "History", "Safari", 75), ("Normal distribution, shaded tails", "Math", "Preview", 90),
            ("Inflation since 1990", "Economics", "Safari", 110), ("Error message in Safari", "Other", "Safari", 24 * 9),
            ("Circuit with two resistors", "Physics", "Preview", 24 * 11), ("Russian cases, colour coded", "Language", "Safari", 24 * 14),
            ("Quadratic graph paper", "Math", "Preview", 24 * 19), ("A recipe for later", "Other", "Safari", 24 * 40),
        ]
        for (i, s) in shots.enumerated() {
            var shot = ScreenshotRecord(created: Date().addingTimeInterval(-s.3 * hour), title: s.0)
            shot.sector = s.1; shot.app = s.2; shot.text = s.0
            if let (jpeg, size) = drawnScreenshot(i) {
                (shot.width, shot.height) = (Int(size.width), Int(size.height))
                _ = library.writeScreenshotImage(jpeg, for: shot)
            }
            library.add(shot)
        }
        // The Bin: a few things deleted over the last month.
        let binned: [(String, String, Double)] = [
            ("Untitled scratch about regex", "Computer Science", 0.2), ("Tax brackets, explained", "Economics", 2),
            ("lorem ipsum test", "Other", 9), ("Mitosis versus meiosis", "Physics", 16), ("Kanji stroke order", "Language", 27),
        ]
        for b in binned {
            let chat = ChatRecord(title: b.0, sector: b.1, app: "Safari", quote: b.0, turns: [.init(question: "Explain", answer: "A short explanation of \(b.0.lowercased()).")])
            library.keepInBin(BinItem(chat: chat, deleted: Date().addingTimeInterval(-b.2 * day)))
        }
    }

    /// A made-up screenshot: a page, a dark editor, a slide with a chart, a tall page or a one-line strip.
    private static func drawnScreenshot(_ i: Int) -> (Data, CGSize)? {
        let look = i == 4 ? 4 : [0, 2, 1, 2, 0, 3, 0, 3, 0, 1][i % 10]
        let size: CGSize = look == 3 ? CGSize(width: 900, height: 1500) : (look == 4 ? CGSize(width: 1300, height: 120) : CGSize(width: 1440, height: 900))
        guard let rep = NSBitmapImageRep.rgba(pixelsWide: Int(size.width), pixelsHigh: Int(size.height)),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let dark = look == 1
        let hue = CGFloat((i * 37) % 100) / 100
        let accent = NSColor(calibratedHue: hue, saturation: 0.55, brightness: dark ? 0.85 : 0.75, alpha: 1)
        func fill(_ color: NSColor, _ r: CGRect, radius: CGFloat = 0) { // from the top left, like a screen
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height), xRadius: radius, yRadius: radius).fill()
        }
        let paper = dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: look == 2 ? 1 : 0.97, alpha: 1)
        let text = dark ? NSColor(white: 0.55, alpha: 1) : NSColor(white: 0.62, alpha: 1), heading = NSColor(white: dark ? 0.9 : 0.2, alpha: 1)
        fill(paper, CGRect(origin: .zero, size: size))
        if look == 4 {
            fill(heading, CGRect(x: 40, y: 44, width: 1180, height: 30), radius: 8)
        } else if look == 2 { // a slide: a title and bars
            fill(heading, CGRect(x: 100, y: 90, width: 620, height: 48), radius: 10)
            for (n, h) in [180, 300, 240, 420, 360, 500].enumerated() {
                fill(n == 3 ? accent : accent.withAlphaComponent(0.35), CGRect(x: 120 + n * 205, y: 800 - h, width: 130, height: h), radius: 12)
            }
        } else {
            fill(dark ? NSColor(white: 0.2, alpha: 1) : NSColor(white: 0.88, alpha: 1), CGRect(x: 0, y: 0, width: size.width, height: 64))
            fill(heading, CGRect(x: 100, y: 130, width: size.width * 0.5, height: 40), radius: 10)
            fill(accent, CGRect(x: 100, y: 210, width: size.width - 200, height: look == 0 ? 230 : 26), radius: look == 0 ? 20 : 8)
            for (n, y) in stride(from: look == 0 ? CGFloat(490) : 270, to: size.height - 60, by: 48).enumerated() {
                let indent: CGFloat = dark ? CGFloat([0, 50, 100, 50][n % 4]) : 0
                fill(text, CGRect(x: 100 + indent, y: y, width: (size.width - 260 - indent) * [1, 0.85, 0.93, 0.6][n % 4], height: 20), radius: 8)
            }
        }
        context.flushGraphics()
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
        return (jpeg, size)
    }
}

/// What the pictures of the study tools show.
@MainActor
enum ToolShots {
    static let graph = """
    <svg viewBox="0 0 320 220"><title>Supply and demand</title><rect width="320" height="220" fill="white"/><g stroke="black" stroke-width="2" fill="none"><path d="M50 20V180H300"/><path d="M70 160L270 40"/><path d="M70 40L270 160"/></g><g font-family="Helvetica" font-size="13"><text x="20" y="30">Price</text><text x="240" y="200">Quantity</text><text x="274" y="42">S</text><text x="274" y="164">D</text></g></svg>
    """
    static let worked = """
        Demand shifts to the right, from D to D₁. *[1]*
        The new curve meets supply higher up, so the price rises. *[1]*
        The quantity traded rises too. *[1]*

        Common mistake: moving the supply curve as well.
        """
    static func practised() -> AskModel {
        let model = AskModel(selection: Selection(text: "A rise in income moves the demand curve for a normal good to the right.", appName: "Safari",
                                                  context: ContextBox(resolved: nil), pid: 0, mouse: .zero), footnote: "Opus")
        model.size = .large
        model.pick(.practice)
        model.turns = [AskModel.Turn(question: "Two questions on demand", answer: """
            **Question 1** (3 marks)
            The diagram shows the market for coffee. Incomes rise. Explain what happens to the price and the quantity.

            ```svg
            \(graph)
            ```

            <answer>
            \(worked)
            </answer>

            **Question 2** (1 mark)
            Name one thing that moves the demand curve to the left.
            <answer>
            A fall in the price of a substitute. *[1]*
            </answer>
            """, done: true, tool: "Practice · Medium")]
        return model
    }
}
