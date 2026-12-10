import AVFoundation
import HaishinKit
import SwiftUI

/// Tela principal no mesmo layout do Android (paisagem):
/// engrenagem no canto, botão de live à direita, retorno flutuante e VU meter à esquerda.
struct ContentView: View {
    @EnvironmentObject private var model: BroadcastViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false
    @State private var isZooming = false
    @State private var lastTouch: CGPoint = .zero
    @State private var focusMark: CGPoint?
    @State private var focusMarkTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                HKViewRepresentable(view: model.previewView)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // Gestos na imagem: pinça = zoom, toque = foco, toque longo = trava foco/exposição
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                model.zoomChanged(value.magnification, began: !isZooming)
                                isZooming = true
                            }
                            .onEnded { _ in isZooming = false }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in lastTouch = value.location }
                    )
                    .simultaneousGesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                model.focus(at: value.location, in: geo.size)
                                showFocusMark(at: value.location)
                            }
                    )
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.6)
                            .onEnded { _ in
                                model.lockFocus(at: lastTouch, in: geo.size)
                                showFocusMark(at: lastTouch)
                            }
                    )

                if let mark = focusMark {
                    Rectangle()
                        .stroke(Color.yellow, lineWidth: 1.5)
                        .frame(width: 64, height: 64)
                        .position(mark)
                        .allowsHitTesting(false)
                }

                if model.focusLocked {
                    VStack {
                        Text("AE/AF TRAVADO")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.yellow.opacity(0.85))
                            .padding(.top, 18)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Botão de live + status (centro da direita)
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Button(action: model.toggleLive) {
                            Circle()
                                .fill(model.status.buttonColor)
                                .frame(width: 78, height: 78)
                                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
                                .shadow(radius: 6)
                        }
                        .disabled(model.isBusy)
                        .accessibilityLabel(model.isStreaming ? "Encerrar transmissão" : "Entrar ao vivo")

                        Text(model.status.title)
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.6))

                        // Saúde da conexão: só no ar, numa linha pequena
                        if let health = model.health, model.status == .live {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(healthColor(health.level))
                                    .frame(width: 6, height: 6)
                                Text(health.text)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.87))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.4))
                        }

                        // Bateria/temperatura: só quando há problema
                        if let warning = model.deviceWarning {
                            Text(warning.text)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(warning.critical ? Color(red: 239 / 255, green: 83 / 255, blue: 80 / 255) : Color(red: 1, green: 204 / 255, blue: 128 / 255))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.6))
                        }
                    }
                    .padding(.trailing, 18)
                }

                // Engrenagem (canto superior direito)
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            if model.isStreaming || model.isBusy {
                                model.showToast("Saia do ar antes de alterar as configurações.")
                            } else {
                                showingSettings = true
                            }
                        } label: {
                            Text("⚙")
                                .font(.system(size: 24))
                                .frame(width: 52, height: 52)
                                .background(Color.black.opacity(0.6), in: Circle())
                        }
                        .accessibilityLabel("Configurações")
                    }
                    Spacer()
                }
                .padding(16)

                // VU meter (canto inferior esquerdo)
                VStack {
                    Spacer()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ÁUDIO dBFS")
                                .font(.system(size: 9, weight: .bold))
                            BlackmagicAudioMeter(levels: model.meter, muted: model.settings.muted)
                                .frame(width: 210, height: 42)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.6))
                        Spacer()
                    }
                }
                .padding(.leading, 16)
                .padding(.bottom, 18)

                // Retorno flutuante (arrastável)
                if model.settings.returnEnabled {
                    ReturnPanel(containerSize: geo.size)
                }

                // Avisos
                if let toast = model.toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.black.opacity(0.8), in: Capsule())
                            .padding(.bottom, 24)
                            .padding(.horizontal, 110)
                    }
                    .transition(.opacity)
                    .onTapGesture { model.toast = nil }
                }
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        .task {
            await model.prepare()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                // Tela sempre acesa, como no Android (senão o iPhone bloqueia e a câmera para).
                UIApplication.shared.isIdleTimerDisabled = true
                model.updateVideoOrientation()
                model.startReturnIfEnabled()
            case .background:
                UIApplication.shared.isIdleTimerDisabled = false
                model.stopReturn()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            model.updateVideoOrientation()
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: RunLoop.main)
        ) { _ in
            // Fone conectado/desconectado
            model.applyReturnAudio()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(settings: model.settings)
                .environmentObject(model)
        }
    }

    private func healthColor(_ level: ConnectionHealth.Level) -> Color {
        switch level {
        case .good: return Color(red: 76 / 255, green: 217 / 255, blue: 100 / 255)
        case .fair: return Color(red: 1, green: 193 / 255, blue: 7 / 255)
        case .bad: return Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255)
        }
    }

    private func showFocusMark(at point: CGPoint) {
        focusMark = point
        focusMarkTask?.cancel()
        focusMarkTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            focusMark = nil
        }
    }
}

/// Janela do retorno: arraste pela barra de cima.
private struct ReturnPanel: View {
    @EnvironmentObject private var model: BroadcastViewModel
    let containerSize: CGSize

    @State private var position: CGPoint = CGPoint(x: 16, y: 16)
    @State private var dragStart: CGPoint?
    @AppStorage("returnPanelX") private var savedX: Double = 16
    @AppStorage("returnPanelY") private var savedY: Double = 16

    private let size = CGSize(width: 250, height: 160)

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            HKViewRepresentable(view: model.returnPlayer.view)
                .allowsHitTesting(false)

            HStack {
                Text("RETORNO")
                    .font(.system(size: 11, weight: .bold))
                Spacer()
                Button(action: model.cycleReturnAudioOutput) {
                    Text(audioButtonTitle)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(noHeadphones ? Color(red: 1, green: 204 / 255, blue: 128 / 255) : .white)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(Color.white.opacity(0.2))
                }
                .accessibilityLabel("Trocar saída do áudio do retorno")
                Text(model.returnState)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(returnColor)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Color.black.opacity(0.6))
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        // Arrasta tocando em qualquer parte do retorno; a posição fica salva.
        .gesture(
            DragGesture()
                .onChanged { value in
                    let start = dragStart ?? position
                    if dragStart == nil { dragStart = start }
                    position = clamp(CGPoint(
                        x: start.x + value.translation.width,
                        y: start.y + value.translation.height
                    ))
                }
                .onEnded { _ in
                    dragStart = nil
                    savedX = position.x
                    savedY = position.y
                }
        )
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.33), lineWidth: 1))
        .shadow(radius: 10)
        .position(x: position.x + size.width / 2, y: position.y + size.height / 2)
        .onChange(of: containerSize) { _, _ in position = clamp(position) }
        .onAppear { position = clamp(CGPoint(x: savedX, y: savedY)) }
    }

    private var noHeadphones: Bool {
        model.settings.returnAudioOutput == .headphonesOnly && !model.headphonesConnected
    }

    private var audioButtonTitle: String {
        noHeadphones ? "🎧 SEM FONE" : model.settings.returnAudioOutput.shortLabel
    }

    private var returnColor: Color {
        switch model.returnState {
        case "RETORNO OK": return Color(red: 129 / 255, green: 199 / 255, blue: 132 / 255)
        case "ERRO", "SEM SINAL": return Color(red: 239 / 255, green: 83 / 255, blue: 80 / 255)
        default: return Color(red: 1, green: 204 / 255, blue: 128 / 255)
        }
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), max(containerSize.width - size.width, 0)),
            y: min(max(point.y, 0), max(containerSize.height - size.height, 0))
        )
    }
}

/// VU meter de 14 barras, mesmas cores e proporções do Android.
/// Medidor de áudio no estilo das câmeras Blackmagic: dois canais horizontais em dBFS,
/// escala de -60 a 0, verde/amarelo/vermelho, queda suave e marcador de pico.
/// Mesmo desenho do app Android.
struct BlackmagicAudioMeter: View {
    let levels: MeterLevels
    let muted: Bool

    private let floor = AudioLevelTap.floorDb
    private let marks: [Int] = [0, -6, -12, -18, -24, -36, -48]

    var body: some View {
        Canvas { context, size in
            let left: CGFloat = 12
            let right = size.width - 6
            let scaleHeight: CGFloat = 12
            let barHeight: CGFloat = 9
            let gap: CGFloat = 5

            func x(_ db: Float) -> CGFloat {
                left + CGFloat((db - floor) / (0 - floor)) * (right - left)
            }

            // Escala em cima
            for mark in marks {
                let xx = x(Float(mark))
                context.draw(
                    Text("\(mark)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8)),
                    at: CGPoint(x: xx, y: 5)
                )
                context.fill(
                    Path(CGRect(x: xx - 0.5, y: scaleHeight, width: 1, height: 2 * (barHeight + gap))),
                    with: .color(.white.opacity(0.27))
                )
            }

            let channels = [(levels.left, levels.peakLeft), (levels.right, levels.peakRight)]
            for (index, channel) in channels.enumerated() {
                let top = scaleHeight + gap / 2 + CGFloat(index) * (barHeight + gap)
                context.draw(
                    Text("\(index + 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8)),
                    at: CGPoint(x: 4, y: top + barHeight / 2)
                )
                context.fill(Path(CGRect(x: left, y: top, width: right - left, height: barHeight)), with: .color(.white.opacity(0.35)))

                var db = floor
                while db < channel.0 {
                    let next = min(db + 1, channel.0)
                    context.fill(
                        Path(CGRect(x: x(db), y: top, width: x(next) - x(db), height: barHeight)),
                        with: .color(color(for: db))
                    )
                    db = next
                }

                if channel.1 > floor + 1 {
                    context.fill(
                        Path(CGRect(x: x(channel.1) - 1.5, y: top, width: 3, height: barHeight)),
                        with: .color(color(for: channel.1))
                    )
                }
            }

            if muted {
                context.draw(
                    Text("MUTE").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255)),
                    at: CGPoint(x: (left + right) / 2, y: scaleHeight + barHeight + gap)
                )
            }
        }
    }

    private func color(for db: Float) -> Color {
        if db >= -6 { return Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255) }
        if db >= -18 { return Color(red: 1, green: 193 / 255, blue: 7 / 255) }
        return Color(red: 76 / 255, green: 217 / 255, blue: 100 / 255)
    }
}

/// Mostra uma MTHKView (câmera ou retorno) dentro do SwiftUI.
struct HKViewRepresentable: UIViewRepresentable {
    let view: MTHKView

    func makeUIView(context: Context) -> MTHKView { view }
    func updateUIView(_ uiView: MTHKView, context: Context) {}
}
