@preconcurrency import AVFoundation
import Foundation
import HaishinKit
import SRTHaishinKit
import SwiftUI
import VideoToolbox

@MainActor
final class BroadcastViewModel: ObservableObject {
    /// Mesmos estados (e textos) do app Android.
    enum Status: Equatable {
        case offline
        case connecting
        case live
        case reconnecting
        case error
        case noPermission

        var title: String {
            switch self {
            case .offline: return "OFFLINE"
            case .connecting: return "CONECTANDO"
            case .live: return "AO VIVO"
            case .reconnecting: return "RECONECTANDO"
            case .error: return "ERRO"
            case .noPermission: return "SEM PERMISSÃO"
            }
        }

        var buttonColor: Color {
            switch self {
            case .live: return Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255)
            case .connecting, .reconnecting: return Color(red: 1, green: 152 / 255, blue: 0)
            case .error, .noPermission: return Color(red: 183 / 255, green: 28 / 255, blue: 28 / 255)
            case .offline: return Color(red: 110 / 255, green: 35 / 255, blue: 35 / 255)
            }
        }
    }

    @Published private(set) var settings = StreamSettings.load()
    @Published private(set) var status: Status = .offline
    @Published private(set) var meter = MeterLevels()
    @Published private(set) var returnState = "CONECTANDO"
    @Published private(set) var headphonesConnected = Devices.headphonesConnected
    @Published var toast: String?
    @Published private(set) var health: ConnectionHealth?
    @Published private(set) var deviceWarning: DeviceWarning?
    @Published private(set) var focusLocked = false

    let mixer = MediaMixer()
    let returnPlayer = ReturnSrtPlayer()
    let previewView: MTHKView = {
        let view = MTHKView(frame: .zero)
        view.videoGravity = .resizeAspectFill
        return view
    }()

    /// No ar ou tentando voltar ao ar.
    var isStreaming: Bool { status == .live || status == .reconnecting }
    var isBusy: Bool { status == .connecting }

    private var connection: SRTConnection?
    private var stream: SRTStream?
    private var healthTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var isPrepared = false
    private var attachedCameraID: String?
    private var zoomStart: CGFloat = 1
    private var observers: [NSObjectProtocol] = []
    private lazy var audioTap = AudioLevelTap { [weak self] left, right in
        Task { @MainActor in self?.meter.update(left: left, right: right) }
    }

    init() {
        returnPlayer.onStateChanged = { [weak self] state in
            self?.returnState = state
        }
        setupDeviceWarnings()
    }

    // MARK: Preparação (permissões, câmera, microfone)

    func prepare() async {
        if let prepareTask {
            await prepareTask.value
            return
        }
        guard !isPrepared else { return }
        let task = Task { await doPrepare() }
        prepareTask = task
        await task.value
        prepareTask = nil
    }

    private func doPrepare() async {
        let camera = await AVCaptureDevice.requestAccess(for: .video)
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        guard camera, mic else {
            status = .noPermission
            showToast("Câmera e microfone são necessários para transmitir. Libere nos Ajustes do iPhone.")
            return
        }

        // O app cuida da sessão de áudio; senão a câmera reconfigura e o retorno
        // pode sair no lugar errado.
        await mixer.configuration { session in
            session.automaticallyConfiguresApplicationAudioSession = false
        }
        Devices.configureAudioSession()
        applyReturnAudio()
        do {
            await mixer.setSessionPreset(Self.preset(for: settings.resolution))
            try await attachCamera()
            try await mixer.attachAudio(AVCaptureDevice.default(for: .audio))
            Devices.applyMicrophone(id: settings.microphoneID)
            await applyMute()
            await applyFrameRate()
            updateVideoOrientation()

            // Sem isto o HaishinKit não entrega imagem para a tela nem para o SRT.
            await mixer.startRunning()
            await mixer.addOutput(previewView)
            await mixer.addOutput(audioTap)

            // A câmera mexe na rota de áudio ao iniciar; reconecta o retorno depois
            // disso para ele não ficar sem som.
            if settings.returnEnabled {
                startReturnIfEnabled()
            }

            isPrepared = true
            status = .offline
        } catch {
            status = .error
            showToast("Erro ao preparar câmera/áudio: \(error.localizedDescription)")
        }
    }

    private func attachCamera() async throws {
        guard let device = Devices.camera(id: settings.cameraID) else {
            throw NSError(domain: "TVReporterSRT", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Nenhuma câmera disponível."
            ])
        }
        let mirrored = device.position == .front
        try await mixer.attachVideo(device) { unit in
            unit.isVideoMirrored = mirrored
        }
        attachedCameraID = device.uniqueID
        focusLocked = false
    }

    private func applyMute() async {
        var audio = await mixer.audioMixerSettings
        audio.isMuted = settings.muted
        await mixer.setAudioMixerSettings(audio)
    }

    private func applyFrameRate() async {
        do {
            try await mixer.setFrameRate(Float64(settings.fps))
        } catch {
            if settings.fps != 30 {
                try? await mixer.setFrameRate(30)
                showToast("Esta câmera não suporta \(settings.fps) fps. Usando 30 fps.")
            }
        }
    }

    /// O vídeo sai deitado (16:9) e acompanha o lado em que o iPhone está virado.
    func updateVideoOrientation() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let orientation: AVCaptureVideoOrientation
        switch scene?.interfaceOrientation {
        case .landscapeLeft: orientation = .landscapeLeft
        default: orientation = .landscapeRight
        }
        Task { await mixer.setVideoOrientation(orientation) }
    }

    private static func preset(for resolution: Int) -> AVCaptureSession.Preset {
        resolution == 720 ? .hd1280x720 : .hd1920x1080
    }

    // MARK: Configurações

    func saveSettings(_ newSettings: StreamSettings) {
        let old = settings
        settings = newSettings
        newSettings.save()

        guard isPrepared else { return }
        Task {
            do {
                if newSettings.cameraID != old.cameraID || Devices.camera(id: newSettings.cameraID)?.uniqueID != attachedCameraID {
                    try await attachCamera()
                }
                Devices.applyMicrophone(id: newSettings.microphoneID)
                applyReturnAudio()
                await applyMute()
                if newSettings.resolution != old.resolution {
                    await mixer.setSessionPreset(Self.preset(for: newSettings.resolution))
                }
                if newSettings.fps != old.fps || newSettings.resolution != old.resolution {
                    await applyFrameRate()
                }
            } catch {
                showToast("Erro ao aplicar configuração: \(error.localizedDescription)")
            }
        }
        restartReturn()
    }

    // MARK: Transmissão

    func toggleLive() {
        isStreaming ? stopLive() : startLive()
    }

    func startLive() {
        guard !isStreaming, !isBusy else { return }
        if let message = settings.validationError {
            showToast("\(message) Corrija nas configurações.")
            return
        }
        status = .connecting

        Task {
            if !isPrepared {
                await prepare()
                guard isPrepared else { return }
                status = .connecting
            }
            let settings = self.settings
            do {
                try await connectAndPublish(settings)
                status = .live
                monitorConnection(settings)
            } catch {
                await cleanup()
                status = .error
                showToast("Falha SRT: \(Self.describe(error, host: settings.host, port: settings.port))")
            }
        }
    }

    private func connectAndPublish(_ settings: StreamSettings) async throws {
        let connection = SRTConnection()
        let stream = SRTStream(connection: connection)
        self.connection = connection
        self.stream = stream

        try await connection.setSocketOption(SRTSocketOption(name: .latency, value: settings.latencyMs))
        let streamID = settings.streamID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !streamID.isEmpty {
            try await connection.setSocketOption(SRTSocketOption(name: .streamid, value: streamID))
        }
        if !settings.passphrase.isEmpty {
            try await connection.setSocketOption(SRTSocketOption(name: .passphrase, value: settings.passphrase))
            try await connection.setSocketOption(SRTSocketOption(name: .pbkeylen, value: 16))
        }

        try await stream.setVideoSettings(VideoCodecSettings(
            videoSize: CGSize(width: settings.width, height: settings.height),
            bitRate: settings.bitrateMbps * 1_000_000,
            profileLevel: kVTProfileLevel_H264_High_AutoLevel as String,
            maxKeyFrameIntervalDuration: 2,
            expectedFrameRate: Double(settings.fps)
        ))
        try await stream.setAudioSettings(AudioCodecSettings(bitRate: 128_000))
        if settings.adaptiveBitrate {
            await stream.setBitRateStrategy(AdaptiveBitRateStrategy(maximum: settings.bitrateMbps * 1_000_000))
        }
        await stream.setExpectedMedias([.video, .audio])
        await mixer.addOutput(stream)

        guard let url = SRTAddress.callerURL(host: settings.host, port: settings.port) else {
            throw SRTAddress.Failure.invalidAddress
        }
        try await connection.connect(url)
        guard await connection.connected else { throw SRTAddress.Failure.notConnected }
        await stream.publish()
    }

    func stopLive(finalStatus: Status = .offline) {
        healthTask?.cancel()
        healthTask = nil
        health = nil
        status = .connecting
        Task {
            await cleanup()
            status = finalStatus
        }
    }

    /// Enquanto no ar: mede a conexão a cada segundo e, se cair, reconecta sozinho.
    private func monitorConnection(_ settings: StreamSettings) {
        healthTask?.cancel()
        healthTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, status == .live, let connection else { return }
                if await connection.connected {
                    if let perf = await connection.performanceData {
                        health = ConnectionHealth(perf)
                    }
                } else {
                    await reconnect(settings)
                }
            }
        }
    }

    /// A conexão caiu: tenta voltar a cada 2 s até conseguir ou o repórter encerrar.
    private func reconnect(_ settings: StreamSettings) async {
        status = .reconnecting
        health = nil
        showToast("Conexão SRT caiu. Reconectando...")
        var attempt = 0
        while !Task.isCancelled, status == .reconnecting {
            attempt += 1
            await cleanup()
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, status == .reconnecting else { return }
            do {
                try await connectAndPublish(settings)
                guard !Task.isCancelled, status == .reconnecting else {
                    await cleanup()
                    return
                }
                status = .live
                showToast("Reconectado.")
                return
            } catch {
                continue
            }
        }
    }

    private func cleanup() async {
        if let stream {
            await mixer.removeOutput(stream)
            await stream.close()
        }
        if let connection {
            await connection.close()
        }
        stream = nil
        connection = nil
    }

    private static func describe(_ error: Error, host: String, port: Int) -> String {
        if case SRTConnection.Error.failedToConnect(let reason) = error {
            return "o vMix recusou a conexão (\(reason)). Confira a senha e o Stream ID."
        }
        if let failure = error as? SRTAddress.Failure, failure == .invalidAddress {
            return failure.localizedDescription
        }
        if error is SRTConnection.Error || error is SRTAddress.Failure {
            return "não conectou em \(host):\(port). Confira o IP, a porta e se o vMix está em SRT Listener."
        }
        return error.localizedDescription
    }

    // MARK: Retorno

    func startReturnIfEnabled() {
        guard settings.returnEnabled, settings.validationError == nil else {
            returnPlayer.stop()
            return
        }
        returnPlayer.play(host: settings.returnHost, port: settings.returnPort)
        applyReturnAudio()
    }

    /// Liga/desliga o som do retorno conforme a saída escolhida e se há fone conectado.
    func applyReturnAudio() {
        headphonesConnected = Devices.headphonesConnected
        Devices.applyOutputRoute(settings.returnAudioOutput)
        let audible: Bool
        switch settings.returnAudioOutput {
        case .headphonesOnly: audible = headphonesConnected
        case .automatic: audible = true
        case .off: audible = false
        }
        returnPlayer.setVolume(audible ? Float(settings.returnVolume) / 100 : 0)
    }

    /// Botão rápido no painel do retorno: FONE → AUTO → MUDO (funciona durante a live).
    func cycleReturnAudioOutput() {
        var updated = settings
        updated.returnAudioOutput = updated.returnAudioOutput.next
        settings = updated
        updated.save()
        applyReturnAudio()
        showToast("Áudio do retorno: \(updated.returnAudioOutput.label)")
    }

    func stopReturn() {
        returnPlayer.stop()
    }

    private func restartReturn() {
        returnPlayer.stop()
        startReturnIfEnabled()
    }

    // MARK: Bateria e temperatura

    /// O aviso só aparece com bateria baixa (sem carregar) ou o celular esquentando.
    private func setupDeviceWarnings() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let names: [Notification.Name] = [
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification,
            ProcessInfo.thermalStateDidChangeNotification
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateDeviceWarning() }
            })
        }
        updateDeviceWarning()
    }

    private func updateDeviceWarning() {
        var parts: [String] = []
        var critical = false
        switch ProcessInfo.processInfo.thermalState {
        case .critical:
            parts.append("SUPERAQUECIDO")
            critical = true
        case .serious:
            parts.append("CELULAR QUENTE")
        default:
            break
        }
        let device = UIDevice.current
        let level = device.batteryLevel
        let charging = device.batteryState == .charging || device.batteryState == .full
        if level >= 0, level <= 0.2, !charging {
            let percent = Int((level * 100).rounded())
            parts.append("BATERIA \(percent)%")
            if percent <= 10 { critical = true }
        }
        deviceWarning = parts.isEmpty ? nil : DeviceWarning(text: parts.joined(separator: " · "), critical: critical)
    }

    // MARK: Câmera: zoom e foco por gesto

    private var currentCamera: AVCaptureDevice? {
        attachedCameraID.flatMap { AVCaptureDevice(uniqueID: $0) }
    }

    func zoomChanged(_ magnification: CGFloat, began: Bool) {
        guard let device = currentCamera else { return }
        if began { zoomStart = device.videoZoomFactor }
        let maxZoom = min(device.maxAvailableVideoZoomFactor, 10)
        let factor = min(max(zoomStart * magnification, device.minAvailableVideoZoomFactor), maxZoom)
        guard (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = factor
        device.unlockForConfiguration()
    }

    /// Toque: foca e mede a luz naquele ponto (e destrava se estava travado).
    func focus(at point: CGPoint, in size: CGSize) {
        guard let device = currentCamera else { return }
        let poi = pointOfInterest(point, in: size, front: device.position == .front)
        guard (try? device.lockForConfiguration()) != nil else { return }
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = poi }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = poi }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        device.unlockForConfiguration()
        focusLocked = false
    }

    /// Toque longo: ajusta foco e exposição naquele ponto e trava.
    func lockFocus(at point: CGPoint, in size: CGSize) {
        guard let device = currentCamera else { return }
        let poi = pointOfInterest(point, in: size, front: device.position == .front)
        guard (try? device.lockForConfiguration()) != nil else { return }
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = poi }
        if device.isFocusModeSupported(.autoFocus) { device.focusMode = .autoFocus }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = poi }
        if device.isExposureModeSupported(.autoExpose) { device.exposureMode = .autoExpose }
        device.unlockForConfiguration()
        focusLocked = true
    }

    /// Converte o ponto da tela para o sistema da câmera (paisagem, botão à direita).
    private func pointOfInterest(_ point: CGPoint, in size: CGSize, front: Bool) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        var x = point.x / size.width
        var y = point.y / size.height
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if scene?.interfaceOrientation == .landscapeLeft {
            x = 1 - x
            y = 1 - y
        }
        if front { x = 1 - x }
        return CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }

    // MARK: Avisos

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }
}

/// Saúde da conexão mostrada numa linha pequena sob o status.
struct ConnectionHealth: Equatable {
    enum Level { case good, fair, bad }

    let mbps: Double
    let rttMs: Int
    let lossPercent: Double

    init(_ perf: SRTPerformanceData) {
        mbps = perf.mbpsSendRate
        rttMs = Int(perf.msRTT)
        let sent = Double(max(perf.pktSent, 0))
        lossPercent = sent > 0 ? Double(perf.pktSndLoss) * 100 / sent : 0
    }

    var level: Level {
        if lossPercent >= 5 || rttMs > 600 { return .bad }
        if lossPercent >= 1 || rttMs > 300 { return .fair }
        return .good
    }

    var text: String {
        var parts = [String(format: "%.1f Mbps", mbps), "\(rttMs) ms"]
        if lossPercent >= 0.5 { parts.append(String(format: "perda %.0f%%", lossPercent)) }
        return parts.joined(separator: " · ")
    }
}

struct DeviceWarning: Equatable {
    let text: String
    let critical: Bool
}
