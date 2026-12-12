import SwiftUI
import AVFoundation
import UIKit
import DealCore

/// 扫粒子码进房间（v12 Join）：整屏相机，对准朋友屏幕上的粒子云；认出房间号就直接入座
struct ScanView: View {
    @Environment(AppModel.self) private var app
    @State private var scanner: PairScanner?
    @State private var camState: PairScanner.CamState = .starting
    @State private var denied = false
    @State private var unavailable = false
    @State private var found: String?
    @State private var torch = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scanner {
                PairCameraPreview(scanner: scanner, state: camState).ignoresSafeArea()
            }
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack {
                    RoundButton(symbol: "xmark", label: "关闭") { close() }
                    Spacer()
                    if scanner?.camera?.hasTorch == true {
                        RoundButton(symbol: torch ? "flashlight.on.fill" : "flashlight.off.fill", label: "手电筒") { toggleTorch() }
                    }
                }
                .padding(.top, 8)
                VStack(spacing: 8) {
                    Text("对准对方屏幕上的粒子云").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text(statusText).font(.ui(15)).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
                }
                .padding(.top, 18)
                Spacer()
                viewfinder
                Spacer()
                if let found {
                    foundToast(found).transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let e = app.error {
                    NoteLabel(text: e)
                }
                Button("扫不出来？输房间号") { close() }
                    .font(.ui(16))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
                    .padding(.vertical, 12)
            }
            .padding(.horizontal, 20)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: found)
        .task { await startCamera() }
        .onDisappear {
            scanner?.onResult = nil
            scanner?.onState = nil
            scanner?.stop()
            setTorch(false)
        }
    }

    private var statusText: String {
        if denied { return "没有相机权限：到「设置」里允许 Monopoly Deal 使用相机" }
        if unavailable { return "这台设备用不了扫码，请输房间号" }
        switch camState {
        case .starting: return "正在打开相机…"
        case .running: return "离 20–40 厘米最好认"
        case .noCamera: return "没找到相机"
        case .paused(let why), .failed(let why): return why
        }
    }

    private var viewfinder: some View {
        ZStack {
            // 四个角的取景框
            Bracket()
                .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .frame(width: 280, height: 280)
                .scaleEffect(pulse ? 1.03 : 1)
            Circle()
                .trim(from: 0, to: 0.18)
                .stroke(Theme.goldHi, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .frame(width: 232, height: 232)
                .rotationEffect(.degrees(pulse ? 360 : 0))
                .opacity(found == nil && camState == .running ? 1 : 0)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityHidden(true)
    }

    private func foundToast(_ code: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(Theme.emerald)
            VStack(alignment: .leading, spacing: 2) {
                Text("找到啦！").font(.ui(17, .semibold))
                Text("房间 \(code) · 正在入座").font(.ui(13)).foregroundStyle(Theme.ink2)
            }
            Spacer()
            ProgressView().tint(Theme.ink2)
        }
        .foregroundStyle(Theme.ink)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.paper))
        .shadow(color: .black.opacity(0.3), radius: 20, y: 12)
    }

    private func startCamera() async {
        if !PairScanner.authorized, !(await PairScanner.requestAccess()) { denied = true; return }
        guard let s = await PairScanner.shared() else { unavailable = true; return }
        scanner = s
        s.onState = { camState = $0 }
        s.onResult = { id, secret in handle(id: id, secret: secret) }
        s.start()
    }

    private func handle(id: UInt32, secret: UInt32) {
        // 不是房间的粒子码（比如登录用的）、或者读错了：记下它，接着扫
        guard found == nil, let code = RoomPairCode.decode(id: id, secret: secret) else {
            scanner?.resume(skipping: id, secret: secret)
            return
        }
        Haptics.success()
        found = code
        app.error = nil
        Task {
            let ok = await app.join(code)
            if !ok {
                found = nil
                scanner?.resume(skipping: id, secret: secret)
            }
        }
    }

    private func close() {
        scanner?.stop()
        app.error = nil
        app.screen = .home
    }

    private func toggleTorch() {
        torch.toggle()
        setTorch(torch)
    }

    private func setTorch(_ on: Bool) {
        guard let cam = scanner?.camera, cam.hasTorch, (try? cam.lockForConfiguration()) != nil else { return }
        cam.torchMode = on ? .on : .off
        cam.unlockForConfiguration()
    }
}

/// 取景框的四个角
private struct Bracket: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = r.width * 0.2, c: CGFloat = 20
        // 左上
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        // 右上
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        // 右下
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        // 左下
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}

/// 相机预览（取自 cuven-pairing 的 PairCameraPreview）：预览层转到和屏幕一致的方向（Duo 内屏横拿时不歪）
struct PairCameraPreview: UIViewRepresentable {
    let scanner: PairScanner
    var state: PairScanner.CamState = .starting

    final class V: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        weak var scanner: PairScanner?
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var watch: NSKeyValueObservation?

        func syncRotation() {
            guard rotation == nil, let cam = scanner?.camera else { return }
            let rc = AVCaptureDevice.RotationCoordinator(device: cam, previewLayer: preview)
            rotation = rc
            watch = rc.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] rc, _ in
                let a = rc.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async {
                    guard let c = self?.preview.connection, c.isVideoRotationAngleSupported(a) else { return }
                    c.videoRotationAngle = a
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            syncRotation()
        }
    }

    func makeUIView(context: Context) -> V {
        let v = V()
        v.backgroundColor = .black
        v.scanner = scanner
        v.preview.session = scanner.session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: V, context: Context) {
        if state == .running { v.syncRotation() }
    }
}
