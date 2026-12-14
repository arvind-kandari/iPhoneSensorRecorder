import Foundation
import AVFoundation
import Combine
import UIKit

final class RecordingSession: ObservableObject {

    @Published var isRecording = false
    @Published var isPaused = false
    @Published private(set) var isFinishing = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var audioEnabled = true
    @Published var recordingDurationSeconds = 0
    @Published private(set) var durationRemainingSeconds: Int?
    @Published private(set) var currentZoom = 1.0
    @Published private(set) var exposureBias = 0.0

    let cameraRecorder = CameraRecorder()
    let timeSynchronizer = TimeSynchronizer()
    let sensorManager: SensorManager

    let csvWriter = CSVWriter()
    let videoWriter = VideoWriter()
    let metadataWriter = MetadataWriter()
    let voiceCommands = VoiceCommands()

   // MARK: - Compatibility API used by ContentView

    var captureSession: AVCaptureSession {
        cameraRecorder.captureSession
    }

    @Published private(set) var hasTorch = false
    @Published private(set) var torchIsOn = false
    @Published private(set) var isFrontCamera = false

    func toggleTorch() {
        guard !isRecording, !isPaused, hasTorch else {
            return
        }
        cameraRecorder.toggleTorch()
    }

    func switchCamera() {
        guard !isRecording, !isPaused else {
            return
        }
        cameraRecorder.switchCamera()
    }

    func setZoom(_ zoom: Double) {
        guard !isRecording, !isPaused, !isFrontCamera else {
            return
        }
        currentZoom = zoom
        cameraRecorder.setZoom(zoom)
    }

    func setExposureBias(_ bias: Double) {
        exposureBias = bias
        cameraRecorder.setExposureBias(bias)
    }

    func focus(at normalizedPoint: CGPoint) {
        cameraRecorder.focus(at: normalizedPoint)
    }

    var selectedFormat: CameraFormatOption? {
        cameraRecorder.selectedFormat
    }

    var formatOptions: [CameraFormatOption] {
        cameraRecorder.formatOptions
    }

    var state: RecordingState {
        if isFinishing { return .finishing }
        if isRecording {
            return isPaused ? .paused : .recording
        }
        return .ready
    }

    var onSensorReading: ((SensorReading) -> Void)?

    private var recordingFiles: RecordingFiles?
    private var timer: Timer?
    private var activeDurationSeconds = 0

    init() {

        sensorManager = SensorManager(
            timeSynchronizer: timeSynchronizer
        )

        cameraRecorder.onFrame = { [weak self] sampleBuffer, _ in
            self?.videoWriter.append(sampleBuffer)
        }

        cameraRecorder.onAudioFrame = { [weak self] sampleBuffer in
            guard let self else {
                return
            }

            guard self.audioEnabled else {
                return
            }

            self.videoWriter.appendAudio(sampleBuffer)
        }

        cameraRecorder.onMicrophoneSample = { [weak self] sampleBuffer in
            self?.voiceCommands.append(sampleBuffer)
        }

        cameraRecorder.onCameraChanged = { [weak self] isFront, hasTorch, torchIsOn in
            DispatchQueue.main.async {
                self?.isFrontCamera = isFront
                self?.hasTorch = hasTorch
                self?.torchIsOn = torchIsOn
            }
        }

        cameraRecorder.onCameraControlsChanged = { [weak self] zoom, bias in
            DispatchQueue.main.async {
                self?.currentZoom = zoom
                self?.exposureBias = bias
            }
        }

        sensorManager.onReading = { [weak self] reading in
            guard let self else {
                return
            }

            self.handleSensorReading(reading)
        }
    }

    // MARK: - Camera

    func configure() {
        cameraRecorder.configure()
    }

    func selectVideoFormat(_ option: CameraFormatOption) {
        cameraRecorder.selectFormat(option)
    }

    // MARK: - Audio

    func setAudioEnabled(_ enabled: Bool) {
        guard !isRecording else {
            return
        }

        audioEnabled = enabled
    }

    // MARK: - Recording

    func start() {

        guard state.canStart else {
            return
        }

        cameraRecorder.logCameraStateBeforeRecording()

        do {

            let files = try RecordingFiles()
            recordingFiles = files

            guard let format = cameraRecorder.selectedFormat else {
                print("Recording start failed: Camera format is not ready.")
                return
            }

            try csvWriter.startRecording(
                at: files.sensorCSVURL
            )

            try videoWriter.start(
                url: files.videoURL,
                width: format.width,
                height: format.height,
                fps: format.fps,
                audioEnabled: audioEnabled,
                transform: cameraRecorder.recordingTransform()
            )

            cameraRecorder.logCameraStateAfterVideoWriterStart()

            let metadata = RecordingMetadata(
                appVersion: AppInfo.version,
                recordingID: files.folderURL.lastPathComponent,
                sensorFrequencyHz: 100,
                videoFile: files.videoURL.lastPathComponent,
                sensorFile: files.sensorCSVURL.lastPathComponent,
                createdAt: Date(),
                videoWidth: format.width,
                videoHeight: format.height,
                videoResolution: "\(format.width)x\(format.height)",
                videoFPS: format.fps
            )

            try metadataWriter.write(
                metadata: metadata,
                to: files.metadataURL
            )

            timeSynchronizer.start()

            sensorManager.start()

            cameraRecorder.logCameraStateBeforeCameraStart()
            cameraRecorder.start()

            isRecording = true
            isPaused = false
            elapsedTime = 0
            activeDurationSeconds = recordingDurationSeconds
            durationRemainingSeconds = RecordingDuration.remaining(
                limitSeconds: activeDurationSeconds, elapsed: 0
            )

            setDisplayAwake(true)

            startTimer()

        } catch {

            print(
                "Recording start failed:",
                error
            )
        }
    }

    func pause() {

        guard state.canPause else {
            return
        }

        sensorManager.stop()
        videoWriter.pause()
        timeSynchronizer.pause()

        isPaused = true
        setDisplayAwake(false)
    }

    func resume() {

        guard state.canResume else {
            return
        }

        timeSynchronizer.resume()
        sensorManager.start()
        videoWriter.resume()

        isPaused = false
        setDisplayAwake(true)
    }

    func stop() {

        guard state.canStop else {
            return
        }

        isFinishing = true
        activeDurationSeconds = 0
        durationRemainingSeconds = nil
        voiceCommands.suspend(reason: "recording finalization")
        setDisplayAwake(false)
        sensorManager.stop()

        timer?.invalidate()
        timer = nil

        cameraRecorder.stop { [weak self] in

            guard let self else {
                return
            }

            csvWriter.stopRecording()

            videoWriter.finish { [weak self] _ in

                guard let self else {
                    return
                }

                timeSynchronizer.reset()

                DispatchQueue.main.async {

                    self.isRecording = false
                    self.isPaused = false
                    self.elapsedTime = 0
                    self.recordingFiles = nil
                    self.isFinishing = false
                }
            }
        }
    }

    // MARK: - Sensor Callback

    private func handleSensorReading(
        _ reading: SensorReading
    ) {

        guard isRecording else {
            return
        }

        onSensorReading?(reading)

        csvWriter.write(reading)
    }

    // MARK: - Timer

    private func setDisplayAwake(_ awake: Bool) {
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = awake
        }
    }

    private func startTimer() {

        timer?.invalidate()

        timer = Timer.scheduledTimer(
            withTimeInterval: 0.1,
            repeats: true
        ) { [weak self] _ in

            guard let self else {
                return
            }

            guard self.isRecording,
                  !self.isPaused
            else {
                return
            }

            self.elapsedTime += 0.1

            // Use the existing monotonic recording clock, which excludes pauses and the start countdown.
            if let remaining = RecordingDuration.remaining(
                limitSeconds: self.activeDurationSeconds,
                elapsed: self.timeSynchronizer.timestamp()
            ) {
                if self.durationRemainingSeconds != remaining {
                    self.durationRemainingSeconds = remaining
                }
                if remaining == 0 { self.stop() }
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
}
