#Requires -Version 5.1
<#
.SYNOPSIS
    Grava num arquivo JSON o estado das otimizações do kit, para o programa AG Vexa.

.DESCRIPTION
    SÓ LÊ o sistema e os arquivos do kit; não altera nada (nem o backup, nem o diário,
    nem o registro). O arquivo gerado tem:
      - a prévia dos ajustes da otimização recomendada do Windows (valor atual, novo e
        situação de cada item);
      - o backup de cada otimizador, agrupado por ajuste, para a restauração individual;
      - as últimas linhas do diário de alterações.
    Não precisa de administrador.

.PARAMETER Saida
    Arquivo JSON a gravar.

.PARAMETER DataDir
    Pasta de dados do kit (padrão: %ProgramData%\OtimizadorWindows).

.EXAMPLE
    .\Estado-Kit.ps1 -Saida "$env:TEMP\estado-kit.json"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Saida,
    [string]$DataDir = (Join-Path $env:ProgramData 'OtimizadorWindows')
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { Write-Host 'Este script só funciona no Windows.' -ForegroundColor Red; exit 1 }

# Ajustes do catálogo aplicados pela otimização recomendada do Otimizar-Windows.ps1
# (Invoke-Recomendado). Um teste confere que esta lista acompanha o script.
$Script:IdsRecomendado = @(
    'WIN-PRIV-TELEMETRIA', 'WIN-PRIV-PUBLICIDADE', 'WIN-PRIV-ATIVIDADES', 'WIN-PRIV-RELATORIO-ERROS', 'WIN-PRIV-RECALL',
    'WIN-REC-WIDGETS', 'WIN-REC-COPILOT', 'WIN-REC-BUSCA-WEB', 'WIN-REC-SUGESTOES', 'WIN-REC-EDGE-SEGUNDO-PLANO',
    'WIN-SEG-APPS-SEGUNDO-PLANO', 'WIN-VIS-EFEITOS', 'WIN-DES-ATRASO-INICIALIZACAO', 'WIN-DES-GAMEDVR',
    'WIN-DISCO-ENTREGA-OTIMIZADA', 'WIN-DISCO-PREFETCH-HD'
)
$Script:ObservacoesPrevia = @{ 'WIN-DISCO-PREFETCH-HD' = 'Só é aplicado se o disco do sistema for HD mecânico.' }

try {
    $moduloComum = Join-Path $PSScriptRoot 'KitComum.psm1'
    if (-not (Test-Path -LiteralPath $moduloComum)) { throw "KitComum.psm1 não encontrado em $PSScriptRoot" }
    Import-Module $moduloComum -Force -DisableNameChecking
    # Modo simulação: o módulo não grava backup nem diário
    Initialize-KitComum -DataDir $DataDir -BackupFile (Join-Path $DataDir 'backup.json') `
        -LogFile (Join-Path ([IO.Path]::GetTempPath()) 'estado-kit.log') -Simular -NaoInterativo
    $estado = Get-EstadoKit -IdsPrevia $Script:IdsRecomendado -Observacoes $Script:ObservacoesPrevia
    $pasta = Split-Path -Parent ([IO.Path]::GetFullPath($Saida))
    if (-not (Test-Path -LiteralPath $pasta)) { New-Item -Path $pasta -ItemType Directory -Force | Out-Null }
    Write-ArquivoSeguro $Saida (ConvertTo-Json -InputObject $estado -Depth 8)
    $grupos = 0
    foreach ($s in $estado.Scripts) { $grupos += @($s.Grupos).Count }
    Write-Host ('Estado gravado em {0}: {1} itens na prévia, {2} ajustes no backup, {3} linhas do diário.' -f
        $Saida, @($estado.Previa).Count, $grupos, @($estado.Diario).Count) -ForegroundColor Green
    exit 0
} catch {
    Write-Host "Não foi possível gerar o estado do kit: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
