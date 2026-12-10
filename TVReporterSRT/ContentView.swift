import AVFoundation
import HaishinKit
import SwiftUI

/// Tela principal no mesmo layout do Android (paisagem):
/// engrenagem no canto, botão de live à direita, retorno flutuante e VU meter à esquerda.
struct ContentView: View {
    @EnvironmentObject private var model: BroadcastViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                HKViewRepresentable(view: model.previewView)
                    .ignoresSafeArea()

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
                        VStack(spacing: 4) {
                            Text("ÁUDIO dBFS")
                                .font(.system(size: 9, weight: .bold))
                            BlackmagicAudioMeter(levels: model.meter, muted: model.settings.muted)
                                .frame(width: 64, height: 140)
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
}

/// Janela do retorno: arraste pela barra de cima.
private struct ReturnPanel: View {
    @EnvironmentObject private var model: BroadcastViewModel
    let containerSize: CGSize

    @State private var position: CGPoint = CGPoint(x: 16, y: 16)
    @State private var dragStart: CGPoint?

    private let size = CGSize(width: 250, height: 160)

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            HKViewRepresentable(view: model.returnPlayer.view)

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
            .contentShape(Rectangle())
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
                    .onEnded { _ in dragStart = nil }
            )
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.33), lineWidth: 1))
        .shadow(radius: 10)
        .position(x: position.x + size.width / 2, y: position.y + size.height / 2)
        .onChange(of: containerSize) { _, _ in position = clamp(position) }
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
/// Medidor de áudio no estilo das câmeras Blackmagic: dois canais verticais em dBFS,
/// escala de -60 a 0, verde/amarelo/vermelho, queda suave e marcador de pico.
/// Mesmo desenho do app Android.
struct BlackmagicAudioMeter: View {
    let levels: MeterLevels
    let muted: Bool

    private let floor = AudioLevelTap.floorDb
    private let marks: [Int] = [0, -6, -12, -18, -24, -36, -48]

    var body: some View {
        Canvas { context, size in
            let labelWidth: CGFloat = 22
            let top: CGFloat = 6
            let bottom = size.height - 14
            let barWidth: CGFloat = 12
            let gap: CGFloat = 6

            func y(_ db: Float) -> CGFloat {
                bottom - CGFloat((db - floor) / (0 - floor)) * (bottom - top)
            }

            for mark in marks {
                let yy = y(Float(mark))
                context.draw(
                    Text("\(mark)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8)),
                    at: CGPoint(x: labelWidth - 3, y: yy),
                    anchor: .trailing
                )
                context.fill(
                    Path(CGRect(x: labelWidth, y: yy - 0.5, width: 2 * (barWidth + gap), height: 1)),
                    with: .color(.white.opacity(0.27))
                )
            }

            let channels = [(levels.left, levels.peakLeft), (levels.right, levels.peakRight)]
            for (index, channel) in channels.enumerated() {
                let left = labelWidth + gap + CGFloat(index) * (barWidth + gap)
                context.fill(Path(CGRect(x: left, y: top, width: barWidth, height: bottom - top)), with: .color(.white.opacity(0.35)))

                var db = floor
                while db < channel.0 {
                    let next = min(db + 1, channel.0)
                    context.fill(
                        Path(CGRect(x: left, y: y(next), width: barWidth, height: y(db) - y(next))),
                        with: .color(color(for: db))
                    )
                    db = next
                }

                if channel.1 > floor + 1 {
                    context.fill(
                        Path(CGRect(x: left, y: y(channel.1) - 1.5, width: barWidth, height: 3)),
                        with: .color(color(for: channel.1))
                    )
                }

                context.draw(
                    Text("\(index + 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8)),
                    at: CGPoint(x: left + barWidth / 2, y: size.height - 6)
                )
            }

            if muted {
                context.draw(
                    Text("MUTE").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255)),
                    at: CGPoint(x: size.width / 2 + 10, y: (top + bottom) / 2)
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
