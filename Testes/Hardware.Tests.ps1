#Requires -Version 5.1
# E6: detecção de hardware (KitComum.psm1). Só lê o sistema; nada é alterado.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    Import-Module (Join-Path (Get-RaizKit) 'KitComum.psm1') -Force -DisableNameChecking
    $dir = Join-Path $TestDrive 'hw'
    New-Item -Path $dir -ItemType Directory -Force | Out-Null
    Initialize-KitComum -DataDir $dir -BackupFile (Join-Path $dir 'backup.json') -LogFile (Join-Path $dir 'log.txt') -NaoInterativo

    function New-PerfilTeste {
        param([string]$Windows = 'Windows 11', [bool]$Hibrida = $false, [int]$Vram = 8192, [string]$TipoPlaca = 'dedicada',
            [int]$Ram = 16, [int]$Pentes = 2, [string]$Disco = 'SSD', [string]$TipoPc = 'Desktop', [bool]$NaBateria = $false,
            [string]$Mpo = 'padrão do Windows (usado quando o driver suporta)')
        [pscustomobject]@{
            Windows = [pscustomobject]@{ Nome = $Windows; Edicao = 'Pro'; Versao = '24H2'; Build = 26100; BuildCompleto = '26100.1' }
            Cpu = [pscustomobject]@{ Nome = 'CPU Teste'; Nucleos = 14; Threads = 20; Hibrida = $Hibrida
                NucleosP = if ($Hibrida) { 6 } else { $null }; NucleosE = if ($Hibrida) { 8 } else { $null } }
            Ram = [pscustomobject]@{ TotalGB = $Ram; Pentes = $Pentes; Tipo = 'DDR4'; VelocidadeMHz = 3200 }
            Placas = @([pscustomobject]@{ Nome = 'Placa Teste'; Tipo = $TipoPlaca; VramMB = $Vram; DriverVersao = '1.0'; DriverNvidia = $null; DriverData = '2026-01-01' })
            Disco = [pscustomobject]@{ Modelo = 'Disco'; Tipo = $Disco; Barramento = 'NVMe' }
            PlacaMae = 'Placa'; Bios = 'BIOS'; TipoPc = $TipoPc; NaBateria = $NaBateria; Hags = 'padrão do driver'; Mpo = $Mpo
            Indisponivel = @()
        }
    }
}

Describe 'Hardware (E6): regras de detecção' {
    It 'CPU híbrida: núcleos P são os de maior classe de eficiência' {
        $n = ConvertTo-InfoNucleos @(1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0)
        $n.Hibrida | Should -BeTrue
        $n.Nucleos | Should -Be 14
        $n.NucleosP | Should -Be 6
        $n.NucleosE | Should -Be 8
    }

    It 'CPU comum: uma só classe, não é híbrida e não inventa núcleos P/E' {
        $n = ConvertTo-InfoNucleos @(0, 0, 0, 0, 0, 0, 0, 0)
        $n.Hibrida | Should -BeFalse
        $n.NucleosP | Should -BeNullOrEmpty
        $n.NucleosE | Should -BeNullOrEmpty
    }

    It 'sem informação dos núcleos: erro (vira indisponível), não um número' {
        { ConvertTo-InfoNucleos @() } | Should -Throw '*não informou*'
    }

    It 'VRAM do registro do driver: QWORD, DWORD e binário; acima de 4 GB' {
        ConvertTo-MegabytesMemoria ([long]8589934592) | Should -Be 8192
        ConvertTo-MegabytesMemoria ([int]536870912) | Should -Be 512
        ConvertTo-MegabytesMemoria ([BitConverter]::GetBytes([uint64]12884901888)) | Should -Be 12288
        ConvertTo-MegabytesMemoria ([BitConverter]::GetBytes([uint32]2147483648)) | Should -Be 2048
        ConvertTo-MegabytesMemoria $null | Should -BeNullOrEmpty
        ConvertTo-MegabytesMemoria 0 | Should -BeNullOrEmpty
    }

    It 'tipo da placa pelo nome: <Nome> -> <Tipo>' -ForEach @(
        @{ Nome = 'Intel(R) UHD Graphics 770'; Tipo = 'integrada' }
        @{ Nome = 'Intel(R) Iris(R) Xe Graphics'; Tipo = 'integrada' }
        @{ Nome = 'Intel(R) Arc(TM) A770 Graphics'; Tipo = 'dedicada' }
        @{ Nome = 'AMD Radeon(TM) Graphics'; Tipo = 'integrada' }
        @{ Nome = 'AMD Radeon(TM) 780M Graphics'; Tipo = 'integrada' }
        @{ Nome = 'AMD Radeon RX 7800 XT'; Tipo = 'dedicada' }
        @{ Nome = 'NVIDIA GeForce RTX 4060'; Tipo = 'dedicada' }
        @{ Nome = 'Microsoft Basic Display Adapter'; Tipo = 'sem driver' }
    ) {
        Get-TipoPlacaVideo $Nome | Should -Be $Tipo
    }

    It 'versão do driver NVIDIA como aparece no site: <Windows> -> <Nvidia>' -ForEach @(
        @{ Windows = '32.0.15.6094'; Nvidia = '560.94' }
        @{ Windows = '31.0.15.5222'; Nvidia = '552.22' }
        @{ Windows = '27.21.14.5671'; Nvidia = '456.71' }
    ) {
        Get-VersaoDriverNvidia $Windows | Should -Be $Nvidia
    }

    It 'MPO: só lê o OverlayTestMode e informa o estado' {
        Mock Get-ValorRegistroBruto -ModuleName KitComum { 5 }
        Get-EstadoMpo | Should -Match 'desativado manualmente'
        Mock Get-ValorRegistroBruto -ModuleName KitComum { $null }
        Get-EstadoMpo | Should -Match 'padrão do Windows'
    }
}

Describe 'Hardware (E6): detecção real deste PC' -Tag 'Windows' {
    BeforeAll { $script:Perfil = Get-PerfilHardware }

    It 'identifica o Windows com edição, versão e build' {
        $script:Perfil.Windows.Nome | Should -Match 'Windows'
        $script:Perfil.Windows.Build | Should -BeGreaterThan 10000
        $script:Perfil.Windows.BuildCompleto | Should -Match '^\d{5}(\.\d+)?$'
        $script:Perfil.Windows.Edicao | Should -Not -BeNullOrEmpty
    }

    It 'conta núcleos e threads como o Windows (Win32_Processor)' {
        $cpus = @(Get-CimInstance Win32_Processor)
        $script:Perfil.Cpu.Threads | Should -Be ([int]($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum)
        $script:Perfil.Cpu.Nucleos | Should -Be ([int]($cpus | Measure-Object NumberOfCores -Sum).Sum)
        $script:Perfil.Cpu.Hibrida | Should -BeOfType [bool]
        if (-not $script:Perfil.Cpu.Hibrida) { $script:Perfil.Cpu.NucleosE | Should -BeNullOrEmpty }
    }

    It 'RAM, tipo de PC, HAGS e MPO detectados' {
        $script:Perfil.Ram.TotalGB | Should -BeGreaterThan 0
        $script:Perfil.TipoPc | Should -BeIn 'Notebook', 'Desktop'
        $script:Perfil.Hags | Should -Not -BeNullOrEmpty
        $script:Perfil.Mpo | Should -Not -BeNullOrEmpty
    }

    It 'o que não foi detectado aparece em Indisponivel com o motivo' {
        foreach ($i in $script:Perfil.Indisponivel) { $i | Should -Match '^.+: .+' }
        if (@($script:Perfil.Placas).Count -eq 0) { ($script:Perfil.Indisponivel -join ' ') | Should -Match 'Placa de vídeo' }
    }

    It 'a tela do hardware abre sem erro' {
        { Show-PerfilHardware $script:Perfil 6>$null } | Should -Not -Throw
    }
}

Describe 'Hardware (E6): fonte com erro vira indisponível' -Tag 'Windows' {
    It 'sem acesso às placas de vídeo: lista vazia e motivo, o resto continua' {
        Mock Get-CimInstance -ModuleName KitComum { CimCmdlets\Get-CimInstance @PesterBoundParameters }
        Mock Get-CimInstance -ModuleName KitComum -ParameterFilter { $ClassName -eq 'Win32_VideoController' } { throw 'Acesso negado' }
        $p = Get-PerfilHardware
        @($p.Placas).Count | Should -Be 0
        ($p.Indisponivel -join ' ') | Should -Match 'Placa de vídeo: Acesso negado'
        $p.Ram.TotalGB | Should -BeGreaterThan 0
    }
}

Describe 'Hardware (E6): recomendações conforme o hardware' {
    It 'CPU híbrida no Windows 10: aviso do Thread Director; no Windows 11: só informação' {
        $r10 = @(Get-RecomendacoesHardware (New-PerfilTeste -Windows 'Windows 10' -Hibrida $true))
        ($r10 | Where-Object Id -eq 'CpuHibrida').Nivel | Should -Be 'aviso'
        ($r10 | Where-Object Id -eq 'CpuHibrida').Texto | Should -Match '6 núcleos P \+ 8 núcleos E'
        ($r10 | Where-Object Id -eq 'Windows10') | Should -Not -BeNullOrEmpty
        $r11 = @(Get-RecomendacoesHardware (New-PerfilTeste -Hibrida $true))
        ($r11 | Where-Object Id -eq 'CpuHibrida').Nivel | Should -Be 'info'
        ($r11 | Where-Object Id -eq 'Windows10') | Should -BeNullOrEmpty
    }

    It 'pouca VRAM só é apontada em placa dedicada' {
        @(Get-RecomendacoesHardware (New-PerfilTeste -Vram 2048)).Id | Should -Contain 'PoucaVram'
        @(Get-RecomendacoesHardware (New-PerfilTeste -Vram 2048 -TipoPlaca 'integrada')).Id | Should -Not -Contain 'PoucaVram'
        @(Get-RecomendacoesHardware (New-PerfilTeste -Vram 8192)).Id | Should -Not -Contain 'PoucaVram'
    }

    It 'PC de 8 GB não recebe o mesmo que o de 32 GB' {
        @(Get-RecomendacoesHardware (New-PerfilTeste -Ram 8 -Pentes 1)).Id | Should -Contain 'PoucaRam'
        @(Get-RecomendacoesHardware (New-PerfilTeste -Ram 8 -Pentes 1)).Id | Should -Contain 'SingleChannel'
        @(Get-RecomendacoesHardware (New-PerfilTeste -Ram 32)).Id | Should -Not -Contain 'PoucaRam'
    }

    It 'notebook, bateria, HD mecânico e MPO desativado' {
        $ids = @(Get-RecomendacoesHardware (New-PerfilTeste -TipoPc 'Notebook' -NaBateria $true -Disco 'HD mecânico' -Mpo 'desativado manualmente (OverlayTestMode = 5)')).Id
        foreach ($id in 'Notebook', 'NaBateria', 'DiscoHd', 'MpoDesativado') { $ids | Should -Contain $id }
    }

    It 'PC sem nada a apontar: nenhuma recomendação' {
        @(Get-RecomendacoesHardware (New-PerfilTeste)).Count | Should -Be 0
    }

    It 'as recomendações não prometem ganho de FPS' {
        $todas = Get-RecomendacoesHardware (New-PerfilTeste -Windows 'Windows 10' -Hibrida $true -Vram 2048 -Ram 8 -Pentes 1 -Disco 'HD mecânico' `
                -TipoPc 'Notebook' -NaBateria $true -Mpo 'desativado manualmente (OverlayTestMode = 5)')
        @($todas).Count | Should -Be 9
        foreach ($r in $todas) { $r.Texto | Should -Not -Match '(?i)\d+\s*%|mais FPS' }
    }
}

Describe 'Hardware (E6): ligação com a medição antes x depois' {
    It 'avisa quando o driver de vídeo ou a RAM mudaram entre as medições' {
        $base = { param($placas, $ram) [pscustomobject]@{ Data = 'x'; Rotulo = 'r'; Build = 26100; MinutosLigado = 30; Segundos = 20; Metricas = @()
                Hardware = [pscustomobject]@{ Cpu = 'CPU'; RamGB = $ram; Placas = @($placas) } } }
        $c = Compare-MedicoesSistema (& $base 'RTX (driver 1)' 16) (& $base 'RTX (driver 2)' 32)
        ($c.Avisos -join ' ') | Should -Match 'driver mudou'
        ($c.Avisos -join ' ') | Should -Match '16 GB -> 32 GB'
        $igual = Compare-MedicoesSistema (& $base 'RTX (driver 1)' 16) (& $base 'RTX (driver 1)' 16)
        @($igual.Avisos).Count | Should -Be 0
    }

    It 'medições anteriores à E6 (sem hardware) são comparadas sem erro' {
        $m = [pscustomobject]@{ Data = 'x'; Rotulo = 'r'; Build = 26100; MinutosLigado = 30; Segundos = 20; Metricas = @() }
        { Compare-MedicoesSistema $m $m } | Should -Not -Throw
    }
}
