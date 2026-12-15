# TVReporterSRT

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Protótipo de aplicativo iPhone para contribuição de vídeo ao vivo via SRT,
pensado para ligação direta com vMix.

> **English summary:** iPhone app for live video contribution over SRT (H.264/AAC, 1080p) straight into vMix, with camera and audio input selection, bitrate control, mute and an SRT return feed. Builds on GitHub Actions and installs without a Mac.

## Ambiente principal

O projeto está preparado para desenvolvimento no **Windows**.

Você edita pelo VS Code, envia o código para o GitHub e o GitHub Actions
compila usando um runner macOS/Xcode.

Leia primeiro:

**`WINDOWS.md`**

## Instalar no iPhone sem Mac

Siga **`XTOOL.md`**: o GitHub gera o `TVReporterSRT.ipa` e você instala pelo
Windows (WSL) com `xtool install`.

## Configuração SRT padrão

- SRT Caller
- Host: `192.168.20.53`
- Porta: `6767`
- Latência: `200 ms`

No vMix use SRT Listener na porta `6767`.

## Funções (iguais ao app Android)

- Tela em paisagem: botão de live à direita, engrenagem no canto, VU meter e
  retorno flutuante (arrastável) à esquerda
- 1080p, H.264 + AAC, SRT Caller com host, porta, StreamID, senha e latência
- Bitrate (2 a 8 Mbps) e 30/60 fps
- Escolha de câmera (traseiras, frontal, externa) e de entrada de áudio
- Mute
- Retorno SRT do vMix (Caller, porta padrão `6777`, latência 200 ms)
- Configurações salvas no aparelho; aviso se a conexão SRT cair

## Estrutura

- `TVReporterSRT/` — código Swift/SwiftUI
- `project.yml` — projeto XcodeGen
- `.github/workflows/ios-build.yml` — build automático sem assinatura
- `.github/workflows/ios-archive.yml` — archive assinado para iPhone
- `.github/workflows/xtool-ipa.yml` — gera o .ipa para instalar com o xtool
- `Package.swift`, `xtool.yml`, `Support/Info-xtool.plist` — configuração do xtool
- `scripts/setup-windows.ps1` — ajuda para inicializar o Git no Windows

## Primeiro objetivo

Conseguir um build verde no workflow `iOS Build Check`.

Depois disso:

1. validar câmera e áudio;
2. validar SRT;
3. reduzir latência;
4. adicionar reconexão;
5. adicionar estatísticas de rede;
6. preparar TestFlight.

## Santtos broadcast suite

Open-source tools for small TV stations, maintained by
[@lunsanttos-arch](https://github.com/lunsanttos-arch):

- [SanTTos Playout](https://github.com/lunsanttos-arch/santtostv-playout): TV playout and automation (Windows)
- [Santtos Intercom](https://github.com/lunsanttos-arch/Santtos-Intercom): production intercom (browser, Windows, Android, iPhone)
- [TVReporterSRT](https://github.com/lunsanttos-arch/TVReporterSRT) and [TVReporterSRT-Android](https://github.com/lunsanttos-arch/TVReporterSRT-Android): live SRT contribution from phones
- [Santtos Virtual Cable](https://github.com/lunsanttos-arch/Santtos-Virtual-Cable): low-latency virtual audio cable (Windows)
- [SanttosSignage](https://github.com/lunsanttos-arch/SanttosSignage): digital signage player (Android TV)

## License / Licenca

Source code released under the [MIT License](LICENSE). Third-party components
keep their own licenses: [HaishinKit.swift](https://github.com/HaishinKit/HaishinKit.swift) (BSD-3-Clause).
