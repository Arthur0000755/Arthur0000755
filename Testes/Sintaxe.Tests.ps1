#Requires -Version 5.1
# Testes estáticos: os scripts precisam abrir no Windows PowerShell 5.1 sem erro.
# Nenhum script do kit é executado aqui.

BeforeDiscovery {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    $scripts = @(Get-ScriptsKit | ForEach-Object { @{ Nome = $_.Name; Caminho = $_.FullName } })
    $arquivosBat = @(Get-ChildItem -Path (Get-RaizKit) -Filter '*.bat' -File -Recurse |
        Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } |
        ForEach-Object { @{ Nome = $_.Name; Caminho = $_.FullName } })

    # Parâmetros que o AG Vexa (Ferramentas.cs), o Iniciar.bat e o Pos-Formatacao usam.
    # Se um deles sumir, o botão do programa para de funcionar.
    $interface = @(
        @{ Nome = 'Diagnostico-PC.ps1';   Parametros = @('Pasta', 'NaoAbrir') }
        @{ Nome = 'Otimizar-Windows.ps1'; Parametros = @('Recomendado', 'RemoverApps', 'Restaurar', 'Simular', 'SemPontoRestauracao', 'Grupo', 'Categoria') }
        @{ Nome = 'Reparar-Windows.ps1';  Parametros = @('Completo') }
        @{ Nome = 'Limpeza-Profunda.ps1'; Parametros = @('SemPerguntas', 'PastaLog') }
        @{ Nome = 'Otimizar-Jogos.ps1';   Parametros = @('Simular', 'SessaoJogo', 'Monitor', 'PrioridadeAlta', 'Restaurar', 'Grupo', 'Categoria') }
        @{ Nome = 'Estado-Kit.ps1';       Parametros = @('Saida', 'DataDir') }
    )
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
}

Describe 'Script <Nome>' -ForEach $scripts {

    It 'não tem erro de sintaxe' {
        $erros = Get-ErrosSintaxe $Caminho
        $mensagens = $erros | ForEach-Object { 'linha {0}: {1}' -f $_.Extent.StartLineNumber, $_.Message }
        $mensagens | Should -BeNullOrEmpty
    }

    It 'está em UTF-8 com BOM (sem BOM, o PowerShell 5.1 lê os acentos errado)' {
        $bytes = [System.IO.File]::ReadAllBytes($Caminho)
        $bytes.Length | Should -BeGreaterThan 3
        ($bytes[0..2] -join ',') | Should -Be '239,187,191'
    }

    It 'é UTF-8 válido' {
        $bytes = [System.IO.File]::ReadAllBytes($Caminho)
        $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
        { [void]$utf8.GetString($bytes) } | Should -Not -Throw
    }

    It 'usa quebras de linha do Windows (CRLF)' {
        $texto = [System.IO.File]::ReadAllText($Caminho)
        $lfSozinho = [regex]::Matches($texto, '(?<!\r)\n').Count
        $lfSozinho | Should -Be 0
    }

    It 'declara #Requires -Version 5.1' {
        $ast = Get-AstScript $Nome
        $ast.ScriptRequirements | Should -Not -BeNullOrEmpty
        $ast.ScriptRequirements.RequiredPSVersion | Should -Be ([version]'5.1')
    }

    It 'não usa recursos exclusivos do PowerShell 7 (??, ?., ternário, &&, ||)' {
        $tokens = $null; $erros = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Caminho, [ref]$tokens, [ref]$erros)
        # No PS 5.1 esses operadores já dariam erro de sintaxe; este teste protege quem roda
        # os testes no PowerShell 7, onde eles seriam aceitos.
        $proibidos = @($tokens | Where-Object {
            [string]$_.Kind -in @('QuestionQuestion', 'QuestionQuestionEquals', 'QuestionDot', 'QuestionLBracket', 'AndAnd', 'OrOr')
        } | ForEach-Object { 'linha {0}: {1}' -f $_.Extent.StartLineNumber, $_.Text })
        $proibidos | Should -BeNullOrEmpty
    }
}

Describe 'Interface usada pelo AG Vexa: <Nome>' -ForEach $interface {
    It 'mantém os parâmetros <Parametros>' {
        $ast = Get-AstScript $Nome
        $ast.ParamBlock | Should -Not -BeNullOrEmpty
        $declarados = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($p in $Parametros) { $declarados | Should -Contain $p }
    }
}

Describe 'Arquivo <Nome>' -ForEach $arquivosBat {
    It 'usa CRLF (o cmd.exe se perde com LF)' {
        $texto = [System.IO.File]::ReadAllText($Caminho)
        [regex]::Matches($texto, '(?<!\r)\n').Count | Should -Be 0
    }
    It 'só tem caracteres ASCII (o cmd.exe não lê UTF-8 por padrão)' {
        $bytes = [System.IO.File]::ReadAllBytes($Caminho)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }
}

Describe 'Número da versão' {
    It 'o Otimizar-Windows, o AG Vexa (csproj e manifesto) e o CHANGELOG têm a mesma versão' {
        Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
        $raiz = Get-RaizKit
        $otimizador = Get-Content (Join-Path $raiz 'Otimizar-Windows.ps1') -Raw -Encoding UTF8
        $projeto = Get-Content (Join-Path $raiz 'App\AGVexa\AGVexa.csproj') -Raw -Encoding UTF8
        $manifesto = Get-Content (Join-Path $raiz 'App\AGVexa\app.manifest') -Raw -Encoding UTF8
        $historico = Get-Content (Join-Path $raiz 'CHANGELOG.md') -Raw -Encoding UTF8
        $versao = [regex]::Match($otimizador, "\`$Script:Versao = '(\d+\.\d+\.\d+)'").Groups[1].Value
        $versao | Should -Not -BeNullOrEmpty
        [regex]::Match($projeto, '<Version>([^<]+)</Version>').Groups[1].Value | Should -Be $versao
        [regex]::Match($manifesto, 'assemblyIdentity version="([^"]+)"').Groups[1].Value | Should -Be "$versao.0"
        # A primeira versão listada no CHANGELOG é a atual
        [regex]::Match($historico, '(?m)^## (\d+\.\d+\.\d+)').Groups[1].Value | Should -Be $versao
    }
}
