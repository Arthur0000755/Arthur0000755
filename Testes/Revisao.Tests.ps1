#Requires -Version 5.1
# E1: ajustes retirados do kit. Quando o PC ainda está com o valor que versões
# anteriores gravavam, a revisão oferece voltar ao original (do backup) ou ao padrão
# do Windows. Usa as funções reais, numa chave de teste em HKCU.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    $script:RaizTeste = 'HKCU:\Software\AGVexaTestes'

    function New-ChaveTeste {
        $caminho = Join-Path $script:RaizTeste ([guid]::NewGuid().ToString('N'))
        New-Item -Path $caminho -Force | Out-Null
        $caminho
    }

    function Initialize-Estado {
        $script:DataDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:DataDir -ItemType Directory -Force | Out-Null
        $script:BackupFile = Join-Path $script:DataDir 'backup.json'
        $script:LogFile = Join-Path $script:DataDir 'log.txt'
        $script:ExperimentaisFile = Join-Path $script:DataDir 'ajustes-experimentais.json'
        $script:Backup = New-Object System.Collections.ArrayList
        $script:BackupChaves = @{}
        $script:Simular = $false
        $script:NaoInterativo = $true
    }

    # Tabela de teste no mesmo formato de Get-AjustesAntigosKit, apontando para a chave de teste
    function New-TabelaTeste([string]$Chave) {
        @(
            [pscustomobject]@{ Path = $Chave; Name = 'SystemResponsiveness'; ValorKit = 10; Padrao = 20; Type = 'DWord'; Descricao = 't1' }
            [pscustomobject]@{ Path = $Chave; Name = 'NetworkThrottlingIndex'; ValorKit = -1; Padrao = 10; Type = 'DWord'; Descricao = 't2' }
            [pscustomobject]@{ Path = $Chave; Name = 'Scheduling Category'; ValorKit = 'High'; Padrao = 'Medium'; Type = 'String'; Descricao = 't3' }
        )
    }
}

AfterAll {
    Remove-Item -Path 'HKCU:\Software\AGVexaTestes' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Revisão de ajustes antigos: <Script>' -Tag 'Windows' -ForEach @(
    @{ Script = 'Otimizar-Windows.ps1'; Funcoes = @('Write-Log', 'Expand-ListaJson', 'Read-ListaJson', 'Get-ChaveBackup', 'Add-Backup',
        'Save-Backup', 'Backup-ValorRegistro', 'Set-Reg', 'Get-ValorRegistroBruto', 'Get-AjustesExperimentaisAtivos',
        'Invoke-RevisaoAjustesAntigos', 'Confirm-Acao', 'Get-AjustesAntigosKit') }
    @{ Script = 'Otimizar-Jogos.ps1'; Funcoes = @('Write-Log', 'Expand-ListaJson', 'Read-ListaJson', 'Get-ChaveBackup', 'Add-Backup',
        'Save-Backup', 'Set-Reg', 'Get-ValorRegistroBruto', 'Get-AjustesExperimentaisAtivos', 'Invoke-RevisaoAjustesAntigos',
        'Confirm-Acao', 'Get-AjustesAntigosKit') }
) {
    BeforeAll {
        . ([scriptblock]::Create((Get-TextoFuncoes $Script $Funcoes)))
    }
    BeforeEach {
        Initialize-Estado
        $chave = New-ChaveTeste
        $script:ChaveAtual = $chave
        Mock Get-AjustesAntigosKit { New-TabelaTeste $script:ChaveAtual }
        Mock Confirm-Acao { $Padrao }
    }

    It 'volta ao padrão do Windows o valor que ainda está como o kit gravava' {
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 10 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'NetworkThrottlingIndex' -Value -1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'Scheduling Category' -Value 'High' -PropertyType String | Out-Null
        Invoke-RevisaoAjustesAntigos
        (Get-Item $chave).GetValue('SystemResponsiveness') | Should -Be 20
        (Get-Item $chave).GetValue('NetworkThrottlingIndex') | Should -Be 10
        (Get-Item $chave).GetValue('Scheduling Category') | Should -Be 'Medium'
    }

    It 'não mexe em valor diferente do que o kit gravava (escolha do usuário ou de outro programa)' {
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 14 -PropertyType DWord | Out-Null
        Invoke-RevisaoAjustesAntigos
        (Get-Item $chave).GetValue('SystemResponsiveness') | Should -Be 14
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'NetworkThrottlingIndex'
    }

    It 'usa o valor original do backup quando existe' {
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 10 -PropertyType DWord | Out-Null
        [void]$script:Backup.Add([pscustomobject]@{ Kind = 'Registry'; Path = $chave; Name = 'SystemResponsiveness'; Existed = $true; Value = 30; Type = 'DWord' })
        Invoke-RevisaoAjustesAntigos
        (Get-Item $chave).GetValue('SystemResponsiveness') | Should -Be 30
    }

    It 'não reverte o que o técnico ativou de propósito como experimental' {
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 10 -PropertyType DWord | Out-Null
        ConvertTo-Json -InputObject @('SystemResponsiveness') | Set-Content -Path (Join-Path $script:DataDir 'ajustes-experimentais.json') -Encoding UTF8
        Invoke-RevisaoAjustesAntigos
        (Get-Item $chave).GetValue('SystemResponsiveness') | Should -Be 10
    }

    It 'pergunta antes de alterar e respeita o Não' {
        Mock Confirm-Acao { $false }
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 10 -PropertyType DWord | Out-Null
        Invoke-RevisaoAjustesAntigos
        (Get-Item $chave).GetValue('SystemResponsiveness') | Should -Be 10
        Should -Invoke Confirm-Acao -Times 1 -Exactly
    }

    It 'guarda backup do valor do kit antes de reverter (reversível pelo [R])' {
        New-ItemProperty -Path $chave -Name 'SystemResponsiveness' -Value 10 -PropertyType DWord | Out-Null
        Invoke-RevisaoAjustesAntigos
        $e = $script:Backup | Where-Object { $_.Name -eq 'SystemResponsiveness' }
        $e.Existed | Should -BeTrue
        $e.Value | Should -Be 10
    }
}

Describe 'Tabela de ajustes retirados: <Script>' -ForEach @(
    @{ Script = 'Otimizar-Windows.ps1'; Esperados = @('SystemResponsiveness', 'NetworkThrottlingIndex', 'SvcHostSplitThresholdInKB') }
    @{ Script = 'Otimizar-Jogos.ps1'; Esperados = @('SystemResponsiveness', 'NetworkThrottlingIndex', 'Priority', 'Scheduling Category', 'SFIO Priority', 'SvcHostSplitThresholdInKB') }
) {
    BeforeAll {
        $script:ChaveMultimidia = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
        . ([scriptblock]::Create((Get-TextoFuncoes $Script @('Get-AjustesAntigosKit'))))
        $script:Tabela = @(Get-AjustesAntigosKit)
    }

    It 'cobre <Esperados>' {
        foreach ($n in $Esperados) { $script:Tabela.Name | Should -Contain $n }
    }

    It 'usa os valores de fábrica do Windows 10/11' {
        $padrao = @{ SystemResponsiveness = 20; NetworkThrottlingIndex = 10; Priority = 2; 'Scheduling Category' = 'Medium'
            'SFIO Priority' = 'Normal'; SvcHostSplitThresholdInKB = 3670016 }
        foreach ($i in $script:Tabela) { "$($i.Padrao)" | Should -Be "$($padrao[$i.Name])" -Because $i.Name }
    }

    It 'reconhece os valores que versões anteriores do kit gravavam' {
        ($script:Tabela | Where-Object Name -eq 'SystemResponsiveness').ValorKit | Should -Be 10
        ($script:Tabela | Where-Object Name -eq 'NetworkThrottlingIndex').ValorKit | Should -Be -1
        $ramKB = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
        ($script:Tabela | Where-Object Name -eq 'SvcHostSplitThresholdInKB').ValorKit | Should -Be $ramKB
    }
}
