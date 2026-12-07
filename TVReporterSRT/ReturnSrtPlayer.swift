@preconcurrency import AVFoundation
import Foundation
import HaishinKit
import SRTHaishinKit

/// Toca o retorno do vMix por SRT (o app conecta como Caller), igual ao app Android.
@MainActor
final class ReturnSrtPlayer {
    let view: MTHKView = {
        let view = MTHKView(frame: .zero)
        view.videoGravity = .resizeAspect
        return view
    }()

    var onStateChanged: ((String) -> Void)?

    private let audioEngine: AVAudioEngine
    private let audioPlayer: AudioPlayer
    private var connection: SRTConnection?
    private var stream: SRTStream?
    private var task: Task<Void, Never>?

    init() {
        let engine = AVAudioEngine()
        audioEngine = engine
        audioPlayer = AudioPlayer(audioEngine: engine)
    }

    /// Volume do áudio do retorno (0 = mudo, 1 = normal).
    func setVolume(_ volume: Float) {
        audioEngine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
    }

    func play(host: String, port: Int, latencyMs: Int = StreamSettings.returnLatencyMs) {
        stop()
        onStateChanged?("CONECTANDO")

        let connection = SRTConnection()
        let stream = SRTStream(connection: connection)
        self.connection = connection
        self.stream = stream

        task = Task { [weak self, view, audioPlayer] in
            do {
                try await connection.setSocketOption(SRTSocketOption(name: .latency, value: latencyMs))
                await stream.attachAudioPlayer(audioPlayer)
                await stream.addOutput(view)

                guard let url = SRTAddress.callerURL(host: host, port: port) else {
                    throw SRTAddress.Failure.invalidAddress
                }
                try await connection.connect(url)
                guard await connection.connected else { throw SRTAddress.Failure.notConnected }
                await stream.play()
                guard !Task.isCancelled else { return }
                self?.onStateChanged?("RETORNO OK")

                // Vigia a conexão enquanto o retorno estiver aberto.
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(1))
                    if !(await connection.connected) {
                        self?.onStateChanged?("SEM SINAL")
                        return
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.onStateChanged?("ERRO")
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        let connection = self.connection
        let stream = self.stream
        self.connection = nil
        self.stream = nil
        guard connection != nil || stream != nil else { return }
        Task { [view] in
            await stream?.removeOutput(view)
            await stream?.close()
            await connection?.close()
        }
        onStateChanged?("PARADO")
    }
}

/// Monta o endereço SRT sem colocar senha/stream ID na URL
/// (o HaishinKit não decodifica a URL, então caracteres especiais quebrariam a senha).
enum SRTAddress {
    enum Failure: LocalizedError {
        case invalidAddress
        case notConnected

        var errorDescription: String? {
            switch self {
            case .invalidAddress: return "Endereço SRT inválido."
            case .notConnected: return "Não foi possível conectar."
            }
        }
    }

    static func callerURL(host: String, port: Int) -> URL? {
        var components = URLComponents()
        components.scheme = "srt"
        components.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        components.port = port
        components.percentEncodedQuery = "mode=caller"
        return components.url
    }
}
