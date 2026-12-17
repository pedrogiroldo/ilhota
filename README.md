<p align="center">
  <img src="docs/icon.png" width="160" alt="Ícone da Ilhota">
</p>

<h1 align="center">Ilhota</h1>

<p align="center">
  Uma ilha no notch do seu Mac: música, calendário, timers e avisos do sistema,<br>
  com animações que parecem feitas pela Apple.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Baixar a última versão</b></a> ·
  macOS 15 ou mais novo · Apple Silicon e Intel · grátis e de código aberto (GPL-3.0)
</p>

<p align="center">
  <img src="docs/hero.png" alt="A Ilhota aberta mostrando a música que está tocando">
</p>

## O que ela faz

Passe o mouse ou clique no notch e a ilha se abre. Deslize para baixo para trocar de página.

<p align="center"><img src="docs/pages.png" alt="Páginas da ilha: Tocando agora, Calendário e Timers"></p>

- **Tocando agora**: capa, título, barra de progresso que dá para arrastar e controles de qualquer app
  (Spotify, Música, navegador…). Com o notch fechado, a capa e um waveform ficam dos lados.
- **Calendário**: os próximos compromissos de hoje e amanhã, com o link da reunião.
- **Timers**: um clique para 1, 5, 10 ou 25 minutos.

E quando algo acontece, a ilha avisa e some sozinha:

<p align="center"><img src="docs/alerts.png" alt="Avisos: nova faixa, volume, carregador, evento, Foco e fone conectado"></p>

- Nova música, volume e brilho, carregador ligado e bateria fraca.
- Evento chegando e evento começando.
- Modo Foco ligado ou desligado.
- Fone Bluetooth conectado, com a bateria dele.

Tudo pode ser ligado ou desligado em **Ajustes**, no ícone da Ilhota na barra de menus.

## Instalar

1. Baixe o `Ilhota.dmg` em [Releases](../../releases/latest).
2. Abra o arquivo e arraste a Ilhota para **Aplicativos**.
3. Abra a Ilhota. Ela é assinada e notarizada pela Apple, então abre sem avisos.

Para a Ilhota abrir junto com o Mac: Ajustes → Geral → **Abrir ao iniciar sessão**.

## Permissões

Nenhuma é obrigatória. Sem uma delas, só o recurso correspondente deixa de funcionar.

| Permissão | Para quê |
| --- | --- |
| Calendário | Mostrar e avisar dos seus eventos. |
| Bluetooth | Avisar quando um fone conecta e mostrar a bateria. |
| Acessibilidade | Esconder o aviso de volume do macOS e mostrar o brilho na ilha. A Ilhota só lê as teclas de volume, brilho e mídia. |
| Gravação do áudio do sistema | Só se você ligar o waveform com o som real. O som é analisado na hora e nada é gravado. |

**Privacidade:** a Ilhota não acessa a internet. Nada do que ela vê sai do seu Mac.

## Compilar

Precisa do Xcode (ou das Command Line Tools) com Swift 6.

```bash
./build.sh            # gera build/Ilhota.app
./build.sh --install  # copia para ~/Applications e abre
```

O macOS guarda as permissões pela assinatura do app. Para não ter que permitir tudo de novo a cada build,
rode `./make-cert.sh` uma vez: ele cria um certificado local num chaveiro próprio, fora do projeto, e o
`build.sh` passa a usá-lo.

Para gerar o DMG assinado e notarizado (precisa de uma conta de desenvolvedor Apple), veja o começo do
`make-dmg.sh`.

## Como funciona

- **Música:** o macOS só deixa o MediaRemote (framework privado) responder a programas com identificador
  `com.apple.*`. Por isso a música vem de um ajudante pequeno, `IlhotaMediaHelper`, assinado como
  `com.apple.ilhota.mediahelper`, que conversa com o app em JSON.
- **Teclas de volume e brilho:** um `CGEventTap` que só escuta os eventos de teclas especiais.
- **Foco:** não existe API pública, então a Ilhota acompanha as mensagens do `donotdisturbd` no log do
  sistema. Precisa de uma conta de administrador.
- **Waveform real:** um *process tap* do CoreAudio e uma FFT em 6 faixas.
- **Fones:** `IOBluetooth`, com propriedades de bateria não documentadas. Nem todo fone informa a bateria.
- **Brilho:** `DisplayServices` (privado). **Bateria:** `IOPowerSources`. **Calendário:** EventKit.

Por usar APIs privadas, a Ilhota nunca vai estar na App Store, e uma atualização do macOS pode quebrar
alguma parte.

## Desenvolvimento

`open -n build/Ilhota.app --args …` aceita:

| Opção | Efeito |
| --- | --- |
| `--demo` | Música e agenda de exemplo (usado nas imagens deste README) |
| `--pin-expanded [--calendar \| --timers]` | Deixa a ilha aberta numa página |
| `--peek track\|volume\|battery\|power\|device\|focus\|event\|timer` | Mostra um aviso |
| `--settings <seção>` | Abre os Ajustes numa seção |
| `--log-spectrum` | Escreve os níveis do waveform no terminal |
| `--ignore-alcove` | Não se esconder quando o Alcove estiver aberto |

O ícone é desenhado em código: `Tools/make-icon.sh` gera `Resources/AppIcon.icns` a partir de `Tools/icon.swift`.

## Créditos

Inspirada no [Alcove](https://tryalcove.com), de Henrik Ruscon, e na Dynamic Island do iPhone. Se você
gosta da ideia e quer algo mais completo e com suporte, considere comprar o Alcove. A Ilhota foi escrita
do zero e não contém código nem arquivos de outros apps.

## Licença

[GPL-3.0](LICENSE). Você pode usar, estudar, mudar e redistribuir a Ilhota; quem distribuir uma versão
modificada precisa publicar o código dela sob a mesma licença.
