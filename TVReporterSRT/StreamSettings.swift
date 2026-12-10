import Foundation

/// Onde o áudio do retorno sai. Mesmas opções do app Android.
enum ReturnAudioOutput: String, Codable, CaseIterable, Identifiable {
    case headphonesOnly = "fone"
    case automatic = "auto"
    case off = "mudo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .headphonesOnly: return "Só no fone (sem fone, fica mudo)"
        case .automatic: return "Fone ou alto-falante (automático)"
        case .off: return "Sem som"
        }
    }

    var shortLabel: String {
        switch self {
        case .headphonesOnly: return "🎧 FONE"
        case .automatic: return "🔊 AUTO"
        case .off: return "🔇 MUDO"
        }
    }

    var next: ReturnAudioOutput {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// Configurações da transmissão. Mesmos campos e padrões do app Android.
struct StreamSettings: Codable, Equatable {
    // Conexão SRT (Caller -> vMix Listener)
    var host: String = "192.168.20.53"
    var port: Int = 6767
    var streamID: String = ""
    var passphrase: String = ""
    var latencyMs: Int = 200

    // Qualidade
    var resolution: Int = 1080
    var bitrateMbps: Int = 4
    var fps: Int = 30
    var muted: Bool = false
    var adaptiveBitrate: Bool = true

    // Dispositivos (nil = automático)
    var cameraID: String?
    var microphoneID: String?

    // Retorno SRT (o app conecta como Caller; no vMix a saída de retorno fica como Listener)
    var returnEnabled: Bool = false
    var returnHost: String = "192.168.20.53"
    var returnPort: Int = 6777
    var returnAudioOutput: ReturnAudioOutput = .headphonesOnly
    var returnVolume: Int = 100

    static let resolutionOptions = [1080, 720]
    var width: Int { resolution == 720 ? 1280 : 1920 }
    var height: Int { resolution == 720 ? 720 : 1080 }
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
        resolution = try c.decodeIfPresent(Int.self, forKey: .resolution) ?? d.resolution
        bitrateMbps = try c.decodeIfPresent(Int.self, forKey: .bitrateMbps) ?? d.bitrateMbps
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? d.fps
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? d.muted
        adaptiveBitrate = try c.decodeIfPresent(Bool.self, forKey: .adaptiveBitrate) ?? d.adaptiveBitrate
        cameraID = try c.decodeIfPresent(String.self, forKey: .cameraID)
        microphoneID = try c.decodeIfPresent(String.self, forKey: .microphoneID)
        returnEnabled = try c.decodeIfPresent(Bool.self, forKey: .returnEnabled) ?? d.returnEnabled
        returnHost = try c.decodeIfPresent(String.self, forKey: .returnHost) ?? d.returnHost
        returnPort = try c.decodeIfPresent(Int.self, forKey: .returnPort) ?? d.returnPort
        returnAudioOutput = (try? c.decodeIfPresent(ReturnAudioOutput.self, forKey: .returnAudioOutput)) ?? d.returnAudioOutput
        returnVolume = try c.decodeIfPresent(Int.self, forKey: .returnVolume) ?? d.returnVolume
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

/// Perfis salvos: cópias nomeadas das configurações (igual ao app Android).
enum ProfileStore {
    private static let key = "profiles"
    private static let activeKey = "activeProfile"

    static var names: [String] {
        all().keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static var activeName: String? {
        get { UserDefaults.standard.string(forKey: activeKey) }
        set { UserDefaults.standard.set(newValue, forKey: activeKey) }
    }

    static func settings(named name: String) -> StreamSettings? {
        guard let data = all()[name] else { return nil }
        return try? JSONDecoder().decode(StreamSettings.self, from: data)
    }

    static func save(_ settings: StreamSettings, as name: String) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        var profiles = all()
        profiles[name] = data
        UserDefaults.standard.set(profiles, forKey: key)
        activeName = name
    }

    static func delete(_ name: String) {
        var profiles = all()
        profiles[name] = nil
        UserDefaults.standard.set(profiles, forKey: key)
        if activeName == name { activeName = nil }
    }

    private static func all() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
    }
}
