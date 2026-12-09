@preconcurrency import AVFoundation
import CoreImage.CIFilterBuiltins
import CoreTransferable
import UniformTypeIdentifiers
import PhotosUI
import SwiftUI
import Vision

private struct ShareableQR: Transferable {
    let bytes: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.bytes }
    }
}

struct ChatQRCodeCard: View {
    let code: ChatQRCode

    var body: some View {
        if let value = try? code.encoded(), let image = ChatQRImage.render(value) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 260)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(code.kind == .contact ? "My contact QR code" : "Invitation QR code")
            if let png = image.pngData() {
                ShareLink(item: ShareableQR(bytes: png),
                          preview: SharePreview("Kinlofolio QR code", image: Image(uiImage: image)))
            }
        }
    }
}

struct AddChatView: View {
    let serverAllowed: Bool
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scanned: ChatQRCode?
    @State private var displayed: ChatQRCode?
    @State private var scanning = false
    @State private var photo: PhotosPickerItem?
    @State private var title = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let displayed {
                    Section("Chat invitation") {
                        Label("Sent to Invitations in Chats", systemImage: "checkmark.circle")
                        DisclosureGroup("Show invitation QR code") {
                            ChatQRCodeCard(code: displayed)
                        }
                            .font(.footnote)
                        Button("Back to QR options") { self.displayed = nil }
                    }
                } else if let scanned {
                    Section(scanned.kind == .contact ? "Verify contact" : "Join chat") {
                        if let peer = try? TestDeviceIdentity.PublicKey(encoded: scanned.key) {
                            LabeledContent("Peer fingerprint") {
                                Text(peer.fingerprint)
                                    .font(.footnote.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                        Text("Confirm this code came directly from the device you trust.")
                            .font(.footnote)
                        if scanned.kind == .contact {
                            TextField("Chat name", text: $title)
                            Button("Create chat and send invitation") { accept(scanned) }
                                .disabled(working || !serverAllowed ||
                                          title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        } else {
                            if let name = scanned.acceptedChatName { LabeledContent("Chat name", value: name) }
                            Button("Join chat") { accept(scanned) }
                                .disabled(working || !serverAllowed)
                        }
                        Button("Scan a different code") {
                            self.scanned = nil
                            error = nil
                        }
                        .disabled(working)
                    }
                } else {
                    Section {
                        Button("Scan QR code", systemImage: "qrcode.viewfinder") {
                            error = nil
                            scanning = true
                        }
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Scan QR from a photo", systemImage: "photo")
                        }
                        NavigationLink {
                            CreateChatGroupView(serverAllowed: serverAllowed) {
                                onSaved()
                                dismiss()
                            }
                        } label: {
                            Label("Create a group", systemImage: "person.3")
                        }
                    }
                    .disabled(working)
                }
                if working { SwiftUI.ProgressView() }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .navigationTitle("Add chat")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(working)
                }
            }
        }
        .interactiveDismissDisabled(working)
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairedChatQRScanner { value in
                    scanning = false
                    inspect(value)
                } onError: { reason in
                    scanning = false
                    error = reason
                }
                .navigationTitle("Scan QR code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scanning = false }
                    }
                }
            }
        }
        .task(id: photo) {
            guard let photo else { return }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self)
                else { throw PairedChats.Failure.invalidCode }
                let value = try await Task.detached(priority: .userInitiated) {
                    try ChatQRImage.read(data)
                }.value
                try Task.checkCancellation()
                inspect(value)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if self.photo == photo { self.photo = nil }
        }
    }

    private func inspect(_ value: String) {
        do {
            scanned = try ChatQRCode.decode(value)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func accept(_ code: ChatQRCode) {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                if code.kind == .contact {
                    displayed = try await PairedChats.create(title: title, contact: code)
                    scanned = nil
                    onSaved()
                } else {
                    try await PairedChats.join(code)
                    onSaved()
                    dismiss()
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

}

@MainActor
enum ChatQRImage {
    static func render(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }
        let square = code.extent.insetBy(dx: -4, dy: -4)
        let padded = code.composited(over: CIImage(color: .white).cropped(to: square))
        let scaled = padded.transformed(by: .init(scaleX: 8, y: 8))
        guard let rendered = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: rendered)
    }

    nonisolated static func read(_ data: Data) throws -> String {
        guard data.count <= 40_000_000 else { throw PairedChats.Failure.invalidCode }
        let candidates: [String]
        #if targetEnvironment(simulator)
        // Some simulator runtimes cannot create Vision's barcode inference context.
        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: context,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        else { throw PairedChats.Failure.invalidCode }
        candidates = detector.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #else
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(data: data).perform([request])
        candidates = request.results?.compactMap(\.payloadStringValue) ?? []
        #endif
        guard let value = candidates.first(where: { (try? ChatQRCode.decode($0)) != nil })
        else { throw PairedChats.Failure.invalidCode }
        return value
    }
}

private struct PairedChatQRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> CameraScannerController {
        CameraScannerController(onCode: onCode, onError: onError)
    }

    func updateUIViewController(_ controller: CameraScannerController, context: Context) {}
}

private final class CameraScannerController: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    private let camera = AVCaptureSession()
    private let worker = DispatchQueue(label: "ca.kinlofolio.qr-camera")
    private let onCode: (String) -> Void
    private let onError: (String) -> Void
    private var preview: AVCaptureVideoPreviewLayer?
    private var running = false
    private var emitted = false

    init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        self.onCode = onCode
        self.onError = onError
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard preview == nil else { return }
        Task {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard viewIfLoaded?.window != nil, !isBeingDismissed else { return }
            guard granted else {
                onError("Camera access is off. Allow it in iOS Settings or scan a photo of the code.")
                return
            }
            configure()
        }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            onError("No camera is available. Scan a photo of the code instead.")
            return
        }

        let output = AVCaptureMetadataOutput()
        guard camera.canAddInput(input), camera.canAddOutput(output) else {
            onError("Could not start the QR scanner.")
            return
        }
        camera.beginConfiguration()
        camera.addInput(input)
        camera.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        camera.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: camera)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        running = true
        worker.async { [camera] in camera.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if running {
            running = false
            worker.async { [camera] in camera.stopRunning() }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !emitted,
              let text = metadataObjects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first
        else { return }
        emitted = true
        onCode(text)
    }
}

private struct CreateChatGroupView: View {
    let serverAllowed: Bool
    let onCreated: () -> Void
    @State private var peers: [GroupChatMembership.Peer] = []
    @State private var selection: Set<String> = []
    @State private var working = false
    @State private var error: String?
    @State private var undelivered = 0

    var body: some View {
        List {
            if peers.isEmpty {
                ContentUnavailableView("No peers available", systemImage: "person.2",
                    description: Text("Create private chats by scanning contact QR codes to add peers."))
            } else {
                Section {
                    ForEach(peers) { peer in
                        Button {
                            if selection.contains(peer.id) { selection.remove(peer.id) }
                            else { selection.insert(peer.id) }
                        } label: {
                            HStack {
                                Text(peer.name)
                                Spacer()
                                if selection.contains(peer.id) { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityAddTraits(selection.contains(peer.id) ? .isSelected : [])
                        .disabled(working || (selection.count == 7 && !selection.contains(peer.id)))
                    }
                } footer: {
                    Text("Choose two to seven peers. You’re included in the group.")
                }
            }
            if !serverAllowed { Text("Switch to Automatic or Server only to create a group.") }
            if working { SwiftUI.ProgressView() }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .navigationTitle("Create a group")
        .navigationBarBackButtonHidden(working)
        .interactiveDismissDisabled(working)
        .toolbar {
            Button("Create") { create() }
                .disabled(working || selection.count < 2 || !serverAllowed)
        }
        .task {
            do { peers = try GroupChatMembership.verifiedPeers() }
            catch { self.error = error.localizedDescription }
        }
        .alert("Group created", isPresented: Binding(get: { undelivered > 0 }, set: { _ in })) {
            Button("Done") { onCreated() }
        } message: {
            Text("Some invitations could not be sent. Use Members in Chat settings to resend them.")
        }
    }

    private func create() {
        working = true
        error = nil
        let selected = peers.filter { selection.contains($0.id) }
        Task {
            defer { working = false }
            do {
                let failures = try await GroupChatMembership.create(with: selected)
                if failures == 0 { onCreated() }
                else { undelivered = failures }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

struct AddChatMemberView: View {
    let room: PairedChats.Room
    let serverAllowed: Bool
    let onChange: () -> Void
    @State private var peers: [GroupChatMembership.Peer] = []
    @State private var code: ChatQRCode?
    @State private var error: String?
    @State private var working = false
    @State private var candidate: GroupChatMembership.Peer?
    @State private var delivered = false

    var body: some View {
        List {
            if let code, let value = try? code.encoded(), let image = ChatQRImage.render(value) {
                if delivered {
                    Label("Sent to Invitations in Chats", systemImage: "checkmark.circle")
                }
                Section("Invitation QR code") {
                    Image(uiImage: image)
                        .interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 260).frame(maxWidth: .infinity)
                        .accessibilityLabel("Group invitation QR code")
                    if let bytes = image.pngData() {
                        ShareLink(item: ShareableQR(bytes: bytes),
                                  preview: SharePreview("Kinlofolio invitation", image: Image(uiImage: image)))
                    }
                    Text("The recipient can also scan this QR code in Chats.")
                        .font(.footnote)
                }
            } else if peers.isEmpty, error == nil {
                ContentUnavailableView("No other verified peers", systemImage: "person.badge.plus",
                    description: Text("Create a private chat with another device using its QR code, then return here."))
            } else {
                Section("Verified peers") {
                    ForEach(peers) { peer in
                        Button {
                            candidate = peer
                        } label: {
                            VStack(alignment: .leading) {
                                Text(peer.isMember ? "Resend to \(peer.name)" : peer.name)
                                Text(peer.user).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(working || !serverAllowed)
                    }
                }
            }
            if !serverAllowed {
                Text("Switch to Automatic or Server only to invite a peer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if code != nil, !delivered {
                Button("Retry direct delivery") {
                    guard let code, !working else { return }
                    working = true
                    error = nil
                    Task {
                        defer { working = false }
                        do {
                            try await PairedChats.deliver(code, excluding: room.topic)
                            delivered = true
                        } catch {
                            self.error = "Could not send directly. Retry or share the QR code."
                        }
                    }
                }
                .disabled(working || !serverAllowed)
            }
            if working { SwiftUI.ProgressView() }
            if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Add peers")
        .task {
            do { peers = try GroupChatMembership.peers(for: room) }
            catch { self.error = error.localizedDescription }
        }
        .confirmationDialog("Send chat invitation?", isPresented: Binding(
            get: { candidate != nil }, set: { if !$0 { candidate = nil } }), presenting: candidate) { peer in
                Button("Invite \(peer.name)") { add(peer) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This peer will receive only new messages.")
            }
    }

    private func add(_ peer: GroupChatMembership.Peer) {
        guard serverAllowed, !working else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                let invitation = try await GroupChatMembership.add(peer, to: room)
                code = invitation
                onChange()
                try await PairedChats.deliver(invitation, excluding: room.topic)
                delivered = true
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? "Could not invite this peer."
            }
        }
    }
}
