import Foundation
import HaishinKit

/// Bitrate adaptativo: baixa rápido quando a rede não dá conta (fila de envio
/// crescendo) e sobe devagar quando a rede fica estável. Igual ao app Android.
final actor AdaptiveBitRateStrategy: StreamBitRateStrategy {
    let mamimumVideoBitRate: Int
    let mamimumAudioBitRate: Int = 0
    private let minimumVideoBitRate: Int
    private var stableCount = 0

    init(maximum: Int) {
        mamimumVideoBitRate = maximum
        minimumVideoBitRate = min(max(800_000, maximum / 4), maximum)
    }

    func adjustBitrate(_ event: NetworkMonitorEvent, stream: some StreamConvertible) async {
        switch event {
        case .status:
            var video = await stream.videoSettings
            guard video.bitRate < mamimumVideoBitRate else {
                stableCount = 0
                return
            }
            stableCount += 1
            if stableCount >= 5 { // ~5 s estável
                stableCount = 0
                video.bitRate = min(video.bitRate + max(mamimumVideoBitRate / 10, 200_000), mamimumVideoBitRate)
                try? await stream.setVideoSettings(video)
            }
        case .publishInsufficientBWOccured(let report):
            stableCount = 0
            var video = await stream.videoSettings
            let measured = report.currentBytesOutPerSecond * 8
            let byNetwork = measured > 0 ? Int(Double(measured) * 0.85) - 128_000 : video.bitRate / 2
            video.bitRate = max(minimumVideoBitRate, min(byNetwork, video.bitRate * 8 / 10))
            try? await stream.setVideoSettings(video)
        case .reset:
            stableCount = 0
            var video = await stream.videoSettings
            video.bitRate = mamimumVideoBitRate
            try? await stream.setVideoSettings(video)
        }
    }
}
