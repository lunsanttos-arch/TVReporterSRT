import SwiftUI

/// Configurações com os mesmos campos do app Android. Só grava ao tocar em Salvar.
struct SettingsView: View {
    @EnvironmentObject private var model: BroadcastViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var draft: StreamSettings
    @State private var portText: String
    @State private var returnPortText: String
    @State private var cameras: [DeviceChoice] = []
    @State private var microphones: [DeviceChoice] = []
    @State private var errorMessage: String?
    @State private var tab = Tab.basic
    @State private var profileNames = ProfileStore.names
    @State private var selectedProfile = ProfileStore.activeName ?? ""
    @State private var askingProfileName = false
    @State private var newProfileName = ""
    @State private var confirmingDelete = false

    private enum Tab: String, CaseIterable {
        case basic = "Básico"
        case advanced = "Avançado"
    }

    init(settings: StreamSettings) {
        _draft = State(initialValue: settings)
        _portText = State(initialValue: String(settings.port))
        _returnPortText = State(initialValue: String(settings.returnPort))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Aba", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }

                if tab == .basic {
                    basicSections
                } else {
                    advancedSections
                }
            }
            .navigationTitle("Configurações")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar", action: save)
                }
            }
            .alert("Confira as configurações", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: refreshDevices)
            .alert("Nome do perfil", isPresented: $askingProfileName) {
                TextField("Ex.: Rua 4G, Estúdio, Evento", text: $newProfileName)
                Button("Cancelar", role: .cancel) {}
                Button("Salvar") { saveProfile() }
            } message: {
                Text("Salva as configurações desta tela com esse nome.")
            }
            .confirmationDialog("Excluir o perfil \"\(selectedProfile)\"?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    ProfileStore.delete(selectedProfile)
                    profileNames = ProfileStore.names
                    selectedProfile = ""
                }
            }
        }
    }

    @ViewBuilder
    private var basicSections: some View {
        Section("Perfil") {
            Picker("Perfil", selection: $selectedProfile) {
                Text("Nenhum").tag("")
                ForEach(profileNames, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: selectedProfile) { _, name in
                loadProfile(name)
            }
            Button("Salvar como perfil…") {
                newProfileName = selectedProfile
                askingProfileName = true
            }
            if !selectedProfile.isEmpty {
                Button("Excluir perfil", role: .destructive) {
                    confirmingDelete = true
                }
            }
        }

        Section("Câmera") {
            Picker("Câmera", selection: $draft.cameraID) {
                Text("Automática (traseira)").tag(String?.none)
                ForEach(cameras) { camera in
                    Text(camera.label).tag(Optional(camera.id))
                }
            }
        }

        Section("Microfone / entrada de áudio") {
            Picker("Entrada", selection: $draft.microphoneID) {
                Text("Automático do iOS").tag(String?.none)
                ForEach(microphones) { mic in
                    Text(mic.label).tag(Optional(mic.id))
                }
            }
            Button("Atualizar dispositivos") {
                refreshDevices()
                model.showToast("Dispositivos atualizados.")
            }
            Toggle("Transmitir sem áudio (mute)", isOn: $draft.muted)
        }

        Section("Vídeo") {
            Picker("Resolução", selection: $draft.resolution) {
                Text("1080p (1920×1080)").tag(1080)
                Text("720p (1280×720)").tag(720)
            }
        }

        Section {
            Toggle("Ativar retorno para o repórter", isOn: $draft.returnEnabled)
            Picker("Saída do áudio", selection: $draft.returnAudioOutput) {
                ForEach(ReturnAudioOutput.allCases) { output in
                    Text(output.label).tag(output)
                }
            }
            VStack(alignment: .leading) {
                Text("Volume do retorno: \(draft.returnVolume)%")
                Slider(
                    value: Binding(
                        get: { Double(draft.returnVolume) },
                        set: { draft.returnVolume = Int($0.rounded()) }
                    ),
                    in: 0...100,
                    step: 5
                )
            }
        } header: {
            Text("Retorno SRT")
        } footer: {
            Text("IP e porta do retorno ficam na aba Avançado. Fone Bluetooth: o retorno sai nele e o microfone continua o do iPhone/lapela.")
        }

    }

    @ViewBuilder
    private var advancedSections: some View {
        Section("Transmissão SRT (vMix)") {
            TextField("Host / IP", text: $draft.host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Porta", text: $portText)
                .keyboardType(.numberPad)
            TextField("StreamID (opcional)", text: $draft.streamID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Senha SRT (opcional, 10 a 79 caracteres)", text: $draft.passphrase)
        }

        Section {
            TextField("IP do retorno", text: $draft.returnHost)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Porta", text: $returnPortText)
                .keyboardType(.numberPad)
        } header: {
            Text("Retorno SRT")
        } footer: {
            Text("O app conecta como SRT Caller. No vMix, configure a saída de retorno como Listener.")
        }

        Section {
            Picker("Bitrate", selection: $draft.bitrateMbps) {
                ForEach(StreamSettings.bitrateOptions, id: \.self) { Text("\($0) Mbps").tag($0) }
            }
            Picker("Latência SRT", selection: $draft.latencyMs) {
                ForEach(StreamSettings.latencyOptions, id: \.self) { Text("\($0) ms").tag($0) }
            }
            Picker("FPS", selection: $draft.fps) {
                ForEach(StreamSettings.fpsOptions, id: \.self) { Text("\($0) fps").tag($0) }
            }
            Toggle("Bitrate adaptativo", isOn: $draft.adaptiveBitrate)
        } header: {
            Text("Qualidade")
        } footer: {
            Text("Bitrate adaptativo baixa a qualidade sozinho quando a rede piora e volta quando melhora.")
        }

        Section {
            Text("Vídeo \(draft.resolution)p (\(draft.width)×\(draft.height)), H.264 + AAC, SRT Caller → vMix Listener.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func refreshDevices() {
        cameras = Devices.cameras()
        microphones = Devices.microphones()
        if let id = draft.cameraID, !cameras.contains(where: { $0.id == id }) {
            draft.cameraID = nil
        }
        if let id = draft.microphoneID, !microphones.contains(where: { $0.id == id }) {
            draft.microphoneID = nil
        }
    }

    /// Monta as configurações a partir da tela (nil se algo estiver inválido).
    private func validatedDraft() -> StreamSettings? {
        var result = draft
        result.host = result.host.trimmingCharacters(in: .whitespacesAndNewlines)
        result.returnHost = result.returnHost.trimmingCharacters(in: .whitespacesAndNewlines)
        result.streamID = result.streamID.trimmingCharacters(in: .whitespacesAndNewlines)
        result.port = Int(portText.trimmingCharacters(in: .whitespaces)) ?? 0
        result.returnPort = Int(returnPortText.trimmingCharacters(in: .whitespaces)) ?? 0
        if !result.returnEnabled, !(1...65535).contains(result.returnPort) {
            result.returnPort = StreamSettings().returnPort
        }

        if let message = result.validationError {
            errorMessage = message
            return nil
        }
        return result
    }

    private func save() {
        guard let result = validatedDraft() else { return }
        model.saveSettings(result)
        dismiss()
    }

    private func saveProfile() {
        let name = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "Digite um nome para o perfil."
            return
        }
        guard let result = validatedDraft() else { return }
        ProfileStore.save(result, as: name)
        profileNames = ProfileStore.names
        selectedProfile = name
        model.showToast("Perfil \"\(name)\" salvo.")
    }

    /// Carrega o perfil na tela (vale ao tocar em Salvar).
    private func loadProfile(_ name: String) {
        guard !name.isEmpty, let profile = ProfileStore.settings(named: name) else { return }
        ProfileStore.activeName = name
        draft = profile
        portText = String(profile.port)
        returnPortText = String(profile.returnPort)
        refreshDevices()
    }
}
