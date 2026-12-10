@preconcurrency import AVFoundation
import Foundation
import HaishinKit
import SRTHaishinKit

/// Toca o retorno do vMix por SRT (o app conecta como Caller), igual ao app Android.
///
/// Correções do "retorno sem áudio às vezes":
/// - Cada conexão usa um motor de áudio novo. Antes o motor era compartilhado e, ao
///   reconectar, o fechamento da conexão antiga podia desligar o motor da nova.
/// - Quando o iOS muda a rota de áudio (fone, câmera iniciando, ligação), o motor de
///   áudio para sozinho e o HaishinKit não religa. Agora o retorno reconecta sozinho.
@MainActor
final class ReturnSrtPlayer {
    let view: MTHKView = {
        let view = MTHKView(frame: .zero)
        view.videoGravity = .resizeAspect
        return view
    }()

    var onStateChanged: ((String) -> Void)?

    private var audioEngine: AVAudioEngine?
    private var connection: SRTConnection?
    private var stream: SRTStream?
    private var task: Task<Void, Never>?
    private var volume: Float = 1
    private var target: (host: String, port: Int, latencyMs: Int)?
    private var engineObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var restartTask: Task<Void, Never>?
    private var lastStart = Date.distantPast
    private var autoRestarts: [Date] = []

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
            Task { @MainActor in self?.scheduleRestart() }
        }
    }

    /// Volume do áudio do retorno (0 = mudo, 1 = normal).
    func setVolume(_ volume: Float) {
        self.volume = min(max(volume, 0), 1)
        audioEngine?.mainMixerNode.outputVolume = self.volume
    }

    func play(host: String, port: Int, latencyMs: Int = StreamSettings.returnLatencyMs) {
        target = (host, port, latencyMs)
        start()
    }

    func stop() {
        target = nil
        restartTask?.cancel()
        restartTask = nil
        teardown()
        onStateChanged?("PARADO")
    }

    private func start() {
        guard let target else { return }
        teardown()
        lastStart = Date()
        onStateChanged?("CONECTANDO")

        let engine = AVAudioEngine()
        engine.mainMixerNode.outputVolume = volume
        audioEngine = engine
        engineObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleRestart() }
        }
        let audioPlayer = AudioPlayer(audioEngine: engine)

        let connection = SRTConnection()
        let stream = SRTStream(connection: connection)
        self.connection = connection
        self.stream = stream

        task = Task { [weak self, view] in
            do {
                try await connection.setSocketOption(SRTSocketOption(name: .latency, value: target.latencyMs))
                await stream.attachAudioPlayer(audioPlayer)
                await stream.addOutput(view)

                guard let url = SRTAddress.callerURL(host: target.host, port: target.port) else {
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

    /// Reconecta o retorno depois que a rota de áudio mudou (no máximo uma vez a cada 4 s).
    private func scheduleRestart() {
        guard target != nil else { return }
        restartTask?.cancel()
        let wait = max(0.8, 4 - Date().timeIntervalSince(lastStart))
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            // Só reconecta se o motor de áudio realmente parou, e no máximo 3 vezes por minuto.
            if let engine = self.audioEngine, engine.isRunning { return }
            let now = Date()
            self.autoRestarts = self.autoRestarts.filter { now.timeIntervalSince($0) < 60 } + [now]
            guard self.autoRestarts.count <= 3 else { return }
            self.start()
        }
    }

    private func teardown() {
        task?.cancel()
        task = nil
        if let engineObserver {
            NotificationCenter.default.removeObserver(engineObserver)
        }
        engineObserver = nil
        let connection = self.connection
        let stream = self.stream
        let engine = self.audioEngine
        self.connection = nil
        self.stream = nil
        self.audioEngine = nil
        guard connection != nil || stream != nil else { return }
        Task { [view] in
            await stream?.removeOutput(view)
            await stream?.close()
            await connection?.close()
            engine?.stop()
        }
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
