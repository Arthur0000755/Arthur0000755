# Regras do PSScriptAnalyzer para o kit AG Vexa.
# Erros (Severity Error) reprovam o CI. Avisos são listados no relatório para correção
# gradual, sem bloquear.
@{
    Severity     = @('Error', 'Warning')

    ExcludeRules = @(
        # Os scripts são interativos e coloridos de propósito (menu no console).
        'PSAvoidUsingWriteHost'
        # Toda alteração já passa por Confirm-Acao / -Simular, não por -WhatIf.
        'PSUseShouldProcessForStateChangingFunctions'
        # Nomes em português (Get-PastasJogos, Get-JogosCadastrados...).
        'PSUseSingularNouns'
    )

    Rules        = @{
        # Os scripts precisam rodar no Windows PowerShell 5.1 (Windows 10 e 11).
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
    }
}
