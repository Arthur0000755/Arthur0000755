#Requires -Version 5.1
<#
    Módulo comum do kit AG Vexa: log, confirmação, leitura de JSON, backup e registro.
    Usado pelo Otimizar-Windows.ps1 e pelo Otimizar-Jogos.ps1 (fica na mesma pasta).

    Regras que valem para toda alteração feita por aqui:
      - o valor ORIGINAL é gravado no arquivo de backup ANTES da alteração;
      - se o backup não puder ser gravado, a alteração é BLOQUEADA e o motivo vai para o log;
      - no modo simulação nada é alterado (nem o backup);
      - o registro só é alterado se a versão do Windows for compatível, se a chave existir
        (quando exigido) e se o tipo do valor atual for o mesmo do valor novo.
#>

$Script:Estado = @{
    DataDir       = $null
    BackupFile    = $null
    LogFile       = $null
    Simular       = $false
    NaoInterativo = $false
    Backup        = (New-Object System.Collections.ArrayList)
    Chaves        = @{}
    Build         = $null
    BackupInvalido = $false
    CatalogoFile  = (Join-Path $PSScriptRoot 'Catalogo-Ajustes.json')
    DiarioFile    = $null
    Origem        = ''      # script que está usando o módulo (vai para o diário)
    Catalogo      = $null   # carregado na primeira vez que for usado
}

# Prepara o módulo. Chamado uma vez pelo script, logo depois de pedir administrador.
function Initialize-KitComum {
    param(
        [Parameter(Mandatory)][string]$DataDir,
        [Parameter(Mandatory)][string]$BackupFile,
        [Parameter(Mandatory)][string]$LogFile,
        [switch]$Simular,
        [switch]$NaoInterativo,
        [string]$Catalogo,
        [string]$Origem = ''
    )
    if ($Catalogo) { $Script:Estado.CatalogoFile = $Catalogo }
    $Script:Estado.Catalogo = $null
    $Script:Estado.DataDir = $DataDir
    $Script:Estado.DiarioFile = Join-Path $DataDir 'diario-alteracoes.json'
    $Script:Estado.Origem = $Origem
    $Script:Estado.BackupFile = $BackupFile
    $Script:Estado.LogFile = $LogFile
    $Script:Estado.Simular = [bool]$Simular
    $Script:Estado.NaoInterativo = [bool]$NaoInterativo
    $Script:Estado.Backup = New-Object System.Collections.ArrayList
    $Script:Estado.Chaves = @{}
    $Script:Estado.BackupInvalido = $false
    New-Item -Path $DataDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
}

# Troca o arquivo de log (ex.: o modo automático grava num log próprio)
function Set-ArquivoLog([string]$Caminho) { $Script:Estado.LogFile = $Caminho }

# ---------------------------------------------------------------------------
# Log e confirmação
# ---------------------------------------------------------------------------
function Write-Log {
    param(
        [string]$Mensagem,
        [ValidateSet('INFO', 'OK', 'AVISO', 'ERRO', 'TITULO')][string]$Nivel = 'INFO'
    )
    $cor = switch ($Nivel) {
        'OK'     { 'Green' }
        'AVISO'  { 'Yellow' }
        'ERRO'   { 'Red' }
        'TITULO' { 'Cyan' }
        default  { 'Gray' }
    }
    if ($Nivel -eq 'TITULO') { Write-Host '' }
    Write-Host $Mensagem -ForegroundColor $cor
    if ($Script:Estado.LogFile) {
        try {
            Add-Content -Path $Script:Estado.LogFile -Encoding UTF8 `
                -Value ('[{0:HH:mm:ss}] [{1}] {2}' -f (Get-Date), $Nivel, $Mensagem) -ErrorAction Stop
        } catch {
            # O log é só um registro extra: a mensagem já apareceu na tela.
            Write-Verbose "Log indisponível: $($_.Exception.Message)"
        }
    }
}

function Confirm-Acao {
    param([string]$Pergunta, [bool]$Padrao = $false)
    if ($Script:Estado.NaoInterativo) { return $Padrao }
    $sufixo = if ($Padrao) { '[S/n]' } else { '[s/N]' }
    $resposta = Read-Host "$Pergunta $sufixo"
    if ([string]::IsNullOrWhiteSpace($resposta)) { return $Padrao }
    return $resposta.Trim().ToUpper().StartsWith('S')
}

# ---------------------------------------------------------------------------
# JSON
# ---------------------------------------------------------------------------
# Devolve os itens de uma lista JSON um por um. No Windows PowerShell 5.1 o
# ConvertFrom-Json entrega a lista inteira como um único objeto; também desfaz listas
# aninhadas gravadas por versões anteriores do kit.
function Expand-ListaJson($Item) {
    if ($null -eq $Item) { return }
    if ($Item -is [System.Array]) { foreach ($i in $Item) { Expand-ListaJson $i } }
    else { $Item }
}

function Read-ListaJson([string]$Arquivo) {
    $dados = Get-Content -LiteralPath $Arquivo -Raw -Encoding UTF8 | ConvertFrom-Json
    Expand-ListaJson $dados
}

# Grava o texto num arquivo temporário e troca de uma vez: um arquivo pela metade
# (falta de energia, disco cheio) nunca substitui o anterior.
function Write-ArquivoSeguro([string]$Caminho, [string]$Texto) {
    $temporario = "$Caminho.tmp"
    [System.IO.File]::WriteAllText($temporario, $Texto, (New-Object System.Text.UTF8Encoding($true)))
    if (Test-Path -LiteralPath $Caminho) {
        # [NullString]::Value: o PowerShell converteria $null em "" (caminho inválido)
        [System.IO.File]::Replace($temporario, $Caminho, [NullString]::Value)
    } else {
        [System.IO.File]::Move($temporario, $Caminho)
    }
}

# ---------------------------------------------------------------------------
# Backup (guarda só o estado ORIGINAL de cada item, mesmo rodando várias vezes)
# ---------------------------------------------------------------------------
function Get-ChaveBackup($Entrada) { '{0}|{1}|{2}' -f $Entrada.Kind, $Entrada.Path, $Entrada.Name }

# Carrega o backup existente (inclusive os gravados por versões anteriores).
# Devolve $false se o arquivo existir mas não puder ser lido: nesse caso nada deve
# ser alterado, para não sobrescrever os valores originais guardados nele.
function Import-Backup {
    $Script:Estado.Backup = New-Object System.Collections.ArrayList
    $Script:Estado.Chaves = @{}
    $Script:Estado.BackupInvalido = $false
    if (-not (Test-Path -LiteralPath $Script:Estado.BackupFile)) { return $true }
    try {
        $antigas = 0
        foreach ($entrada in @(Read-ListaJson $Script:Estado.BackupFile)) {
            if (-not ($entrada.PSObject.Properties.Name -contains 'Kind')) { continue }
            if ($entrada.Kind -in 'Registry', 'RegKeyCriada' -and $entrada.PSObject.Properties.Name -notcontains 'Ajuste') {
                $antigas++
                Add-AjusteEntradaAntiga $entrada
            }
            [void]$Script:Estado.Backup.Add($entrada)
            $Script:Estado.Chaves[(Get-ChaveBackup $entrada)] = $true
        }
        if ($antigas -gt 0) {
            # Backup de versão anterior: guarda uma cópia intacta antes da primeira regravação
            $copia = [System.IO.Path]::ChangeExtension($Script:Estado.BackupFile, '.antes-e4.json')
            if (-not (Test-Path -LiteralPath $copia)) {
                Copy-Item -LiteralPath $Script:Estado.BackupFile -Destination $copia -ErrorAction Stop
                Write-Log "  Backup de versão anterior importado ($antigas itens de registro); cópia original em $copia"
            }
        }
        return $true
    } catch {
        Write-Log "Não foi possível ler o backup existente ($($Script:Estado.BackupFile)): $($_.Exception.Message)" 'ERRO'
        Write-Log 'Para não perder os valores originais guardados nele, nenhuma alteração será feita.' 'ERRO'
        $Script:Estado.BackupInvalido = $true
        return $false
    }
}

# Grava o backup no disco. Devolve $true se gravou (ou se não havia nada a gravar).
function Save-Backup {
    if ($Script:Estado.Simular -or $Script:Estado.Backup.Count -eq 0) { return $true }
    if ($Script:Estado.BackupInvalido) { return $false }
    try {
        $json = ConvertTo-Json -InputObject $Script:Estado.Backup.ToArray() -Depth 5
        Write-ArquivoSeguro $Script:Estado.BackupFile $json
        return $true
    } catch {
        Write-Log "Não foi possível gravar o backup: $($_.Exception.Message)" 'ERRO'
        return $false
    }
}

# Registra o estado original de um item e grava o backup no disco NA HORA.
# Devolve $true se o backup está garantido; $false = NÃO altere o item.
function Add-Backup([hashtable]$Entrada) {
    if ($Script:Estado.Simular) { return $true }
    $chave = Get-ChaveBackup $Entrada
    if ($Script:Estado.Chaves.ContainsKey($chave)) { return $true }   # o original já está guardado
    $objeto = [pscustomobject]$Entrada
    [void]$Script:Estado.Backup.Add($objeto)
    $Script:Estado.Chaves[$chave] = $true
    if (Save-Backup) {
        if ($Entrada.Kind -notin 'Registry', 'RegKeyCriada') {
            Add-RegistroDiario -Acao 'Alterado' -Kind $Entrada.Kind -Path $Entrada.Path -Name $Entrada.Name -Antes $Entrada.Value
        }
        return $true
    }
    # Não gravou: desfaz na memória e avisa que a alteração foi bloqueada
    $Script:Estado.Backup.Remove($objeto)
    $Script:Estado.Chaves.Remove($chave)
    Write-Log "  ! Alteração BLOQUEADA: sem backup de $($Entrada.Kind) $($Entrada.Path)\$($Entrada.Name)" 'ERRO'
    return $false
}

# Entrada guardada no backup para o item (ou $null)
function Get-EntradaBackup([string]$Kind, [string]$Path, [string]$Name) {
    $Script:Estado.Backup | Where-Object { $_.Kind -eq $Kind -and $_.Path -eq $Path -and $_.Name -eq $Name } |
        Select-Object -First 1
}

function Get-EntradasBackup { @($Script:Estado.Backup) }

# Depois de restaurar: guarda o backup como histórico e começa um novo
function Move-BackupParaHistorico([string]$Prefixo) {
    if (Test-Path -LiteralPath $Script:Estado.BackupFile) {
        $destino = Join-Path $Script:Estado.DataDir ('{0}-{1:yyyyMMdd-HHmmss}.json' -f $Prefixo, (Get-Date))
        Move-Item -LiteralPath $Script:Estado.BackupFile -Destination $destino -Force
    }
    $Script:Estado.Backup = New-Object System.Collections.ArrayList
    $Script:Estado.Chaves = @{}
}

<#
    Restaura as entradas do backup uma por uma, registrando cada resultado.
      -Restaurar  scriptblock que desfaz UMA entrada (recebe a entrada em $args[0]);
                  deve lançar erro se não conseguir
      -Prefixo    nome do histórico (ex.: 'backup-restaurado')
      -Categoria  restaura só as entradas desta categoria (Get-CategoriaEntrada)
      -Grupo      restaura só as entradas deste ajuste/item (Get-GrupoEntrada)
                  Sem -Categoria e sem -Grupo, restaura tudo.
    Só tira do backup o que foi restaurado quando TODOS os itens escolhidos deram certo.
    Se algum falhar, o arquivo de backup fica intacto para uma nova tentativa (restaurar
    de novo um item que já voltou ao original não muda nada).
    Grava um relatório item a item (relatorio-<Prefixo>-<data>.json), registra cada item
    no diário e devolve um objeto com Total, Restaurados, Falhas e Completo.
#>
function Invoke-RestauracaoBackup {
    param(
        [Parameter(Mandatory)][scriptblock]$Restaurar,
        [Parameter(Mandatory)][string]$Prefixo,
        [string]$Categoria,
        [string]$Grupo
    )
    $parcial = [bool]($Categoria -or $Grupo)
    $arquivo = $Script:Estado.BackupFile
    $todas = @(Read-ListaJson $arquivo)
    foreach ($e in $todas) {
        if ($e.Kind -in 'Registry', 'RegKeyCriada' -and $e.PSObject.Properties.Name -notcontains 'Ajuste') { Add-AjusteEntradaAntiga $e }
    }
    $entradas = @($todas | Where-Object {
            (-not $Categoria -or (Get-CategoriaEntrada $_) -eq $Categoria) -and (-not $Grupo -or (Get-GrupoEntrada $_) -eq $Grupo)
        })
    if ($entradas.Count -eq 0) {
        Write-Log '  Nenhum item do backup corresponde à escolha.' 'AVISO'
        return [pscustomobject]@{ Total = 0; Restaurados = 0; Falhas = 0; Completo = $false; Relatorio = $null }
    }
    [array]::Reverse($entradas)   # desfaz na ordem inversa da aplicação
    $itens = New-Object System.Collections.ArrayList
    foreach ($e in $entradas) {
        $descricao = '{0} {1}\{2}' -f $e.Kind, $e.Path, $e.Name
        $ajuste = if ($e.PSObject.Properties.Name -contains 'Ajuste') { [string]$e.Ajuste } else { '' }
        try {
            & $Restaurar $e
            Write-Log "  + restaurado: $descricao" 'OK'
            [void]$itens.Add([pscustomobject]@{ Item = $descricao; Ajuste = $ajuste; Situacao = 'Restaurado'; Erro = $null })
            Add-RegistroDiario -Acao 'Restaurado' -Kind $e.Kind -Path $e.Path -Name $e.Name -Ajuste $ajuste `
                -Depois $(if ($e.PSObject.Properties.Name -contains 'Existed' -and -not $e.Existed) { $null } else { $e.Value }) -Type $e.Type
        } catch {
            Write-Log "  ! FALHOU: $descricao - $($_.Exception.Message)" 'ERRO'
            [void]$itens.Add([pscustomobject]@{ Item = $descricao; Ajuste = $ajuste; Situacao = 'Falhou'; Erro = $_.Exception.Message })
            Add-RegistroDiario -Acao 'FalhaRestauracao' -Kind $e.Kind -Path $e.Path -Name $e.Name -Ajuste $ajuste -Erro $_.Exception.Message
        }
    }
    $falhas = @($itens | Where-Object Situacao -eq 'Falhou').Count
    $resultado = [pscustomobject]@{
        Total       = $entradas.Count
        Restaurados = $entradas.Count - $falhas
        Falhas      = $falhas
        Completo    = ($falhas -eq 0)
        Relatorio   = Join-Path $Script:Estado.DataDir ('relatorio-{0}-{1:yyyyMMdd-HHmmss}.json' -f $Prefixo, (Get-Date))
    }
    try {
        Write-ArquivoSeguro $resultado.Relatorio (ConvertTo-Json -InputObject $itens.ToArray() -Depth 3)
    } catch {
        Write-Log "  Não foi possível gravar o relatório da restauração: $($_.Exception.Message)" 'AVISO'
    }
    if (-not $resultado.Completo) {
        Write-Log ("Restauração INCOMPLETA: {0} de {1} itens restaurados, {2} falharam." -f $resultado.Restaurados, $resultado.Total, $falhas) 'ERRO'
        Write-Log "O backup foi PRESERVADO em $arquivo. Corrija o problema e use o [R] Restaurar de novo." 'AVISO'
    } elseif (-not $parcial) {
        Move-BackupParaHistorico $Prefixo
    } else {
        # Restauração de parte do backup: os itens restaurados vão para o histórico e
        # saem do backup; o resto continua guardado para restaurar depois.
        $restaurados = @{}
        foreach ($e in $entradas) { $restaurados[(Get-ChaveBackup $e)] = $true }
        $restantes = @($todas | Where-Object { -not $restaurados.ContainsKey((Get-ChaveBackup $_)) })
        $historico = Join-Path $Script:Estado.DataDir ('{0}-parcial-{1:yyyyMMdd-HHmmss}.json' -f $Prefixo, (Get-Date))
        try {
            Write-ArquivoSeguro $historico (ConvertTo-Json -InputObject @($entradas) -Depth 5)
            if ($restantes.Count -eq 0) {
                Move-BackupParaHistorico $Prefixo
            } else {
                Write-ArquivoSeguro $arquivo (ConvertTo-Json -InputObject $restantes -Depth 5)
                $Script:Estado.Backup = New-Object System.Collections.ArrayList
                $Script:Estado.Chaves = @{}
                foreach ($e in $restantes) { [void]$Script:Estado.Backup.Add($e); $Script:Estado.Chaves[(Get-ChaveBackup $e)] = $true }
            }
        } catch {
            # Os itens já voltaram ao original; deixá-los no backup só faz uma nova restauração repetir o mesmo valor
            Write-Log "  Não foi possível atualizar o backup depois da restauração: $($_.Exception.Message)" 'AVISO'
        }
        Write-Log ("  {0} itens restaurados; {1} continuam no backup." -f $resultado.Restaurados, $restantes.Count) 'OK'
    }
    $resultado
}

# ---------------------------------------------------------------------------
# Diário de alterações (diario-alteracoes.json, um só para os dois scripts)
# ---------------------------------------------------------------------------
# Cada linha: data, script, ação (Alterado / Restaurado / FalhaRestauracao), ajuste do
# catálogo, item, valor antes e depois. Serve de histórico; quem garante a restauração
# é o backup, então uma falha ao gravar o diário só gera um aviso.
function Add-RegistroDiario {
    param(
        [string]$Acao, [string]$Kind, [string]$Path, [string]$Name, [string]$Ajuste,
        $Antes, $Depois, [string]$Type, [string]$Erro
    )
    if ($Script:Estado.Simular -or -not $Script:Estado.DiarioFile) { return }
    $linha = [pscustomobject]@{
        Data = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); Script = $Script:Estado.Origem; Acao = $Acao
        Ajuste = $Ajuste; Kind = $Kind; Path = $Path; Name = $Name
        Antes = (Format-ValorRegistro $Antes); Depois = (Format-ValorRegistro $Depois); Type = $Type; Erro = $Erro
    }
    try {
        $linhas = New-Object System.Collections.ArrayList
        if (Test-Path -LiteralPath $Script:Estado.DiarioFile) {
            foreach ($l in @(Read-ListaJson $Script:Estado.DiarioFile)) { [void]$linhas.Add($l) }
        }
        [void]$linhas.Add($linha)
        Write-ArquivoSeguro $Script:Estado.DiarioFile (ConvertTo-Json -InputObject $linhas.ToArray() -Depth 3)
    } catch {
        Write-Log "  Não foi possível gravar o diário de alterações: $($_.Exception.Message)" 'AVISO'
    }
}

function Get-DiarioAlteracoes([int]$Ultimos = 0) {
    if (-not (Test-Path -LiteralPath $Script:Estado.DiarioFile)) { return }
    $linhas = @(Read-ListaJson $Script:Estado.DiarioFile)
    if ($Ultimos -gt 0 -and $linhas.Count -gt $Ultimos) { $linhas = $linhas[($linhas.Count - $Ultimos)..($linhas.Count - 1)] }
    $linhas
}

function Show-DiarioAlteracoes([int]$Ultimos = 30) {
    $linhas = @(Get-DiarioAlteracoes $Ultimos)
    if ($linhas.Count -eq 0) { Write-Host '  O diário de alterações está vazio.'; return }
    Write-Host "  Últimas $($linhas.Count) alterações (arquivo completo: $($Script:Estado.DiarioFile))" -ForegroundColor Cyan
    foreach ($l in $linhas) {
        $cor = switch ($l.Acao) { 'Alterado' { 'Gray' } 'Restaurado' { 'Green' } default { 'Red' } }
        $item = if ($l.Name) { "$($l.Path)\$($l.Name)" } else { $l.Path }
        $id = if ($l.Ajuste) { " [$($l.Ajuste)]" } else { '' }
        Write-Host ('  {0} {1,-16} {2}{3}: {4} -> {5}' -f $l.Data, $l.Acao, $item, $id, $l.Antes, $l.Depois) -ForegroundColor $cor
    }
}

# Liga uma entrada de registro de backup antigo (sem ID) ao ajuste do catálogo, pelo
# caminho e nome. Sem correspondência, a entrada fica sem ID (categoria "Outros").
function Add-AjusteEntradaAntiga($Entrada) {
    $origem = $Script:Estado.Origem
    foreach ($a in @(Get-CatalogoAjustes)) {
        if ($origem -and @($a.Scripts) -notcontains $origem) { continue }
        foreach ($i in @($a.Itens)) {
            $casa = if ($Entrada.Kind -eq 'RegKeyCriada') {
                ([string]$i.Path).StartsWith("$($Entrada.Path)\", [StringComparison]::OrdinalIgnoreCase) -or [string]$i.Path -eq $Entrada.Path
            } else {
                $Entrada.Path -like [string]$i.Path -and $Entrada.Name -like [string]$i.Name
            }
            if ($casa) { $Entrada | Add-Member -NotePropertyName Ajuste -NotePropertyValue $a.Id -Force; return }
        }
    }
}

# Categoria de uma entrada do backup, para a restauração por categoria
function Get-CategoriaEntrada($Entrada) {
    if ($Entrada.PSObject.Properties.Name -contains 'Ajuste' -and $Entrada.Ajuste) {
        $a = Get-AjusteCatalogo $Entrada.Ajuste
        if ($a) { return [string]$a.Categoria }
    }
    switch ($Entrada.Kind) {
        'Registry' { if ($Entrada.Name -eq 'Start' -and $Entrada.Path -match '\\Services\\') { return 'Serviços' } }
        'Task' { return 'Tarefas agendadas' }
        'PowerPlan' { return 'Energia' }
        'Fsutil' { return 'Disco e rede' }
        'MMAgent' { return 'Memória' }
        'PageFile' { return 'Memória' }
        'ScheduledTask' { return 'Modo automático' }
        'DefenderExclusion' { return 'Segurança (versões anteriores)' }
    }
    'Outros'
}

# Nome legível de um grupo de restauração por item (o ajuste do catálogo ou o próprio item)
function Get-GrupoEntrada($Entrada) {
    if ($Entrada.PSObject.Properties.Name -contains 'Ajuste' -and $Entrada.Ajuste) {
        $a = Get-AjusteCatalogo $Entrada.Ajuste
        if ($a) { return "$($a.Id) - $($a.Titulo)" }
        return [string]$Entrada.Ajuste
    }
    if ($Entrada.Name) { return "$($Entrada.Kind) $($Entrada.Path)\$($Entrada.Name)" }
    "$($Entrada.Kind) $($Entrada.Path)"
}

<#
    Menu do [R] Restaurar: tudo, por categoria, por item ou ver o diário.
    Devolve a escolha (@{ Categoria = ...; Grupo = ... }; vazia = tudo), pronta para
    passar ao Invoke-RestauracaoBackup, ou $null se o técnico voltou sem escolher.
#>
function Select-FiltroRestauracao {
    while ($true) {
        $entradas = @(Get-EntradasBackup)
        Write-Host ''
        Write-Host "  RESTAURAR ($($entradas.Count) itens no backup)" -ForegroundColor Yellow
        Write-Host '  [1] Tudo'
        Write-Host '  [2] Por categoria'
        Write-Host '  [3] Por item (ajuste)'
        Write-Host '  [4] Ver o diário de alterações'
        Write-Host '  [0] Voltar'
        switch ((Read-Host 'Opção').Trim()) {
            '1' { if (Confirm-Acao 'Restaurar TODOS os itens do backup?' $false) { return @{} } }
            '2' {
                $grupos = @($entradas | Group-Object { Get-CategoriaEntrada $_ } | Sort-Object Name)
                $escolha = Select-GrupoRestauracao $grupos
                if ($escolha) {
                    $nome = $escolha.Name
                    if (Confirm-Acao "Restaurar a categoria '$nome' ($($escolha.Count) itens)?" $false) {
                        return @{ Categoria = $nome }
                    }
                }
            }
            '3' {
                $grupos = @($entradas | Group-Object { Get-GrupoEntrada $_ } | Sort-Object Name)
                $escolha = Select-GrupoRestauracao $grupos
                if ($escolha) {
                    $nome = $escolha.Name
                    if (Confirm-Acao "Restaurar '$nome' ($($escolha.Count) itens)?" $false) {
                        return @{ Grupo = $nome }
                    }
                }
            }
            '4' { Show-DiarioAlteracoes }
            '0' { return $null }
        }
    }
}

function Select-GrupoRestauracao($Grupos) {
    if (@($Grupos).Count -eq 0) { Write-Host '  O backup está vazio.'; return $null }
    for ($i = 0; $i -lt $Grupos.Count; $i++) { Write-Host ('  [{0}] {1} ({2} itens)' -f ($i + 1), $Grupos[$i].Name, $Grupos[$i].Count) }
    $n = 0
    if ([int]::TryParse((Read-Host 'Número'), [ref]$n) -and $n -ge 1 -and $n -le $Grupos.Count) { return $Grupos[$n - 1] }
    $null
}

# ---------------------------------------------------------------------------
# Registro
# ---------------------------------------------------------------------------
# Número de build do Windows (ex.: 19045 = Windows 10 22H2, 22631 = Windows 11 23H2)
function Get-BuildWindows {
    if (-not $Script:Estado.Build) {
        $valor = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).CurrentBuildNumber
        $Script:Estado.Build = if ($valor) { [int]$valor } else { [Environment]::OSVersion.Version.Build }
    }
    $Script:Estado.Build
}

function Get-Reg([string]$Path, [string]$Name) {
    $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($item) { $item.$Name }
}

# Valor como o Windows guarda (DWORD sempre como Int32: 0xFFFFFFFF = -1)
function Get-ValorRegistroBruto([string]$Path, [string]$Name) {
    $chave = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $chave) { return $null }
    $chave.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
}

# Verdadeiro se a chave (e as subchaves) não têm nenhum valor
function Test-ChaveVazia([string]$Path) {
    $item = Get-Item -Path $Path -ErrorAction SilentlyContinue
    if (-not $item) { return $true }
    if ($item.ValueCount -gt 0) { return $false }
    foreach ($sub in @(Get-ChildItem -Path $Path -ErrorAction SilentlyContinue)) {
        if (-not (Test-ChaveVazia $sub.PSPath)) { return $false }
    }
    return $true
}

# Converte o valor para o tipo do registro. Lança erro se o valor não couber no tipo.
function ConvertTo-ValorRegistro($Valor, [string]$Tipo) {
    switch ($Tipo) {
        'DWord' {
            $numero = [long]$Valor
            if ($numero -lt [int]::MinValue -or $numero -gt [uint32]::MaxValue) { throw "valor $Valor não cabe em DWORD" }
            if ($numero -gt [int]::MaxValue) { $numero -= 4294967296 }   # 0xFFFFFFFF -> -1 (mesmos bits)
            return [int]$numero
        }
        'QWord'       { return [long]$Valor }
        'Binary'      { return ,([byte[]]@($Valor)) }
        'MultiString' { return ,([string[]]@($Valor)) }
        default       { return [string]$Valor }
    }
}

# Guarda o valor atual (ou que ele não existia) no backup. $true = backup garantido.
function Backup-ValorRegistro([string]$Path, [string]$Name, [string]$Ajuste) {
    $entrada = @{ Kind = 'Registry'; Path = $Path; Name = $Name; Existed = $false; Value = $null; Type = $null }
    $entrada.Ajuste = $Ajuste   # ID do catálogo ('' = fora do catálogo); entradas sem a propriedade são de versões anteriores
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path
        if ($item.GetValueNames() -contains $Name) {
            $entrada.Existed = $true
            $entrada.Value = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
            $entrada.Type = $item.GetValueKind($Name).ToString()
        }
    }
    Add-Backup $entrada
}

<#
    Grava um valor no registro com todas as verificações:
      -BuildMinimo  só altera a partir deste build do Windows (ex.: 22000 = Windows 11)
      -ExigirChave  só altera se a chave já existir (ajuste de um componente que precisa estar instalado)
      -PassThru     devolve $true se gravou (ou se já estava com o valor), $false se não alterou
      -Ajuste       ID do ajuste no Catalogo-Ajustes.json. O caminho, o nome e o valor precisam
                    ser os do catálogo (senão nada é gravado); o build mínimo do catálogo vale
                    também; o ID fica registrado no backup.
    O tipo do valor atual precisa ser o mesmo do novo; valores iguais não são regravados.
#>
function Set-Reg {
    param(
        [Parameter(Mandatory, Position = 0)][string]$Path,
        [Parameter(Mandatory, Position = 1)][AllowEmptyString()][string]$Name,
        [Parameter(Position = 2)]$Value,
        [Parameter(Position = 3)][ValidateSet('DWord', 'QWord', 'String', 'ExpandString', 'Binary', 'MultiString')]
        [string]$Type = 'DWord',
        [int]$BuildMinimo = 0,
        [switch]$ExigirChave,
        [switch]$PassThru,
        [string]$Ajuste
    )
    $alvo = "$Path\$Name"
    $resultado = $false
    try {
        if ($Path -notmatch '^(HKLM|HKCU):\\') { throw 'caminho fora de HKLM/HKCU' }
        if ($Ajuste) {
            $definicao = Get-AjusteCatalogo $Ajuste
            if (-not $definicao) { throw "o ajuste $Ajuste não existe no catálogo" }
            if (-not (Test-ItemCatalogo $definicao $Path $Name $Value $Type)) {
                throw "$alvo = $Value não corresponde ao ajuste $Ajuste do catálogo"
            }
            if ([int]$definicao.BuildMinimo -gt $BuildMinimo) { $BuildMinimo = [int]$definicao.BuildMinimo }
        }
        if ($BuildMinimo -gt 0 -and (Get-BuildWindows) -lt $BuildMinimo) {
            Write-Log "  - $alvo não alterado: exige o build $BuildMinimo do Windows ou mais novo (este é $(Get-BuildWindows))"
            return
        }
        $existeChave = Test-Path -LiteralPath $Path
        if (-not $existeChave -and $ExigirChave) {
            Write-Log "  - $alvo não alterado: a chave não existe nesta versão do Windows" 'AVISO'
            return
        }
        $novo = ConvertTo-ValorRegistro $Value $Type
        if ($existeChave) {
            $item = Get-Item -LiteralPath $Path
            if ($item.GetValueNames() -contains $Name) {
                $tipoAtual = $item.GetValueKind($Name).ToString()
                if ($tipoAtual -ne $Type) {
                    Write-Log "  ! $alvo não alterado: o valor atual é $tipoAtual e o novo seria $Type" 'AVISO'
                    return
                }
                $atual = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
                if ((@($atual) -join "`n") -ceq (@($novo) -join "`n")) { $resultado = $true; return }   # já está assim
            }
        }
        if ($Script:Estado.Simular) {
            Write-Log "  [simulação] $alvo = $Value"
            $resultado = $true
            return
        }

        # Backup ANTES de alterar: se não gravar, não altera
        if (-not $existeChave) {
            # Guarda a chave mais alta que será criada, para apagá-la ao restaurar
            $nova = $Path
            $pai = Split-Path $Path -Parent
            while ($pai -and -not (Test-Path -LiteralPath $pai)) { $nova = $pai; $pai = Split-Path $pai -Parent }
            $criada = @{ Kind = 'RegKeyCriada'; Path = $nova; Name = ''; Ajuste = $Ajuste }
            if (-not (Add-Backup $criada)) { return }
        }
        if (-not (Backup-ValorRegistro $Path $Name $Ajuste)) { return }

        $antes = Get-ValorRegistroBruto $Path $Name
        if (-not $existeChave) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $novo -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        $resultado = $true
        Add-RegistroDiario -Acao 'Alterado' -Kind 'Registry' -Path $Path -Name $Name -Ajuste $Ajuste `
            -Antes $antes -Depois $novo -Type $Type
    } catch {
        Write-Log "  Falha ao gravar $alvo : $($_.Exception.Message)" 'ERRO'
    } finally {
        if ($PassThru) { $resultado }
    }
}

# ---------------------------------------------------------------------------
# Catálogo de ajustes (Catalogo-Ajustes.json, na pasta do kit)
# ---------------------------------------------------------------------------
# Cada ajuste tem ID, categoria, nível (Comprovado / Dependente / Experimental),
# build mínimo, justificativa, como medir e os valores de registro. Os otimizadores
# só gravam o que está no catálogo, e mostram a prévia antes de aplicar.
#
# Item estático: Path, Name, Value, Type.
# Item variável (depende do PC: jogo, placa de vídeo): Path/Name podem ter * e
# "Valores" lista os valores permitidos; "ValorDinamico" descreve um valor montado
# pelo script (o valor não é conferido, só o caminho e o nome).
$Script:NiveisAjuste = @('Comprovado', 'Dependente', 'Experimental')
$Script:TiposRegistro = @('DWord', 'QWord', 'String', 'ExpandString', 'Binary', 'MultiString')

# Valores aceitos num item (cada um inteiro, mesmo quando é uma lista de bytes)
function Get-ValoresPermitidos($Item) {
    $lista = New-Object System.Collections.ArrayList
    $nomes = $Item.PSObject.Properties.Name
    if ($nomes -contains 'Value') { [void]$lista.Add($Item.Value) }
    elseif ($nomes -contains 'Valores') { foreach ($v in @($Item.Valores)) { [void]$lista.Add($v) } }
    , $lista.ToArray()
}

# Lista os problemas do catálogo (vazio = válido)
function Test-CatalogoAjustes($Ajustes) {
    $ids = @{}
    foreach ($a in @($Ajustes)) {
        $id = [string]$a.Id
        if ($id -notmatch '^[A-Z]{3}-[A-Z0-9-]+$') { "ID inválido: '$id'"; continue }
        if ($ids.ContainsKey($id)) { "ID repetido: $id" }
        $ids[$id] = $true
        foreach ($campo in 'Titulo', 'Categoria', 'Justificativa', 'ComoMedir') {
            if ([string]::IsNullOrWhiteSpace([string]$a.$campo)) { "${id}: falta $campo" }
        }
        if ($Script:NiveisAjuste -notcontains [string]$a.Nivel) { "${id}: nível '$($a.Nivel)' (use $($Script:NiveisAjuste -join ', '))" }
        if (@($a.Scripts).Count -eq 0) { "${id}: falta Scripts" }
        if ($null -ne $a.BuildMinimo -and [string]$a.BuildMinimo -notmatch '^\d+$') { "${id}: BuildMinimo inválido" }
        if (@($a.Itens).Count -eq 0) { "${id}: sem itens" }
        foreach ($i in @($a.Itens)) {
            $alvo = "$id $($i.Path)\$($i.Name)"
            if ([string]$i.Path -notmatch '^(HKLM|HKCU):\\') { "${alvo}: caminho fora de HKLM/HKCU" }
            if ([string]::IsNullOrWhiteSpace([string]$i.Name)) { "${alvo}: falta Name" }
            if ($Script:TiposRegistro -notcontains [string]$i.Type) { "${alvo}: tipo '$($i.Type)'" ; continue }
            $definidos = @('Value', 'Valores', 'ValorDinamico' | Where-Object { $i.PSObject.Properties.Name -contains $_ })
            if ($definidos.Count -ne 1) { "${alvo}: use só um entre Value, Valores e ValorDinamico"; continue }
            foreach ($v in (Get-ValoresPermitidos $i)) {
                try { [void](ConvertTo-ValorRegistro $v $i.Type) } catch { "${alvo}: valor '$v' não cabe em $($i.Type)" }
            }
        }
    }
}

function Get-CatalogoAjustes {
    if ($null -ne $Script:Estado.Catalogo) { return $Script:Estado.Catalogo }
    $arquivo = $Script:Estado.CatalogoFile
    if (-not (Test-Path -LiteralPath $arquivo)) {
        Write-Log "Catálogo de ajustes não encontrado ($arquivo): nenhum ajuste será aplicado." 'ERRO'
        $Script:Estado.Catalogo = @()
        return @()
    }
    try {
        $ajustes = @(Read-ListaJson $arquivo)
        $problemas = @(Test-CatalogoAjustes $ajustes)
        if ($problemas.Count) { throw ($problemas -join '; ') }
        $Script:Estado.Catalogo = $ajustes
    } catch {
        Write-Log "Catálogo de ajustes inválido: $($_.Exception.Message). Nenhum ajuste será aplicado." 'ERRO'
        $Script:Estado.Catalogo = @()
    }
    $Script:Estado.Catalogo
}

function Get-AjusteCatalogo([string]$Id) {
    @(Get-CatalogoAjustes) | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
}

# Verdadeiro se Path/Name/Value/Type são de um item do ajuste
function Test-ItemCatalogo($Definicao, [string]$Path, [string]$Name, $Value, [string]$Type) {
    foreach ($i in @($Definicao.Itens)) {
        if ($Path -notlike [string]$i.Path -or $Name -notlike [string]$i.Name -or $Type -ne [string]$i.Type) { continue }
        if ($i.PSObject.Properties.Name -contains 'ValorDinamico') { return $true }
        try { $novo = (@(ConvertTo-ValorRegistro $Value $Type) -join ',') } catch { return $false }
        foreach ($v in (Get-ValoresPermitidos $i)) {
            if ((@(ConvertTo-ValorRegistro $v $Type) -join ',') -ceq $novo) { return $true }
        }
    }
    $false
}

function Format-ValorRegistro($Valor) {
    if ($null -eq $Valor) { return '(não existe)' }
    if ($Valor -is [byte[]]) { return (($Valor | ForEach-Object { '{0:X2}' -f $_ }) -join ' ') }
    if ($Valor -is [array]) { return ($Valor -join ' | ') }
    "$Valor"
}

# O que cada ajuste mudaria neste PC: valor atual, novo e situação de cada item fixo
function Get-PreviaAjustes([string[]]$Ids) {
    $build = Get-BuildWindows
    foreach ($id in $Ids) {
        $a = Get-AjusteCatalogo $id
        if (-not $a) { continue }
        foreach ($i in @($a.Itens)) {
            if ($i.PSObject.Properties.Name -notcontains 'Value') { continue }   # itens variáveis: o script mostra
            $atual = Get-ValorRegistroBruto $i.Path $i.Name
            $novo = ConvertTo-ValorRegistro $i.Value $i.Type
            $tipoAtual = $null
            if ($null -ne $atual) { $tipoAtual = (Get-Item -LiteralPath $i.Path).GetValueKind($i.Name).ToString() }
            $situacao = if ([int]$a.BuildMinimo -gt $build) { "Pulado (exige build $($a.BuildMinimo))" }
                elseif ($tipoAtual -and $tipoAtual -ne $i.Type) { "Pulado (tipo atual $tipoAtual)" }
                elseif ($null -ne $atual -and (@($atual) -join ',') -ceq (@($novo) -join ',')) { 'Já aplicado' }
                else { 'Alterar' }
            [pscustomobject]@{
                Id = $a.Id; Titulo = $a.Titulo; Nivel = $a.Nivel; Path = $i.Path; Name = $i.Name; Type = $i.Type
                Atual = $atual; Novo = $novo; Valor = $i.Value; Situacao = $situacao
            }
        }
    }
}

# Mostra (e grava no log) a prévia dos ajustes. Devolve quantos itens seriam alterados.
function Show-PreviaAjustes([string[]]$Ids) {
    $linhas = @(Get-PreviaAjustes $Ids)
    foreach ($id in $Ids) {
        $a = Get-AjusteCatalogo $id
        if (-not $a) { Write-Log "  ! Ajuste $id não está no catálogo" 'ERRO'; continue }
        Write-Log ("  [{0}] {1} ({2})" -f $a.Nivel, $a.Titulo, $a.Id)
        Write-Log "      Por quê: $($a.Justificativa)"
        foreach ($l in @($linhas | Where-Object Id -eq $id)) {
            Write-Log ("      {0}\{1}: {2} -> {3}  [{4}]" -f $l.Path, $l.Name, (Format-ValorRegistro $l.Atual), (Format-ValorRegistro $l.Novo), $l.Situacao)
        }
    }
    @($linhas | Where-Object Situacao -eq 'Alterar').Count
}

<#
    Aplica ajustes do catálogo: mostra a prévia, pergunta e grava (com backup) só o que
    precisa mudar. Ajuste Experimental só com -PermitirExperimental e a pergunta com
    resposta padrão Não. Devolve quantos itens foram gravados.
#>
function Invoke-AjustesCatalogo {
    param(
        [Parameter(Mandatory)][string[]]$Ids,
        [string]$Pergunta = 'Aplicar estes ajustes?',
        [bool]$Padrao = $true,
        [switch]$PermitirExperimental
    )
    $definicoes = @(foreach ($id in $Ids) { Get-AjusteCatalogo $id })
    if ($definicoes.Count -ne @($Ids).Count) {
        Write-Log "  ! Ajuste fora do catálogo em: $($Ids -join ', '). Nada foi aplicado." 'ERRO'
        return 0
    }
    if (@($definicoes | Where-Object Nivel -eq 'Experimental').Count) {
        if (-not $PermitirExperimental) { Write-Log "  ! Ajuste experimental exige confirmação própria: $($Ids -join ', ')" 'ERRO'; return 0 }
        $Padrao = $false
    }
    $alterar = Show-PreviaAjustes $Ids
    if ($alterar -eq 0) { Write-Log '  - Nada a alterar: já está assim ou não se aplica a esta versão do Windows'; return 0 }
    if (-not (Confirm-Acao $Pergunta $Padrao)) { Write-Log '  - Não aplicado (escolha do técnico)'; return 0 }
    $gravados = 0
    foreach ($l in @(Get-PreviaAjustes $Ids | Where-Object Situacao -eq 'Alterar')) {
        if (Set-Reg $l.Path $l.Name $l.Valor $l.Type -Ajuste $l.Id -PassThru) { $gravados++ }
    }
    $gravados
}

# Desfaz uma entrada de registro do backup ('Registry' ou 'RegKeyCriada').
# Devolve $true se a entrada era de registro (tratada aqui).
function Restore-EntradaRegistro($Entrada) {
    switch ($Entrada.Kind) {
        'Registry' {
            if ($Entrada.Existed) {
                if (-not (Test-Path -LiteralPath $Entrada.Path)) { New-Item -Path $Entrada.Path -Force | Out-Null }
                $tipo = if ($Entrada.Type) { [string]$Entrada.Type } else { 'DWord' }
                New-ItemProperty -Path $Entrada.Path -Name $Entrada.Name -Value (ConvertTo-ValorRegistro $Entrada.Value $tipo) `
                    -PropertyType $tipo -Force -ErrorAction Stop | Out-Null
            } else {
                Remove-ItemProperty -Path $Entrada.Path -Name $Entrada.Name -ErrorAction SilentlyContinue
            }
            return $true
        }
        'RegKeyCriada' {
            # Só apaga se continuar vazia (nada de outro programa é removido)
            if ((Test-Path -LiteralPath $Entrada.Path) -and (Test-ChaveVazia $Entrada.Path)) {
                Remove-Item -LiteralPath $Entrada.Path -Recurse -Force -ErrorAction Stop
            }
            return $true
        }
    }
    return $false
}

Export-ModuleMember -Function @(
    'Initialize-KitComum', 'Set-ArquivoLog', 'Write-Log', 'Confirm-Acao',
    'Expand-ListaJson', 'Read-ListaJson', 'Write-ArquivoSeguro',
    'Get-ChaveBackup', 'Import-Backup', 'Save-Backup', 'Add-Backup', 'Get-EntradaBackup', 'Get-EntradasBackup',
    'Move-BackupParaHistorico', 'Invoke-RestauracaoBackup',
    'Get-BuildWindows', 'Get-Reg', 'Get-ValorRegistroBruto', 'Test-ChaveVazia', 'ConvertTo-ValorRegistro',
    'Backup-ValorRegistro', 'Set-Reg', 'Restore-EntradaRegistro',
    'Test-CatalogoAjustes', 'Get-CatalogoAjustes', 'Get-AjusteCatalogo', 'Test-ItemCatalogo', 'Format-ValorRegistro',
    'Get-PreviaAjustes', 'Show-PreviaAjustes', 'Invoke-AjustesCatalogo',
    'Add-RegistroDiario', 'Get-DiarioAlteracoes', 'Show-DiarioAlteracoes', 'Add-AjusteEntradaAntiga',
    'Get-CategoriaEntrada', 'Get-GrupoEntrada', 'Select-FiltroRestauracao'
)
