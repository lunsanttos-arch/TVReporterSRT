@preconcurrency import AVFoundation
import HaishinKit

/// Recebe o áudio do mixer e calcula o pico de cada canal em dBFS (-60 a 0), igual ao Android.
final class AudioLevelTap: MediaMixerOutput, @unchecked Sendable {
    let videoTrackId: UInt8? = nil
    let audioTrackId: UInt8? = UInt8.max

    static let floorDb: Float = -60
    private let onLevel: @Sendable (Float, Float) -> Void
    private var lastEmit: UInt64 = 0

    init(onLevel: @escaping @Sendable (Float, Float) -> Void) {
        self.onLevel = onLevel
    }

    func selectTrack(_ id: UInt8?, mediaType: CMFormatDescription.MediaType) async {}

    func mixer(_ mixer: MediaMixer, didOutput sampleBuffer: CMSampleBuffer) {}

    func mixer(_ mixer: MediaMixer, didOutput buffer: AVAudioPCMBuffer, when: AVAudioTime) {
        // No máximo ~20 atualizações por segundo.
        let now = DispatchTime.now().uptimeNanoseconds
        guard now - lastEmit > 50_000_000 else { return }
        lastEmit = now
        let left = Self.peakDb(of: buffer, channel: 0)
        let right = buffer.format.channelCount > 1 ? Self.peakDb(of: buffer, channel: 1) : left
        onLevel(left, right)
    }

    static func peakDb(of buffer: AVAudioPCMBuffer, channel: Int) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return floorDb }
        let stride = buffer.stride
        var peak: Float = 0
        if let data = buffer.int16ChannelData {
            let interleaved = buffer.format.isInterleaved
            let samples = interleaved ? data[0] : data[min(channel, Int(buffer.format.channelCount) - 1)]
            let offset = interleaved ? channel : 0
            for i in 0..<frames {
                peak = max(peak, abs(Float(samples[i * stride + offset])) / 32_768)
            }
        } else if let data = buffer.floatChannelData {
            let interleaved = buffer.format.isInterleaved
            let samples = interleaved ? data[0] : data[min(channel, Int(buffer.format.channelCount) - 1)]
            let offset = interleaved ? channel : 0
            for i in 0..<frames {
                peak = max(peak, abs(samples[i * stride + offset]))
            }
        }
        guard peak > 0 else { return floorDb }
        return min(max(20 * log10(peak), floorDb), 0)
    }

    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        let stride = buffer.stride
        var sum: Double = 0
        if let data = buffer.int16ChannelData {
            let samples = data[0]
            for i in 0..<frames {
                let s = Double(samples[i * stride])
                sum += s * s
            }
        } else if let data = buffer.floatChannelData {
            let samples = data[0]
            for i in 0..<frames {
                let s = Double(samples[i * stride]) * 32_768
                sum += s * s
            }
        } else {
            return 0
        }
        let rms = (sum / Double(frames)).squareRoot()
        return Float(min(max(rms / 10_000, 0), 1))
    }
}

/// Nível mostrado no medidor: sobe na hora, desce devagar (24 dB/s) e guarda o pico por 1,5 s.
struct MeterLevels: Equatable {
    var left: Float = AudioLevelTap.floorDb
    var right: Float = AudioLevelTap.floorDb
    var peakLeft: Float = AudioLevelTap.floorDb
    var peakRight: Float = AudioLevelTap.floorDb
    private var peakLeftTime: TimeInterval = 0
    private var peakRightTime: TimeInterval = 0
    private var lastUpdate: TimeInterval = 0

    private static let release: Float = 24
    private static let hold: TimeInterval = 1.5

    mutating func update(left newLeft: Float, right newRight: Float) {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(now - (lastUpdate == 0 ? now : lastUpdate), 0.5))
        lastUpdate = now
        let floor = AudioLevelTap.floorDb
        left = min(max(max(newLeft, left - Self.release * dt), floor), 0)
        right = min(max(max(newRight, right - Self.release * dt), floor), 0)
        Self.updatePeak(&peakLeft, &peakLeftTime, value: newLeft, shown: left, now: now, dt: dt)
        Self.updatePeak(&peakRight, &peakRightTime, value: newRight, shown: right, now: now, dt: dt)
    }

    private static func updatePeak(_ peak: inout Float, _ time: inout TimeInterval, value: Float, shown: Float, now: TimeInterval, dt: Float) {
        if value >= peak {
            peak = value
            time = now
        } else if now - time > hold {
            peak = max(shown, peak - release * dt)
        }
    }
}
