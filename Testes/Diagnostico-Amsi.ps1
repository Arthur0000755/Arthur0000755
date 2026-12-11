# Diagnóstico temporário do exame AMSI no runner (será removido antes do PR)
$s = Get-MpComputerStatus
$s | Select-Object AMRunningMode, AMServiceEnabled, AntivirusEnabled, RealTimeProtectionEnabled, BehaviorMonitorEnabled, IoavProtectionEnabled, OnAccessProtectionEnabled, IsTamperProtected | Format-List | Out-Host
$frase = 'AMSI Test Sample: ' + '7e72c3ce-861b-4339-8740-0ac1484c1386'
function Testar($nome, [scriptblock]$b) {
    try { & $b | Out-Null; Write-Host "$nome : NÃO acusado" } catch { Write-Host "$nome : $($_.FullyQualifiedErrorId) | $($_.Exception.Message)" }
}
Testar 'A ScriptBlock.Create + função' { & ([ScriptBlock]::Create("function Test-Controle {`n'$frase'`n}")) }
Testar 'B Invoke-Expression' { Invoke-Expression "'$frase'" }
Testar 'C ScriptBlock.Create + invoke direto' { & ([ScriptBlock]::Create("'$frase'")) }
$enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("'$frase'"))
Write-Host ('D powershell -EncodedCommand: ' + ((& powershell.exe -NoProfile -EncodedCommand $enc 2>&1) -join ' | '))
$arq = Join-Path $env:RUNNER_TEMP 'controle.ps1'
Set-Content -LiteralPath $arq -Value "'$frase'"
Write-Host ('E powershell -File: ' + ((& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $arq 2>&1) -join ' | '))
Start-Sleep 3
Write-Host "E arquivo ainda existe: $(Test-Path $arq)"
Get-MpThreatDetection -ErrorAction SilentlyContinue | Format-List ThreatID, Resources, ProcessName | Out-Host
