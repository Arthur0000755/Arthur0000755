#Requires -Version 5.1
<#
.SYNOPSIS
    Roda os testes automáticos do kit AG Vexa (Pester 5 + PSScriptAnalyzer).

.DESCRIPTION
    Não executa nenhum script do kit e não altera o sistema: os testes leem o código
    e usam só uma chave de teste em HKCU:\Software\AGVexaTestes, apagada no fim.
    Não precisa de administrador.

    Primeira vez no PC (instala as ferramentas para o usuário atual):
        Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser -Force -SkipPublisherCheck
        Install-Module PSScriptAnalyzer -Scope CurrentUser -Force

.PARAMETER Conformidade
    Roda só os testes das regras do projeto (tag Conformidade). Sem este
    parâmetro, todos os testes rodam, inclusive os de conformidade.

.PARAMETER SemAnalisador
    Não roda o PSScriptAnalyzer.

.PARAMETER PastaResultados
    Onde gravar os resultados (XML do Pester e relatório do analisador).

.EXAMPLE
    .\Testes\Executar-Testes.ps1
    .\Testes\Executar-Testes.ps1 -Conformidade
#>
[CmdletBinding()]
param(
    [switch]$Conformidade,
    [switch]$SemAnalisador,
    [string]$PastaResultados = (Join-Path $PSScriptRoot 'Resultados')
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
New-Item -Path $PastaResultados -ItemType Directory -Force | Out-Null

Write-Host ("PowerShell {0} ({1}) em {2}" -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition,
    [Environment]::OSVersion.VersionString) -ForegroundColor Cyan

$pester = Get-Module -ListAvailable Pester | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester -or $pester.Version -lt [version]'5.5.0') {
    Write-Host 'Pester 5.5+ não encontrado. Instale com:' -ForegroundColor Red
    Write-Host '  Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser -Force -SkipPublisherCheck'
    exit 2
}
Import-Module Pester -MinimumVersion 5.5.0

$falhou = $false

# ---------------------------------------------------------------------------
# Pester
# ---------------------------------------------------------------------------
$config = New-PesterConfiguration
$config.Run.Path = $PSScriptRoot
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
$config.TestResult.Enabled = $true
$config.TestResult.OutputFormat = 'NUnitXml'
if ($Conformidade) {
    $config.Filter.Tag = 'Conformidade'
    $config.TestResult.OutputPath = Join-Path $PastaResultados 'conformidade.xml'
} else {
    $config.TestResult.OutputPath = Join-Path $PastaResultados 'testes.xml'
}
$resultado = Invoke-Pester -Configuration $config
if ($resultado.FailedCount -gt 0 -or $resultado.Result -ne 'Passed') { $falhou = $true }

# ---------------------------------------------------------------------------
# PSScriptAnalyzer (não roda no modo -Conformidade)
# ---------------------------------------------------------------------------
if (-not $SemAnalisador -and -not $Conformidade) {
    if (-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
        Write-Host 'PSScriptAnalyzer não encontrado (Install-Module PSScriptAnalyzer -Scope CurrentUser).' -ForegroundColor Yellow
        $falhou = $true
    } else {
        Write-Host ''
        Write-Host '== PSScriptAnalyzer ==' -ForegroundColor Cyan
        $config = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
        $achados = @(Get-ChildItem -Path $raiz -File | Where-Object { $_.Extension -in '.ps1', '.psm1' } | ForEach-Object {
            Invoke-ScriptAnalyzer -Path $_.FullName -Settings $config
        })
        $achados | Select-Object ScriptName, Line, Severity, RuleName, Message |
            Export-Csv -Path (Join-Path $PastaResultados 'analisador.csv') -NoTypeInformation -Encoding UTF8

        $achados | Group-Object RuleName | Sort-Object Count -Descending |
            ForEach-Object { Write-Host ('  {0,4}  {1}' -f $_.Count, $_.Name) }
        $erros = @($achados | Where-Object Severity -eq 'Error')
        Write-Host ('Total: {0} achado(s), {1} erro(s).' -f $achados.Count, $erros.Count)
        foreach ($e in $erros) {
            Write-Host ('  ERRO {0}:{1} [{2}] {3}' -f $e.ScriptName, $e.Line, $e.RuleName, $e.Message) -ForegroundColor Red
        }
        if ($erros.Count -gt 0) { $falhou = $true }
    }
}

if ($falhou) {
    Write-Host 'RESULTADO: FALHOU' -ForegroundColor Red
    exit 1
}
Write-Host 'RESULTADO: OK' -ForegroundColor Green
exit 0
