#Requires -Version 5.1
<#
    Módulo comum do kit AG Vexa: log, confirmação, leitura de JSON, backup, registro
    medição antes e depois (E5), detecção de hardware (E6) e o estado lido pelo AG Vexa (E9).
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
    MedicoesFile  = $null   # histórico da medição do sistema (E5)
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
    $Script:Estado.MedicoesFile = Join-Path $DataDir 'medicoes-sistema.json'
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
# Estado para o programa AG Vexa (E9): só leitura
# ---------------------------------------------------------------------------
<#
    Junta num objeto o que o AG Vexa mostra: o backup de cada otimizador agrupado por
    ajuste (para a restauração individual), a prévia dos ajustes do catálogo e as
    últimas linhas do diário. NÃO grava nada: o backup é lido direto do arquivo (sem a
    cópia de importação do Import-Backup) e o módulo deve estar em modo simulação.
      -IdsPrevia     ajustes do catálogo da prévia (os da otimização recomendada)
      -Observacoes   texto extra por Id (ex.: ajuste que só vale em HD)
#>
function Get-EstadoKit {
    param(
        [string[]]$IdsPrevia = @(),
        [hashtable]$Observacoes = @{},
        [int]$UltimosDiario = 300
    )
    $dataDir = $Script:Estado.DataDir
    $origemAntes = $Script:Estado.Origem
    $scripts = New-Object System.Collections.ArrayList
    foreach ($s in @(
            @{ Script = 'Otimizar-Windows'; Arquivo = 'backup.json' },
            @{ Script = 'Otimizar-Jogos'; Arquivo = 'backup-jogos.json' })) {
        $Script:Estado.Origem = $s.Script   # liga entradas antigas ao catálogo do script certo
        $arquivo = Join-Path $dataDir $s.Arquivo
        $info = [ordered]@{ Script = $s.Script; Arquivo = $arquivo; Existe = $false; Legivel = $true; Erro = $null; Grupos = @() }
        if (Test-Path -LiteralPath $arquivo) {
            $info.Existe = $true
            try {
                $entradas = @(Read-ListaJson $arquivo | Where-Object { $_.PSObject.Properties.Name -contains 'Kind' })
                foreach ($e in $entradas) {
                    if ($e.Kind -in 'Registry', 'RegKeyCriada' -and $e.PSObject.Properties.Name -notcontains 'Ajuste') { Add-AjusteEntradaAntiga $e }
                }
                $info.Grupos = @(foreach ($g in @($entradas | Group-Object { Get-GrupoEntrada $_ } | Sort-Object Name)) {
                        $primeira = $g.Group[0]
                        $idAjuste = if ($primeira.PSObject.Properties.Name -contains 'Ajuste') { [string]$primeira.Ajuste } else { '' }
                        $ajuste = if ($idAjuste) { Get-AjusteCatalogo $idAjuste } else { $null }
                        [pscustomobject]@{
                            Grupo     = [string]$g.Name
                            Categoria = [string](Get-CategoriaEntrada $primeira)
                            Ajuste    = $idAjuste
                            Nivel     = $(if ($ajuste) { [string]$ajuste.Nivel } else { '' })
                            Quantidade = [int]$g.Count
                            Itens     = @(foreach ($e in $g.Group) {
                                    $existia = -not ($e.PSObject.Properties.Name -contains 'Existed' -and -not $e.Existed)
                                    [pscustomobject]@{
                                        Tipo     = [string]$e.Kind
                                        Item     = $(if ($e.Name) { "$($e.Path)\$($e.Name)" } else { [string]$e.Path })
                                        Original = $(if ($existia) { Format-ValorRegistro $e.Value } else { '(não existia)' })
                                    }
                                })
                        }
                    })
            } catch {
                $info.Legivel = $false
                $info.Erro = $_.Exception.Message
            }
        }
        [void]$scripts.Add([pscustomobject]$info)
    }
    $Script:Estado.Origem = $origemAntes

    $previa = @(foreach ($l in @(Get-PreviaAjustes $IdsPrevia)) {
            [pscustomobject]@{
                Id = [string]$l.Id; Titulo = [string]$l.Titulo; Nivel = [string]$l.Nivel
                Item = "$($l.Path)\$($l.Name)"; Atual = (Format-ValorRegistro $l.Atual); Novo = (Format-ValorRegistro $l.Novo)
                Situacao = [string]$l.Situacao; Observacao = $(if ($Observacoes.ContainsKey($l.Id)) { [string]$Observacoes[$l.Id] } else { '' })
            }
        })

    $diarioErro = $null
    $diario = @()
    try {
        $diario = @(foreach ($l in @(Get-DiarioAlteracoes $UltimosDiario)) {
                [pscustomobject]@{
                    Data = [string]$l.Data; Script = [string]$l.Script; Acao = [string]$l.Acao; Ajuste = [string]$l.Ajuste
                    Item = $(if ($l.Name) { "$($l.Path)\$($l.Name)" } else { [string]$l.Path })
                    Antes = [string]$l.Antes; Depois = [string]$l.Depois; Erro = [string]$l.Erro
                }
            })
    } catch {
        $diarioErro = $_.Exception.Message
    }

    [pscustomobject]@{
        Versao     = 1
        Gerado     = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        Computador = [string]$env:COMPUTERNAME
        Build      = [int](Get-BuildWindows)
        Scripts    = $scripts.ToArray()
        Previa     = $previa
        Diario     = $diario
        DiarioErro = $diarioErro
    }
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

# ---------------------------------------------------------------------------
# Medição antes e depois (E5)
# ---------------------------------------------------------------------------
# Regra: toda métrica tem um valor MEDIDO agora, por uma fonte do Windows (ou do
# driver), ou fica "indisponível" com o motivo. Nada é estimado nem preenchido com zero.
# Os números servem para comparar o mesmo PC antes e depois; não são nota nem pontuação.

# Mede uma métrica. $Medir devolve um número ou lança erro com o motivo.
function Get-Metrica {
    param(
        [string]$Id, [string]$Nome, [string]$Unidade,
        [ValidateSet('menor', 'maior', '')][string]$Melhor = '',
        [string]$Fonte, [scriptblock]$Medir
    )
    $metrica = [ordered]@{ Id = $Id; Nome = $Nome; Valor = $null; Unidade = $Unidade; Melhor = $Melhor; Fonte = $Fonte; Motivo = '' }
    try {
        $valor = @(& $Medir)
        if ($valor.Count -ne 1 -or $null -eq $valor[0]) { throw 'a fonte não devolveu um valor' }
        $numero = [double]$valor[0]
        if ([double]::IsNaN($numero) -or [double]::IsInfinity($numero)) { throw 'a fonte devolveu um valor inválido' }
        $metrica.Valor = [math]::Round($numero, 1)
    } catch {
        $metrica.Motivo = $_.Exception.Message
    }
    [pscustomobject]$metrica
}

function Get-Media([double[]]$Valores) {
    if (-not $Valores -or $Valores.Count -eq 0) { throw 'nenhuma amostra coletada' }
    ($Valores | Measure-Object -Average).Average
}

function Get-CaminhoNvidiaSmi {
    $cmd = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $caminho = Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'
    if (Test-Path -LiteralPath $caminho) { return $caminho }
    return $null
}

# Um valor da primeira placa NVIDIA (ex.: temperature.gpu, clocks.gr) pelo nvidia-smi do driver
function Get-ValorNvidiaSmi([string]$Campo) {
    $smi = Get-CaminhoNvidiaSmi
    if (-not $smi) { throw 'nvidia-smi não encontrado (só placas NVIDIA; em AMD/Intel use o software do fabricante)' }
    $saida = @(& $smi "--query-gpu=$Campo" '--format=csv,noheader,nounits' 2>$null)
    if ($LASTEXITCODE -ne 0 -or $saida.Count -eq 0) { throw "nvidia-smi não informou $Campo" }
    $texto = "$($saida[0])".Trim()
    $numero = 0.0
    if (-not [double]::TryParse($texto, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$numero)) {
        throw "nvidia-smi devolveu '$texto' para $Campo"
    }
    $numero
}

# Uso da GPU como o Gerenciador de Tarefas: soma por tipo de motor (3D, cópia, vídeo...) e pega o maior
function Get-UsoGpuAgora {
    $motores = @(Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop)
    if ($motores.Count -eq 0) { throw 'contadores de GPU vazios' }
    $porTipo = @{}
    foreach ($m in $motores) {
        if ($m.Name -match 'engtype_(.+)$') { $porTipo[$Matches[1]] = [double]$porTipo[$Matches[1]] + [double]$m.UtilizationPercentage }
    }
    if ($porTipo.Count -eq 0) { throw 'contadores de GPU sem tipo de motor' }
    [math]::Min(100, ($porTipo.Values | Measure-Object -Maximum).Maximum)
}

# Frequência real da CPU (varia com o turbo e a economia de energia)
function Get-FrequenciaCpuAgora {
    $p = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction Stop
    if (-not $p -or -not $p.ProcessorFrequency) { throw 'contador de frequência da CPU indisponível' }
    [double]$p.ProcessorFrequency * [double]$p.PercentProcessorPerformance / 100
}

function Get-UsoCpuAgora {
    $p = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
    if (-not $p) { throw 'contador de uso da CPU indisponível' }
    [double]$p.PercentProcessorTime
}

# Duração do último boot registrada pelo próprio Windows (evento 100 do Diagnostics-Performance).
# Só vale se o evento for deste boot: com a inicialização rápida ou logo depois de ligar ele não existe.
function Get-TempoBootSegundos {
    $ultimoBoot = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
    $eventos = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } `
            -MaxEvents 1 -ErrorAction Stop)
    if ($eventos.Count -eq 0) { throw 'o Windows não registrou a duração de nenhum boot' }
    if ($eventos[0].TimeCreated -lt $ultimoBoot) {
        throw 'o Windows ainda não registrou este boot (o registro sai alguns minutos depois de ligar; com a inicialização rápida ativa ele não é feito)'
    }
    $dado = ([xml]$eventos[0].ToXml()).Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' } | Select-Object -First 1
    if (-not $dado) { throw 'o evento de boot não tem a duração (BootTime)' }
    [double]$dado.'#text' / 1000
}

# Temperatura da zona térmica ACPI (placa-mãe/BIOS). Muitos PCs não informam ou informam um valor fixo.
function Get-TemperaturaAcpi {
    $zonas = @(Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
    $graus = @($zonas | ForEach-Object { [double]$_.CurrentTemperature / 10 - 273.15 } | Where-Object { $_ -gt 0 -and $_ -lt 125 })
    if ($graus.Count -eq 0) { throw 'a BIOS não informa temperatura válida pelo ACPI' }
    ($graus | Measure-Object -Maximum).Maximum
}

# Mede o PC parado, por $Segundos segundos. Feche os programas abertos antes.
function Get-MedicaoSistema {
    param([string]$Rotulo = '', [ValidateRange(3, 300)][int]$Segundos = 20)
    $so = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $nucleos = [Environment]::ProcessorCount
    $cpuAntes = @{}
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        try { $cpuAntes[$p.Id] = $p.TotalProcessorTime.TotalSeconds } catch { Write-Verbose "sem acesso a $($p.Name)" }
    }
    $relogio = [Diagnostics.Stopwatch]::StartNew()

    # Amostras a cada segundo; a primeira de cada contador é descartada (o Windows ainda não tem o intervalo)
    $amostras = @{ Cpu = New-Object System.Collections.Generic.List[double]; Gpu = New-Object System.Collections.Generic.List[double]
        Freq = New-Object System.Collections.Generic.List[double] }
    $erros = @{}
    for ($i = 0; $i -le $Segundos; $i++) {
        foreach ($par in @(@('Cpu', { Get-UsoCpuAgora }), @('Gpu', { Get-UsoGpuAgora }), @('Freq', { Get-FrequenciaCpuAgora }))) {
            if ($erros.ContainsKey($par[0])) { continue }
            try {
                $v = & $par[1]
                if ($i -gt 0) { $amostras[$par[0]].Add([double]$v) }
            } catch { $erros[$par[0]] = $_.Exception.Message }
        }
        if ($i -lt $Segundos) { Start-Sleep -Seconds 1 }
    }
    $relogio.Stop()
    $janela = $relogio.Elapsed.TotalSeconds

    # Processos que mais usaram CPU e memória durante a medição (consumo em segundo plano)
    $processos = @(Get-Process -ErrorAction SilentlyContinue)
    $porCpu = foreach ($p in $processos) {
        if (-not $cpuAntes.ContainsKey($p.Id)) { continue }
        try { $agora = $p.TotalProcessorTime.TotalSeconds } catch { continue }
        [pscustomobject]@{ Nome = $p.ProcessName; CpuPct = [math]::Round(($agora - $cpuAntes[$p.Id]) / ($janela * $nucleos) * 100, 1) }
    }
    $maiores = [pscustomobject]@{
        Cpu     = @($porCpu | Where-Object { $_.Nome -ne 'Idle' } | Sort-Object CpuPct -Descending | Select-Object -First 5)
        Memoria = @($processos | Sort-Object PrivateMemorySize64 -Descending | Select-Object -First 5 |
                ForEach-Object { [pscustomobject]@{ Nome = $_.ProcessName; MemoriaMB = [math]::Round($_.PrivateMemorySize64 / 1MB) } })
    }

    # Hardware e drivers no momento da medição (E6): a comparação avisa se mudaram
    $hardware = $null
    try { $hardware = Get-ResumoHardware (Get-PerfilHardware) } catch { Write-Verbose "resumo do hardware indisponível: $($_.Exception.Message)" }

    $metricas = @(
        Get-Metrica 'RamEmUso' 'RAM em uso' 'MB' 'menor' 'Win32_OperatingSystem' {
            if (-not $so) { throw 'Win32_OperatingSystem indisponível' }
            ([double]$so.TotalVisibleMemorySize - [double]$so.FreePhysicalMemory) / 1024
        }
        Get-Metrica 'MemoriaComprometida' 'Memória comprometida (RAM + arquivo de paginação)' 'MB' 'menor' 'Win32_PerfFormattedData_PerfOS_Memory' {
            [double](Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop).CommittedBytes / 1MB
        }
        Get-Metrica 'CpuRepouso' 'CPU em repouso' '%' 'menor' "média de $Segundos s (contador de desempenho)" {
            if ($erros.Cpu) { throw $erros.Cpu }; Get-Media $amostras.Cpu.ToArray()
        }
        Get-Metrica 'FrequenciaCpu' 'Frequência da CPU' 'MHz' '' "média de $Segundos s (contador de desempenho)" {
            if ($erros.Freq) { throw $erros.Freq }; Get-Media $amostras.Freq.ToArray()
        }
        Get-Metrica 'GpuRepouso' 'GPU em repouso' '%' 'menor' "média de $Segundos s (contadores de GPU do Windows)" {
            if ($erros.Gpu) { throw "contadores de GPU indisponíveis ($($erros.Gpu))" }; Get-Media $amostras.Gpu.ToArray()
        }
        Get-Metrica 'Processos' 'Processos ativos' '' 'menor' 'Get-Process' { $processos.Count }
        Get-Metrica 'Servicos' 'Serviços em execução' '' 'menor' 'Get-Service' {
            @(Get-Service -ErrorAction Stop | Where-Object Status -eq 'Running').Count
        }
        Get-Metrica 'ProgramasInicializacao' 'Programas na inicialização' '' 'menor' 'Win32_StartupCommand' {
            @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop).Count
        }
        Get-Metrica 'TempoBoot' 'Tempo de inicialização (último boot)' 's' 'menor' 'evento 100 do Diagnostics-Performance' { Get-TempoBootSegundos }
        Get-Metrica 'TemperaturaAcpi' 'Temperatura da zona térmica (ACPI)' '°C' 'menor' 'MSAcpi_ThermalZoneTemperature' { Get-TemperaturaAcpi }
        Get-Metrica 'TemperaturaGpu' 'Temperatura da GPU' '°C' 'menor' 'nvidia-smi' { Get-ValorNvidiaSmi 'temperature.gpu' }
        Get-Metrica 'FrequenciaGpu' 'Frequência da GPU' 'MHz' '' 'nvidia-smi' { Get-ValorNvidiaSmi 'clocks.gr' }
    )

    [pscustomobject]@{
        Data            = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        Rotulo          = $Rotulo
        Build           = if ($so) { [int]$so.BuildNumber } else { $null }
        MinutosLigado   = if ($so) { [math]::Round(((Get-Date) - $so.LastBootUpTime).TotalMinutes) } else { $null }
        Segundos        = $Segundos
        Hardware        = $hardware
        Metricas        = $metricas
        MaioresConsumos = $maiores
    }
}

function Get-MedicoesSistema {
    if (-not (Test-Path -LiteralPath $Script:Estado.MedicoesFile)) { return }
    Read-ListaJson $Script:Estado.MedicoesFile
}

# Acrescenta a medição ao histórico. Se o histórico existente estiver ilegível, não grava
# por cima: avisa e devolve $false (as medições antigas ficam intactas).
function Save-MedicaoSistema($Medicao) {
    if ($Script:Estado.Simular) { Write-Log '[SIMULAÇÃO] A medição não foi gravada no histórico.' 'AVISO'; return $false }
    try {
        $lista = @(Get-MedicoesSistema)
    } catch {
        Write-Log "O histórico de medições $($Script:Estado.MedicoesFile) está ilegível: $($_.Exception.Message)" 'ERRO'
        Write-Log 'A medição NÃO foi gravada, para não apagar as anteriores. Mova ou corrija o arquivo.' 'ERRO'
        return $false
    }
    try {
        Write-ArquivoSeguro $Script:Estado.MedicoesFile (ConvertTo-Json -InputObject (@($lista) + $Medicao) -Depth 6)
        return $true
    } catch {
        Write-Log "Não foi possível gravar a medição: $($_.Exception.Message)" 'ERRO'
        return $false
    }
}

function Format-Metrica($Metrica) {
    if ($null -eq $Metrica -or $null -eq $Metrica.Valor) { return 'indisponível' }
    $texto = if ($Metrica.Unidade) { "{0:N1} {1}" -f [double]$Metrica.Valor, $Metrica.Unidade } else { '{0:N0}' -f [double]$Metrica.Valor }
    $texto
}

# Compara duas medições, métrica por métrica. Só compara o que foi medido nas duas.
function Compare-MedicoesSistema($Antes, $Depois) {
    $linhas = foreach ($ma in @($Antes.Metricas)) {
        $md = @($Depois.Metricas) | Where-Object Id -eq $ma.Id | Select-Object -First 1
        $linha = [ordered]@{ Id = $ma.Id; Nome = $ma.Nome; Antes = Format-Metrica $ma; Depois = Format-Metrica $md
            Diferenca = $null; Percentual = $null; Resultado = 'indisponível' }
        if ($null -ne $ma.Valor -and $md -and $null -ne $md.Valor) {
            $diferenca = [double]$md.Valor - [double]$ma.Valor
            $linha.Diferenca = [math]::Round($diferenca, 1)
            if ([double]$ma.Valor -ne 0) { $linha.Percentual = [math]::Round($diferenca / [math]::Abs([double]$ma.Valor) * 100, 1) }
            $linha.Resultado = if ($diferenca -eq 0) { 'igual' }
                elseif (-not $ma.Melhor) { 'informativo' }
                elseif ($null -ne $linha.Percentual -and [math]::Abs($linha.Percentual) -lt 5) { 'variação pequena' }
                elseif (($diferenca -lt 0) -eq ($ma.Melhor -eq 'menor')) { 'melhor' }
                else { 'pior' }
        }
        [pscustomobject]$linha
    }
    $avisos = @()
    if ($Antes.Build -and $Depois.Build -and $Antes.Build -ne $Depois.Build) {
        $avisos += "A versão do Windows mudou ($($Antes.Build) -> $($Depois.Build)): atualizações também mudam esses números."
    }
    foreach ($m in @($Antes, $Depois)) {
        if ($null -ne $m.MinutosLigado -and $m.MinutosLigado -lt 5) {
            $avisos += "A medição '$($m.Rotulo)' foi feita $($m.MinutosLigado) min depois de ligar: o Windows ainda estava carregando."
        }
    }
    if ($Antes.Segundos -ne $Depois.Segundos) { $avisos += 'As duas medições tiveram durações diferentes.' }
    # Medições anteriores à E6 não têm o resumo do hardware: nesse caso não há como comparar
    $ha = $Antes.Hardware; $hd = $Depois.Hardware
    if ($ha -and $hd) {
        if ($ha.Cpu -and $hd.Cpu -and $ha.Cpu -ne $hd.Cpu) { $avisos += "O processador mudou ($($ha.Cpu) -> $($hd.Cpu))." }
        if ($ha.RamGB -and $hd.RamGB -and $ha.RamGB -ne $hd.RamGB) { $avisos += "A quantidade de RAM mudou ($($ha.RamGB) GB -> $($hd.RamGB) GB)." }
        $pa = @($ha.Placas) -join '; '; $pd = @($hd.Placas) -join '; '
        if ($pa -and $pd -and $pa -ne $pd) { $avisos += "A placa de vídeo ou o driver mudou ($pa -> $pd): driver novo também muda os números." }
    }
    [pscustomobject]@{ Antes = $Antes; Depois = $Depois; Linhas = @($linhas); Avisos = @($avisos) }
}

# Mostra a comparação e grava o relatório em texto na pasta de dados. Devolve o caminho do relatório.
function Show-ComparacaoMedicoes($Antes, $Depois) {
    $c = Compare-MedicoesSistema $Antes $Depois
    $texto = New-Object System.Collections.Generic.List[string]
    $texto.Add('RELATÓRIO DE MEDIÇÃO: ANTES x DEPOIS')
    $texto.Add(('Antes : {0} ({1}), build {2}, {3} min ligado' -f $Antes.Data, $Antes.Rotulo, $Antes.Build, $Antes.MinutosLigado))
    $texto.Add(('Depois: {0} ({1}), build {2}, {3} min ligado' -f $Depois.Data, $Depois.Rotulo, $Depois.Build, $Depois.MinutosLigado))
    $texto.Add('')
    $texto.Add(('{0,-48} {1,16} {2,16} {3,12}  {4}' -f 'Métrica', 'Antes', 'Depois', 'Diferença', 'Resultado'))
    foreach ($l in $c.Linhas) {
        $dif = if ($null -eq $l.Diferenca) { '-' } elseif ($null -ne $l.Percentual) { '{0:+0.0;-0.0;0}%' -f $l.Percentual } else { '{0:+0.0;-0.0;0}' -f $l.Diferenca }
        $texto.Add(('{0,-48} {1,16} {2,16} {3,12}  {4}' -f $l.Nome, $l.Antes, $l.Depois, $dif, $l.Resultado))
    }
    $texto.Add('')
    $texto.Add('"indisponível": a métrica não pôde ser medida neste PC; nada foi estimado no lugar.')
    $texto.Add('"variação pequena": menos de 5% de diferença, dentro do que muda de uma medição para outra.')
    $texto.Add('Os números valem para este PC, nestas condições. Não indicam ganho em jogos: para isso, meça o FPS.')
    foreach ($a in $c.Avisos) { $texto.Add("ATENÇÃO: $a") }

    Write-Log '[Medição] Antes x depois' 'TITULO'
    foreach ($linha in $texto) {
        $cor = if ($linha -match '\s(melhor)$') { 'Green' } elseif ($linha -match '\s(pior)$' -or $linha -like 'ATENÇÃO*') { 'Yellow' } else { 'Gray' }
        Write-Host $linha -ForegroundColor $cor
    }
    foreach ($l in $c.Linhas | Where-Object Resultado -eq 'indisponível') {
        $motivo = @(@($Antes.Metricas) + @($Depois.Metricas) | Where-Object { $_.Id -eq $l.Id -and $_.Motivo } | Select-Object -First 1)
        if ($motivo) { Write-Host "  $($l.Nome): indisponível ($($motivo[0].Motivo))" -ForegroundColor DarkGray }
    }
    $arquivo = Join-Path $Script:Estado.DataDir ('relatorio-medicao-{0:yyyyMMdd-HHmmss}.txt' -f (Get-Date))
    try {
        Write-ArquivoSeguro $arquivo ($texto -join "`r`n")
        Write-Log "Relatório salvo em: $arquivo" 'OK'
    } catch {
        Write-Log "Não foi possível salvar o relatório: $($_.Exception.Message)" 'AVISO'
        $arquivo = $null
    }
    $arquivo
}

function Show-MedicaoSistema($Medicao) {
    Write-Log "[Medição] $($Medicao.Rotulo) - $($Medicao.Data)" 'TITULO'
    foreach ($m in $Medicao.Metricas) {
        $detalhe = if ($null -eq $m.Valor) { " ($($m.Motivo))" } else { '' }
        Write-Log ('  {0,-48} {1}{2}' -f $m.Nome, (Format-Metrica $m), $detalhe)
    }
    $cpu = @($Medicao.MaioresConsumos.Cpu | ForEach-Object { '{0} {1:N1}%' -f $_.Nome, $_.CpuPct }) -join ', '
    $ram = @($Medicao.MaioresConsumos.Memoria | ForEach-Object { '{0} {1:N0} MB' -f $_.Nome, $_.MemoriaMB }) -join ', '
    if ($cpu) { Write-Log "  Mais CPU durante a medição: $cpu" }
    if ($ram) { Write-Log "  Mais memória: $ram" }
}

# Estatísticas dos tempos de quadro (ms) de uma medição de FPS. Com poucos quadros, nada é calculado.
function Get-EstatisticasQuadros([double[]]$Tempos) {
    if (-not $Tempos -or $Tempos.Count -lt 10) { throw 'quadros insuficientes para calcular (mínimo 10)' }
    $soma = 0.0
    foreach ($t in $Tempos) { $soma += $t }
    $media = $soma / $Tempos.Count
    $quadrados = 0.0
    foreach ($t in $Tempos) { $quadrados += ($t - $media) * ($t - $media) }
    $ordenados = [double[]]$Tempos.Clone()
    [Array]::Sort($ordenados)
    $indice = [math]::Min($ordenados.Count - 1, [int][math]::Ceiling(0.99 * $ordenados.Count) - 1)
    [pscustomobject]@{
        FrametimeMedioMs  = [math]::Round($media, 2)
        FrametimeP99Ms    = [math]::Round($ordenados[$indice], 2)
        DesvioFrametimeMs = [math]::Round([math]::Sqrt($quadrados / $Tempos.Count), 2)
    }
}

# Menu de medição do sistema (Otimizar-Windows [12] e Otimizar-Jogos [M])
function Invoke-MenuMedicao {
    do {
        $lista = $null
        try { $lista = @(Get-MedicoesSistema) } catch { Write-Log "Histórico de medições ilegível: $($_.Exception.Message)" 'ERRO' }
        Write-Host ''
        Write-Host '  MEDIÇÃO DO SISTEMA (antes x depois)' -ForegroundColor Cyan
        Write-Host '  Mede o PC parado: RAM, CPU, GPU, processos, serviços, boot, temperatura e frequência.' -ForegroundColor Gray
        Write-Host '  Para comparar: feche os programas, espere 5 min depois de ligar e meça antes e depois.' -ForegroundColor Gray
        Write-Host "  Medições gravadas: $(@($lista).Count)"
        Write-Host '  [1] Medir agora'
        Write-Host '  [2] Comparar duas medições (gera relatório)'
        Write-Host '  [3] Ver uma medição'
        Write-Host '  [0] Voltar'
        $o = (Read-Host 'Opção').Trim()
        switch ($o) {
            '1' {
                $padrao = if (@($lista).Count -gt 0) { 'depois' } else { 'antes' }
                $rotulo = Read-Host "Nome desta medição [$padrao]"
                if ([string]::IsNullOrWhiteSpace($rotulo)) { $rotulo = $padrao }
                Write-Host 'Medindo por 20 segundos. Não mexa no PC...' -ForegroundColor Yellow
                $m = Get-MedicaoSistema -Rotulo $rotulo
                Show-MedicaoSistema $m
                if (Save-MedicaoSistema $m) { Write-Log 'Medição gravada.' 'OK' }
            }
            { $_ -in '2', '3' } {
                if (@($lista).Count -lt 1 -or ($o -eq '2' -and @($lista).Count -lt 2)) {
                    Write-Host 'Medições insuficientes. Use [1] antes e depois das otimizações.' -ForegroundColor Yellow; break
                }
                for ($i = 0; $i -lt $lista.Count; $i++) { Write-Host ('  [{0}] {1}  {2}' -f ($i + 1), $lista[$i].Data, $lista[$i].Rotulo) }
                $escolher = {
                    param($pergunta, $padrao)
                    $r = (Read-Host "$pergunta [$padrao]").Trim()
                    if (-not $r) { $r = "$padrao" }
                    if ($r -match '^\d+$' -and [int]$r -ge 1 -and [int]$r -le $lista.Count) { return $lista[[int]$r - 1] }
                    return $null
                }
                if ($o -eq '3') {
                    $m = & $escolher 'Número da medição' $lista.Count
                    if ($m) { Show-MedicaoSistema $m }
                } else {
                    $a = & $escolher 'Número da medição ANTES' 1
                    $d = & $escolher 'Número da medição DEPOIS' $lista.Count
                    if ($a -and $d) { [void](Show-ComparacaoMedicoes $a $d) } else { Write-Host 'Número inválido.' -ForegroundColor Red }
                }
            }
            '0' { }
            default { Write-Host 'Opção inválida.' -ForegroundColor Red }
        }
    } while ($o -ne '0')
}

# ---------------------------------------------------------------------------
# Detecção de hardware (E6)
# ---------------------------------------------------------------------------
# Só LÊ o sistema: nenhuma função desta seção altera registro, serviço ou arquivo do Windows.
# O que não puder ser detectado fica $null e o motivo vai para a lista "Indisponivel".

# Núcleos por classe de eficiência (kernel32, GetLogicalProcessorInformationEx). Numa CPU
# híbrida (Intel 12ª geração em diante) os núcleos P têm classe maior que os núcleos E.
$Script:CodigoCpu = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class KitCpuInfo {
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetLogicalProcessorInformationEx(int relacao, IntPtr buffer, ref uint tamanho);

    // Uma entrada por núcleo físico, com a classe de eficiência dele (vazio se não der para ler)
    public static byte[] ClassesEficiencia() {
        uint tamanho = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref tamanho);
        if (tamanho == 0) return new byte[0];
        IntPtr buffer = Marshal.AllocHGlobal((int)tamanho);
        try {
            if (!GetLogicalProcessorInformationEx(0, buffer, ref tamanho)) return new byte[0];
            List<byte> classes = new List<byte>();
            long deslocamento = 0;
            while (deslocamento < tamanho) {
                IntPtr item = new IntPtr(buffer.ToInt64() + deslocamento);
                int relacao = Marshal.ReadInt32(item, 0);
                int tamanhoItem = Marshal.ReadInt32(item, 4);
                if (tamanhoItem <= 0) break;
                // PROCESSOR_RELATIONSHIP: Flags (byte 8) e EfficiencyClass (byte 9)
                if (relacao == 0) classes.Add(Marshal.ReadByte(item, 9));
                deslocamento += tamanhoItem;
            }
            return classes.ToArray();
        } finally {
            Marshal.FreeHGlobal(buffer);
        }
    }
}
'@

# Converte as classes de eficiência em núcleos P/E. Sem classes diferentes, a CPU não é híbrida.
function ConvertTo-InfoNucleos([int[]]$Classes) {
    if (-not $Classes -or $Classes.Count -eq 0) { throw 'o Windows não informou os núcleos' }
    $maior = ($Classes | Measure-Object -Maximum).Maximum
    $p = @($Classes | Where-Object { $_ -eq $maior }).Count
    $hibrida = @($Classes | Sort-Object -Unique).Count -gt 1
    [pscustomobject]@{ Nucleos = $Classes.Count; Hibrida = $hibrida
        NucleosP = if ($hibrida) { $p } else { $null }; NucleosE = if ($hibrida) { $Classes.Count - $p } else { $null } }
}

function Get-InfoNucleos {
    if (-not ('KitCpuInfo' -as [type])) { Add-Type -TypeDefinition $Script:CodigoCpu -ErrorAction Stop }
    ConvertTo-InfoNucleos ([int[]][KitCpuInfo]::ClassesEficiencia())
}

# Memória da placa de vídeo pelo registro do driver. O AdapterRAM do WMI não passa de 4 GB.
function ConvertTo-MegabytesMemoria($Valor) {
    if ($null -eq $Valor) { return $null }
    if ($Valor -is [byte[]]) {
        if ($Valor.Length -ge 8) { $Valor = [BitConverter]::ToUInt64($Valor, 0) }
        elseif ($Valor.Length -ge 4) { $Valor = [BitConverter]::ToUInt32($Valor, 0) }
        else { return $null }
    }
    $bytes = [double]$Valor
    if ($bytes -le 0) { return $null }
    [math]::Round($bytes / 1MB)
}

function Get-VramMB([string]$NomePlaca) {
    $classe = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    foreach ($chave in @(Get-ChildItem -LiteralPath $classe -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
        $p = Get-ItemProperty -LiteralPath $chave.PSPath -ErrorAction SilentlyContinue
        if (-not $p -or $p.DriverDesc -ne $NomePlaca) { continue }
        foreach ($nome in 'HardwareInformation.qwMemorySize', 'HardwareInformation.MemorySize') {
            $mb = ConvertTo-MegabytesMemoria $p.$nome
            if ($mb) { return $mb }
        }
    }
    throw 'o driver não informa a memória da placa'
}

# 'integrada', 'dedicada' ou 'sem driver', pelo nome que o driver informa
function Get-TipoPlacaVideo([string]$Nome) {
    if ($Nome -match 'Basic Display|Básico|Microsoft Basic Render') { return 'sem driver' }
    if ($Nome -match 'Intel' -and $Nome -notmatch '\bArc\b.*\b[AB]\d{3}') { return 'integrada' }
    if ($Nome -match 'Radeon\(TM\)\s*(\d+M\s*)?Graphics|Radeon\s*(Vega\s*\d*\s*)?Graphics$|Radeon\s*\d{3}M\b') { return 'integrada' }
    'dedicada'
}

# Driver NVIDIA: 32.0.15.6094 -> 560.94 (a versão que aparece no site e no app da NVIDIA)
function Get-VersaoDriverNvidia([string]$Versao) {
    $partes = $Versao -split '\.'
    if ($partes.Count -ne 4) { return $null }
    $digitos = $partes[2] + $partes[3].PadLeft(4, '0')
    if ($digitos.Length -lt 5) { return $null }
    $final = $digitos.Substring($digitos.Length - 5)
    '{0}.{1}' -f [int]$final.Substring(0, 3), $final.Substring(3)
}

# Windows 10 ou 11 (o ProductName do Windows 11 ainda diz "Windows 10"), edição e versão (ex.: 24H2)
function Get-InfoWindows {
    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
    $build = [int]$cv.CurrentBuild
    $nome = if ($cv.InstallationType -eq 'Server' -or $cv.ProductName -match 'Server') { $cv.ProductName }
        elseif ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }
    $edicao = switch ($cv.EditionID) {
        'Core' { 'Home' } 'CoreSingleLanguage' { 'Home Single Language' } 'Professional' { 'Pro' }
        'ProfessionalWorkstation' { 'Pro for Workstations' } default { $cv.EditionID }
    }
    [pscustomobject]@{
        Nome   = $nome
        Edicao = $edicao
        Versao = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { $cv.ReleaseId }
        Build  = $build
        BuildCompleto = if ($null -ne $cv.UBR) { '{0}.{1}' -f $build, $cv.UBR } else { "$build" }
    }
}

function Get-DiscoSistema {
    $numero = (Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1) -ErrorAction Stop | Get-Disk -ErrorAction Stop).Number
    $fisico = Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$numero } | Select-Object -First 1
    if (-not $fisico) { throw 'disco físico do Windows não encontrado' }
    $tipo = if ($fisico.MediaType -eq 'HDD') { 'HD mecânico' }
        elseif ($fisico.MediaType -eq 'SSD' -or $fisico.BusType -eq 'NVMe') { 'SSD' }
        elseif ($fisico.SpindleSpeed -gt 0 -and $fisico.SpindleSpeed -lt [uint32]::MaxValue) { 'HD mecânico' }
        else { $null }
    [pscustomobject]@{ Modelo = "$($fisico.FriendlyName)".Trim(); Tipo = $tipo; Barramento = "$($fisico.BusType)" }
}

# MPO (Multiplane Overlay): só informa. O kit não liga nem desliga (depende da placa e do driver).
function Get-EstadoMpo {
    $valor = Get-ValorRegistroBruto 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' 'OverlayTestMode'
    if ($valor -eq 5) { return 'desativado manualmente (OverlayTestMode = 5)' }
    'padrão do Windows (usado quando o driver suporta)'
}

function Get-EstadoHags {
    switch (Get-ValorRegistroBruto 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode') {
        2 { 'ligado' } 1 { 'desligado' } default { 'padrão do driver' }
    }
}

function Get-PerfilHardware {
    $indisponivel = New-Object System.Collections.Generic.List[string]
    $ler = {
        param([string]$Campo, [scriptblock]$Bloco)
        try { & $Bloco } catch { $indisponivel.Add("$($Campo): $($_.Exception.Message)"); $null }
    }

    $windows = & $ler 'Windows' { Get-InfoWindows }
    $cpus = @(& $ler 'Processador' { @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop) } | Where-Object { $null -ne $_ })
    $nucleos = & $ler 'Núcleos P/E' { Get-InfoNucleos }
    $pentes = @(& $ler 'Memória RAM' { @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop) } | Where-Object { $null -ne $_ })
    $placas = @(& $ler 'Placa de vídeo' { @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | Where-Object { $_.PNPDeviceID -like 'PCI\*' }) } |
            Where-Object { $null -ne $_ })
    $disco = & $ler 'Disco do Windows' { Get-DiscoSistema }
    $placaMae = & $ler 'Placa-mãe' { Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1 }
    $bios = & $ler 'BIOS' { Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1 }
    $bateria = Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    $gabinete = Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
    $notebook = [bool]$bateria -or [bool](@($gabinete.ChassisTypes) | Where-Object { $_ -in 8, 9, 10, 14, 30, 31, 32 })

    $listaPlacas = foreach ($g in $placas) {
        $vram = & $ler "VRAM de $($g.Name)" { Get-VramMB $g.Name }
        $nvidia = if ($g.Name -match 'NVIDIA') { Get-VersaoDriverNvidia $g.DriverVersion } else { $null }
        [pscustomobject]@{
            Nome          = "$($g.Name)".Trim()
            Tipo          = Get-TipoPlacaVideo $g.Name
            VramMB        = $vram
            DriverVersao  = $g.DriverVersion
            DriverNvidia  = $nvidia
            DriverData    = if ($g.DriverDate) { $g.DriverDate.ToString('yyyy-MM-dd') } else { $null }
        }
    }
    if ($placas.Count -eq 0 -and -not ($indisponivel | Where-Object { $_ -like 'Placa de vídeo*' })) {
        $indisponivel.Add('Placa de vídeo: nenhuma placa PCI encontrada (máquina virtual ou acesso remoto)')
    }

    $ram = $null
    if ($pentes.Count -gt 0) {
        $tipoRam = switch ([int]$pentes[0].SMBIOSMemoryType) { 24 { 'DDR3' } 26 { 'DDR4' } 34 { 'DDR5' } default { $null } }
        $velocidade = ($pentes | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
        $ram = [pscustomobject]@{
            TotalGB = [int][math]::Round(($pentes | Measure-Object Capacity -Sum).Sum / 1GB)
            Pentes = $pentes.Count; Tipo = $tipoRam
            VelocidadeMHz = if ($velocidade) { [int]$velocidade } else { $null }
        }
    }

    [pscustomobject]@{
        Data     = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        Windows  = $windows
        Cpu      = if ($cpus.Count -gt 0) {
            [pscustomobject]@{
                Nome     = "$($cpus[0].Name)".Trim()
                Nucleos  = if ($nucleos) { $nucleos.Nucleos } else { [int]($cpus | Measure-Object NumberOfCores -Sum).Sum }
                Threads  = [int]($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum
                Hibrida  = if ($nucleos) { $nucleos.Hibrida } else { $null }
                NucleosP = if ($nucleos) { $nucleos.NucleosP } else { $null }
                NucleosE = if ($nucleos) { $nucleos.NucleosE } else { $null }
            }
        } else { $null }
        Ram      = $ram
        Placas   = @($listaPlacas)
        Disco    = $disco
        PlacaMae = if ($placaMae) { ('{0} {1}' -f $placaMae.Manufacturer, $placaMae.Product).Trim() } else { $null }
        Bios     = if ($bios) { ('{0} ({1})' -f $bios.SMBIOSBIOSVersion, $(if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { 'data indisponível' })).Trim() } else { $null }
        TipoPc   = if ($notebook) { 'Notebook' } else { 'Desktop' }
        NaBateria = if ($bateria) { @(1, 4, 5) -contains [int]$bateria.BatteryStatus } else { $false }
        Hags     = & $ler 'HAGS' { Get-EstadoHags }
        Mpo      = & $ler 'MPO' { Get-EstadoMpo }
        Indisponivel = @($indisponivel)
    }
}

# Resumo guardado junto com cada medição (E5): para avisar se o hardware ou o driver mudou
function Get-ResumoHardware($Perfil) {
    if (-not $Perfil) { return $null }
    [pscustomobject]@{
        Cpu    = if ($Perfil.Cpu) { $Perfil.Cpu.Nome } else { $null }
        RamGB  = if ($Perfil.Ram) { $Perfil.Ram.TotalGB } else { $null }
        Placas = @($Perfil.Placas | ForEach-Object { '{0} (driver {1})' -f $_.Nome, $_.DriverVersao })
    }
}

# Recomendações que dependem do hardware. Só informam: nada aqui é aplicado.
function Get-RecomendacoesHardware($Perfil) {
    $lista = New-Object System.Collections.Generic.List[object]
    $add = { param($Id, $Nivel, $Texto) $lista.Add([pscustomobject]@{ Id = $Id; Nivel = $Nivel; Texto = $Texto }) }
    $w = $Perfil.Windows
    if ($w -and $w.Nome -eq 'Windows 10') {
        & $add 'Windows10' 'aviso' 'Windows 10: o suporte gratuito terminou em 14/10/2025 (atualizações de segurança só com o programa ESU). Avalie migrar para o Windows 11 se o PC for compatível.'
    }
    if ($Perfil.Cpu -and $Perfil.Cpu.Hibrida) {
        $texto = 'CPU híbrida ({0} núcleos P + {1} núcleos E).' -f $Perfil.Cpu.NucleosP, $Perfil.Cpu.NucleosE
        if ($w -and $w.Nome -eq 'Windows 10') {
            & $add 'CpuHibrida' 'aviso' "$texto O Windows 11 distribui melhor as tarefas entre os dois tipos de núcleo (Thread Director). Não force afinidade: o kit não faz isso."
        } else {
            & $add 'CpuHibrida' 'info' "$texto O Windows já distribui as tarefas entre os núcleos; o kit não força afinidade. Desligar o Power Throttling pode atrapalhar essa distribuição."
        }
    }
    foreach ($g in @($Perfil.Placas)) {
        if ($g.Tipo -eq 'sem driver') { & $add 'PlacaSemDriver' 'aviso' "$($g.Nome): placa sem driver. Instale o driver do fabricante antes de qualquer outra coisa." }
        if ($g.Tipo -eq 'dedicada' -and $g.VramMB -and $g.VramMB -lt 4096) {
            & $add 'PoucaVram' 'aviso' ('{0}: {1:N0} MB de memória de vídeo. Jogos atuais podem travar com texturas no alto: use texturas no médio ou baixo.' -f $g.Nome, $g.VramMB)
        }
    }
    if ($Perfil.Ram -and $Perfil.Ram.TotalGB -le 8) {
        & $add 'PoucaRam' 'aviso' "$($Perfil.Ram.TotalGB) GB de RAM: pouco para jogos e navegador ao mesmo tempo. O kit não usa limpadores de RAM; a solução real é mais memória."
    }
    if ($Perfil.Ram -and $Perfil.Ram.Pentes -eq 1) {
        & $add 'SingleChannel' 'info' 'Um só pente de memória (single channel): dois pentes iguais dobram a largura de banda da memória, que a placa de vídeo integrada também usa.'
    }
    if ($Perfil.Disco -and $Perfil.Disco.Tipo -eq 'HD mecânico') {
        & $add 'DiscoHd' 'aviso' 'Windows em HD mecânico: trocar por SSD é a mudança que mais deixa o PC rápido.'
    }
    if ($Perfil.TipoPc -eq 'Notebook') {
        & $add 'Notebook' 'info' 'Notebook: o kit não ativa o plano Desempenho Máximo (Ultimate) e pergunta antes do plano Alto desempenho.'
        if ($Perfil.NaBateria) { & $add 'NaBateria' 'aviso' 'Notebook na bateria agora: as medições ficam menores que na tomada.' }
    }
    if ($Perfil.Mpo -like 'desativado*') {
        & $add 'MpoDesativado' 'info' 'MPO desativado manualmente (OverlayTestMode = 5). Isso costuma ser feito para corrigir tela piscando com alguns drivers. O kit não altera; se o problema não existe mais, consulte o fabricante da placa antes de reativar.'
    }
    # ToArray: no PowerShell 5.1, @() sobre List[object] lança "Argument types do not match"
    $lista.ToArray()
}

function Show-PerfilHardware($Perfil) {
    Write-Log '[Hardware] O que foi detectado neste PC' 'TITULO'
    $linha = { param($Rotulo, $Valor) Write-Log ('  {0,-22} {1}' -f $Rotulo, $(if ($null -eq $Valor -or "$Valor" -eq '') { 'indisponível' } else { $Valor })) }
    $w = $Perfil.Windows
    & $linha 'Windows' $(if ($w) { '{0} {1} {2} (build {3})' -f $w.Nome, $w.Edicao, $w.Versao, $w.BuildCompleto })
    $c = $Perfil.Cpu
    if ($c) {
        $hib = if ($c.Hibrida) { ', híbrida: {0} P + {1} E' -f $c.NucleosP, $c.NucleosE } elseif ($c.Hibrida -eq $false) { '' } else { ', núcleos P/E indisponível' }
        & $linha 'Processador' ('{0} ({1} núcleos, {2} threads{3})' -f $c.Nome, $c.Nucleos, $c.Threads, $hib)
    } else { & $linha 'Processador' $null }
    $r = $Perfil.Ram
    & $linha 'Memória RAM' $(if ($r) { '{0} GB {1} em {2} pente(s), {3}' -f $r.TotalGB, $r.Tipo, $r.Pentes, $(if ($r.VelocidadeMHz) { "$($r.VelocidadeMHz) MHz" } else { 'velocidade indisponível' }) })
    if (@($Perfil.Placas).Count -eq 0) { & $linha 'Placa de vídeo' $null }
    foreach ($g in @($Perfil.Placas)) {
        $vram = if ($g.VramMB) { '{0:N0} MB' -f $g.VramMB } else { 'VRAM indisponível' }
        $drv = if ($g.DriverNvidia) { "$($g.DriverVersao) / NVIDIA $($g.DriverNvidia)" } else { $g.DriverVersao }
        & $linha 'Placa de vídeo' ('{0} ({1}, {2}), driver {3} de {4}' -f $g.Nome, $g.Tipo, $vram, $drv, $g.DriverData)
    }
    & $linha 'Disco do Windows' $(if ($Perfil.Disco) { '{0} ({1}, {2})' -f $Perfil.Disco.Modelo, $(if ($Perfil.Disco.Tipo) { $Perfil.Disco.Tipo } else { 'tipo indisponível' }), $Perfil.Disco.Barramento })
    & $linha 'Placa-mãe' $Perfil.PlacaMae
    & $linha 'BIOS' $Perfil.Bios
    & $linha 'Tipo de PC' $(if ($Perfil.TipoPc -eq 'Notebook') { 'Notebook ({0})' -f $(if ($Perfil.NaBateria) { 'na bateria' } else { 'na tomada' }) } else { 'Desktop' })
    & $linha 'HAGS' $Perfil.Hags
    & $linha 'MPO' $Perfil.Mpo
    foreach ($i in @($Perfil.Indisponivel)) { Write-Host "  indisponível - $i" -ForegroundColor DarkGray }
    $recomendacoes = @(Get-RecomendacoesHardware $Perfil)
    if ($recomendacoes.Count -gt 0) {
        Write-Host ''
        Write-Host '  Para este hardware (só informação, nada é alterado):' -ForegroundColor Cyan
        foreach ($rec in $recomendacoes) { Write-Log "  - $($rec.Texto)" $(if ($rec.Nivel -eq 'aviso') { 'AVISO' } else { 'INFO' }) }
    }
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
    'Get-CategoriaEntrada', 'Get-GrupoEntrada', 'Select-FiltroRestauracao', 'Get-EstadoKit',
    'Get-Metrica', 'Get-MedicaoSistema', 'Get-MedicoesSistema', 'Save-MedicaoSistema', 'Format-Metrica',
    'Compare-MedicoesSistema', 'Show-ComparacaoMedicoes', 'Show-MedicaoSistema', 'Get-EstatisticasQuadros',
    'Invoke-MenuMedicao',
    'ConvertTo-InfoNucleos', 'Get-InfoNucleos', 'ConvertTo-MegabytesMemoria', 'Get-TipoPlacaVideo', 'Get-VersaoDriverNvidia', 'Get-InfoWindows',
    'Get-PerfilHardware', 'Get-ResumoHardware', 'Get-RecomendacoesHardware', 'Show-PerfilHardware', 'Get-EstadoMpo'
)
