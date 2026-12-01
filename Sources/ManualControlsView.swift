import SwiftUI

struct ManualControlsView: View {
    @ObservedObject var engine: CameraEngine
    @State private var selectedTab: ActiveManualControl = .iso
    
    private let iosYellow = Color(red: 1.0, green: 0.8, blue: 0.0)
    
    var body: some View {
        VStack(spacing: 10) {
            Group {
                switch selectedTab {
                case .iso:
                    isoControl
                case .shutter:
                    shutterControl
                case .ev:
                    evControl
                case .wb:
                    wbControl
                case .focus:
                    focusControl
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            
            HStack(spacing: 6) {
                ForEach(ActiveManualControl.allCases) { control in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            selectedTab = control
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(control.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(selectedTab == control ? .black : .gray)
                            Text(telemetryLabel(for: control))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(selectedTab == control ? .black : (isManual(control) ? iosYellow : .white))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(selectedTab == control ? iosYellow : Color.white.opacity(0.1))
                        .cornerRadius(6)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.88))
    }
    
    private func telemetryLabel(for control: ActiveManualControl) -> String {
        switch control {
        case .iso:
            return "\(Int(engine.isoValue))"
        case .shutter:
            return formatShutter(engine.shutterSpeedSeconds)
        case .ev:
            return String(format: "%+.1f", engine.evBias)
        case .wb:
            return engine.isAutoWB ? "AUTO" : "\(Int(engine.kelvin))K"
        case .focus:
            return engine.isAutoFocus ? "AF" : String(format: "%.2f", engine.focusPosition)
        }
    }
    
    private func isManual(_ control: ActiveManualControl) -> Bool {
        switch control {
        case .iso, .shutter: return !engine.isAutoExposure
        case .ev: return abs(engine.evBias) > 0.05
        case .wb: return !engine.isAutoWB
        case .focus: return !engine.isAutoFocus
        }
    }
    
    private func formatShutter(_ seconds: Double) -> String {
        if seconds >= 1.0 { return String(format: "%.1fs", seconds) }
        let denom = Int(round(1.0 / max(seconds, 0.000125)))
        return "1/\(denom)"
    }
    
    private var isoControl: some View {
        HStack(spacing: 12) {
            autoButton(isActive: engine.isAutoExposure) {
                engine.setAutoExposure()
            }
            Slider(
                value: Binding(
                    get: { engine.isoValue },
                    set: { engine.updateManualExposure(iso: $0) }
                ),
                in: engine.minISO...min(engine.maxISO, 3200)
            )
            .tint(iosYellow)
            Text("ISO \(Int(engine.isoValue))")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(iosYellow)
                .frame(width: 72, alignment: .trailing)
        }
    }
    
    private var shutterControl: some View {
        HStack(spacing: 12) {
            autoButton(isActive: engine.isAutoExposure) {
                engine.setAutoExposure()
            }
            Slider(
                value: Binding(
                    get: { log2(max(engine.shutterSpeedSeconds, 1.0 / 8000.0)) },
                    set: { engine.updateManualExposure(shutterSeconds: pow(2.0, $0)) }
                ),
                in: log2(engine.minShutterSeconds)...log2(engine.maxShutterSeconds)
            )
            .tint(iosYellow)
            Text(formatShutter(engine.shutterSpeedSeconds))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(iosYellow)
                .frame(width: 64, alignment: .trailing)
        }
    }
    
    private var evControl: some View {
        HStack(spacing: 12) {
            Button("RESET") {
                engine.setExposureBias(0)
            }
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.15))
            .foregroundColor(.white)
            .cornerRadius(4)
            
            Slider(
                value: Binding(
                    get: { engine.evBias },
                    set: { engine.setExposureBias($0) }
                ),
                in: engine.minEV...engine.maxEV,
                step: 0.1
            )
            .tint(iosYellow)
            
            Text(String(format: "%+.1f EV", engine.evBias))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(iosYellow)
                .frame(width: 68, alignment: .trailing)
        }
    }
    
    private var wbControl: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WhiteBalancePreset.allCases) { preset in
                        Button(preset.rawValue) {
                            engine.applyWhiteBalancePreset(preset)
                        }
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(engine.wbPreset == preset ? iosYellow : Color.white.opacity(0.12))
                        .foregroundColor(engine.wbPreset == preset ? .black : .white)
                        .cornerRadius(4)
                    }
                }
            }
            HStack(spacing: 8) {
                Text("2500K").font(.system(size: 9, design: .monospaced)).foregroundColor(.gray)
                Slider(
                    value: Binding(
                        get: { engine.kelvin },
                        set: { engine.updateManualWhiteBalance(kelvin: $0) }
                    ),
                    in: 2500...8500,
                    step: 50
                )
                .tint(iosYellow)
                Text("\(Int(engine.kelvin))K")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(iosYellow)
                    .frame(width: 48, alignment: .trailing)
            }
        }
    }
    
    private var focusControl: some View {
        HStack(spacing: 10) {
            autoButton(isActive: engine.isAutoFocus) {
                engine.setAutoFocus()
            }
            Slider(
                value: Binding(
                    get: { engine.focusPosition },
                    set: { engine.updateManualFocus(position: $0) }
                ),
                in: 0.0...1.0
            )
            .tint(iosYellow)
            
            Button {
                engine.focusPeakingEnabled.toggle()
            } label: {
                Text("PEAK")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(engine.focusPeakingEnabled ? iosYellow : Color.white.opacity(0.15))
                    .foregroundColor(engine.focusPeakingEnabled ? .black : .white)
                    .cornerRadius(4)
            }
        }
    }
    
    private func autoButton(isActive: Bool, action: @escaping () -> Void) -> some View {
        Button("AUTO", action: action)
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isActive ? iosYellow : Color.white.opacity(0.15))
            .foregroundColor(isActive ? .black : .white)
            .cornerRadius(4)
    }
}

struct HistogramOverlayView: View {
    let data: HistogramData
    
    var body: some View {
        Canvas { context, size in
            let stepX = size.width / CGFloat(max(data.luminance.count - 1, 1))
            
            func drawChannel(_ values: [Float], color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, val) in values.enumerated() {
                    let x = CGFloat(index) * stepX
                    let y = size.height * (1.0 - CGFloat(val))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            
            drawChannel(data.red, color: Color.red.opacity(0.35))
            drawChannel(data.green, color: Color.green.opacity(0.35))
            drawChannel(data.blue, color: Color.blue.opacity(0.35))
            drawChannel(data.luminance, color: Color.white.opacity(0.45))
        }
        .frame(width: 108, height: 48)
        .background(Color.black.opacity(0.65))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.25), lineWidth: 0.5))
        .cornerRadius(4)
    }
}
