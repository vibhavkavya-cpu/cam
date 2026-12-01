import Foundation
import Photos
import UIKit
import ImageIO
import UniformTypeIdentifiers

final class MediaSaver {
    static let shared = MediaSaver()
    private init() {}
    
    func saveProcessedImage(
        _ ciImage: CIImage,
        format: OutputFormat,
        metadata: [String: Any],
        aspectRatio: AspectRatioMode,
        completion: @escaping (UIImage?) -> Void
    ) {
        let cropped = cropImage(ciImage, to: aspectRatio)
        let context = VintageISPProcessor.shared.ciContext
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        
        var outputData: Data?
        
        if format == .heif {
            outputData = context.heifRepresentation(of: cropped, format: .RGBA8, colorSpace: colorSpace, options: [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95
            ])
        } else {
            outputData = context.jpegRepresentation(of: cropped, colorSpace: colorSpace, options: [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95
            ])
        }
        
        guard let rawData = outputData else {
            completion(nil)
            return
        }
        
        let finalData = embedMetadata(into: rawData, metadata: metadata, isHEIF: format == .heif) ?? rawData
        
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = format == .heif ? UTType.heic.identifier : UTType.jpeg.identifier
                request.addResource(with: .photo, data: finalData, options: options)
            }) { success, _ in
                DispatchQueue.main.async {
                    if success, let uiImage = UIImage(data: finalData) {
                        completion(uiImage)
                    } else {
                        completion(nil)
                    }
                }
            }
        }
    }
    
    func saveRawDNGData(_ dngData: Data, completion: @escaping (UIImage?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = UTType.rawImage.identifier
                request.addResource(with: .photo, data: dngData, options: options)
            }) { success, _ in
                DispatchQueue.main.async {
                    completion(success ? UIImage(data: dngData) : nil)
                }
            }
        }
    }
    
    func saveVideo(at fileURL: URL, completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }) { success, _ in
                try? FileManager.default.removeItem(at: fileURL)
                DispatchQueue.main.async {
                    completion(success)
                }
            }
        }
    }
    
    private func cropImage(_ image: CIImage, to aspect: AspectRatioMode) -> CIImage {
        let extent = image.extent
        let currentRatio = extent.width / extent.height
        let targetRatio = aspect.ratio
        
        if abs(currentRatio - targetRatio) < 0.01 { return image }
        
        var cropRect = extent
        if currentRatio > targetRatio {
            let newWidth = extent.height * targetRatio
            cropRect.origin.x += (extent.width - newWidth) / 2.0
            cropRect.size.width = newWidth
        } else {
            let newHeight = extent.width / targetRatio
            cropRect.origin.y += (extent.height - newHeight) / 2.0
            cropRect.size.height = newHeight
        }
        return image.cropped(to: cropRect)
    }
    
    private func embedMetadata(into imageData: Data, metadata: [String: Any], isHEIF: Bool) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let uti = CGImageSourceGetType(source) else { return nil }
        
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData, uti, 1, nil) else { return nil }
        
        var combinedProps = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
        for (key, value) in metadata {
            combinedProps[key] = value
        }
        
        CGImageDestinationAddImageFromSource(destination, source, 0, combinedProps as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutableData as Data
    }
}
