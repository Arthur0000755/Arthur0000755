# Histórico de versões

O número da versão aparece no cabeçalho do `Otimizar-Windows.ps1` e nas propriedades do `AGVexa.exe`.

## 1.1.0 — 2026-12-11

Revisão completa do kit, feita em etapas (E1 a E10). Cada etapa foi testada no CI e aprovada antes de entrar.

### Segurança e estabilidade

- **Ajustes sem ganho comprovado retirados** (E1): `SvcHostSplitThresholdInKB`, `SystemResponsiveness` e `NetworkThrottlingIndex` deixaram de ser gravados sem pergunta. Se o PC ainda estiver com o valor gravado por uma versão anterior, o kit oferece voltar ao padrão do Windows.
- **Proibido pelas regras e conferido pelos testes:** desligar o Windows Defender ou criar exclusões nele, desligar a Integridade de Memória, desativar o Windows Update de forma permanente, limpar a RAM à força, desligar a compressão de memória, TRIM ou SysMain em HD, prioridade Tempo Real, afinidade de CPU, "Desempenho Máximo" em notebook.
- **Antivírus** (E7):
  - nenhum script baixa programas sozinho; o PresentMon é baixado pelo técnico e só é usado com a assinatura digital da Intel;
  - nenhum script abre janela oculta; o modo automático virou uma tarefa visível (janela minimizada), na conta do usuário, ao fazer login;
  - o Defender examina todos os arquivos do kit a cada envio.
- A restauração remove exclusões do Defender criadas por versões antigas.

### Backup e restauração

- **Módulo comum `KitComum.psm1`** (E2) usado pelos otimizadores. O backup vai para o disco **antes** de cada alteração. Sem backup, nada é alterado. Backup ilegível bloqueia as alterações.
- Backups de versões anteriores são importados sem perda de entradas, com uma cópia do original.
- **Restauração por item, por categoria ou de tudo** (E4). Se um item falha, o backup é mantido para nova tentativa.
- **Diário de alterações** (`diario-alteracoes.json`): data, script, ajuste, valor antes e depois.

### Catálogo de ajustes (E3)

- Todo ajuste de registro está no `Catalogo-Ajustes.json`, com ID, nível (Comprovado, Dependente ou Experimental), build mínimo do Windows, justificativa e como medir.
- **Prévia "atual → novo"** antes de cada grupo, com pergunta.
- Experimentais (MMCSS, timer, Power Throttling, HAGS...) só pelo [8] Avançado, com pergunta de resposta padrão Não.

### Medição (E5)

- Medição do sistema antes e depois: RAM, CPU e GPU em repouso, processos e tempo de boot.
- Medição de FPS: FPS médio, 1% low, frametime e variação.
- O que não pode ser medido aparece como **indisponível**. Nenhum número é estimado ou inventado. Variação abaixo de 5% não conta como ganho.

### Hardware (E6)

- Detecta Windows e build, CPU com núcleos de desempenho e de eficiência, RAM, placas de vídeo com VRAM e driver, HAGS, MPO, notebook e tipo de disco.
- Recomendações conforme o hardware, sem promessa de FPS.
- A comparação avisa quando o driver ou a RAM mudaram entre as medições.

### Programa AG Vexa (E9)

- **Aba Alterações:** prévia da otimização recomendada, o que está no backup com o valor original de cada item, e o diário.
- Restaurar só o grupo escolhido; botão "Desfazer otimização para jogos".
- A otimização recomendada mostra a prévia antes de aplicar.
- Novos parâmetros `-Grupo` e `-Categoria` em `-Restaurar`, e o script `Estado-Kit.ps1` (só leitura).

### Documentação (E10)

- README: tabela "Tudo o que o kit altera", com o porquê, o nível de evidência, a pergunta e como desfazer.
- `Docs/Catalogo-Ajustes.md`: cada ajuste de registro, valor por valor.
- `Docs/Alteracoes-do-Kit.md`: serviços, tarefas, plano de energia, limpeza, apps e sessão de jogo.

### Testes (E8)

- Testes automáticos (Pester) no Windows PowerShell 5.1 a cada envio: sintaxe, código C#, backup e restauração, catálogo, regras do projeto, medição, hardware, estado do AG Vexa.
- O AG Vexa é compilado e o Defender examina o kit a cada envio.

### Ainda não verificado num PC real

- A aba Alterações do AG Vexa só foi compilada no CI; ainda não foi aberta num PC.

## 1.0.0

Primeira versão do kit.
