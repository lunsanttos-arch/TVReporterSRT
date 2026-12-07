# Instalar no iPhone sem Mac (xtool)

O GitHub monta o app pronto (`TVReporterSRT.ipa`). No seu PC você só usa o
**xtool** para assinar com o seu Apple ID e instalar no iPhone pelo cabo.
Não precisa baixar o Xcode nem instalar o Swift.

> Com Apple ID gratuito o app funciona por **7 dias**. Depois é só repetir o
> passo 6 (instalar de novo). Com a conta paga de desenvolvedor dura 1 ano.

## 1. Instalar o Ubuntu no Windows (WSL) — só uma vez

No **PowerShell como administrador**:

```powershell
wsl --install -d Ubuntu
```

Reinicie o PC, abra o **Ubuntu** pelo menu Iniciar e crie usuário e senha.

## 2. Preparar o Ubuntu — só uma vez

No Ubuntu:

```bash
sudo apt update
sudo apt install -y usbmuxd libimobiledevice-utils libfuse2t64 unzip zip
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o xtool
chmod +x xtool
sudo mv xtool /usr/local/bin/
xtool --help
```

## 3. Entrar com o Apple ID — só uma vez

```bash
xtool auth login
```

Escolha **1 (Password)** se você não paga o programa de desenvolvedor da Apple.
Digite e-mail, senha e o código de 2 fatores. (Se preferir, use um Apple ID
separado só para isso.)

## 4. Ligar o iPhone (pelo iTunes do Windows)

O iPhone fica conectado no **Windows** e o Ubuntu conversa com ele por uma
"ponte". (Passar o iPhone direto pro Ubuntu com `usbipd` trava no passo
`[Connecting]`.)

1. Instale o **iTunes** pela Microsoft Store e deixe aberto.
2. Conecte o iPhone no cabo, desbloqueado. Toque em **Confiar** se ele perguntar
   e confira se o iconezinho do iPhone aparece no iTunes.
3. No Ubuntu, crie a ponte (o Windows pergunta se permite alterações: **Sim**):

```bash
WINDL="$(wslpath "$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')")/Downloads"
cat > "$WINDL/ponte-iphone.ps1" <<'PS'
$ip = (Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias "vEthernet (WSL*").IPAddress | Select-Object -First 1
netsh interface portproxy set v4tov4 listenport=27015 listenaddress=$ip connectport=27015 connectaddress=127.0.0.1
New-NetFirewallRule -DisplayName "WSL iPhone" -Direction Inbound -InterfaceAlias "vEthernet (WSL*" -Action Allow | Out-Null
Write-Host "Ponte criada em $ip"
PS
powershell.exe -NoProfile -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoExit','-ExecutionPolicy','Bypass','-File','$(wslpath -w "$WINDL/ponte-iphone.ps1")'"
```

4. Teste no Ubuntu:

```bash
export USBMUXD_SOCKET_ADDRESS="$(ip route list default | awk '{print $3}'):27015"
idevice_id -l
```

Tem que aparecer um código longo (o do iPhone). Se não aparecer, tire e
coloque o cabo de novo com o iPhone desbloqueado.

> A ponte pode sumir quando o PC reinicia. Se `idevice_id -l` não mostrar nada,
> rode o item 3 de novo. O `export` precisa ser rodado em toda janela nova do Ubuntu.

## 5. Baixar o app pronto

1. Abra <https://github.com/lunsanttos-arch/TVReporterSRT/actions/workflows/xtool-ipa.yml>
2. Clique na execução mais recente com ✅.
3. Em **Artifacts**, baixe **TVReporterSRT-ipa** (vem num .zip).

No Ubuntu (o comando acha sozinho a sua pasta Downloads do Windows):

```bash
cd "$(wslpath "$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')")/Downloads"
unzip -o TVReporterSRT-ipa.zip
```

## 6. Instalar no iPhone

```bash
xtool install TVReporterSRT.ipa
```

Na primeira vez, no iPhone:

- Se pedir **Modo de Desenvolvedor**: Ajustes › Privacidade e Segurança ›
  Modo de Desenvolvedor › ativar (o iPhone reinicia). Rode o comando de novo.
- Para abrir o app: Ajustes › Geral › VPN e Gerenciamento de Dispositivos ›
  seu e-mail › **Confiar**.
- Ao abrir o app, permita **câmera**, **microfone** e **rede local**.

## Problemas comuns

- **Trava em `[Connecting]` ou `muxError`**: use a ponte pelo iTunes do passo 4
  (não o `usbipd`).
- **Erro de FUSE ao rodar o xtool**: rode `sudo apt install -y libfuse2t64`.
- **`Executable "zip" is not found`**: rode `sudo apt install -y zip`.
- **`winget` não encontrado**: o comando foi digitado no Ubuntu; use uma janela de PowerShell (a linha começa com `PS C:\`).
- **App parou de abrir depois de uma semana**: repita o passo 6.

## Para quem quiser compilar no próprio PC

Também dá para compilar e instalar direto com `xtool dev` na pasta do projeto,
mas aí precisa instalar o Swift e o Xcode.xip (vários GB). Veja
<https://xtool.sh/documentation/xtooldocs/installation-linux>.
