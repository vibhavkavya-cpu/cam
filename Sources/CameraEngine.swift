import Foundation
import AVFoundation
import CoreImage
import CoreMotion
import UIKit
import Combine

final class CameraEngine: NSObject, ObservableObject {
    @Published var currentPreviewImage: CIImage?
    @Published var lastCapturedThumbnail: UIImage?
    @Published var histogram = HistogramData()
    
    @Published var sensorProfile: SensorProfile = .iphone5c
    @Published var shootingMode: ShootingMode = .photo
    @Published var aspectRatio: AspectRatioMode = .fourThree
    @Published var outputFormat: OutputFormat = .jpeg
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var isTorchOn: Bool = false
    @Published var selfTimer: SelfTimerOption = .off
    @Published var timerCountdown: Int? = nil
    
    @Published var activeLens: LensChoice = .wide
    @Published var isFrontCamera: Bool = false
    @Published var availableLenses: [LensChoice] = [.wide]
    
    @Published var isAutoExposure: Bool = true
    @Published var isoValue: Float = 100
    @Published var minISO: Float = 25
    @Published var maxISO: Float = 3200
    
    @Published var shutterSpeedSeconds: Double = 1.0 / 60.0
    @Published var minShutterSeconds: Double = 1.0 / 8000.0
    @Published var maxShutterSeconds: Double = 1.0
    
    @Published var evBias: Float = 0.0
    @Published var minEV: Float = -2.0
    @Published var maxEV: Float = 2.0
    
    @Published var isAutoWB: Bool = true
    @Published var wbPreset: WhiteBalancePreset = .auto
    @Published var kelvin: Float = 5200
    @Published var tint: Float = 0
    
    @Published var isAutoFocus: Bool = true
    @Published var focusPosition: Float = 0.5
    @Published var isAEAFSelectedLocked: Bool = false
    @Published var focusPointOfInterest: CGPoint? = nil
    
    @Published var showGrid: Bool = true
    @Published var showHistogram: Bool = false
    @Published var focusPeakingEnabled: Bool = false
    @Published var zebraEnabled: Bool = false
    @Published var horizonAngleRadians: Double = 0.0
    @Published var isLevel: Bool = false
    
    @Published var isRecordingVideo: Bool = false
    @Published var recordingDuration: TimeInterval = 0
    @Published var burstCount: Int = 0
    @Published var isCapturingBurst: Bool = false
    
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.retrocam.sessionQueue", qos: .userInitiated)
    private let videoOutputQueue = DispatchQueue(label: "com.retrocam.videoOutputQueue", qos: .userInteractive)
    
    private var currentDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    
    private let photoOutput = AVCapturePhotoOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let movieFileOutput = AVCaptureMovieFileOutput()
    
    private let motionManager = CMMotionManager()
    private var recordingTimer: Timer?
    private var burstTimer: Timer?
    private var frameCounter: Int = 0
    private var pendingPhotoMetadata: [String: Any] = [:]
    
    override init() {
        super.init()
        discoverAvailableLenses()
        setupMotionUpdates()
        configureSession()
    }
    
    func startSession() {
        sessionQueue.async {
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }
    
    func stopSession() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
    
    private func discoverAvailableLenses() {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera
        ]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back)
        var found: [LensChoice] = []
        for lens in LensChoice.allCases {
            if discovery.devices.contains(where: { $0.deviceType == lens.deviceType }) {
                found.append(lens)
            }
        }
        DispatchQueue.main.async {
            self.availableLenses = found.isEmpty ? [.wide] : found
        }
    }
    
    private func configureSession() {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            
            if let device = self.getCaptureDevice(lens: self.activeLens, front: self.isFrontCamera),
               let input = try? AVCaptureDeviceInput(device: device),
               self.session.canAddInput(input) {
                self.session.addInput(input)
                self.videoInput = input
                self.currentDevice = device
                self.syncHardwareLimits(from: device)
            }
            
            if let audioDevice = AVCaptureDevice.default(for: .audio),
               let audioIn = try? AVCaptureDeviceInput(device: audioDevice),
               self.session.canAddInput(audioIn) {
                self.session.addInput(audioIn)
                self.audioInput = audioIn
            }
            
            self.videoDataOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
            self.videoDataOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
            if self.session.canAddOutput(self.videoDataOutput) {
                self.session.addOutput(self.videoDataOutput)
                self.videoDataOutput.connection(with: .video)?.videoRotationAngle = 90
            }
            
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
                self.photoOutput.maxPhotoQualityPrioritization = .speed
                if #available(iOS 13.0, *) {
                    self.photoOutput.isAutoVirtualDeviceFusionEnabled = false
                }
            }
            
            if self.session.canAddOutput(self.movieFileOutput) {
                self.session.addOutput(self.movieFileOutput)
                self.movieFileOutput.connection(with: .video)?.videoRotationAngle = 90
            }
            
            self.session.commitConfiguration()
            self.session.startRunning()
        }
    }
    
    private func getCaptureDevice(lens: LensChoice, front: Bool) -> AVCaptureDevice? {
        if front {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        return AVCaptureDevice.default(lens.deviceType, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }
    
    private func syncHardwareLimits(from device: AVCaptureDevice) {
        let format = device.activeFormat
        let minI = format.minISO
        let maxI = format.maxISO
        let minD = max(CMTimeGetSeconds(format.minExposureDuration), 1.0 / 8000.0)
        let maxD = min(CMTimeGetSeconds(format.maxExposureDuration), 1.0)
        let minB = device.minExposureTargetBias
        let maxB = device.maxExposureTargetBias
        
        DispatchQueue.main.async {
            self.minISO = minI
            self.maxISO = maxI
            self.isoValue = min(max(self.isoValue, minI), maxI)
            self.minShutterSeconds = minD
            self.maxShutterSeconds = maxD
            self.shutterSpeedSeconds = min(max(self.shutterSpeedSeconds, minD), maxD)
            self.minEV = max(minB, -2.0)
            self.maxEV = min(maxB, 2.0)
        }
    }
    
    func switchLens(to lens: LensChoice) {
        guard !isFrontCamera, lens != activeLens else { return }
        activeLens = lens
        reconfigureInput()
    }
    
    func toggleFrontBackCamera() {
        isFrontCamera.toggle()
        reconfigureInput()
    }
    
    private func reconfigureInput() {
        sessionQueue.async {
            guard let newDevice = self.getCaptureDevice(lens: self.activeLens, front: self.isFrontCamera),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }
            
            self.session.beginConfiguration()
            if let oldInput = self.videoInput {
                self.session.removeInput(oldInput)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.currentDevice = newDevice
                self.syncHardwareLimits(from: newDevice)
            }
            if let conn = self.videoDataOutput.connection(with: .video) {
                conn.videoRotationAngle = 90
                conn.isVideoMirrored = self.isFrontCamera
            }
            if let movieConn = self.movieFileOutput.connection(with: .video) {
                movieConn.videoRotationAngle = 90
                movieConn.isVideoMirrored = self.isFrontCamera
            }
            self.session.commitConfiguration()
        }
    }
    
    func updateManualExposure(iso: Float? = nil, shutterSeconds: Double? = nil) {
        if let iso = iso { self.isoValue = iso }
        if let shutterSeconds = shutterSeconds { self.shutterSpeedSeconds = shutterSeconds }
        self.isAutoExposure = false
        self.isAEAFSelectedLocked = false
        
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            let clampedISO = min(max(self.isoValue, device.activeFormat.minISO), device.activeFormat.maxISO)
            let clampedSec = min(max(self.shutterSpeedSeconds, CMTimeGetSeconds(device.activeFormat.minExposureDuration)), min(CMTimeGetSeconds(device.activeFormat.maxExposureDuration), 1.0))
            let duration = CMTimeMakeWithSeconds(clampedSec, preferredTimescale: 1_000_000_000)
            
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(duration: duration, iso: clampedISO, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func setAutoExposure() {
        isAutoExposure = true
        isAEAFSelectedLocked = false
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(self.evBias, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func setExposureBias(_ bias: Float) {
        evBias = min(max(bias, minEV), maxEV)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if !self.isAutoExposure && device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                    DispatchQueue.main.async { self.isAutoExposure = true }
                }
                device.setExposureTargetBias(self.evBias, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func applyWhiteBalancePreset(_ preset: WhiteBalancePreset) {
        wbPreset = preset
        if preset == .auto {
            setAutoWhiteBalance()
        } else {
            updateManualWhiteBalance(kelvin: preset.kelvin, tint: 0)
        }
    }
    
    func updateManualWhiteBalance(kelvin: Float? = nil, tint: Float? = nil) {
        if let k = kelvin { self.kelvin = k }
        if let t = tint { self.tint = t }
        self.isAutoWB = false
        
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                temperature: self.kelvin,
                tint: self.tint
            )
            var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
            let maxGain = device.maxWhiteBalanceGain
            gains.redGain = min(max(gains.redGain, 1.0), maxGain)
            gains.greenGain = min(max(gains.greenGain, 1.0), maxGain)
            gains.blueGain = min(max(gains.blueGain, 1.0), maxGain)
            
            do {
                try device.lockForConfiguration()
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func setAutoWhiteBalance() {
        isAutoWB = true
        wbPreset = .auto
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func updateManualFocus(position: Float) {
        focusPosition = min(max(position, 0.0), 1.0)
        isAutoFocus = false
        sessionQueue.async {
            guard let device = self.currentDevice, device.isLockingFocusWithCustomLensPositionSupported else { return }
            do {
                try device.lockForConfiguration()
                device.setFocusModeLocked(lensPosition: self.focusPosition, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func setAutoFocus() {
        isAutoFocus = true
        isAEAFSelectedLocked = false
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func tapToFocus(at normalizedPoint: CGPoint, lock: Bool) {
        focusPointOfInterest = normalizedPoint
        isAEAFSelectedLocked = lock
        isAutoFocus = !lock
        
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = normalizedPoint
                    device.focusMode = lock ? .locked : .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = normalizedPoint
                    device.exposureMode = lock ? .locked : .autoExpose
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func toggleTorch() {
        sessionQueue.async {
            guard let device = self.currentDevice, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                if device.torchMode == .on {
                    device.torchMode = .off
                    DispatchQueue.main.async { self.isTorchOn = false }
                } else {
                    try device.setTorchModeOn(level: 0.8)
                    DispatchQueue.main.async { self.isTorchOn = true }
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }
    
    func triggerShutter() {
        if shootingMode == .video {
            toggleVideoRecording()
            return
        }
        
        if selfTimer != .off && timerCountdown == nil {
            startSelfTimer()
            return
        }
        
        captureSinglePhoto()
    }
    
    private func startSelfTimer() {
        var remaining = selfTimer.rawValue
        timerCountdown = remaining
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            remaining -= 1
            if remaining <= 0 {
                timer.invalidate()
                self.timerCountdown = nil
                self.captureSinglePhoto()
            } else {
                self.timerCountdown = remaining
            }
        }
    }
    
    func captureSinglePhoto() {
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            
            let currentISO = device.iso
            let currentExposure = CMTimeGetSeconds(device.exposureDuration)
            self.pendingPhotoMetadata = [
                "{Exif}": [
                    "ISOSpeedRatings": [Int(currentISO)],
                    "ExposureTime": currentExposure,
                    "FNumber": 2.2,
                    "ColorSpace": 1
                ],
                "{TIFF}": [
                    "Make": "Apple",
                    "Model": self.sensorProfile == .iphone5c ? "iPhone 5c" : (self.sensorProfile == .iphone6s ? "iPhone 6s" : "iPhone RAW")
                ]
            ]
            
            var settings: AVCapturePhotoSettings
            if self.outputFormat == .dngRaw,
               let rawType = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else {
                settings = AVCapturePhotoSettings(format: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ])
            }
            
            settings.photoQualityPrioritization = .speed
            if self.photoOutput.supportedFlashModes.contains(self.flashMode) {
                settings.flashMode = self.flashMode
            }
            
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
    
    func startBurstCapture() {
        guard shootingMode != .video, !isCapturingBurst else { return }
        isCapturingBurst = true
        burstCount = 0
        burstTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.burstCount += 1
            self.captureSinglePhoto()
        }
    }
    
    func stopBurstCapture() {
        burstTimer?.invalidate()
        burstTimer = nil
        isCapturingBurst = false
        burstCount = 0
    }
    
    func toggleVideoRecording() {
        sessionQueue.async {
            if self.movieFileOutput.isRecording {
                self.movieFileOutput.stopRecording()
                DispatchQueue.main.async {
                    self.isRecordingVideo = false
                    self.recordingTimer?.invalidate()
                    self.recordingDuration = 0
                }
            } else {
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension("mov")
                self.movieFileOutput.startRecording(to: tempURL, recordingDelegate: self)
                DispatchQueue.main.async {
                    self.isRecordingVideo = true
                    self.recordingDuration = 0
                    self.recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                        self.recordingDuration += 1
                    }
                }
            }
        }
    }
    
    private func setupMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            let angle = atan2(gravity.x, -gravity.y)
            self?.horizonAngleRadians = angle
            self?.isLevel = abs(angle) < 0.025
        }
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let rawImage = CIImage(cvPixelBuffer: pixelBuffer)
        
        frameCounter += 1
        let time = Float(frameCounter) / 30.0
        
        let processed = VintageISPProcessor.shared.process(
            image: rawImage,
            profile: sensorProfile,
            isLivePreview: true,
            focusPeakingEnabled: focusPeakingEnabled && !isAutoFocus,
            zebraEnabled: zebraEnabled,
            time: time
        )
        
        if showHistogram && frameCounter % 4 == 0 {
            let hist = VintageISPProcessor.shared.computeHistogram(from: processed)
            DispatchQueue.main.async {
                self.histogram = hist
            }
        }
        
        DispatchQueue.main.async {
            self.currentPreviewImage = processed
            if self.isAutoExposure, let dev = self.currentDevice {
                self.isoValue = dev.iso
                self.shutterSpeedSeconds = CMTimeGetSeconds(dev.exposureDuration)
            }
        }
    }
}

extension CameraEngine: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil else { return }
        
        if outputFormat == .dngRaw, let rawData = photo.fileDataRepresentation() {
            MediaSaver.shared.saveRawDNGData(rawData) { thumb in
                if let thumb = thumb {
                    self.lastCapturedThumbnail = thumb
                }
            }
            return
        }
        
        guard let pixelBuffer = photo.pixelBuffer else { return }
        var ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        
        ciImage = ciImage.oriented(isFrontCamera ? .leftMirrored : .right)
        
        let finalProcessed = VintageISPProcessor.shared.process(
            image: ciImage,
            profile: sensorProfile,
            isLivePreview: false
        )
        
        let targetAspect: AspectRatioMode = (shootingMode == .square) ? .oneOne : aspectRatio
        
        MediaSaver.shared.saveProcessedImage(
            finalProcessed,
            format: outputFormat,
            metadata: pendingPhotoMetadata,
            aspectRatio: targetAspect
        ) { thumbnail in
            if let thumbnail = thumbnail {
                self.lastCapturedThumbnail = thumbnail
            }
        }
    }
}

extension CameraEngine: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        guard error == nil else { return }
        MediaSaver.shared.saveVideo(at: outputFileURL) { _ in }
    }
}
