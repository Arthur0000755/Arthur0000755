#Requires -Version 5.1
# Testa o backup e a restauração do registro usando as funções REAIS dos scripts,
# numa chave de teste em HKCU:\Software\AGVexaTestes (nunca toca no sistema).
# Só roda no Windows.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    $script:RaizTeste = 'HKCU:\Software\AGVexaTestes'

    function New-ChaveTeste {
        $caminho = Join-Path $script:RaizTeste ([guid]::NewGuid().ToString('N'))
        New-Item -Path $caminho -Force | Out-Null
        $caminho
    }

    function Initialize-EstadoBackup([string]$NomeArquivo) {
        $script:DataDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:DataDir -ItemType Directory -Force | Out-Null
        $script:BackupFile = Join-Path $script:DataDir $NomeArquivo
        $script:LogFile = Join-Path $script:DataDir 'log.txt'
        $script:ExperimentaisFile = Join-Path $script:DataDir 'ajustes-experimentais.json'
        $script:Backup = New-Object System.Collections.ArrayList
        $script:BackupChaves = @{}
        $script:Simular = $false
        $script:NaoInterativo = $true
    }
}

AfterAll {
    Remove-Item -Path 'HKCU:\Software\AGVexaTestes' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Otimizar-Windows: backup e restauração do registro' -Tag 'Windows' {
    BeforeAll {
        . ([scriptblock]::Create((Get-TextoFuncoes 'Otimizar-Windows.ps1' @(
            'Write-Log', 'Expand-ListaJson', 'Read-ListaJson', 'Get-ChaveBackup', 'Import-Backup', 'Add-Backup', 'Save-Backup',
            'Backup-ValorRegistro', 'Set-Reg', 'Test-ChaveVazia', 'ConvertTo-ValorRegistro', 'Invoke-Restaurar'))))
    }
    BeforeEach {
        Initialize-EstadoBackup 'backup.json'
        $chave = New-ChaveTeste
    }

    It 'guarda o valor original e restaura um DWORD existente' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 5 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 10
        (Get-ItemProperty $chave).Valor | Should -Be 10

        $entrada = $script:Backup | Where-Object { $_.Name -eq 'Valor' }
        $entrada.Existed | Should -BeTrue
        $entrada.Value | Should -Be 5
        $entrada.Type | Should -Be 'DWord'

        Save-Backup
        Test-Path $script:BackupFile | Should -BeTrue
        Invoke-Restaurar
        (Get-ItemProperty $chave).Valor | Should -Be 5
        (Get-Item $chave).GetValueKind('Valor') | Should -Be 'DWord'
    }

    It 'remove na restauração um valor que não existia antes' {
        Set-Reg $chave 'Novo' 1
        Save-Backup
        Invoke-Restaurar
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Novo'
    }

    It 'restaura texto (String) e DWORD 0xFFFFFFFF' {
        New-ItemProperty -Path $chave -Name 'Texto' -Value 'original' -PropertyType String | Out-Null
        New-ItemProperty -Path $chave -Name 'Maximo' -Value -1 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Texto' 'alterado' 'String'
        Set-Reg $chave 'Maximo' 0
        Save-Backup
        Invoke-Restaurar
        (Get-ItemProperty $chave).Texto | Should -Be 'original'
        # Compara pelo RegistryKey (REG_DWORD sempre volta como Int32): 0xFFFFFFFF = -1
        (Get-Item $chave).GetValueKind('Maximo') | Should -Be 'DWord'
        (Get-Item $chave).GetValue('Maximo') | Should -Be ([int]-1)
    }

    It 'mantém o PRIMEIRO valor original quando o mesmo item é alterado duas vezes' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 1 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 2
        Set-Reg $chave 'Valor' 3
        @($script:Backup | Where-Object { $_.Name -eq 'Valor' }).Count | Should -Be 1
        ($script:Backup | Where-Object { $_.Name -eq 'Valor' }).Value | Should -Be 1
    }

    It 'no modo simulação não grava nada nem cria backup' {
        $script:Simular = $true
        Set-Reg $chave 'Simulado' 1
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Simulado'
        $script:Backup.Count | Should -Be 0
    }

    It 'ao rodar de novo, importa o backup existente sem perder o original' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 7 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 8
        Save-Backup
        # Simula uma segunda execução do script
        $script:Backup = New-Object System.Collections.ArrayList
        $script:BackupChaves = @{}
        Import-Backup
        Set-Reg $chave 'Valor' 9
        Save-Backup
        Invoke-Restaurar
        (Get-ItemProperty $chave).Valor | Should -Be 7
    }

    It 'arquiva o backup após restaurar (não apaga o histórico)' {
        Set-Reg $chave 'Valor' 1
        Save-Backup
        Invoke-Restaurar
        Test-Path $script:BackupFile | Should -BeFalse
        @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-*.json').Count | Should -Be 1
    }

    It 'lê um backup no formato atual (v1) sem erro' {
        Copy-Item (Join-Path $PSScriptRoot 'Dados\backup-windows-v1.json') $script:BackupFile
        Import-Backup
        $script:Backup.Count | Should -Be 4
        @($script:Backup | Where-Object Kind -eq 'Registry').Count | Should -Be 2
    }
}

Describe 'Otimizar-Jogos: backup e restauração do registro' -Tag 'Windows' {
    BeforeAll {
        . ([scriptblock]::Create((Get-TextoFuncoes 'Otimizar-Jogos.ps1' @(
            'Write-Log', 'Expand-ListaJson', 'Read-ListaJson', 'Get-ChaveBackup', 'Add-Backup', 'Save-Backup',
            'Set-Reg', 'Get-Reg', 'Test-ChaveVazia', 'Set-OpcaoDirectX', 'Get-JogosCadastrados', 'Invoke-Restaurar'))))
    }
    BeforeEach {
        Initialize-EstadoBackup 'backup-jogos.json'
        $chave = New-ChaveTeste
    }

    It 'guarda o valor original e restaura um DWORD existente' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 5 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 10
        Save-Backup
        Invoke-Restaurar
        (Get-ItemProperty $chave).Valor | Should -Be 5
    }

    It 'apaga na restauração a chave que o script criou' {
        $nova = Join-Path $chave 'Criada\Subchave'
        Set-Reg $nova 'Valor' 1
        Test-Path $nova | Should -BeTrue
        ($script:Backup | Where-Object Kind -eq 'RegKeyCriada').Path | Should -Be (Join-Path $chave 'Criada')
        Save-Backup
        Invoke-Restaurar
        Test-Path (Join-Path $chave 'Criada') | Should -BeFalse
    }

    It 'Set-OpcaoDirectX preserva as outras opções do DirectX' {
        Mock Set-Reg { $script:GravadoDx = $Value }
        Mock Get-Reg { 'VRROptimizeEnable=0;AutoHDREnable=1;' }
        Set-OpcaoDirectX 'SwapEffectUpgradeEnable' '1'
        $script:GravadoDx | Should -Be 'VRROptimizeEnable=0;AutoHDREnable=1;SwapEffectUpgradeEnable=1;'
    }

    It 'restaura VÁRIOS valores de uma vez' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'B' -Value 'b' -PropertyType String | Out-Null
        Set-Reg $chave 'A' 2
        Set-Reg $chave 'B' 'x' 'String'
        Set-Reg $chave 'C' 3
        Save-Backup
        Invoke-Restaurar
        (Get-ItemProperty $chave).A | Should -Be 1
        (Get-ItemProperty $chave).B | Should -Be 'b'
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'C'
    }

    It 'lê um backup no formato atual (v1) sem erro' {
        $dados = @(Read-ListaJson (Join-Path $PSScriptRoot 'Dados\backup-jogos-v1.json'))
        $dados.Count | Should -Be 5
        @($dados | Where-Object { -not $_.Kind }).Count | Should -Be 0
    }

    It 'recupera um backup gravado aninhado por versões anteriores (bug do PowerShell 5.1)' {
        $dados = @(Read-ListaJson (Join-Path $PSScriptRoot 'Dados\backup-jogos-aninhado.json'))
        $dados.Count | Should -Be 3
        @($dados | Where-Object { $_ -is [System.Array] }).Count | Should -Be 0
        $dados[0].Name | Should -Be 'HwSchMode'
    }

    It 'lista os jogos cadastrados no modo automático um por um' {
        $script:AutoConfigFile = Join-Path $script:DataDir 'jogos-sessao.json'
        ConvertTo-Json -InputObject @('C:\Jogos\a.exe', 'C:\Jogos\b.exe') | Set-Content $script:AutoConfigFile -Encoding UTF8
        $jogos = @(Get-JogosCadastrados)
        $jogos.Count | Should -Be 2
        $jogos[1] | Should -Be 'C:\Jogos\b.exe'
    }
}

Describe 'Otimizar-Windows: restauração de chaves criadas' -Tag 'Windows', 'Conformidade' {
    # Requisito da E4: restaurar precisa desfazer também as chaves que o script criou.
    # Hoje o Otimizar-Windows não registra isso (o Otimizar-Jogos registra).
    BeforeAll {
        . ([scriptblock]::Create((Get-TextoFuncoes 'Otimizar-Windows.ps1' @(
            'Write-Log', 'Expand-ListaJson', 'Read-ListaJson', 'Get-ChaveBackup', 'Import-Backup', 'Add-Backup', 'Save-Backup',
            'Backup-ValorRegistro', 'Set-Reg', 'Test-ChaveVazia', 'ConvertTo-ValorRegistro', 'Invoke-Restaurar'))))
    }
    It 'apaga na restauração a chave que o script criou' {
        Initialize-EstadoBackup 'backup.json'
        $chave = New-ChaveTeste
        $nova = Join-Path $chave 'Criada'
        Set-Reg $nova 'Valor' 1
        Save-Backup
        Invoke-Restaurar
        Test-Path $nova | Should -BeFalse
    }
}
