#Requires -Version 5.1
# E9: o Estado-Kit.ps1 (lido pelo AG Vexa) de ponta a ponta, numa pasta de dados de
# teste. É o único script do kit que estes testes executam inteiro: ele só lê o
# sistema, não pede administrador e não altera nada.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    $script:ScriptEstado = Join-Path (Get-RaizKit) 'Estado-Kit.ps1'

    # Roda o script num processo separado do Windows PowerShell, como o AG Vexa faz
    function Invoke-EstadoKit([string]$DataDir) {
        $saida = Join-Path $TestDrive ('saida-{0}\estado.json' -f [guid]::NewGuid().ToString('N'))
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:ScriptEstado -Saida $saida -DataDir $DataDir | Out-Null
        [pscustomobject]@{
            Codigo = $LASTEXITCODE
            Arquivo = $saida
            Texto = $(if (Test-Path $saida) { [IO.File]::ReadAllText($saida) } else { '' })
        }
    }

    function Get-RetratoPasta([string]$Pasta) {
        @(Get-ChildItem -LiteralPath $Pasta -File | Sort-Object Name | ForEach-Object { '{0}={1}' -f $_.Name, (Get-FileHash $_.FullName).Hash })
    }

    function Write-Json([string]$Arquivo, $Objeto) {
        [IO.File]::WriteAllText($Arquivo, (ConvertTo-Json -InputObject $Objeto -Depth 5), (New-Object Text.UTF8Encoding($true)))
    }
}

Describe 'Estado-Kit.ps1 com backup, diário e um backup ilegível' -Tag 'Windows' {
    BeforeAll {
        $script:Dados = Join-Path $TestDrive 'dados'
        New-Item -Path $script:Dados -ItemType Directory | Out-Null
        Write-Json (Join-Path $script:Dados 'backup.json') @(
            # Formato atual (com o ID do catálogo)
            [pscustomobject]@{ Kind = 'Registry'; Path = 'HKCU:\Software\AGVexaTestes\Visual'; Name = 'A'; Existed = $true; Value = 1; Type = 'DWord'; Ajuste = 'WIN-VIS-EFEITOS' }
            [pscustomobject]@{ Kind = 'Registry'; Path = 'HKCU:\Software\AGVexaTestes\Visual'; Name = 'B'; Existed = $false; Value = $null; Type = 'DWord'; Ajuste = 'WIN-VIS-EFEITOS' }
            # Versão anterior (sem ID): ligada ao catálogo pelo caminho
            [pscustomobject]@{ Kind = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'AllowTelemetry'; Existed = $true; Value = 3; Type = 'DWord' }
            [pscustomobject]@{ Kind = 'Task'; Path = '\Microsoft\Windows\Teste\'; Name = 'Tarefa'; Value = 'Ready' }
        )
        [IO.File]::WriteAllText((Join-Path $script:Dados 'backup-jogos.json'), '{ corrompido', (New-Object Text.UTF8Encoding($true)))
        Write-Json (Join-Path $script:Dados 'diario-alteracoes.json') @(
            [pscustomobject]@{ Data = '2026-12-01T10:00:00'; Script = 'Otimizar-Windows'; Acao = 'Alterado'; Ajuste = 'WIN-VIS-EFEITOS'; Kind = 'Registry'; Path = 'HKCU:\X'; Name = 'A'; Antes = '1'; Depois = '0'; Type = 'DWord'; Erro = $null }
            [pscustomobject]@{ Data = '2026-12-01T10:05:00'; Script = 'Otimizar-Windows'; Acao = 'Restaurado'; Ajuste = 'WIN-VIS-EFEITOS'; Kind = 'Registry'; Path = 'HKCU:\X'; Name = 'A'; Antes = '(não existe)'; Depois = '1'; Type = 'DWord'; Erro = $null }
            [pscustomobject]@{ Data = '2026-12-02T09:00:00'; Script = 'Otimizar-Jogos'; Acao = 'Alterado'; Ajuste = ''; Kind = 'PowerPlan'; Path = 'powercfg'; Name = ''; Antes = 'guid'; Depois = '(não existe)'; Type = $null; Erro = $null }
        )
        $script:Antes = Get-RetratoPasta $script:Dados
        $script:Resultado = Invoke-EstadoKit $script:Dados
        $script:Estado = $script:Resultado.Texto | ConvertFrom-Json
        $script:Windows = $script:Estado.Scripts | Where-Object Script -eq 'Otimizar-Windows'
        $script:Jogos = $script:Estado.Scripts | Where-Object Script -eq 'Otimizar-Jogos'
    }

    It 'termina com código 0 e grava o JSON (versão 1, build do Windows)' {
        $script:Resultado.Codigo | Should -Be 0
        $script:Estado.Versao | Should -Be 1
        $script:Estado.Build | Should -BeGreaterThan 10000
    }

    It 'não altera NADA na pasta de dados (nem a cópia de importação do backup antigo)' {
        Get-RetratoPasta $script:Dados | Should -Be $script:Antes
    }

    It 'agrupa o backup por ajuste do catálogo, com o valor original de cada item' {
        $script:Windows.Legivel | Should -BeTrue
        $g = $script:Windows.Grupos | Where-Object Ajuste -eq 'WIN-VIS-EFEITOS'
        $g.Grupo | Should -Be 'WIN-VIS-EFEITOS - Animações e transparência'
        $g.Quantidade | Should -Be 2
        $g.Nivel | Should -Not -BeNullOrEmpty
        ($g.Itens | Where-Object Item -like '*\A').Original | Should -Be '1'
        ($g.Itens | Where-Object Item -like '*\B').Original | Should -Be '(não existia)'
    }

    It 'liga a entrada de versão anterior ao ajuste do catálogo e classifica as tarefas' {
        ($script:Windows.Grupos | Where-Object Ajuste -eq 'WIN-PRIV-TELEMETRIA').Quantidade | Should -Be 1
        ($script:Windows.Grupos | Where-Object Grupo -like 'Task *').Categoria | Should -Be 'Tarefas agendadas'
    }

    It 'informa o backup ilegível sem inventar grupos' {
        $script:Jogos.Existe | Should -BeTrue
        $script:Jogos.Legivel | Should -BeFalse
        $script:Jogos.Erro | Should -Not -BeNullOrEmpty
        @($script:Jogos.Grupos).Count | Should -Be 0
    }

    It 'traz o diário com data, script, ação, item, antes e depois' {
        @($script:Estado.Diario).Count | Should -Be 3
        $script:Estado.Diario[1].Acao | Should -Be 'Restaurado'
        $script:Estado.Diario[1].Item | Should -Be 'HKCU:\X\A'
        $script:Estado.Diario[2].Item | Should -Be 'powercfg'
    }

    It 'a prévia só tem ajustes da otimização recomendada, com valor atual, novo e situação' {
        @($script:Estado.Previa).Count | Should -BeGreaterThan 0
        foreach ($l in $script:Estado.Previa) {
            $l.Id | Should -Match '^WIN-'
            $l.Situacao | Should -Match '^(Alterar|Já aplicado|Pulado)'
            $l.Atual | Should -Not -BeNullOrEmpty
            $l.Novo | Should -Not -BeNullOrEmpty
            $l.Nivel | Should -Not -Be 'Experimental'
        }
    }

    It 'listas vazias ou de 1 item continuam listas no JSON (o AG Vexa lê com DataContract)' {
        $script:Resultado.Texto | Should -Match '"Grupos":\s*\[\s*\]'
        # O grupo da tarefa tem 1 item: precisa sair como lista
        foreach ($m in [regex]::Matches($script:Resultado.Texto, '"Itens":\s*(.)')) { $m.Groups[1].Value | Should -Be '[' }
    }
}

Describe 'Estado-Kit.ps1 num PC sem nada do kit' -Tag 'Windows' {
    It 'gera o estado vazio sem erro (e o diário de 1 linha sai como lista)' {
        $vazio = Join-Path $TestDrive 'vazio'
        New-Item -Path $vazio -ItemType Directory | Out-Null
        $r = Invoke-EstadoKit $vazio
        $r.Codigo | Should -Be 0
        $e = $r.Texto | ConvertFrom-Json
        @($e.Scripts | Where-Object Existe).Count | Should -Be 0
        $r.Texto | Should -Match '"Diario":\s*\[\s*\]'

        Write-Json (Join-Path $vazio 'diario-alteracoes.json') @(
            [pscustomobject]@{ Data = '2026-12-01T10:00:00'; Script = 'Otimizar-Jogos'; Acao = 'Alterado'; Ajuste = ''; Kind = 'Registry'; Path = 'HKCU:\X'; Name = 'A'; Antes = '1'; Depois = '0' }
        )
        $r = Invoke-EstadoKit $vazio
        $r.Texto | Should -Match '"Diario":\s*\['
    }
}
