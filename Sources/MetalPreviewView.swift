import SwiftUI
import MetalKit
import CoreImage

struct MetalPreviewView: UIViewRepresentable {
    let ciImage: CIImage?
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        mtkView.preferredFramesPerSecond = 60
        mtkView.contentMode = .scaleAspectFill
        mtkView.backgroundColor = .black
        mtkView.delegate = context.coordinator
        return mtkView
    }
    
    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.currentImage = ciImage
    }
    
    final class Coordinator: NSObject, MTKViewDelegate {
        var currentImage: CIImage?
        private let commandQueue: MTLCommandQueue?
        
        override init() {
            self.commandQueue = MTLCreateSystemDefaultDevice()?.makeCommandQueue()
            super.init()
        }
        
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        
        func draw(in view: MTKView) {
            guard let image = currentImage,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer() else { return }
            
            let drawableSize = view.drawableSize
            let scaleX = drawableSize.width / image.extent.width
            let scaleY = drawableSize.height / image.extent.height
            let scale = max(scaleX, scaleY)
            
            let scaledWidth = image.extent.width * scale
            let scaledHeight = image.extent.height * scale
            let offsetX = (drawableSize.width - scaledWidth) / 2.0
            let offsetY = (drawableSize.height - scaledHeight) / 2.0
            
            let transformed = image
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))
            
            let destination = CIRenderDestination(
                width: Int(drawableSize.width),
                height: Int(drawableSize.height),
                pixelFormat: view.colorPixelFormat,
                commandBuffer: commandBuffer,
                mtlTextureProvider: { () -> MTLTexture in
                    return drawable.texture
                }
            )
            
            _ = try? VintageISPProcessor.shared.ciContext.startTask(toRender: transformed, to: destination)
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
