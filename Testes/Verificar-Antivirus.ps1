#Requires -Version 5.1
<#
.SYNOPSIS
    Examina os scripts do kit com o Microsoft Defender (o antivírus do próprio Windows).

.DESCRIPTION
    Dois exames:
      1. Arquivo: o MpCmdRun.exe (linha de comando do Defender) examina cada arquivo,
         sem remover nada (-DisableRemediation).
      2. AMSI: o mesmo exame que o PowerShell faz antes de rodar um script (foi ele que
         bloqueou o Otimizar-Jogos.ps1). O código de cada script é só COMPILADO dentro
         de uma função que nunca é chamada: nada do kit é executado.
    Termina com código 1 se algum arquivo for acusado.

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
foreach ($a in $arquivos) {
    $copia = Join-Path $destino $a.Name
    Copy-Item -LiteralPath $a.FullName -Destination $copia -Force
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

# Exame AMSI: compila cada script num processo separado, dentro de uma função que não é chamada
$status = Get-MpComputerStatus
if (-not $status.RealTimeProtectionEnabled) {
    Write-Host 'Exame AMSI NÃO realizado: a proteção em tempo real está desligada nesta máquina.' -ForegroundColor Yellow
} else {
    Write-Host 'Exame AMSI (o mesmo que o PowerShell faz antes de rodar um script):'
    $compilar = {
        param($Caminho)
        $texto = [IO.File]::ReadAllText($Caminho)
        try {
            $bloco = [ScriptBlock]::Create("function Test-ConteudoKit {`n$texto`n}")
            & $bloco
            'OK'
        } catch {
            if ("$($_.FullyQualifiedErrorId) $($_.Exception.Message)" -match 'MaliciousContent|antivírus|antivirus|malicious') { 'ACUSADO' }
            else { "ERRO: $($_.Exception.Message)" }
        }
    }
    # Controle: a frase de teste oficial do AMSI (inofensiva, existe para isso) TEM de ser acusada;
    # se não for, o exame AMSI desta máquina não funciona e o resultado abaixo não vale nada.
    # A frase é montada em partes só para este arquivo não ser acusado no PC de quem baixa o kit.
    $controle = & powershell.exe -NoProfile -Command {
        $frase = 'AMSI Test Sample: ' + '7e72c3ce-861b-4339-8740-0ac1484c1386'
        try { & ([ScriptBlock]::Create("function Test-Controle {`n'$frase'`n}")); 'OK' }
        catch { if ("$($_.FullyQualifiedErrorId) $($_.Exception.Message)" -match 'MaliciousContent|antivírus|antivirus|malicious') { 'ACUSADO' } else { "ERRO: $($_.Exception.Message)" } }
    } | Select-Object -Last 1
    if ($controle -eq 'ACUSADO') {
        Write-Host '  [CONTROLE] frase de teste do AMSI acusada: o exame AMSI está funcionando' -ForegroundColor Green
    } else {
        Write-Host "  [CONTROLE] a frase de teste do AMSI NÃO foi acusada ($controle): o exame AMSI não está funcionando" -ForegroundColor Red
        $acusados += 'controle do AMSI'
    }
    foreach ($a in @($arquivos | Where-Object { $_.Extension -in '.ps1', '.psm1' })) {
        $resultado = (& powershell.exe -NoProfile -Command $compilar -args $a.FullName | Select-Object -Last 1)
        if ($resultado -eq 'OK') {
            Write-Host ('  [OK]       {0}' -f $a.Name) -ForegroundColor Green
        } elseif ($resultado -eq 'ACUSADO') {
            Write-Host ('  [ACUSADO]  {0}: bloqueado pelo AMSI' -f $a.Name) -ForegroundColor Red
            $acusados += $a.Name
        } else {
            Write-Host ('  [ERRO]     {0}: {1}' -f $a.Name, $resultado) -ForegroundColor Yellow
            $acusados += $a.Name
        }
    }
    $deteccoes = @(Get-MpThreatDetection -ErrorAction SilentlyContinue)
    foreach ($d in $deteccoes) {
        $nome = (Get-MpThreat -ThreatID $d.ThreatID -ErrorAction SilentlyContinue).ThreatName
        Write-Host ("  Detecção registrada: {0} em {1}" -f $nome, ($d.Resources -join ', ')) -ForegroundColor Red
    }
}

if ($acusados.Count -gt 0) {
    Write-Host "Acusado(s) ou sem exame: $($acusados -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "Nenhum dos $($arquivos.Count) arquivos foi acusado pelo Defender." -ForegroundColor Green
