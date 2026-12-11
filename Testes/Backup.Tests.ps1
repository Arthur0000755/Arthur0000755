#Requires -Version 5.1
# Backup e restauração do registro de ponta a ponta: o módulo KitComum grava o
# backup e o Invoke-Restaurar REAL de cada script desfaz. Tudo numa chave de teste
# em HKCU:\Software\AGVexaTestes (nunca toca no sistema). Só roda no Windows.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    Import-Module (Join-Path (Get-RaizKit) 'KitComum.psm1') -Force -DisableNameChecking
    $script:RaizTeste = 'HKCU:\Software\AGVexaTestes'

    function New-ChaveTeste {
        $caminho = Join-Path $script:RaizTeste ([guid]::NewGuid().ToString('N'))
        New-Item -Path $caminho -Force | Out-Null
        $caminho
    }

    function Initialize-EstadoBackup([string]$NomeArquivo, [switch]$Simular) {
        $script:DataDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:DataDir -ItemType Directory -Force | Out-Null
        $script:BackupFile = Join-Path $script:DataDir $NomeArquivo
        $script:LogFile = Join-Path $script:DataDir 'log.txt'
        $script:ExperimentaisFile = Join-Path $script:DataDir 'ajustes-experimentais.json'
        $script:Simular = [bool]$Simular
        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile `
            -Simular:$Simular -NaoInterativo
    }

    # Simula uma nova execução do script: o módulo lê o backup do disco de novo
    function Restart-Script {
        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo
        Import-Backup | Should -BeTrue
    }
}

AfterAll {
    Remove-Item -Path 'HKCU:\Software\AGVexaTestes' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Backup e restauração com o <Script>' -Tag 'Windows' -ForEach @(
    @{ Script = 'Otimizar-Windows.ps1'; Arquivo = 'backup.json'; Prefixo = 'backup-restaurado-*.json' }
    @{ Script = 'Otimizar-Jogos.ps1'; Arquivo = 'backup-jogos.json'; Prefixo = 'backup-jogos-restaurado-*.json' }
) {
    BeforeAll {
        $funcoes = @('Invoke-Restaurar')
        if ($Script -eq 'Otimizar-Jogos.ps1') { $funcoes += 'Set-OpcaoDirectX', 'Get-JogosCadastrados', 'Get-AjustesExperimentaisAtivos', 'Save-AjustesExperimentaisAtivos' }
        . ([scriptblock]::Create((Get-TextoFuncoes $Script $funcoes)))
    }
    BeforeEach {
        Initialize-EstadoBackup $Arquivo
        $chave = New-ChaveTeste
    }

    It 'guarda o valor original e restaura um DWORD existente' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 5 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 10
        (Get-ItemProperty $chave).Valor | Should -Be 10
        $entrada = Get-EntradaBackup 'Registry' $chave 'Valor'
        $entrada.Existed | Should -BeTrue
        $entrada.Value | Should -Be 5
        $entrada.Type | Should -Be 'DWord'
        Invoke-Restaurar
        (Get-ItemProperty $chave).Valor | Should -Be 5
        (Get-Item $chave).GetValueKind('Valor') | Should -Be 'DWord'
    }

    It 'remove na restauração um valor que não existia antes' {
        Set-Reg $chave 'Novo' 1
        Invoke-Restaurar
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Novo'
    }

    It 'restaura texto (String) e DWORD 0xFFFFFFFF' {
        New-ItemProperty -Path $chave -Name 'Texto' -Value 'original' -PropertyType String | Out-Null
        New-ItemProperty -Path $chave -Name 'Maximo' -Value -1 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Texto' 'alterado' 'String'
        Set-Reg $chave 'Maximo' 0
        Invoke-Restaurar
        (Get-ItemProperty $chave).Texto | Should -Be 'original'
        (Get-Item $chave).GetValueKind('Maximo') | Should -Be 'DWord'
        (Get-Item $chave).GetValue('Maximo') | Should -Be ([int]-1)
    }

    It 'restaura VÁRIOS valores de uma vez' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'B' -Value 'b' -PropertyType String | Out-Null
        Set-Reg $chave 'A' 2
        Set-Reg $chave 'B' 'x' 'String'
        Set-Reg $chave 'C' 3
        Invoke-Restaurar
        (Get-ItemProperty $chave).A | Should -Be 1
        (Get-ItemProperty $chave).B | Should -Be 'b'
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'C'
    }

    It 'mantém o PRIMEIRO valor original quando o mesmo item é alterado duas vezes' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 1 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 2
        Set-Reg $chave 'Valor' 3
        @(Get-EntradasBackup | Where-Object { $_.Name -eq 'Valor' }).Count | Should -Be 1
        (Get-EntradaBackup 'Registry' $chave 'Valor').Value | Should -Be 1
    }

    It 'ao rodar de novo, importa o backup existente sem perder o original' {
        New-ItemProperty -Path $chave -Name 'Valor' -Value 7 -PropertyType DWord | Out-Null
        Set-Reg $chave 'Valor' 8
        Restart-Script
        Set-Reg $chave 'Valor' 9
        Invoke-Restaurar
        (Get-ItemProperty $chave).Valor | Should -Be 7
    }

    It 'apaga na restauração a chave que o script criou (e só ela)' {
        $nova = Join-Path $chave 'Criada\Subchave'
        Set-Reg $nova 'Valor' 1
        Test-Path $nova | Should -BeTrue
        (Get-EntradaBackup 'RegKeyCriada' (Join-Path $chave 'Criada') '') | Should -Not -BeNullOrEmpty
        Invoke-Restaurar
        Test-Path (Join-Path $chave 'Criada') | Should -BeFalse
        Test-Path $chave | Should -BeTrue
    }

    It 'não apaga a chave criada se outro programa gravou algo nela depois' {
        $nova = Join-Path $chave 'Criada'
        Set-Reg $nova 'Valor' 1
        New-ItemProperty -Path $nova -Name 'DeOutroPrograma' -Value 1 -PropertyType DWord | Out-Null
        Invoke-Restaurar
        Test-Path $nova | Should -BeTrue
        (Get-Item $nova).GetValueNames() | Should -Not -Contain 'Valor'
    }

    It 'arquiva o backup após restaurar (não apaga o histórico)' {
        Set-Reg $chave 'Valor' 1
        Invoke-Restaurar
        Test-Path $script:BackupFile | Should -BeFalse
        @(Get-ChildItem $script:DataDir -Filter $Prefixo).Count | Should -Be 1
        @(Get-EntradasBackup).Count | Should -Be 0
    }

    It 'com 1 de 3 itens falhando: restaura os outros, preserva o backup e permite nova tentativa' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'C' -Value 3 -PropertyType DWord | Out-Null
        Set-Reg $chave 'A' 10
        # Item B com o valor original corrompido no backup: não dá para restaurar
        New-ItemProperty -Path $chave -Name 'B' -Value 20 -PropertyType DWord | Out-Null
        Add-Backup @{ Kind = 'Registry'; Path = $chave; Name = 'B'; Existed = $true; Value = 'corrompido'; Type = 'DWord' } | Should -BeTrue
        Set-Reg $chave 'C' 30
        @(Get-EntradasBackup).Count | Should -Be 3
        $hash = (Get-FileHash $script:BackupFile).Hash
        if ($Script -eq 'Otimizar-Jogos.ps1') { '["Teste"]' | Set-Content $script:ExperimentaisFile }

        Invoke-Restaurar

        (Get-ItemProperty $chave).A | Should -Be 1
        (Get-ItemProperty $chave).C | Should -Be 3
        (Get-ItemProperty $chave).B | Should -Be 20
        (Get-FileHash $script:BackupFile).Hash | Should -Be $hash
        @(Get-ChildItem $script:DataDir -Filter $Prefixo | Where-Object Name -notmatch 'relatorio').Count | Should -Be 0
        Get-Content $script:LogFile -Raw | Should -Match 'INCOMPLETA: 2 de 3'
        Get-Content $script:LogFile -Raw | Should -Not -Match 'originais restauradas|Restaurado \('
        if ($Script -eq 'Otimizar-Jogos.ps1') { Test-Path $script:ExperimentaisFile | Should -BeTrue }

        # Nova tentativa: o backup continua lá e o resultado é o mesmo (nada se perde)
        Restart-Script
        @(Get-EntradasBackup).Count | Should -Be 3
        Invoke-Restaurar
        (Get-FileHash $script:BackupFile).Hash | Should -Be $hash
        (Get-ItemProperty $chave).A | Should -Be 1
    }

    It 'E9: -Grupo restaura só o item escolhido (aba Alterações do AG Vexa) e informa o resultado' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'B' -Value 2 -PropertyType DWord | Out-Null
        Set-Reg $chave 'A' 10
        Set-Reg $chave 'B' 20
        $grupo = Get-GrupoEntrada (Get-EntradaBackup 'Registry' $chave 'A')
        $Script:UltimaRestauracao = $null

        Invoke-Restaurar -Grupo $grupo

        (Get-ItemProperty $chave).A | Should -Be 1
        (Get-ItemProperty $chave).B | Should -Be 20
        $Script:UltimaRestauracao.Completo | Should -BeTrue
        $Script:UltimaRestauracao.Total | Should -Be 1
        Restart-Script
        @(Get-EntradasBackup | ForEach-Object Name) | Should -Be @('B')
    }

    It 'E9: -Grupo com falha deixa o item no backup e marca a restauração como incompleta' {
        New-ItemProperty -Path $chave -Name 'B' -Value 20 -PropertyType DWord | Out-Null
        Add-Backup @{ Kind = 'Registry'; Path = $chave; Name = 'B'; Existed = $true; Value = 'corrompido'; Type = 'DWord' } | Should -BeTrue
        $grupo = Get-GrupoEntrada (Get-EntradaBackup 'Registry' $chave 'B')
        $hash = (Get-FileHash $script:BackupFile).Hash
        $Script:UltimaRestauracao = $null

        Invoke-Restaurar -Grupo $grupo

        $Script:UltimaRestauracao.Completo | Should -BeFalse
        (Get-FileHash $script:BackupFile).Hash | Should -Be $hash
    }

    It 'no modo simulação não grava nada nem cria backup' {
        Initialize-EstadoBackup $Arquivo -Simular
        Set-Reg $chave 'Simulado' 1
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'Simulado'
        @(Get-EntradasBackup).Count | Should -Be 0
        Test-Path $script:BackupFile | Should -BeFalse
    }
}

Describe 'Backups antigos (formato v1)' -Tag 'Windows' {
    BeforeEach { Initialize-EstadoBackup 'backup.json' }

    It 'lê o backup do Otimizar-Windows' {
        Copy-Item (Join-Path $PSScriptRoot 'Dados\backup-windows-v1.json') $script:BackupFile
        Import-Backup | Should -BeTrue
        @(Get-EntradasBackup).Count | Should -Be 4
        @(Get-EntradasBackup | Where-Object Kind -eq 'Registry').Count | Should -Be 2
    }

    It 'lê o backup do Otimizar-Jogos' {
        Copy-Item (Join-Path $PSScriptRoot 'Dados\backup-jogos-v1.json') $script:BackupFile
        Import-Backup | Should -BeTrue
        @(Get-EntradasBackup).Count | Should -Be 5
        @(Get-EntradasBackup | Where-Object { -not $_.Kind }).Count | Should -Be 0
    }

    It 'recupera um backup gravado aninhado por versões anteriores (bug do PowerShell 5.1)' {
        Copy-Item (Join-Path $PSScriptRoot 'Dados\backup-jogos-aninhado.json') $script:BackupFile
        Import-Backup | Should -BeTrue
        $dados = @(Get-EntradasBackup)
        $dados.Count | Should -Be 3
        @($dados | Where-Object { $_ -is [System.Array] }).Count | Should -Be 0
        $dados[0].Name | Should -Be 'HwSchMode'
    }

    It 'ao gravar de novo, mantém as entradas antigas e acrescenta as novas' {
        Copy-Item (Join-Path $PSScriptRoot 'Dados\backup-windows-v1.json') $script:BackupFile
        Import-Backup | Should -BeTrue
        $chave = New-ChaveTeste
        Set-Reg $chave 'Novo' 1
        $relido = @(Read-ListaJson $script:BackupFile)
        $relido.Count | Should -Be 5   # 4 antigas + o valor novo (a chave já existia)
    }
}

Describe 'Otimizar-Jogos: outras funções' -Tag 'Windows' {
    BeforeAll {
        . ([scriptblock]::Create((Get-TextoFuncoes 'Otimizar-Jogos.ps1' @('Set-OpcaoDirectX', 'Get-JogosCadastrados'))))
    }
    BeforeEach { Initialize-EstadoBackup 'backup-jogos.json' }

    It 'Set-OpcaoDirectX preserva as outras opções do DirectX' {
        Mock Set-Reg { $script:GravadoDx = $Value }
        Mock Get-Reg { 'VRROptimizeEnable=0;AutoHDREnable=1;' }
        Set-OpcaoDirectX 'SwapEffectUpgradeEnable' '1'
        $script:GravadoDx | Should -Be 'VRROptimizeEnable=0;AutoHDREnable=1;SwapEffectUpgradeEnable=1;'
    }

    It 'lista os jogos cadastrados no modo automático um por um' {
        $script:AutoConfigFile = Join-Path $script:DataDir 'jogos-sessao.json'
        ConvertTo-Json -InputObject @('C:\Jogos\a.exe', 'C:\Jogos\b.exe') | Set-Content $script:AutoConfigFile -Encoding UTF8
        $jogos = @(Get-JogosCadastrados)
        $jogos.Count | Should -Be 2
        $jogos[1] | Should -Be 'C:\Jogos\b.exe'
    }
}
