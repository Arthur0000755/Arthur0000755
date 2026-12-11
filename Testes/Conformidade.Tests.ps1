#Requires -Version 5.1
# Regras do projeto (decisões aprovadas na E1), verificadas lendo o código dos scripts.
# Desde a E1 são obrigatórias: qualquer violação reprova o CI.

BeforeDiscovery {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force

    # Ajustes que só podem ser aplicados com confirmação do usuário, com resposta
    # padrão "Não" (experimentais ou dependentes de hardware).
    $ajustesConfirmados = @(
        @{ Regra = 'C3'; Valor = 'SystemResponsiveness' }
        @{ Regra = 'C3'; Valor = 'NetworkThrottlingIndex' }
        @{ Regra = 'C4'; Valor = 'GPU Priority' }
        @{ Regra = 'C4'; Valor = 'Priority' }
        @{ Regra = 'C4'; Valor = 'Scheduling Category' }
        @{ Regra = 'C4'; Valor = 'SFIO Priority' }
        @{ Regra = 'C6'; Valor = 'HwSchMode' }
        @{ Regra = 'Avançado'; Valor = 'Win32PrioritySeparation' }
        @{ Regra = 'Avançado'; Valor = 'GlobalTimerResolutionRequests' }
    )
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force

    # Chamadas Set-Reg cujo nome do valor (2º argumento) é $Valor, em todos os scripts
    function Get-GravacoesRegistro([string]$Valor) {
        foreach ($s in Get-ScriptsKit) {
            foreach ($c in (Get-ChamadasComando $s.Name 'Set-Reg')) {
                if ((Get-ArgumentoPosicional $c 1) -eq $Valor) {
                    [pscustomobject]@{ Script = $s.Name; Linha = $c.Extent.StartLineNumber; No = $c }
                }
            }
        }
    }

    # Texto do script sem comentários (para procurar chamadas de API)
    function Get-CodigoSemComentarios([string]$Nome) {
        $tokens = $null; $erros = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Get-CaminhoScript $Nome), [ref]$tokens, [ref]$erros)
        $texto = $ast.Extent.Text
        foreach ($t in ($tokens | Where-Object Kind -eq 'Comment' | Sort-Object { $_.Extent.StartOffset } -Descending)) {
            # Mantém as quebras de linha do comentário para os números de linha continuarem certos
            $quebras = ([regex]::Matches($t.Text, '\n')).Count
            $texto = $texto.Remove($t.Extent.StartOffset, $t.Extent.EndOffset - $t.Extent.StartOffset).Insert(
                $t.Extent.StartOffset, ("`n" * $quebras))
        }
        $texto
    }

    # Linhas de código (sem comentários) que casam com o padrão, como "Script linha N: texto"
    function Find-CodigoProibido([string]$Padrao) {
        foreach ($s in Get-ScriptsKit) {
            $linhas = (Get-CodigoSemComentarios $s.Name) -split "`r?`n"
            for ($i = 0; $i -lt $linhas.Count; $i++) {
                if ($linhas[$i] -match $Padrao) { '{0} linha {1}: {2}' -f $s.Name, ($i + 1), $linhas[$i].Trim() }
            }
        }
    }
}

Describe 'Conformidade: memória' -Tag 'Conformidade' {
    It 'C1: nenhum script limpa a lista de memória em espera (MemoryPurgeStandbyList / NtSetSystemInformation)' {
        Find-CodigoProibido 'NtSetSystemInformation|MemoryPurgeStandbyList|PurgeStandby' | Should -BeNullOrEmpty
    }

    It 'C2: nenhum script esvazia a memória de outros programas (EmptyWorkingSet)' {
        Find-CodigoProibido 'EmptyWorkingSet|SetProcessWorkingSetSize' | Should -BeNullOrEmpty
    }

    It 'C5: a compressão de memória só é desligada para restaurar o estado original do usuário' {
        foreach ($s in Get-ScriptsKit) {
            foreach ($c in (Get-ChamadasComando $s.Name 'Disable-MMAgent')) {
                Get-FuncaoDoNo $c | Should -Be 'Invoke-Restaurar' -Because "$($s.Name) linha $($c.Extent.StartLineNumber)"
            }
        }
    }
}

Describe 'Conformidade: segurança do Windows' -Tag 'Conformidade' {
    It 'C7: nenhum script desliga a Integridade de Memória (HVCI)' {
        foreach ($s in Get-ScriptsKit) {
            foreach ($c in (Get-ChamadasComando $s.Name 'Set-Reg')) {
                $caminho = Get-ArgumentoPosicional $c 0
                $caminho | Should -Not -Match 'HypervisorEnforcedCodeIntegrity|DeviceGuard' -Because "$($s.Name) linha $($c.Extent.StartLineNumber)"
            }
        }
    }

    It 'C7: nenhum script cria exclusões no Windows Defender' {
        foreach ($s in Get-ScriptsKit) {
            @(Get-ChamadasComando $s.Name 'Add-MpPreference').Count | Should -Be 0 -Because $s.Name
        }
    }

    It 'Nenhum script desativa o Windows Defender' {
        foreach ($s in Get-ScriptsKit) {
            foreach ($c in (Get-ChamadasComando $s.Name 'Set-MpPreference')) {
                $c.Extent.Text | Should -Not -Match '-Disable' -Because "$($s.Name) linha $($c.Extent.StartLineNumber)"
            }
            foreach ($valor in 'DisableAntiSpyware', 'DisableRealtimeMonitoring') {
                @(Get-GravacoesRegistro $valor).Count | Should -Be 0
            }
        }
    }

    It 'Nenhum script desativa permanentemente o Windows Update' {
        foreach ($s in Get-ScriptsKit) {
            foreach ($c in (Get-ChamadasComando $s.Name 'Set-InicioServico')) {
                $c.Extent.Text | Should -Not -Match "'(wuauserv|UsoSvc|WaaSMedicSvc)'" -Because "$($s.Name) linha $($c.Extent.StartLineNumber)"
            }
            @(Get-GravacoesRegistro 'NoAutoUpdate').Count | Should -Be 0
        }
    }
}

Describe 'Conformidade: ajustes sem efeito comprovado' -Tag 'Conformidade' {
    It 'C8: nenhum script altera SvcHostSplitThresholdInKB' {
        @(Get-GravacoesRegistro 'SvcHostSplitThresholdInKB') | ForEach-Object { "$($_.Script) linha $($_.Linha)" } |
            Should -BeNullOrEmpty
    }
    It 'nenhum script promete ganho de FPS sem medição (percentual ou "mais FPS")' {
        Find-CodigoProibido '(?i)(at[eé]\s+\d+\s*%|\d+\s*%\s*(a mais\s+)?de\s+FPS|mais\s+FPS)' | Should -BeNullOrEmpty
    }
}

Describe 'Conformidade: <Regra> <Valor> só com confirmação (padrão Não)' -Tag 'Conformidade' -ForEach $ajustesConfirmados {
    It 'cada gravação de <Valor> está dentro de um Confirm-Acao' {
        foreach ($g in @(Get-GravacoesRegistro $Valor)) {
            $padrao = Get-ConfirmacaoAcima $g.No
            $padrao | Should -Not -BeNullOrEmpty -Because "$($g.Script) linha $($g.Linha) grava $Valor sem perguntar"
            $padrao | Should -Not -Be '$true' -Because "$($g.Script) linha $($g.Linha): a resposta padrão precisa ser Não"
        }
    }
}

Describe 'Conformidade: funções retiradas na E1' -Tag 'Conformidade' {
    It 'as opções de desligar o HVCI e de excluir pastas no Defender não existem mais' {
        $nomes = @(Get-DefinicoesFuncao 'Otimizar-Jogos.ps1' | ForEach-Object Name)
        $nomes | Should -Not -Contain 'Set-IntegridadeMemoria'
        $nomes | Should -Not -Contain 'Add-ExclusaoDefender'
    }

    It 'o código C# da sessão não chama ntdll nem psapi (memória do sistema e de outros programas)' {
        $codigo = (Get-CodigosCSharp 'Otimizar-Jogos.ps1' | Where-Object { $_.Codigo -match 'class KitSessao' }).Codigo
        $codigo | Should -Not -BeNullOrEmpty
        $codigo | Should -Not -Match 'ntdll|psapi|AdjustTokenPrivileges'
    }

    It 'as gravações do perfil MMCSS ficam só na opção experimental do Avançado' {
        foreach ($valor in 'SystemResponsiveness', 'NetworkThrottlingIndex', 'GPU Priority', 'Priority', 'Scheduling Category', 'SFIO Priority') {
            foreach ($g in @(Get-GravacoesRegistro $valor)) {
                Get-FuncaoDoNo $g.No | Should -Be 'Set-PerfilMultimidia' -Because "$($g.Script) linha $($g.Linha)"
            }
        }
    }

    It 'o HAGS só é alterado pela opção manual do Avançado' {
        foreach ($g in @(Get-GravacoesRegistro 'HwSchMode')) {
            Get-FuncaoDoNo $g.No | Should -Be 'Set-AgendamentoGpu' -Because "$($g.Script) linha $($g.Linha)"
        }
    }
}

Describe 'Conformidade: nenhuma chamada a função inexistente em <Nome>' -Tag 'Conformidade' -ForEach @(
    @{ Nome = 'Otimizar-Jogos.ps1' }, @{ Nome = 'Otimizar-Windows.ps1' }, @{ Nome = 'Limpeza-Profunda.ps1' },
    @{ Nome = 'Diagnostico-PC.ps1' }, @{ Nome = 'Reparar-Windows.ps1' }, @{ Nome = 'Pos-Formatacao.ps1' },
    @{ Nome = 'KitComum.psm1' }
) {
    It 'toda função chamada existe no script, no módulo comum ou no Windows' {
        $definidas = @(Get-DefinicoesFuncao $Nome | ForEach-Object Name) + @(Get-DefinicoesFuncao 'KitComum.psm1' | ForEach-Object Name)
        # Comandos que só existem no Windows 10/11 cliente (o CI roda no Windows Server)
        $soCliente = @('Checkpoint-Computer', 'Enable-ComputerRestore', 'Disable-ComputerRestore', 'Get-ComputerRestorePoint')
        $ast = Get-AstScript $Nome
        $faltando = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
            ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -and $_ -match '^[A-Za-z]+-[A-Za-z]+$' } |
            Sort-Object -Unique | Where-Object {
                $definidas -notcontains $_ -and $soCliente -notcontains $_ -and -not (Get-Command $_ -ErrorAction SilentlyContinue)
            })
        $faltando | Should -BeNullOrEmpty
    }
}

Describe 'Conformidade: backup antes de alterar (E2)' -Tag 'Conformidade' {
    BeforeAll {
        $script:Otimizadores = @('Otimizar-Windows.ps1', 'Otimizar-Jogos.ps1')
        $script:Exportadas = @(Get-ChamadasComando 'KitComum.psm1' 'Export-ModuleMember' |
            ForEach-Object { $_.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) } |
            ForEach-Object Value | Where-Object { $_ -match '^[A-Za-z]+-[A-Za-z]+$' -and $_ -ne 'Export-ModuleMember' })
    }

    It 'o módulo exporta as funções de backup e registro' {
        foreach ($f in 'Set-Reg', 'Add-Backup', 'Backup-ValorRegistro', 'Import-Backup', 'Restore-EntradaRegistro') {
            $script:Exportadas | Should -Contain $f
        }
        foreach ($f in $script:Exportadas) { @(Get-DefinicoesFuncao 'KitComum.psm1' | ForEach-Object Name) | Should -Contain $f }
    }

    It 'os otimizadores importam o KitComum e não têm cópias próprias das funções dele' {
        foreach ($s in $script:Otimizadores) {
            @(Get-ChamadasComando $s 'Import-Module').Count | Should -BeGreaterThan 0 -Because $s
            $locais = @(Get-DefinicoesFuncao $s | ForEach-Object Name | Where-Object { $script:Exportadas -contains $_ })
            $locais | Should -BeNullOrEmpty -Because "$s redefine funções do módulo"
        }
    }

    It 'o módulo grava o backup ANTES de criar a chave ou o valor' {
        $texto = Get-TextoFuncoes 'KitComum.psm1' @('Set-Reg')
        $texto.IndexOf('Backup-ValorRegistro') | Should -BeLessThan $texto.IndexOf('New-ItemProperty')
        $texto.IndexOf("Kind = 'RegKeyCriada'") | Should -BeLessThan $texto.IndexOf('New-Item -Path')
    }

    It 'os otimizadores só gravam no registro pelo Set-Reg (exceto a frequência do ponto de restauração)' {
        foreach ($s in $script:Otimizadores) {
            foreach ($cmd in 'New-ItemProperty', 'Set-ItemProperty') {
                foreach ($c in (Get-ChamadasComando $s $cmd)) {
                    $c.Extent.Text | Should -Match 'SystemRestorePointCreationFrequency' -Because "$s linha $($c.Extent.StartLineNumber)"
                }
            }
        }
    }

    It 'o [R] Restaurar só arquiva o backup quando todos os itens voltaram (Invoke-RestauracaoBackup)' {
        foreach ($s in $script:Otimizadores) {
            $texto = Get-TextoFuncoes $s @('Invoke-Restaurar')
            $texto | Should -Match 'Invoke-RestauracaoBackup' -Because $s
            $texto | Should -Not -Match 'Move-BackupParaHistorico' -Because "$s arquivaria o backup mesmo com falha"
        }
        @(Get-ChamadasComando 'KitComum.psm1' 'Move-BackupParaHistorico' | ForEach-Object { Get-FuncaoDoNo $_ } | Sort-Object -Unique) |
            Should -Be @('Invoke-RestauracaoBackup')
    }

    It 'o resultado do backup é conferido antes das alterações que não são de registro' {
        foreach ($s in $script:Otimizadores) {
            foreach ($c in (Get-ChamadasComando $s 'Add-Backup')) {
                $pai = $c.Parent
                # Add-Backup solto (sem usar o resultado) é um backup que pode falhar em silêncio
                ($pai -is [System.Management.Automation.Language.PipelineAst] -and
                    ($pai.Parent -is [System.Management.Automation.Language.NamedBlockAst] -or
                     $pai.Parent -is [System.Management.Automation.Language.StatementBlockAst])) |
                    Should -BeFalse -Because "$s linha $($c.Extent.StartLineNumber) ignora o resultado do Add-Backup"
            }
        }
    }
}

Describe 'Conformidade: catálogo de ajustes (E3)' -Tag 'Conformidade' {
    BeforeAll {
        Import-Module (Join-Path (Get-RaizKit) 'KitComum.psm1') -Force -DisableNameChecking
        $script:ArquivoCatalogo = Join-Path (Get-RaizKit) 'Catalogo-Ajustes.json'
        $script:Catalogo = @(Read-ListaJson $script:ArquivoCatalogo)
        $script:Otimizadores = @('Otimizar-Windows.ps1', 'Otimizar-Jogos.ps1')
        # Chamadas Set-Reg dos otimizadores, com o ID do -Ajuste
        $script:Gravacoes = @(foreach ($s in $script:Otimizadores) {
            foreach ($c in (Get-ChamadasComando $s 'Set-Reg')) {
                [pscustomobject]@{ Script = $s; Linha = $c.Extent.StartLineNumber; No = $c; Ajuste = Get-ArgumentoNomeado $c 'Ajuste'
                    Valor = Get-ArgumentoPosicional $c 2 }
            }
        })
        # IDs passados ao Invoke-AjustesCatalogo (literais e as variáveis $ids montadas logo antes)
        $script:IdsAplicadosSemPerguntaPropria = @(foreach ($s in $script:Otimizadores) {
            foreach ($c in (Get-ChamadasComando $s 'Invoke-AjustesCatalogo')) {
                $funcao = Get-FuncaoDoNo $c
                $texto = Get-TextoFuncoes $s @($funcao)
                [regex]::Matches($texto, "'([A-Z]{3}-[A-Z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value }
            }
        }) | Sort-Object -Unique
    }

    It 'o catálogo abre no PowerShell 5.1 e é válido (ID, nível, justificativa, como medir, valores)' {
        $bytes = [System.IO.File]::ReadAllBytes($script:ArquivoCatalogo)
        ($bytes[0..2] -join ',') | Should -Be '239,187,191'
        $script:Catalogo.Count | Should -BeGreaterThan 20
        @(Test-CatalogoAjustes $script:Catalogo) | Should -BeNullOrEmpty
    }

    It 'separa os níveis: existem ajustes Comprovados, Dependentes e Experimentais' {
        foreach ($n in 'Comprovado', 'Dependente', 'Experimental') {
            @($script:Catalogo | Where-Object Nivel -eq $n).Count | Should -BeGreaterThan 0 -Because $n
        }
    }

    It 'toda gravação no registro dos otimizadores cita um ajuste do catálogo (exceto voltar ao valor original)' {
        foreach ($g in $script:Gravacoes) {
            $onde = "$($g.Script) linha $($g.Linha)"
            if (-not $g.Ajuste) {
                # Só a revisão dos ajustes retirados grava sem ID: ela volta ao valor ORIGINAL do cliente
                $g.Valor | Should -Match '^\$(p\.Destino|destino)$' -Because "$onde grava sem -Ajuste"
                continue
            }
            $a = $script:Catalogo | Where-Object Id -eq $g.Ajuste
            $a | Should -Not -BeNullOrEmpty -Because "$onde usa o ajuste $($g.Ajuste)"
            $a.Scripts | Should -Contain ($g.Script -replace '\.ps1$') -Because "$onde"
        }
    }

    It 'todo ajuste do catálogo é usado pelo script indicado (nada fica sem uso)' {
        foreach ($a in $script:Catalogo) {
            foreach ($s in @($a.Scripts)) {
                Get-Content (Get-CaminhoScript "$s.ps1") -Raw | Should -Match ([regex]::Escape("'$($a.Id)'")) -Because $a.Id
            }
        }
    }

    It 'ajuste Experimental só é gravado depois de uma pergunta com resposta padrão Não' {
        $experimentais = @($script:Catalogo | Where-Object Nivel -eq 'Experimental' | ForEach-Object Id)
        foreach ($g in @($script:Gravacoes | Where-Object { $experimentais -contains $_.Ajuste })) {
            $padrao = Get-ConfirmacaoAcima $g.No
            $padrao | Should -Not -BeNullOrEmpty -Because "$($g.Script) linha $($g.Linha) grava $($g.Ajuste) sem perguntar"
            $padrao | Should -Not -Be '$true' -Because "$($g.Script) linha $($g.Linha)"
        }
        foreach ($id in $script:IdsAplicadosSemPerguntaPropria) { $experimentais | Should -Not -Contain $id }
    }

    It 'os ajustes de hardware/experimentais do Avançado não entram na aplicação em lote' {
        $sensiveis = 'SystemResponsiveness', 'NetworkThrottlingIndex', 'GPU Priority', 'Priority', 'Scheduling Category',
            'SFIO Priority', 'HwSchMode', 'Win32PrioritySeparation', 'GlobalTimerResolutionRequests', 'MSISupported', 'PowerThrottlingOff'
        foreach ($id in $script:IdsAplicadosSemPerguntaPropria) {
            $a = $script:Catalogo | Where-Object Id -eq $id
            foreach ($i in @($a.Itens)) { $sensiveis | Should -Not -Contain $i.Name -Because "$id aplicaria $($i.Name) em lote" }
        }
    }

    It 'a documentação (Docs/Catalogo-Ajustes.md) lista todos os ajustes' {
        $doc = Get-Content (Join-Path (Get-RaizKit) 'Docs\Catalogo-Ajustes.md') -Raw -Encoding UTF8
        foreach ($a in $script:Catalogo) { $doc | Should -Match ([regex]::Escape("``$($a.Id)``")) -Because $a.Id }
    }

    It 'o catálogo não contém nada proibido pelas regras do projeto' {
        foreach ($a in $script:Catalogo) {
            foreach ($i in @($a.Itens)) {
                $onde = "$($a.Id) $($i.Path)\$($i.Name)"
                $i.Name | Should -Not -Match '^(DisableAntiSpyware|DisableRealtimeMonitoring|NoAutoUpdate|AUOptions|SvcHostSplitThresholdInKB)$' -Because $onde
                # Prefetch, SysMain e TRIM nunca são desligados pelo catálogo
                if ($i.Name -eq 'EnablePrefetcher') { $i.Value | Should -Be 3 -Because $onde }
                if ($i.Path -match 'Services\\SysMain$' -and $i.Name -eq 'Start') { $i.Value | Should -Not -Be 4 -Because $onde }
                if ($i.Name -eq 'DisableDeleteNotify') { $i.Value | Should -Be 0 -Because $onde }
                $i.Path | Should -Not -Match 'HypervisorEnforcedCodeIntegrity|DeviceGuard|Windows Defender|WindowsUpdate\\AU' -Because $onde
                if ($i.Name -eq 'HwSchMode') { $a.Id | Should -Be 'JOG-AV-HAGS' }
                if ($i.Path -match 'Multimedia\\SystemProfile') { $a.Nivel | Should -Be 'Experimental' -Because $onde }
            }
        }
    }
}

Describe 'Conformidade: medição antes e depois (E5)' -Tag 'Conformidade' {
    It 'a latência de entrada nunca recebe um número (o kit não tem como medi-la)' {
        Find-CodigoProibido 'LatenciaEntradaMs\s*=(?!\s*\$null)' | Should -BeNullOrEmpty
    }
    It 'o histórico de FPS é gravado de forma atômica (Write-ArquivoSeguro), sem Set-Content' {
        Find-CodigoProibido 'Set-Content[^|]*FpsFile' | Should -BeNullOrEmpty
        (Get-CodigoSemComentarios 'Otimizar-Jogos.ps1') | Should -Match 'Write-ArquivoSeguro \$Script:FpsFile'
    }
    It 'a medição do sistema está nos menus dos dois otimizadores' {
        foreach ($nome in 'Otimizar-Windows.ps1', 'Otimizar-Jogos.ps1') {
            @(Get-ChamadasComando $nome 'Invoke-MenuMedicao').Count | Should -BeGreaterThan 0 -Because $nome
        }
    }
    It 'toda métrica da medição do sistema passa pelo Get-Metrica (medida ou indisponível, nunca inventada)' {
        $codigo = Get-CodigoSemComentarios 'KitComum.psm1'
        $inicio = $codigo.IndexOf('$metricas = @(')
        $inicio | Should -BeGreaterThan 0
        $bloco = $codigo.Substring($inicio, $codigo.IndexOf('[pscustomobject]@{', $inicio) - $inicio)
        ([regex]::Matches($bloco, '(?m)^\s*Get-Metrica ')).Count | Should -Be 12
    }
}

Describe 'Conformidade: detecção de hardware (E6)' -Tag 'Conformidade' {
    It 'a detecção de hardware só lê o sistema (nenhuma escrita na seção E6 do módulo)' {
        $codigo = Get-CodigoSemComentarios 'KitComum.psm1'
        $inicio = $codigo.IndexOf('$Script:CodigoCpu')
        $fim = $codigo.IndexOf('Export-ModuleMember')
        $inicio | Should -BeGreaterThan 0
        $secao = $codigo.Substring($inicio, $fim - $inicio)
        $secao | Should -Not -Match '(?i)\b(Set-Reg|Set-ItemProperty|New-ItemProperty|Remove-Item|Remove-ItemProperty|New-Item|Set-Service|Stop-Service|Set-Content|Write-ArquivoSeguro)\b|powercfg|bcdedit'
    }
    It 'o MPO (OverlayTestMode) nunca é alterado pelo kit nem está no catálogo' {
        @(Get-GravacoesRegistro 'OverlayTestMode') | Should -BeNullOrEmpty
        Find-CodigoProibido 'OverlayTestMode' | Where-Object { $_ -notlike 'KitComum.psm1*' } | Should -BeNullOrEmpty
        Get-Content (Join-Path (Get-RaizKit) 'Catalogo-Ajustes.json') -Raw | Should -Not -Match 'OverlayTestMode'
    }
    It 'nenhum script força afinidade de CPU' {
        Find-CodigoProibido '(?i)ProcessorAffinity\s*=|SetProcessAffinityMask|/affinity' | Should -BeNullOrEmpty
    }
    It 'o hardware detectado está nos menus dos dois otimizadores' {
        foreach ($nome in 'Otimizar-Windows.ps1', 'Otimizar-Jogos.ps1') {
            @(Get-ChamadasComando $nome 'Show-PerfilHardware').Count | Should -BeGreaterThan 0 -Because $nome
        }
    }
}

Describe 'Conformidade: Sessão de Jogo' -Tag 'Conformidade' {
    It 'C9: a pergunta da prioridade Alta tem resposta padrão Não' {
        $perguntas = @(Get-ChamadasComando 'Otimizar-Jogos.ps1' 'Confirm-Acao' | Where-Object { $_.Extent.Text -match 'prioridade Alta' })
        $perguntas.Count | Should -BeGreaterThan 0
        foreach ($c in $perguntas) { Get-ArgumentoPosicional $c 1 | Should -Be '$false' }
    }

    It 'C9: o modo automático nunca usa prioridade Alta' {
        $chamadas = @(Get-ChamadasComando 'Otimizar-Jogos.ps1' 'Start-SessaoJogo' | Where-Object { (Get-FuncaoDoNo $_) -eq 'Start-MonitorJogos' })
        $chamadas.Count | Should -BeGreaterThan 0
        foreach ($c in $chamadas) { Get-ArgumentoPosicional $c 1 | Should -BeNullOrEmpty }
    }

    It 'C9: a prioridade Alta do jogo é opcional (não é aplicada sem condição)' {
        $ast = Get-AstScript 'Otimizar-Jogos.ps1'
        $atribuicoes = @($ast.FindAll({
            param($n)
            $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $n.Left.Extent.Text -match 'PriorityClass$' -and $n.Right.Extent.Text -match "'High'|'RealTime'"
        }, $true))
        foreach ($a in $atribuicoes) {
            Test-TemCondicaoAcima $a | Should -BeTrue -Because "linha $($a.Extent.StartLineNumber) aplica prioridade Alta sem opção"
        }
    }

    It 'Nenhum script usa prioridade Tempo Real' {
        Find-CodigoProibido "'RealTime'|PriorityClass\s*=\s*'?24'?" | Should -BeNullOrEmpty
    }

    It 'C10: a pausa do Windows Update na sessão é restaurada (Restore-Sessao reinicia os serviços)' {
        $texto = Get-TextoFuncoes 'Otimizar-Jogos.ps1' @('Restore-Sessao')
        $texto | Should -Match 'Start-Service'
    }
}

Describe 'Conformidade: antivírus (E7)' -Tag 'Conformidade' {
    It 'nenhum script baixa arquivos da internet (o PresentMon é baixado pelo técnico)' {
        Find-CodigoProibido '(?i)Invoke-WebRequest|Invoke-RestMethod|\biwr\b|\birm\b|DownloadFile|DownloadString|Start-BitsTransfer|bitsadmin|certutil' | Should -BeNullOrEmpty
    }
    # A saída do PresentMon é lida pelo próprio contador de FPS (CreateNoWindow), que fica visível
    It 'nenhum script abre janelas escondidas' {
        Find-CodigoProibido '(?i)WindowStyle\s+Hidden|\s-w\s+h(idden)?\b' | Should -BeNullOrEmpty
    }
    It 'nenhum script cria exclusões no Defender (C7)' {
        Find-CodigoProibido '(?i)Add-MpPreference|Set-MpPreference.*Exclusion' | Should -BeNullOrEmpty
    }
    It 'a tarefa do modo automático é visível, na conta do usuário, ao fazer login e sem Bypass' {
        $texto = Get-TextoFuncoes 'Otimizar-Jogos.ps1' @('Install-ModoAutomatico')
        $texto | Should -Match 'New-ScheduledTaskTrigger\s+-AtLogOn'
        $texto | Should -Not -Match '-AtStartup'
        $texto | Should -Match 'LogonType\s+Interactive'
        $texto | Should -Not -Match "(?i)'SYSTEM'|S-1-5-18|ServiceAccount"
        $texto | Should -Match 'WindowStyle Minimized'
        $texto | Should -Not -Match '(?i)Bypass'
    }
    It 'o PresentMon só é usado com a assinatura digital da Intel' {
        $texto = Get-TextoFuncoes 'Otimizar-Jogos.ps1' @('Get-PresentMon', 'Test-AssinaturaPresentMon')
        $texto | Should -Match 'Test-AssinaturaPresentMon \$local\.FullName'
        $texto | Should -Match 'Get-AuthenticodeSignature'
        $texto | Should -Match "Status -ne 'Valid'"
        $texto | Should -Match 'O=Intel Corporation'
    }
}

Describe 'Conformidade: integração com o AG Vexa (E9)' -Tag 'Conformidade' {
    It 'a prévia do AG Vexa cobre exatamente os ajustes da otimização recomendada' {
        # Ajustes do catálogo citados nas funções que o Invoke-Recomendado chama
        $def = @(Get-DefinicoesFuncao 'Otimizar-Windows.ps1' | Where-Object Name -eq 'Invoke-Recomendado')[0]
        $chamadas = @($def.Body.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
            ForEach-Object { $_.GetCommandName() } | Sort-Object -Unique)
        $chamadas.Count | Should -BeGreaterThan 0
        $texto = Get-TextoFuncoes 'Otimizar-Windows.ps1' $chamadas
        $usados = @([regex]::Matches($texto, "'(WIN-[A-Z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $ast = Get-AstScript 'Estado-Kit.ps1'
        $lista = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$Script:IdsRecomendado' }, $true)
        $lista | Should -Not -BeNullOrEmpty
        $previa = @([regex]::Matches($lista.Right.Extent.Text, "'(WIN-[A-Z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $previa | Should -Be $usados
    }
    It 'o Estado-Kit.ps1 só lê: modo simulação e nenhuma chamada que grave no sistema' {
        $texto = Get-CodigoSemComentarios 'Estado-Kit.ps1'
        $texto | Should -Match 'Initialize-KitComum[^\r\n]*`?\s*[^\r\n]*-Simular'
        $texto | Should -Not -Match '(?i)\b(Set-Reg|Add-Backup|Save-Backup|Import-Backup|Invoke-Restaura\w*|Set-ItemProperty|New-ItemProperty|Remove-Item|Remove-ItemProperty|Set-Service|Stop-Service)\b'
        # A única gravação é o arquivo de saída pedido pelo AG Vexa
        @([regex]::Matches($texto, 'Write-ArquivoSeguro')).Count | Should -Be 1
    }
    It 'o Get-EstadoKit não grava nada (lê o backup direto, sem o Import-Backup)' {
        $ast = Get-AstScript 'KitComum.psm1'
        $f = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-EstadoKit' }, $true)
        $f | Should -Not -BeNullOrEmpty
        $f.Extent.Text | Should -Not -Match '(?i)\b(Import-Backup|Save-Backup|Add-Backup|Write-ArquivoSeguro|Add-RegistroDiario|Set-Reg|Set-ItemProperty|New-Item|Remove-Item|Copy-Item|Move-Item)\b'
    }
    It 'a restauração por parâmetro repassa -Grupo e -Categoria e indica restauração incompleta (<_>)' -ForEach @('Otimizar-Windows.ps1', 'Otimizar-Jogos.ps1') {
        $ast = Get-AstScript $_
        # O bloco principal (não o da reabertura como administrador, que só repassa o parâmetro)
        $bloco = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$Restaurar' -and
                -not (Get-FuncaoDoNo $n) -and $n.Extent.Text -match 'Invoke-Restaurar' }, $true)
        $bloco | Should -Not -BeNullOrEmpty
        $texto = $bloco.Extent.Text
        $texto | Should -Match '\$filtro\.Grupo = \$Grupo'
        $texto | Should -Match '\$filtro\.Categoria = \$Categoria'
        $texto | Should -Match 'Invoke-Restaurar @filtro'
        $texto | Should -Match 'Completo\) \{ exit 1 \}'
    }
}

Describe 'Conformidade: documentação das alterações fora do catálogo (E10)' -Tag 'Conformidade' {
    BeforeAll {
        $script:DocAlteracoes = Get-Content (Join-Path (Get-RaizKit) 'Docs\Alteracoes-do-Kit.md') -Raw -Encoding UTF8

        # Textos de uma lista "$Script:Nome = ..." do script (chaves, se for tabela)
        function Get-ItensLista([string]$Arquivo, [string]$Variavel) {
            $ast = Get-AstScript $Arquivo
            $atrib = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $n.Left.Extent.Text -eq $Variavel }, $true)
            if (-not $atrib) { throw "$Variavel não encontrada em $Arquivo" }
            $tabela = $atrib.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)
            if ($tabela) { return @($tabela.KeyValuePairs | ForEach-Object { $_.Item1.Value }) }
            @($atrib.Right.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) |
                ForEach-Object Value)
        }
    }

    It 'lista cada item de <Variavel> (<Arquivo>)' -ForEach @(
        @{ Arquivo = 'Otimizar-Windows.ps1'; Variavel = '$Script:ServicosDesativar' }
        @{ Arquivo = 'Otimizar-Windows.ps1'; Variavel = '$Script:ServicosManual' }
        @{ Arquivo = 'Otimizar-Windows.ps1'; Variavel = '$Script:TarefasDesativar' }
        @{ Arquivo = 'Otimizar-Windows.ps1'; Variavel = '$Script:Bloatware' }
        @{ Arquivo = 'Otimizar-Jogos.ps1'; Variavel = '$Script:AppsSegundoPlano' }
        @{ Arquivo = 'Otimizar-Jogos.ps1'; Variavel = '$servicos' }
    ) {
        $itens = @(Get-ItensLista $Arquivo $Variavel)
        $itens.Count | Should -BeGreaterThan 0
        foreach ($i in $itens) { $script:DocAlteracoes | Should -Match ([regex]::Escape("``$i``")) -Because "$Variavel contém $i" }
    }

    It 'lista os serviços opcionais e os tipos de backup que não são de registro' {
        foreach ($s in 'Spooler', 'WSearch', 'SysMain', 'PowerPlan', 'Fsutil', 'Task', 'PageFile', 'MMAgent', 'ScheduledTask', 'DefenderExclusion') {
            $script:DocAlteracoes | Should -Match ([regex]::Escape("``$s``")) -Because $s
        }
    }

    It 'o nome da tarefa do modo automático é o mesmo do script' {
        $nome = @(Get-ItensLista 'Otimizar-Jogos.ps1' '$Script:NomeTarefa')[0]
        $script:DocAlteracoes | Should -Match ([regex]::Escape("``$nome``"))
    }

    It 'o README aponta para a página' {
        Get-Content (Join-Path (Get-RaizKit) 'README.md') -Raw -Encoding UTF8 | Should -Match ([regex]::Escape('Docs/Alteracoes-do-Kit.md'))
    }

    It 'o plano Desempenho Máximo (Ultimate) nunca é escolhido em notebook' {
        $ultimate = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
        $funcao = Get-DefinicoesFuncao 'Otimizar-Jogos.ps1' | Where-Object Name -eq 'Set-PlanoEnergiaJogos'
        $se = $funcao.Body.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and
                $n.Clauses[0].Item1.Extent.Text -eq '$notebook' }, $true)
        $se | Should -Not -BeNullOrEmpty
        $se.Clauses[0].Item2.Extent.Text | Should -Not -Match $ultimate
        $se.ElseClause.Extent.Text | Should -Match $ultimate
        foreach ($s in Get-ScriptsKit) {
            if ($s.Name -eq 'Otimizar-Jogos.ps1') { continue }
            Get-CodigoSemComentarios $s.Name | Should -Not -Match $ultimate -Because $s.Name
        }
    }

    It 'nenhum script desliga o TRIM (DisableDeleteNotify 1)' {
        @(Find-CodigoProibido 'DisableDeleteNotify[''"]?\s+1\b') | Should -BeNullOrEmpty
    }
}
