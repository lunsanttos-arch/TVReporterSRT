@preconcurrency import AVFoundation
import Foundation

/// Lista de câmeras e entradas de áudio, como no seletor do app Android.
struct DeviceChoice: Identifiable, Hashable {
    let id: String
    let label: String
}

enum Devices {
    static func cameras() -> [DeviceChoice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInWideAngleCamera,
                .builtInUltraWideCamera,
                .builtInTelephotoCamera,
                .external
            ],
            mediaType: .video,
            position: .unspecified
        )
        return session.devices.map { device in
            let side: String
            switch device.position {
            case .front: side = "Frontal"
            case .back: side = "Traseira"
            default: side = "Externa"
            }
            let lens: String
            switch device.deviceType {
            case .builtInWideAngleCamera: lens = "Grande-angular"
            case .builtInUltraWideCamera: lens = "Ultra-angular"
            case .builtInTelephotoCamera: lens = "Teleobjetiva"
            default: lens = device.localizedName
            }
            return DeviceChoice(id: device.uniqueID, label: "\(side) • \(lens)")
        }
    }

    static func camera(id: String?) -> AVCaptureDevice? {
        if let id, let device = AVCaptureDevice(uniqueID: id) {
            return device
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video)
    }

    static func microphones() -> [DeviceChoice] {
        let inputs = AVAudioSession.sharedInstance().availableInputs ?? []
        return inputs.map { port in
            let type: String
            switch port.portType {
            case .builtInMic: type = "Microfone interno"
            case .headsetMic: type = "Headset P2"
            case .usbAudio: type = "Áudio USB"
            case .bluetoothHFP: type = "Bluetooth"
            case .carAudio: type = "Áudio do carro"
            default: type = "Entrada de áudio"
            }
            let name = port.portName
            let label = name.caseInsensitiveCompare(type) == .orderedSame || name.isEmpty ? type : "\(type) • \(name)"
            return DeviceChoice(id: port.uid, label: label)
        }
    }

    /// Escolhe a entrada de áudio no iOS (nil = automático do sistema).
    static func applyMicrophone(id: String?) {
        let session = AVAudioSession.sharedInstance()
        let port = id.flatMap { uid in session.availableInputs?.first { $0.uid == uid } }
        try? session.setPreferredInput(port)
    }

    static func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playAndRecord,
            mode: .videoRecording,
            options: [.defaultToSpeaker, .allowBluetooth]
        )
        try? session.setPreferredSampleRate(48_000)
        try? session.setActive(true)
    }
}
