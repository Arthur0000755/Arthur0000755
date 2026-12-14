# Kit de Manutenção do Windows

Scripts em PowerShell para técnicos otimizarem, diagnosticarem e repararem PCs com Windows 10 e 11, inclusive máquinas antigas com HD mecânico.

Versão atual: **1.1.0**. O que mudou em cada versão está no [`CHANGELOG.md`](CHANGELOG.md).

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
- **Alterações:** o que o kit vai mudar e o que já mudou neste PC (veja abaixo).
- **Relatório do cliente:** marque as recomendações, escreva as observações e gere o relatório com a marca da AG Vexa. Ele inclui a configuração do PC, os serviços feitos, o FPS antes e depois e o link do diagnóstico. No navegador, **Ctrl+P > Salvar como PDF** gera o arquivo para mandar no WhatsApp.
- **Histórico:** todos os atendimentos, com busca por nome, telefone ou equipamento.

Os atendimentos ficam na pasta `Atendimentos`, ao lado do `AGVexa.exe` (no pendrive). Se não der para gravar lá, ficam em `Documentos\AG Vexa`. Essa pasta está no `.gitignore`: dados de clientes nunca vão para o GitHub.

### Aba Alterações

O botão **Ler o estado deste PC** roda o `Estado-Kit.ps1`, numa janela minimizada do PowerShell. Esse script **só lê** o sistema e os arquivos do kit, e grava o resultado em `estado-alteracoes.json` na pasta do atendimento. A aba mostra três quadros:

- **Prévia da otimização recomendada:** cada ajuste de registro do catálogo, com o valor atual, o novo e a situação (*Alterar*, *Já aplicado* ou *Pulado* e o motivo). O botão **Otimização recomendada** (em Ferramentas) agora abre esta prévia antes de perguntar, com a resposta padrão **Não**. Serviços, tarefas agendadas, limpeza e disco também fazem parte da otimização e aparecem na janela do PowerShell e no log.
- **O que pode ser desfeito:** o backup dos dois otimizadores, agrupado por ajuste. **Ver itens** mostra o valor original de cada item. **Restaurar o selecionado** mostra o que volta e, depois da confirmação, roda `Otimizar-Windows.ps1` ou `Otimizar-Jogos.ps1 -Restaurar -Grupo "<ajuste>"`. O mesmo motor do **[R]** é usado. O programa lê o backup de novo e registra o resultado no atendimento: *Restaurado (saiu do backup)* ou *Restauração INCOMPLETA*, quando algum item falhou e o ajuste continua no backup.
- **Histórico de alterações:** as últimas 300 linhas do diário (`diario-alteracoes.json`), com data, otimizador, ação, ajuste, item, antes e depois.

Se um backup estiver ilegível, a aba avisa em vermelho e não mostra grupos dele (nada é inventado). Para restaurar **tudo** de uma vez, continuam os botões *Desfazer otimização do Windows* e *Desfazer otimização para jogos*.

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
| `Estado-Kit.ps1` | Grava em JSON a prévia da otimização recomendada, o backup por ajuste e o diário, para a aba **Alterações** do AG Vexa | Não (só lê) |
| `KitComum.psm1` | Módulo usado pelos dois otimizadores: log, backup e alterações no registro com verificação. **Não rode direto, mas mantenha na mesma pasta**, senão os otimizadores não abrem | — |
| `Catalogo-Ajustes.json` | Lista de todos os ajustes de registro dos otimizadores, com nível, justificativa e como medir. **Mantenha na mesma pasta**: sem ele nenhum ajuste é aplicado | — |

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
2. **[2] Medir FPS (antes)**: com o jogo aberto, um **contador de FPS aparece no canto da tela** enquanto você joga, com o FPS atual, a média, o *1% low* e o tempo. No fim, também mostra o **frametime** (médio, o tempo em que ficam 99% dos quadros e a variação). A medição só termina quando você aperta **Ctrl+Shift+F** ou fecha o jogo. Se quiser, dá para definir um tempo limite. Usa o [PresentMon](https://github.com/GameTechDev/PresentMon), ferramenta gratuita da Intel. **O kit não baixa nada sozinho:** baixe o `PresentMon-x.x.x-x64.exe` na [página oficial](https://github.com/GameTechDev/PresentMon/releases) e coloque na pasta do kit (na primeira vez, o script mostra o passo a passo e pode abrir a página). Antes de usar, o kit confere se o arquivo tem **assinatura digital válida da Intel**; se não tiver, não usa.
   - O contador aparece por cima do jogo nos modos "janela sem bordas" e "tela cheia sem bordas". Em "tela cheia exclusiva" ele pode ficar escondido, mas a medição funciona do mesmo jeito.
3. **[3] Otimizações**: Modo de Jogo, Game DVR desligado, otimização de jogos em janela, mouse sem aceleração, plano de energia Desempenho Máximo e a **verificação da memória** (veja abaixo). O agendador multimídia (MMCSS) e o HAGS ficam como estão; os dois são opcionais no [8] Avançado.
4. **[9] Modo automático**: ativa a sessão de jogo sozinha sempre que um jogo abrir (veja abaixo).
5. Reiniciar.
6. **[2] Medir FPS (depois)**, com o jogo rodando na sessão: o script mostra a diferença em % em relação ao "antes".

Para comparar de forma justa, use a mesma cena, resolução e configuração gráfica, e deixe V-Sync e limitador de FPS desligados.

### Modo Sessão de Jogo [4]

Ele abre numa janela separada, então o menu continua livre para medir o FPS ao mesmo tempo. Enquanto o jogo está aberto, a sessão:

- impede o Windows de economizar energia no jogo (EcoQoS desligado só para ele);
- **prioridade Alta de CPU para o jogo é opcional** e vem desligada: a sessão pergunta (padrão Não), porque o ganho costuma ser pequeno e alguns anti-cheats não aceitam. Tempo Real nunca é usado. O modo automático não usa prioridade Alta;
- baixa a prioridade de launchers (Epic, EA, Ubisoft, Battle.net, Steam), navegadores, OneDrive/Google Drive e Teams. A memória desses programas não é mexida;
- pausa o Windows Update, o BITS e a Otimização de Entrega. Se o Windows estiver em HD, pausa também a indexação. Se uma atualização estiver sendo instalada, o Windows Update não é pausado. Tudo é retomado no fim;
- mostra a RAM livre e o cache em espera durante o jogo, e no fim a **RAM livre mínima** (medição real);
- mede a temperatura e mostra no fim se a **CPU ou a GPU perdeu velocidade por esquentar**. A GPU só é medida em placas NVIDIA.

A sessão **não limpa a memória em espera nem esvazia a memória de outros programas**: a memória em espera é o cache do Windows, e limpá-la faz o sistema ler de novo do disco o que já estava pronto.

Quando o jogo fecha, tudo volta ao normal sozinho, e nada fica alterado. Se a janela for fechada no X, os serviços pausados voltam na próxima vez que o script abrir. Para iniciar direto: `.\Otimizar-Jogos.ps1 -SessaoJogo cs2.exe` (com `-PrioridadeAlta` para usar prioridade Alta).

### Modo automático [9]

Instala uma tarefa agendada, **"KitManutencao - Sessao de Jogo"**, que roda **na conta de quem instalou, quando essa pessoa faz login**, numa janela **minimizada** na barra de tarefas ("Kit de Manutenção - modo automático da sessão de jogo"). Ela fica esperando um jogo abrir e ativa o Modo Sessão de Jogo sozinha. O cliente só joga. Fechar essa janela desliga o modo automático até o próximo login.

- **Instale logado na conta do cliente** (a que joga). A tarefa usa privilégios de administrador só para pausar o Windows Update e mudar prioridades durante o jogo.
- **Tarefa de versões anteriores:** as versões antigas do kit criavam a tarefa escondida, como SYSTEM. A opção [9] avisa quando encontra uma assim; use [9] > [1] para trocar pela nova.

- **Jogos reconhecidos sozinhos:** os instalados pela Steam, Epic, Xbox, EA, Ubisoft, Riot e GOG, e os das pastas `Games`/`Jogos` de qualquer disco. Um programa só conta como jogo quando passa de 300 MB de RAM. Launchers, instaladores, anti-cheat e programas de erro são ignorados.
- **Jogo em outra pasta:** cadastre pela opção [9] > [2].
- **Cópia no PC:** o script e o `KitComum.psm1` são copiados para `C:\ProgramData\OtimizadorWindows`, então o pendrive pode ir embora.
- **Relatório:** a duração, a RAM livre mínima e a temperatura de cada sessão ficam em `C:\ProgramData\OtimizadorWindows\sessao-automatica.txt`. Também dá para ver pela opção [9] > [4].
- **Quanto pesa:** confere os processos a cada 5 segundos e quase não usa CPU.
- **Como remover:** pela opção [9] > [5] ou pelo **[R] Restaurar**.

### Verificação da memória

A opção [3] confere a memória sem desligar nenhum mecanismo do Windows:

- **Memória virtual:** se estiver desativada ou pequena demais, volta para "gerenciada pelo Windows". Sem ela, jogos fecham sozinhos.
- **Compressão de memória:** é mantida como está. Se estiver desligada (por outro programa ou por uma versão anterior do kit), o script pergunta se quer religar (padrão do Windows). Se o SysMain estiver desativado, ele é religado, porque a compressão depende dele.

### Ajustes retirados (E1)

Versões anteriores do kit aplicavam, sem perguntar, ajustes sem ganho comprovado. Eles foram retirados:

| Ajuste | Antes | Agora |
|---|---|---|
| `SvcHostSplitThresholdInKB` | Igual à RAM instalada | Removido |
| `SystemResponsiveness` / `NetworkThrottlingIndex` | 10 / sem limite | Padrão do Windows (20 / 10) |
| MMCSS `Tasks\Games` (Priority, Scheduling, SFIO) | 6 / High / High | Padrão do Windows (2 / Medium / Normal) |
| Compressão de memória com 32 GB+ | Desligada | Mantida |
| HAGS | Ligado na opção [3] (padrão Sim) | Não é alterado; opção manual no [8] |
| Limpeza da memória em espera e de outros programas | Na sessão de jogo | Removida |
| Desligar a Integridade de Memória (HVCI) e excluir pastas no Defender | No [8] | Removidos |

Se o PC ainda estiver com o valor que o kit gravava, as opções [8] do Otimizar-Windows e [3] do Otimizar-Jogos mostram cada item e perguntam se quer voltar ao valor original (do backup) ou ao padrão do Windows. O **[R] Restaurar** continua desfazendo tudo o que o kit alterou, inclusive exclusões do Defender e o HVCI de versões antigas.

### Prioridade permanente [5]

Grava no registro, em `Image File Execution Options\jogo.exe\PerfOptions`, para o Windows abrir o jogo **sempre** com prioridade "Acima do normal" ou "Alta", sem nenhum programa rodando junto.

### Avançado [8]

Os ganhos aqui são pequenos ou dependem do hardware. Cada ajuste explica o que faz, pergunta antes (padrão Não) e entra no **[R] Restaurar**. Meça o FPS antes e depois:

1. Modo MSI da placa de vídeo
2. `Win32PrioritySeparation` em 0x26
3. Resolução de timer global (Windows 11)
4. Desligar o Power Throttling
5. **Agendamento de GPU por hardware (HAGS):** liga ou desliga. Antes, verifica pelo DxDiag se o driver suporta. O efeito depende da placa, do driver e do jogo; o DLSS 3 exige HAGS ligado.
6. **Perfil multimídia para jogos (MMCSS) — EXPERIMENTAL:** `SystemResponsiveness`, `NetworkThrottlingIndex` e a tarefa `Games` do agendador multimídia. Só afeta jogos que se registram no MMCSS e não tem ganho comprovado. Fica marcado como escolha do técnico e pode ser desfeito na mesma opção.

A Integridade de Memória (HVCI) e o Windows Defender **não são alterados** pelo kit. A verificação [1] avisa se a Integridade de Memória estiver desligada.

### Seja honesto com o cliente

O kit **não promete ganho de FPS**: o efeito dos ajustes do Windows varia de PC para PC e pode ser nenhum. O único número que vale é o medido no próprio PC com a opção [2], antes e depois (veja *Evidência: funcionamento técnico x ganho de desempenho*). Quando há diferença, ela costuma aparecer mais no *1% low* (menos travadinhas) do que no FPS médio. Os ganhos grandes vêm do que a verificação aponta:

- Monitor na taxa de atualização certa
- XMP/EXPO ativado na BIOS
- Dual channel
- Resizable BAR ligado
- Driver de vídeo atualizado
- Jogos em SSD
- Temperatura sob controle: limpeza e pasta térmica
- No notebook, jogar na tomada e na placa dedicada

O script **não** faz o que costuma piorar ou deixar o PC inseguro: desligar a memória virtual, a compressão de memória, a Integridade de Memória, o Defender ou as proteções contra Spectre/Meltdown; limpar a memória em espera ("limpadores de RAM"); usar prioridade Tempo Real; ou aplicar ajustes de rede como Nagle/TcpAckFrequency, que não mudam nada nos jogos atuais.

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

## Catálogo de ajustes

Todo ajuste de registro que os otimizadores fazem está no `Catalogo-Ajustes.json`, com:

- **ID** (ex.: `WIN-PRIV-TELEMETRIA`), categoria e título;
- **nível**: *Comprovado* (o efeito **técnico** é documentado: o Windows faz o que o ajuste diz), *Dependente* (o efeito depende do hardware, do driver ou do disco) ou *Experimental* (sem efeito comprovado, só para teste). **Nenhum nível significa ganho de desempenho garantido**;
- **build mínimo** do Windows, quando o ajuste só existe em versões mais novas;
- **justificativa** e **como medir** o resultado;
- os valores de registro exatos.

Como funciona:

- **Prévia antes de aplicar:** antes de cada grupo, o script mostra cada valor *atual → novo* e se ele vai ser alterado, já está aplicado ou será pulado (build ou tipo diferente). A prévia também vai para o log. Depois pergunta se aplica.
- **Só o que está no catálogo:** se um valor gravado pelo script não bater com o catálogo (caminho, nome, tipo ou valor), nada é gravado. Se o catálogo estiver faltando ou com erro, nenhum ajuste é aplicado.
- **Experimental** só pelo [8] Avançado do Otimizar-Jogos, com pergunta de resposta padrão **Não**. Nunca entra no modo `-Recomendado`.
- O ID de cada ajuste fica registrado no backup, o que permite restaurar por item ou por categoria.

A lista completa, com os valores, está em [`Docs/Catalogo-Ajustes.md`](Docs/Catalogo-Ajustes.md).

## Tudo o que o kit altera

Cada alteração no Windows, com o porquê, o nível de evidência do efeito **técnico** e como desfazer. O nível segue a escala do catálogo (*Comprovado*, *Dependente*, *Experimental*); *Sem desempenho* marca o que é de privacidade, espaço ou estabilidade, sem ganho de velocidade esperado. Nenhum nível é promessa de ganho: o ganho só existe se for medido no PC (veja *Evidência* abaixo).

| Script | Alteração | Por quê | Nível | Pergunta | Como desfazer |
|---|---|---|---|---|---|
| Otimizar-Windows | Políticas de privacidade, recursos (Widgets, Copilot, Bing), apps em segundo plano, efeitos visuais, atraso de inicialização, Game DVR, entrega otimizada | Um ajuste de registro por item, com justificativa própria | Ver o catálogo (Comprovado/Dependente) | Prévia *atual → novo* e pergunta por grupo | [R] por item, categoria ou tudo; aba *Alterações* |
| Otimizar-Windows | Serviços desativados (telemetria, Registro Remoto, Fax...) | Sem uso em PC doméstico; telemetria e superfície de ataque | Sem desempenho | Pela opção [3] / recomendada | [R]: volta o `Start` original |
| Otimizar-Windows | Serviços em modo manual (Xbox, Mapas, Insider...) | Não iniciam com o Windows; iniciam sozinhos se um programa pedir | Comprovado (efeito); ganho pequeno, medir | Pela opção [3] / recomendada | [R] |
| Otimizar-Windows | Spooler, Windows Search, SysMain | Dependem do uso e do disco | Dependente / Sem desempenho | Sempre, padrão **Não** (Search: Sim só em HD; SysMain nunca em HD) | [R] |
| Otimizar-Windows | Tarefas agendadas de telemetria | Coleta e envio de dados | Sem desempenho | Pela opção [4] / recomendada | [R]: reabilita a tarefa |
| Otimizar-Windows | Plano Alto desempenho | Menos queda de frequência | Dependente | Desktop padrão Sim; notebook padrão **Não** | [R]: plano anterior |
| Otimizar-Windows | `disablelastaccess 1`; TRIM ligado no SSD | Menos escrita no disco; TRIM é o padrão do Windows | Dependente / Comprovado | Pela opção [9] / recomendada | [R]: valor anterior do fsutil |
| Otimizar-Windows | SysMain religado em HD | Acelera a abertura de programas no HD | Dependente | Pela opção [9], só em HD com SysMain desativado | [R] |
| Otimizar-Windows | Limpeza de temporários, WER, cache do Windows Update, lixeira; DISM opcional | Espaço em disco | Sem desempenho | Pela opção [2] / recomendada; DISM com pergunta padrão **Não** | **Sem volta** (só caches e temporários que o Windows recria) |
| Otimizar-Windows | Remoção de apps pré-instalados | Espaço, atalhos e notificações | Sem desempenho | Lista e pergunta padrão **Não** (ou `-RemoverApps`) | **Sem volta pelo kit**: reinstalar pela Microsoft Store |
| Otimizar-Jogos | Modo de Jogo, Game DVR, jogos em janela, GPU dedicada, prioridade permanente | Ajustes de registro do catálogo | Ver o catálogo | Prévia e pergunta | [R]; aba *Alterações* |
| Otimizar-Jogos | Avançado: MSI, timer, Power Throttling, HAGS, MMCSS | Dependem da placa, do driver e do jogo | Dependente / **Experimental** | Uma pergunta por item, experimentais com padrão **Não** | [R] |
| Otimizar-Jogos | Plano Desempenho Máximo (desktop) ou Alto desempenho (notebook) | Menos queda de frequência no jogo | Dependente | Pela opção [3]; notebook com pergunta e nunca Ultimate | [R] |
| Otimizar-Jogos | Memória virtual de volta ao automático; compressão de memória religada | Evitar jogo fechando por falta de memória; voltar ao padrão do Windows | Comprovado | Só se estiverem desligadas; compressão com pergunta | [R] |
| Otimizar-Jogos | Sessão de jogo: prioridade baixa para programas de fundo (launchers, navegadores, nuvem), pausa do Windows Update | Menos disputa de CPU e disco durante o jogo | Dependente | Ao iniciar a sessão | **Desfaz sozinho** ao fechar o jogo |
| Otimizar-Jogos | Tarefa do modo automático | Inicia a sessão quando um jogo abre | Dependente | Só se o técnico ativar | Opção [9] > [5] ou [R] |

Detalhes de cada item fora do registro (lista completa de serviços, tarefas, apps e programas, condição, backup e como medir): [`Docs/Alteracoes-do-Kit.md`](Docs/Alteracoes-do-Kit.md). Os ajustes de registro, valor por valor: [`Docs/Catalogo-Ajustes.md`](Docs/Catalogo-Ajustes.md). Os testes de conformidade conferem que essas duas páginas listam tudo o que os scripts alteram.

## Evidência: funcionamento técnico x ganho de desempenho

São duas coisas diferentes, e o kit não mistura as duas:

| | Evidência de **funcionamento técnico** | Evidência de **ganho real de desempenho** |
|---|---|---|
| **O que responde** | O ajuste foi gravado certo, tem backup e volta ao original? | O PC ficou mais rápido para *este* cliente? |
| **De onde vem** | Testes automáticos (CI), prévia, log, diário de alterações, documentação da Microsoft citada no catálogo | **Só** de medição no próprio PC, antes e depois, nas mesmas condições |
| **Exemplos** | `KitComum.Tests`, `Backup.Tests`, `Conformidade.Tests`; "valor atual → novo" na prévia; `diario-alteracoes.json` | FPS médio, 1% low e frametime pela opção [2] do Otimizar-Jogos; consumo em repouso e tempo de boot pela medição do sistema (veja *Medição antes e depois*); para os outros ajustes, a coluna *Como medir* do catálogo |
| **O que NÃO prova** | Que o PC ficou mais rápido | Que o ajuste é seguro ou reversível (isso é a outra coluna) |

- Os testes do CI rodam numa chave de teste do registro, num Windows Server. Eles provam a lógica (validação, backup, restauração), **não** medem desempenho.
- O nível **Comprovado** do catálogo é sobre o efeito técnico (ex.: "a política desliga o Copilot"), não sobre velocidade.
- Um ganho só deve ser dito ao cliente com a medição de antes e depois do PC dele. Sem medição, o certo é dizer que **não foi medido**. Medição feita com o jogo, a resolução ou os programas abertos diferentes não serve de comparação.
- O kit não inventa nem estima números: o histórico de FPS (`fps-historico.json`) e o de medições do sistema (`medicoes-sistema.json`) só guardam o que foi medido; o resto aparece como **indisponível**.

## Medição antes e depois

São duas medições, e as duas só guardam o que foi medido de verdade.

**Jogo: [2] Medir FPS** (`Otimizar-Jogos.ps1`), com o PresentMon. Grava em `fps-historico.json`:

| Métrica | O que é |
|---|---|
| FPS médio | Quadros por segundo na medição (os 5 s iniciais ficam de fora) |
| 1% low | FPS médio dos 1% quadros mais lentos |
| Frametime médio | Tempo médio entre quadros, em ms |
| Frametime 99% | 99% dos quadros saíram em até esse tempo (ms) |
| Variação | Desvio padrão do frametime (ms). Menor = imagem mais constante |
| Latência de entrada | **Indisponível**: exige equipamento ou ferramenta própria (ex.: NVIDIA Reflex Analyzer). O kit não estima |

Medições feitas antes desta versão não têm frametime: aparecem como `indisp.` no [7] Histórico.

**Sistema em repouso: [12] no `Otimizar-Windows.ps1` ou [M] no `Otimizar-Jogos.ps1`.** Mede o PC parado por 20 segundos e grava em `medicoes-sistema.json`:

| Métrica | Fonte | Quando fica indisponível |
|---|---|---|
| RAM em uso e memória comprometida | `Win32_OperatingSystem`, contador de memória | Raro |
| CPU em repouso e frequência da CPU | Contadores de desempenho, média de 20 s | Contadores desligados ou corrompidos |
| GPU em repouso | Contadores de GPU do Windows (como o Gerenciador de Tarefas) | Windows 10 antigo (antes do 1709) ou driver sem suporte |
| Processos, serviços, programas na inicialização | `Get-Process`, `Get-Service`, `Win32_StartupCommand` | Raro |
| Tempo de inicialização | Evento 100 do *Diagnostics-Performance*, registrado pelo próprio Windows | Inicialização rápida ativa, ou o Windows ainda não registrou o boot atual (alguns minutos depois de ligar). Um evento de um boot anterior **não** é usado |
| Temperatura da zona térmica | ACPI (BIOS) | Muitas placas-mãe não informam |
| Temperatura e frequência da GPU | `nvidia-smi` do driver | Placas que não são NVIDIA |

Também lista os 5 processos que mais usaram CPU e memória durante a medição.

**Comparar ([2] no menu de medição):** escolha a medição de antes e a de depois. O kit mostra cada métrica com a diferença e grava um relatório em `relatorio-medicao-<data>.txt`. Regras do relatório:

- Uma métrica indisponível em qualquer uma das medições aparece como **indisponível** e **não entra na comparação**.
- Diferença menor que 5% aparece como **variação pequena**, não como ganho.
- Há um aviso quando a versão do Windows mudou entre as medições ou quando uma delas foi feita menos de 5 minutos depois de ligar.
- Esses números mostram o consumo do PC parado; **não** são ganho em jogos. Para jogos, use o [2] Medir FPS.

Para a comparação valer, reinicie, espere uns 5 minutos, feche os programas e meça nas mesmas condições antes e depois.

## Hardware detectado

Opção **[13]** no `Otimizar-Windows.ps1` e **[H]** no `Otimizar-Jogos.ps1`. Só lê o sistema; nada é alterado.

| Item | Como é detectado |
|---|---|
| Windows 10 ou 11, edição, versão (ex.: 24H2) e build | Registro `CurrentVersion`. O Windows 11 é reconhecido pelo build (22000+), porque o nome do produto no registro ainda diz "Windows 10" |
| Processador, núcleos e threads | `Win32_Processor` |
| CPU híbrida (núcleos P e E) | Classe de eficiência de cada núcleo informada pelo Windows (`GetLogicalProcessorInformationEx`) |
| RAM: total, pentes, tipo e velocidade | `Win32_PhysicalMemory` |
| Placas de vídeo: tipo (integrada, dedicada ou sem driver), VRAM e versão/data do driver | `Win32_VideoController` e registro do driver (a VRAM do WMI não passa de 4 GB). Em NVIDIA, mostra também a versão do site (ex.: 560.94) |
| Disco do Windows: modelo, SSD ou HD, barramento | `Get-PhysicalDisk` |
| Placa-mãe e BIOS | `Win32_BaseBoard` e `Win32_BIOS` |
| Notebook ou desktop, tomada ou bateria | Bateria e tipo de gabinete |
| HAGS e MPO | Registro (`HwSchMode` e `OverlayTestMode`). Só informa: o MPO nunca é alterado pelo kit |

O que não puder ser detectado aparece como **indisponível**, com o motivo.

**Recomendações pelo hardware:** a tela mostra só o que se aplica àquele PC. Por exemplo, um PC de 8 GB e um de 32 GB recebem orientações diferentes. Os casos tratados são:

- Windows 10 (sem suporte gratuito desde 14/10/2025);
- CPU híbrida, que no Windows 10 recebe aviso do Thread Director do Windows 11. O kit nunca força afinidade;
- placa dedicada com menos de 4 GB de VRAM;
- 8 GB de RAM ou menos;
- um só pente de memória;
- Windows em HD mecânico;
- notebook, ou notebook na bateria;
- placa sem driver;
- MPO desativado manualmente.

Nenhuma delas aplica alteração ou promete ganho de FPS.

**Onde o hardware é usado:**

- **[1] Verificação do PC gamer:** mostra os pontos de Windows 10, CPU híbrida, pouca VRAM e MPO.
- **Power Throttling no [8] Avançado:** numa CPU híbrida, avisa que desligá-lo pode tirar tarefas de segundo plano dos núcleos E.
- **Medição do sistema:** cada medição guarda o processador, a RAM e as placas com a versão do driver. A comparação avisa se algum deles mudou entre o antes e o depois, porque um driver novo também muda os números.

## Diário de alterações e restauração por item

- **Diário único:** `C:\ProgramData\OtimizadorWindows\diario-alteracoes.json` registra cada alteração dos dois otimizadores (data, script, ID do ajuste, item, valor **antes** e **depois**) e cada restauração (restaurado ou falhou, com o motivo). Pode ser visto pelo **[R] > [4]**.
- **[R] Restaurar** agora oferece:
  - **[1] Tudo**: como antes;
  - **[2] Por categoria**: ex.: só *Efeitos visuais*, *Privacidade*, *Serviços*, *Tarefas agendadas*;
  - **[3] Por item**: um ajuste do catálogo (ex.: `JOG-AV-HAGS`) ou um item que não está no catálogo;
  - **[4] Ver o diário**.
- Na restauração por item ou categoria, os itens restaurados saem do backup e vão para o histórico (`backup-restaurado-parcial-<data>.json`). O resto continua guardado. Se algum item falhar, **nada sai do backup**, como na restauração total.
- **Backups de versões anteriores** são importados sem perda: cada valor de registro é ligado ao ajuste do catálogo pelo caminho e nome (o que não tem correspondência fica na categoria *Outros*), e antes da primeira regravação o arquivo original é copiado intacto para `backup.antes-e4.json` (ou `backup-jogos.antes-e4.json`).
- O diário é histórico. Quem garante a restauração continua sendo o backup: se o diário não puder ser gravado, aparece um aviso, mas a alteração com backup confirmado segue normalmente.

## Segurança e como desfazer

- O `Otimizar-Windows.ps1` cria um **Ponto de Restauração** e guarda o valor original de tudo o que muda em `C:\ProgramData\OtimizadorWindows\backup.json`.
- O `Otimizar-Jogos.ps1` faz o mesmo em `backup-jogos.json`.
- **Backup antes de cada alteração:** o valor original vai para o arquivo de backup no disco *antes* de cada mudança. Se o backup não puder ser gravado (disco cheio, pasta sem permissão), a alteração é **bloqueada** e o log mostra "Alteração BLOQUEADA". Se o backup que já existe estiver corrompido, o script avisa e não altera nada, para não perder os valores originais guardados nele. O arquivo é gravado num temporário e trocado de uma vez, então uma queda de energia não deixa um backup pela metade.
- **Verificações do registro:** antes de gravar, o kit confere a versão (build) do Windows quando o ajuste só existe em versões mais novas, se a chave existe quando o ajuste depende de um componente instalado, e se o tipo do valor atual é o mesmo do novo. Se algo não bater, o item é pulado e o motivo vai para o log. Valores que já estão certos não são regravados.
- A opção **[R]** do menu, ou `-Restaurar`, desfaz as alterações. Cada item restaurado ou que falhou aparece no log e no relatório `relatorio-backup-restaurado-<data>.json`. O backup só é guardado como histórico (`backup-restaurado-<data>.json`) quando **todos** os itens voltaram. Se algum falhar, o script avisa "Restauração INCOMPLETA", **mantém o backup original intacto** e o [R] pode ser usado de novo depois de corrigir o problema (restaurar de novo o que já voltou não muda nada). Os aplicativos removidos voltam pela Microsoft Store.
- Use `-Simular` para ver o que seria feito sem mudar nada.
- Os logs de todos os scripts ficam em `C:\ProgramData\OtimizadorWindows`.
- Nenhum script desativa o Windows Update, o Defender ou o Firewall.

## Antivírus

O Microsoft Defender chegou a bloquear o `Otimizar-Jogos.ps1` como "Cavalo de Tróia" (origem **AMSI**, o exame que o Windows faz no script na hora de rodar). Não havia nada malicioso, mas o script **juntava vários comportamentos que malwares também usam**: baixava um `.exe` da internet, se copiava para o `ProgramData` e criava uma tarefa **escondida, como SYSTEM**, que rodava desde o boot com `-ExecutionPolicy Bypass`. Na E7 isso mudou, sem esconder nada do antivírus:

| Antes | Agora |
|---|---|
| Baixava o PresentMon sozinho (`Invoke-WebRequest`) | O técnico baixa na página oficial; o kit só usa o arquivo com assinatura válida da Intel |
| Tarefa escondida (`-WindowStyle Hidden`), como SYSTEM, no boot | Tarefa na conta do usuário, ao fazer login, janela minimizada com título e explicação |
| Tarefa com `-ExecutionPolicy Bypass` | Tarefa com `RemoteSigned`; a cópia no `ProgramData` é desbloqueada (`Unblock-File`) na instalação |
| `dxdiag` rodando escondido | `dxdiag` minimizado |

Os scripts interativos ainda reabrem como administrador com `-ExecutionPolicy Bypass` (só na própria janela, que o técnico vê), como o `Iniciar.bat` faz.

**O que NÃO fazer:** desligar o Defender, desligar a proteção em tempo real ou criar exclusões para a pasta do kit. Nenhum script do kit faz isso (é regra do projeto).

**Se o Defender acusar algum script mesmo assim:**

1. Na **Segurança do Windows > Proteção contra vírus e ameaças > Histórico de proteção**, anote o nome da ameaça.
2. Envie o arquivo para análise como falso positivo no [portal oficial de envio de arquivos da Microsoft](https://www.microsoft.com/wdsi/filesubmission) (opção "Incorrectly detected as malware/malicious"). A resposta costuma sair em alguns dias e, se aceita, vale para todos os PCs após a atualização das definições.
3. Use a versão mais recente do kit (os scripts são examinados pelo Defender no CI a cada envio, veja *Testes automáticos*).

**Assinatura de código (opcional):** assinar os scripts com um certificado de assinatura de código (`Set-AuthenticodeSignature -FilePath .\Otimizar-Jogos.ps1 -Certificate $cert -TimestampServer <servidor do emissor>`) ajuda o antivírus a confiar no arquivo, principalmente com certificado de uma autoridade conhecida. **Reduz, mas não garante** que não haja alerta. Depois de assinado, qualquer edição invalida a assinatura e o script precisa ser assinado de novo.

## Parâmetros úteis

```powershell
.\Otimizar-Windows.ps1 -Simular                    # só mostra o que faria
.\Otimizar-Windows.ps1 -Recomendado                # aplica tudo sem perguntas
.\Otimizar-Windows.ps1 -Recomendado -RemoverApps   # também remove os apps
.\Otimizar-Windows.ps1 -Restaurar                  # desfaz
.\Otimizar-Windows.ps1 -Restaurar -Grupo 'WIN-VIS-EFEITOS - Animações e transparência'   # desfaz só um ajuste
.\Otimizar-Jogos.ps1 -Restaurar                    # desfaz as otimizações para jogos (sem abrir o menu)
.\Estado-Kit.ps1 -Saida C:\Temp\estado.json        # prévia, backup e diário em JSON (só leitura)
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
| `Sintaxe.Tests.ps1` | Todos os scripts abrem no Windows PowerShell 5.1 sem erro; UTF-8 com BOM; CRLF; `#Requires -Version 5.1`; parâmetros usados pelo AG Vexa, pelo `Iniciar.bat` e pelo Pós-Formatação continuam existindo; `.bat` em ASCII e CRLF; a versão do `Otimizar-Windows.ps1`, do AG Vexa e do `CHANGELOG.md` é a mesma |
| `CodigoCSharp.Tests.ps1` | O código C# embutido no `Otimizar-Jogos.ps1` compila no compilador do PowerShell 5.1 (C# 5) |
| `Backup.Tests.ps1` | Backup e restauração do registro com o módulo comum e o `[R] Restaurar` real de cada script, numa chave de teste em `HKCU\Software\AGVexaTestes` (apagada no fim): valor original guardado, restauração de DWORD/texto, valor novo removido, chave criada removida, modo simulação sem gravação, leitura de backups antigos; `-Grupo` restaura só o item escolhido e, com falha, deixa o backup intacto e marca a restauração como incompleta (E9) |
| `KitComum.Tests.ps1` | O módulo comum: build/chave/tipo conferidos antes de gravar, backup no disco antes da alteração, alteração bloqueada quando o backup falha ou está ilegível, simulação, restauração de QWORD/ExpandString/MultiString/Binary, restauração com falha parcial (3 itens, 1 falha: backup preservado, cada item registrado, nova tentativa), log e leitura de JSON |
| `KitComum.Tests.ps1` (catálogo) | Validação do catálogo; `Set-Reg -Ajuste` só grava o que está no catálogo (caminho, nome, tipo e valor) e registra o ID no backup; build mínimo do catálogo; prévia com valor atual, novo e situação; o Não do técnico é respeitado; experimental recusado sem confirmação própria; catálogo inválido ou ausente bloqueia tudo |
| `KitComum.Tests.ps1` (diário, E4) | Diário com data, script, ajuste, valor antes e depois; restauração por item e por categoria (só o escolhido volta, o resto fica no backup); falha numa restauração por item não tira nada do backup; backup de versão anterior importado, ligado ao catálogo, com cópia intacta e sem perda de entradas |
| `Conformidade.Tests.ps1` | As regras do projeto: sem limpeza de RAM, sem desligar HVCI/Defender/Windows Update/compressão de memória, MMCSS e HAGS só nas opções do Avançado com confirmação (padrão Não), prioridade Alta opcional, sem Tempo Real, nenhuma chamada a função inexistente; os otimizadores usam o `KitComum.psm1`, só gravam no registro pelo `Set-Reg` e conferem o resultado de cada backup; toda gravação cita um ajuste do catálogo; todo ajuste do catálogo é usado; experimentais só com pergunta de padrão Não; o catálogo não contém nada proibido (Defender, Windows Update, HVCI, SvcHost, Prefetch/SysMain/TRIM desligados); nenhuma mensagem promete ganho de FPS (percentual ou "mais FPS"); a latência de entrada nunca recebe número; o histórico de FPS é gravado de forma atômica; a medição do sistema está nos dois menus e toda métrica passa pelo `Get-Metrica`; a detecção de hardware só lê o sistema; o MPO nunca é alterado nem está no catálogo; nenhum script força afinidade de CPU; o hardware detectado está nos dois menus; nenhum script baixa arquivos da internet, abre janela escondida ou cria exclusões no Defender; a tarefa do modo automático é visível, na conta do usuário, ao fazer login e sem `Bypass`; o PresentMon só é usado com assinatura da Intel; a prévia do AG Vexa cobre exatamente os ajustes da otimização recomendada; o `Estado-Kit.ps1` e o `Get-EstadoKit` não gravam nada no sistema; `-Restaurar` repassa `-Grupo`/`-Categoria` e termina com código 1 quando a restauração fica incompleta; o plano Desempenho Máximo nunca é usado em notebook; o TRIM nunca é desligado; o `Docs/Alteracoes-do-Kit.md` lista cada serviço, tarefa, app e programa das listas dos scripts e o README aponta para ele (E10) |
| `Medicao.Tests.ps1` (E5) | Medição antes e depois: cada métrica é medida ou fica indisponível com o motivo (nunca zero ou estimada); medição real no Windows do CI; GPU, nvidia-smi e evento de boot ausentes viram indisponível; evento de um boot anterior é recusado; comparação só do que foi medido nos dois lados, variação abaixo de 5% não conta como ganho, avisos de build e de medição logo depois de ligar; relatório gravado; histórico acrescentado sem perda e preservado quando ilegível; frametime médio, 99% e variação |
| `Hardware.Tests.ps1` (E6) | Detecção de hardware: núcleos P/E pela classe de eficiência, VRAM do registro (QWORD, DWORD e binário, acima de 4 GB), tipo da placa pelo nome, versão do driver NVIDIA, MPO só lido; detecção real no Windows do CI (Windows, núcleos e threads iguais ao `Win32_Processor`, RAM, HAGS, MPO); fonte com erro vira indisponível; recomendações conforme o hardware (Windows 10, CPU híbrida, VRAM só em placa dedicada, 8 GB x 32 GB, notebook, HD, MPO) sem promessa de FPS; aviso na comparação quando o driver ou a RAM mudaram |
| `Verificar-Antivirus.ps1` (E7) | Examina uma cópia de cada arquivo do kit com o Microsoft Defender do runner (`MpCmdRun`, sem remover nada) e reprova o envio se algum for acusado. No CI, as exclusões padrão do runner são retiradas, a proteção em tempo real é ligada e um **controle** (arquivo com a frase de teste oficial do AMSI) tem de ser acusado, senão o exame não vale. **Limite:** é um exame de arquivo. O bloqueio pelo **AMSI na hora de rodar** não pode ser reproduzido no GitHub: lá o AMSI do PowerShell não acusa nem a frase de teste oficial (verificado na E7). Passar aqui **não garante** que nenhum PC vá acusar |
| `Estado.Tests.ps1` (E9) | O `Estado-Kit.ps1` de ponta a ponta, numa pasta de dados de teste: não altera nenhum arquivo, nem faz a cópia de importação de backup antigo; agrupa o backup por ajuste, com o valor original de cada item ("não existia" quando o valor foi criado); liga entradas de versão anterior ao catálogo; backup ilegível aparece como ilegível, sem grupos; diário com data, ação, item, antes e depois; prévia só com ajustes da otimização recomendada (nunca experimentais); listas vazias ou de 1 item continuam listas no JSON (para o AG Vexa ler); PC sem nada do kit |
| `Revisao.Tests.ps1` | A revisão dos ajustes retirados: volta ao original só o valor que ainda está como o kit gravava, respeita o "Não", guarda backup e não mexe no que o técnico ativou como experimental |

No Windows (não precisa de administrador):

```powershell
Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
.\Testes\Executar-Testes.ps1                 # testes + análise estática
.\Testes\Executar-Testes.ps1 -Conformidade   # só as regras do projeto
```

O GitHub Actions (workflow **Qualidade**) roda tudo isso no Windows a cada envio, compila o AG Vexa e verifica os scripts de leads. Desde a E1, os testes de **Conformidade** também reprovam o envio. Desde a E7, o job **Antivírus (Microsoft Defender)** examina os scripts a cada envio.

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
