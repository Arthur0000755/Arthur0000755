#Requires -Version 5.1
# E2: módulo comum KitComum.psm1 (log, backup e registro). Usa uma chave de teste em
# HKCU:\Software\AGVexaTestes e arquivos no TestDrive; nunca toca no sistema.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    Import-Module (Join-Path (Get-RaizKit) 'KitComum.psm1') -Force -DisableNameChecking
    $script:RaizTeste = 'HKCU:\Software\AGVexaTestes'

    function New-ChaveTeste {
        $caminho = Join-Path $script:RaizTeste ([guid]::NewGuid().ToString('N'))
        New-Item -Path $caminho -Force | Out-Null
        $caminho
    }

    function Initialize-Teste([switch]$Simular, [string]$BackupFile) {
        $script:DataDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:DataDir -ItemType Directory -Force | Out-Null
        $script:BackupFile = if ($BackupFile) { $BackupFile } else { Join-Path $script:DataDir 'backup.json' }
        $script:LogFile = Join-Path $script:DataDir 'log.txt'
        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile `
            -Simular:$Simular -NaoInterativo
    }

    function Get-Valor([string]$Chave, [string]$Nome) {
        (Get-Item $Chave).GetValue($Nome, $null, 'DoNotExpandEnvironmentNames')
    }
}

AfterAll {
    Remove-Item -Path 'HKCU:\Software\AGVexaTestes' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'KitComum: validações do Set-Reg' -Tag 'Windows' {
    BeforeEach {
        Initialize-Teste
        $chave = New-ChaveTeste
    }

    It 'não altera quando o build do Windows é mais antigo que o exigido' {
        Mock Get-BuildWindows -ModuleName KitComum { 19045 }
        Set-Reg $chave 'SoWin11' 1 -BuildMinimo 22000 -PassThru | Should -BeFalse
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'SoWin11'
        Test-Path $script:BackupFile | Should -BeFalse
    }

    It 'altera quando o build é compatível' {
        Mock Get-BuildWindows -ModuleName KitComum { 22631 }
        Set-Reg $chave 'SoWin11' 1 -BuildMinimo 22000 -PassThru | Should -BeTrue
        Get-Valor $chave 'SoWin11' | Should -Be 1
    }

    It 'com -ExigirChave, não cria uma chave que não existe' {
        $inexistente = Join-Path $chave 'NaoExiste'
        Set-Reg $inexistente 'Valor' 1 -ExigirChave -PassThru | Should -BeFalse
        Test-Path $inexistente | Should -BeFalse
        @(Get-EntradasBackup).Count | Should -Be 0
    }

    It 'recusa trocar o tipo do valor (String -> DWord)' {
        New-ItemProperty -Path $chave -Name 'Texto' -Value 'abc' -PropertyType String | Out-Null
        Set-Reg $chave 'Texto' 1 'DWord' -PassThru | Should -BeFalse
        Get-Valor $chave 'Texto' | Should -Be 'abc'
        (Get-Item $chave).GetValueKind('Texto') | Should -Be 'String'
        @(Get-EntradasBackup).Count | Should -Be 0
    }

    It 'não regrava nem guarda backup quando o valor já é o desejado' {
        New-ItemProperty -Path $chave -Name 'Igual' -Value 3 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Igual' 3 -PassThru | Should -BeTrue
        @(Get-EntradasBackup).Count | Should -Be 0
        Test-Path $script:BackupFile | Should -BeFalse
    }

    It 'recusa valor que não cabe em DWORD' {
        Set-Reg $chave 'Grande' 5000000000 -PassThru | Should -BeFalse
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Grande'
    }

    It 'grava 4294967295 como DWORD 0xFFFFFFFF' {
        Set-Reg $chave 'Maximo' 4294967295 -PassThru | Should -BeTrue
        (Get-Item $chave).GetValueKind('Maximo') | Should -Be 'DWord'
        Get-Valor $chave 'Maximo' | Should -Be ([int]-1)
    }

    It 'recusa caminho fora de HKLM/HKCU' {
        Set-Reg 'HKU:\Teste' 'Valor' 1 -PassThru | Should -BeFalse
    }

    It 'no modo simulação não grava nada (nem o backup)' {
        Initialize-Teste -Simular
        Set-Reg $chave 'Simulado' 1 -PassThru | Should -BeTrue
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Simulado'
        @(Get-EntradasBackup).Count | Should -Be 0
        Test-Path $script:BackupFile | Should -BeFalse
    }
}

Describe 'KitComum: backup antes de alterar' -Tag 'Windows' {
    BeforeEach {
        Initialize-Teste
        $chave = New-ChaveTeste
    }

    It 'o backup já está no disco quando a gravação no registro acontece' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 5 -PropertyType DWord | Out-Null
        Mock New-ItemProperty -ModuleName KitComum { throw 'falha simulada na gravação' }
        Set-Reg $chave 'Valor' 6 -PassThru | Should -BeFalse
        $disco = @(Read-ListaJson $script:BackupFile)
        $disco.Count | Should -Be 1
        $disco[0].Value | Should -Be 5
        Get-Valor $chave 'Valor' | Should -Be 5
    }

    It 'sem conseguir gravar o backup, BLOQUEIA a alteração e não cria a chave' {
        $arquivo = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Set-Content -Path $arquivo -Value 'isto é um arquivo, não uma pasta'
        Initialize-Teste -BackupFile (Join-Path $arquivo 'backup.json')
        New-ItemProperty -Path $chave -Name 'Valor' -Value 5 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 6 -PassThru | Should -BeFalse
        Get-Valor $chave 'Valor' | Should -Be 5
        $nova = Join-Path $chave 'Nova'
        Set-Reg $nova 'Valor' 1 -PassThru | Should -BeFalse
        Test-Path $nova | Should -BeFalse
        @(Get-EntradasBackup).Count | Should -Be 0
        Get-Content $script:LogFile -Raw | Should -Match 'BLOQUEADA'
    }

    It 'com o backup existente ilegível, não altera nada (para não perder os originais)' {
        Set-Content -Path $script:BackupFile -Value '{ isto não é json' -Encoding UTF8
        Import-Backup | Should -BeFalse
        Set-Reg $chave 'Valor' 1 -PassThru | Should -BeFalse
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Valor'
        Get-Content $script:BackupFile -Raw | Should -Match 'isto não é json'
    }

    It 'Add-Backup devolve verdadeiro e não duplica um item já guardado' {
        Add-Backup @{ Kind = 'Task'; Path = '\X\'; Name = 'Y'; Value = 'Enabled' } | Should -BeTrue
        Add-Backup @{ Kind = 'Task'; Path = '\X\'; Name = 'Y'; Value = 'Disabled' } | Should -BeTrue
        @(Get-EntradasBackup).Count | Should -Be 1
        (Get-EntradaBackup 'Task' '\X\' 'Y').Value | Should -Be 'Enabled'
    }

    It 'grava o arquivo de forma atômica (sem sobrar o temporário)' {
        Add-Backup @{ Kind = 'Task'; Path = '\X\'; Name = 'A'; Value = 'Enabled' } | Should -BeTrue
        Add-Backup @{ Kind = 'Task'; Path = '\X\'; Name = 'B'; Value = 'Enabled' } | Should -BeTrue
        Test-Path "$($script:BackupFile).tmp" | Should -BeFalse
        @(Read-ListaJson $script:BackupFile).Count | Should -Be 2
        $bytes = [System.IO.File]::ReadAllBytes($script:BackupFile)
        ($bytes[0..2] -join ',') | Should -Be '239,187,191'
    }
}

Describe 'KitComum: restauração com falha parcial' -Tag 'Windows' {
    BeforeEach {
        Initialize-Teste
        foreach ($n in 'A', 'B', 'C') {
            Add-Backup @{ Kind = 'Teste'; Path = 'item'; Name = $n; Value = "original-$n" } | Should -BeTrue
        }
        $script:HashOriginal = (Get-FileHash $script:BackupFile).Hash
        # Falha só no item B
        $script:ComFalha = { param($e) if ($e.Name -eq 'B') { throw 'falha simulada no item B' }; $script:Feitos += $e.Name }
        $script:SemFalha = { param($e) $script:Feitos += $e.Name }
        $script:Feitos = @()
    }

    It 'com 1 falha em 3 itens: restaura os outros 2, não arquiva e preserva o backup intacto' {
        $r = Invoke-RestauracaoBackup -Restaurar $script:ComFalha -Prefixo 'backup-restaurado'
        $r.Total | Should -Be 3
        $r.Restaurados | Should -Be 2
        $r.Falhas | Should -Be 1
        $r.Completo | Should -BeFalse
        ($script:Feitos | Sort-Object) -join ',' | Should -Be 'A,C'
        # Backup original no mesmo lugar, byte a byte, e nada arquivado como restaurado
        (Get-FileHash $script:BackupFile).Hash | Should -Be $script:HashOriginal
        @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-2*.json').Count | Should -Be 0
        @(Get-EntradasBackup).Count | Should -Be 3
    }

    It 'registra cada item: os restaurados e o que falhou (log e relatório)' {
        $r = Invoke-RestauracaoBackup -Restaurar $script:ComFalha -Prefixo 'backup-restaurado'
        $log = Get-Content $script:LogFile -Raw
        $log | Should -Match 'restaurado: Teste item\\A'
        $log | Should -Match 'restaurado: Teste item\\C'
        $log | Should -Match 'FALHOU: Teste item\\B - falha simulada no item B'
        $log | Should -Match 'INCOMPLETA: 2 de 3'
        $log | Should -Match 'PRESERVADO'
        $relatorio = @(Read-ListaJson $r.Relatorio)
        $relatorio.Count | Should -Be 3
        @($relatorio | Where-Object Situacao -eq 'Restaurado').Count | Should -Be 2
        ($relatorio | Where-Object Situacao -eq 'Falhou').Item | Should -Be 'Teste item\B'
    }

    It 'permite tentar de novo: quando tudo dá certo, arquiva o backup original completo' {
        [void](Invoke-RestauracaoBackup -Restaurar $script:ComFalha -Prefixo 'backup-restaurado')
        $script:Feitos = @()
        $r = Invoke-RestauracaoBackup -Restaurar $script:SemFalha -Prefixo 'backup-restaurado'
        $r.Completo | Should -BeTrue
        $r.Restaurados | Should -Be 3
        @($script:Feitos).Count | Should -Be 3
        Test-Path $script:BackupFile | Should -BeFalse
        $arquivado = @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-2*.json')
        $arquivado.Count | Should -Be 1
        (Get-FileHash $arquivado[0].FullName).Hash | Should -Be $script:HashOriginal
        @(Get-EntradasBackup).Count | Should -Be 0
    }
}

Describe 'KitComum: restauração de cada tipo de valor' -Tag 'Windows' -ForEach @(
    @{ Tipo = 'QWord'; Original = [long]5000000000; Novo = [long]1 }
    @{ Tipo = 'ExpandString'; Original = '%SystemRoot%\original'; Novo = '%SystemRoot%\novo' }
    @{ Tipo = 'MultiString'; Original = @('a', 'b'); Novo = @('c') }
    @{ Tipo = 'Binary'; Original = [byte[]](1, 2, 3); Novo = [byte[]](9) }
) {
    BeforeEach {
        Initialize-Teste
        $chave = New-ChaveTeste
    }

    It '<Tipo>: guarda o original, altera e restaura depois de reabrir o backup' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value $Original -PropertyType $Tipo | Out-Null
        Set-Reg $chave 'Valor' $Novo $Tipo -PassThru | Should -BeTrue
        (@(Get-Valor $chave 'Valor') -join ',') | Should -Be (@($Novo) -join ',')

        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo
        Import-Backup | Should -BeTrue
        Restore-EntradaRegistro (Get-EntradaBackup 'Registry' $chave 'Valor') | Should -BeTrue
        (Get-Item $chave).GetValueKind('Valor') | Should -Be $Tipo
        (@(Get-Valor $chave 'Valor') -join ',') | Should -Be (@($Original) -join ',')
    }
}

Describe 'KitComum: log, confirmação e JSON' {
    BeforeEach { Initialize-Teste }

    It 'Write-Log grava no arquivo de log com o nível' {
        Write-Log 'mensagem de teste' 'OK' 6>$null
        Get-Content $script:LogFile -Raw | Should -Match '\[OK\] mensagem de teste'
    }

    It 'Set-ArquivoLog troca o arquivo de log' {
        $outro = Join-Path $script:DataDir 'outro.txt'
        Set-ArquivoLog $outro
        Write-Log 'no outro' 6>$null
        Get-Content $outro -Raw | Should -Match 'no outro'
    }

    It 'Confirm-Acao no modo não interativo devolve a resposta padrão' {
        Confirm-Acao 'Pergunta?' $true | Should -BeTrue
        Confirm-Acao 'Pergunta?' $false | Should -BeFalse
    }

    It 'Read-ListaJson devolve os itens um por um, mesmo aninhados' {
        $arquivo = Join-Path $script:DataDir 'lista.json'
        Set-Content -Path $arquivo -Value '[[{"Kind":"A"},{"Kind":"B"}],{"Kind":"C"}]' -Encoding UTF8
        $itens = @(Read-ListaJson $arquivo)
        $itens.Count | Should -Be 3
        $itens[2].Kind | Should -Be 'C'
    }

    It 'Read-ListaJson com um único item devolve uma lista de 1' {
        $arquivo = Join-Path $script:DataDir 'um.json'
        Set-Content -Path $arquivo -Value '[{"Kind":"A"}]' -Encoding UTF8
        @(Read-ListaJson $arquivo).Count | Should -Be 1
    }

    It 'Get-BuildWindows devolve um número de build válido' {
        Get-BuildWindows | Should -BeGreaterThan 10000
    }
}
