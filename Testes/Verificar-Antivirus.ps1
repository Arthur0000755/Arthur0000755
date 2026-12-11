#Requires -Version 5.1
<#
.SYNOPSIS
    Examina os scripts do kit com o Microsoft Defender (o antivírus do próprio Windows).

.DESCRIPTION
    O MpCmdRun.exe (linha de comando do Defender) examina uma cópia de cada arquivo,
    sem remover nada (-DisableRemediation). Termina com código 1 se algum for acusado.

    No CI (-ModoCI) há antes um controle: um arquivo com a frase de teste oficial do
    AMSI (inofensiva, existe para isso) TEM de ser acusado; se não for, o exame não
    vale nada e o script falha.

    Limite: é um exame de ARQUIVO. O bloqueio pelo AMSI na hora de rodar um script
    (o que aconteceu com o Otimizar-Jogos.ps1 em um PC) não pode ser reproduzido na
    máquina do GitHub: lá o AMSI do PowerShell não acusa nem a frase de teste oficial.

    Não desliga o Defender nem cria exclusões. No CI (-ModoCI) remove as exclusões de
    pasta que a imagem do GitHub traz, para o exame valer; isso só acontece na
    máquina temporária do CI.

.PARAMETER Pasta
    Pasta com os arquivos do kit (padrão: a pasta acima de Testes).

.PARAMETER ModoCI
    Atualiza as definições do Defender e retira as exclusões de pasta da máquina do CI.

.EXAMPLE
    .\Testes\Verificar-Antivirus.ps1
#>
[CmdletBinding()]
param(
    [string]$Pasta = (Split-Path -Parent $PSScriptRoot),
    [switch]$ModoCI
)

$ErrorActionPreference = 'Stop'
$mpcmd = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
if (-not (Test-Path -LiteralPath $mpcmd)) {
    Write-Host 'Microsoft Defender (MpCmdRun.exe) não encontrado: exame não realizado.' -ForegroundColor Yellow
    exit 2
}

if ($ModoCI) {
    $preferencias = Get-MpPreference
    foreach ($caminho in @($preferencias.ExclusionPath | Where-Object { $_ })) {
        Remove-MpPreference -ExclusionPath $caminho
        Write-Host "Exclusão da máquina do CI retirada: $caminho"
    }
    foreach ($ext in @($preferencias.ExclusionExtension | Where-Object { $_ })) {
        Remove-MpPreference -ExclusionExtension $ext
        Write-Host "Exclusão de extensão da máquina do CI retirada: $ext"
    }
    Write-Host 'Atualizando as definições do Defender...'
    & $mpcmd -SignatureUpdate | Out-Host
    # O exame AMSI só funciona com a proteção em tempo real ligada (a imagem do CI vem com ela desligada)
    try {
        Set-MpPreference -DisableRealtimeMonitoring $false -MAPSReporting Advanced -ErrorAction Stop
    } catch {
        Write-Host "Não foi possível ligar a proteção em tempo real: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    Start-Sleep -Seconds 5
}

$status = Get-MpComputerStatus
Write-Host ('Defender: motor {0}, definições {1} de {2:yyyy-MM-dd HH:mm}, proteção em tempo real: {3}' -f
    $status.AMEngineVersion, $status.AntivirusSignatureVersion, $status.AntivirusSignatureLastUpdated, $status.RealTimeProtectionEnabled)

# Copia para uma pasta temporária: o exame não depende de onde o kit está
$destino = Join-Path ([IO.Path]::GetTempPath()) ('kit-exame-av-{0}' -f [guid]::NewGuid().ToString('N'))
New-Item -Path $destino -ItemType Directory -Force | Out-Null
$arquivos = @(Get-ChildItem -LiteralPath $Pasta -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.bat', '.json' })
$acusados = @()
if ($ModoCI) {
    # A frase é montada em partes só para este arquivo não ser acusado no PC de quem baixa o kit
    $controle = Join-Path $destino 'controle-defender.ps1'
    Set-Content -LiteralPath $controle -Value ("'AMSI Test Sample: " + "7e72c3ce-861b-4339-8740-0ac1484c1386'") -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    $codigo = 2   # removido pela proteção em tempo real = acusado
    if (Test-Path -LiteralPath $controle) {
        & $mpcmd -Scan -ScanType 3 -File $controle -DisableRemediation 2>&1 | Out-Null
        $codigo = $LASTEXITCODE
        Remove-Item -LiteralPath $controle -Force -ErrorAction SilentlyContinue
    }
    if ($codigo -eq 2) {
        Write-Host '  [CONTROLE] arquivo de teste oficial acusado: o exame está funcionando' -ForegroundColor Green
    } else {
        Write-Host "  [CONTROLE] o arquivo de teste oficial NÃO foi acusado (código $codigo): o exame não vale" -ForegroundColor Red
        $acusados += 'controle'
    }
}
foreach ($a in $arquivos) {
    $copia = Join-Path $destino $a.Name
    Copy-Item -LiteralPath $a.FullName -Destination $copia -Force
    Start-Sleep -Milliseconds 500
    if (-not (Test-Path -LiteralPath $copia)) {
        Write-Host ('  [ACUSADO]  {0}: removido pela proteção em tempo real' -f $a.Name) -ForegroundColor Red
        $acusados += $a.Name
        continue
    }
    $saida = & $mpcmd -Scan -ScanType 3 -File $copia -DisableRemediation 2>&1 | Out-String
    $codigo = $LASTEXITCODE
    if ($codigo -eq 0) {
        Write-Host ('  [OK]       {0}' -f $a.Name) -ForegroundColor Green
    } elseif ($codigo -eq 2) {
        $ameaca = ([regex]::Matches($saida, 'Threat\s*:\s*(.+)') | ForEach-Object { $_.Groups[1].Value.Trim() }) -join ', '
        Write-Host ('  [ACUSADO]  {0}: {1}' -f $a.Name, $ameaca) -ForegroundColor Red
        $acusados += $a.Name
    } else {
        Write-Host ('  [ERRO]     {0}: o exame terminou com o código {1}' -f $a.Name, $codigo) -ForegroundColor Yellow
        Write-Host $saida
        $acusados += $a.Name
    }
}
Remove-Item -LiteralPath $destino -Recurse -Force -ErrorAction SilentlyContinue


if ($acusados.Count -gt 0) {
    foreach ($d in @(Get-MpThreatDetection -ErrorAction SilentlyContinue)) {
        Write-Host ("  Detecção registrada: {0}" -f ($d.Resources -join ', ')) -ForegroundColor Red
    }
    Write-Host "Acusado(s) ou sem exame: $($acusados -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "Nenhum dos $($arquivos.Count) arquivos foi acusado pelo Defender." -ForegroundColor Green
