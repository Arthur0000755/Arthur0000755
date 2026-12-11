#Requires -Version 5.1
<#
.SYNOPSIS
    Examina os scripts do kit com o Microsoft Defender (o antivírus do próprio Windows).

.DESCRIPTION
    Usa o MpCmdRun.exe, a ferramenta de linha de comando do Defender, para examinar
    cada arquivo do kit, sem remover nada (-DisableRemediation). Mostra o resultado
    de cada arquivo e termina com código 1 se algum for acusado.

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

if ($acusados.Count -gt 0) {
    Write-Host "Acusado(s) ou sem exame: $($acusados -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "Nenhum dos $($arquivos.Count) arquivos foi acusado pelo Defender." -ForegroundColor Green
