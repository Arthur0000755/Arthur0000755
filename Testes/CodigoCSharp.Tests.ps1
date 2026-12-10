#Requires -Version 5.1
# O Otimizar-Jogos.ps1 tem código C# embutido (Add-Type). No PowerShell 5.1 ele é
# compilado pelo compilador do .NET Framework (C# 5): recursos novos de C# quebram o
# script só no PC do cliente. Este teste compila cada bloco SEM carregar nada na sessão.

BeforeDiscovery {
    Import-Module (Join-Path $PSScriptRoot 'Auxiliar.psm1') -Force
    $blocos = @(Get-CodigosCSharp 'Otimizar-Jogos.ps1' | ForEach-Object {
        @{ Linha = $_.Linha; Codigo = $_.Codigo; Referencias = $_.Referencias }
    })
}

Describe 'Código C# embutido no Otimizar-Jogos.ps1' -ForEach @(@{ Quantidade = $blocos.Count }) {
    It 'encontra os blocos de código (KitTela, KitFps, KitSessao)' {
        $Quantidade | Should -BeGreaterOrEqual 3
    }
}

Describe 'Bloco C# da linha <Linha>' -ForEach $blocos {
    It 'compila no compilador do Windows PowerShell 5.1' {
        $saida = Join-Path ([System.IO.Path]::GetTempPath()) ('kit-teste-{0}.dll' -f [guid]::NewGuid())
        try {
            $parametros = @{
                TypeDefinition = $Codigo
                OutputAssembly = $saida
                OutputType     = 'Library'
                ErrorAction    = 'Stop'
            }
            if ($Referencias.Count -gt 0) { $parametros.ReferencedAssemblies = $Referencias }
            { Add-Type @parametros } | Should -Not -Throw
            Test-Path $saida | Should -BeTrue
        } finally {
            Remove-Item $saida -Force -ErrorAction SilentlyContinue
        }
    }
}
