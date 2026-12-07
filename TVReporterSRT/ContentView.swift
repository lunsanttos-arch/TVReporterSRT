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
                        VStack(alignment: .leading, spacing: 6) {
                            Text("ÁUDIO")
                                .font(.system(size: 11, weight: .bold))
                            AudioLevelMeter(level: model.audioLevel)
                                .frame(height: 42)
                        }
                        .padding(12)
                        .frame(width: 190)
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
struct AudioLevelMeter: View {
    let level: Float
    private let bars = 14

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 6
            let barWidth = max((geo.size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars), 1)
            let active = min(max(Int((Float(bars) * level).rounded(.up)), 0), bars)
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<bars, id: \.self) { index in
                    let ratio = CGFloat(index + 1) / CGFloat(bars)
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(color(index: index, active: active))
                        .frame(width: barWidth, height: geo.size.height * (0.25 + 0.75 * ratio))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func color(index: Int, active: Int) -> Color {
        if index >= active { return .white.opacity(55 / 255) }
        if index < 9 { return Color(red: 76 / 255, green: 175 / 255, blue: 80 / 255) }
        if index < 12 { return Color(red: 1, green: 193 / 255, blue: 7 / 255) }
        return Color(red: 244 / 255, green: 67 / 255, blue: 54 / 255)
    }
}

/// Mostra uma MTHKView (câmera ou retorno) dentro do SwiftUI.
struct HKViewRepresentable: UIViewRepresentable {
    let view: MTHKView

    func makeUIView(context: Context) -> MTHKView { view }
    func updateUIView(_ uiView: MTHKView, context: Context) {}
}
