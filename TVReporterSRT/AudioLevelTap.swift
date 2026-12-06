@preconcurrency import AVFoundation
import HaishinKit

/// Recebe o áudio do mixer e calcula o nível para o VU meter (mesma escala do Android).
final class AudioLevelTap: MediaMixerOutput, @unchecked Sendable {
    let videoTrackId: UInt8? = nil
    let audioTrackId: UInt8? = UInt8.max

    private let onLevel: @Sendable (Float) -> Void
    private var lastEmit: UInt64 = 0

    init(onLevel: @escaping @Sendable (Float) -> Void) {
        self.onLevel = onLevel
    }

    func selectTrack(_ id: UInt8?, mediaType: CMFormatDescription.MediaType) async {}

    func mixer(_ mixer: MediaMixer, didOutput sampleBuffer: CMSampleBuffer) {}

    func mixer(_ mixer: MediaMixer, didOutput buffer: AVAudioPCMBuffer, when: AVAudioTime) {
        // No máximo ~20 atualizações por segundo.
        let now = DispatchTime.now().uptimeNanoseconds
        guard now - lastEmit > 50_000_000 else { return }
        lastEmit = now
        onLevel(Self.level(of: buffer))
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
