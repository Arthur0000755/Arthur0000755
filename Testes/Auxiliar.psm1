#Requires -Version 5.1
# Funções de apoio dos testes do kit AG Vexa.
#
# Os scripts do kit rodam o menu e pedem administrador logo ao abrir, então os testes
# NUNCA executam um .ps1 do kit inteiro. Eles leem o arquivo com o analisador do
# PowerShell (AST) e carregam só as funções que querem testar.

Set-StrictMode -Version 2.0

$Script:RaizKit = Split-Path -Parent $PSScriptRoot

function Get-RaizKit { $Script:RaizKit }

# Scripts principais do kit e o módulo comum (na raiz do repositório)
function Get-ScriptsKit {
    Get-ChildItem -Path $Script:RaizKit -File | Where-Object { $_.Extension -in '.ps1', '.psm1' } | Sort-Object Name
}

function Get-CaminhoScript([string]$Nome) {
    $caminho = Join-Path $Script:RaizKit $Nome
    if (-not (Test-Path $caminho)) { throw "Script não encontrado: $caminho" }
    $caminho
}

# Lê o arquivo e devolve a árvore de sintaxe (lança erro se houver erro de sintaxe)
function Get-AstScript([string]$Nome) {
    $tokens = $null; $erros = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Get-CaminhoScript $Nome), [ref]$tokens, [ref]$erros)
    if ($erros -and $erros.Count -gt 0) {
        throw ("Erro de sintaxe em {0}: {1}" -f $Nome, ($erros | ForEach-Object { "linha $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')
    }
    $ast
}

function Get-ErrosSintaxe([string]$Caminho) {
    $tokens = $null; $erros = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($Caminho, [ref]$tokens, [ref]$erros)
    @($erros)
}

# Todas as definições de função do script, por nome
function Get-DefinicoesFuncao([string]$Nome) {
    $ast = Get-AstScript $Nome
    $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
}

# Texto das funções pedidas, pronto para ser carregado no teste com:
#   . ([scriptblock]::Create((Get-TextoFuncoes 'Script.ps1' 'Funcao1', 'Funcao2')))
# (o scriptblock é criado no teste, não aqui, para as funções ficarem no escopo do teste)
function Get-TextoFuncoes([string]$Nome, [string[]]$Funcoes) {
    $defs = @(Get-DefinicoesFuncao $Nome)
    $partes = foreach ($f in $Funcoes) {
        $def = $defs | Where-Object { $_.Name -eq $f } | Select-Object -First 1
        if (-not $def) { throw "Função $f não encontrada em $Nome" }
        $def.Extent.Text
    }
    $partes -join "`r`n`r`n"
}

# Nome da função que contém o nó (ou '' se estiver no corpo principal do script)
function Get-FuncaoDoNo($No) {
    $p = $No.Parent
    while ($p) {
        if ($p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $p.Name }
        $p = $p.Parent
    }
    ''
}

# Todas as chamadas de um comando (ex.: 'Set-Reg') no script
function Get-ChamadasComando([string]$Nome, [string]$Comando) {
    $ast = Get-AstScript $Nome
    @($ast.FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq $Comando
    }, $true))
}

# Argumento posicional N (0 = primeiro) de uma chamada, como texto ou valor constante
function Get-ArgumentoPosicional($Chamada, [int]$Indice) {
    $posicionais = @($Chamada.CommandElements | Select-Object -Skip 1 |
        Where-Object { $_ -isnot [System.Management.Automation.Language.CommandParameterAst] })
    if ($Indice -ge $posicionais.Count) { return $null }
    $arg = $posicionais[$Indice]
    if ($arg -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $arg.Value }
    $arg.Extent.Text
}

# Valor de um parâmetro nomeado (ex.: -Ajuste 'ID'), como texto ou valor constante
function Get-ArgumentoNomeado($Chamada, [string]$Parametro) {
    $elementos = @($Chamada.CommandElements)
    for ($i = 1; $i -lt $elementos.Count; $i++) {
        $e = $elementos[$i]
        if ($e -is [System.Management.Automation.Language.CommandParameterAst] -and $e.ParameterName -eq $Parametro) {
            $arg = if ($e.Argument) { $e.Argument } elseif ($i + 1 -lt $elementos.Count) { $elementos[$i + 1] } else { $null }
            if ($null -eq $arg) { return $null }
            if ($arg -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $arg.Value }
            return $arg.Extent.Text
        }
    }
    $null
}

# Verdadeiro se o nó só roda depois de uma confirmação do usuário:
# algum "if" acima dele tem Confirm-Acao na condição.
# Devolve o texto do valor padrão da confirmação ('$false', '$true', expressão) ou $null.
function Get-ConfirmacaoAcima($No) {
    $filho = $No
    $p = $No.Parent
    while ($p) {
        if ($p -is [System.Management.Automation.Language.IfStatementAst]) {
            foreach ($clausula in $p.Clauses) {
                # Só conta se o nó está DENTRO do bloco executado pela condição (Item2)
                if ($clausula.Item2.Extent.StartOffset -le $filho.Extent.StartOffset -and
                    $clausula.Item2.Extent.EndOffset -ge $filho.Extent.EndOffset) {
                    $confirmacoes = @($clausula.Item1.FindAll({
                        param($n)
                        $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Confirm-Acao'
                    }, $true))
                    if ($confirmacoes.Count -gt 0) {
                        $padrao = Get-ArgumentoPosicional $confirmacoes[0] 1
                        if ($null -eq $padrao) { return '$false' }
                        return $padrao
                    }
                }
            }
        }
        $filho = $p
        $p = $p.Parent
    }
    $null
}

# Verdadeiro se algum "if" acima do nó o protege (qualquer condição)
function Test-TemCondicaoAcima($No) {
    $filho = $No
    $p = $No.Parent
    while ($p) {
        if ($p -is [System.Management.Automation.Language.IfStatementAst]) {
            foreach ($clausula in $p.Clauses) {
                if ($clausula.Item2.Extent.StartOffset -le $filho.Extent.StartOffset -and
                    $clausula.Item2.Extent.EndOffset -ge $filho.Extent.EndOffset) { return $true }
            }
        }
        if ($p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $false }
        $filho = $p
        $p = $p.Parent
    }
    $false
}

# Códigos C# embutidos nos scripts (Add-Type -TypeDefinition), com as referências usadas
function Get-CodigosCSharp([string]$Nome) {
    $ast = Get-AstScript $Nome
    # Variáveis que guardam o código: $Script:CodigoX = @' ... '@
    $variaveis = @{}
    foreach ($atrib in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        $direita = $atrib.Right
        if ($direita -is [System.Management.Automation.Language.CommandExpressionAst] -and
            $direita.Expression -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
            $variaveis[$atrib.Left.Extent.Text.ToLower()] = $direita.Expression.Value
        }
    }
    foreach ($chamada in (Get-ChamadasComando $Nome 'Add-Type')) {
        $elementos = @($chamada.CommandElements)
        $codigo = $null; $refs = @()
        for ($i = 1; $i -lt $elementos.Count; $i++) {
            $e = $elementos[$i]
            if ($e -is [System.Management.Automation.Language.CommandParameterAst]) {
                $valor = if ($e.Argument) { $e.Argument } elseif ($i + 1 -lt $elementos.Count) { $elementos[$i + 1] } else { $null }
                if ($e.ParameterName -eq 'TypeDefinition' -and $valor) {
                    if ($valor -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $codigo = $valor.Value }
                    else { $codigo = $variaveis[$valor.Extent.Text.ToLower()] }
                }
                if ($e.ParameterName -eq 'ReferencedAssemblies' -and $valor) {
                    $refs = @($valor.Extent.Text -split ',' | ForEach-Object { $_.Trim().Trim("'", '"') } | Where-Object { $_ })
                }
            }
        }
        if ($codigo) {
            [pscustomobject]@{ Linha = $chamada.Extent.StartLineNumber; Codigo = $codigo; Referencias = $refs }
        }
    }
}

Export-ModuleMember -Function *
