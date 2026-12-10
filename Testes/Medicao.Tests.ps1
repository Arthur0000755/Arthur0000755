#Requires -Version 5.1
# E5: medição antes e depois (KitComum.psm1). Lê o sistema, mas não altera nada;
# os arquivos de medição ficam no TestDrive.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    Import-Module (Join-Path (Get-RaizKit) 'KitComum.psm1') -Force -DisableNameChecking

    function Initialize-Teste([switch]$Simular) {
        $script:DataDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:DataDir -ItemType Directory -Force | Out-Null
        Initialize-KitComum -DataDir $script:DataDir -BackupFile (Join-Path $script:DataDir 'backup.json') `
            -LogFile (Join-Path $script:DataDir 'log.txt') -Simular:$Simular -NaoInterativo
        $script:MedicoesFile = Join-Path $script:DataDir 'medicoes-sistema.json'
    }

    function New-MetricaTeste([string]$Id, $Valor, [string]$Melhor = 'menor', [string]$Motivo = '') {
        [pscustomobject]@{ Id = $Id; Nome = "Métrica $Id"; Valor = $Valor; Unidade = 'MB'; Melhor = $Melhor; Fonte = 'teste'; Motivo = $Motivo }
    }

    function New-MedicaoTeste([string]$Rotulo, [object[]]$Metricas, [int]$Build = 22631, [int]$Minutos = 30) {
        [pscustomobject]@{ Data = '2026-01-01T10:00:00'; Rotulo = $Rotulo; Build = $Build; MinutosLigado = $Minutos
            Segundos = 20; Metricas = $Metricas; MaioresConsumos = [pscustomobject]@{ Cpu = @(); Memoria = @() } }
    }

    $script:IdsEsperados = 'RamEmUso', 'MemoriaComprometida', 'CpuRepouso', 'FrequenciaCpu', 'GpuRepouso', 'Processos',
        'Servicos', 'ProgramasInicializacao', 'TempoBoot', 'TemperaturaAcpi', 'TemperaturaGpu', 'FrequenciaGpu'
}

Describe 'Medição (E5): cada métrica é medida ou fica indisponível' {
    It 'um número medido é gravado com 1 casa decimal e sem motivo' {
        $m = Get-Metrica 'X' 'Teste' 'MB' 'menor' 'teste' { 1234.567 }
        $m.Valor | Should -Be 1234.6
        $m.Motivo | Should -BeNullOrEmpty
    }

    It 'erro, nenhum valor, vários valores ou NaN: indisponível com o motivo, nunca zero' -ForEach @(
        @{ Caso = 'erro'; Bloco = { throw 'sem acesso' }; Motivo = 'sem acesso' }
        @{ Caso = 'nulo'; Bloco = { $null }; Motivo = 'não devolveu' }
        @{ Caso = 'vários'; Bloco = { 1; 2 }; Motivo = 'não devolveu' }
        @{ Caso = 'NaN'; Bloco = { [double]::NaN }; Motivo = 'inválido' }
    ) {
        $m = Get-Metrica 'X' 'Teste' 'MB' 'menor' 'teste' $Bloco
        $m.Valor | Should -BeNullOrEmpty
        $m.Motivo | Should -Match $Motivo
        Format-Metrica $m | Should -Be 'indisponível'
    }
}

Describe 'Medição (E5): medição real deste PC' -Tag 'Windows' {
    BeforeAll {
        Initialize-Teste
        $script:Real = Get-MedicaoSistema -Rotulo 'teste' -Segundos 3
    }

    It 'mede as 12 métricas previstas' {
        @($script:Real.Metricas.Id) | Should -Be $script:IdsEsperados
    }

    It 'toda métrica tem valor medido OU está indisponível com motivo (nunca as duas coisas)' {
        foreach ($m in $script:Real.Metricas) {
            if ($null -eq $m.Valor) { $m.Motivo | Should -Not -BeNullOrEmpty -Because "$($m.Id) está indisponível" }
            else { $m.Motivo | Should -BeNullOrEmpty -Because "$($m.Id) foi medida" }
        }
    }

    It 'RAM em uso, processos e serviços são medidos de verdade' {
        foreach ($id in 'RamEmUso', 'Processos', 'Servicos') {
            ($script:Real.Metricas | Where-Object Id -eq $id).Valor | Should -BeGreaterThan 0 -Because $id
        }
    }

    It 'guarda o contexto da medição e os maiores consumos' {
        $script:Real.Build | Should -BeGreaterThan 10000
        $script:Real.MinutosLigado | Should -BeGreaterOrEqual 0
        $script:Real.Segundos | Should -Be 3
        @($script:Real.MaioresConsumos.Memoria).Count | Should -BeGreaterThan 0
    }
}

Describe 'Medição (E5): fontes ausentes viram indisponível' -Tag 'Windows' {
    BeforeAll { Initialize-Teste }

    It 'sem contadores de GPU, sem nvidia-smi e sem evento de boot: indisponível, o resto continua' {
        Mock Start-Sleep -ModuleName KitComum { }
        # As outras classes vão para o comando real; só os contadores de GPU falham
        Mock Get-CimInstance -ModuleName KitComum { CimCmdlets\Get-CimInstance @PesterBoundParameters }
        Mock Get-CimInstance -ModuleName KitComum -ParameterFilter { $ClassName -eq 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' } {
            throw 'Classe inválida'
        }
        Mock Get-CaminhoNvidiaSmi -ModuleName KitComum { $null }
        Mock Get-WinEvent -ModuleName KitComum { throw 'Nenhum evento encontrado' }

        $m = Get-MedicaoSistema -Rotulo 'sem fontes' -Segundos 3
        $porId = @{}; foreach ($x in $m.Metricas) { $porId[$x.Id] = $x }
        foreach ($id in 'GpuRepouso', 'TemperaturaGpu', 'FrequenciaGpu', 'TempoBoot') {
            $porId[$id].Valor | Should -BeNullOrEmpty -Because $id
            $porId[$id].Motivo | Should -Not -BeNullOrEmpty -Because $id
        }
        $porId['GpuRepouso'].Motivo | Should -Match 'GPU'
        $porId['TemperaturaGpu'].Motivo | Should -Match 'nvidia-smi'
        $porId['RamEmUso'].Valor | Should -BeGreaterThan 0
    }

    Context 'tempo de boot (evento 100 do Diagnostics-Performance)' {
        BeforeEach {
            Mock Get-CimInstance -ModuleName KitComum { CimCmdlets\Get-CimInstance @PesterBoundParameters }
            Mock Get-CimInstance -ModuleName KitComum -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } {
                [pscustomobject]@{ LastBootUpTime = (Get-Date).AddHours(-1) }
            }
        }

        It 'usa a duração registrada para este boot' {
            Mock Get-WinEvent -ModuleName KitComum {
                [pscustomobject]@{ TimeCreated = (Get-Date).AddMinutes(-50) } | Add-Member -MemberType ScriptMethod -Name ToXml -PassThru -Value {
                    '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData><Data Name="BootTime">23456</Data></EventData></Event>'
                }
            }
            $m = Get-Metrica 'TempoBoot' 'Boot' 's' 'menor' 'teste' { InModuleScope KitComum { Get-TempoBootSegundos } }
            $m.Valor | Should -Be 23.5
        }

        It 'recusa o evento de um boot anterior (não mostra número velho como se fosse novo)' {
            Mock Get-WinEvent -ModuleName KitComum {
                [pscustomobject]@{ TimeCreated = (Get-Date).AddHours(-3) } | Add-Member -MemberType ScriptMethod -Name ToXml -PassThru -Value {
                    '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData><Data Name="BootTime">23456</Data></EventData></Event>'
                }
            }
            $m = Get-Metrica 'TempoBoot' 'Boot' 's' 'menor' 'teste' { InModuleScope KitComum { Get-TempoBootSegundos } }
            $m.Valor | Should -BeNullOrEmpty
            $m.Motivo | Should -Match 'ainda não registrou'
        }
    }
}

Describe 'Medição (E5): comparação antes x depois' {
    BeforeAll {
        Initialize-Teste
        $script:Antes = New-MedicaoTeste 'antes' @(
            (New-MetricaTeste 'Melhorou' 1000), (New-MetricaTeste 'Pequena' 10), (New-MetricaTeste 'Sumiu' 50),
            (New-MetricaTeste 'Info' 3000 ''), (New-MetricaTeste 'Piorou' 100), (New-MetricaTeste 'Nunca' $null 'menor' 'sem fonte'))
        $script:Depois = New-MedicaoTeste 'depois' @(
            (New-MetricaTeste 'Melhorou' 800), (New-MetricaTeste 'Pequena' 10.2), (New-MetricaTeste 'Sumiu' $null 'menor' 'sem acesso'),
            (New-MetricaTeste 'Info' 3500 ''), (New-MetricaTeste 'Piorou' 130), (New-MetricaTeste 'Nunca' $null 'menor' 'sem fonte')) -Build 26100 -Minutos 2
        $script:C = Compare-MedicoesSistema $script:Antes $script:Depois
        $script:Linha = @{}; foreach ($l in $script:C.Linhas) { $script:Linha[$l.Id] = $l }
    }

    It 'calcula diferença e percentual só do que foi medido nas duas' {
        $script:Linha['Melhorou'].Diferenca | Should -Be -200
        $script:Linha['Melhorou'].Percentual | Should -Be -20
        $script:Linha['Melhorou'].Resultado | Should -Be 'melhor'
        $script:Linha['Piorou'].Resultado | Should -Be 'pior'
        $script:Linha['Info'].Resultado | Should -Be 'informativo'
    }

    It 'menos de 5% é variação pequena, não ganho' {
        $script:Linha['Pequena'].Resultado | Should -Be 'variação pequena'
    }

    It 'métrica indisponível em qualquer lado: sem diferença e marcada como indisponível' {
        foreach ($id in 'Sumiu', 'Nunca') {
            $script:Linha[$id].Resultado | Should -Be 'indisponível'
            $script:Linha[$id].Diferenca | Should -BeNullOrEmpty
            $script:Linha[$id].Percentual | Should -BeNullOrEmpty
        }
        $script:Linha['Sumiu'].Depois | Should -Be 'indisponível'
    }

    It 'avisa quando o Windows mudou de versão ou a medição foi logo depois de ligar' {
        ($script:C.Avisos -join ' ') | Should -Match '22631 -> 26100'
        ($script:C.Avisos -join ' ') | Should -Match '2 min depois de ligar'
    }

    It 'grava o relatório comparativo com as indisponíveis identificadas' {
        $arquivo = Show-ComparacaoMedicoes $script:Antes $script:Depois 6>$null
        $arquivo | Should -Exist
        $texto = Get-Content -LiteralPath $arquivo -Raw -Encoding UTF8
        $texto | Should -Match 'Métrica Sumiu\s+50,0 MB|Métrica Sumiu\s+50.0 MB'
        $texto | Should -Match 'indisponível'
        $texto | Should -Match 'nada foi estimado'
    }
}

Describe 'Medição (E5): histórico de medições' {
    BeforeEach { Initialize-Teste }

    It 'acrescenta medições sem apagar as anteriores' {
        Save-MedicaoSistema (New-MedicaoTeste 'antes' @(New-MetricaTeste 'A' 1)) | Should -BeTrue
        Save-MedicaoSistema (New-MedicaoTeste 'depois' @(New-MetricaTeste 'A' 2)) | Should -BeTrue
        $lista = @(Get-MedicoesSistema)
        $lista.Count | Should -Be 2
        $lista[0].Rotulo | Should -Be 'antes'
        $lista[1].Metricas[0].Valor | Should -Be 2
    }

    It 'histórico ilegível: não grava por cima e preserva o arquivo' {
        Set-Content -LiteralPath $script:MedicoesFile -Value '{ corrompido' -Encoding UTF8
        $antes = Get-Content -LiteralPath $script:MedicoesFile -Raw
        Save-MedicaoSistema (New-MedicaoTeste 'nova' @(New-MetricaTeste 'A' 1)) 6>$null | Should -BeFalse
        Get-Content -LiteralPath $script:MedicoesFile -Raw | Should -Be $antes
    }

    It 'no modo simulação a medição não é gravada' {
        Initialize-Teste -Simular
        Save-MedicaoSistema (New-MedicaoTeste 'x' @(New-MetricaTeste 'A' 1)) 6>$null | Should -BeFalse
        $script:MedicoesFile | Should -Not -Exist
    }

    It 'valor indisponível continua nulo depois de gravar e reabrir' {
        [void](Save-MedicaoSistema (New-MedicaoTeste 'x' @(New-MetricaTeste 'A' $null 'menor' 'sem fonte')))
        $m = @(Get-MedicoesSistema)[0].Metricas[0]
        $m.Valor | Should -BeNullOrEmpty
        $m.Motivo | Should -Be 'sem fonte'
    }
}

Describe 'Medição (E5): frametime das medições de FPS' {
    It 'calcula frametime médio, 99% dos quadros e variação' {
        $tempos = [double[]](@(10) * 98 + @(50, 50))
        $e = Get-EstatisticasQuadros $tempos
        $e.FrametimeMedioMs | Should -Be 10.8
        $e.FrametimeP99Ms | Should -Be 50
        $e.DesvioFrametimeMs | Should -Be 5.6
    }

    It 'com menos de 10 quadros não calcula nada' {
        { Get-EstatisticasQuadros ([double[]](1..5)) } | Should -Throw '*insuficientes*'
    }
}
