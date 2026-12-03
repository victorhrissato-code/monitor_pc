# Monitor do PC

Painel de sensores no estilo do SensorPanel do AIDA64, sem depender dele.

## Como abrir

Dois cliques em `Monitor do PC.cmd`. O Windows pede permissão de administrador (necessária para
temperatura da CPU, VCore, placa-mãe e discos) e o painel abre numa janela sem borda. Para mover, arraste por qualquer parte do painel; para mudar o tamanho, puxe o canto de baixo à direita. Posição e tamanho ficam guardados em `%LOCALAPPDATA%\MonitorPC\janela.json` (`"sempreNaFrente": true` deixa a janela por cima das outras).
Janela mais alta do que larga = arranjo em pé (monitor na vertical); **TELA CHEIA** ocupa o monitor onde a janela está.
Para fechar tudo, botão **ENCERRAR** no canto de baixo do painel.

## Primeira vez: driver PawnIO

O LibreHardwareMonitor lê os sensores da CPU e da placa-mãe por um driver chamado PawnIO.
Instalar uma vez: abrir `vendor\lhm\LibreHardwareMonitor.exe` como administrador e aceitar
"PawnIO is not installed, do you want to install it?". Depois pode fechar esse programa.

Sem o driver (ou sem administrador) o painel funciona, mas esses campos ficam com "—".

## Peças

- `coletor.ps1` — lê os sensores (LibreHardwareMonitorLib + Windows) e serve `http://localhost:8787/`
  (só para o próprio PC). Lê só quando o painel pede, uma vez por segundo.
- `painel\index.html` — a tela.
- `abrir.ps1` / `Monitor do PC.cmd` — liga o coletor (troca um que esteja sem administrador) e abre a janela.
- `janela.ps1` — a janela sem borda (WebView2). `vendor\webview2\` — biblioteca WebView2 1.0.4314.35 da Microsoft (NuGet).
- `vendor\lhm\` — LibreHardwareMonitor 0.9.6 (github.com/LibreHardwareMonitor, licença MPL 2.0).
- `tools\probe.ps1` — lista todos os sensores que o PC entrega (para ajustar o painel).

## De onde vem cada número

CPU %, GPU (uso, temperatura, clock, VRAM, ventoinha, W, FPS em tela cheia) e memória: LibreHardwareMonitor.
Temperatura/VCore/W da CPU, placa-mãe e discos: LibreHardwareMonitor com administrador + PawnIO.
SSD e HDD mostram o disco mais quente de cada tipo. Unidades, rede, Hz da tela e tempo ligado: Windows.

## Início com o Windows, bandeja e mouse

- **Iniciar com o Windows:** duas tarefas agendadas, sem atalhos (.lnk). "Monitor do PC - coletor" sobe o coletor como
  administrador sem perguntar; "Monitor do PC - painel" abre o painel ao entrar no Windows (seu usuário, sem
  administrador, por `conhost --headless` para não abrir janela do Windows Terminal). `Monitor do PC.cmd` só dispara a
  tarefa do painel. Para recriar as duas: `Iniciar com o Windows.cmd` (pede administrador uma vez); para desfazer:
  `Nao iniciar com o Windows.cmd`.
  Não usar atalho .lnk que abra o PowerShell escondido: o Kaspersky acusa como trojan (HEUR:Trojan.WinLNK.Agent.gen,
  26/11/2026).- **Bandeja:** a janela não tem botão na barra de tarefas; o ícone redondo fica ao lado do relógio do Windows
  (clique = trazer a janela; botão direito = Tela cheia, Sempre na frente, Encerrar).
- **Formato:** ao soltar o canto, a altura se ajusta ao formato do painel (sem faixas sobrando).
- **Bateria do mouse (Logitech G703):** `mouse.ps1`. A % é a que o G HUB registra (`%LOCALAPPDATA%\LGHUB\settings.db` e `settings.db-wal`, onde ficam as gravações recentes; vale a entrada mais nova),
  lida a cada 10 segundos; com o G HUB fechado, vira estimativa pela tensão lida do mouse (HID++), marcada com "~".
  O raio (⚡) vem do próprio mouse.