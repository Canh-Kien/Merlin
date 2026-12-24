import AppKit
import AVFoundation
import SwiftUI

/// "Take a photo": the camera's picture stands above the question, and one click adds the photo to it.
///
/// The camera is on only while that picture shows. The photo is not saved anywhere: it goes with the question, like a file.
@MainActor
final class Camera: ObservableObject {
    enum Phase { case waiting, live, taking, taken }
    @Published private(set) var phase = Phase.waiting
    /// The photo, once it is taken.
    @Published private(set) var photo: NSImage?
    @Published private(set) var cameras: [Choice] = []
    @Published private(set) var current: String?

    struct Choice: Identifiable, Equatable {
        let id: String
        let name: String
    }

    enum Problem: Error {
        case denied, noCamera, failed

        var message: String {
            switch self {
            case .denied: return "Turn on Camera for \(AppName.inSystemSettings) in System Settings, Privacy & Security, then try again."
            case .noCamera: return "No camera found."
            case .failed: return "The camera didn't work. Try again."
            }
        }
    }

    /// The Mac's camera and its permission. Tests put a picture here, so they never touch the real one.
    struct Source {
        var access: () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .video) }
        var ask: (@escaping @Sendable (Bool) -> Void) -> Void = { AVCaptureDevice.requestAccess(for: .video, completionHandler: $0) }
        var lens: () -> Lens = { CameraLens() }
        /// Nobody leaves a camera on by mistake.
        var longest: TimeInterval = 300
    }
    nonisolated(unsafe) static var source = Source()

    private(set) var lens: Lens?
    private var data: Data?
    private var off = false
    private var watch: Timer?
    private var away: AwayWatch?
    private var whenTaken: (() -> Void)?
    private let failed: (Problem) -> Void

    /// `failed`: it can't go on. The owner closes the picture and says why.
    init(failed: @escaping (Problem) -> Void) { self.failed = failed }

    func start() {
        switch Self.source.access() {
        case .authorized: open(nil)
        case .notDetermined:
            Self.source.ask { [weak self] ok in
                Task { @MainActor in
                    guard let self, !self.off else { return }
                    if ok { self.open(nil) } else { self.give(up: .denied) }
                }
            }
        default: give(up: .denied)
        }
    }

    /// Another camera, such as an iPhone nearby.
    func choose(_ id: String) {
        guard id != current, phase == .live else { return }
        open(id)
    }

    private func open(_ id: String?) {
        guard !off else { return }
        let lens = lens ?? Self.source.lens()
        self.lens = lens
        phase = .waiting
        // Each time it goes on, the limit starts again.
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: Self.source.longest, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.lensOff() }
        }
        away = AwayWatch { [weak self] in self?.lensOff() }
        lens.open(id) { [weak self] result in
            Task { @MainActor in
                guard let self, !self.off else { return }
                switch result {
                case .success(let name):
                    (self.current, self.cameras) = (name, lens.choices)
                    withAnimation(Motion.animation(Motion.small)) { self.phase = .live }
                case .failure(let why): self.give(up: why)
                }
            }
        }
    }

    func take() {
        guard phase == .live, let lens else { return }
        phase = .taking
        lens.take { [weak self] raw in
            Task { @MainActor in
                guard let self, !self.off, self.phase == .taking else { return }
                guard let raw, let jpeg = FileAttach.photo(raw), let image = NSImage(data: jpeg) else { return self.give(up: .failed) }
                self.data = jpeg
                withAnimation(Motion.animation(Motion.small)) { (self.photo, self.phase) = (image, .taken) }
                self.lens?.pause() // the camera's light goes out while you look at the photo
                let send = self.whenTaken
                self.whenTaken = nil
                send?()
            }
        }
    }

    func again() {
        guard phase == .taken else { return }
        (photo, data) = (nil, nil)
        open(current)
    }

    /// The photo as something a question carries.
    var attachment: AskModel.Attachment? {
        data.map { .init(images: [$0], thumb: photo, name: "Photo") }
    }

    /// Send was clicked while the photo is still on its way: the question goes when it is there. False: no photo is on its way.
    func sendWhenTaken(_ send: @escaping () -> Void) -> Bool {
        guard phase == .taking else { return false }
        whenTaken = send
        return true
    }

    /// Left on for too long, or nobody is here: off, but a photo that was taken stays.
    private func lensOff() {
        if phase != .taken { give(up: nil) }
    }

    private func give(up why: Problem?) {
        stop()
        onGone?()
        if let why { failed(why) }
    }
    /// It stopped by itself.
    var onGone: (() -> Void)?

    /// The camera goes off. Safe to call twice.
    func stop() {
        off = true
        watch?.invalidate()
        watch = nil
        away = nil
        whenTaken = nil
        lens?.close()
        lens = nil
    }
}

/// The thing that sees: the real camera, or a picture in tests.
protocol Lens: AnyObject {
    var choices: [Camera.Choice] { get }
    /// What shows in the chat while it is on.
    var preview: CALayer { get }
    /// Turns the camera on (nil: the one the Mac prefers) and answers with its id.
    func open(_ id: String?, done: @escaping @Sendable (Result<String, Camera.Problem>) -> Void)
    func take(_ done: @escaping @Sendable (Data?) -> Void)
    func pause()
    func close()
}

final class CameraLens: NSObject, Lens, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    /// Starting and stopping a camera takes a moment, so all of it happens here, in order.
    private let queue = DispatchQueue(label: "merlin.camera")
    private var closed = false
    private var waiting: (@Sendable (Data?) -> Void)?
    let preview: CALayer

    override init() {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        preview = layer
        super.init()
    }

    private static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.continuityCamera, .deskViewCamera, .external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices
    }
    var choices: [Camera.Choice] { Self.devices().map { .init(id: $0.uniqueID, name: $0.localizedName) } }

    func open(_ id: String?, done: @escaping @Sendable (Result<String, Camera.Problem>) -> Void) {
        queue.async { [self] in
            guard !closed else { return }
            let all = Self.devices()
            guard let device = all.first(where: { $0.uniqueID == id }) ?? AVCaptureDevice.systemPreferredCamera ?? all.first else { return done(.failure(.noCamera)) }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                session.commitConfiguration()
                return done(.failure(.failed))
            }
            session.addInput(input)
            if !session.outputs.contains(output) {
                guard session.canAddOutput(output) else {
                    session.commitConfiguration()
                    return done(.failure(.failed))
                }
                session.addOutput(output)
            }
            session.commitConfiguration()
            if let most = device.activeFormat.supportedMaxPhotoDimensions.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                output.maxPhotoDimensions = most
            }
            // Never mirrored: you hold a page up to it, and the words must read the right way round.
            for connection in [output.connection(with: .video), (preview as? AVCaptureVideoPreviewLayer)?.connection].compactMap({ $0 }) where connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            session.startRunning()
            done(session.isRunning ? .success(device.uniqueID) : .failure(.failed))
        }
    }

    func take(_ done: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard !closed, session.isRunning, waiting == nil, output.connection(with: .video)?.isActive == true else { return done(nil) }
            waiting = done
            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = output.maxPhotoDimensions
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in
            waiting?(data)
            waiting = nil
        }
    }

    func pause() { queue.async { [self] in session.stopRunning() } }

    func close() {
        queue.async { [self] in
            closed = true
            session.stopRunning()
            session.inputs.forEach(session.removeInput)
        }
    }
}

/// The camera above the question: its picture, and one main button (Return).
struct CameraView: View {
    @ObservedObject var camera: Camera
    let pictureHeight: CGFloat
    let focus: FocusState<Bool>.Binding
    let onClose: () -> Void
    let onUse: () -> Void

    static let widest: CGFloat = 520
    /// The title, the buttons and the space around them.
    private static let rest: CGFloat = 102

    /// As tall as a photo is at this chat's width, but always with room for the buttons and the question below it.
    static func pictureHeight(width: CGFloat, screen: CGFloat) -> CGFloat {
        min((min(width - 28, widest) - 32) * 0.75, max(160, screen - 240 - rest - 92))
    }
    static func height(width: CGFloat, screen: CGFloat) -> CGFloat { pictureHeight(width: width, screen: screen) + rest }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(camera.phase == .taken ? "Is it sharp?" : "Hold the page flat and close").mLabelStyle()
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkSecondary.color)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.92)).help("Close (Esc)").accessibilityLabel("Close the camera")
            }
            .frame(height: 16)
            picture
            HStack(spacing: 8) {
                if camera.phase == .taken {
                    Button("Take again") { camera.again() }.buttonStyle(CameraButton(main: false))
                } else if camera.cameras.count > 1 {
                    chooser
                }
                Spacer(minLength: 0)
                Button(camera.phase == .taken ? "Use photo" : "Take photo", action: main)
                    .buttonStyle(CameraButton(main: true))
                    .disabled(camera.phase == .waiting || camera.phase == .taking)
            }
        }
        .sidePanel(tall: false)
        .focusable().focusEffectDisabled().focused(focus)
        .onKeyPress(keys: [.return, .space]) { press in
            if press.phase == .down { main() } // a key held down takes the photo, and doesn't accept it too
            return .handled
        }
    }

    private func main() { camera.phase == .taken ? onUse() : camera.take() }

    private var picture: some View {
        ZStack {
            Color.black
            if let photo = camera.photo {
                Image(nsImage: photo).resizable().scaledToFit().transition(.opacity)
            } else if let lens = camera.lens, camera.phase != .waiting {
                LensView(layer: lens.preview).transition(.opacity)
            } else {
                Text("Starting the camera…").font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
            }
        }
        .frame(maxWidth: .infinity).frame(height: pictureHeight)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityLabel(camera.photo == nil ? "What the camera sees" : "Your photo")
    }

    private var chooser: some View {
        Menu {
            ForEach(camera.cameras) { one in
                Toggle(one.name, isOn: Binding(get: { camera.current == one.id }, set: { _ in camera.choose(one.id) }))
            }
        } label: {
            HStack(spacing: 5) {
                Text(camera.cameras.first { $0.id == camera.current }?.name ?? "Camera").font(.geist(12, .medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Theme.inkSecondary.color).frame(height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Choose a camera").accessibilityLabel("Camera")
    }
}

private struct CameraButton: ButtonStyle {
    let main: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.geist(12.5, .medium)).fixedSize()
            .foregroundStyle(main ? Theme.cardSolid.color : Theme.ink.color)
            .padding(.horizontal, 13).frame(height: 30)
            .background(Capsule(style: .circular).fill(main ? Theme.ink.color : Theme.cardFill.color))
            .contentShape(Capsule(style: .circular))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !Motion.reduceMotion ? Motion.pressScale : 1)
            .animation(Motion.animation(Motion.small), value: configuration.isPressed)
    }
}

/// Shows the camera's own layer.
private struct LensView: NSViewRepresentable {
    let layer: CALayer

    final class Host: NSView {
        var shown: CALayer? {
            didSet {
                guard shown !== oldValue else { return }
                oldValue?.removeFromSuperlayer()
                if let shown { layer?.addSublayer(shown) }
                needsLayout = true
            }
        }
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shown?.frame = bounds
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Host {
        let host = Host(frame: .zero)
        host.shown = layer
        return host
    }
    func updateNSView(_ host: Host, context: Context) { host.shown = layer }
}
