import AppKit
import CoreMedia
import ScreenCaptureKit
import SwiftUI

/// Settings for one preview window.
@MainActor
final class PreviewModel: ObservableObject {
    enum Status: Equatable {
        case starting
        case live
        case needsPermission
        case failed(String)
    }

    @Published var status: Status = .starting
    @Published var showsCursor = true { didSet { if oldValue != showsCursor { restart() } } }
    @Published var framesPerSecond = 30 { didSet { if oldValue != framesPerSecond { restart() } } }
    @Published var floatsOnTop = false { didSet { onFloatChange?(floatsOnTop) } }

    let title: String
    var restart: () -> Void = {}
    var onFloatChange: ((Bool) -> Void)?

    init(title: String) { self.title = title }
}

/// A live picture of one virtual display, through ScreenCaptureKit.
@MainActor
final class PreviewWindowController: NSWindowController, NSWindowDelegate {
    let configID: UUID
    let displayID: CGDirectDisplayID
    let model: PreviewModel
    var onClose: (() -> Void)?

    private let surfaceView = PreviewSurfaceView()
    private var stream: SCStream?
    private let output = PreviewStreamOutput()
    private let streamDelegate = PreviewStreamDelegate()
    /// The one stream start in flight; each restart waits for the last.
    private var startTask: Task<Void, Never>?
    private var isClosed = false
    private let outputQueue = DispatchQueue(label: "Mirage.preview", qos: .userInteractive)

    init(configID: UUID, displayID: CGDirectDisplayID, name: String) {
        self.configID = configID
        self.displayID = displayID
        self.model = PreviewModel(title: name)
        let bounds = CGDisplayBounds(displayID)
        let aspect = bounds.width > 0 && bounds.height > 0 ? bounds.width / bounds.height : 16.0 / 9.0
        let width: CGFloat = aspect >= 1 ? 720 : 420
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: width / aspect + 44),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "\(name) — Preview"
        window.minSize = NSSize(width: 360, height: 260)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("MiragePreview-\(configID.uuidString)")
        super.init(window: window)
        window.delegate = self
        let surface = surfaceView
        window.contentView = NSHostingView(rootView: PreviewContainer(model: model, surface: surface))
        if window.frame.origin == .zero { window.center() }

        output.onFrame = { [weak surface] surfaceRef in
            DispatchQueue.main.async { surface?.show(surfaceRef) }
        }
        streamDelegate.onStop = { [weak self] stopped, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // A late stop from a stream already replaced says nothing
                    // about the current one.
                    guard let self, !self.isClosed, stopped === self.stream else { return }
                    self.stream = nil
                    self.model.status = .failed("Capture stopped: \(error.localizedDescription)")
                }
            }
        }
        model.restart = { [weak self] in self?.restartStream() }
        model.onFloatChange = { [weak window] floats in window?.level = floats ? .floating : .normal }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func start() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        restartStream()
    }

    private func restartStream() {
        let previous = startTask
        previous?.cancel()
        startTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, !self.isClosed else { return }
            await self.startStream()
        }
    }

    private func startStream() async {
        if let stream {
            self.stream = nil
            try? await stream.stopCapture()
        }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            model.status = .needsPermission
            return
        }
        model.status = .starting
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                model.status = .failed("The display isn't available to capture.")
                return
            }
            // Leave Mirage's own windows out, so a preview sitting on the
            // display it shows doesn't feed back into itself.
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == getpid() }
            let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = max(2, Int(CGFloat(display.width) * scale))
            configuration.height = max(2, Int(CGFloat(display.height) * scale))
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(model.framesPerSecond))
            configuration.showsCursor = model.showsCursor
            configuration.pixelFormat = kCVPixelFormatType_32BGRA
            configuration.queueDepth = 4
            let stream = SCStream(filter: filter, configuration: configuration, delegate: streamDelegate)
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: outputQueue)
            try await stream.startCapture()
            // Closed or restarted while starting: don't keep this one.
            if isClosed || Task.isCancelled {
                try? await stream.stopCapture()
                return
            }
            self.stream = stream
            model.status = .live
        } catch {
            model.status = .failed(error.localizedDescription)
        }
    }

    func stop() {
        isClosed = true
        startTask?.cancel()
        guard let stream else { return }
        self.stream = nil
        Task { try? await stream.stopCapture() }
    }

    func windowWillClose(_ notification: Notification) {
        stop()
        onClose?()
    }
}

private final class PreviewStreamDelegate: NSObject, SCStreamDelegate {
    var onStop: ((SCStream, Error) -> Void)?

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop?(stream, error)
    }
}

private final class PreviewStreamOutput: NSObject, SCStreamOutput {
    var onFrame: ((IOSurfaceRef) -> Void)?

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: rawStatus) == .complete,
              let pixelBuffer = sampleBuffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue()
        else { return }
        onFrame?(surface)
    }
}

/// Shows IOSurfaces as layer contents, letterboxed.
final class PreviewSurfaceView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ surface: IOSurfaceRef) {
        layer?.contents = surface
    }
}

private struct SurfaceRepresentable: NSViewRepresentable {
    let view: PreviewSurfaceView
    func makeNSView(context: Context) -> PreviewSurfaceView { view }
    func updateNSView(_ nsView: PreviewSurfaceView, context: Context) {}
}

private struct PreviewContainer: View {
    @ObservedObject var model: PreviewModel
    let surface: PreviewSurfaceView

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                SurfaceRepresentable(view: surface)
                overlay
            }
            Divider()
            HStack(spacing: 16) {
                statusLabel
                Spacer(minLength: 8)
                Toggle("Cursor", isOn: $model.showsCursor)
                    .toggleStyle(.checkbox)
                Toggle("Keep on Top", isOn: $model.floatsOnTop)
                    .toggleStyle(.checkbox)
                Picker("Frame rate", selection: $model.framesPerSecond) {
                    Text("15 fps").tag(15)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                .labelsHidden()
                .fixedSize()
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .frame(height: 43)
        }
        .tint(.mirageAccent)
    }

    @ViewBuilder private var overlay: some View {
        switch model.status {
        case .live, .starting:
            EmptyView()
        case .needsPermission:
            PreviewMessage(
                title: "Screen Recording permission needed",
                message: "Mirage needs it to show what's on the virtual display. Turn Mirage on in Privacy & Security › Screen & System Audio Recording, then reopen the preview.",
                action: ("Open Privacy Settings", {
                    let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
                    NSWorkspace.shared.open(url)
                })
            )
        case .failed(let message):
            PreviewMessage(title: "Can't show the display", message: message, action: ("Try Again", model.restart))
        }
    }

    @ViewBuilder private var statusLabel: some View {
        switch model.status {
        case .starting: Label("Starting…", systemImage: "hourglass").foregroundStyle(.secondary)
        case .live: Label("Live", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(.secondary)
        case .needsPermission: Label("No permission", systemImage: "lock").foregroundStyle(.secondary)
        case .failed: Label("Stopped", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        }
    }
}

private struct PreviewMessage: View {
    let title: String
    let message: String
    let action: (String, () -> Void)

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.headline)
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
            Button(action.0, action: action.1)
                .padding(.top, 4)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(24)
    }
}
