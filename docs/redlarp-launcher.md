# RedLarp launcher: janela, combinações salvas e catálogo de flags alinhado com a Etapa 2

`redlarp.cmd` abre agora uma janela (PowerShell + WPF, sem exe novo e sem build) em pt-BR ou English.
`redlarp-cli.cmd` mantém os menus de texto, com os mesmos perfis, o mesmo estado e as mesmas opções
(`-Profile`, `-SeriesS`, `-DryRun`, e `-Combo <nome>` e `-Lang en|pt-BR`, que são novas).

## O que mudou

| Arquivo (`tools/redlarp-launch/`) | No pacote | O que é |
|---|---|---|
| `redlarp.cmd` | raiz | abre a janela (`bin\redlarp-gui.ps1`) |
| `redlarp-cli.cmd` | raiz | o launcher de texto de antes (`bin\redlarp.ps1`) |
| `redlarp-gui.ps1` | `bin\` | a janela: modo simples e modo completo |
| `redlarp-core.psm1` | `bin\` | lógica comum: catálogo, ambiente, combinações, partida, histórico |
| `redlarp-flags.psd1` | `bin\` | catálogo único: flags (pt-BR + en), perfis, séries, variáveis ignoradas |
| `redlarp-strings.psd1` | `bin\` | textos da janela e do CLI em pt-BR e en |
| `test-catalog.ps1` | não vai | confere o catálogo contra o código e contra o `tools/ab-fase2.ps1` |

- **Modo simples** (o padrão de um zip stable, `bin\redlarp-mode.txt` = `simple`): Estável, Seguro,
  Captura de crash, Series X/S, World menu, **Jogar**, e **Relatar problema** (roda `larp.exe zip-logs`).
  O botão "Modo completo" no topo leva às abas de teste e fica lembrado.
- **Modo completo**: abas Perfis, Combinações, Teste A/B e Histórico; embaixo, as variáveis `LARP_` exatas
  que a partida vai usar (botão Copiar) e o aviso quando alguma flag recompila shaders.
- **Várias combinações salvas** (`data\redlarp-combos\<nome>.txt`): Nova, Salvar como, Renomear, Excluir,
  Importar (o arquivo que o "Exportar" de outro testador gera) e Exportar. Cada uma aparece como cartão na aba
  Perfis (duplo clique edita). O `data\redlarp-combo.txt` da versão anterior vira a combinação "Minha"/"Mine".
  O status aprovada/reprovada continua por flag, valendo para todas as combinações.
- **A/B guiado**: uma flag (A sem, B com, sobre a combinação ativa), uma série (cada passo contra a base) ou
  duas combinações salvas. A fila mostra a próxima rodada; o jogo roda com a janela minimizada; ao fechar, o
  resultado do log aparece e o testador marca Rodou bem / Problema / Crash com uma nota. A tabela mostra a
  média por lado/passo e, no A/B de flag, os botões Aprovar/Reprovar.
- **Histórico**: `logs\combo-historico.csv` com filtro; ganhou as colunas `Combinacao` e `Serie` (um
  histórico antigo é regravado com elas na primeira partida).
- **Flags por build**: o launcher lê quais `LARP_` o `larp.exe` escolhido contém (os nomes ficam no binário;
  ~50 ms na primeira vez, depois cache em `data\redlarp-exe-vars.txt`). Flag cuja variável não está lá aparece
  cinza como "ausente", não liga e não entra no ambiente; o cabeçalho diz quantas são. Assim o mesmo catálogo
  serve a zip stable antiga e a dev (no `larp.exe` da 1.2.4 stable, 36 flags ficam ausentes; na dev, nenhuma).
- **Máquina no histórico**: cada linha do CSV leva `Gpu`, `Driver`, `VramGB`, `Cpu`, `RamGB` (a GPU com mais
  VRAM, lida do registro do driver); o cabeçalho da janela mostra o mesmo.
- **Veredito do A/B**: a tabela de resultado mostra o mediano de cada lado/passo contra o primeiro (A ou base)
  em % e um veredito: melhor / pior / dentro do ruído (diferença menor que a variação entre rodadas do mesmo
  lado, mínimo 1 %) / inconclusivo (menos de 2 rodadas) / com problema (alguma rodada marcada crash ou
  problema). O CLI mostra o mesmo no fim do A/B.
- **Relatar problema** roda o `zip-logs` em segundo plano, sem travar a janela.
- Marca e cores do RedLarp (`assets/mark.svg` e `assets/banner.svg` da branch `home`), desenhadas em vetor
  na própria janela.

## Flags de CPU: agora iguais à Etapa 2

Antes o catálogo tinha `priority-boost`, `join-wake` e `record-priority` (só `above`), soltas. Os casos que
geraram os números da Etapa 2 (`tools/ab-fase2.ps1`, `docs/perf-plan/fase-2-scheduling.md`) eram outros:

| Caso | Variáveis (todos com `LARP_CPU_REPORT=1`) | No catálogo agora |
|---|---|---|
| 2a-boost | `PRIORITY_BOOST=keep` | `priority-boost` |
| 2b-prime | `JOIN_WAKE=1` | `join-wake` |
| 2b-joinwake | 2a + 2b' | `priority-boost` + `join-wake` |
| 2c-recprio-above | 2b + `RECORD_PRIORITY=above` | `record-above` (liga `join-wake` junto) |
| 2d-recprio-high | 2b + `RECORD_PRIORITY=1` + `XMA_PRIORITY=1` | `record-highest` (liga `join-wake` junto) |
| 2d-xma-high | 2d + `XMA_PRIORITY=2` | `record-highest` + `xma-priority-2` |
| report | `JOIN_WAKE=report` + `RECORD_PRIORITY=report` | `join-wake-report` + `record-priority-report` (diag) |

- Grupo novo **cpu**; cada flag dele liga `cpu-report` automaticamente (coluna "auto"), como o ab-fase2.
- `record-above`/`record-highest` dividem a variável (uma desliga a outra) e exigem `join-wake`: desligar
  `join-wake` tira as duas, para a partida não virar um caso que não existe na Etapa 2.
- Os casos inteiros estão na série **Etapa 2 (CPU)** da aba Teste A/B. As séries **Etapa 3** (3a/3b) e
  **Etapa 4** (cada padrão da 1.3.0 desligado) também. `4-copybarrier-old` ficou de fora: a barreira GLOBAL
  da copy queue trava a RX 9070 XT e continua proibida no launcher.
- **Diferença que continua**: o ab-fase2 media com `LARP_TRAINER=1` e `LARP_WORLD_MENU=1`. O launcher não
  liga o trainer (proibido: crash no F9). Para comparar com os números de 2026-12-09, marque "Reproduzir o
  ambiente do ab-fase2" na série; a linha do histórico sai com `(ab-fase2 env)` na coluna Série.
- `record-priority` em `data\` de versões anteriores é lido como `record-above` (`Renamed` no catálogo).

## Flags que faltavam

Todo `"LARP_*"` lido em `crates/` e `apps/` foi revisto. Entraram no catálogo: as kill switches que estão
ligadas por padrão (`opt-*`, `fast-heap-tables`, `parallel-bufslots`, `residency-priority`, `owned-slab`,
`coherent-views`, `no-live-quads`, `join-edges`, `bvh-fences`, `pack-copies`, `byte-views`, e
`root-constants-first`/`root-deny-unused` da Etapa 3A), opcionais (`mip-bias`, `wait-spin`, `even-pacing`,
`pipeline-wait`, `keep-world-load`, `quad-prewarm`, `audio-lock`, `cores-*`, e outras) e diagnóstico
(`gpu-timing`, `graph-nodes`, `pipeline-stats`, `stacks-at-kill`, ...). As internas ficam escondidas atrás de
"Mostrar avançadas". Proibidas novas: `amd-glass-prepass` (derruba o amdxc64) e `view-heap-uncapped`
(iluminação preta).

O resto está na seção `Ignored` do catálogo com o motivo (o launcher define, opção do F10/options,
desenvolvimento/dump, cache de pipelines, ajuste numérico, descartada). `test-catalog.ps1` falha quando o
código passa a ler uma `LARP_` que não está em nenhum dos dois, quando uma `Var` do catálogo some do código,
quando falta um texto em pt-BR ou en, e quando uma série deixa de bater com o caso do `ab-fase2.ps1`.

**Ao acrescentar uma flag**: uma entrada em `redlarp-flags.psd1` (pt-BR e en) no mesmo commit do código e
do markdown de A/B, e `powershell -NoProfile -File tools\redlarp-launch\test-catalog.ps1`.

## Cache de shaders

Nenhuma mudança no código do jogo. Só o launcher.

## Teste do launcher (A/B não se aplica: é ferramenta)

1. `powershell -NoProfile -File tools\redlarp-launch\test-catalog.ps1` → `catalog OK`.
2. Sem regressão no ambiente: `redlarp-cli.cmd -Profile <1..6|C> -DryRun` dá as mesmas `LARP_` que o
   `redlarp.ps1` anterior (conferido em 2026-12-11 nos 7 perfis: idênticas).
3. `bin\redlarp-gui.ps1 -SmokeTest` (sem janela): joga cada perfil em dry run, liga `record-highest`
   (confere `join-wake` + `cpu-report`), desliga `join-wake` (confere que `record-highest` sai), renomeia e
   exclui uma combinação, roda a série Etapa 2, um A/B de flag e um A/B de duas combinações, troca o idioma e
   o modo → `SMOKE OK`.
4. Na máquina (RX 9070 XT): `redlarp.cmd` → modo simples → Estável → Jogar; a janela minimiza, o jogo abre;
   ao fechar o jogo a janela volta com o resumo. Depois modo completo → Teste A/B → série Etapa 2, 1 rodada,
   base = padrões da build: cada rodada entra no Histórico com Série `etapa2` e o caso na coluna Testando.

**Esperado**: o testador escolhe flags e casos com clique, vê o que vai rodar antes de jogar, e as rodadas
da Etapa 2 pelo launcher têm o mesmo ambiente do `ab-fase2.ps1` (menos o trainer, a não ser que pedido).

## Programas do pacote dev (2026-12-11)

Todo zip dev leva o mesmo código compilado de quatro jeitos (`tools/build-dev.ps1` → `target\dev-variants\`,
e o `package-test.sh` pega de lá sozinho num zip de teste; `bin\redlarp-variants.txt` diz commit, perfil,
target-cpu, features e SHA-256 de cada um):

| Arquivo | Como | Roda em | Mede? |
|---|---|---|---|
| `larp.exe` | release (LTO thin), x86-64 | qualquer CPU | sim: a referência, igual ao zip oficial |
| `larp-fast.exe` | perfil fast (LTO fat), x86-64-v3 | AVX2: Intel Haswell+, qualquer Ryzen | sim |
| `larp-zen5.exe` | perfil fast, znver5 | Ryzen 9000 / Ryzen AI 300 | sim |
| `larp-diag.exe` | perfil diag + `diagnostics` | qualquer CPU | **não**: logs de depuração e chaves de diagnóstico |
| `larp-tracy.exe` | perfil tracy + `tracy`, x86-64-v3 (só com `-Variants ...,tracy`) | AVX2 | **não**: profiler |

- Launcher: **Programa** no rodapé lista só os que existem no pacote e rodam nesta CPU (AVX2 conferido pelo
  Windows, Zen 5 pelo nome da CPU). **Automático** = zen5, senão fast, senão larp.exe. Diag e tracy aparecem
  com o aviso "não use para medir", e um A/B montado com eles avisa antes de começar.
- **Teste A/B > Dois programas**: A e B com a mesma combinação, só muda o exe (ex.: `larp.exe` x `larp-fast.exe`
  para saber quanto o LTO/AVX2 ganha nesta máquina). O histórico guarda o exe de cada rodada.
- Cada exe tem as suas `LARP_` lidas à parte: trocar o programa atualiza as flags ausentes.
- `larp-znver5.exe` de pacotes antigos continua sendo reconhecido como Zen 5; `PACKAGE_ZNVER5` agora grava
  `larp-zen5.exe`.

**Teste**: `.\tools\build-dev.ps1` (4 builds; o primeiro fast/zen5 leva mais por causa do LTO fat), depois
`PACKAGE_LAUNCHER=1 tools/package-test.sh <nome>`; no zip, `bin\` tem os 4 exes + `redlarp-variants.txt`.
No launcher: Programa mostra Automático (Zen 5), Padrão, Fast, Zen 5, Diag; um A/B "Dois programas" de 2
rodadas larp.exe x larp-fast.exe entra no Histórico com o exe certo em cada linha.
**Esperado**: fast e zen5 com mediano igual ou menor que larp.exe nas cenas presas na CPU; diag pior.

## Flags por área (2026-12-11)

Cada flag tem agora um campo `Area` além do `Group`. O grupo continua dizendo **risco e estado** (base, nova,
Etapa 2, opcional, diag, proibida: o que testar primeiro e o que vai para a stable); a área diz **onde** a flag
atua. Na aba Combinações: **Agrupar por** Estado | Área, filtro **Área** (ex.: só Memória) e uma coluna com a
outra dimensão (área quando agrupa por estado, grupo quando agrupa por área). O painel da flag e o CLI mostram a
área. A escolha fica em `data\redlarp-last.txt`. `test-catalog.ps1` exige área válida em toda flag (e `diag`
para as do grupo diag).

| Área | Flags |
|---|---|
| fix | kills-go-on, amd-leave-out, heap-first-lane, alias-overlap-limit, cast-volumes, amd-glass-prepass |
| gpu | scoped-copy-barrier, root-constants-first, root-deny-unused, opt-copy-batch, opt-list-reuse, opt-skip-untouched-lists, opt-view-mirror, fast-heap-tables, bvh-fences, byte-views, shared-tables, antilag2, one-queue, copy-enhanced-barrier, view-heap-uncapped |
| mem | overbudget-reclaim, residency-priority, owned-slab, pack-copies, arena-keep, tex-block-64, alias-share, memory-orphans |
| tex | detile-defer, files-buffered, filled-levels |
| cpu | opt-release-held, parallel-bufslots, frame-spin, priority-boost, join-wake, record-above, record-highest, xma-priority-2, denormals-all, wait-spin, even-pacing, copy-memo, texture-at-cache, cores-ccd, cores-title, cores-free |
| shader | coherent-views, no-live-quads, join-edges, uniform-loads, pipeline-wait, keep-world-load, quad-prewarm, pipeline-hold-normal, defer-cached-compute, defer-discards, mesh-edge-flags |
| audio | denormals-audio, xma-mmcss, audio-lock |
| visual | anisotropy, mip-bias |
| diag | dred, card-times, cpu-report, mem-log, join-wake-report, record-priority-report, graph-nodes, gpu-timing, pipeline-stats, stacks-at-kill, title-watchdog-off, dsp-reverb-off, trainer |

Áreas: `cpu` (threads, prioridades, ritmo de quadro), `gpu` (envio D3D12, barreiras, filas, root signature),
`mem` (RAM/VRAM, residência, pools), `shader` (tradução e pipelines; quase todas recompilam), `tex` (texturas,
arquivos, streaming), `visual` (qualidade de imagem), `audio`, `fix` (contornos de crash ou de defeito visual),
`diag` (só log/medição). Dúvidas de classificação: `xma-priority-2` ficou em CPU (é prioridade de thread, caso
2d da Etapa 2) e `frame-spin`/`even-pacing` em CPU (ritmo de quadro).

**Teste**: Combinações → Agrupar por Área → filtro CPU: aparecem só as flags de CPU, as da Etapa 2 marcadas
"Etapa 2" na coluna grupo; voltar para Estado restaura os grupos de antes. **Esperado**: nenhuma flag some
(Todas as áreas + Mostrar avançadas = 77 linhas).

## O que sobrevive a uma atualização (2026-12-11)

O zip UPDATE troca `bin\` (programas, launcher, catálogo) e não traz `data\` nem `logs\`. Ficam: combinações
(`data\redlarp-combos\`), aprovada/reprovada de cada flag (`data\redlarp-flags-status.txt`), últimas escolhas
(`data\redlarp-last.txt`, inclusive o modo simples/completo escolhido no botão) e o histórico.

- Uma combinação guarda **só o que o testador mudou** em relação ao Estável (`# redlarp-combo v2`). O resto
  segue o catálogo instalado: uma flag nova que entra ligada no Estável vem ligada; uma que sai do Estável sai;
  uma removida do catálogo é ignorada. Antes, uma combinação salva desligava (`=0`) toda flag base nova que o
  arquivo não citava. Arquivos antigos (lista completa) continuam valendo como estão e passam ao formato novo
  na próxima vez que forem salvos.
- Flag nova aparece como `pendente`; Ids renomeados seguem `Renamed`.
- Uma flag que o `larp.exe` atual não tem continua na combinação (só não entra no ambiente), para não sumir ao
  abrir a combinação com um programa mais antigo.
- Stable: o mesmo launcher roda numa build mais antiga; o que o exe não tem aparece "ausente". Na branch
  stable, `test-catalog.ps1 -AllowAbsent` (em `amd-1.3.0-stable` faltam 6: frame-spin, denormals-audio,
  arena-keep, alias-overlap-limit, denormals-all, xma-mmcss).

**Teste**: `test-catalog.ps1` (seção 8 simula uma combinação de versão anterior: a flag base nova vem ligada,
o salvo só tem `arena-keep=on`, e uma flag ausente do exe não some). **Esperado**: `catalog OK`.
