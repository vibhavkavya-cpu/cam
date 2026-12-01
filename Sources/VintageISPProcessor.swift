import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit

final class VintageISPProcessor {
    static let shared = VintageISPProcessor()
    
    let ciContext: CIContext
    private let device: MTLDevice?
    
    private var peakingKernel: CIKernel?
    private var zebraKernel: CIKernel?
    private var sensorKernel: CIColorKernel?
    
    private init() {
        self.device = MTLCreateSystemDefaultDevice()
        if let device = self.device {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                .cacheIntermediates: false
            ])
        } else {
            self.ciContext = CIContext()
        }
        loadMetalKernels()
    }
    
    private func loadMetalKernels() {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib"),
              let data = try? Data(contentsOf: url) else {
            return
        }
        peakingKernel = try? CIKernel(functionName: "focusPeaking", fromMetalLibraryData: data)
        zebraKernel = try? CIKernel(functionName: "highlightZebra", fromMetalLibraryData: data)
        sensorKernel = try? CIColorKernel(functionName: "vintageSensorGrainAndRolloff", fromMetalLibraryData: data)
    }
    
    func process(
        image: CIImage,
        profile: SensorProfile,
        isLivePreview: Bool = false,
        focusPeakingEnabled: Bool = false,
        zebraEnabled: Bool = false,
        time: Float = 0
    ) -> CIImage {
        var output = image
        
        switch profile {
        case .rawZero:
            output = applyRawZeroProfile(to: output)
        case .iphone5c:
            output = applyIPhone5cProfile(to: output, isLivePreview: isLivePreview)
        case .iphone6s:
            output = applyIPhone6sProfile(to: output, isLivePreview: isLivePreview)
        }
        
        if isLivePreview {
            if focusPeakingEnabled, let kernel = peakingKernel {
                let yellow = CIVector(x: 1.0, y: 0.8, z: 0.0, w: 1.0)
                if let peaked = kernel.apply(extent: output.extent, roiCallback: { _, rect in rect.insetBy(dx: -2, dy: -2) }, arguments: [output, 0.28, yellow]) {
                    output = peaked
                }
            }
            if zebraEnabled, let kernel = zebraKernel {
                if let zebra = kernel.apply(extent: output.extent, roiCallback: { _, rect in rect }, arguments: [output, time]) {
                    output = zebra
                }
            }
        }
        
        return output
    }
    
    private func applyRawZeroProfile(to image: CIImage) -> CIImage {
        let gamma = CIFilter.gammaAdjust()
        gamma.inputImage = image
        gamma.power = 0.96
        return gamma.outputImage ?? image
    }
    
    private func applyIPhone5cProfile(to image: CIImage, isLivePreview: Bool) -> CIImage {
        var current = image
        
        let tempTint = CIFilter.temperatureAndTint()
        tempTint.inputImage = current
        tempTint.neutral = CIVector(x: 6500, y: 0)
        tempTint.targetNeutral = CIVector(x: 6280, y: 6)
        current = tempTint.outputImage ?? current
        
        let toneCurve = CIFilter.toneCurve()
        toneCurve.inputImage = current
        toneCurve.point0 = CGPoint(x: 0.0, y: 0.025)
        toneCurve.point1 = CGPoint(x: 0.25, y: 0.23)
        toneCurve.point2 = CGPoint(x: 0.50, y: 0.52)
        toneCurve.point3 = CGPoint(x: 0.78, y: 0.83)
        toneCurve.point4 = CGPoint(x: 1.0, y: 0.99)
        current = toneCurve.outputImage ?? current
        
        let colorControls = CIFilter.colorControls()
        colorControls.inputImage = current
        colorControls.saturation = 1.04
        colorControls.contrast = 1.03
        current = colorControls.outputImage ?? current
        
        let vignette = CIFilter.vignette()
        vignette.inputImage = current
        vignette.intensity = 0.35
        vignette.radius = 1.8
        current = vignette.outputImage ?? current
        
        if let kernel = sensorKernel {
            let seed = Float.random(in: 0...100)
            if let grained = kernel.apply(extent: current.extent, arguments: [current, 0.024, seed, 0.12]) {
                current = grained
            }
        }
        
        if !isLivePreview {
            let sharpen = CIFilter.unsharpMask()
            sharpen.inputImage = current
            sharpen.radius = 0.8
            sharpen.intensity = 0.25
            current = sharpen.outputImage ?? current
        }
        
        return current
    }
    
    private func applyIPhone6sProfile(to image: CIImage, isLivePreview: Bool) -> CIImage {
        var current = image
        
        let tempTint = CIFilter.temperatureAndTint()
        tempTint.inputImage = current
        tempTint.neutral = CIVector(x: 6500, y: 0)
        tempTint.targetNeutral = CIVector(x: 6380, y: 3)
        current = tempTint.outputImage ?? current
        
        let toneCurve = CIFilter.toneCurve()
        toneCurve.inputImage = current
        toneCurve.point0 = CGPoint(x: 0.0, y: 0.012)
        toneCurve.point1 = CGPoint(x: 0.25, y: 0.245)
        toneCurve.point2 = CGPoint(x: 0.50, y: 0.51)
        toneCurve.point3 = CGPoint(x: 0.78, y: 0.81)
        toneCurve.point4 = CGPoint(x: 1.0, y: 1.0)
        current = toneCurve.outputImage ?? current
        
        if let kernel = sensorKernel {
            let seed = Float.random(in: 0...100)
            if let grained = kernel.apply(extent: current.extent, arguments: [current, 0.014, seed, 0.05]) {
                current = grained
            }
        }
        
        if !isLivePreview {
            let sharpen = CIFilter.unsharpMask()
            sharpen.inputImage = current
            sharpen.radius = 0.65
            sharpen.intensity = 0.32
            current = sharpen.outputImage ?? current
        }
        
        return current
    }
    
    func computeHistogram(from image: CIImage) -> HistogramData {
        let extent = CGRect(x: 0, y: 0, width: 64, height: 64)
        let scaleX = 64.0 / max(image.extent.width, 1)
        let scaleY = 64.0 / max(image.extent.height, 1)
        let thumb = image.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        
        var bitmap = [UInt8](repeating: 0, count: 64 * 64 * 4)
        ciContext.render(
            thumb,
            toBitmap: &bitmap,
            rowBytes: 64 * 4,
            bounds: extent,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        
        var rBins = [Float](repeating: 0, count: 64)
        var gBins = [Float](repeating: 0, count: 64)
        var bBins = [Float](repeating: 0, count: 64)
        var lBins = [Float](repeating: 0, count: 64)
        
        for i in stride(from: 0, to: bitmap.count, by: 4) {
            let r = Int(bitmap[i]) >> 2
            let g = Int(bitmap[i + 1]) >> 2
            let b = Int(bitmap[i + 2]) >> 2
            let luma = Int(0.299 * Float(bitmap[i]) + 0.587 * Float(bitmap[i + 1]) + 0.114 * Float(bitmap[i + 2])) >> 2
            
            rBins[min(r, 63)] += 1
            gBins[min(g, 63)] += 1
            bBins[min(b, 63)] += 1
            lBins[min(luma, 63)] += 1
        }
        
        let maxVal = max(lBins.max() ?? 1, 1)
        return HistogramData(
            red: rBins.map { min($0 / maxVal, 1.0) },
            green: gBins.map { min($0 / maxVal, 1.0) },
            blue: bBins.map { min($0 / maxVal, 1.0) },
            luminance: lBins.map { min($0 / maxVal, 1.0) }
        )
    }
}
