# Alterações fora do catálogo

O [`Catalogo-Ajustes.md`](Catalogo-Ajustes.md) lista os ajustes de **registro**. Esta página lista **tudo o mais** que os scripts mudam no Windows: serviços, tarefas agendadas, plano de energia, comportamento do sistema de arquivos, limpeza, aplicativos e as mudanças temporárias do Modo Sessão de Jogo.

Os testes de conformidade conferem que todo serviço, tarefa, aplicativo e programa das listas dos scripts aparece aqui. Quem adicionar um item a uma lista precisa documentá-lo nesta página, senão o CI falha.

## Como ler as tabelas

- **Nível** usa a mesma escala do catálogo e fala do efeito **técnico**, não de ganho de desempenho:
  - **Comprovado:** o Windows faz o que a alteração diz (ex.: o serviço deixa de iniciar).
  - **Dependente:** o efeito depende do hardware, do disco ou do uso.
  - **Experimental:** sem efeito comprovado.
  - **Sem desempenho:** a alteração é de privacidade, espaço em disco ou estabilidade; não se espera ganho de velocidade.
- **Quando:** se a alteração pergunta antes, qual é a resposta padrão e em que condição ela aparece.
  - "Pela opção" quer dizer que não há pergunta própria: a alteração é feita ao escolher a opção do menu (ou a otimização recomendada). Cada item aparece no log e no diário de alterações. Não é silenciosa, mas também não tem prévia item a item como os ajustes do catálogo.
- **Backup e como desfazer:**
  - o tipo da entrada no backup (`Registry`, `Task`, `PowerPlan`, `Fsutil`, `PageFile`, `MMAgent`, `ScheduledTask`);
  - como ela volta: [R] Restaurar do script, ou a aba *Alterações* do AG Vexa (por item ou grupo).
  - **Sem backup** quer dizer que a alteração não é guardada porque não tem volta (arquivo apagado) ou porque se desfaz sozinha.

## Otimizar-Windows.ps1

### Serviços desativados — opção [3] e otimização recomendada

| Serviço | Descrição | Nível | Por quê |
|---|---|---|---|
| `DiagTrack` | Telemetria (Experiências do Usuário Conectado) | Sem desempenho | Envio de dados de diagnóstico. Combina com a política `WIN-PRIV-TELEMETRIA`. |
| `dmwappushservice` | Roteamento de mensagens push WAP | Sem desempenho | Usado pela telemetria; sem uso em PC doméstico. |
| `RemoteRegistry` | Registro Remoto | Sem desempenho | Permite editar o registro pela rede. Desligado reduz a superfície de ataque. |
| `RetailDemo` | Modo de demonstração de loja | Sem desempenho | Só serve para PCs de vitrine. |
| `Fax` | Fax | Sem desempenho | Sem uso em PC doméstico. |
| `WMPNetworkSvc` | Compartilhamento de rede do Windows Media Player | Sem desempenho | Compartilha a biblioteca de mídia pela rede; raramente usado. |

- **Quando:** pela opção. Um serviço que não existe no PC é pulado. Um serviço que já está desativado não é mexido.
- **Backup:** valor `Start` do serviço no registro (`Registry`), gravado **antes** da mudança. Se o backup não puder ser gravado, o serviço não é alterado.
- **Desfazer:** [R] Restaurar (volta o `Start` original e aplica no gerenciador de serviços) ou a aba *Alterações*.
- **Como medir:** o serviço some da lista de processos em execução (`services.msc`). Ganho de desempenho não é esperado.

### Serviços em modo manual — opção [3] e otimização recomendada

Em **manual** o serviço não inicia com o Windows, mas **inicia sozinho quando algum programa precisa dele**. Por isso nada deixa de funcionar.

| Serviço | Descrição | Nível | Por quê |
|---|---|---|---|
| `MapsBroker` | Gerenciador de mapas baixados | Comprovado | Só é usado pelo app Mapas. |
| `TrkWks` | Cliente de rastreamento de link distribuído | Comprovado | Acompanha atalhos para arquivos em volumes NTFS da rede; raro em PC doméstico. |
| `PcaSvc` | Assistente de compatibilidade de programas | Comprovado | Só é útil ao instalar programas antigos; inicia sob demanda. |
| `WpcMonSvc` | Controle dos pais | Comprovado | Só é usado com Microsoft Family configurado. |
| `PhoneSvc` | Serviço de telefonia | Comprovado | Usado por apps de telefonia/VoIP; inicia sob demanda. |
| `SEMgrSvc` | Pagamentos e NFC | Comprovado | Só é usado com NFC/pagamentos. |
| `wisvc` | Programa Windows Insider | Comprovado | Só é usado por quem participa do Insider. |
| `XblAuthManager` | Xbox Live - autenticação | Comprovado | Inicia sozinho quando um jogo do Xbox/Game Pass pede. |
| `XblGameSave` | Xbox Live - salvamento de jogos | Comprovado | Idem. |
| `XboxNetApiSvc` | Xbox Live - rede | Comprovado | Idem. |
| `XboxGipSvc` | Acessórios Xbox | Comprovado | Inicia quando um acessório Xbox é usado. |
| `diagnosticshub.standardcollector.service` | Coletor do hub de diagnóstico | Comprovado | Usado pelo Visual Studio e ferramentas de diagnóstico. |

- **Nível:** o efeito técnico (não iniciar com o Windows) é comprovado. O ganho em memória e tempo de boot é pequeno e precisa ser medido.
- **Quando:** pela opção. Um serviço que já está manual ou desativado não é "promovido" nem mexido.
- **Backup e desfazer:** iguais aos dos serviços desativados.
- **Como medir:** medição do sistema [12] antes e depois (RAM e processos em repouso, tempo de boot).

### Serviços opcionais — opção [3] e otimização recomendada, sempre com pergunta

| Serviço | Pergunta | Padrão | Nível | Por quê |
|---|---|---|---|---|
| `Spooler` | Você NÃO usa impressora nem "Imprimir em PDF"? | **Não** | Sem desempenho | Desativar quebra a impressão e o "Imprimir em PDF". Só para quem não imprime. |
| `WSearch` | Desativar a indexação de pesquisa? | **Sim** em HD mecânico, **Não** em SSD | Dependente | Em HD a indexação costuma deixar o disco em 100%. Em SSD o custo é pequeno e a busca fica mais lenta sem ela. |
| `SysMain` | Desativar o SysMain (Superfetch)? | **Não**; em HD a pergunta nem aparece | Dependente | Em HD o SysMain acelera a abertura de programas e é mantido. Em SSD o ganho de desligar é pequeno. A compressão de memória depende dele. |

- **Backup e desfazer:** iguais aos dos serviços desativados.
- No modo `-Recomendado` (sem perguntas) vale a resposta padrão.

### Tarefas agendadas de telemetria — opção [4] e otimização recomendada

| Tarefa | Nível | Por quê |
|---|---|---|
| `\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser` | Sem desempenho | Coleta de compatibilidade enviada à Microsoft. Pode usar bastante CPU e disco quando roda. |
| `\Microsoft\Windows\Application Experience\ProgramDataUpdater` | Sem desempenho | Coleta de dados de programas (telemetria). |
| `\Microsoft\Windows\Autochk\Proxy` | Sem desempenho | Envia dados do autochk (telemetria). |
| `\Microsoft\Windows\Customer Experience Improvement Program\Consolidator` | Sem desempenho | Programa de Aperfeiçoamento (CEIP). |
| `\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip` | Sem desempenho | CEIP de dispositivos USB. |
| `\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector` | Sem desempenho | Envia dados de diagnóstico do disco. A verificação SMART do Windows continua funcionando. |
| `\Microsoft\Windows\Feedback\Siuf\DmClient` | Sem desempenho | Pedidos de avaliação e comentários. |
| `\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload` | Sem desempenho | Idem. |
| `\Microsoft\Windows\Windows Error Reporting\QueueReporting` | Sem desempenho | Envio da fila de relatórios de erro. Os logs de eventos continuam. |
| `\Microsoft\Windows\Maps\MapsUpdateTask` | Sem desempenho | Atualização de mapas offline. |

- **Quando:** pela opção, depois das políticas de privacidade do catálogo (que têm prévia e pergunta). Uma tarefa que não existe no PC é pulada.
- **Backup:** `Task` (estado *Enabled*) gravado antes de desativar; sem backup, a tarefa não é desativada.
- **Desfazer:** [R] Restaurar reabilita a tarefa, ou a aba *Alterações*.

### Plano de energia "Alto desempenho" — opção [8] e otimização recomendada

| Nível | Quando | Backup e desfazer |
|---|---|---|
| Dependente | Desktop: pergunta, padrão **Sim**. Notebook: pergunta, padrão **Não** (gasta mais bateria). Nunca usa "Desempenho Máximo" (Ultimate). | `PowerPlan` (GUID do plano ativo antes). [R] volta ao plano anterior. |

- **Por quê:** reduz a queda de frequência da CPU e a economia de energia dos dispositivos. O efeito depende da CPU e do plano do fabricante.
- **Como medir:** frequência da CPU sob carga e consumo/temperatura, antes e depois. Em muitos desktops modernos a diferença é pequena.

### Sistema de arquivos (fsutil) — opção [9] e otimização recomendada

| Alteração | Nível | Quando | Por quê |
|---|---|---|---|
| `fsutil behavior set disablelastaccess 1` | Dependente | Pela opção, se o valor for outro | O Windows deixa de gravar a data de último acesso a cada arquivo lido: menos escrita no disco. Programas de backup que usam essa data podem ser afetados (raro). |
| `fsutil behavior set DisableDeleteNotify 0` (TRIM **ligado**) | Comprovado | Só em SSD, se o TRIM estiver desligado | Liga o TRIM, que é o padrão do Windows. O kit nunca desliga o TRIM. |

- **Backup:** `Fsutil` com o valor anterior, gravado antes. Sem backup, nada muda.
- **Desfazer:** [R] Restaurar ou a aba *Alterações*.

### SysMain religado em HD mecânico — opção [9] e otimização recomendada

- **O que faz:** em HD mecânico, se o SysMain estiver **desativado**, volta para *Automático* e é iniciado.
- **Nível:** Dependente. Em HD, o SysMain/Prefetch carrega antes os programas mais usados.
- **Backup:** valor `Start` do SysMain (`Registry`). Sem backup, nada muda.
- **Desfazer:** [R] Restaurar.

### Limpeza de arquivos — opção [2] e otimização recomendada

| O que apaga | Quando | Por quê |
|---|---|---|
| `%TEMP%`, `C:\Windows\Temp` e o Temp de cada usuário | Pela opção | Arquivos temporários. Arquivos em uso não são apagados (o erro é ignorado). |
| Relatórios de erro arquivados e na fila (`ProgramData\Microsoft\Windows\WER`) | Pela opção | Relatórios antigos que só ocupam espaço. |
| Downloads do Windows Update (`SoftwareDistribution\Download`) | Pela opção | Instaladores já usados. Os serviços `wuauserv` e `bits` são **parados só durante a limpeza** e iniciados logo depois. O Windows Update **não** é desativado. |
| Cache de Otimização de Entrega | Pela opção | Cache de atualizações compartilhadas. |
| Lixeira | Pela opção | Esvazia a lixeira. |
| Limpeza de componentes (`DISM /StartComponentCleanup`) | Pergunta, padrão **Não** | Remove versões substituídas de componentes. Depois dela, atualizações antigas já instaladas não podem ser desinstaladas. |

- **Nível:** Sem desempenho (libera espaço em disco). O espaço antes e depois aparece no log.
- **Sem backup:** arquivo apagado não volta. Por isso a lista só inclui caches e temporários que o Windows recria.
- A limpeza profunda (`Limpeza-Profunda.ps1`) tem regras próprias, descritas no README.

### Remoção de aplicativos pré-instalados — opção [10], ou `-Recomendado -RemoverApps`

Remove para todos os usuários (`Remove-AppxPackage -AllUsers`) e tira o pacote provisionado, para que ele não volte em contas novas.

| Pacote (aceita curingas) | Observação |
|---|---|
| `Microsoft.BingNews` | Notícias |
| `Microsoft.BingWeather` | Clima |
| `Microsoft.GetHelp` | Obter Ajuda |
| `Microsoft.Getstarted` | Dicas |
| `Microsoft.MicrosoftSolitaireCollection` | Paciência |
| `Microsoft.People` | Pessoas |
| `Microsoft.SkypeApp` | Skype |
| `Microsoft.ZuneVideo` | Filmes e TV |
| `Microsoft.WindowsFeedbackHub` | Hub de Comentários |
| `Microsoft.MixedReality.Portal` | Portal de Realidade Misturada |
| `Microsoft.Microsoft3DViewer` | Visualizador 3D |
| `Microsoft.MicrosoftOfficeHub` | Office (atalho para a loja do Office, não o Office instalado) |
| `Microsoft.Wallet` | Carteira |
| `Microsoft.WindowsMaps` | Mapas |
| `Microsoft.Todos` | To Do |
| `Microsoft.PowerAutomateDesktop` | Power Automate |
| `Microsoft.549981C3F5F10` | Cortana |
| `MicrosoftTeams` | Teams pessoal (não o corporativo) |
| `Clipchamp.Clipchamp` | Clipchamp |
| `*CandyCrush*` | Jogos patrocinados |
| `*BubbleWitch*` | Jogos patrocinados |
| `*Disney*` | Apps patrocinados |

- **Nível:** Sem desempenho. Libera espaço e tira atalhos e notificações. Os apps quase não rodam em segundo plano depois que o bloqueio do catálogo (`WIN-SEG-APPS-SEGUNDO-PLANO`) é aplicado.
- **Quando:** a lista dos apps encontrados é mostrada antes, seguida da pergunta com padrão **Não**. Com `-RemoverApps` a remoção é automática, porque o técnico pediu explicitamente na linha de comando.
- **Sem backup:** **não pode ser desfeito pelo kit.** Os apps são reinstalados pela Microsoft Store. O Ponto de Restauração criado antes **não** devolve apps da Store.
- Nenhum componente essencial do sistema está na lista (Store, Segurança do Windows, Calculadora, Fotos, Terminal etc. ficam).

### Ponto de Restauração — antes das opções [1] e [3] a [10]

- **O que faz:** cria um Ponto de Restauração do Sistema ("Antes do Otimizador Windows").
  - Liga a Proteção do Sistema no disco C:.
  - Libera **temporariamente** o limite de 1 ponto a cada 24 h (`SystemRestorePointCreationFrequency`) e devolve o valor original logo depois, mesmo se der erro.
- **Se falhar:** o script avisa e pergunta se continua (padrão Sim). O backup do próprio kit continua sendo a forma principal de desfazer.
- Pode ser pulado com `-SemPontoRestauracao`.

## Otimizar-Jogos.ps1

### Plano de energia — opção [3]

| Nível | Quando | Backup e desfazer |
|---|---|---|
| Dependente | Desktop: "Desempenho Máximo" (Ultimate), reaproveitando um já existente para não duplicar. **Notebook: nunca Ultimate**; pergunta se ativa "Alto desempenho" (padrão Sim). | `PowerPlan`. [R] Restaurar volta ao plano anterior. |

- **Por quê:** evita que CPU e GPU reduzam a frequência durante o jogo.
- **Como medir:** FPS médio e 1% low pela opção [2], antes e depois.

### Memória virtual de volta ao automático — opção [3]

- **Condição:** só quando o arquivo de paginação foi desligado ou está pequeno demais (menos de 4 GB com menos de 16 GB de RAM). Nunca desliga nem reduz a memória virtual.
- **Nível:** Comprovado. Sem memória virtual suficiente, jogos fecham sozinhos ao faltar RAM.
- **Backup:** `PageFile` (estava manual). Sem backup, nada muda.
- **Desfazer:** [R] Restaurar volta ao modo manual anterior. Vale após reiniciar.

### Compressão de memória religada — opção [3]

- **Condição:** só quando está **desligada**. Pergunta, padrão **Sim**. O kit nunca a desliga.
- **Nível:** Comprovado. É o padrão do Windows: com a RAM cheia, comprime páginas em vez de usar o disco.
- Se o SysMain estiver desativado, ele também é religado (`JOG-SYSMAIN-RELIGAR`, no catálogo), porque a compressão depende dele.
- **Backup:** `MMAgent` (estava desligada). Sem backup, nada muda.
- **Desfazer:** [R] Restaurar.

### Modo Sessão de Jogo — opção [4], `-SessaoJogo` ou modo automático

Tudo aqui é **temporário**: vale só enquanto o jogo está aberto e é desfeito ao fechar o jogo, ao apertar Q ou na próxima execução, se a janela foi fechada no X ou o PC desligou. Nada é gravado no registro.

| Alteração | Quando | Nível | Como volta |
|---|---|---|---|
| Economia de energia do Windows (Power Throttling/EcoQoS) desligada só para o processo do jogo | Sempre | Dependente | O processo do jogo termina. |
| Prioridade **Alta** para o jogo | Só com `-PrioridadeAlta` ou a escolha do técnico. Nunca Tempo Real. | Experimental | A prioridade anterior é devolvida. |
| Prioridade **Abaixo do normal** para os programas da lista abaixo | Só os que estão abertos. A memória deles não é mexida. | Dependente | A prioridade anterior é devolvida. |
| Pausa dos serviços `wuauserv`, `UsoSvc`, `DoSvc`, `BITS` | Só os que estão rodando. **Não pausa** se o Windows estiver instalando uma atualização naquele momento. | Dependente | Os serviços são iniciados de novo. O tipo de inicialização nunca é alterado, então o Windows Update continua ativo. |
| Pausa do `WSearch` | Só em HD mecânico | Dependente | Iniciado de novo. |

Programas que recebem prioridade baixa durante o jogo (Discord, OBS e similares **não** entram, porque são usados durante o jogo):

| Processo | Programa |
|---|---|
| `OneDrive` | OneDrive |
| `GoogleDriveFS` | Google Drive |
| `Dropbox` | Dropbox |
| `MEGAsync` | MEGA |
| `EpicGamesLauncher` | Epic Games |
| `EpicWebHelper` | Epic Games |
| `EADesktop` | EA app |
| `EABackgroundService` | EA app |
| `upc` | Ubisoft Connect |
| `UbisoftConnect` | Ubisoft Connect |
| `Battle.net` | Battle.net |
| `GalaxyClient` | GOG Galaxy |
| `steamwebhelper` | Navegador interno da Steam (a Steam em si fica normal) |
| `msedge` | Edge |
| `chrome` | Chrome |
| `firefox` | Firefox |
| `opera` | Opera |
| `brave` | Brave |
| `Teams` | Teams |
| `ms-teams` | Teams (novo) |
| `Skype` | Skype |
| `OfficeClickToRun` | Atualizador do Office |
| `AdobeARM` | Atualizador do Adobe Reader |
| `CCXProcess` | Adobe Creative Cloud |
| `Creative Cloud` | Adobe Creative Cloud |
| `MicrosoftEdgeUpdate` | Atualizador do Edge |
| `GoogleUpdate` | Atualizador do Google |

- **Como medir:** no fim a sessão mostra a RAM livre mínima, se a CPU ficou no limite e se CPU/GPU perderam velocidade por temperatura. O FPS é medido pela opção [2]. Sem medição, o ganho é **indisponível**.

### Modo automático (tarefa agendada) — opção [9] > [1]

- **O que faz:** cria a tarefa `KitManutencao - Sessao de Jogo`. Ela abre o Modo Sessão de Jogo sozinha quando um jogo cadastrado abre.
  - Roda **na conta de quem usa o PC**, ao fazer login, com a janela **minimizada (visível, nunca oculta)** e privilégios elevados (necessários para pausar serviços e mudar prioridades).
  - Usa uma cópia do script em `%ProgramData%\OtimizadorWindows`, com a política `RemoteSigned`.
  - Nada é baixado da internet.
- **Quando:** só quando o técnico escolhe ativar.
- **Backup:** `ScheduledTask`. Sem backup, a tarefa não é criada.
- **Desfazer:** opção [9] > [5], [R] Restaurar ou a aba *Alterações* (botão *Desfazer otimização para jogos*).

### Limpeza de exclusões antigas do Defender — [R] Restaurar

- Versões antigas do kit chegaram a criar exclusões no Microsoft Defender. O kit atual **nunca** cria exclusões.
- Se o backup ainda tiver uma entrada `DefenderExclusion` dessas versões, a restauração **remove** a exclusão, devolvendo a proteção completa.

## O que o kit nunca faz

Regras do projeto. Quase todas são conferidas a cada mudança pelos testes de conformidade (`Testes/Conformidade.Tests.ps1`); alterar BIOS ou firmware não tem teste, porque nenhum script tem código para isso.

- desligar o Windows Defender, criar exclusões nele ou mexer na Segurança do Windows, na Integridade de Memória ou no VBS;
- desativar o Windows Update de forma permanente (a sessão de jogo só pausa enquanto o jogo está aberto);
- desligar TRIM, SysMain em HD, Prefetch ou a compressão de memória;
- forçar "Desempenho Máximo" em notebook, prioridade Tempo Real, afinidade de CPU ou desligar núcleos;
- usar "limpadores de RAM" que esvaziam a memória dos programas ou o cache do sistema;
- alterar BIOS ou firmware;
- baixar e executar programas sozinho, ou abrir janelas ocultas.
