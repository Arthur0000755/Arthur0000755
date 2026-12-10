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
    @{ Nome = 'Diagnostico-PC.ps1' }, @{ Nome = 'Reparar-Windows.ps1' }, @{ Nome = 'Pos-Formatacao.ps1' }
) {
    It 'toda função chamada existe no script ou no Windows' {
        $definidas = @(Get-DefinicoesFuncao $Nome | ForEach-Object Name)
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
