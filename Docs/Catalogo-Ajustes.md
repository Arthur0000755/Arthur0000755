# Catálogo de ajustes

Gerado a partir de `Catalogo-Ajustes.json`. O arquivo JSON é a fonte; esta página é só para leitura.

| Nível | Significado (efeito **técnico**) | Como é aplicado |
|---|---|---|
| **Comprovado** | O efeito técnico é documentado pela Microsoft ou verificável sempre (ex.: a política desliga o recurso) | Aplicado com prévia e pergunta (padrão Sim) |
| **Dependente** | O efeito técnico depende do hardware, do driver, do disco ou do uso | Só quando a condição existe (ex.: HD, duas placas de vídeo), com prévia e pergunta |
| **Experimental** | Sem efeito comprovado; só para teste com medição | Só pelo [8] Avançado, com pergunta de resposta padrão **Não** |

> **O nível não é evidência de ganho de desempenho.** Ele diz se o ajuste faz tecnicamente o que promete. Se o PC ficou mais rápido só se sabe medindo no próprio PC, antes e depois, pela coluna *Como medir*. Os testes automáticos provam que o ajuste é gravado, tem backup e volta ao original; eles não medem desempenho. Veja *Evidência: funcionamento técnico x ganho de desempenho* no README.

## Otimizar-Windows

| ID | Ajuste | Nível | Build mínimo | Por quê (efeito técnico) | Como medir o ganho real |
|---|---|---|---|---|---|
| `WIN-PRIV-TELEMETRIA` | Telemetria no mínimo permitido | Comprovado | — | Política oficial da Microsoft (Diagnóstico e comentários). No Home/Pro o Windows trata 0 como "Obrigatório" (o mínimo dessas edições); também desliga os pedidos de avaliação. | Configurações > Privacidade > Diagnóstico e comentários mostra "gerenciado pela organização". |
| `WIN-PRIV-PUBLICIDADE` | ID de publicidade e experiências personalizadas | Comprovado | — | Desliga o identificador de anúncios e o uso dos dados de diagnóstico para dicas e ofertas (opções do próprio Windows). | Configurações > Privacidade > Geral: as opções aparecem desligadas. |
| `WIN-PRIV-ATIVIDADES` | Histórico de atividades | Comprovado | — | Política oficial: o Windows deixa de guardar e enviar o histórico de programas e arquivos abertos. | Configurações > Privacidade > Histórico de atividades aparece desligado e gerenciado. |
| `WIN-PRIV-RELATORIO-ERROS` | Envio de relatórios de erro | Comprovado | — | O Windows deixa de juntar e enviar relatórios de travamento para a Microsoft. Os logs de eventos continuam sendo gravados. | O serviço WerSvc deixa de criar pastas em C:\ProgramData\Microsoft\Windows\WER após um travamento. |
| `WIN-PRIV-RECALL` | Recall (capturas de tela analisadas por IA) | Comprovado | 26100 | Política oficial do Windows 11 24H2 que impede o Recall de salvar capturas da tela. Em versões anteriores o recurso não existe. | Configurações > Privacidade > Recall e instantâneos aparece desligado e gerenciado. |
| `WIN-REC-WIDGETS` | Widgets e Notícias e interesses | Comprovado | — | Remove o painel de notícias, que fica carregando conteúdo da internet em segundo plano. | O botão de Widgets some da barra de tarefas; o processo Widgets.exe deixa de rodar. |
| `WIN-REC-COPILOT` | Copilot do Windows | Comprovado | — | Política oficial que desliga o Copilot integrado ao Windows. | O botão do Copilot some da barra de tarefas. |
| `WIN-REC-BUSCA-WEB` | Cortana e resultados da web na pesquisa | Comprovado | — | A pesquisa do menu Iniciar fica só com arquivos e programas do PC: mais rápida e sem enviar o que é digitado. | Pesquisar algo no menu Iniciar não mostra mais resultados do Bing. |
| `WIN-REC-SUGESTOES` | Apps sugeridos, dicas e anúncios | Comprovado | — | Impede a instalação silenciosa de apps patrocinados e os anúncios no menu Iniciar, na tela de bloqueio e no Explorador. | Depois de um tempo de uso, nenhum app sugerido aparece instalado no menu Iniciar. |
| `WIN-REC-EDGE-SEGUNDO-PLANO` | Edge em segundo plano | Comprovado | — | Políticas oficiais do Edge: ele deixa de ficar carregado na memória depois de fechado. | Com o Edge fechado, nenhum msedge.exe aparece no Gerenciador de Tarefas. |
| `WIN-SEG-APPS-SEGUNDO-PLANO` | Apps da Store em segundo plano | Dependente | — | Apps da Store deixam de rodar sem estar abertos. O efeito depende de quantos apps o cliente usa; no Windows 11 cada app ainda pode ser liberado em Configurações. | Comparar o número de processos e a RAM em repouso antes e depois (Diagnóstico do PC). |
| `WIN-VIS-EFEITOS` | Animações e transparência | Dependente | — | Menos trabalho para a placa de vídeo e janelas que abrem sem animação. Diferença grande em PCs com vídeo integrado fraco; pequena em PCs com placa dedicada. Mantém a suavização de fontes e as miniaturas. | Uso da GPU em repouso (Gerenciador de Tarefas) e a sensação ao abrir e minimizar janelas. |
| `WIN-DES-ATRASO-INICIALIZACAO` | Atraso dos programas de inicialização | Comprovado | — | O Windows espera alguns segundos antes de abrir os programas da inicialização; sem o atraso eles abrem logo após o login. | Tempo entre o login e os ícones da bandeja aparecerem. |
| `WIN-DES-GAMEDVR` | Gravação em segundo plano (Game DVR) | Comprovado | — | A gravação contínua usa GPU e disco o tempo todo. O Modo de Jogo continua ligado. | Uso de GPU e de disco em repouso durante um jogo, antes e depois. |
| `WIN-DISCO-ENTREGA-OTIMIZADA` | Atualizações só da Microsoft e da rede local | Comprovado | — | O PC deixa de enviar pedaços de atualização para outros PCs na internet (gasta upload). Continua compartilhando na rede local. | Configurações > Windows Update > Otimização de Entrega: "PCs na rede local". |
| `WIN-DISCO-PREFETCH-HD` | Prefetch ligado em HD mecânico | Dependente | — | Valor padrão do Windows. Em HD mecânico o Prefetch carrega antes os programas mais usados; só é aplicado quando o disco do sistema é HD. | Tempo para abrir os programas mais usados logo após ligar o PC. |

## Otimizar-Jogos

| ID | Ajuste | Nível | Build mínimo | Por quê (efeito técnico) | Como medir o ganho real |
|---|---|---|---|---|---|
| `JOG-MODO-JOGO` | Modo de Jogo | Comprovado | — | Recurso do próprio Windows (já vem ligado): durante o jogo o Windows prioriza o processo dele e segura atualizações. | Configurações > Jogos > Modo de Jogo aparece ligado. |
| `JOG-GAMEDVR` | Gravação em segundo plano (Game DVR) | Comprovado | — | A gravação contínua dos últimos minutos usa GPU e disco o tempo todo durante o jogo. | FPS médio e 1% low com a opção [2], antes e depois. |
| `JOG-JANELA-OTIMIZADA` | Otimização de jogos em janela | Dependente | 22000 | Opção do Windows 11 (Configurações > Tela > Gráficos) que reduz a latência de jogos DirectX 10/11 em janela ou sem borda. Não tem efeito em tela cheia exclusiva nem em DirectX 12/Vulkan. | Latência e FPS com a opção [2] num jogo em modo janela sem borda. |
| `JOG-MOUSE-SEM-ACELERACAO` | Aceleração do mouse desligada | Comprovado | — | Com "Aprimorar precisão do ponteiro" o mesmo movimento da mão move o cursor distâncias diferentes conforme a velocidade, o que atrapalha a mira. | Painel de Controle > Mouse > Opções do ponteiro: "Aprimorar precisão" desmarcado. |
| `JOG-SYSMAIN-RELIGAR` | SysMain religado para a compressão de memória | Comprovado | — | Volta ao padrão do Windows (Automático). A compressão de memória depende do SysMain; só é aplicado quando o técnico escolhe religar a compressão. | Get-MMAgent mostra MemoryCompression True depois de reiniciar. |
| `JOG-GPU-DEDICADA` | Jogo na placa de vídeo dedicada | Dependente | — | Mesma opção de Configurações > Tela > Gráficos ("Alto desempenho"). Só faz diferença em PCs com duas placas de vídeo. | Gerenciador de Tarefas > Desempenho: o jogo aparece usando a GPU dedicada; FPS com a opção [2]. |
| `JOG-PRIORIDADE-PERMANENTE` | Prioridade de CPU do jogo (permanente) | Dependente | — | O Windows abre o jogo escolhido com prioridade Acima do normal (6) ou Alta (3). Ajuda com CPU fraca e muitos programas abertos; nunca Tempo Real. | FPS 1% low com a opção [2], com os programas de costume abertos. |
| `JOG-AV-MSI` | Modo MSI da placa de vídeo | Experimental | — | Interrupções por mensagem (MSI) reduzem um pouco a latência. Placas NVIDIA recentes e AMD já vêm com ele ligado; em placas antigas pode deixar a tela preta. | LatencyMon ou frametime com a opção [2], antes e depois de reiniciar. |
| `JOG-AV-PRIORIDADE-PRIMEIRO-PLANO` | Prioridade para o programa em primeiro plano (0x26) | Dependente | — | Corrige PCs configurados como servidor (0x18, que prioriza serviços). No padrão do Windows (2) o ganho é pequeno. | Frametime com a opção [2] com programas em segundo plano abertos. |
| `JOG-AV-TIMER-GLOBAL` | Resolução de timer global (Windows 11) | Experimental | 22000 | Volta o comportamento de timer do Windows 10 para todos os programas. Ajuda alguns jogos antigos e limitadores de FPS externos; gasta um pouco mais de bateria. | Estabilidade do frametime com a opção [2] usando um limitador de FPS. |
| `JOG-AV-POWER-THROTTLING` | Power Throttling desligado no sistema todo | Experimental | — | Impede o Windows de reduzir a velocidade de programas que ele julga estar em segundo plano. Gasta mais energia; o Modo Sessão já faz isso só para o jogo. | FPS de programas de captura (OBS, Discord) junto com o jogo, antes e depois. |
| `JOG-AV-HAGS` | Agendamento de GPU por hardware (HAGS) | Dependente | 19041 | Pode melhorar, piorar ou não mudar o FPS conforme a placa, o driver e o jogo; exigido pela geração de quadros (DLSS 3). Só é oferecido quando o driver suporta. | FPS médio e 1% low com a opção [2], antes e depois de reiniciar. |
| `JOG-AV-MMCSS` | Perfil multimídia para jogos (MMCSS) | Experimental | — | Só afeta jogos que se registram no agendador multimídia (poucos). Sem ganho de FPS comprovado; sem limite de rede pode aumentar o uso de CPU com áudio ou vídeo tocando. | FPS médio e 1% low com a opção [2], antes e depois de reiniciar. |

## Valores de registro

**`WIN-PRIV-TELEMETRIA`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\DoNotShowFeedbackNotifications` (DWord) = `1`
- `HKCU:\Software\Microsoft\Siuf\Rules\NumberOfSIUFInPeriod` (DWord) = `0`

**`WIN-PRIV-PUBLICIDADE`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo\DisabledByGroupPolicy` (DWord) = `1`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo\Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy\TailoredExperiencesWithDiagnosticDataEnabled` (DWord) = `0`

**`WIN-PRIV-ATIVIDADES`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\EnableActivityFeed` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\PublishUserActivities` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\UploadUserActivities` (DWord) = `0`

**`WIN-PRIV-RELATORIO-ERROS`**

- `HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\Disabled` (DWord) = `1`

**`WIN-PRIV-RECALL`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\DisableAIDataAnalysis` (DWord) = `1`
- `HKCU:\Software\Policies\Microsoft\Windows\WindowsAI\DisableAIDataAnalysis` (DWord) = `1`

**`WIN-REC-WIDGETS`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds\EnableFeeds` (DWord) = `0`

**`WIN-REC-COPILOT`**

- `HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot\TurnOffWindowsCopilot` (DWord) = `1`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot\TurnOffWindowsCopilot` (DWord) = `1`

**`WIN-REC-BUSCA-WEB`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\AllowCortana` (DWord) = `0`
- `HKCU:\Software\Policies\Microsoft\Windows\Explorer\DisableSearchBoxSuggestions` (DWord) = `1`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\BingSearchEnabled` (DWord) = `0`

**`WIN-REC-SUGESTOES`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableWindowsConsumerFeatures` (DWord) = `1`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SilentInstalledAppsEnabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SystemPaneSuggestionsEnabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SoftLandingEnabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\PreInstalledAppsEnabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\OemPreInstalledAppsEnabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338388Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338389Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338393Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353694Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353696Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\ShowSyncProviderNotifications` (DWord) = `0`

**`WIN-REC-EDGE-SEGUNDO-PLANO`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Edge\StartupBoostEnabled` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Edge\BackgroundModeEnabled` (DWord) = `0`

**`WIN-SEG-APPS-SEGUNDO-PLANO`**

- `HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\GlobalUserDisabled` (DWord) = `1`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\BackgroundAppGlobalToggle` (DWord) = `0`

**`WIN-VIS-EFEITOS`**

- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects\VisualFXSetting` (DWord) = `3`
- `HKCU:\Control Panel\Desktop\UserPreferencesMask` (Binary) = `90 12 03 80 10 00 00 00`
- `HKCU:\Control Panel\Desktop\MenuShowDelay` (String) = `100`
- `HKCU:\Control Panel\Desktop\WindowMetrics\MinAnimate` (String) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarAnimations` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\DWM\EnableAeroPeek` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\EnableTransparency` (DWord) = `0`

**`WIN-DES-ATRASO-INICIALIZACAO`**

- `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize\StartupDelayInMSec` (DWord) = `0`

**`WIN-DES-GAMEDVR`**

- `HKCU:\System\GameConfigStore\GameDVR_Enabled` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` (DWord) = `0`
- `HKCU:\Software\Microsoft\GameBar\AutoGameModeEnabled` (DWord) = `1`

**`WIN-DISCO-ENTREGA-OTIMIZADA`**

- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` (DWord) = `1`

**`WIN-DISCO-PREFETCH-HD`**

- `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters\EnablePrefetcher` (DWord) = `3`

**`JOG-MODO-JOGO`**

- `HKCU:\Software\Microsoft\GameBar\AutoGameModeEnabled` (DWord) = `1`
- `HKCU:\Software\Microsoft\GameBar\AllowAutoGameMode` (DWord) = `1`

**`JOG-GAMEDVR`**

- `HKCU:\System\GameConfigStore\GameDVR_Enabled` (DWord) = `0`
- `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` (DWord) = `0`
- `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` (DWord) = `0`

**`JOG-JANELA-OTIMIZADA`**

- `HKCU:\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings` (String) = SwapEffectUpgradeEnable=1, mantendo as outras opções já gravadas

**`JOG-MOUSE-SEM-ACELERACAO`**

- `HKCU:\Control Panel\Mouse\MouseSpeed` (String) = `0`
- `HKCU:\Control Panel\Mouse\MouseThreshold1` (String) = `0`
- `HKCU:\Control Panel\Mouse\MouseThreshold2` (String) = `0`

**`JOG-SYSMAIN-RELIGAR`**

- `HKLM:\SYSTEM\CurrentControlSet\Services\SysMain\Start` (DWord) = `2`

**`JOG-GPU-DEDICADA`**

- `HKCU:\Software\Microsoft\DirectX\UserGpuPreferences\*` (String) = um de: `GpuPreference=2;`

**`JOG-PRIORIDADE-PERMANENTE`**

- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\*\PerfOptions\CpuPriorityClass` (DWord) = um de: `6`, `3`

**`JOG-AV-MSI`**

- `HKLM:\SYSTEM\CurrentControlSet\Enum\*\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties\MSISupported` (DWord) = um de: `1`

**`JOG-AV-PRIORIDADE-PRIMEIRO-PLANO`**

- `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` (DWord) = `38`

**`JOG-AV-TIMER-GLOBAL`**

- `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\GlobalTimerResolutionRequests` (DWord) = `1`

**`JOG-AV-POWER-THROTTLING`**

- `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling\PowerThrottlingOff` (DWord) = `1`

**`JOG-AV-HAGS`**

- `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode` (DWord) = um de: `1`, `2`

**`JOG-AV-MMCSS`**

- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` (DWord) = `10`
- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` (DWord) = `4294967295`
- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\GPU Priority` (DWord) = `8`
- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Priority` (DWord) = `6`
- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Scheduling Category` (String) = `High`
- `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\SFIO Priority` (String) = `High`
