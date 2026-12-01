import SwiftUI
import AVFoundation

struct CameraView: View {
    @StateObject private var engine = CameraEngine()
    @State private var showManualDrawer: Bool = true
    @State private var showSecondaryTools: Bool = false
    @State private var shutterPressed: Bool = false
    @State private var screenFlashOpacity: Double = 0.0
    @State private var tapReticleLocation: CGPoint? = nil
    @State private var showReticle: Bool = false
    
    private let iosYellow = Color(red: 1.0, green: 0.8, blue: 0.0)
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack(spacing: 0) {
                topToolbar
                
                if showSecondaryTools {
                    secondaryToolbar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                GeometryReader { geo in
                    let effectiveAspect: AspectRatioMode = (engine.shootingMode == .square) ? .oneOne : engine.aspectRatio
                    let vfHeight = min(geo.size.height, geo.size.width / effectiveAspect.ratio)
                    
                    ZStack {
                        MetalPreviewView(ciImage: engine.currentPreviewImage)
                            .frame(width: geo.size.width, height: vfHeight)
                            .clipped()
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                handleTapToFocus(at: location, in: CGSize(width: geo.size.width, height: vfHeight))
                            }
                            .onLongPressGesture(minimumDuration: 0.5) {
                                if let loc = tapReticleLocation {
                                    let norm = CGPoint(x: loc.x / geo.size.width, y: loc.y / vfHeight)
                                    engine.tapToFocus(at: norm, lock: true)
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                            }
                        
                        if engine.showGrid {
                            RuleOfThirdsGrid()
                                .frame(width: geo.size.width, height: vfHeight)
                                .allowsHitTesting(false)
                        }
                        
                        HorizonLevelOverlay(angleRadians: engine.horizonAngleRadians, isLevel: engine.isLevel)
                            .allowsHitTesting(false)
                        
                        if showReticle, let loc = tapReticleLocation {
                            FocusReticleView(evBias: $engine.evBias, onEVChange: { newEV in
                                engine.setExposureBias(newEV)
                            })
                            .position(loc)
                        }
                        
                        if engine.isAEAFSelectedLocked {
                            VStack {
                                Text("AE/AF LOCK")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(iosYellow)
                                    .cornerRadius(3)
                                    .padding(.top, 10)
                                Spacer()
                            }
                        }
                        
                        VStack {
                            HStack {
                                if engine.showHistogram {
                                    HistogramOverlayView(data: engine.histogram)
                                        .padding(10)
                                }
                                Spacer()
                                if let count = engine.timerCountdown {
                                    Text("\(count)")
                                        .font(.system(size: 56, weight: .thin))
                                        .foregroundColor(iosYellow)
                                        .padding()
                                }
                            }
                            Spacer()
                            
                            if !engine.isFrontCamera && engine.availableLenses.count > 1 {
                                HStack(spacing: 8) {
                                    ForEach(engine.availableLenses) { lens in
                                        Button {
                                            engine.switchLens(to: lens)
                                        } label: {
                                            Text(lens.rawValue)
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(engine.activeLens == lens ? iosYellow : .white)
                                                .frame(width: 32, height: 32)
                                                .background(Color.black.opacity(0.65))
                                                .clipShape(Circle())
                                                .overlay(
                                                    Circle().stroke(engine.activeLens == lens ? iosYellow : Color.white.opacity(0.3), lineWidth: 1)
                                                )
                                        }
                                    }
                                }
                                .padding(.bottom, 10)
                            }
                        }
                        .frame(width: geo.size.width, height: vfHeight)
                        
                        if engine.isCapturingBurst {
                            VStack {
                                Spacer()
                                Text("BURST \(engine.burstCount)")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(iosYellow)
                                    .cornerRadius(12)
                                    .padding(.bottom, 48)
                            }
                        }
                        
                        Color.black
                            .opacity(screenFlashOpacity)
                            .frame(width: geo.size.width, height: vfHeight)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                
                if showManualDrawer {
                    ManualControlsView(engine: engine)
                }
                
                bottomDeck
            }
        }
        .statusBarHidden(true)
    }
    
    private var topToolbar: some View {
        HStack {
            Button {
                cycleFlashMode()
            } label: {
                Image(systemName: flashIconName)
                    .font(.system(size: 16))
                    .foregroundColor(engine.flashMode == .on ? iosYellow : .white)
            }
            .frame(width: 36, height: 36)
            
            Spacer()
            
            HStack(spacing: 2) {
                ForEach(SensorProfile.allCases) { profile in
                    Button {
                        engine.sensorProfile = profile
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Text(profile.rawValue)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(engine.sensorProfile == profile ? iosYellow : Color.clear)
                            .foregroundColor(engine.sensorProfile == profile ? .black : .white)
                            .cornerRadius(12)
                    }
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.14))
            .cornerRadius(14)
            
            Spacer()
            
            Button {
                let all = SelfTimerOption.allCases
                if let idx = all.firstIndex(of: engine.selfTimer) {
                    engine.selfTimer = all[(idx + 1) % all.count]
                }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "timer")
                    if engine.selfTimer != .off {
                        Text(engine.selfTimer.label).font(.system(size: 11, weight: .bold))
                    }
                }
                .font(.system(size: 16))
                .foregroundColor(engine.selfTimer != .off ? iosYellow : .white)
            }
            .frame(height: 36)
            
            Spacer()
            
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showSecondaryTools.toggle()
                }
            } label: {
                Image(systemName: showSecondaryTools ? "chevron.up.circle.fill" : "slider.horizontal.3")
                    .font(.system(size: 16))
                    .foregroundColor(showSecondaryTools ? iosYellow : .white)
            }
            .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Color.black)
    }
    
    private var secondaryToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Button {
                    let all = OutputFormat.allCases
                    if let idx = all.firstIndex(of: engine.outputFormat) {
                        engine.outputFormat = all[(idx + 1) % all.count]
                    }
                } label: {
                    toolBadge(title: engine.outputFormat.rawValue, active: engine.outputFormat == .dngRaw)
                }
                
                Button {
                    let all = AspectRatioMode.allCases
                    if let idx = all.firstIndex(of: engine.aspectRatio) {
                        engine.aspectRatio = all[(idx + 1) % all.count]
                    }
                } label: {
                    toolBadge(title: engine.aspectRatio.rawValue, active: engine.aspectRatio != .fourThree)
                }
                
                Button { engine.showGrid.toggle() } label: {
                    toolBadge(title: "GRID", active: engine.showGrid)
                }
                
                Button { engine.showHistogram.toggle() } label: {
                    toolBadge(title: "HIST", active: engine.showHistogram)
                }
                
                Button { engine.zebraEnabled.toggle() } label: {
                    toolBadge(title: "ZEBRA", active: engine.zebraEnabled)
                }
                
                Button { engine.toggleTorch() } label: {
                    toolBadge(title: "TORCH", active: engine.isTorchOn)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(Color.black.opacity(0.95))
    }
    
    private func toolBadge(title: String, active: Bool) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? iosYellow : Color.white.opacity(0.14))
            .foregroundColor(active ? .black : .white)
            .cornerRadius(4)
    }
    
    private var bottomDeck: some View {
        VStack(spacing: 12) {
            if engine.isRecordingVideo {
                Text(formatDuration(engine.recordingDuration))
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundColor(.red)
            } else {
                HStack(spacing: 26) {
                    ForEach(ShootingMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                engine.shootingMode = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 12, weight: engine.shootingMode == mode ? .bold : .regular))
                                .tracking(1.1)
                                .foregroundColor(engine.shootingMode == mode ? iosYellow : .white.opacity(0.75))
                        }
                    }
                }
            }
            
            HStack {
                Button {
                    if let url = URL(string: "photos-redirect://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Group {
                        if let thumb = engine.lastCapturedThumbnail {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.white.opacity(0.15)
                        }
                    }
                    .frame(width: 46, height: 46)
                    .cornerRadius(4)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.3), lineWidth: 1))
                }
                
                Spacer()
                
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 72, height: 72)
                    
                    if engine.shootingMode == .video {
                        RoundedRectangle(cornerRadius: engine.isRecordingVideo ? 6 : 30)
                            .fill(Color.red)
                            .frame(
                                width: engine.isRecordingVideo ? 28 : 58,
                                height: engine.isRecordingVideo ? 28 : 58
                            )
                            .animation(.easeInOut(duration: 0.18), value: engine.isRecordingVideo)
                    } else {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 58, height: 58)
                            .scaleEffect(shutterPressed ? 0.88 : 1.0)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !shutterPressed {
                                shutterPressed = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        }
                        .onEnded { _ in
                            shutterPressed = false
                            if engine.isCapturingBurst {
                                engine.stopBurstCapture()
                            } else {
                                triggerShutterWithFeedback()
                            }
                        }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.45)
                        .onEnded { _ in
                            if engine.shootingMode != .video {
                                engine.startBurstCapture()
                            }
                        }
                )
                
                Spacer()
                
                HStack(spacing: 14) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showManualDrawer.toggle()
                        }
                    } label: {
                        Text("PRO")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(showManualDrawer ? .black : iosYellow)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(showManualDrawer ? iosYellow : Color.white.opacity(0.14))
                            .cornerRadius(4)
                    }
                    
                    Button {
                        engine.toggleFrontBackCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 20))
                            .foregroundColor(.white)
                    }
                }
            }
            .padding(.horizontal, 22)
        }
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(Color.black)
    }
    
    private func triggerShutterWithFeedback() {
        if engine.shootingMode != .video && engine.selfTimer == .off {
            screenFlashOpacity = 0.85
            withAnimation(.easeOut(duration: 0.15)) {
                screenFlashOpacity = 0.0
            }
        }
        engine.triggerShutter()
    }
    
    private func handleTapToFocus(at location: CGPoint, in size: CGSize) {
        tapReticleLocation = location
        showReticle = true
        let normalized = CGPoint(x: location.x / size.width, y: location.y / size.height)
        engine.tapToFocus(at: normalized, lock: false)
    }
    
    private func cycleFlashMode() {
        switch engine.flashMode {
        case .off: engine.flashMode = .auto
        case .auto: engine.flashMode = .on
        case .on: engine.flashMode = .off
        @unknown default: engine.flashMode = .off
        }
    }
    
    private var flashIconName: String {
        switch engine.flashMode {
        case .off: return "bolt.slash.fill"
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        @unknown default: return "bolt.slash.fill"
        }
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

struct FocusReticleView: View {
    @Binding var evBias: Float
    let onEVChange: (Float) -> Void
    private let iosYellow = Color(red: 1.0, green: 0.8, blue: 0.0)
    
    var body: some View {
        HStack(spacing: 12) {
            Rectangle()
                .stroke(iosYellow, lineWidth: 1.5)
                .frame(width: 74, height: 74)
            
            VStack(spacing: 4) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 14))
                    .foregroundColor(iosYellow)
                
                ZStack(alignment: .center) {
                    Rectangle()
                        .fill(iosYellow.opacity(0.45))
                        .frame(width: 1.5, height: 84)
                    
                    Circle()
                        .fill(iosYellow)
                        .frame(width: 12, height: 12)
                        .offset(y: CGFloat(-evBias / 2.0) * 38.0)
                }
                .frame(width: 24, height: 84)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let normalized = Float(-value.translation.height / 42.0)
                            onEVChange(min(max(normalized, -2.0), 2.0))
                        }
                )
            }
        }
    }
}

struct RuleOfThirdsGrid: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: w / 3, y: 0))
                path.addLine(to: CGPoint(x: w / 3, y: h))
                path.move(to: CGPoint(x: 2 * w / 3, y: 0))
                path.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                path.move(to: CGPoint(x: 0, y: h / 3))
                path.addLine(to: CGPoint(x: w, y: h / 3))
                path.move(to: CGPoint(x: 0, y: 2 * h / 3))
                path.addLine(to: CGPoint(x: w, y: 2 * h / 3))
            }
            .stroke(Color.white.opacity(0.35), lineWidth: 0.6)
        }
    }
}

struct HorizonLevelOverlay: View {
    let angleRadians: Double
    let isLevel: Bool
    private let iosYellow = Color(red: 1.0, green: 0.8, blue: 0.0)
    
    var body: some View {
        HStack(spacing: 40) {
            Rectangle()
                .fill(isLevel ? iosYellow : Color.white.opacity(0.6))
                .frame(width: 28, height: 1.5)
            Rectangle()
                .fill(isLevel ? iosYellow : Color.white.opacity(0.6))
                .frame(width: 28, height: 1.5)
        }
        .rotationEffect(.radians(-angleRadians))
    }
}

@main
struct RetroCamApp: App {
    var body: some Scene {
        WindowGroup {
            CameraView()
                .preferredColorScheme(.dark)
        }
    }
}
