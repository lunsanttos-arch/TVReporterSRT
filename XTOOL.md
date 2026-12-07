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

## 4. Ligar o iPhone no Ubuntu (pelo cabo)

No **PowerShell como administrador** (só a primeira vez instala o programa):

```powershell
winget install usbipd
usbipd list
```

Ache a linha do **Apple iPhone** e anote o BUSID (ex.: `2-3`). Depois:

```powershell
usbipd bind --busid 2-3
usbipd attach --wsl --busid 2-3
```

O `attach` precisa ser feito de novo toda vez que reconectar o cabo.

No Ubuntu, confira:

```bash
ideviceinfo -k DeviceName
```

Se aparecer `Password protected`, desbloqueie o iPhone e rode `idevicepair pair`
(toque em **Confiar** no iPhone e rode de novo até aparecer SUCCESS).

- Se aparecer o nome do iPhone, está pronto.
- Se o iPhone perguntar **"Confiar neste computador?"**, toque em **Confiar**.
- Se disser que não achou o aparelho, abra outra janela do Ubuntu, rode
  `sudo usbmuxd -f` e deixe aberta.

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

- **`AFCClient.Error.muxError`**: o cabo pelo WSL falhou. Alternativa: instale o
  iTunes da Microsoft Store e siga
  [este passo a passo](https://github.com/xtool-org/xtool/issues/19#issuecomment-2898986718).
- **Erro de FUSE ao rodar o xtool**: rode `sudo apt install -y libfuse2t64`.
- **`Executable "zip" is not found`**: rode `sudo apt install -y zip`.
- **`winget` não encontrado**: o comando foi digitado no Ubuntu; use uma janela de PowerShell (a linha começa com `PS C:\`).
- **App parou de abrir depois de uma semana**: repita o passo 6.

## Para quem quiser compilar no próprio PC

Também dá para compilar e instalar direto com `xtool dev` na pasta do projeto,
mas aí precisa instalar o Swift e o Xcode.xip (vários GB). Veja
<https://xtool.sh/documentation/xtooldocs/installation-linux>.
