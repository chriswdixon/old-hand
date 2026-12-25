import AVFoundation
import CoreAudio
import OldHandCore

/// How loud the microphone is right now. Only a number leaves here: nothing is recorded or kept.
/// It listens while a pad is asking, and stops a few seconds after the last one does.
final class MicMeter {
    private let queue = DispatchQueue(label: "oldhand.meter")
    /// Guards the three below. Starting a microphone takes a moment, and the board must not wait for it.
    private let lock = NSLock()
    private var asked = Date.distantPast, awake = false, reading: Result<Int, BoardError> = .success(0)
    // Only touched on the queue.
    private var session: AVCaptureSession?, output: AVCaptureAudioDataOutput?, device: String?

    func read() throws -> Int {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            throw BoardError("Allow the microphone on your Mac")
        default: throw BoardError("Microphone is off for Old Hand in System Settings")
        }
        lock.lock(); defer { lock.unlock() }
        asked = Date()
        if !awake { awake = true; queue.async { self.start() } }
        return try reading.get()
    }

    private func start() {
        guard let input = AVCaptureDevice.default(for: .audio), let source = try? AVCaptureDeviceInput(device: input) else { rest("No microphone"); return }
        // Listening through a Bluetooth headset drops its music to phone quality, so only join in if a call already has.
        if input.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBluetooth), !Audio.inputInUse() {
            rest("Rests while your headset is only playing"); return
        }
        let next = AVCaptureSession(), sink = AVCaptureAudioDataOutput()
        guard next.canAddInput(source), next.canAddOutput(sink) else { rest("No microphone"); return }
        next.addInput(source); next.addOutput(sink)
        session = next; output = sink; device = input.uniqueID
        next.startRunning()
        tick()
    }

    /// Says why there is nothing to show, and looks again in a few seconds if anyone still asks.
    private func rest(_ why: String) {
        lock.lock(); reading = .failure(BoardError(why)); lock.unlock()
        queue.asyncAfter(deadline: .now() + 3) { self.lock.lock(); self.awake = false; self.lock.unlock() }
    }

    private func tick() {
        // -60 dB is a quiet room, 0 is as loud as it goes.
        let power = output?.connections.first?.audioChannels.map(\.averagePowerLevel).max() ?? -60
        let moved = AVCaptureDevice.default(for: .audio)?.uniqueID != device
        lock.lock()
        reading = .success(Int(max(0, min(1, (power + 60) / 60)) * 100))
        let done = moved || Date().timeIntervalSince(asked) > 3
        lock.unlock()
        guard done else { queue.asyncAfter(deadline: .now() + 0.08) { self.tick() }; return }
        session?.stopRunning(); session = nil; output = nil
        lock.lock(); reading = .success(0); awake = false; lock.unlock()
    }
}
