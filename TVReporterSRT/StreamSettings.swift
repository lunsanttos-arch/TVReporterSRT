import Foundation

/// Configurações da transmissão. Mesmos campos e padrões do app Android.
struct StreamSettings: Codable, Equatable {
    // Conexão SRT (Caller -> vMix Listener)
    var host: String = "192.168.20.53"
    var port: Int = 6767
    var streamID: String = ""
    var passphrase: String = ""
    var latencyMs: Int = 200

    // Qualidade
    var bitrateMbps: Int = 4
    var fps: Int = 30
    var muted: Bool = false

    // Dispositivos (nil = automático)
    var cameraID: String?
    var microphoneID: String?

    // Retorno SRT (o app conecta como Caller; no vMix a saída de retorno fica como Listener)
    var returnEnabled: Bool = false
    var returnHost: String = "192.168.20.53"
    var returnPort: Int = 6777

    static let width = 1920
    static let height = 1080
    static let bitrateOptions = [2, 3, 4, 6, 8]
    static let latencyOptions = [120, 200, 300, 500, 1000]
    static let fpsOptions = [30, 60]
    static let returnLatencyMs = 200

    init() {}

    /// Aceita dados salvos de versões antigas: campo ausente usa o padrão.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StreamSettings()
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? d.host
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? d.port
        streamID = try c.decodeIfPresent(String.self, forKey: .streamID) ?? d.streamID
        passphrase = try c.decodeIfPresent(String.self, forKey: .passphrase) ?? d.passphrase
        latencyMs = try c.decodeIfPresent(Int.self, forKey: .latencyMs) ?? d.latencyMs
        bitrateMbps = try c.decodeIfPresent(Int.self, forKey: .bitrateMbps) ?? d.bitrateMbps
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? d.fps
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? d.muted
        cameraID = try c.decodeIfPresent(String.self, forKey: .cameraID)
        microphoneID = try c.decodeIfPresent(String.self, forKey: .microphoneID)
        returnEnabled = try c.decodeIfPresent(Bool.self, forKey: .returnEnabled) ?? d.returnEnabled
        returnHost = try c.decodeIfPresent(String.self, forKey: .returnHost) ?? d.returnHost
        returnPort = try c.decodeIfPresent(Int.self, forKey: .returnPort) ?? d.returnPort
    }

    /// Mensagem de erro em português, ou nil se estiver tudo certo.
    var validationError: String? {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanHost.isEmpty || !(1...65535).contains(port) {
            return "Host ou porta inválidos."
        }
        if !passphrase.isEmpty && !(10...79).contains(passphrase.count) {
            return "A senha SRT precisa ter de 10 a 79 caracteres (ou ficar vazia)."
        }
        if returnEnabled {
            let cleanReturn = returnHost.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanReturn.isEmpty || !(1...65535).contains(returnPort) {
                return "IP ou porta do retorno inválidos."
            }
        }
        return nil
    }

    // MARK: Persistência

    private static let storageKey = "streamSettings"

    static func load() -> StreamSettings {
        guard
            let data = UserDefaults.standard.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode(StreamSettings.self, from: data)
        else {
            return StreamSettings()
        }
        return saved
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
