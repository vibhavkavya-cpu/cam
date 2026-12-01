import Foundation
import AVFoundation
import CoreGraphics

enum SensorProfile: String, CaseIterable, Identifiable {
    case rawZero = "RAW"
    case iphone5c = "5c"
    case iphone6s = "6s"
    
    var id: String { rawValue }
    
    var subtitle: String {
        switch self {
        case .rawZero: return "Zero-ISP Linear"
        case .iphone5c: return "2013 • 8MP f/2.2"
        case .iphone6s: return "2015 • 12MP f/2.2"
        }
    }
}

enum ShootingMode: String, CaseIterable, Identifiable {
    case video = "VIDEO"
    case photo = "PHOTO"
    case square = "SQUARE"
    
    var id: String { rawValue }
}

enum AspectRatioMode: String, CaseIterable, Identifiable {
    case fourThree = "4:3"
    case sixteenNine = "16:9"
    case oneOne = "1:1"
    
    var id: String { rawValue }
    
    var ratio: CGFloat {
        switch self {
        case .fourThree: return 3.0 / 4.0
        case .sixteenNine: return 9.0 / 16.0
        case .oneOne: return 1.0
        }
    }
}

enum OutputFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG"
    case heif = "HEIF"
    case dngRaw = "DNG"
    
    var id: String { rawValue }
}

enum SelfTimerOption: Int, CaseIterable, Identifiable {
    case off = 0
    case three = 3
    case ten = 10
    
    var id: Int { rawValue }
    var label: String { self == .off ? "Off" : "\(rawValue)s" }
}

enum LensChoice: String, CaseIterable, Identifiable {
    case ultraWide = "0.5x"
    case wide = "1x"
    case telephoto = "2x"
    
    var id: String { rawValue }
    
    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultraWide: return .builtInUltraWideCamera
        case .wide: return .builtInWideAngleCamera
        case .telephoto: return .builtInTelephotoCamera
        }
    }
}

enum WhiteBalancePreset: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case daylight = "Daylight"
    case cloudy = "Cloudy"
    case shade = "Shade"
    case tungsten = "Tungsten"
    case fluorescent = "Fluorescent"
    
    var id: String { rawValue }
    
    var kelvin: Float {
        switch self {
        case .auto: return 5200
        case .daylight: return 5200
        case .cloudy: return 6000
        case .shade: return 7000
        case .tungsten: return 3200
        case .fluorescent: return 4000
        }
    }
}

enum ActiveManualControl: String, CaseIterable, Identifiable {
    case iso = "ISO"
    case shutter = "SS"
    case ev = "EV"
    case wb = "WB"
    case focus = "MF"
    
    var id: String { rawValue }
}

struct HistogramData {
    var red: [Float] = Array(repeating: 0, count: 64)
    var green: [Float] = Array(repeating: 0, count: 64)
    var blue: [Float] = Array(repeating: 0, count: 64)
    var luminance: [Float] = Array(repeating: 0, count: 64)
}
