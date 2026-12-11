#Requires -Version 5.1
<#
.SYNOPSIS
    Otimização para jogos, com medição de FPS antes e depois.

.DESCRIPTION
    [1] Verificação do PC gamer: encontra o que mais rouba FPS (monitor em 60 Hz,
        XMP/EXPO desligado, memória em single channel, driver de vídeo antigo,
        notebook na bateria ou jogando na placa de vídeo integrada etc.)
    [2] Medir FPS: mostra um contador de FPS ao vivo por cima do jogo e grava o
        FPS médio, o 1% low e o frametime (médio, 99% e variação) até você apertar
        Ctrl+Shift+F (ou fechar o jogo). Usa o PresentMon (ferramenta gratuita e
        oficial da Intel). Meça ANTES e DEPOIS. Latência de entrada não é medida.
    [3] Otimizações para jogos: Modo de Jogo, Game DVR desligado, otimização de
        jogos em janela, aceleração do mouse desligada, plano de energia e
        verificação da memória virtual e da compressão de memória.
    [4] Modo Sessão de Jogo: enquanto o jogo está aberto, impede o Windows de
        economizar energia nele, baixa a prioridade de launchers/navegadores,
        pausa o Windows Update e mede RAM e temperatura. Prioridade Alta para o
        jogo é opcional (desligada por padrão). Tudo volta ao normal quando o
        jogo fecha.
        No modo automático, uma tarefa agendada visível (janela minimizada, na
        conta do usuário) inicia a sessão sozinha sempre que um jogo abre.
    [5] Prioridade de CPU permanente para um jogo (pelo registro).
    [6] Forçar um jogo a usar a placa de vídeo dedicada (notebooks).
    [7] Histórico de medições, com a comparação antes x depois.
    [8] Avançado: modo MSI, Win32PrioritySeparation, timer global, Power
        Throttling, agendamento de GPU por hardware (HAGS) e perfil multimídia
        (MMCSS, experimental). Nada disso é aplicado sem confirmação.
    [9] Modo automático: liga/desliga a tarefa agendada da sessão de jogo.
    [M] Medir o sistema em repouso (RAM, CPU, GPU, processos, boot, temperatura
        e frequência), antes e depois, com relatório. O que não puder ser medido
        aparece como "indisponível".
    [H] Hardware detectado: Windows (edição, versão e build), CPU (núcleos P/E),
        RAM, placas de vídeo (VRAM e driver), disco, placa-mãe, notebook ou
        desktop, HAGS e MPO, com recomendações. Só lê; nada é alterado.
    [R] Restaurar: desfaz tudo o que este script alterou.

    O backup fica em %ProgramData%\OtimizadorWindows\backup-jogos.json.

.PARAMETER Simular
    Mostra o que seria feito, sem alterar nada.

.PARAMETER SessaoJogo
    Inicia direto o Modo Sessão de Jogo para o executável informado (ex.: cs2.exe).

.PARAMETER PrioridadeAlta
    Usado com -SessaoJogo: dá prioridade de CPU Alta ao jogo durante a sessão.
    Desligado por padrão (alguns anti-cheats bloqueiam ou não gostam disso).

.PARAMETER Monitor
    Uso interno do modo automático: fica esperando um jogo abrir e inicia a
    sessão sozinho. É executado pela tarefa agendada, numa janela minimizada.

.PARAMETER Restaurar
    Desfaz as otimizações para jogos registradas no backup, sem abrir o menu (tudo,
    ou só o que -Grupo ou -Categoria escolherem).

.PARAMETER Grupo
    Usado com -Restaurar: restaura só este ajuste/item do backup (o nome que aparece
    no [R] > [3] e na aba Alterações do AG Vexa).

.PARAMETER Categoria
    Usado com -Restaurar: restaura só esta categoria do backup.

.EXAMPLE
    .\Otimizar-Jogos.ps1
    .\Otimizar-Jogos.ps1 -Restaurar -Grupo 'JOG-MODO-JOGO - Modo de Jogo'
    .\Otimizar-Jogos.ps1 -SessaoJogo cs2.exe
    .\Otimizar-Jogos.ps1 -SessaoJogo cs2.exe -PrioridadeAlta
#>
[CmdletBinding()]
param([switch]$Simular, [string]$SessaoJogo, [switch]$Monitor, [switch]$PrioridadeAlta,
    [switch]$Restaurar, [string]$Grupo, [string]$Categoria)

$ErrorActionPreference = 'Continue'

if ($env:OS -ne 'Windows_NT') { Write-Host 'Este script só funciona no Windows.' -ForegroundColor Red; exit 1 }

$ehAdmin = (New-Object Security.Principal.WindowsPrincipal(
        [Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $ehAdmin -or $PSVersionTable.PSEdition -eq 'Core') {
    $argumentos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($Simular) { $argumentos += '-Simular' }
    if ($SessaoJogo) { $argumentos += '-SessaoJogo', "`"$SessaoJogo`"" }
    if ($Monitor) { $argumentos += '-Monitor' }
    if ($PrioridadeAlta) { $argumentos += '-PrioridadeAlta' }
    if ($Restaurar) { $argumentos += '-Restaurar' }
    if ($Grupo) { $argumentos += '-Grupo', "`"$Grupo`"" }
    if ($Categoria) { $argumentos += '-Categoria', "`"$Categoria`"" }
    $inicio = @{ FilePath = 'powershell.exe'; ArgumentList = $argumentos }
    if (-not $ehAdmin) { $inicio.Verb = 'RunAs' }
    Start-Process @inicio
    exit
}

$Script:DataDir     = Join-Path $env:ProgramData 'OtimizadorWindows'
$Script:BackupFile  = Join-Path $Script:DataDir 'backup-jogos.json'
$Script:FpsFile     = Join-Path $Script:DataDir 'fps-historico.json'
$Script:LogFile     = Join-Path $Script:DataDir ('jogos-{0:yyyyMMdd-HHmmss}.txt' -f (Get-Date))
$Script:SessaoFile  = Join-Path $Script:DataDir 'sessao-jogo-ativa.json'
$Script:NomeTarefa       = 'KitManutencao - Sessao de Jogo'
$Script:ScriptInstalado  = Join-Path $Script:DataDir 'Otimizar-Jogos.ps1'
$Script:AutoConfigFile   = Join-Path $Script:DataDir 'jogos-sessao.json'
$Script:AutoLogFile      = Join-Path $Script:DataDir 'sessao-automatica.txt'
$Script:ExperimentaisFile = Join-Path $Script:DataDir 'ajustes-experimentais.json'
$Script:CacheDisco  = @{}
New-Item -Path $Script:DataDir -ItemType Directory -Force | Out-Null

# Funções comuns do kit (log, backup e registro com verificações): KitComum.psm1, na mesma pasta
$moduloComum = Join-Path $PSScriptRoot 'KitComum.psm1'
if (-not (Test-Path -LiteralPath $moduloComum)) {
    Write-Host "Arquivo KitComum.psm1 não encontrado em $PSScriptRoot. Copie a pasta do kit inteira." -ForegroundColor Red
    if (-not $Monitor) { Read-Host 'Pressione ENTER para sair' | Out-Null }
    exit 1
}
Import-Module $moduloComum -Force -DisableNameChecking
Initialize-KitComum -DataDir $Script:DataDir -BackupFile $Script:BackupFile -LogFile $Script:LogFile -Simular:$Simular `
    -Origem 'Otimizar-Jogos'
$Script:BackupOk = (Import-Backup) -or $Simular
if (-not $Script:BackupOk) {
    # O KitComum bloqueia toda alteração enquanto o backup existente estiver ilegível
    Write-Log "Mova ou corrija o arquivo $Script:BackupFile: até lá, nenhuma alteração será feita." 'ERRO'
}

# ---------------------------------------------------------------------------
# Utilitários
# ---------------------------------------------------------------------------
function Test-Notebook { [bool](Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue) }

# Placas de vídeo físicas (ignora adaptadores virtuais de acesso remoto/streaming)
function Get-PlacasVideo {
    @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' })
}

# RAM instalada (soma dos pentes; a memória reservada para o vídeo integrado não é descontada)
function Get-RamGB {
    $soma = (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object Capacity -Sum).Sum
    if (-not $soma) { $soma = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory }
    return [int][math]::Round($soma / 1GB)
}

# 'HDD', 'SSD' ou 'Desconhecido' para uma letra de unidade
function Get-TipoDisco([string]$Letra) {
    $Letra = $Letra.Substring(0, 1).ToUpper()
    if ($Script:CacheDisco.ContainsKey($Letra)) { return $Script:CacheDisco[$Letra] }
    $tipo = 'Desconhecido'
    try {
        $numero = (Get-Partition -DriveLetter $Letra -ErrorAction Stop | Get-Disk -ErrorAction Stop).Number
        $fisico = Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$numero } | Select-Object -First 1
        if ($fisico.MediaType -eq 'HDD') { $tipo = 'HDD' }
        elseif ($fisico.MediaType -eq 'SSD') { $tipo = 'SSD' }
        elseif ($fisico.SpindleSpeed -gt 0 -and $fisico.SpindleSpeed -lt [uint32]::MaxValue) { $tipo = 'HDD' }
        elseif ($fisico.BusType -eq 'NVMe') { $tipo = 'SSD' }
    } catch { }
    $Script:CacheDisco[$Letra] = $tipo
    return $tipo
}

# Pastas onde os jogos estão instalados (Steam, Epic, Xbox, EA, Ubisoft, Riot e pastas comuns)
function Get-PastasJogos {
    $pastas = New-Object System.Collections.Generic.List[string]
    $adicionar = {
        param($p)
        if (-not $p) { return }
        $p = ([string]$p).TrimEnd('\')
        # -contains ignora maiúsculas (a Steam grava o mesmo caminho de jeitos diferentes)
        if ((Test-Path -LiteralPath $p) -and -not ($pastas -contains $p)) { $pastas.Add($p) }
    }

    # Steam: do usuário atual, dos outros usuários logados e da instalação
    $instalacoesSteam = @(Get-Reg 'HKCU:\Software\Valve\Steam' 'SteamPath')
    foreach ($u in @(Get-ChildItem 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue)) {
        $instalacoesSteam += Get-Reg "Registry::HKEY_USERS\$($u.PSChildName)\Software\Valve\Steam" 'SteamPath'
    }
    $instalacoesSteam += Get-Reg 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' 'InstallPath'
    foreach ($steam in @($instalacoesSteam | Where-Object { $_ })) {
        $steam = $steam -replace '/', '\'
        $bibliotecas = @($steam)
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $bibliotecas += ($m.Groups[1].Value -replace '\\\\', '\')
            }
        }
        foreach ($b in $bibliotecas) { & $adicionar (Join-Path $b 'steamapps\common') }
    }

    $manifestos = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($f in @(Get-ChildItem -Path $manifestos -Filter '*.item' -ErrorAction SilentlyContinue)) {
        try {
            $local = (Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json).InstallLocation
            if ($local) { & $adicionar (Split-Path $local -Parent) }
        } catch { }
    }

    $comuns = 'XboxGames', 'Riot Games', 'Games', 'Jogos', 'Program Files\Epic Games', 'Program Files\EA Games',
        'Program Files (x86)\Ubisoft\Ubisoft Game Launcher\games', 'Program Files (x86)\GOG Galaxy\Games'
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction SilentlyContinue)) {
        foreach ($r in $comuns) { & $adicionar (Join-Path "$($d.DeviceID)\" $r) }
    }
    return $pastas.ToArray()
}

function Get-NvidiaSmi {
    $cmd = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $caminho = Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'
    if (Test-Path $caminho) { return $caminho }
    return $null
}

# ---------------------------------------------------------------------------
# Registro (o backup e o Set-Reg com verificações ficam no KitComum.psm1)
# ---------------------------------------------------------------------------
# Altera uma opção dentro de DirectXUserGlobalSettings ("Chave=Valor;Chave2=Valor2;")
function Set-OpcaoDirectX([string]$Chave, [string]$Valor) {
    $caminho = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $atual = Get-Reg $caminho 'DirectXUserGlobalSettings'
    $pares = [ordered]@{}
    if ($atual) {
        foreach ($par in $atual -split ';') { if ($par -match '^(.+?)=(.*)$') { $pares[$Matches[1]] = $Matches[2] } }
    }
    $pares[$Chave] = $Valor
    $novo = (($pares.Keys | ForEach-Object { "$_=$($pares[$_])" }) -join ';') + ';'
    Set-Reg $caminho 'DirectXUserGlobalSettings' $novo 'String' -Ajuste 'JOG-JANELA-OTIMIZADA'
}

function New-PontoRestauracao {
    if ($Simular -or $Script:PontoCriado) { return }
    Write-Log 'Criando Ponto de Restauração do Sistema...'
    $chave = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $original = Get-Reg $chave 'SystemRestorePointCreationFrequency'
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        Set-ItemProperty -Path $chave -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord
        Checkpoint-Computer -Description 'Antes da otimização para jogos' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Log 'Ponto de Restauração criado.' 'OK'
        $Script:PontoCriado = $true
    } catch {
        Write-Log "Não foi possível criar o Ponto de Restauração: $($_.Exception.Message)" 'AVISO'
    } finally {
        if ($null -eq $original) { Remove-ItemProperty -Path $chave -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
        else { Set-ItemProperty -Path $chave -Name SystemRestorePointCreationFrequency -Value $original -Type DWord }
    }
}

# ---------------------------------------------------------------------------
# Taxa de atualização dos monitores (Hz atual x máximo suportado)
# ---------------------------------------------------------------------------
if (-not ('KitTela' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class KitTela {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string device, uint devNum, ref DISPLAY_DEVICE displayDevice, uint flags);

    // Cada item: nome do dispositivo, largura, altura, Hz atual, Hz máximo na mesma resolução
    public static List<object[]> Monitores() {
        var lista = new List<object[]>();
        var dd = new DISPLAY_DEVICE();
        dd.cb = Marshal.SizeOf(dd);
        for (uint i = 0; EnumDisplayDevices(null, i, ref dd, 0); i++) {
            if ((dd.StateFlags & 1) != 0) {  // DISPLAY_DEVICE_ATTACHED_TO_DESKTOP
                var atual = new DEVMODE();
                atual.dmSize = (short)Marshal.SizeOf(atual);
                if (EnumDisplaySettings(dd.DeviceName, -1, ref atual)) {
                    int maximo = atual.dmDisplayFrequency;
                    var modo = new DEVMODE();
                    modo.dmSize = (short)Marshal.SizeOf(modo);
                    for (int m = 0; EnumDisplaySettings(dd.DeviceName, m, ref modo); m++) {
                        if (modo.dmPelsWidth == atual.dmPelsWidth && modo.dmPelsHeight == atual.dmPelsHeight
                            && modo.dmDisplayFrequency > maximo) {
                            maximo = modo.dmDisplayFrequency;
                        }
                    }
                    lista.Add(new object[] { dd.DeviceName, atual.dmPelsWidth, atual.dmPelsHeight, atual.dmDisplayFrequency, maximo });
                }
            }
            dd = new DISPLAY_DEVICE();
            dd.cb = Marshal.SizeOf(dd);
        }
        return lista;
    }
}
'@
}

# ---------------------------------------------------------------------------
# Contador de FPS ao vivo (compilado só na hora de medir)
# ---------------------------------------------------------------------------
$Script:CodigoFps = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Recebe as linhas CSV do PresentMon (uma por quadro) e calcula o FPS.
public class KitFpsDados {
    private readonly object trava = new object();
    private readonly Dictionary<string, List<double>> porSwapChain = new Dictionary<string, List<double>>();
    private readonly List<string> erros = new List<string>();
    private bool cabecalhoLido;
    private int colunaTempo = -1;
    private int colunaSwapChain = -1;
    public string MotivoFim = "";

    public void ProcessarLinha(string linha) {
        if (string.IsNullOrEmpty(linha)) return;
        string[] campos = linha.Split(',');
        lock (trava) {
            if (!cabecalhoLido) {
                // PresentMon 1.x usa "MsBetweenPresents"; o 2.x usa "FrameTime".
                for (int i = 0; i < campos.Length; i++) {
                    string nome = campos[i].Trim();
                    if (nome.Equals("MsBetweenPresents", StringComparison.OrdinalIgnoreCase)) colunaTempo = i;
                    if (nome == "SwapChainAddress") colunaSwapChain = i;
                }
                if (colunaTempo < 0) {
                    for (int i = 0; i < campos.Length; i++) {
                        if (campos[i].Trim() == "FrameTime") colunaTempo = i;
                    }
                }
                if (colunaTempo >= 0) cabecalhoLido = true;
                else AdicionarErroSemTrava(linha);
                return;
            }
            if (campos.Length <= colunaTempo) return;
            double ms;
            if (!double.TryParse(campos[colunaTempo], NumberStyles.Float, CultureInfo.InvariantCulture, out ms) || ms <= 0) return;
            string swapChain = (colunaSwapChain >= 0 && campos.Length > colunaSwapChain) ? campos[colunaSwapChain] : "";
            List<double> lista;
            if (!porSwapChain.TryGetValue(swapChain, out lista)) {
                lista = new List<double>();
                porSwapChain[swapChain] = lista;
            }
            lista.Add(ms);
        }
    }

    public void AdicionarErro(string linha) {
        lock (trava) { AdicionarErroSemTrava(linha); }
    }

    private void AdicionarErroSemTrava(string linha) {
        if (erros.Count < 20 && !string.IsNullOrWhiteSpace(linha)) erros.Add(linha.Trim());
    }

    public string[] Erros() {
        lock (trava) { return erros.ToArray(); }
    }

    // O jogo pode ter mais de uma swapchain (ex.: launcher); usa a com mais quadros.
    private List<double> Principal() {
        List<double> melhor = null;
        foreach (List<double> l in porSwapChain.Values) {
            if (melhor == null || l.Count > melhor.Count) melhor = l;
        }
        return melhor;
    }

    private static int InicioAposAquecimento(List<double> l, double aquecimentoMs) {
        double acumulado = 0;
        for (int i = 0; i < l.Count; i++) {
            if (acumulado >= aquecimentoMs) return i;
            acumulado += l[i];
        }
        return l.Count;
    }

    public int Quadros {
        get { lock (trava) { List<double> l = Principal(); return l == null ? 0 : l.Count; } }
    }

    // FPS do último segundo, calculado pelos próprios tempos de quadro.
    public double FpsAtual() {
        lock (trava) {
            List<double> l = Principal();
            if (l == null || l.Count == 0) return 0;
            double soma = 0; int n = 0;
            for (int i = l.Count - 1; i >= 0 && soma < 1000; i--) { soma += l[i]; n++; }
            return n * 1000.0 / soma;
        }
    }

    public double MediaSessao(double aquecimentoMs) {
        lock (trava) {
            List<double> l = Principal();
            if (l == null) return 0;
            int inicio = InicioAposAquecimento(l, aquecimentoMs);
            double soma = 0;
            for (int i = inicio; i < l.Count; i++) soma += l[i];
            return soma > 0 ? (l.Count - inicio) * 1000.0 / soma : 0;
        }
    }

    // 1% low dos últimos N ms (janela móvel, para o contador ao vivo).
    public double Low1Recente(double janelaMs) {
        List<double> janela = new List<double>();
        lock (trava) {
            List<double> l = Principal();
            if (l == null) return 0;
            double soma = 0;
            for (int i = l.Count - 1; i >= 0 && soma < janelaMs; i--) { soma += l[i]; janela.Add(l[i]); }
        }
        return Low1(janela.ToArray());
    }

    public double[] Tempos(double aquecimentoMs) {
        lock (trava) {
            List<double> l = Principal();
            if (l == null) return new double[0];
            int inicio = InicioAposAquecimento(l, aquecimentoMs);
            return l.GetRange(inicio, l.Count - inicio).ToArray();
        }
    }

    // "1% low": FPS médio dos 1% quadros mais lentos. Pega cada travadinha,
    // ao contrário do percentil 99, que pode ignorá-las quando são poucas.
    public static double Low1(double[] tempos) {
        if (tempos.Length < 10) return 0;
        double[] ordenados = (double[])tempos.Clone();
        Array.Sort(ordenados);
        Array.Reverse(ordenados);
        int quantidade = Math.Max(1, (int)Math.Ceiling(ordenados.Length * 0.01));
        double soma = 0;
        for (int i = 0; i < quantidade; i++) soma += ordenados[i];
        return 1000.0 * quantidade / soma;
    }
}

// Contador de FPS sempre visível por cima do jogo. Não rouba o foco e deixa
// os cliques passarem para o jogo. Encerra com Ctrl+Shift+F ou ao fechar o jogo.
public class KitFpsOverlay : Form {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modificadores, uint tecla);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hWnd, IntPtr depoisDe, int x, int y, int cx, int cy, uint flags);

    const int WM_HOTKEY = 0x0312;
    const uint MOD_CONTROL = 0x2, MOD_SHIFT = 0x4, MOD_NOREPEAT = 0x4000, TECLA_F = 0x46;
    static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);

    private readonly KitFpsDados dados;
    private readonly Process presentMon;
    private readonly int limiteSegundos;
    private readonly bool cantoDireito;
    private readonly Stopwatch relogio = Stopwatch.StartNew();
    private readonly Label rotuloFps = new Label();
    private readonly Label rotuloInfo = new Label();
    private readonly Timer temporizador = new Timer();
    private bool atalhoRegistrado;
    public string MotivoFim = "janela fechada";

    public KitFpsOverlay(KitFpsDados dados, Process presentMon, int limiteSegundos, bool cantoDireito) {
        this.dados = dados;
        this.presentMon = presentMon;
        this.limiteSegundos = limiteSegundos;
        this.cantoDireito = cantoDireito;

        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        StartPosition = FormStartPosition.Manual;
        BackColor = Color.Black;
        Opacity = 0.8;

        rotuloFps.AutoSize = true;
        rotuloFps.Font = new Font("Segoe UI", 18f, FontStyle.Bold);
        rotuloFps.ForeColor = Color.White;
        rotuloFps.Location = new Point(8, 2);
        rotuloFps.Text = "Aguardando o jogo...";

        rotuloInfo.AutoSize = true;
        rotuloInfo.Font = new Font("Segoe UI", 9f);
        rotuloInfo.ForeColor = Color.Gainsboro;
        rotuloInfo.Location = new Point(10, 36);

        Controls.Add(rotuloFps);
        Controls.Add(rotuloInfo);

        temporizador.Interval = 500;
        temporizador.Tick += delegate { Atualizar(); };
        Ajustar();
    }

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            // WS_EX_TRANSPARENT (cliques atravessam), WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_NOACTIVATE
            cp.ExStyle |= 0x20 | 0x80 | 0x8 | 0x08000000;
            return cp;
        }
    }

    protected override void OnHandleCreated(EventArgs e) {
        base.OnHandleCreated(e);
        atalhoRegistrado = RegisterHotKey(Handle, 1, MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT, TECLA_F);
        temporizador.Start();
        Atualizar();
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == WM_HOTKEY) {
            MotivoFim = "atalho Ctrl+Shift+F";
            Close();
            return;
        }
        base.WndProc(ref m);
    }

    protected override void OnFormClosed(FormClosedEventArgs e) {
        temporizador.Stop();
        if (atalhoRegistrado) UnregisterHotKey(Handle, 1);
        base.OnFormClosed(e);
    }

    private void Ajustar() {
        int largura = Math.Max(rotuloFps.Right, rotuloInfo.Right) + 12;
        int altura = rotuloInfo.Bottom + 6;
        ClientSize = new Size(largura, altura);
        Rectangle area = Screen.PrimaryScreen.WorkingArea;
        int x = cantoDireito ? area.Right - Width - 12 : area.Left + 12;
        Location = new Point(x, area.Top + 12);
    }

    private void Atualizar() {
        if (presentMon.HasExited) {
            MotivoFim = dados.Quadros > 0 ? "jogo fechado" : "o PresentMon encerrou";
            Close();
            return;
        }
        TimeSpan decorrido = relogio.Elapsed;
        if (limiteSegundos > 0 && decorrido.TotalSeconds >= limiteSegundos) {
            MotivoFim = "tempo definido atingido";
            Close();
            return;
        }

        string tempo = string.Format("{0}:{1:00}", (int)decorrido.TotalMinutes, decorrido.Seconds);
        string dica = atalhoRegistrado ? "Ctrl+Shift+F encerra" : "feche o jogo para encerrar";
        if (dados.Quadros == 0) {
            rotuloFps.Text = "Aguardando o jogo...";
            rotuloFps.ForeColor = Color.White;
            rotuloInfo.Text = tempo + "  -  " + dica;
        } else {
            double fps = dados.FpsAtual();
            double media = dados.MediaSessao(5000);
            double low = dados.Low1Recente(30000);
            rotuloFps.Text = string.Format(CultureInfo.InvariantCulture, "{0:0} FPS", fps);
            rotuloFps.ForeColor = fps >= 60 ? Color.LimeGreen : (fps >= 30 ? Color.Gold : Color.Tomato);
            string info = string.Format("média {0}  -  1% low {1}  -  {2}",
                media > 0 ? media.ToString("0") : "--", low > 0 ? low.ToString("0") : "--", tempo);
            if (decorrido.TotalSeconds < 15) info += "\n" + dica;
            rotuloInfo.Text = info;
        }
        Ajustar();
        // Alguns jogos tentam ficar por cima; reafirma a posição sem roubar o foco.
        SetWindowPos(Handle, HWND_TOPMOST, 0, 0, 0, 0, 0x1 | 0x2 | 0x10);
    }

    public static KitFpsDados Executar(string caminhoPresentMon, string exeJogo, int limiteSegundos, bool cantoDireito) {
        KitFpsDados dados = new KitFpsDados();
        ProcessStartInfo info = new ProcessStartInfo(caminhoPresentMon,
            "--process_name \"" + exeJogo + "\" --output_stdout --stop_existing_session --terminate_on_proc_exit");
        info.UseShellExecute = false;
        info.RedirectStandardOutput = true;
        info.RedirectStandardError = true;
        info.CreateNoWindow = true;

        Process processo = new Process();
        processo.StartInfo = info;
        processo.OutputDataReceived += delegate(object s, DataReceivedEventArgs e) { if (e.Data != null) dados.ProcessarLinha(e.Data); };
        processo.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e) { if (e.Data != null) dados.AdicionarErro(e.Data); };
        processo.Start();
        processo.BeginOutputReadLine();
        processo.BeginErrorReadLine();

        KitFpsOverlay janela = new KitFpsOverlay(dados, processo, limiteSegundos, cantoDireito);
        Application.Run(janela);

        try {
            if (!processo.HasExited) processo.Kill();
            processo.WaitForExit(3000);
        } catch (Exception) { }
        dados.MotivoFim = janela.MotivoFim;
        return dados;
    }
}
'@

function Initialize-ContadorFps {
    if ('KitFpsOverlay' -as [type]) { return $true }
    try {
        Add-Type -TypeDefinition $Script:CodigoFps -ReferencedAssemblies System.Windows.Forms, System.Drawing -ErrorAction Stop
        return $true
    } catch {
        Write-Log "Não foi possível preparar o contador de FPS: $($_.Exception.Message)" 'ERRO'
        return $false
    }
}

# ---------------------------------------------------------------------------
# [1] Verificação do PC gamer
# ---------------------------------------------------------------------------
function Invoke-Verificacao {
    Write-Log '[Verificação] Procurando o que está limitando o FPS' 'TITULO'
    $problemas = 0
    $ok = { param($t) Write-Host "  [OK]   $t" -ForegroundColor Green }
    $ruim = { param($t, $dica) Write-Host "  [!!]   $t" -ForegroundColor Yellow; if ($dica) { Write-Host "         -> $dica" -ForegroundColor Gray } }

    # Placa de vídeo e driver
    $placas = Get-PlacasVideo
    foreach ($g in $placas) {
        $idade = if ($g.DriverDate) { [int]((Get-Date) - $g.DriverDate).TotalDays } else { $null }
        $fabricante = switch -Regex ($g.Name) {
            'NVIDIA'          { 'nvidia.com.br/drivers ou o app NVIDIA'; break }
            'AMD|Radeon'      { 'amd.com/pt/support (AMD Software Adrenalin)'; break }
            'Intel'           { 'intel.com.br (Intel Driver & Support Assistant)'; break }
            default           { 'site do fabricante' }
        }
        if ($g.Name -match 'Basic Display|Básico') {
            & $ruim 'Placa de vídeo SEM driver (Adaptador de Vídeo Básico)' "Instale o driver: $fabricante"; $problemas++
        } elseif ($null -ne $idade -and $idade -gt 180) {
            & $ruim "$($g.Name): driver de $($g.DriverDate.ToString('dd/MM/yyyy')) ($idade dias)" "Atualize o driver ($fabricante). Drivers novos trazem correções e otimizações para jogos recentes."; $problemas++
        } else {
            & $ok "$($g.Name): driver atualizado"
        }
    }

    # Resizable BAR / Smart Access Memory
    $smi = Get-NvidiaSmi
    foreach ($g in $placas) {
        if ($g.Name -match 'NVIDIA' -and $smi) {
            $memoria = (& $smi -q -d MEMORY 2>$null | Out-String)
            $bar = [regex]::Match($memoria, 'BAR1 Memory Usage\s+Total\s*:\s*(\d+)\s*MiB')
            if ($bar.Success) {
                if ([int]$bar.Groups[1].Value -gt 256) {
                    & $ok "Resizable BAR ativo ($($g.Name))"
                } elseif ($g.Name -match 'RTX\s*[345]0\d0') {
                    & $ruim 'Resizable BAR desligado' 'Na BIOS: ligue "Above 4G Decoding" e "Re-Size BAR Support" (o CSM precisa estar desligado). O efeito varia por jogo e placa: meça com a opção [2] antes e depois.'; $problemas++
                }
            }
        } elseif ($g.Name -match 'Arc.*\b[AB]\d{3}') {
            Write-Host '  [i]    A Intel exige Resizable BAR nas placas Arc para o desempenho previsto: confira na BIOS ("Above 4G Decoding" e "Re-Size BAR").' -ForegroundColor Cyan
        } elseif ($g.Name -match 'RX\s*[6-9]\d{3}') {
            Write-Host '  [i]    Confira no AMD Software se o "Smart Access Memory" está ativo (na BIOS: "Above 4G Decoding" e "Re-Size BAR").' -ForegroundColor Cyan
        }
    }

    # Monitor
    foreach ($m in [KitTela]::Monitores()) {
        $texto = '{0}: {1}x{2} a {3} Hz' -f ($m[0] -replace '^\\\\\.\\', ''), $m[1], $m[2], $m[3]
        if ($m[4] -gt $m[3]) {
            & $ruim "$texto, mas o monitor suporta $($m[4]) Hz" 'Configurações > Sistema > Tela > Tela avançada > Taxa de atualização. Confira também se o cabo é DisplayPort/HDMI 2.0 e se está ligado na PLACA DE VÍDEO, não na placa-mãe.'; $problemas++
        } else {
            & $ok "$texto (máximo suportado)"
        }
    }

    # Memória RAM: XMP/EXPO e dual channel
    $pentes = @(Get-CimInstance Win32_PhysicalMemory)
    $notebook = Test-Notebook
    if ($pentes.Count -gt 0) {
        $configurada = ($pentes | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
        $tipo = switch ([int]$pentes[0].SMBIOSMemoryType) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { 'RAM' } }
        # A velocidade vendida costuma estar no código do pente (ex.: F4-3200C16, CMK16GX4M2B3600C18)
        $vendida = ($pentes | ForEach-Object {
                [regex]::Matches([string]$_.PartNumber, '(?<!\d)(2[4-9]\d\d|[3-8]\d\d\d)(?!\d)') |
                    ForEach-Object { [int]$_.Value } | Where-Object { $_ -ge 2400 -and $_ -le 8400 }
            } | Measure-Object -Maximum).Maximum

        if (-not $notebook -and $vendida -and $vendida -gt $configurada + 100) {
            & $ruim "Memória $tipo vendida para $vendida MHz rodando a $configurada MHz" 'Ative o XMP (Intel) / EXPO ou DOCP (AMD) na BIOS. Processadores Ryzen são os mais sensíveis à velocidade da memória; meça com a opção [2].'; $problemas++
        } elseif (-not $notebook -and (($tipo -eq 'DDR4' -and $configurada -le 2666) -or ($tipo -eq 'DDR5' -and $configurada -le 4800))) {
            & $ruim "Memória $tipo a $configurada MHz (velocidade padrão)" 'Se o pente for de gamer (3200+ DDR4 / 6000 DDR5), ative o XMP/EXPO na BIOS.'; $problemas++
        } else {
            & $ok "Memória $tipo a $configurada MHz"
        }

        if ($pentes.Count -eq 1) {
            & $ruim 'Só 1 pente de memória (single channel)' 'Com 2 pentes iguais (dual channel) a largura de banda da memória dobra; a placa de vídeo integrada e muitos jogos dependem dela.'; $problemas++
        } else {
            & $ok "$($pentes.Count) pentes de memória"
        }
        $ramGB = Get-RamGB
        if ($ramGB -lt 16) { & $ruim "$ramGB GB de RAM" 'Para jogos atuais, 16 GB é o recomendado. Até lá, use o [4] Modo Sessão de Jogo.'; $problemas++ }
    }

    # Memória virtual (arquivo de paginação)
    $cs = Get-CimInstance Win32_ComputerSystem
    $paginacao = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
    if ($cs.AutomaticManagedPagefile) {
        & $ok 'Memória virtual gerenciada pelo Windows'
    } elseif ($paginacao.Count -eq 0) {
        & $ruim 'Memória virtual (arquivo de paginação) DESATIVADA' 'Causa jogos fechando sozinhos e travadas. A opção [3] volta para "gerenciada pelo Windows".'; $problemas++
    } else {
        $totalPag = ($paginacao | Measure-Object AllocatedBaseSize -Sum).Sum
        if ($totalPag -lt 4096 -and (Get-RamGB) -lt 16) {
            & $ruim "Memória virtual pequena ($totalPag MB)" 'Jogos podem fechar sozinhos. A opção [3] volta para "gerenciada pelo Windows".'; $problemas++
        } else {
            & $ok "Memória virtual: $totalPag MB"
        }
    }

    # Notebook: tomada e GPU dedicada
    if ($notebook) {
        $bat = Get-CimInstance Win32_Battery | Select-Object -First 1
        # 1 = descarregando, 4/5 = bateria fraca/crítica; os demais indicam tomada
        if (@(1, 4, 5) -contains [int]$bat.BatteryStatus) {
            & $ruim 'Notebook rodando na BATERIA' 'Na bateria a placa de vídeo roda limitada. Jogue sempre na tomada.'; $problemas++
        } else {
            & $ok 'Notebook ligado na tomada'
        }
        if ($placas.Count -ge 2) {
            Write-Host '  [i]    Notebook com 2 placas de vídeo: use a opção [6] para garantir que o jogo use a dedicada.' -ForegroundColor Cyan
        }
    }

    # Plano de energia
    $plano = (& powercfg.exe /getactivescheme | Out-String).Trim()
    $nomePlano = if ($plano -match '\((.+)\)') { $Matches[1] } else { $plano }
    if ($plano -match '8c5e7fda|e9a42b02|Alto desempenho|High performance|Ultimate|Desempenho M[aá]ximo') {
        & $ok "Plano de energia: $nomePlano"
    } else {
        & $ruim "Plano de energia: $nomePlano" 'Use a opção [3] para ativar o plano de alto desempenho.'; $problemas++
    }

    # Ajustes do Windows
    $gameMode = Get-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled'
    if ($gameMode -eq 0) { & $ruim 'Modo de Jogo desligado' 'Ativado pela opção [3].'; $problemas++ } else { & $ok 'Modo de Jogo ativo' }

    $dvr = Get-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled'
    if ($dvr -ne 0) { & $ruim 'Gravação em segundo plano (Game DVR) ligada' 'Desligada pela opção [3].'; $problemas++ } else { & $ok 'Game DVR desligado' }

    $hags = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode'
    $textoHags = switch ($hags) { 2 { 'ligado' } 1 { 'desligado' } default { 'padrão do driver' } }
    Write-Host "  [i]    Agendamento de GPU por hardware (HAGS): $textoHags. O efeito depende da placa e do driver; teste na opção [8] > [5] medindo o FPS antes e depois." -ForegroundColor Cyan

    $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
    if ($dg -and @($dg.SecurityServicesRunning) -contains 2) {
        & $ok 'Integridade de Memória (proteção do Windows) ativa'
    } elseif ($dg) {
        Write-Host '  [i]    Integridade de Memória desligada. Recomendado ligar: Segurança do Windows > Segurança do dispositivo > Isolamento de núcleo.' -ForegroundColor Cyan
    }

    $separacao = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation'
    if ($separacao -eq 24) {
        & $ruim 'Windows configurado para priorizar "serviços em segundo plano" (modo servidor)' 'Use a opção [8] > [2] para priorizar o programa em primeiro plano (o jogo).'; $problemas++
    }

    # Discos: Windows e pastas de jogos
    if ((Get-TipoDisco $env:SystemDrive) -eq 'HDD') {
        & $ruim 'Windows em HD mecânico' 'Jogos em HD têm carregamento lento e travadinhas (stutter). Instale os jogos e o Windows em SSD.'; $problemas++
    }
    $pastasJogos = @(Get-PastasJogos)
    $emHD = @($pastasJogos | Where-Object { (Get-TipoDisco $_) -eq 'HDD' })
    if ($emHD.Count -gt 0) {
        & $ruim 'Jogos instalados em HD mecânico:' 'Carregamento lento e travadas ao andar pelo mapa. Mova para um SSD (na Steam: Configurações > Armazenamento > Mover).'
        foreach ($p in $emHD) { Write-Host "         $p" -ForegroundColor Gray }
        $problemas++
    } elseif ($pastasJogos.Count -gt 0) {
        & $ok "Pastas de jogos em SSD ($($pastasJogos.Count) encontrada(s))"
    }

    # Pontos que dependem do hardware detectado (E6): Windows 10, CPU híbrida, pouca VRAM e MPO
    $perfil = $null
    try { $perfil = Get-PerfilHardware } catch { Write-Log "Detecção de hardware indisponível: $($_.Exception.Message)" 'AVISO' }
    if ($perfil) {
        foreach ($rec in @(Get-RecomendacoesHardware $perfil | Where-Object { $_.Id -in 'Windows10', 'CpuHibrida', 'PoucaVram', 'MpoDesativado' })) {
            if ($rec.Nivel -eq 'aviso') { & $ruim $rec.Texto ''; $problemas++ }
            else { Write-Host "  [i]    $($rec.Texto)" -ForegroundColor Cyan }
        }
        Write-Host '  [i]    Hardware completo detectado: opção [H].' -ForegroundColor Cyan
    }

    Write-Host '  [i]    Temperatura: o [4] Modo Sessão de Jogo mostra no fim se a CPU/GPU esquentou e perdeu velocidade jogando.' -ForegroundColor Cyan

    Write-Host ''
    if ($problemas -eq 0) { Write-Log 'Nenhum problema importante encontrado.' 'OK' }
    else { Write-Log "$problemas ponto(s) para corrigir. Os itens de hardware/BIOS costumam pesar mais no desempenho que os ajustes do Windows; confirme medindo com a opção [2]." 'AVISO' }
}

# ---------------------------------------------------------------------------
# [2] Medição de FPS com PresentMon
# ---------------------------------------------------------------------------
# O PresentMon é usado só se tiver a assinatura digital válida da Intel
function Test-AssinaturaPresentMon([string]$Caminho) {
    $assinatura = Get-AuthenticodeSignature -LiteralPath $Caminho -ErrorAction SilentlyContinue
    if (-not $assinatura -or $assinatura.Status -ne 'Valid') {
        $estado = if ($assinatura) { $assinatura.Status } else { 'desconhecida' }
        Write-Log "$Caminho não tem assinatura digital válida ($estado): não será usado." 'ERRO'
        return $false
    }
    if ($assinatura.SignerCertificate.Subject -notmatch 'O=Intel Corporation') {
        Write-Log "$Caminho é assinado por '$($assinatura.SignerCertificate.Subject)', não pela Intel: não será usado." 'ERRO'
        return $false
    }
    return $true
}

# O kit não baixa executáveis sozinho: o técnico baixa o PresentMon no site oficial e
# coloca na pasta do kit (ou em %ProgramData%\OtimizadorWindows).
function Get-PresentMon {
    $pastas = @($PSScriptRoot, $Script:DataDir) | Where-Object { $_ }
    for ($tentativa = 0; $tentativa -lt 2; $tentativa++) {
        $local = Get-ChildItem -Path $pastas -Filter 'PresentMon*.exe' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($local) {
            if (Test-AssinaturaPresentMon $local.FullName) { return $local.FullName }
            return $null
        }
        if ($tentativa -gt 0) { break }
        $pagina = 'https://github.com/GameTechDev/PresentMon/releases'
        Write-Host 'Para medir o FPS é usado o PresentMon, ferramenta gratuita e oficial da Intel.' -ForegroundColor Cyan
        Write-Host "1. Baixe o arquivo PresentMon-x.x.x-x64.exe em: $pagina"
        Write-Host "2. Salve na pasta do kit: $PSScriptRoot"
        Write-Host '   Antes de usar, o kit confere se o arquivo tem a assinatura digital da Intel.'
        if (Confirm-Acao 'Abrir a página oficial no navegador?' $true) { Start-Process $pagina }
        Read-Host 'Depois de salvar o arquivo, pressione ENTER (ou ENTER sem baixar, para voltar)' | Out-Null
    }
    Write-Log 'PresentMon não encontrado na pasta do kit. A medição de FPS não foi feita.' 'AVISO'
    return $null
}

function Select-ProcessoJogo {
    $ignorar = 'explorer', 'powershell', 'pwsh', 'WindowsTerminal', 'conhost', 'cmd', 'ApplicationFrameHost', 'TextInputHost',
        'SystemSettings', 'ShellExperienceHost', 'StartMenuExperienceHost', 'SearchHost', 'Taskmgr', 'PresentMon'
    $janelas = @(Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $ignorar -notcontains $_.ProcessName } |
            Sort-Object WorkingSet64 -Descending | Select-Object -First 15)
    Write-Host ''
    Write-Host 'Programas abertos (o jogo costuma ser o que mais usa memória):' -ForegroundColor Cyan
    for ($i = 0; $i -lt $janelas.Count; $i++) {
        $p = $janelas[$i]
        Write-Host ('  [{0,2}] {1,-28} {2,6:N0} MB  {3}' -f ($i + 1), "$($p.ProcessName).exe", ($p.WorkingSet64 / 1MB), $p.MainWindowTitle)
    }
    $r = (Read-Host 'Número do jogo (ou digite o nome do .exe)').Trim()
    if ($r -match '^\d+$' -and [int]$r -ge 1 -and [int]$r -le $janelas.Count) { return "$($janelas[[int]$r - 1].ProcessName).exe" }
    if ($r) { if ($r -notlike '*.exe') { $r += '.exe' }; return $r }
    return $null
}

function Get-Historico {
    if (-not (Test-Path $Script:FpsFile)) { return @() }
    return @(Read-ListaJson $Script:FpsFile)
}

function Measure-Fps {
    $presentMon = Get-PresentMon
    if (-not $presentMon) { return }
    if (-not (Initialize-ContadorFps)) { return }

    Write-Host ''
    Write-Host 'COMO MEDIR CERTO:' -ForegroundColor Yellow
    Write-Host '  - Abra o jogo e entre na partida/mapa ANTES de continuar.'
    Write-Host '  - Use SEMPRE a mesma cena, resolução e configurações gráficas no antes e no depois.'
    Write-Host '  - Desligue V-Sync e limitador de FPS, senão o FPS fica travado e não dá para comparar.'
    Write-Host '  - O contador aparece por cima do jogo no modo "Janela sem bordas" / "Tela cheia sem bordas".'
    Write-Host '    Em "Tela cheia exclusiva" ele pode ficar escondido, mas a medição continua normalmente.'
    $exe = Select-ProcessoJogo
    if (-not $exe) { return }

    $limite = Read-Host 'Parar sozinho depois de quantos segundos? [ENTER = só quando eu parar]'
    $limite = if ($limite -match '^\d+$') { [int]$limite } else { 0 }
    $canto = Read-Host 'Posição do contador: [1] canto superior esquerdo  [2] canto superior direito  [1]'
    $direita = $canto -eq '2'

    $historico = Get-Historico
    $padrao = if (@($historico | Where-Object Jogo -eq $exe).Count -gt 0) { 'depois' } else { 'antes' }
    $rotulo = Read-Host "Nome desta medição [$padrao]"
    if ([string]::IsNullOrWhiteSpace($rotulo)) { $rotulo = $padrao }

    Write-Host ''
    Write-Host '>> Volte para o jogo: o contador de FPS aparece no canto da tela.' -ForegroundColor Green
    Write-Host '>> Para encerrar, aperte Ctrl+Shift+F (ou feche o jogo).' -ForegroundColor Green
    Write-Host '>> Os primeiros 5 segundos não entram na média (tempo de voltar para o jogo).' -ForegroundColor Gray
    Write-Log "Medição de FPS iniciada: $exe ($rotulo)"
    $dados = [KitFpsOverlay]::Executar($presentMon, $exe, $limite, $direita)
    Write-Log "Medição encerrada: $($dados.MotivoFim)."

    $tempos = $dados.Tempos(5000)
    if ($tempos.Count -lt 10) {
        if ($dados.Quadros -eq 0) {
            Write-Log 'Nenhum quadro foi gravado. Confira se o jogo escolhido estava aberto.' 'ERRO'
            $erros = $dados.Erros()
            if ($erros.Count -gt 0) {
                Write-Host 'Mensagens do PresentMon:' -ForegroundColor Yellow
                foreach ($linha in $erros) { Write-Host "  $linha"; Write-Log "  PresentMon: $linha" }
            }
        } else {
            Write-Log 'Medição muito curta (menos de 5 s de jogo). Meça novamente por mais tempo.' 'ERRO'
        }
        return
    }

    $soma = [System.Linq.Enumerable]::Sum($tempos)
    $quadros = Get-EstatisticasQuadros $tempos
    $resultado = [pscustomobject]@{
        Jogo     = $exe
        Rotulo   = $rotulo
        Data     = (Get-Date).ToString('dd/MM/yyyy HH:mm')
        FpsMedio = [math]::Round(1000 * $tempos.Count / $soma, 1)
        Low1     = [math]::Round([KitFpsDados]::Low1($tempos), 1)
        Quadros  = $tempos.Count
        Segundos = [math]::Round($soma / 1000)
        # Frametime (E5): tempo entre quadros, em ms, medido pelo PresentMon
        FrametimeMedioMs  = $quadros.FrametimeMedioMs
        FrametimeP99Ms    = $quadros.FrametimeP99Ms
        DesvioFrametimeMs = $quadros.DesvioFrametimeMs
        # Latência de entrada exige equipamento ou ferramenta própria: não é medida nem estimada
        LatenciaEntradaMs = $null
    }

    # Gravação atômica: uma falha aqui não apaga as medições anteriores
    try {
        Write-ArquivoSeguro $Script:FpsFile (ConvertTo-Json -InputObject (@($historico) + $resultado) -Depth 3)
    } catch {
        Write-Log "Não foi possível gravar o histórico de FPS: $($_.Exception.Message)" 'ERRO'
    }

    Write-Host ''
    Write-Log ("{0} [{1}]: FPS médio {2}  |  1% low {3}  ({4} s, {5} quadros)" -f `
        $exe, $rotulo, $resultado.FpsMedio, $resultado.Low1, $resultado.Segundos, $resultado.Quadros) 'OK'
    Write-Log ("Frametime médio {0} ms  |  99% dos quadros em até {1} ms  |  variação (desvio) {2} ms  |  latência de entrada: indisponível" -f `
        $resultado.FrametimeMedioMs, $resultado.FrametimeP99Ms, $resultado.DesvioFrametimeMs) 'OK'
    Show-Historico -Jogo $exe
}

# ---------------------------------------------------------------------------
# [6] Histórico / comparação
# ---------------------------------------------------------------------------
function Show-Historico([string]$Jogo) {
    $historico = Get-Historico
    if ($historico.Count -eq 0) { Write-Host 'Nenhuma medição ainda. Use a opção [2].' -ForegroundColor Yellow; return }
    $grupos = $historico | Group-Object Jogo | Where-Object { -not $Jogo -or $_.Name -eq $Jogo }
    foreach ($g in $grupos) {
        Write-Log "[FPS] $($g.Name)" 'TITULO'
        $base = $g.Group[0]
        Write-Host ('  {0,-16} {1,-18} {2,10} {3,10} {4,12} {5,10}' -f 'Data', 'Medição', 'FPS médio', '1% low', 'Frametime', 'Variação')
        foreach ($m in $g.Group) {
            # Medições anteriores à E5 não têm frametime: aparecem como indisponíveis
            $ft = if ($null -ne $m.FrametimeMedioMs) { '{0} ms' -f $m.FrametimeMedioMs } else { 'indisp.' }
            $dv = if ($null -ne $m.DesvioFrametimeMs) { '{0} ms' -f $m.DesvioFrametimeMs } else { 'indisp.' }
            $linha = '  {0,-16} {1,-18} {2,10} {3,10} {4,12} {5,10}' -f $m.Data, $m.Rotulo, $m.FpsMedio, $m.Low1, $ft, $dv
            if ($m -ne $base -and $base.FpsMedio -gt 0) {
                $dMedia = ($m.FpsMedio - $base.FpsMedio) / $base.FpsMedio * 100
                $dLow = ($m.Low1 - $base.Low1) / $base.Low1 * 100
                $linha += '   ({0:+0.0;-0.0}% médio, {1:+0.0;-0.0}% 1% low)' -f $dMedia, $dLow
                $cor = if ($dMedia -ge 0) { 'Green' } else { 'Yellow' }
                Write-Host $linha -ForegroundColor $cor
            } else {
                Write-Host $linha
            }
        }
    }
    Write-Host ''
    Write-Host '"1% low" = FPS médio dos 1% quadros mais lentos. Quanto mais perto do médio, menos travadinhas.' -ForegroundColor Gray
    Write-Host '"Variação" = desvio do tempo entre quadros (ms). Menor = imagem mais constante.' -ForegroundColor Gray
    Write-Host '"indisp." = a medição é de uma versão anterior do kit, sem esse dado. Latência de entrada não é medida.' -ForegroundColor Gray
}

# ---------------------------------------------------------------------------
# [3] Otimizações para jogos
# ---------------------------------------------------------------------------
function Set-PlanoEnergiaJogos {
    $regexGuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
    $atual = [regex]::Match((& powercfg.exe /getactivescheme | Out-String), $regexGuid).Value
    $notebook = Test-Notebook

    if ($notebook) {
        if (-not (Confirm-Acao 'Notebook: ativar plano "Alto desempenho"? (evita que CPU e GPU reduzam a frequência na tomada; gasta mais bateria)' $true)) { return }
        $alvo = '8c5e7fda-e8bf-4a96-9a85-cf2dd4252f43'
    } else {
        # Desktop: "Desempenho Máximo" (Ultimate). Reaproveita se já existir, para não duplicar.
        $lista = & powercfg.exe /list | Out-String
        $existente = ($lista -split "`r?`n" | Where-Object { $_ -match 'Ultimate Performance|Desempenho M[aá]ximo' } |
                ForEach-Object { [regex]::Match($_, $regexGuid).Value } | Select-Object -First 1)
        $alvo = $existente
        if (-not $alvo -and -not $Simular) {
            $saida = & powercfg.exe -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 | Out-String
            $alvo = [regex]::Match($saida, $regexGuid).Value
        }
        if (-not $alvo) { $alvo = '8c5e7fda-e8bf-4a96-9a85-cf2dd4252f43' }
    }
    if ($alvo -eq $atual) { Write-Log '  - Plano de energia já otimizado'; return }
    if ($Simular) { Write-Log "  [simulação] ativar plano de energia $alvo"; return }
    if ($atual -and -not (Add-Backup @{ Kind = 'PowerPlan'; Path = 'ativo'; Name = 'plano'; Value = $atual })) { return }
    & powercfg.exe /setactive $alvo
    if ($LASTEXITCODE -eq 0) { Write-Log '  + Plano de energia de alto desempenho ativado' 'OK' }
    else { Write-Log '  ! Não foi possível trocar o plano de energia' 'AVISO' }
}

# Ajustes de memória conforme a RAM instalada
function Set-PerfilRam {
    $ramGB = Get-RamGB
    $faixa = if ($ramGB -le 8) { 'pouca RAM' } elseif ($ramGB -lt 32) { 'RAM intermediária' } else { 'muita RAM' }
    Write-Log "[Perfil de memória] $ramGB GB instalados ($faixa)" 'TITULO'

    # Memória virtual desativada ou pequena demais faz o jogo fechar sozinho
    $cs = Get-CimInstance Win32_ComputerSystem
    $paginacao = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
    $totalPag = ($paginacao | Measure-Object AllocatedBaseSize -Sum).Sum
    if (-not $cs.AutomaticManagedPagefile -and ($paginacao.Count -eq 0 -or ($totalPag -lt 4096 -and $ramGB -lt 16))) {
        if ($Simular) {
            Write-Log '  [simulação] memória virtual -> gerenciada pelo Windows'
        } else {
            try {
                if (-not (Add-Backup @{ Kind = 'PageFile'; Path = 'Win32_ComputerSystem'; Name = 'AutomaticManagedPagefile'; Value = $false })) {
                    throw 'sem backup, a memória virtual não foi alterada'
                }
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
                Write-Log '  + Memória virtual voltou a ser gerenciada pelo Windows (vale após reiniciar)' 'OK'
            } catch { Write-Log "  ! Memória virtual: $($_.Exception.Message)" 'AVISO' }
        }
    } else {
        Write-Log '  - Memória virtual OK'
    }

    # Compressão de memória: mecanismo nativo do Windows, mantido como está.
    # Se estiver desligada (por outro programa ou versão anterior do kit), oferece religar.
    $mm = $null
    try { $mm = Get-MMAgent -ErrorAction Stop } catch { }
    if ($mm -and [bool]$mm.MemoryCompression) {
        Write-Log '  - Compressão de memória ligada (padrão do Windows, mantida)'
    } elseif ($mm) {
        Write-Log '  ! Compressão de memória desligada. O padrão do Windows é ligada: com a RAM cheia, ela evita usar o disco.' 'AVISO'
        if (Confirm-Acao 'Religar a compressão de memória (padrão do Windows)?' $true) {
            # A compressão de memória depende do serviço SysMain
            $chaveSysMain = 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain'
            if ((Get-Reg $chaveSysMain 'Start') -eq 4) {
                Set-Reg $chaveSysMain 'Start' 2 -Ajuste 'JOG-SYSMAIN-RELIGAR'
                if (-not $Simular) { Start-Service -Name SysMain -ErrorAction SilentlyContinue }
                Write-Log '  + SysMain reativado (a compressão de memória depende dele)' 'OK'
            }
            if ($Simular) {
                Write-Log '  [simulação] compressão de memória -> ligada'
            } else {
                try {
                    if (-not (Add-Backup @{ Kind = 'MMAgent'; Path = 'MMAgent'; Name = 'MemoryCompression'; Value = $false })) {
                        throw 'sem backup, a compressão de memória não foi alterada'
                    }
                    Enable-MMAgent -MemoryCompression -ErrorAction Stop
                    Write-Log '  + Compressão de memória religada' 'OK'
                } catch { Write-Log "  ! Compressão de memória: $($_.Exception.Message)" 'AVISO' }
            }
        }
    }

    if ($ramGB -le 16) {
        Write-Log "  i Com $ramGB GB, feche navegador e launchers antes de jogar. O [4] Modo Sessão de Jogo mostra no fim a RAM livre mínima."
    }
}

function Invoke-OtimizacoesJogo {
    New-PontoRestauracao
    Write-Log '[Jogos] Aplicando otimizações' 'TITULO'

    # Modo de Jogo ligado e gravação em segundo plano (Game DVR) desligada.
    # Valores e justificativas: Catalogo-Ajustes.json
    if ((Invoke-AjustesCatalogo -Ids 'JOG-MODO-JOGO', 'JOG-GAMEDVR' -Pergunta 'Aplicar os ajustes para jogos acima?') -gt 0) {
        Write-Log '  + Modo de Jogo ligado e Game DVR desligado' 'OK'
    }

    # Agendador multimídia (MMCSS): fica no padrão do Windows. O perfil para jogos
    # é experimental e só é aplicado pelo [8] Avançado, com confirmação.
    Invoke-RevisaoAjustesAntigos

    # Otimizações para jogos em janela/sem borda (menos latência; Windows 11)
    [void](Show-PreviaAjustes 'JOG-JANELA-OTIMIZADA')
    if ((Get-BuildWindows) -lt 22000) {
        Write-Log '  - Otimização de jogos em janela: exige Windows 11'
    } elseif ((Get-Reg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings') -match '(^|;)SwapEffectUpgradeEnable=1(;|$)') {
        Write-Log '  - Otimização de jogos em janela já está ligada'
    } elseif (Confirm-Acao 'Ligar a otimização de jogos em janela?' $true) {
        Set-OpcaoDirectX 'SwapEffectUpgradeEnable' '1'
        Write-Log '  + Otimização de jogos em janela ativada' 'OK'
    }

    # Agendamento de GPU por hardware (HAGS): não é alterado aqui. O efeito depende da
    # placa, do driver e do jogo; o técnico testa pelo [8] Avançado medindo o FPS.
    Write-Log '  - Agendamento de GPU por hardware (HAGS) mantido como está (opcional no [8] Avançado)'

    # Aceleração do mouse ("Aprimorar precisão do ponteiro") atrapalha a mira
    if ((Invoke-AjustesCatalogo -Ids 'JOG-MOUSE-SEM-ACELERACAO' -Pergunta 'Desligar a aceleração do mouse (mira mais precisa em jogos de tiro)?') -gt 0) {
        Write-Log '  + Aceleração do mouse desligada' 'OK'
    }

    Set-PerfilRam
    $null = Save-Backup
    # A otimização geral roda antes do plano de energia, para não trocar o
    # "Desempenho Máximo" pelo "Alto desempenho" que ela usa.
    $geral = Join-Path $PSScriptRoot 'Otimizar-Windows.ps1'
    if ((Test-Path $geral) -and (Confirm-Acao 'Aplicar também a otimização geral do Windows (menos processos em segundo plano)?' $true)) {
        $parametros = @('-Recomendado')
        if ($Simular) { $parametros += '-Simular' }
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $geral @parametros
    }

    Set-PlanoEnergiaJogos
    $null = Save-Backup
    Write-Host ''
    Write-Host 'REINICIE o PC e depois meça o FPS de novo (opção [2]) para comparar.' -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# [4] Forçar GPU dedicada
# ---------------------------------------------------------------------------
function Set-GpuDedicada {
    Write-Log '[GPU] Forçar jogo a usar a placa de vídeo dedicada' 'TITULO'
    $placas = Get-PlacasVideo
    Write-Host ('Placas de vídeo: ' + (($placas | ForEach-Object { $_.Name }) -join ' + '))
    if ($placas.Count -lt 2) { Write-Host 'Só existe uma placa de vídeo; esta opção é para notebooks/PCs com duas.' -ForegroundColor Yellow }

    $caminho = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialogo = New-Object System.Windows.Forms.OpenFileDialog
        $dialogo.Title = 'Escolha o executável (.exe) do jogo'
        $dialogo.Filter = 'Executáveis (*.exe)|*.exe'
        if ($dialogo.ShowDialog() -eq 'OK') { $caminho = $dialogo.FileName }
    } catch { }
    if (-not $caminho) { $caminho = (Read-Host 'Caminho completo do .exe do jogo').Trim('"', ' ') }
    if (-not $caminho -or -not (Test-Path $caminho)) { Write-Host 'Arquivo não encontrado.' -ForegroundColor Red; return }

    # GpuPreference=2 = "Alto desempenho" em Configurações > Sistema > Tela > Elementos gráficos
    [void](Show-PreviaAjustes 'JOG-GPU-DEDICADA')
    Set-Reg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $caminho 'GpuPreference=2;' 'String' -Ajuste 'JOG-GPU-DEDICADA'
    $null = Save-Backup
    Write-Log "  + $(Split-Path $caminho -Leaf) vai usar a placa de vídeo de alto desempenho" 'OK'
    Write-Host 'Feche e abra o jogo para valer. Se ele tiver launcher, repita para o .exe do jogo (não só do launcher).' -ForegroundColor Gray
}

# ---------------------------------------------------------------------------
# [4] Modo Sessão de Jogo (temporário: tudo volta ao normal quando o jogo fecha)
# ---------------------------------------------------------------------------
# Só ajusta o próprio jogo (EcoQoS). Não mexe na memória do sistema nem de outros
# programas: limpar a memória em espera ou esvaziar processos prejudica o cache do Windows.
$Script:CodigoSessao = @'
using System;
using System.Runtime.InteropServices;

public static class KitSessao {
    [StructLayout(LayoutKind.Sequential)]
    struct POWER_THROTTLING { public uint Version; public uint ControlMask; public uint StateMask; }

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetProcessInformation(IntPtr processo, int classe, ref POWER_THROTTLING info, int tamanho);

    // Impede o Windows de reduzir a velocidade do processo para economizar energia (EcoQoS)
    public static bool SemLimiteEnergia(IntPtr processo) {
        POWER_THROTTLING estado = new POWER_THROTTLING();
        estado.Version = 1;
        estado.ControlMask = 1;  // PROCESS_POWER_THROTTLING_EXECUTION_SPEED
        estado.StateMask = 0;    // desligado
        return SetProcessInformation(processo, 4, ref estado, Marshal.SizeOf(estado));  // ProcessPowerThrottling
    }
}
'@

# Programas que não precisam de prioridade de CPU enquanto o cliente joga.
# Não inclui Discord, OBS e similares (usados durante o jogo).
$Script:AppsSegundoPlano = @(
    'OneDrive', 'GoogleDriveFS', 'Dropbox', 'MEGAsync',
    'EpicGamesLauncher', 'EpicWebHelper', 'EADesktop', 'EABackgroundService', 'upc', 'UbisoftConnect',
    'Battle.net', 'GalaxyClient', 'steamwebhelper',
    'msedge', 'chrome', 'firefox', 'opera', 'brave',
    'Teams', 'ms-teams', 'Skype', 'OfficeClickToRun', 'AdobeARM', 'CCXProcess', 'Creative Cloud',
    'MicrosoftEdgeUpdate', 'GoogleUpdate'
)

function Initialize-KitSessao {
    if ('KitSessao' -as [type]) { return $true }
    try {
        Add-Type -TypeDefinition $Script:CodigoSessao -ErrorAction Stop
        return $true
    } catch {
        Write-Log "Não foi possível preparar o Modo Sessão de Jogo: $($_.Exception.Message)" 'ERRO'
        return $false
    }
}

function Test-TeclaQ {
    try {
        while ([Console]::KeyAvailable) {
            if ([Console]::ReadKey($true).Key -eq 'Q') { return $true }
        }
    } catch { }
    return $false
}

# Sessão registrada no arquivo de estado e ainda rodando em outra janela?
function Get-SessaoAtiva {
    if (-not (Test-Path $Script:SessaoFile)) { return $null }
    try { $estado = Get-Content $Script:SessaoFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    $p = $null
    try { $p = Get-Process -Id ([int]$estado.Pid) -ErrorAction Stop } catch { }
    if ($p -and $p.ProcessName -match '^powershell') { return $estado }
    return $null
}

# Se uma sessão anterior terminou de forma brusca (janela fechada no X, PC desligado),
# religa os serviços que ela tinha pausado.
function Restore-SessaoPendente {
    if (-not (Test-Path $Script:SessaoFile) -or (Get-SessaoAtiva)) { return }
    try {
        $estado = Get-Content $Script:SessaoFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($s in @($estado.Servicos)) { if ($s) { Start-Service -Name $s -ErrorAction SilentlyContinue } }
        Write-Log "Sessão de jogo anterior não terminou direito; serviços retomados: $(@($estado.Servicos) -join ', ')" 'AVISO'
    } catch { }
    Remove-Item $Script:SessaoFile -Force -ErrorAction SilentlyContinue
}

function Restore-Sessao([hashtable]$Prioridades, [string[]]$Servicos) {
    foreach ($id in @($Prioridades.Keys)) {
        $info = $Prioridades[$id]
        $p = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -eq $info.Nome) { try { $p.PriorityClass = $info.Prioridade } catch { } }
    }
    foreach ($s in @($Servicos)) { if ($s) { Start-Service -Name $s -ErrorAction SilentlyContinue } }
    Remove-Item $Script:SessaoFile -Force -ErrorAction SilentlyContinue
    if ($Prioridades.Count) { Write-Log "  + Prioridade normal devolvida a $($Prioridades.Count) processo(s)" 'OK' }
    if (@($Servicos).Count) { Write-Log "  + Serviços retomados: $($Servicos -join ', ')" 'OK' }
}

function Start-SessaoJogo([string]$Exe, [bool]$PrioridadeAlta = $false) {
    if ($Exe -notlike '*.exe') { $Exe += '.exe' }
    $nome = [IO.Path]::GetFileNameWithoutExtension($Exe)
    try { $Host.UI.RawUI.WindowTitle = "Sessão de jogo: $Exe" } catch { }
    Write-Log "[Sessão de jogo] $Exe" 'TITULO'
    if (-not (Initialize-KitSessao)) { return }

    $jogo = @(Get-Process -Name $nome -ErrorAction SilentlyContinue)
    if ($jogo.Count -eq 0) {
        Write-Host "Aguardando $Exe abrir... (aperte Q para cancelar)" -ForegroundColor Yellow
        while ($jogo.Count -eq 0) {
            if (Test-TeclaQ) { Write-Log 'Sessão cancelada.'; return }
            Start-Sleep -Seconds 1
            $jogo = @(Get-Process -Name $nome -ErrorAction SilentlyContinue)
        }
        Write-Host 'Jogo aberto. Aguardando 10 s para ele terminar de carregar...'
        Start-Sleep -Seconds 10
        $jogo = @(Get-Process -Name $nome -ErrorAction SilentlyContinue)
    }

    $servicos = @('wuauserv', 'UsoSvc', 'DoSvc', 'BITS')
    if ((Get-TipoDisco $env:SystemDrive) -eq 'HDD') { $servicos += 'WSearch' }
    if (Get-Process -Name TiWorker, TrustedInstaller -ErrorAction SilentlyContinue) {
        Write-Log '  - O Windows está instalando uma atualização agora: o Windows Update não será pausado' 'AVISO'
        $servicos = @($servicos | Where-Object { $_ -eq 'WSearch' })
    }

    if ($Simular) {
        $textoPrioridade = if ($PrioridadeAlta) { 'prioridade Alta e ' } else { '' }
        Write-Log "  [simulação] $($textoPrioridade)sem economia de energia para $Exe"
        $apps = @(Get-Process -Name $Script:AppsSegundoPlano -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
        Write-Log "  [simulação] prioridade baixa para: $($apps -join ', ')"
        Write-Log "  [simulação] pausar serviços em execução entre: $($servicos -join ', ')"
        return
    }

    $estado = [ordered]@{ Pid = $PID; Jogo = $Exe; Inicio = (Get-Date).ToString('s'); Servicos = @() }
    $prioridades = @{}
    $inicio = Get-Date
    $motivo = 'encerrada'
    $livreMinimoMB = [int]::MaxValue
    $amostrasCpu = 0; $cpuLimitada = 0; $cpuMinimo = 100
    $smi = Get-NvidiaSmi; $amostrasGpu = 0; $gpuMaxima = 0; $gpuTermica = 0
    $consultaGpu = 0
    $consultasGpu = @(
        'temperature.gpu,clocks_event_reasons.hw_thermal_slowdown,clocks_event_reasons.sw_thermal_slowdown',
        'temperature.gpu,clocks_throttle_reasons.hw_thermal_slowdown,clocks_throttle_reasons.sw_thermal_slowdown',
        'temperature.gpu'
    )

    try {
        # 1. O jogo: sem economia de energia; prioridade Alta só se o técnico escolheu
        foreach ($p in $jogo) {
            if ($PrioridadeAlta) {
                try {
                    $prioridades[$p.Id] = @{ Nome = $p.ProcessName; Prioridade = [string]$p.PriorityClass }
                    $p.PriorityClass = 'High'
                    Write-Log "  + $Exe (PID $($p.Id)): prioridade de CPU Alta (opcional)" 'OK'
                } catch {
                    $prioridades.Remove($p.Id)
                    Write-Log '  ! Não foi possível mudar a prioridade do jogo (o anti-cheat pode bloquear isso)' 'AVISO'
                }
            }
            try { if ([KitSessao]::SemLimiteEnergia($p.Handle)) { Write-Log '  + Economia de energia do Windows desligada para o jogo' 'OK' } } catch { }
        }

        # 2. Programas em segundo plano: prioridade baixa (a memória deles não é mexida)
        $baixados = 0
        $nomesBaixados = @()
        foreach ($p in @(Get-Process -Name $Script:AppsSegundoPlano -ErrorAction SilentlyContinue)) {
            try {
                $prioridades[$p.Id] = @{ Nome = $p.ProcessName; Prioridade = [string]$p.PriorityClass }
                $p.PriorityClass = 'BelowNormal'
                $baixados++; $nomesBaixados += $p.ProcessName
            } catch { $prioridades.Remove($p.Id) }
        }
        if ($baixados) {
            $nomes = ($nomesBaixados | Sort-Object -Unique) -join ', '
            Write-Log "  + Prioridade baixa para $baixados processo(s): $nomes" 'OK'
        }

        # 3. Serviços que baixam/instalam coisas em segundo plano
        foreach ($s in $servicos) {
            $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -eq 'Running') {
                try { Stop-Service -Name $s -Force -ErrorAction Stop; $estado.Servicos += $s } catch { }
            }
        }
        ConvertTo-Json -InputObject $estado | Set-Content -Path $Script:SessaoFile -Encoding UTF8
        if ($estado.Servicos.Count) { Write-Log "  + Pausados até o fim da sessão: $($estado.Servicos -join ', ')" 'OK' }

        Write-Host ''
        Write-Host 'SESSÃO ATIVA. Pode jogar; esta janela pode ficar minimizada.' -ForegroundColor Green
        Write-Host 'Ela termina sozinha quando o jogo fechar (ou aperte Q aqui).' -ForegroundColor Gray
        Write-Host ''

        $volta = 0
        while ($true) {
            if (Test-TeclaQ) { $motivo = 'encerrada pelo usuário'; break }
            if (@(Get-Process -Name $nome -ErrorAction SilentlyContinue).Count -eq 0) { $motivo = 'o jogo foi fechado'; break }

            $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction SilentlyContinue
            $livreMB = 0; $esperaMB = 0
            if ($mem) {
                $livreMB = [int]($mem.FreeAndZeroPageListBytes / 1MB)
                $esperaMB = [int](($mem.StandbyCacheNormalPriorityBytes + $mem.StandbyCacheReserveBytes + $mem.StandbyCacheCoreBytes) / 1MB)
                if ($livreMB -lt $livreMinimoMB) { $livreMinimoMB = $livreMB }
            }

            # CPU limitada por temperatura ou energia (100% = sem limite)
            $cpu = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction SilentlyContinue
            if ($cpu -and $null -ne $cpu.PercentPerformanceLimit) {
                $amostrasCpu++
                if ($cpu.PercentPerformanceLimit -lt 90) { $cpuLimitada++ }
                if ($cpu.PercentPerformanceLimit -lt $cpuMinimo) { $cpuMinimo = [int]$cpu.PercentPerformanceLimit }
            }

            # GPU NVIDIA: temperatura e redução de velocidade por temperatura (a cada 10 s)
            if ($smi -and $volta % 5 -eq 0) {
                # Os nomes dos campos mudaram nos drivers novos; tenta do mais novo ao mais simples
                $lido = $false
                while (-not $lido -and $consultaGpu -lt $consultasGpu.Count) {
                    $linha = & $smi "--query-gpu=$($consultasGpu[$consultaGpu])" --format=csv,noheader,nounits 2>$null | Select-Object -First 1
                    $partes = @("$linha" -split ',\s*')
                    if ($partes[0] -match '^\d+$') {
                        $lido = $true
                        $amostrasGpu++
                        $gpuMaxima = [math]::Max($gpuMaxima, [int]$partes[0])
                        if (@($partes | Select-Object -Skip 1) -contains 'Active') { $gpuTermica++ }
                    } else {
                        $consultaGpu++
                    }
                }
                if (-not $lido) { $smi = $null }
            }

            # O Windows Update pode religar sozinho: pausa de novo a cada 30 s
            if ($volta % 15 -eq 14) {
                foreach ($s in $estado.Servicos) {
                    if ((Get-Service -Name $s -ErrorAction SilentlyContinue).Status -eq 'Running') {
                        Stop-Service -Name $s -Force -ErrorAction SilentlyContinue
                    }
                }
            }

            Write-Host ("`r  {0:hh\:mm\:ss}  RAM livre: {1,6} MB   em espera (cache): {2,6} MB    " -f `
                ((Get-Date) - $inicio), $livreMB, $esperaMB) -NoNewline
            $volta++
            Start-Sleep -Seconds 2
        }
    } finally {
        Write-Host ''
        Write-Log 'Encerrando a sessão e devolvendo tudo ao normal...'
        Restore-Sessao $prioridades $estado.Servicos
    }

    # Relatório
    Write-Log ("[Sessão de jogo] Fim: {0}, duração {1:hh\:mm\:ss}" -f $motivo, ((Get-Date) - $inicio)) 'TITULO'
    if ($livreMinimoMB -lt [int]::MaxValue) {
        # Medição real: memória livre (sem contar o cache em espera, que o Windows usa e libera sozinho)
        Write-Log "  RAM livre mínima durante a sessão: $livreMinimoMB MB"
    }
    if ($amostrasCpu -gt 0) {
        $pct = [math]::Round(100 * $cpuLimitada / $amostrasCpu)
        if ($pct -ge 10) {
            Write-Log "  CPU: ficou com a velocidade limitada (temperatura ou energia) em $pct% do tempo, chegando a $cpuMinimo% da máxima" 'AVISO'
            Write-Host '    -> Limpe os coolers e troque a pasta térmica. No notebook, jogue na tomada e com o plano de alto desempenho.' -ForegroundColor Gray
        } else {
            Write-Log '  CPU: sem perda de velocidade por temperatura ou energia' 'OK'
        }
    }
    if ($amostrasGpu -gt 0) {
        if ($gpuTermica -gt 0) {
            Write-Log "  GPU: chegou a $gpuMaxima °C e REDUZIU a velocidade por temperatura" 'AVISO'
            Write-Host '    -> Limpe a placa de vídeo, melhore a ventilação do gabinete ou troque a pasta térmica/thermal pads.' -ForegroundColor Gray
        } elseif ($gpuMaxima -ge 85) {
            Write-Log "  GPU: chegou a $gpuMaxima °C (alto, mas ainda sem perder velocidade)" 'AVISO'
        } else {
            Write-Log "  GPU: máxima de $gpuMaxima °C, sem perda por temperatura" 'OK'
        }
    }
}

# Opção do menu: abre a sessão em outra janela, para o menu continuar livre (ex.: medir o FPS)
function Invoke-SessaoJogo {
    Write-Log '[Sessão de jogo]' 'TITULO'
    $ativa = Get-SessaoAtiva
    if ($ativa) { Write-Host "Já existe uma sessão ativa para $($ativa.Jogo) em outra janela." -ForegroundColor Yellow; return }
    if (Get-TarefaAutomatica) {
        Write-Host 'O modo automático está ativado: a sessão começa sozinha quando o jogo abre ([9]).' -ForegroundColor Green
        Write-Host 'Use a sessão manual só para um jogo que o modo automático não reconhece.' -ForegroundColor Gray
        if (-not (Confirm-Acao 'Iniciar uma sessão manual mesmo assim?' $false)) { return }
    }
    Write-Host 'Enquanto o jogo estiver aberto:' -ForegroundColor Cyan
    Write-Host '  - o Windows não economiza energia no jogo (EcoQoS desligado para ele);'
    Write-Host '  - launchers, navegadores e sincronização de nuvem ficam com prioridade baixa;'
    Write-Host '  - Windows Update e Otimização de Entrega ficam pausados (e a indexação, se o Windows estiver em HD);'
    Write-Host '  - no fim, mostra a RAM livre mínima e se a CPU ou a GPU esquentou e perdeu velocidade.'
    Write-Host 'Tudo volta ao normal quando o jogo fecha. Nada fica alterado.' -ForegroundColor Green
    Write-Host ''
    Write-Host 'Se o jogo ainda não estiver aberto, digite o nome do .exe: a sessão espera ele abrir.' -ForegroundColor Gray
    $exe = Select-ProcessoJogo
    if (-not $exe) { return }
    Write-Host ''
    Write-Host 'Prioridade Alta de CPU para o jogo (opcional): o ganho costuma ser pequeno e alguns anti-cheats' -ForegroundColor Yellow
    Write-Host '(ex.: Vanguard, FACEIT, EasyAntiCheat) bloqueiam ou podem estranhar a mudança. Tempo Real nunca é usado.' -ForegroundColor Yellow
    $alta = Confirm-Acao 'Usar prioridade Alta para o jogo nesta sessão?' $false
    $argumentos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-SessaoJogo', "`"$exe`"")
    if ($Simular) { $argumentos += '-Simular' }
    if ($alta) { $argumentos += '-PrioridadeAlta' }
    Start-Process -FilePath powershell.exe -ArgumentList $argumentos
    Write-Log "Sessão de jogo aberta em outra janela para $exe." 'OK'
    Write-Host 'Para mostrar o ganho ao cliente: meça com [2] sem a sessão e depois com ela ativa (mesma cena).' -ForegroundColor Gray
}

# ---------------------------------------------------------------------------
# Modo automático: tarefa agendada (conta do usuário, janela minimizada) que inicia a sessão
# sozinha quando um jogo abre
# ---------------------------------------------------------------------------
function Get-JogosCadastrados {
    if (-not (Test-Path $Script:AutoConfigFile)) { return @() }
    try { return @(Read-ListaJson $Script:AutoConfigFile | Where-Object { $_ }) } catch { return @() }
}

function Save-JogosCadastrados([string[]]$Lista) {
    ConvertTo-Json -InputObject @($Lista | Sort-Object -Unique) | Set-Content -Path $Script:AutoConfigFile -Encoding UTF8
}

function Get-TarefaAutomatica {
    Get-ScheduledTask -TaskName $Script:NomeTarefa -ErrorAction SilentlyContinue
}

# Laço do modo automático (janela minimizada na barra de tarefas; tudo vai também para o log)
function Start-MonitorJogos {
    $Host.UI.RawUI.WindowTitle = 'Kit de Manutenção - modo automático da sessão de jogo'
    Write-Host 'MODO AUTOMÁTICO DA SESSÃO DE JOGO' -ForegroundColor Cyan
    Write-Host 'Esta janela espera um jogo abrir e ativa o Modo Sessão de Jogo sozinha.'
    Write-Host 'Fechar a janela desliga o modo automático até o próximo login.'
    Write-Host 'Para desativar de vez: Otimizar-Jogos.ps1 > [9] > [5].'
    $Script:LogFile = $Script:AutoLogFile
    if ((Test-Path $Script:LogFile) -and (Get-Item $Script:LogFile).Length -gt 2MB) {
        Move-Item -Path $Script:LogFile -Destination "$($Script:LogFile).old" -Force
    }
    Set-ArquivoLog $Script:LogFile
    Write-Log "[Modo automático] Iniciado (PID $PID)" 'TITULO'

    # Programas que ficam nas pastas de jogos mas não são o jogo
    $naoEJogo = 'crash|report|setup|redist|directx|dxsetup|install|unins|update|launcher|helper|easyanticheat|eac_|battleye|beservice|be_service|cefprocess|overlay|prereq|riotclient|vanguard|vgtray'
    $descartados = @{}   # PID -> analisado e não é jogo
    $comSessao = @{}     # PID -> já teve sessão
    $pastas = @(); $cadastrados = @(); $proximaAtualizacao = [datetime]::MinValue

    while ($true) {
        try {
            if ((Get-Date) -ge $proximaAtualizacao) {
                $pastas = @(Get-PastasJogos | ForEach-Object { $_.TrimEnd('\') + '\' })
                $cadastrados = @(Get-JogosCadastrados | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
                # Esquece processos que já fecharam
                $vivos = @{}
                foreach ($p in @(Get-Process)) { $vivos[$p.Id] = $true }
                foreach ($id in @($descartados.Keys)) { if (-not $vivos.ContainsKey($id)) { $descartados.Remove($id) } }
                foreach ($id in @($comSessao.Keys)) { if (-not $vivos.ContainsKey($id)) { $comSessao.Remove($id) } }
                $proximaAtualizacao = (Get-Date).AddMinutes(10)
            }

            if (-not (Get-SessaoAtiva)) {
                $jogo = $null
                foreach ($p in @(Get-Process)) {
                    if ($comSessao.ContainsKey($p.Id)) { continue }
                    if ($cadastrados -contains $p.ProcessName) { $jogo = $p; break }
                    if ($descartados.ContainsKey($p.Id)) { continue }
                    $caminho = $null
                    try { $caminho = $p.Path } catch { }
                    $naPasta = $false
                    if ($caminho) {
                        foreach ($pasta in $pastas) {
                            if ($caminho.StartsWith($pasta, [StringComparison]::OrdinalIgnoreCase)) { $naPasta = $true; break }
                        }
                    }
                    if (-not $naPasta -or $p.ProcessName -match $naoEJogo) { $descartados[$p.Id] = $true; continue }
                    # Na pasta de jogos: só conta como jogo quando já usa bastante RAM (descarta utilitários pequenos)
                    if ($p.WorkingSet64 -ge 300MB) { $jogo = $p; break }
                }
                if ($jogo) {
                    foreach ($p in @(Get-Process -Name $jogo.ProcessName -ErrorAction SilentlyContinue)) { $comSessao[$p.Id] = $true }
                    Write-Log "Jogo detectado: $($jogo.ProcessName).exe (PID $($jogo.Id))"
                    Start-SessaoJogo "$($jogo.ProcessName).exe"
                }
            }
        } catch {
            Write-Log "Erro no modo automático: $($_.Exception.Message)" 'ERRO'
        }
        Start-Sleep -Seconds 5
    }
}

function Install-ModoAutomatico {
    if ($Simular) { Write-Log '  [simulação] instalar a tarefa agendada do modo automático'; return }
    $ativa = Get-SessaoAtiva
    if ($ativa) { Write-Host "Feche o jogo ($($ativa.Jogo)) antes: há uma sessão em andamento." -ForegroundColor Yellow; return }
    try {
        # A tarefa usa uma cópia do script no PC: o kit pode estar num pendrive que vai embora
        if ($PSCommandPath -ne $Script:ScriptInstalado) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $Script:ScriptInstalado -Force -ErrorAction Stop
            # O script instalado precisa do módulo comum ao lado dele
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'KitComum.psm1') -Destination $Script:DataDir -Force -ErrorAction Stop
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Catalogo-Ajustes.json') -Destination $Script:DataDir -Force -ErrorAction Stop
        }
        if (-not (Add-Backup @{ Kind = 'ScheduledTask'; Path = $Script:NomeTarefa; Name = ''; Value = $Script:ScriptInstalado })) {
            throw 'sem backup, a tarefa agendada não foi criada'
        }
        if (Get-TarefaAutomatica) { Stop-ScheduledTask -TaskName $Script:NomeTarefa -ErrorAction SilentlyContinue }
        # Os arquivos copiados de um download/pendrive ficam marcados como vindos da internet:
        # desbloqueados aqui, a tarefa roda com a política RemoteSigned
        foreach ($arquivo in @($Script:ScriptInstalado, (Join-Path $Script:DataDir 'KitComum.psm1'))) {
            Unblock-File -LiteralPath $arquivo -ErrorAction SilentlyContinue
        }
        # Visível e na conta de quem está usando o PC: janela minimizada, ao fazer login.
        # Privilégios elevados só para pausar o Windows Update e mudar prioridades durante o jogo.
        $usuario = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $acao = New-ScheduledTaskAction -Execute 'powershell.exe' `
            -Argument ('-NoProfile -ExecutionPolicy RemoteSigned -WindowStyle Minimized -File "{0}" -Monitor' -f $Script:ScriptInstalado)
        $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario
        $conta = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Highest
        $config = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $Script:NomeTarefa -Action $acao -Trigger $gatilho -Principal $conta -Settings $config `
            -Description 'Kit de Manutenção: ativa o Modo Sessão de Jogo sozinho quando um jogo abre. Remova pelo Otimizar-Jogos.ps1 > [9] > [5].' `
            -Force -ErrorAction Stop | Out-Null
        Write-Log "  + Tarefa agendada '$Script:NomeTarefa' na conta $usuario (inicia ao fazer login, janela minimizada)." 'OK'
        Write-Log "  + Cópia usada pela tarefa: $Script:ScriptInstalado"
        Start-ScheduledTask -TaskName $Script:NomeTarefa
        Write-Log '  + Modo automático ativado: a sessão de jogo começa sozinha quando um jogo abre, também depois de reiniciar (ao fazer login).' 'OK'
    } catch {
        Write-Log "  ! Não foi possível ativar o modo automático: $($_.Exception.Message)" 'ERRO'
    }
}

function Remove-ModoAutomatico {
    if ($Simular) { Write-Log '  [simulação] remover a tarefa agendada do modo automático'; return }
    if (Get-TarefaAutomatica) {
        Stop-ScheduledTask -TaskName $Script:NomeTarefa -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $Script:NomeTarefa -Confirm:$false -ErrorAction SilentlyContinue
    }
    if ($PSCommandPath -ne $Script:ScriptInstalado) {
        Remove-Item -LiteralPath $Script:ScriptInstalado -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $Script:DataDir 'KitComum.psm1') -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $Script:DataDir 'Catalogo-Ajustes.json') -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 1
    Restore-SessaoPendente   # se a tarefa foi parada no meio de uma sessão, religa os serviços
    Write-Log '  + Modo automático desativado' 'OK'
}

function Show-MenuAutomatico {
    do {
        $tarefa = Get-TarefaAutomatica
        $cadastrados = @(Get-JogosCadastrados)
        Write-Host ''
        Write-Host '  MODO AUTOMÁTICO DA SESSÃO DE JOGO' -ForegroundColor Cyan
        if ($tarefa) {
            $estadoTarefa = if ($tarefa.State -eq 'Running') { 'ATIVADO (rodando)' } else { "ATIVADO ($($tarefa.State))" }
            Write-Host "  Situação: $estadoTarefa" -ForegroundColor Green
            # Versões anteriores criavam a tarefa como SYSTEM e escondida (bloqueada por antivírus)
            if ($tarefa.Principal.UserId -match '^(SYSTEM|S-1-5-18)$' -or "$($tarefa.Actions.Arguments)" -match 'Hidden|Bypass') {
                Write-Host '  Tarefa de uma versão anterior do kit (escondida, como SYSTEM). Use [1] para atualizar.' -ForegroundColor Yellow
            }
        } else {
            Write-Host '  Situação: DESATIVADO' -ForegroundColor Yellow
        }
        Write-Host '  Detecta sozinho jogos da Steam, Epic, Xbox, EA, Ubisoft, Riot, GOG e das pastas Games/Jogos.' -ForegroundColor Gray
        if ($cadastrados.Count) { Write-Host "  Cadastrados à mão: $($cadastrados -join ', ')" -ForegroundColor Gray }
        $ativa = Get-SessaoAtiva
        if ($ativa) { Write-Host "  Sessão em andamento agora: $($ativa.Jogo)" -ForegroundColor Green }
        Write-Host ''
        Write-Host '  [1] Ativar / atualizar'
        Write-Host '  [2] Cadastrar um jogo instalado em outra pasta'
        Write-Host '  [3] Remover um jogo cadastrado'
        Write-Host '  [4] Ver relatório das últimas sessões'
        Write-Host '  [5] Desativar'
        Write-Host '  [0] Voltar'
        $o = (Read-Host 'Opção').Trim()
        switch ($o) {
            '1' { Install-ModoAutomatico }
            '2' {
                $exe = Select-ProcessoJogo
                if ($exe) { Save-JogosCadastrados (@($cadastrados) + (Split-Path $exe -Leaf)); Write-Log "  + $exe cadastrado" 'OK' }
            }
            '3' {
                if (-not $cadastrados.Count) { Write-Host 'Nenhum jogo cadastrado à mão.'; break }
                for ($i = 0; $i -lt $cadastrados.Count; $i++) { Write-Host ('  [{0}] {1}' -f ($i + 1), $cadastrados[$i]) }
                $n = (Read-Host 'Número').Trim()
                if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $cadastrados.Count) {
                    $removido = $cadastrados[[int]$n - 1]
                    Save-JogosCadastrados @($cadastrados | Where-Object { $_ -ne $removido })
                    Write-Log "  + $removido removido" 'OK'
                }
            }
            '4' {
                if (Test-Path $Script:AutoLogFile) { Get-Content $Script:AutoLogFile -Tail 60 -Encoding UTF8 | ForEach-Object { Write-Host "  $_" } }
                else { Write-Host 'Nenhuma sessão automática ainda.' }
            }
            '5' { if (Confirm-Acao 'Desativar o modo automático?' $true) { Remove-ModoAutomatico } }
            '0' { }
            default { Write-Host 'Opção inválida.' -ForegroundColor Red }
        }
    } while ($o -ne '0')
}

# ---------------------------------------------------------------------------
# [5] Prioridade de CPU permanente (Image File Execution Options)
# ---------------------------------------------------------------------------
function Set-PrioridadeJogo {
    Write-Log '[Prioridade] Jogo sempre com prioridade maior de CPU' 'TITULO'
    $ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
    $nomes = @{ 1 = 'Baixa'; 2 = 'Normal'; 3 = 'Alta'; 5 = 'Abaixo do normal'; 6 = 'Acima do normal' }

    $configurados = @(Get-ChildItem $ifeo -ErrorAction SilentlyContinue | ForEach-Object {
            $classe = Get-Reg (Join-Path $_.PSPath 'PerfOptions') 'CpuPriorityClass'
            if ($null -ne $classe) { [pscustomobject]@{ Exe = $_.PSChildName; Classe = [int]$classe } }
        })
    if ($configurados.Count) {
        Write-Host 'Já configurados:' -ForegroundColor Cyan
        foreach ($c in $configurados) { Write-Host ("  {0,-30} {1}" -f $c.Exe, $nomes[$c.Classe]) }
    }

    Write-Host ''
    Write-Host 'O Windows passa a abrir o jogo SEMPRE com prioridade maior de CPU, sem nenhum programa rodando.'
    Write-Host 'Ajuda principalmente em PCs com processador fraco ou com muita coisa aberta junto.'
    $exe = Select-ProcessoJogo
    if (-not $exe) { return }
    $exe = Split-Path $exe -Leaf

    Write-Host ''
    Write-Host '  [1] Acima do normal (recomendado)'
    Write-Host '  [2] Alta (CPU fraca; pode atrasar áudio/Discord em CPU de 4 núcleos ou menos)'
    Write-Host '  [3] Normal (remover o ajuste deste jogo)'
    $nivel = (Read-Host 'Prioridade [1]').Trim()
    $chave = "$ifeo\$exe\PerfOptions"
    switch ($nivel) {
        '2' { $valor = 3 }
        '3' {
            if ($Simular) { Write-Log "  [simulação] remover prioridade de $exe"; return }
            Remove-ItemProperty -Path $chave -Name CpuPriorityClass -ErrorAction SilentlyContinue
            if (Test-ChaveVazia "$ifeo\$exe") { Remove-Item "$ifeo\$exe" -Recurse -Force -ErrorAction SilentlyContinue }
            Write-Log "  + $exe volta a abrir com prioridade normal" 'OK'
            return
        }
        default { $valor = 6 }
    }
    Set-Reg $chave 'CpuPriorityClass' $valor -Ajuste 'JOG-PRIORIDADE-PERMANENTE'
    $null = Save-Backup
    Write-Log "  + $exe vai abrir sempre com prioridade $($nomes[$valor])" 'OK'
    Write-Host 'Feche e abra o jogo para valer. Se o jogo não abrir (raro, por anti-cheat), use [R] Restaurar.' -ForegroundColor Gray
}

# ---------------------------------------------------------------------------
# [8] Avançado
# ---------------------------------------------------------------------------
function Set-ModoMsi {
    Write-Log '[Avançado] Modo MSI da placa de vídeo' 'TITULO'
    Write-Host 'O modo MSI muda como a placa de vídeo avisa o processador (interrupções): latência um pouco menor.'
    Write-Host 'Placas NVIDIA recentes e AMD normalmente já vêm com ele ligado. Ganho pequeno, exige reiniciar.' -ForegroundColor Yellow
    [void](Show-PreviaAjustes 'JOG-AV-MSI')
    foreach ($g in Get-PlacasVideo) {
        $chave = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        if ((Get-Reg $chave 'MSISupported') -eq 1) { Write-Log "  - $($g.Name): modo MSI já está ligado"; continue }
        if (Confirm-Acao "Ligar o modo MSI em $($g.Name)?" $false) {
            New-PontoRestauracao
            Set-Reg $chave 'MSISupported' 1 -Ajuste 'JOG-AV-MSI'
            Write-Log "  + $($g.Name): modo MSI ligado (vale após reiniciar)" 'OK'
            Write-Host '    Se a tela ficar preta ou o Windows travar ao reiniciar, entre no Modo de Segurança e use [R] Restaurar.' -ForegroundColor Gray
        }
    }
    $null = Save-Backup
}

function Set-PrioridadePrimeiroPlano {
    Write-Log '[Avançado] Prioridade para o programa em primeiro plano' 'TITULO'
    $chave = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'
    $atual = [int](Get-Reg $chave 'Win32PrioritySeparation')
    Write-Host ('Win32PrioritySeparation atual: {0} (0x{0:X2})' -f $atual)
    if ($atual -eq 0x26) { Write-Log '  - Já está no valor para jogos (0x26).'; return }
    if ($atual -eq 0x18) {
        Write-Host 'O Windows está priorizando "serviços em segundo plano" (configuração de servidor). Isso prejudica jogos.' -ForegroundColor Yellow
    } else {
        Write-Host 'O padrão do Windows (2) já favorece o programa em primeiro plano: o ganho aqui é pequeno.' -ForegroundColor Yellow
    }
    Write-Host '0x26 = fatias de tempo curtas e reforço máximo de prioridade para a janela ativa (o jogo).'
    [void](Show-PreviaAjustes 'JOG-AV-PRIORIDADE-PRIMEIRO-PLANO')
    if (Confirm-Acao 'Aplicar 0x26?' ($atual -eq 0x18)) {
        Set-Reg $chave 'Win32PrioritySeparation' 0x26 -Ajuste 'JOG-AV-PRIORIDADE-PRIMEIRO-PLANO'
        $null = Save-Backup
        Write-Log '  + Win32PrioritySeparation = 0x26' 'OK'
    }
}

function Set-TimerGlobal {
    Write-Log '[Avançado] Resolução de timer global' 'TITULO'
    $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber
    if ($build -lt 22000) { Write-Log '  - No Windows 10 a resolução de timer já é global. Nada a fazer.'; return }
    Write-Host 'No Windows 11, a precisão de timer que um programa pede vale só para ele, e é ignorada quando a janela'
    Write-Host 'está minimizada ou coberta. Este ajuste volta o comportamento do Windows 10, o que ajuda alguns jogos'
    Write-Host 'antigos e limitadores de FPS externos (ex.: RTSS) a manter o tempo de quadro estável.'
    Write-Host 'Ganho pequeno; no notebook gasta um pouco mais de bateria.' -ForegroundColor Yellow
    $chave = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
    if ((Get-Reg $chave 'GlobalTimerResolutionRequests') -eq 1) { Write-Log '  - Já está ativado.'; return }
    [void](Show-PreviaAjustes 'JOG-AV-TIMER-GLOBAL')
    if (Confirm-Acao 'Ativar?' $false) {
        Set-Reg $chave 'GlobalTimerResolutionRequests' 1 -Ajuste 'JOG-AV-TIMER-GLOBAL'
        $null = Save-Backup
        Write-Log '  + Resolução de timer global ativada (vale após reiniciar)' 'OK'
    }
}

function Set-SemPowerThrottling {
    Write-Log '[Avançado] Power Throttling' 'TITULO'
    Write-Host 'O Power Throttling reduz a velocidade de programas que o Windows considera em segundo plano.'
    Write-Host 'Às vezes ele erra e segura o Discord, o OBS ou o próprio jogo. O Modo Sessão já desliga isso só para o jogo.'
    if (Test-Notebook) { Write-Host 'Notebook: desligar para o sistema todo gasta mais bateria.' -ForegroundColor Yellow }
    # CPU híbrida (E6): o Windows usa o Power Throttling para mandar o segundo plano para os núcleos E
    $nucleos = $null
    try { $nucleos = Get-InfoNucleos } catch { Write-Verbose 'núcleos P/E indisponíveis' }
    if ($nucleos -and $nucleos.Hibrida) {
        Write-Host ('CPU híbrida ({0} P + {1} E): o Windows usa o Power Throttling para mandar tarefas de segundo plano aos núcleos E.' -f $nucleos.NucleosP, $nucleos.NucleosE) -ForegroundColor Yellow
        Write-Host 'Desligar para o sistema todo pode deixar mais tarefas nos núcleos P, junto com o jogo. Não recomendado.' -ForegroundColor Yellow
    }
    $chave = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'
    if ((Get-Reg $chave 'PowerThrottlingOff') -eq 1) { Write-Log '  - Já está desligado.'; return }
    [void](Show-PreviaAjustes 'JOG-AV-POWER-THROTTLING')
    if (Confirm-Acao 'Desligar o Power Throttling para todo o sistema?' $false) {
        Set-Reg $chave 'PowerThrottlingOff' 1 -Ajuste 'JOG-AV-POWER-THROTTLING'
        $null = Save-Backup
        Write-Log '  + Power Throttling desligado (vale após reiniciar)' 'OK'
    }
}

# Agendamento de GPU por hardware (HAGS). Neutro: o kit não liga nem desliga sozinho.
# O suporte é lido do DxDiag ("Hardware Scheduling: DriverSupportState:... Enabled:...").
function Get-SuporteHags {
    $arquivo = Join-Path $env:TEMP ('kit-dxdiag-{0}.txt' -f $PID)
    try {
        Remove-Item $arquivo -Force -ErrorAction SilentlyContinue
        Start-Process -FilePath dxdiag.exe -ArgumentList '/whql:off', '/t', "`"$arquivo`"" -WindowStyle Minimized -Wait -ErrorAction Stop
        for ($i = 0; $i -lt 60 -and -not (Test-Path $arquivo); $i++) { Start-Sleep -Seconds 1 }
        if (-not (Test-Path $arquivo)) { return 'Desconhecido' }
        $estados = @([regex]::Matches((Get-Content $arquivo -Raw), 'DriverSupportState:\s*(\w+)') | ForEach-Object { $_.Groups[1].Value })
        if ($estados.Count -eq 0) { return 'Desconhecido' }
        if (@($estados | Where-Object { $_ -notmatch 'NotSupported|AlwaysOff' }).Count -gt 0) { return 'Suportado' }
        return 'NaoSuportado'
    } catch {
        return 'Desconhecido'
    } finally {
        Remove-Item $arquivo -Force -ErrorAction SilentlyContinue
    }
}

function Set-AgendamentoGpu {
    Write-Log '[Avançado] Agendamento de GPU acelerado por hardware (HAGS)' 'TITULO'
    $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber
    if ($build -lt 19041) { Write-Log '  - Exige Windows 10 2004 ou mais novo. Nada a fazer.'; return }
    $chave = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    $atual = Get-Reg $chave 'HwSchMode'
    $textoAtual = switch ($atual) { 2 { 'ligado' } 1 { 'desligado' } default { 'padrão do driver' } }
    Write-Host "Estado atual: $textoAtual"
    [void](Show-PreviaAjustes 'JOG-AV-HAGS')
    Write-Host 'O HAGS pode melhorar, piorar ou não mudar o FPS: depende da placa, do driver e do jogo.'
    Write-Host 'Também é exigido pelo DLSS 3 (geração de quadros). Meça com a opção [2] antes e depois.' -ForegroundColor Yellow
    Write-Host 'Verificando o suporte do driver (pode levar até 30 s)...' -ForegroundColor Gray
    $suporte = Get-SuporteHags
    switch ($suporte) {
        'Suportado'    { Write-Log '  - O driver de vídeo suporta HAGS.' }
        'NaoSuportado' { Write-Log '  - O driver/placa de vídeo NÃO suporta HAGS.' 'AVISO' }
        default        { Write-Log '  - Não foi possível confirmar o suporte (o Windows ignora o ajuste se não houver).' 'AVISO' }
    }
    if ($atual -eq 2) {
        if (Confirm-Acao 'Desligar o HAGS? (exige reiniciar)' $false) {
            Set-Reg $chave 'HwSchMode' 1 -Ajuste 'JOG-AV-HAGS'
            $null = Save-Backup
            Write-Log '  + HAGS desligado (vale após reiniciar)' 'OK'
        }
    } else {
        if ($suporte -eq 'NaoSuportado') { return }
        if (Confirm-Acao 'Ligar o HAGS? (exige reiniciar)' $false) {
            Set-Reg $chave 'HwSchMode' 2 -Ajuste 'JOG-AV-HAGS'
            $null = Save-Backup
            Write-Log '  + HAGS ligado (vale após reiniciar). Meça o FPS de novo para confirmar o efeito.' 'OK'
        }
    }
}

# ---------------------------------------------------------------------------
# Perfil multimídia (MMCSS) — EXPERIMENTAL, desligado por padrão
# ---------------------------------------------------------------------------
$Script:ChaveMultimidia = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'

# Ajustes que versões anteriores do kit gravavam sem perguntar e que foram retirados.
# ValorKit = o que o kit gravava; Padrao = valor de fábrica do Windows 10/11.
function Get-AjustesAntigosKit {
    $mm = $Script:ChaveMultimidia
    $ramKB = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
    @(
        [pscustomobject]@{ Path = $mm; Name = 'SystemResponsiveness'; ValorKit = 10; Padrao = 20; Type = 'DWord'; Descricao = 'Reserva de CPU do agendador multimídia' }
        [pscustomobject]@{ Path = $mm; Name = 'NetworkThrottlingIndex'; ValorKit = -1; Padrao = 10; Type = 'DWord'; Descricao = 'Limite de rede durante reprodução de mídia' }
        [pscustomobject]@{ Path = "$mm\Tasks\Games"; Name = 'Priority'; ValorKit = 6; Padrao = 2; Type = 'DWord'; Descricao = 'MMCSS Games: prioridade' }
        [pscustomobject]@{ Path = "$mm\Tasks\Games"; Name = 'Scheduling Category'; ValorKit = 'High'; Padrao = 'Medium'; Type = 'String'; Descricao = 'MMCSS Games: categoria' }
        [pscustomobject]@{ Path = "$mm\Tasks\Games"; Name = 'SFIO Priority'; ValorKit = 'High'; Padrao = 'Normal'; Type = 'String'; Descricao = 'MMCSS Games: prioridade de disco' }
        [pscustomobject]@{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control'; Name = 'SvcHostSplitThresholdInKB'; ValorKit = $ramKB; Padrao = 3670016; Type = 'DWord'; Descricao = 'Agrupamento de serviços (svchost)' }
    )
}

# Itens que o técnico ativou de propósito no Avançado (não são revertidos pela revisão)
function Get-AjustesExperimentaisAtivos {
    if (-not (Test-Path $Script:ExperimentaisFile)) { return @() }
    try { @(Read-ListaJson $Script:ExperimentaisFile) } catch { @() }
}

function Save-AjustesExperimentaisAtivos([string[]]$Nomes) {
    if ($Simular) { return }
    if (@($Nomes).Count -eq 0) { Remove-Item $Script:ExperimentaisFile -Force -ErrorAction SilentlyContinue; return }
    ConvertTo-Json -InputObject @($Nomes | Sort-Object -Unique) | Set-Content -Path $Script:ExperimentaisFile -Encoding UTF8
}

# Se o PC ainda estiver com o valor que versões anteriores do kit gravavam, oferece
# voltar ao original (do backup, ou o padrão do Windows).
function Invoke-RevisaoAjustesAntigos {
    $experimentais = @(Get-AjustesExperimentaisAtivos)
    $pendentes = @(Get-AjustesAntigosKit | Where-Object {
        $atual = Get-ValorRegistroBruto $_.Path $_.Name
        $null -ne $atual -and "$atual" -eq "$($_.ValorKit)" -and $experimentais -notcontains $_.Name
    })
    if ($pendentes.Count -eq 0) {
        Write-Log '  - Agendador multimídia (MMCSS) no padrão do Windows'
        return
    }
    Write-Log '  Ajustes de versões anteriores do kit, retirados por não terem ganho comprovado:' 'AVISO'
    foreach ($p in $pendentes) {
        $original = Get-EntradaBackup 'Registry' $p.Path $p.Name
        if ($original -and -not $original.Existed) { $original = $null }
        $p | Add-Member -NotePropertyName Destino -NotePropertyValue $(if ($original) { $original.Value } else { $p.Padrao }) -Force
        Write-Log ('    - {0} ({1}): {2} -> {3}' -f $p.Descricao, $p.Name, $p.ValorKit, $p.Destino)
    }
    if (Confirm-Acao 'Voltar esses itens ao valor original do Windows?' $true) {
        foreach ($p in $pendentes) { Set-Reg $p.Path $p.Name $p.Destino $p.Type }
        Write-Log '  + Valores originais do Windows restaurados (vale após reiniciar)' 'OK'
    }
}

function Set-PerfilMultimidia {
    Write-Log '[Avançado] Perfil multimídia para jogos (MMCSS) - EXPERIMENTAL' 'TITULO'
    $mm = $Script:ChaveMultimidia
    $games = "$mm\Tasks\Games"
    $itens = @('SystemResponsiveness', 'NetworkThrottlingIndex', 'GPU Priority', 'Priority', 'Scheduling Category', 'SFIO Priority')
    Write-Host 'Valores atuais:'
    Write-Host ('  SystemResponsiveness   = {0}  (padrão 20)' -f (Get-ValorRegistroBruto $mm 'SystemResponsiveness'))
    Write-Host ('  NetworkThrottlingIndex = {0}  (padrão 10; -1 = sem limite)' -f (Get-ValorRegistroBruto $mm 'NetworkThrottlingIndex'))
    Write-Host ('  Games: Priority {0} (padrão 2), Scheduling {1} (padrão Medium), SFIO {2} (padrão Normal)' -f `
        (Get-ValorRegistroBruto $games 'Priority'), (Get-ValorRegistroBruto $games 'Scheduling Category'), (Get-ValorRegistroBruto $games 'SFIO Priority'))
    Write-Host ''
    Write-Host 'Só tem efeito em jogos que se registram no agendador multimídia do Windows (poucos fazem isso).' -ForegroundColor Yellow
    Write-Host 'Não há ganho de FPS comprovado. Use apenas para TESTE, medindo com a opção [2] antes e depois.' -ForegroundColor Yellow
    Write-Host 'NetworkThrottlingIndex sem limite pode aumentar o uso de CPU com áudio/vídeo tocando.' -ForegroundColor Yellow

    $ativos = @(Get-AjustesExperimentaisAtivos)
    if ($ativos -contains 'SystemResponsiveness') {
        if (Confirm-Acao 'O perfil experimental está ativo. Voltar ao padrão do Windows?' $false) {
            # Volta ao valor do backup (original do cliente) ou ao padrão de fábrica
            foreach ($p in @(Get-AjustesAntigosKit | Where-Object { $itens -contains $_.Name })) {
                $original = Get-EntradaBackup 'Registry' $p.Path $p.Name
                if ($original -and -not $original.Existed) { $original = $null }
                $destino = if ($original) { $original.Value } else { $p.Padrao }
                Set-Reg $p.Path $p.Name $destino $p.Type
            }
            Save-AjustesExperimentaisAtivos @($ativos | Where-Object { $itens -notcontains $_ })
            $null = Save-Backup
            Write-Log '  + Agendador multimídia de volta ao padrão (vale após reiniciar)' 'OK'
        }
        return
    }
    [void](Show-PreviaAjustes 'JOG-AV-MMCSS')
    if (Confirm-Acao 'Aplicar o perfil EXPERIMENTAL (pode ser desfeito aqui ou no [R])?' $false) {
        Set-Reg $mm 'SystemResponsiveness' 10 -Ajuste 'JOG-AV-MMCSS'
        Set-Reg $mm 'NetworkThrottlingIndex' 0xffffffff -Ajuste 'JOG-AV-MMCSS'
        Set-Reg $games 'GPU Priority' 8 -Ajuste 'JOG-AV-MMCSS'
        Set-Reg $games 'Priority' 6 -Ajuste 'JOG-AV-MMCSS'
        Set-Reg $games 'Scheduling Category' 'High' 'String' -Ajuste 'JOG-AV-MMCSS'
        Set-Reg $games 'SFIO Priority' 'High' 'String' -Ajuste 'JOG-AV-MMCSS'
        Save-AjustesExperimentaisAtivos @($ativos + $itens)
        $null = Save-Backup
        Write-Log '  + Perfil multimídia experimental aplicado (vale após reiniciar). Meça o FPS para comparar.' 'OK'
    }
}

function Show-MenuAvancado {
    do {
        Write-Host ''
        Write-Host '  AVANÇADO: ganhos pequenos ou dependentes do hardware; meça antes e depois.' -ForegroundColor Yellow
        Write-Host '  Nada é aplicado sem confirmação e tudo entra no [R] Restaurar.' -ForegroundColor Yellow
        Write-Host '  [1] Modo MSI da placa de vídeo'
        Write-Host '  [2] Prioridade para o programa em primeiro plano (Win32PrioritySeparation)'
        Write-Host '  [3] Resolução de timer global (Windows 11)'
        Write-Host '  [4] Desligar o Power Throttling'
        Write-Host '  [5] Agendamento de GPU por hardware (HAGS): ligar/desligar'
        Write-Host '  [6] Perfil multimídia para jogos (MMCSS) - EXPERIMENTAL'
        Write-Host '  [0] Voltar'
        $o = (Read-Host 'Opção').Trim()
        switch ($o) {
            '1' { Set-ModoMsi }
            '2' { Set-PrioridadePrimeiroPlano }
            '3' { Set-TimerGlobal }
            '4' { Set-SemPowerThrottling }
            '5' { Set-AgendamentoGpu }
            '6' { Set-PerfilMultimidia }
            '0' { }
            default { Write-Host 'Opção inválida.' -ForegroundColor Red }
        }
    } while ($o -ne '0')
}

# ---------------------------------------------------------------------------
# [R] Restaurar
# ---------------------------------------------------------------------------
# Sem parâmetros restaura tudo; -Categoria ou -Grupo restauram só parte (menu [R])
function Invoke-Restaurar([string]$Categoria, [string]$Grupo) {
    Write-Log '[Restaurar] Revertendo as otimizações para jogos' 'TITULO'
    if (-not (Test-Path $Script:BackupFile)) { Write-Log 'Nenhum backup encontrado.' 'AVISO'; return }
    # Desfaz UMA entrada; qualquer problema lança erro e o item conta como falha
    $restaurar = {
        param($e)
        switch ($e.Kind) {
            { $_ -in 'Registry', 'RegKeyCriada' } { [void](Restore-EntradaRegistro $e) }
            'PowerPlan' {
                & powercfg.exe /setactive $e.Value | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg terminou com o código $LASTEXITCODE" }
            }
            'MMAgent' {
                if ($e.Value) { Enable-MMAgent -MemoryCompression -ErrorAction Stop }
                else { Disable-MMAgent -MemoryCompression -ErrorAction Stop }
            }
            'PageFile' {
                Get-CimInstance Win32_ComputerSystem |
                    Set-CimInstance -Property @{ AutomaticManagedPagefile = [bool]$e.Value } -ErrorAction Stop
            }
            'DefenderExclusion' { Remove-MpPreference -ExclusionPath $e.Value -ErrorAction Stop }
            'ScheduledTask' {
                Remove-ModoAutomatico
                if (-not $Simular -and (Get-TarefaAutomatica)) { throw 'a tarefa agendada do modo automático continua instalada' }
            }
            default { throw "tipo de item desconhecido: $($e.Kind)" }
        }
    }
    $r = Invoke-RestauracaoBackup -Restaurar $restaurar -Prefixo 'backup-jogos-restaurado' -Categoria $Categoria -Grupo $Grupo
    $Script:UltimaRestauracao = $r
    if ($r.Completo) {
        if (-not ($Categoria -or $Grupo)) {
            # Os ajustes experimentais voltaram ao original junto com o backup
            Remove-Item $Script:ExperimentaisFile -Force -ErrorAction SilentlyContinue
            Write-Log "Restaurado ($($r.Total) itens). Reinicie o computador." 'OK'
        } elseif (-not @(Get-EntradasBackup | Where-Object { $_.Ajuste -eq 'JOG-AV-MMCSS' }).Count) {
            # O perfil MMCSS experimental saiu do backup: deixa de constar como ativo
            $mmcss = 'SystemResponsiveness', 'NetworkThrottlingIndex', 'GPU Priority', 'Priority', 'Scheduling Category', 'SFIO Priority'
            Save-AjustesExperimentaisAtivos @(Get-AjustesExperimentaisAtivos | Where-Object { $mmcss -notcontains $_ })
        }
    }
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------
Restore-SessaoPendente

if ($Restaurar) {
    # Sem -Grupo/-Categoria restaura tudo; com eles, só a parte escolhida (aba Alterações do AG Vexa)
    $filtro = @{}
    if ($Grupo) { $filtro.Grupo = $Grupo }
    if ($Categoria) { $filtro.Categoria = $Categoria }
    $Script:UltimaRestauracao = $null
    Invoke-Restaurar @filtro
    Write-Host ''
    Write-Host "Log: $Script:LogFile" -ForegroundColor DarkGray
    if ($Script:UltimaRestauracao -and -not $Script:UltimaRestauracao.Completo) { exit 1 }
    exit
}

if ($Monitor) {
    Start-MonitorJogos
    exit
}

if ($SessaoJogo) {
    Start-SessaoJogo $SessaoJogo $PrioridadeAlta.IsPresent
    Write-Host ''
    Write-Host "Log: $Script:LogFile" -ForegroundColor DarkGray
    Read-Host 'Pressione ENTER para fechar' | Out-Null
    exit
}

$ramMenu = Get-RamGB
do {
    Clear-Host
    $placas = (Get-PlacasVideo | ForEach-Object { $_.Name }) -join ' + '
    $cpu = (@(Get-CimInstance Win32_Processor)[0].Name).Trim()
    Write-Host '=================================================================' -ForegroundColor Cyan
    Write-Host '                  OTIMIZAÇÃO PARA JOGOS' -ForegroundColor Cyan
    Write-Host '=================================================================' -ForegroundColor Cyan
    Write-Host " CPU: $cpu"
    Write-Host " GPU: $placas"
    Write-Host " RAM: $ramMenu GB"
    if ($Simular) { Write-Host ' MODO SIMULAÇÃO: nenhuma alteração será feita.' -ForegroundColor Yellow }
    $sessao = Get-SessaoAtiva
    if ($sessao) { Write-Host " SESSÃO DE JOGO ATIVA: $($sessao.Jogo)" -ForegroundColor Green }
    Write-Host '-----------------------------------------------------------------' -ForegroundColor Cyan
    Write-Host '  Passo a passo: 1 -> 2 e M (antes) -> 3 -> 9 -> reiniciar -> 2 e M (depois)' -ForegroundColor Gray
    Write-Host ''
    Write-Host '  [1] Verificação do PC gamer (o que está limitando o FPS)' -ForegroundColor Green
    Write-Host '  [2] Medir FPS de um jogo (contador ao vivo na tela)'
    Write-Host '  [3] Aplicar otimizações para jogos (inclui perfil pela RAM)'
    Write-Host '  [4] Modo Sessão de Jogo (enquanto joga; desfaz sozinho)'
    Write-Host '  [5] Prioridade de CPU permanente para um jogo'
    Write-Host '  [6] Forçar um jogo a usar a placa de vídeo dedicada'
    Write-Host '  [7] Ver histórico de FPS (antes x depois)'
    Write-Host '  [8] Avançado (modo MSI, timer, HAGS, MMCSS...)'
    $textoAuto = if (Get-TarefaAutomatica) { 'ativado' } else { 'desativado' }
    Write-Host "  [9] Modo automático da sessão de jogo ($textoAuto)"
    Write-Host '  [M] Medir o sistema em repouso (RAM, CPU, GPU, boot: antes x depois)'
    Write-Host '  [H] Ver o hardware detectado (VRAM, driver, CPU híbrida, MPO...)'
    Write-Host '  [R] Restaurar configurações originais' -ForegroundColor Yellow
    Write-Host '  [0] Sair'
    Write-Host '-----------------------------------------------------------------' -ForegroundColor Cyan
    $opcao = (Read-Host 'Escolha uma opção').Trim().ToUpper()
    switch ($opcao) {
        '1' { Invoke-Verificacao }
        '2' { Measure-Fps }
        '3' { Invoke-OtimizacoesJogo }
        '4' { Invoke-SessaoJogo }
        '5' { Set-PrioridadeJogo }
        '6' { Set-GpuDedicada }
        '7' { Show-Historico }
        '8' { Show-MenuAvancado }
        '9' { Show-MenuAutomatico }
        'M' { Invoke-MenuMedicao }
        'H' { Show-PerfilHardware (Get-PerfilHardware) }
        'R' {
            # Tudo, por categoria, por item ou ver o diário de alterações
            $escolha = Select-FiltroRestauracao
            if ($null -ne $escolha) { Invoke-Restaurar @escolha }
        }
        '0' { break }
        default { Write-Host 'Opção inválida.' -ForegroundColor Red }
    }
    if ($opcao -ne '0') {
        Write-Host ''
        Write-Host "Log: $Script:LogFile" -ForegroundColor DarkGray
        Read-Host 'Pressione ENTER para voltar ao menu' | Out-Null
    }
} while ($opcao -ne '0')
