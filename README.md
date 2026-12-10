# Kit de Manutenção do Windows

Scripts em PowerShell para técnicos otimizarem, diagnosticarem e repararem PCs com Windows 10 e 11, inclusive máquinas antigas com HD mecânico.

## Como usar

1. Copie a pasta inteira para um pendrive.
2. No PC do cliente, abra o **`AGVexa.exe`** (veja [Programa AG Vexa](#programa-ag-vexa)) ou dê dois cliques em **`Iniciar.bat`**.
3. Escolha o script no menu. Cada um pede permissão de administrador sozinho.

Também dá para rodar um script direto:

```powershell
powershell -ExecutionPolicy Bypass -File .\Otimizar-Windows.ps1
```

## Programa AG Vexa

O `AGVexa.exe` é a janela que reúne os scripts do kit e organiza o atendimento:

- **Atendimento:** nome, telefone, equipamento e problema relatado. A configuração do PC (processador, RAM, placa de vídeo, discos) é lida sozinha.
- **Ferramentas:** um botão para cada script (diagnóstico, otimização, reparo, limpeza, jogos, pós-formatação). Cada um abre na sua janela do PowerShell, e o programa registra o serviço, o início e o fim.
- **Relatório do cliente:** marque as recomendações, escreva as observações e gere o relatório com a marca da AG Vexa. Ele inclui a configuração do PC, os serviços feitos, o FPS antes e depois e o link do diagnóstico. No navegador, **Ctrl+P > Salvar como PDF** gera o arquivo para mandar no WhatsApp.
- **Histórico:** todos os atendimentos, com busca por nome, telefone ou equipamento.

Os atendimentos ficam na pasta `Atendimentos`, ao lado do `AGVexa.exe` (no pendrive). Se não der para gravar lá, ficam em `Documentos\AG Vexa`. Essa pasta está no `.gitignore`: dados de clientes nunca vão para o GitHub.

O programa usa o .NET Framework 4.8, que já vem no Windows 10 e 11, então não precisa instalar nada no PC do cliente. Ele abre como administrador, e os scripts não pedem permissão de novo.

### Como compilar

1. Instale o [.NET SDK](https://dotnet.microsoft.com/download) **ou** o Visual Studio Community com a carga "Desenvolvimento para desktop com .NET".
2. Dê dois cliques em `App\compilar.bat`. O `AGVexa.exe` é criado na pasta do kit, junto dos scripts.
   - No Visual Studio: abra `App\AGVexa\AGVexa.csproj` e aperte F5.

Para mudar o telefone, o Instagram ou o nome no relatório, edite `App\AGVexa\Marca.cs` e compile de novo.

Sem o .NET SDK no PC: a cada envio ao GitHub, o CI compila o programa. Abra a aba **Actions**, entre na última execução do workflow **Qualidade** e baixe o artefato **AGVexa** (é um .zip com o `AGVexa.exe`).

## Scripts

| Script | Para que serve | Altera o sistema? |
|---|---|---|
| `Diagnostico-PC.ps1` | Gera um relatório HTML com hardware, saúde dos discos, RAM, programas pesados e recomendações | Não |
| `Otimizar-Windows.ps1` | Deixa o Windows mais leve: serviços, telemetria, bloatware, efeitos visuais, disco | Sim, e é reversível |
| `Reparar-Windows.ps1` | DISM + SFC, CHKDSK, reset do Windows Update, reset de rede e troca de DNS | Sim |
| `Pos-Formatacao.ps1` | Instala programas pelo winget e atualiza todos de uma vez | Sim |
| `Otimizar-Jogos.ps1` | Verifica o que limita o FPS, aplica ajustes para jogos (inclusive pela RAM), Modo Sessão de Jogo e **mede o FPS antes e depois** | Sim, e é reversível |
| `Limpeza-Profunda.ps1` | Remove temporários, logs antigos, cache do Windows Update e Lixeira, com log detalhado | Sim (apaga arquivos) |

### Fluxo sugerido para um cliente

1. **Diagnóstico**: mostra ao cliente o que está deixando o PC lento.
2. **Reparo** (opção 1): se o Windows estiver travando ou com erros.
3. **Otimizar** (opção 1, "Recomendada").
4. Reiniciar.
5. **Diagnóstico** de novo, se quiser comparar o antes e o depois.

## HD mecânico

O `Otimizar-Windows.ps1` detecta se o Windows está em HD ou SSD e se adapta:

- **HD:** mantém o SysMain/Prefetch ligados (eles aceleram a abertura de programas no HD), sugere desligar a indexação de pesquisa (causa comum de "disco em 100%") e desfragmenta.
- **SSD:** garante que o TRIM está ligado e executa o TRIM em vez de desfragmentar.

O diagnóstico marca o HD mecânico como a principal causa de lentidão. Trocar por SSD é o maior ganho possível, muito acima de qualquer script. O relatório também avisa sobre sinais de HD falhando: saúde SMART ruim, falha prevista e erros de disco no Log de Eventos.

## PC gamer: mostrando o ganho de FPS

Passo a passo no `Otimizar-Jogos.ps1`:

1. **[1] Verificação**: aponta o que mais rouba FPS.
   - Hardware e configuração: monitor rodando em 60 Hz sendo de 144 Hz, memória sem XMP/EXPO, um pente só (single channel), Resizable BAR desligado e driver de vídeo antigo.
   - Notebook: rodando na bateria ou jogando na placa integrada.
   - Disco e Windows: jogos instalados em HD mecânico, memória virtual desativada e Windows priorizando "serviços em segundo plano".
2. **[2] Medir FPS (antes)**: com o jogo aberto, um **contador de FPS aparece no canto da tela** enquanto você joga, com o FPS atual, a média, o *1% low* e o tempo. A medição só termina quando você aperta **Ctrl+Shift+F** ou fecha o jogo. Se quiser, dá para definir um tempo limite. Usa o [PresentMon](https://github.com/GameTechDev/PresentMon), ferramenta gratuita da Intel, que é baixado na primeira vez. Para usar sem internet, coloque o `PresentMon-x.x.x-x64.exe` na pasta do kit.
   - O contador aparece por cima do jogo nos modos "janela sem bordas" e "tela cheia sem bordas". Em "tela cheia exclusiva" ele pode ficar escondido, mas a medição funciona do mesmo jeito.
3. **[3] Otimizações**: Modo de Jogo, Game DVR desligado, prioridade de CPU/GPU para jogos, agendamento de GPU por hardware, otimização de jogos em janela, mouse sem aceleração, plano de energia Desempenho Máximo e o **perfil de memória pela RAM** (veja abaixo).
4. **[9] Modo automático**: ativa a sessão de jogo sozinha sempre que um jogo abrir (veja abaixo).
5. Reiniciar.
6. **[2] Medir FPS (depois)**, com o jogo rodando na sessão: o script mostra a diferença em % em relação ao "antes".

Para comparar de forma justa, use a mesma cena, resolução e configuração gráfica, e deixe V-Sync e limitador de FPS desligados.

### Modo Sessão de Jogo [4]

Ele abre numa janela separada, então o menu continua livre para medir o FPS ao mesmo tempo. Enquanto o jogo está aberto, a sessão:

- dá prioridade Alta de CPU ao jogo e impede o Windows de economizar energia nele;
- baixa a prioridade de launchers (Epic, EA, Ubisoft, Battle.net, Steam), navegadores, OneDrive/Google Drive e Teams. Com até 16 GB de RAM, também tira esses programas da memória;
- pausa o Windows Update, o BITS e a Otimização de Entrega. Se o Windows estiver em HD, pausa também a indexação. Se uma atualização estiver sendo instalada, o Windows Update não é pausado;
- com até 16 GB de RAM, **libera a memória em espera** quando a RAM livre acaba (o mesmo que o ISLC faz). Isso reduz as travadas em jogos que enchem a RAM;
- mede a temperatura e mostra no fim se a **CPU ou a GPU perdeu velocidade por esquentar**. A GPU só é medida em placas NVIDIA.

Quando o jogo fecha, tudo volta ao normal sozinho, e nada fica alterado. Se a janela for fechada no X, os serviços pausados voltam na próxima vez que o script abrir. Para iniciar direto: `.\Otimizar-Jogos.ps1 -SessaoJogo cs2.exe`.

### Modo automático [9]

Instala uma tarefa agendada, **"KitManutencao - Sessao de Jogo"**, que roda escondida como SYSTEM desde a hora que o Windows liga. Ela fica esperando um jogo abrir e ativa o Modo Sessão de Jogo sozinha. **Não precisa deixar nenhuma janela aberta**, e o cliente só joga.

- **Jogos reconhecidos sozinhos:** os instalados pela Steam, Epic, Xbox, EA, Ubisoft, Riot e GOG, e os das pastas `Games`/`Jogos` de qualquer disco. Um programa só conta como jogo quando passa de 300 MB de RAM. Launchers, instaladores, anti-cheat e programas de erro são ignorados.
- **Jogo em outra pasta:** cadastre pela opção [9] > [2].
- **Cópia no PC:** o script é copiado para `C:\ProgramData\OtimizadorWindows`, então o pendrive pode ir embora.
- **Relatório:** a duração, as limpezas de RAM e a temperatura de cada sessão ficam em `C:\ProgramData\OtimizadorWindows\sessao-automatica.txt`. Também dá para ver pela opção [9] > [4].
- **Quanto pesa:** confere os processos a cada 5 segundos e quase não usa CPU.
- **Como remover:** pela opção [9] > [5] ou pelo **[R] Restaurar**.

### Perfil de memória pela RAM

A opção [3] detecta a RAM instalada e ajusta:

| RAM | Ajuste |
|---|---|
| Até 8 GB | Compressão de memória ligada, para usar menos o disco. Se o SysMain estiver desativado, ele é religado, porque a compressão depende dele |
| 12 a 24 GB | Compressão de memória ligada (padrão do Windows) |
| 32 GB ou mais | Compressão de memória desligada, porque só gasta CPU |
| Todas | Memória virtual de volta para "gerenciada pelo Windows" se estiver desativada ou pequena demais. Serviços agrupados em menos processos `svchost` |

Agrupar os serviços diminui bastante o número de processos no Gerenciador de Tarefas, mas quase não muda o FPS. O ganho real com pouca RAM vem do Modo Sessão de Jogo.

### Prioridade permanente [5]

Grava no registro, em `Image File Execution Options\jogo.exe\PerfOptions`, para o Windows abrir o jogo **sempre** com prioridade "Acima do normal" ou "Alta", sem nenhum programa rodando junto.

### Avançado [8]

Os ganhos aqui são pequenos, de 0 a 3%. Cada ajuste explica o que faz, pergunta antes e entra no **[R] Restaurar**:

- Integridade de Memória (VBS/HVCI)
- Modo MSI da placa de vídeo
- `Win32PrioritySeparation` em 0x26
- Resolução de timer global (Windows 11)
- Desligar o Power Throttling
- Exclusão do Defender para as pastas de jogos

### Seja honesto com o cliente

Os ajustes do Windows costumam dar de 0 a 10% de FPS médio, e a melhora maior aparece no *1% low*, ou seja, menos travadinhas. Os ganhos grandes vêm do que a verificação aponta:

- Monitor na taxa de atualização certa
- XMP/EXPO ativado na BIOS
- Dual channel
- Resizable BAR ligado
- Driver de vídeo atualizado
- Jogos em SSD
- Temperatura sob controle: limpeza e pasta térmica
- No notebook, jogar na tomada e na placa dedicada

O script **não** faz o que costuma piorar ou deixar o PC inseguro: desligar a memória virtual, desligar as proteções contra Spectre/Meltdown, usar "limpadores de RAM" em loop ou aplicar ajustes de rede como Nagle/TcpAckFrequency, que não mudam nada nos jogos atuais.

## Limpeza profunda

O `Limpeza-Profunda.ps1` sempre limpa:

- Temporários de todos os usuários e do Windows, só os com mais de 24 h, para não atrapalhar uma instalação em andamento
- Logs com mais de 30 dias e relatórios de erro
- Cache do Windows Update e da Otimização de Entrega
- Lixeira de todas as unidades

Ele pergunta antes de remover:

- Dumps de tela azul
- Cache dos navegadores. Não apaga senhas nem histórico, e só roda com os navegadores fechados
- Limpeza de componentes com DISM
- Pasta `Windows.old`

No fim, mostra quanto foi liberado em cada categoria. O log vai para `C:\ProgramData\OtimizadorWindows\limpeza-*.txt`.

O script não entra em atalhos de pasta (junções e links simbólicos), para nunca apagar algo fora da pasta limpa. Ele também não mexe no Prefetch nem nos Logs de Eventos.

```powershell
.\Limpeza-Profunda.ps1 -Simular                              # só calcula quanto liberaria
.\Limpeza-Profunda.ps1 -SemPerguntas -IncluirDism            # automático
.\Limpeza-Profunda.ps1 -DiasLogs 7 -HorasTemp 0 -LogDetalhado # mais agressivo, loga cada arquivo
```

## Segurança e como desfazer

- O `Otimizar-Windows.ps1` cria um **Ponto de Restauração** e guarda o valor original de tudo o que muda em `C:\ProgramData\OtimizadorWindows\backup.json`.
- A opção **[R]** do menu, ou `-Restaurar`, desfaz as alterações. Os aplicativos removidos voltam pela Microsoft Store.
- Use `-Simular` para ver o que seria feito sem mudar nada.
- Os logs de todos os scripts ficam em `C:\ProgramData\OtimizadorWindows`.
- Nenhum script desativa o Windows Update, o Defender ou o Firewall.

## Parâmetros úteis

```powershell
.\Otimizar-Windows.ps1 -Simular                    # só mostra o que faria
.\Otimizar-Windows.ps1 -Recomendado                # aplica tudo sem perguntas
.\Otimizar-Windows.ps1 -Recomendado -RemoverApps   # também remove os apps
.\Otimizar-Windows.ps1 -Restaurar                  # desfaz
.\Diagnostico-PC.ps1 -Pasta E:\Relatorios          # salva o relatório no pendrive
.\Reparar-Windows.ps1 -Completo                    # DISM + SFC + CHKDSK sem perguntas
.\Pos-Formatacao.ps1 -Basico                       # instala o pacote básico
.\Otimizar-Jogos.ps1 -SessaoJogo cs2.exe           # Modo Sessão de Jogo direto
```

## Observações

- As listas de serviços, aplicativos removidos e programas do pós-formatação ficam no início de cada script e podem ser editadas.
- As alterações de usuário (efeitos visuais, anúncios etc.) valem para a conta que confirmou a permissão de administrador. Rode logado na conta do cliente.
- Com a indexação desativada, a busca do Outlook fica mais lenta. Se o cliente depende disso, responda "N" na pergunta.

## Testes automáticos

A pasta `Testes` tem testes que verificam os scripts **sem executá-los** e **sem alterar o sistema**:

| Arquivo | O que verifica |
|---|---|
| `Sintaxe.Tests.ps1` | Todos os scripts abrem no Windows PowerShell 5.1 sem erro; UTF-8 com BOM; CRLF; `#Requires -Version 5.1`; parâmetros usados pelo AG Vexa, pelo `Iniciar.bat` e pelo Pós-Formatação continuam existindo; `.bat` em ASCII e CRLF |
| `CodigoCSharp.Tests.ps1` | O código C# embutido no `Otimizar-Jogos.ps1` compila no compilador do PowerShell 5.1 (C# 5) |
| `Backup.Tests.ps1` | Backup e restauração do registro com as funções reais dos scripts, numa chave de teste em `HKCU\Software\AGVexaTestes` (apagada no fim): valor original guardado, restauração de DWORD/texto, valor novo removido, chave criada removida, modo simulação sem gravação, leitura de backups antigos |
| `Conformidade.Tests.ps1` | As regras do projeto: sem limpeza de RAM, sem desligar HVCI/Defender/Windows Update, ajustes experimentais só com confirmação (padrão Não), sem prioridade Tempo Real |

No Windows (não precisa de administrador):

```powershell
Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
.\Testes\Executar-Testes.ps1                 # testes + análise estática
.\Testes\Executar-Testes.ps1 -Conformidade   # só as regras do projeto
```

O GitHub Actions (workflow **Qualidade**) roda tudo isso no Windows a cada envio, compila o AG Vexa e verifica os scripts de leads. Os testes de **Conformidade** ainda não bloqueiam: eles mostram o que será corrigido na próxima etapa.

## Busca de leads (Google Places)

O `leads/buscar_leads.py` busca comércios locais na Google Places API (New), pela Text Search, e salva Nome, Telefone, Endereço, Website e Nota em `leads_locais.csv`.

1. No Google Cloud, ative a **Places API (New)** e crie uma chave de API.
2. Instale a dependência e rode:

```bash
pip install -r leads/requirements.txt
export GOOGLE_PLACES_API_KEY="sua-chave"     # no PowerShell: $env:GOOGLE_PLACES_API_KEY="sua-chave"
python leads/buscar_leads.py "padaria em Eldorado, Contagem"
```

Sem o termo, o script pergunta. Opções: `-o arquivo.csv`, `-m 20` (máximo de resultados, até 60, o limite da API) e `--separador ,`. O CSV sai em UTF-8 com BOM e separado por `;`, para abrir direto no Excel em português.
