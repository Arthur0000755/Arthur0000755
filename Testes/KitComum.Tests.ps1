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

Describe 'KitComum: catálogo de ajustes' -Tag 'Windows' {
    BeforeAll {
        # Grava um catálogo de teste apontando para a chave de teste e prepara o módulo
        function New-CatalogoTeste([string]$Chave, $Ajustes) {
            $arquivo = Join-Path $script:DataDir 'catalogo.json'
            [System.IO.File]::WriteAllText($arquivo, (ConvertTo-Json -InputObject @($Ajustes) -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
            Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo -Catalogo $arquivo
        }
        function New-AjusteTeste([string]$Id, [string]$Nivel, $Itens, [int]$Build = 0) {
            [pscustomobject]@{ Id = $Id; Scripts = @('Teste'); Categoria = 'Teste'; Titulo = "Ajuste $Id"; Nivel = $Nivel
                BuildMinimo = $Build; Justificativa = 'motivo de teste'; ComoMedir = 'medição de teste'; Itens = @($Itens) }
        }
    }
    BeforeEach {
        Initialize-Teste
        $chave = New-ChaveTeste
        $catalogo = @(
            New-AjusteTeste 'TST-FIXO' 'Comprovado' @(
                [pscustomobject]@{ Path = $chave; Name = 'A'; Value = 1; Type = 'DWord' }
                [pscustomobject]@{ Path = $chave; Name = 'B'; Value = 'x'; Type = 'String' })
            New-AjusteTeste 'TST-VARIAVEL' 'Dependente' @(
                [pscustomobject]@{ Path = "$chave\*\Sub"; Name = 'V'; Valores = @(3, 6); Type = 'DWord' })
            New-AjusteTeste 'TST-NOVO' 'Comprovado' @([pscustomobject]@{ Path = $chave; Name = 'N'; Value = 1; Type = 'DWord' }) 99999
            New-AjusteTeste 'TST-EXPERIMENTAL' 'Experimental' @([pscustomobject]@{ Path = $chave; Name = 'E'; Value = 1; Type = 'DWord' })
        )
        New-CatalogoTeste $chave $catalogo
    }

    It 'Test-CatalogoAjustes aponta os erros de um catálogo' {
        $ruins = @(
            New-AjusteTeste 'TST-A' 'Talvez' @([pscustomobject]@{ Path = 'HKU:\X'; Name = 'A'; Value = 1; Type = 'DWord' })
            New-AjusteTeste 'TST-A' 'Comprovado' @([pscustomobject]@{ Path = 'HKCU:\X'; Name = 'A'; Value = 'abc'; Type = 'DWord' })
            New-AjusteTeste 'TST-B' 'Comprovado' @([pscustomobject]@{ Path = 'HKCU:\X'; Name = 'A'; Value = 1; Valores = @(1); Type = 'DWord' })
        )
        $ruins[2].Justificativa = ''
        $problemas = @(Test-CatalogoAjustes $ruins) -join "`n"
        $problemas | Should -Match "nível 'Talvez'"
        $problemas | Should -Match 'fora de HKLM/HKCU'
        $problemas | Should -Match 'ID repetido: TST-A'
        $problemas | Should -Match "valor 'abc' não cabe em DWord"
        $problemas | Should -Match 'use só um entre Value, Valores e ValorDinamico'
        $problemas | Should -Match 'TST-B: falta Justificativa'
        @(Test-CatalogoAjustes $catalogo).Count | Should -Be 0
    }

    It 'Set-Reg -Ajuste grava o valor do catálogo e guarda o ID no backup' {
        Set-Reg $chave 'A' 1 -Ajuste 'TST-FIXO' -PassThru | Should -BeTrue
        Get-Valor $chave 'A' | Should -Be 1
        (Get-EntradaBackup 'Registry' $chave 'A').Ajuste | Should -Be 'TST-FIXO'
        (@(Read-ListaJson $script:BackupFile) | Where-Object Name -eq 'A').Ajuste | Should -Be 'TST-FIXO'
    }

    It 'Set-Reg -Ajuste recusa valor, nome ou tipo diferentes do catálogo e ID inexistente' {
        Set-Reg $chave 'A' 2 -Ajuste 'TST-FIXO' -PassThru | Should -BeFalse
        Set-Reg $chave 'Outro' 1 -Ajuste 'TST-FIXO' -PassThru | Should -BeFalse
        Set-Reg $chave 'B' 'x' 'ExpandString' -Ajuste 'TST-FIXO' -PassThru | Should -BeFalse
        Set-Reg $chave 'A' 1 -Ajuste 'TST-NAO-EXISTE' -PassThru | Should -BeFalse
        (Get-Item $chave).GetValueNames().Count | Should -Be 0
        @(Get-EntradasBackup).Count | Should -Be 0
        Get-Content $script:LogFile -Raw | Should -Match 'não corresponde ao ajuste TST-FIXO'
    }

    It 'item variável: aceita caminho com * e só os valores da lista; marca a chave criada' {
        $sub = "$chave\jogo.exe\Sub"
        Set-Reg $sub 'V' 6 -Ajuste 'TST-VARIAVEL' -PassThru | Should -BeTrue
        Set-Reg $sub 'V' 5 -Ajuste 'TST-VARIAVEL' -PassThru | Should -BeFalse
        Get-Valor $sub 'V' | Should -Be 6
        (Get-EntradaBackup 'RegKeyCriada' "$chave\jogo.exe" '').Ajuste | Should -Be 'TST-VARIAVEL'
    }

    It 'aplica o build mínimo do catálogo' {
        Set-Reg $chave 'N' 1 -Ajuste 'TST-NOVO' -PassThru | Should -BeFalse
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'N'
    }

    It 'a prévia mostra cada item com o valor atual, o novo e a situação' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        New-ItemProperty -Path $chave -Name 'B' -Value 5 -PropertyType DWord | Out-Null
        $previa = @(Get-PreviaAjustes 'TST-FIXO', 'TST-NOVO')
        ($previa | Where-Object Name -eq 'A').Situacao | Should -Be 'Já aplicado'
        ($previa | Where-Object Name -eq 'B').Situacao | Should -Be 'Pulado (tipo atual DWord)'
        ($previa | Where-Object Name -eq 'N').Situacao | Should -Match 'Pulado \(exige build 99999\)'
        Remove-ItemProperty -Path $chave -Name 'B'
        ($(Get-PreviaAjustes 'TST-FIXO') | Where-Object Name -eq 'B').Situacao | Should -Be 'Alterar'
        Show-PreviaAjustes 'TST-FIXO' 6>$null | Should -Be 1
        $log = Get-Content $script:LogFile -Raw
        $log | Should -Match '\[Comprovado\] Ajuste TST-FIXO \(TST-FIXO\)'
        $log | Should -Match 'Por quê: motivo de teste'
        $log | Should -Match ([regex]::Escape("$chave\B: (não existe) -> x  [Alterar]"))
    }

    It 'Invoke-AjustesCatalogo mostra a prévia, pergunta e grava só o que precisa' {
        New-ItemProperty -Path $chave -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        Invoke-AjustesCatalogo -Ids 'TST-FIXO' 6>$null | Should -Be 1
        Get-Valor $chave 'B' | Should -Be 'x'
        @(Get-EntradasBackup).Count | Should -Be 1   # A já estava certo: nem backup
        Invoke-AjustesCatalogo -Ids 'TST-FIXO' 6>$null | Should -Be 0
        Get-Content $script:LogFile -Raw | Should -Match 'Nada a alterar'
    }

    It 'Invoke-AjustesCatalogo respeita o Não do técnico' {
        Mock Confirm-Acao -ModuleName KitComum { $false }
        Invoke-AjustesCatalogo -Ids 'TST-FIXO' 6>$null | Should -Be 0
        (Get-Item $chave).GetValueNames().Count | Should -Be 0
        Should -Invoke Confirm-Acao -ModuleName KitComum -Times 1 -Exactly
    }

    It 'ajuste experimental: recusado sem -PermitirExperimental e com resposta padrão Não' {
        Invoke-AjustesCatalogo -Ids 'TST-EXPERIMENTAL' 6>$null | Should -Be 0
        Get-Content $script:LogFile -Raw | Should -Match 'experimental exige confirmação própria'
        Mock Confirm-Acao -ModuleName KitComum { $Padrao }
        Invoke-AjustesCatalogo -Ids 'TST-EXPERIMENTAL' -PermitirExperimental 6>$null | Should -Be 0
        Should -Invoke Confirm-Acao -ModuleName KitComum -Times 1 -Exactly -ParameterFilter { $Padrao -eq $false }
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'E'
    }

    It 'ID fora do catálogo: nada é aplicado' {
        Invoke-AjustesCatalogo -Ids 'TST-FIXO', 'TST-NAO-EXISTE' 6>$null | Should -Be 0
        (Get-Item $chave).GetValueNames().Count | Should -Be 0
    }

    It 'catálogo inválido ou ausente: nada é aplicado' {
        Set-Content -Path (Join-Path $script:DataDir 'catalogo.json') -Value '[{"Id":"x"}]' -Encoding UTF8
        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo `
            -Catalogo (Join-Path $script:DataDir 'catalogo.json')
        Set-Reg $chave 'A' 1 -Ajuste 'TST-FIXO' -PassThru | Should -BeFalse
        Get-Content $script:LogFile -Raw | Should -Match 'Catálogo de ajustes inválido'
        Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo `
            -Catalogo (Join-Path $script:DataDir 'nao-existe.json')
        Invoke-AjustesCatalogo -Ids 'TST-FIXO' 6>$null | Should -Be 0
        (Get-Item $chave).GetValueNames().Count | Should -Be 0
    }
}

Describe 'KitComum: diário de alterações e restauração por item ou categoria (E4)' -Tag 'Windows' {
    BeforeAll {
        function New-CatalogoE4([string]$Chave) {
            $ajustes = @(
                [pscustomobject]@{ Id = 'TST-PRIV'; Scripts = @('Teste'); Categoria = 'Privacidade'; Titulo = 'Privacidade de teste'
                    Nivel = 'Comprovado'; BuildMinimo = 0; Justificativa = 'j'; ComoMedir = 'm'
                    Itens = @([pscustomobject]@{ Path = $Chave; Name = 'P1'; Value = 1; Type = 'DWord' }
                              [pscustomobject]@{ Path = $Chave; Name = 'P2'; Value = 1; Type = 'DWord' }) }
                [pscustomobject]@{ Id = 'TST-VIS'; Scripts = @('Teste'); Categoria = 'Efeitos visuais'; Titulo = 'Visual de teste'
                    Nivel = 'Dependente'; BuildMinimo = 0; Justificativa = 'j'; ComoMedir = 'm'
                    Itens = @([pscustomobject]@{ Path = "$Chave\Nova"; Name = 'V1'; Value = 'x'; Type = 'String' }) }
            )
            $arquivo = Join-Path $script:DataDir 'catalogo.json'
            [System.IO.File]::WriteAllText($arquivo, (ConvertTo-Json -InputObject $ajustes -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
            Initialize-KitComum -DataDir $script:DataDir -BackupFile $script:BackupFile -LogFile $script:LogFile -NaoInterativo `
                -Catalogo $arquivo -Origem 'Teste'
        }
        # Restauração de teste: desfaz as entradas de registro de verdade
        $script:RestaurarRegistro = { param($e) [void](Restore-EntradaRegistro $e) }
    }
    BeforeEach {
        Initialize-Teste
        $chave = New-ChaveTeste
        New-CatalogoE4 $chave
        New-ItemProperty -Path $chave -Name 'P1' -Value 0 -PropertyType DWord | Out-Null
        Invoke-AjustesCatalogo -Ids 'TST-PRIV', 'TST-VIS' 6>$null | Should -Be 3
    }

    It 'o diário registra cada alteração: data, script, ajuste, valor antes e depois' {
        $diario = @(Get-DiarioAlteracoes)
        $diario.Count | Should -Be 3
        $p1 = $diario | Where-Object Name -eq 'P1'
        $p1.Acao | Should -Be 'Alterado'
        $p1.Script | Should -Be 'Teste'
        $p1.Ajuste | Should -Be 'TST-PRIV'
        $p1.Antes | Should -Be '0'
        $p1.Depois | Should -Be '1'
        $p1.Data | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$'
        ($diario | Where-Object Name -eq 'P2').Antes | Should -Be '(não existe)'
    }

    It 'as entradas do backup têm categoria e grupo do catálogo' {
        $e = Get-EntradaBackup 'Registry' $chave 'P1'
        Get-CategoriaEntrada $e | Should -Be 'Privacidade'
        Get-GrupoEntrada $e | Should -Be 'TST-PRIV - Privacidade de teste'
        Get-CategoriaEntrada ([pscustomobject]@{ Kind = 'Task'; Path = '\X\'; Name = 'Y' }) | Should -Be 'Tarefas agendadas'
        Get-CategoriaEntrada ([pscustomobject]@{ Kind = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\DiagTrack'; Name = 'Start' }) |
            Should -Be 'Serviços'
    }

    It 'restaura por item: só o ajuste escolhido volta e o resto continua no backup' {
        $r = Invoke-RestauracaoBackup -Restaurar $script:RestaurarRegistro -Prefixo 'backup-restaurado' -Grupo 'TST-PRIV - Privacidade de teste'
        $r.Completo | Should -BeTrue
        $r.Total | Should -Be 2
        Get-Valor $chave 'P1' | Should -Be 0
        (Get-Item $chave).GetValueNames() | Should -Not -Contain 'P2'
        Get-Valor "$chave\Nova" 'V1' | Should -Be 'x'
        # O backup ficou só com o ajuste visual (valor + chave criada), no disco e na memória
        $disco = @(Read-ListaJson $script:BackupFile)
        @($disco | ForEach-Object Ajuste | Sort-Object -Unique) | Should -Be @('TST-VIS')
        @(Get-EntradasBackup).Count | Should -Be $disco.Count
        @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-parcial-*.json').Count | Should -Be 1
        @(Get-DiarioAlteracoes | Where-Object Acao -eq 'Restaurado').Count | Should -Be 2
    }

    It 'restaura por categoria e, quando o backup esvazia, arquiva o arquivo' {
        $r = Invoke-RestauracaoBackup -Restaurar $script:RestaurarRegistro -Prefixo 'backup-restaurado' -Categoria 'Efeitos visuais'
        $r.Completo | Should -BeTrue
        Test-Path "$chave\Nova" | Should -BeFalse   # chave criada pelo ajuste, apagada
        Get-Valor $chave 'P1' | Should -Be 1         # outra categoria: continua aplicada
        $r = Invoke-RestauracaoBackup -Restaurar $script:RestaurarRegistro -Prefixo 'backup-restaurado' -Categoria 'Privacidade'
        $r.Completo | Should -BeTrue
        Test-Path $script:BackupFile | Should -BeFalse
        @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-2*.json').Count | Should -Be 1
    }

    It 'restauração por item com falha: nada sai do backup' {
        $hash = (Get-FileHash $script:BackupFile).Hash
        $falha = { param($e) if ($e.Name -eq 'P2') { throw 'falha simulada' }; [void](Restore-EntradaRegistro $e) }
        $r = Invoke-RestauracaoBackup -Restaurar $falha -Prefixo 'backup-restaurado' -Categoria 'Privacidade'
        $r.Completo | Should -BeFalse
        (Get-FileHash $script:BackupFile).Hash | Should -Be $hash
        @(Get-ChildItem $script:DataDir -Filter 'backup-restaurado-parcial-*.json').Count | Should -Be 0
        @(Get-DiarioAlteracoes | Where-Object Acao -eq 'FalhaRestauracao').Name | Should -Be 'P2'
    }

    It 'escolha que não corresponde a nada: não restaura nem mexe no backup' {
        $hash = (Get-FileHash $script:BackupFile).Hash
        $r = Invoke-RestauracaoBackup -Restaurar $script:RestaurarRegistro -Prefixo 'backup-restaurado' -Categoria 'Não existe'
        $r.Total | Should -Be 0
        (Get-FileHash $script:BackupFile).Hash | Should -Be $hash
    }

    It 'backup de versão anterior: importa, liga ao catálogo e guarda uma cópia intacta' {
        $antigo = @(
            [pscustomobject]@{ Kind = 'Registry'; Path = $chave; Name = 'P1'; Existed = $true; Value = 7; Type = 'DWord' }
            [pscustomobject]@{ Kind = 'RegKeyCriada'; Path = "$chave\Nova"; Name = '' }
            [pscustomobject]@{ Kind = 'Registry'; Path = $chave; Name = 'ForaDoCatalogo'; Existed = $false; Value = $null; Type = $null }
            [pscustomobject]@{ Kind = 'Task'; Path = '\X\'; Name = 'Y'; Value = 'Enabled' }
        )
        Initialize-Teste
        New-CatalogoE4 $chave
        [System.IO.File]::WriteAllText($script:BackupFile, (ConvertTo-Json -InputObject $antigo -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
        $hash = (Get-FileHash $script:BackupFile).Hash
        Import-Backup | Should -BeTrue
        (Get-EntradaBackup 'Registry' $chave 'P1').Ajuste | Should -Be 'TST-PRIV'
        (Get-EntradaBackup 'RegKeyCriada' "$chave\Nova" '').Ajuste | Should -Be 'TST-VIS'
        (Get-EntradaBackup 'Registry' $chave 'ForaDoCatalogo').PSObject.Properties.Name | Should -Not -Contain 'Ajuste'
        $copia = Join-Path $script:DataDir 'backup.antes-e4.json'
        (Get-FileHash $copia).Hash | Should -Be $hash
        # Nada se perde ao gravar de novo: as 4 entradas antigas continuam, com o valor original
        Add-Backup @{ Kind = 'Task'; Path = '\X\'; Name = 'Z'; Value = 'Enabled' } | Should -BeTrue
        $disco = @(Read-ListaJson $script:BackupFile)
        $disco.Count | Should -Be 5
        ($disco | Where-Object Name -eq 'P1').Value | Should -Be 7
        (Get-FileHash $copia).Hash | Should -Be $hash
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
