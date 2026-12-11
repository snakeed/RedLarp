#
# Catálogo de flags do launcher RedLarp (redlarp.cmd / redlarp-cli.cmd). Fonte única: a janela, o CLI e
# tools\redlarp-launch\test-catalog.ps1 leem este arquivo.
#
# Flags: cada entrada
#   Id        nome curto e único (o que aparece no histórico e nos arquivos de combinação)
#   Var       a variável LARP_ que ela muda
#   On        valor quando LIGADA na combinação ('' = deixar a variável sem valor: o padrão da build)
#   Off       valor quando DESLIGADA ('' = padrão da build). Flags com a mesma Var se excluem.
#   Stable    $true se o perfil Estável a deixa ligada
#   Group     base | nova | cpu | opt-in | diag | proibida
#             base:     padrão ligado da build (kill switch); o Estável a deixa como está
#             nova:     ligada por padrão nesta dev, sem teste no jogo: o Estável a desliga
#             cpu:      Etapa 2 (scheduling do título); desligada por padrão, valores do tools\ab-fase2.ps1
#             opt-in:   desligada por padrão; entra na combinação só depois do A/B
#             diag:     só para medir ou diagnosticar; não conta para a estabilidade
#             proibida: o launcher não liga (motivo em Long)
#   Area      cpu | gpu | mem | shader | tex | visual | audio | fix | diag: onde a flag atua (agrupar/filtrar
#             na janela; o Group acima diz risco e estado, a Area diz o assunto)
#   Advanced  $true: só aparece com "Mostrar avançadas" (kill switches internos, ajustes finos)
#   Requires  Ids ligados junto (ex.: record-* é sobre join-wake, como os casos 2c/2d)
#   With      Ids de diagnóstico ligados automaticamente enquanto esta estiver ligada
#   Order     ordem em que a próxima flag a testar é sugerida (0 = nunca sugerida)
#   Risk      baixo | médio | alto
#   Cache     $true se muda a tradução de shaders (a primeira partida recompila)
#   Doc       arquivo (e seção) em docs\ do pacote
#   Short / Long       pt-BR: uma linha / o que muda, como testar, o que esperar
#   ShortEn / LongEn   o mesmo em inglês
#
# Profiles: os perfis da tela inicial (Ids = flags ligadas; Env = variáveis fixas; nenhum dos dois = padrões
#   da build). Simple = $true aparece no modo simples (pacote stable).
# Series: casos de A/B com o mesmo nome do tools\ab-fase2.ps1. Cada passo: On (Ids ligados sobre a base),
#   Off (Ids desligados), Env (valores fixos, iguais ao ab-fase2). Env da série vale em todos os passos.
# Ignored: variáveis LARP_ lidas pelo código que de propósito não são flags do launcher (padrão com * vale).
#   test-catalog.ps1 falha se o código ler uma LARP_ que não está em Flags nem aqui.
# Renamed: Ids antigos -> novos (arquivos de status/combinação de versões anteriores).
#
# Ao acrescentar uma implementação nova: uma entrada aqui (pt-BR + en), no mesmo commit do código e do markdown.
@{
    Renamed = @{ 'record-priority' = 'record-above' }

    Flags = @(
        # ================================================================ base
        @{ Id = 'kills-go-on'; Var = 'LARP_KILLS_GO_ON'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'fix'; Order = 0
           Risk = 'médio'; Cache = $true; Doc = 'amd-1.3.0-commits-ab.md D8'
           Short = 'Folhagem sem contorno em degrau contra o céu (kill que mantém o quad, AMD)'
           Long = 'Pixel shaders de alpha-test continuam até o fim depois do discard, e os vizinhos mantêm as derivadas. Desligada: contornos em degrau em árvores contra o céu. Desligue só se a placa cair (device removed) com ela.'
           ShortEn = 'Foliage without stair-stepped edges against the sky (quad-keeping kill, AMD)'
           LongEn = 'Alpha-test pixel shaders run to the end after a discard, so neighbours keep their derivatives. Off: stepped outlines on trees against the sky. Turn it off only if the card crashes (device removed) with it.' }
        @{ Id = 'scoped-copy-barrier'; Var = 'LARP_SCOPED_COPY_BARRIER'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D2'
           Short = 'Cópias de buffer esperam só os estágios de buffer (não SYNC_ALL)'
           Long = 'Render target, depth e resolve não são mais drenados a cada cópia de buffer. Esperado: GPU time um pouco menor e p99 melhor. Desligue se aparecer flicker em objetos atualizados por cópia.'
           ShortEn = 'Buffer copies wait only for buffer stages (not SYNC_ALL)'
           LongEn = 'Render targets, depth and resolves are no longer drained at every buffer copy. Expected: slightly lower GPU time and better p99. Turn off if objects updated by copies flicker.' }
        @{ Id = 'overbudget-reclaim'; Var = 'LARP_OVERBUDGET_RECLAIM'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'mem'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Libera memória ociosa quando a VRAM passa do orçamento do Windows'
           Long = 'Mips ociosos, heaps vazios, scratch, snapshots e caches do upscaler são liberados acima do orçamento DXGI. Só age com a VRAM cheia; esperado menos stutter de paginação. Desligue se houver hitch no instante do reclaim.'
           ShortEn = 'Frees idle memory when VRAM goes over the Windows budget'
           LongEn = 'Idle mips, empty heaps, scratch, snapshots and upscaler caches are released above the DXGI budget. Acts only with full VRAM; expected: less paging stutter. Turn off if there is a hitch right at the reclaim.' }
        @{ Id = 'detile-defer'; Var = 'LARP_DETILE_DEFER'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'tex'; Order = 0
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D1'
           Short = 'Detile de texturas carregadas numa thread própria'
           Long = 'Tira o detile do thread que coloca a textura. Esperado: menos picos ao carregar texturas. Desligue se aparecer textura preta/lixo ou travada em loading.'
           ShortEn = 'Loaded textures are detiled on their own thread'
           LongEn = 'Moves detiling off the thread that places the texture. Expected: fewer spikes while textures load. Turn off on black/garbage textures or a stuck loading screen.' }
        @{ Id = 'amd-leave-out'; Var = 'LARP_AMD_LEAVE_OUT'; On = ''; Off = 'off'; Stable = $true; Group = 'base'; Area = 'fix'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D5'
           Short = 'Pula dois draws de mesh que derrubam o driver das RX 9000'
           Long = 'Sem ela: device removed na loja de armas, no zoom de festa e no hospital (0x887A0006/0x887A0005). Mantenha ligada; desligue só para reproduzir o crash com DRED.'
           ShortEn = 'Skips two mesh draws that crash the RX 9000 driver'
           LongEn = 'Without it: device removed in the gun shop, the party zoom and the hospital (0x887A0006/0x887A0005). Keep it on; turn it off only to reproduce the crash with DRED.' }
        @{ Id = 'heap-first-lane'; Var = 'LARP_HEAP_FIRST_LANE'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'fix'; Order = 0
           Risk = 'alto'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'Índices de heap uniformes escalarizados (evita 0x887A0006 no amdxc64)'
           Long = 'Corrige page faults de view-heap no driver AMD (RDNA 2/3/4). Mantenha ligada.'
           ShortEn = 'Uniform heap indices scalarized (avoids 0x887A0006 in amdxc64)'
           LongEn = 'Fixes view-heap page faults in the AMD driver (RDNA 2/3/4). Keep it on.' }
        @{ Id = 'root-constants-first'; Var = 'LARP_ROOT_CONSTANTS_FIRST'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-3-arquitetura-amd.md 3A'
           Short = 'Root signature AMD: constantes primeiro (Etapa 3A)'
           Long = 'No AMD, as constantes de root vão antes das tabelas, dentro dos registradores de usuário do driver. Desligar (3a-off/3a-deny) só para A/B.'
           ShortEn = 'AMD root signature: constants first (stage 3A)'
           LongEn = 'On AMD, root constants come before the tables, inside the driver''s user-data registers. Turn off (3a-off/3a-deny) only for A/B.' }
        @{ Id = 'root-deny-unused'; Var = 'LARP_ROOT_DENY_UNUSED'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-3-arquitetura-amd.md 3A'
           Short = 'Root signature AMD: nega acesso aos estágios sem shader (Etapa 3A)'
           Long = 'Marca DENY_*_SHADER_ROOT_ACCESS nos estágios ausentes do pipeline, no AMD. Desligar (3a-off/3a-const) só para A/B.'
           ShortEn = 'AMD root signature: deny root access to stages without a shader (stage 3A)'
           LongEn = 'Sets DENY_*_SHADER_ROOT_ACCESS for stages absent from the pipeline, on AMD. Turn off (3a-off/3a-const) only for A/B.' }

        # ---------------------------------------------------------------- base, avançadas (kill switches internos)
        @{ Id = 'opt-copy-batch'; Var = 'LARP_OPT_COPY_BATCH'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Cópias de upload juntadas num envio só'
           Long = 'Junta pieces/small/heapfeed num único copy_send. Desligue só para isolar flicker ou dado velho em buffer.'
           ShortEn = 'Upload copies batched into one send'
           LongEn = 'Merges pieces/small/heapfeed copies into a single copy_send. Turn off only to isolate flicker or stale buffer data.' }
        @{ Id = 'opt-list-reuse'; Var = 'LARP_OPT_LIST_REUSE'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Reuso rápido de command lists'
           Long = 'Pula um clear() redundante ao reciclar listas já liberadas. Desligue só para isolar crash/corrupção de lista.'
           ShortEn = 'Fast command-list reuse'
           LongEn = 'Skips a redundant clear() when recycling released lists. Turn off only to isolate a list crash/corruption.' }
        @{ Id = 'opt-release-held'; Var = 'LARP_OPT_RELEASE_HELD'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'cpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Liberação especulativa sem disputar o lock'
           Long = 'release_held usa try_lock em vez de esperar. Desligue só para isolar travamento.'
           ShortEn = 'Speculative release without contending on the lock'
           LongEn = 'release_held uses try_lock instead of waiting. Turn off only to isolate a hang.' }
        @{ Id = 'opt-skip-untouched-lists'; Var = 'LARP_OPT_SKIP_UNTOUCHED_LISTS'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Pula command lists que não foram tocadas'
           Long = 'Listas sem comandos não são preparadas. Desligue só para isolar objeto que some.'
           ShortEn = 'Skips command lists nothing touched'
           LongEn = 'Lists with no commands are not prepared. Turn off only to isolate vanishing objects.' }
        @{ Id = 'opt-view-mirror'; Var = 'LARP_OPT_VIEW_MIRROR'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Espelho de views: pula chamadas D3D12 repetidas'
           Long = 'Evita null_for e strides repetidos por slot. Desligue só para isolar textura errada.'
           ShortEn = 'View mirror: skips repeated D3D12 calls'
           LongEn = 'Avoids repeated null_for and strides per slot. Turn off only to isolate wrong textures.' }
        @{ Id = 'fast-heap-tables'; Var = 'LARP_FAST_HEAP_TABLES'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Cache rápido de tabelas de heap por lista'
           Long = 'Atalho (lista, heaps) em heap_buffers. Desligue só para isolar textura errada.'
           ShortEn = 'Fast per-list heap table cache'
           LongEn = '(list, heaps) shortcut in heap_buffers. Turn off only to isolate wrong textures.' }
        @{ Id = 'parallel-bufslots'; Var = 'LARP_PARALLEL_BUFSLOTS'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'cpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-3-arquitetura-amd.md'
           Short = 'Slots de buffer resolvidos em paralelo'
           Long = 'Varredura paralela de buffer_slots (Etapa 3). Desligue só para isolar.'
           ShortEn = 'Buffer slots resolved in parallel'
           LongEn = 'Parallel buffer_slots scan (stage 3). Turn off only to isolate.' }
        @{ Id = 'residency-priority'; Var = 'LARP_RESIDENCY_PRIORITY'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'mem'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Prioridades de residência WDDM por tipo de memória'
           Long = 'Alvos e alias pool ficam na VRAM antes das texturas quando falta memória. Desligue só para isolar stutter de paginação.'
           ShortEn = 'WDDM residency priorities per memory kind'
           LongEn = 'Targets and the alias pool stay in VRAM before textures when memory runs short. Turn off only to isolate paging stutter.' }
        @{ Id = 'owned-slab'; Var = 'LARP_OWNED_SLAB'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'mem'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Cópias pequenas da GPU num slab compartilhado'
           Long = 'Desligada: cada cópia pequena tem seu próprio commit, como antes do #1717.'
           ShortEn = 'Small GPU-owned copies in a shared slab'
           LongEn = 'Off: each small copy gets its own commit, as before #1717.' }
        @{ Id = 'coherent-views'; Var = 'LARP_COHERENT_VIEWS'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'UAVs globalmente coerentes em compute (padrão no AMD)'
           Long = 'Shaders de compute que escrevem UAV marcam os handles como globallycoherent. Desligar: possível artefato; recompila.'
           ShortEn = 'Globally coherent UAVs in compute (AMD default)'
           LongEn = 'Compute shaders that write UAVs mark the handles globallycoherent. Off: possible artifacts; recompiles.' }
        @{ Id = 'no-live-quads'; Var = 'LARP_NO_LIVE_QUADS'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'Pixels descartados não ficam vivos no quad (padrão no AMD)'
           Long = 'Padrão all no AMD. Desligar só para A/B com kills-go-on; recompila.'
           ShortEn = 'Discarded pixels do not stay live in the quad (AMD default)'
           LongEn = 'Default all on AMD. Turn off only for A/B with kills-go-on; recompiles.' }
        @{ Id = 'join-edges'; Var = 'LARP_JOIN_EDGES'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'Tradução: blocos de saída vazios removidos'
           Long = 'Um loop cujas saídas levam ao mesmo lugar tem uma saída só. Desligar recompila.'
           ShortEn = 'Translation: empty edge blocks removed'
           LongEn = 'A loop whose exits all lead to one place gets one exit. Turning off recompiles.' }
        @{ Id = 'bvh-fences'; Var = 'LARP_BVH_FENCES'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'Fences na construção de BVH de ray tracing (padrão no AMD)'
           Long = 'Desligar só para isolar artefato de RT; recompila.'
           ShortEn = 'Fences in ray-tracing BVH builds (AMD default)'
           LongEn = 'Turn off only to isolate an RT artifact; recompiles.' }
        @{ Id = 'pack-copies'; Var = 'LARP_PACK_COPIES'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'mem'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Cópias empacotadas em placa AMD com menos de 10 GB'
           Long = 'Automático pelo orçamento de memória. Desligue só para isolar.'
           ShortEn = 'Packed copies on AMD cards under 10 GB'
           LongEn = 'Automatic from the memory budget. Turn off only to isolate.' }
        @{ Id = 'byte-views'; Var = 'LARP_BYTE_VIEWS'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Views de buffer por offset de byte (onde suportado)'
           Long = 'Desligada: toda view de buffer é por elemento. Para bisseccionar 0x887A0005.'
           ShortEn = 'Byte-offset buffer views (where supported)'
           LongEn = 'Off: every buffer view is by element. For bisecting 0x887A0005.' }

        # ================================================================ nova (ligada na dev, sem teste)
        @{ Id = 'frame-spin'; Var = 'LARP_FRAME_SPIN_US'; On = ''; Off = '0'; Stable = $false; Group = 'nova'; Area = 'cpu'; Order = 1
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 0'
           Short = 'Cap de FPS: dorme e faz spin nos últimos 1,5 ms (frametime mais reto)'
           Long = 'O sleep do Windows passa do ponto em 0,5-1,5 ms. Com o spin: p99 e desvio menores com cap, FPS médio igual, um pouco mais de CPU. Regressão: CPU no limite em cena pesada.'
           ShortEn = 'FPS cap: sleeps, then spins the last 1.5 ms (flatter frame time)'
           LongEn = 'Windows sleep overshoots by 0.5-1.5 ms. With the spin: lower p99 and deviation under a cap, same average FPS, a bit more CPU. Regression: CPU maxed out in heavy scenes.' }
        @{ Id = 'denormals-audio'; Var = 'LARP_DENORMALS'; On = ''; Off = 'keep'; Stable = $false; Group = 'nova'; Area = 'audio'; Order = 2
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'FTZ/DAZ na thread do decoder XMA (menos estalo de áudio)'
           Long = 'Float subnormal custa caro em x86, e áudio caindo para silêncio gera muitos. Esperado: menos crackling em cena carregada (trânsito, rádio, cutscene), CPU igual ou menor.'
           ShortEn = 'FTZ/DAZ on the XMA decoder thread (less audio crackle)'
           LongEn = 'Subnormal floats are costly on x86, and audio fading to silence makes many. Expected: less crackling in busy scenes (traffic, radio, cutscenes), same or lower CPU.' }

        # ================================================================ cpu (Etapa 2, tools\ab-fase2.ps1)
        @{ Id = 'priority-boost'; Var = 'LARP_PRIORITY_BOOST'; On = 'keep'; Off = ''; Stable = $false; Group = 'cpu'; Area = 'cpu'; Order = 3
           With = @('cpu-report')
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR04'
           Short = '2a: mantém o boost de prioridade do Windows ao acordar threads'
           Long = 'O título desliga o wake boost do processo inteiro; keep responde "feito" sem repassar. Caso 2a-boost do ab-fase2. Regressão: corte de áudio, stutter.'
           ShortEn = '2a: keeps the Windows wake priority boost'
           LongEn = 'The title turns the wake boost off for the whole process; keep answers "done" without passing it on. Case 2a-boost of ab-fase2. Regression: audio dropouts, stutter.' }
        @{ Id = 'join-wake'; Var = 'LARP_JOIN_WAKE'; On = '1'; Off = ''; Stable = $false; Group = 'cpu'; Area = 'cpu'; Order = 4
           With = @('cpu-report')
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR05'
           Short = '2b: acorda os workers do título na entrada do join (JOIN_WAKE)'
           Long = 'Acorda workers dormindo dos pools 0 e 1 em TaskGraph_WaitAndReset quando há jobs na fila. Caso 2b-prime sozinha, 2b-joinwake com priority-boost. Esperado -2 ms/frame em CPU de 4-8 núcleos. Regressão: travamento ou stutter.'
           ShortEn = '2b: wakes the title''s workers when a join starts (JOIN_WAKE)'
           LongEn = 'Wakes sleeping workers of pools 0 and 1 in TaskGraph_WaitAndReset when jobs are queued. Case 2b-prime alone, 2b-joinwake with priority-boost. Expected -2 ms/frame on 4-8 core CPUs. Regression: hangs or stutter.' }
        @{ Id = 'record-above'; Var = 'LARP_RECORD_PRIORITY'; On = 'above'; Off = ''; Stable = $false; Group = 'cpu'; Area = 'cpu'; Order = 5
           Requires = @('join-wake'); With = @('cpu-report')
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR07'
           Short = '2c: threads de render/gravação do título em ABOVE_NORMAL'
           Long = 'Caso 2c-recprio-above (sobre o 2b: liga join-wake junto). Esperado: FPS/1% low melhor em CPU de 4-8 núcleos. Regressão: corte de áudio. Exclui record-highest.'
           ShortEn = '2c: title render/recording threads at ABOVE_NORMAL'
           LongEn = 'Case 2c-recprio-above (on top of 2b: turns join-wake on too). Expected: better FPS/1% low on 4-8 core CPUs. Regression: audio dropouts. Excludes record-highest.' }
        @{ Id = 'record-highest'; Var = 'LARP_RECORD_PRIORITY'; On = '1'; Off = ''; Stable = $false; Group = 'cpu'; Area = 'cpu'; Order = 6
           Requires = @('join-wake'); With = @('cpu-report')
           Risk = 'alto'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR07'
           Short = '2d: threads de render/gravação do título em HIGHEST (como a perf9)'
           Long = 'Caso 2d-recprio-high (sobre o 2b). Reproduz a perf9; pode cortar o áudio em 4C/8T. Se cortar, teste junto xma-priority-2 (caso 2d-xma-high). Exclui record-above.'
           ShortEn = '2d: title render/recording threads at HIGHEST (as perf9)'
           LongEn = 'Case 2d-recprio-high (on top of 2b). Reproduces perf9; may cut audio on 4C/8T. If it does, test it with xma-priority-2 (case 2d-xma-high). Excludes record-above.' }
        @{ Id = 'xma-priority-2'; Var = 'LARP_XMA_PRIORITY'; On = '2'; Off = ''; Stable = $false; Group = 'cpu'; Area = 'cpu'; Order = 7
           With = @('cpu-report')
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md 2d-xma-high'
           Short = '2d-xma: decoder de áudio XMA em HIGHEST (padrão: ABOVE_NORMAL)'
           Long = 'Protege o áudio quando record-highest corta. Caso 2d-xma-high. Regressão: stutter de vídeo em CPU de 8 núcleos (#1970).'
           ShortEn = '2d-xma: XMA audio decoder at HIGHEST (default: ABOVE_NORMAL)'
           LongEn = 'Protects audio when record-highest cuts it. Case 2d-xma-high. Regression: video stutter on 8-core CPUs (#1970).' }

        # ================================================================ opt-in
        @{ Id = 'arena-keep'; Var = 'LARP_ARENA_KEEP'; On = '256'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'mem'; Order = 8
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 5'
           Short = 'Arena de streaming mantém até 256 MB de páginas livres commitadas'
           Long = 'Menos VirtualAlloc/VirtualFree e page faults durante streaming: menos micro-stutter (p99/1% low). RAM commitada até 256 MB maior. Regressão: textura/malha com lixo ao carregar (página reaproveitada não é zerada).'
           ShortEn = 'Streaming arena keeps up to 256 MB of free pages committed'
           LongEn = 'Fewer VirtualAlloc/VirtualFree calls and page faults while streaming: less micro-stutter (p99/1% low). Up to 256 MB more committed RAM. Regression: garbage textures/meshes when loading (reused pages are not zeroed).' }
        @{ Id = 'alias-overlap-limit'; Var = 'LARP_ALIAS_OVERLAP_LIMIT'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'fix'; Order = 9
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 2'
           Short = 'Alias pool: sobreposição limitada aos bytes comuns (halos na água)'
           Long = 'Tira contornos vermelho/azul/roxo na borda da água e em silhuetas sobre a água. Heaps do alias pool crescem dezenas de MB. Teste na orla/píer de dia e ao pôr do sol.'
           ShortEn = 'Alias pool: overlap limited to the common bytes (halos on water)'
           LongEn = 'Removes red/blue/purple outlines at the water''s edge and on silhouettes over water. Alias pool heaps grow by tens of MB. Test at the shore/pier by day and at sunset.' }
        @{ Id = 'shared-tables'; Var = 'LARP_SHARED_TABLES'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'gpu'; Order = 10
           With = @('cpu-report')
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E4'
           Short = 'Cache de tabelas de descriptors entre command lists (3b)'
           Long = 'Bind mais barato na CPU. A versão antiga dava picos de 6-9x; corrigida, mas sem teste no jogo. Liga cpu-report junto. Regressão: picos de 20+ ms, textura errada.'
           ShortEn = 'Descriptor table cache shared across command lists (3b)'
           LongEn = 'Cheaper binds on the CPU. The old version spiked 6-9x; fixed but untested in game. Turns cpu-report on too. Regression: 20+ ms spikes, wrong textures.' }
        @{ Id = 'files-buffered'; Var = 'LARP_FILES_BUFFERED'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'tex'; Order = 11
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E2'
           Short = 'Arquivos do jogo lidos pelo cache do Windows'
           Long = 'Partida quente pode carregar mais rápido. Na RTX 5070 do #5404 a forma antiga deu menos FPS e mais RAM. Compare loading, p99 e memória.'
           ShortEn = 'Game files read through the Windows cache'
           LongEn = 'A warm start may load faster. On the RTX 5070 of #5404 the old form gave lower FPS and more RAM. Compare loading, p99 and memory.' }
        @{ Id = 'filled-levels'; Var = 'LARP_FILLED_LEVELS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'tex'; Order = 12
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E2'
           Short = 'Textura mostrada a partir do primeiro mip completo (menos preto ao carregar)'
           Long = 'Em vez de preto/zeros enquanto os mips finos chegam, mostra o mip mais grosso completo. Regressão: textura borrada que não firma, flicker de mip.'
           ShortEn = 'Textures shown from the first complete mip (less black while loading)'
           LongEn = 'Instead of black/zeros while fine mips arrive, shows the coarsest complete mip. Regression: blurry textures that never sharpen, mip flicker.' }
        @{ Id = 'denormals-all'; Var = 'LARP_DENORMALS'; On = 'all'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 13
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'FTZ/DAZ também em todas as threads do jogo (inclui o mixer)'
           Long = 'Mais amplo que denormals-audio (as duas usam LARP_DENORMALS: ligar uma desliga a outra). Regressão: física/animação/IA estranha.'
           ShortEn = 'FTZ/DAZ on every game thread too (including the mixer)'
           LongEn = 'Broader than denormals-audio (both use LARP_DENORMALS: turning one on turns the other off). Regression: odd physics/animation/AI.' }
        @{ Id = 'xma-mmcss'; Var = 'LARP_XMA_MMCSS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'audio'; Order = 14
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'Decoder XMA registrado no MMCSS como Pro Audio'
           Long = 'Áudio mais firme com CPU saturada. Regressão: stutter de vídeo ou input atrasado em CPU de 8 núcleos (#1970).'
           ShortEn = 'XMA decoder registered with MMCSS as Pro Audio'
           LongEn = 'Steadier audio with a saturated CPU. Regression: video stutter or late input on 8-core CPUs (#1970).' }
        @{ Id = 'antilag2'; Var = 'LARP_ANTILAG2'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'gpu'; Order = 15
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D11'
           Short = 'AMD Anti-Lag 2 (menos latência de input; desliga com frame generation)'
           Long = 'Agora o atraso do driver é inserido de fato e recebe o cap do jogo. Esperado: latência menor, FPS igual ou um pouco menor. Também no F10.'
           ShortEn = 'AMD Anti-Lag 2 (lower input latency; off with frame generation)'
           LongEn = 'The driver delay is now actually inserted and gets the game''s cap. Expected: lower latency, same or slightly lower FPS. Also in F10.' }
        @{ Id = 'anisotropy'; Var = 'LARP_ANISOTROPY'; On = '16'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'visual'; Order = 16
           Risk = 'baixo'; Cache = $true; Doc = 'amd-1.3.0-commits-ab.md D4'
           Short = 'Filtro anisotrópico mínimo 16x'
           Long = 'Chão nítido mais longe em ângulo raso; custo pequeno de GPU.'
           ShortEn = 'Anisotropic filtering floor 16x'
           LongEn = 'Sharp ground further away at grazing angles; small GPU cost.' }
        @{ Id = 'mip-bias'; Var = 'LARP_MIP_BIAS'; On = 'auto'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'visual'; Order = 17
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D4'
           Short = 'LOD bias automático: só soma o que falta ao bias do título'
           Long = 'Texturas mais nítidas com upscaler. Regressão: shimmer/aliasing em grades e folhagem.'
           ShortEn = 'Automatic LOD bias: adds only what the title''s bias lacks'
           LongEn = 'Sharper textures with an upscaler. Regression: shimmer/aliasing on fences and foliage.' }
        @{ Id = 'uniform-loads'; Var = 'LARP_UNIFORM_LOADS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 18
           Risk = 'médio'; Cache = $true; Doc = 'amd-1.3.0-commits-ab.md A'
           Short = 'Menos registradores de GPU em programas de compute (AMD)'
           Long = 'Experimental desde a 1.2.x. Pode ganhar GPU time; regressão: artefato em compute ou device removed.'
           ShortEn = 'Fewer GPU registers in compute programs (AMD)'
           LongEn = 'Experimental since 1.2.x. May gain GPU time; regression: compute artifacts or device removed.' }
        @{ Id = 'wait-spin'; Var = 'LARP_WAIT_SPIN_US'; On = '50'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 19
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Espera curta (50 µs) antes de bloquear nas waits do título'
           Long = 'Menos latência de acordar threads; mais CPU. Regressão: CPU no limite, FPS menor em 4 núcleos.'
           ShortEn = 'Short spin (50 µs) before blocking on title waits'
           LongEn = 'Lower thread wake latency; more CPU. Regression: maxed-out CPU, lower FPS on 4 cores.' }
        @{ Id = 'even-pacing'; Var = 'LARP_EVEN_PACING'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 20
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Pacing uniforme: nunca começa um frame antes para compensar atraso'
           Long = 'Menos judder com frame generation depois de um frame lento. Regressão: FPS médio um pouco menor.'
           ShortEn = 'Even pacing: never starts a frame early to catch up'
           LongEn = 'Less judder with frame generation after a slow frame. Regression: slightly lower average FPS.' }
        @{ Id = 'pipeline-wait'; Var = 'LARP_PIPELINE_WAIT_MS'; On = '8'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 21
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Espera até 8 ms por frame por um pipeline novo (menos objeto faltando)'
           Long = 'Em vez de pular o draw enquanto compila, espera um pouco. Troca pop-in por frame mais longo.'
           ShortEn = 'Waits up to 8 ms per frame for a new pipeline (fewer missing objects)'
           LongEn = 'Waits a little instead of skipping the draw while compiling. Trades pop-in for longer frames.' }
        @{ Id = 'keep-world-load'; Var = 'LARP_KEEP_WORLD_LOAD'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 22
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Mantém os pipelines criados no load do mundo'
           Long = 'Menos picos nos primeiros segundos após o loading. Custo: mais RAM.'
           ShortEn = 'Keeps pipelines created during the world load'
           LongEn = 'Fewer spikes in the first seconds after loading. Cost: more RAM.' }
        @{ Id = 'quad-prewarm'; Var = 'LARP_QUAD_PREWARM'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 23
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Pré-compila a variante de fade-in de todo pipeline'
           Long = 'Menos fade-in errado na primeira vez. Custo: warm-up mais longo.'
           ShortEn = 'Prewarms the fade-in variant of every pipeline'
           LongEn = 'Fewer wrong fade-ins the first time. Cost: longer warm-up.' }
        @{ Id = 'audio-lock'; Var = 'LARP_AUDIO_LOCK'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'audio'; Order = 24
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Trava na RAM as páginas de áudio (sessão longa sem corte)'
           Long = 'Até 1 GiB do heap do APU fica no working set. Para áudio cortando depois de muito tempo de jogo.'
           ShortEn = 'Locks audio pages in RAM (long sessions without dropouts)'
           LongEn = 'Up to 1 GiB of the APU heap stays in the working set. For audio dropping out after long play.' }
        @{ Id = 'copy-memo'; Var = 'LARP_COPY_MEMO'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 25; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Memo por lista para buscas repetidas de shadow'
           Long = 'Menos CPU em bind. Regressão: textura errada.'
           ShortEn = 'Per-list memo for repeated shadow lookups'
           LongEn = 'Less bind CPU. Regression: wrong textures.' }
        @{ Id = 'texture-at-cache'; Var = 'LARP_TEXTURE_AT_CACHE'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 26; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Cache por thread de texture_at'
           Long = 'Menos CPU ao achar texturas. Regressão: textura errada.'
           ShortEn = 'Per-thread texture_at cache'
           LongEn = 'Less CPU finding textures. Regression: wrong textures.' }
        @{ Id = 'tex-block-64'; Var = 'LARP_TEX_BLOCK_MB'; On = '64'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'mem'; Order = 27; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Bloco do pool de texturas fixo em 64 MB'
           Long = 'Padrão: 32 MB com até 8 GiB de orçamento, 64 acima. A/B D3(2).'
           ShortEn = 'Texture pool block fixed at 64 MB'
           LongEn = 'Default: 32 MB with up to 8 GiB of budget, 64 above. A/B D3(2).' }
        @{ Id = 'cores-ccd'; Var = 'LARP_CORES'; On = 'ccd'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 28; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Threads do jogo num CCD inteiro (padrão: núcleos rápidos)'
           Long = 'Para Ryzen de dois CCDs. Exclui cores-title/cores-free.'
           ShortEn = 'Game threads on one whole CCD (default: fast cores)'
           LongEn = 'For two-CCD Ryzens. Excludes cores-title/cores-free.' }
        @{ Id = 'cores-title'; Var = 'LARP_CORES'; On = 'title'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Threads do jogo onde o título pede'
           Long = 'Afinidade como o título pede. Exclui cores-ccd/cores-free.'
           ShortEn = 'Game threads where the title asks'
           LongEn = 'Affinity as the title asks. Excludes cores-ccd/cores-free.' }
        @{ Id = 'cores-free'; Var = 'LARP_CORES'; On = 'free'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'cpu'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Threads do jogo sem afinidade'
           Long = 'O Windows decide. Exclui cores-ccd/cores-title.'
           ShortEn = 'Game threads without affinity'
           LongEn = 'Windows decides. Excludes cores-ccd/cores-title.' }
        @{ Id = 'pipeline-hold-normal'; Var = 'LARP_PIPELINE_HOLD_PRIORITY'; On = 'normal'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Compilação no menu com prioridade normal'
           Long = 'Primeira compilação ~3% mais rápida; o PC fica mais lento enquanto isso.'
           ShortEn = 'Menu-time compilation at normal priority'
           LongEn = 'First compilation ~3% faster; the PC is slower meanwhile.' }
        @{ Id = 'alias-share'; Var = 'LARP_ALIAS_SHARE'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'mem'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Força o alias pool compartilhado (padrão: pelo orçamento)'
           Long = 'Menos VRAM; mais risco de artefato. Para placas de pouca memória.'
           ShortEn = 'Forces the shared alias pool (default: by budget)'
           LongEn = 'Less VRAM; more artifact risk. For low-memory cards.' }
        @{ Id = 'defer-cached-compute'; Var = 'LARP_DEFER_CACHED_COMPUTE'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Adia os compute pipelines em cache no warm-up'
           Long = 'Menu aparece antes; os computes viram objetos depois.'
           ShortEn = 'Defers cached compute pipelines at warm-up'
           LongEn = 'The menu shows sooner; computes become objects later.' }
        @{ Id = 'memory-orphans'; Var = 'LARP_MEMORY_ORPHANS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'mem'; Order = 0; Advanced = $true
           Risk = 'alto'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Libera cópias de buffers que o jogo já liberou (#468, experimental)'
           Long = 'Menos RAM em sessão longa. Regressão: crash ou objeto corrompido.'
           ShortEn = 'Releases copies of buffers the game freed (#468, experimental)'
           LongEn = 'Less RAM in long sessions. Regression: crashes or corrupted objects.' }
        @{ Id = 'one-queue'; Var = 'LARP_ONE_QUEUE'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'gpu'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Uma fila só: compute do título vai na fila gráfica'
           Long = 'Para isolar crash de fila assíncrona. Custa FPS.'
           ShortEn = 'One queue: the title''s compute runs on the graphics queue'
           LongEn = 'To isolate async-queue crashes. Costs FPS.' }
        @{ Id = 'defer-discards'; Var = 'LARP_DEFER_DISCARDS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'RDNA 2: discards movidos para uma saída comum (experimental)'
           Long = 'Alternativa ao kills-go-on para RDNA 2. Recompila.'
           ShortEn = 'RDNA 2: discards moved to a shared exit (experimental)'
           LongEn = 'Alternative to kills-go-on for RDNA 2. Recompiles.' }
        @{ Id = 'mesh-edge-flags'; Var = 'LARP_MESH_EDGE_FLAGS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'shader'; Order = 0; Advanced = $true
           Risk = 'médio'; Cache = $true; Doc = 'environment-variables.md'
           Short = 'Mesh: índice de 9 bits + edge flag'
           Long = 'Para malhas com triângulos errados. Recompila.'
           ShortEn = 'Mesh: 9-bit index + edge flag'
           LongEn = 'For meshes with wrong triangles. Recompiles.' }
        @{ Id = 'cast-volumes'; Var = 'LARP_CAST_VOLUMES'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Area = 'fix'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md A'
           Short = 'Volumes 3D lidos pelo cast R9G9B9E5 (antes do #997)'
           Long = 'Um passe de compute fica ~4x mais lento; só para comparar.'
           ShortEn = '3D volumes read through the R9G9B9E5 cast (pre-#997)'
           LongEn = 'One compute pass becomes ~4x slower; only for comparison.' }

        # ================================================================ diag
        @{ Id = 'dred'; Var = 'LARP_D3D12_DRED'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'troubleshooting-and-crashes.md'
           Short = 'DRED: um crash de placa é descrito no log'
           Long = 'Ligue ao investigar device removed. Custo pequeno.'
           ShortEn = 'DRED: a card crash is described in the log'
           LongEn = 'Turn on when investigating device removed. Small cost.' }
        @{ Id = 'card-times'; Var = 'LARP_CARD_TIMES'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = ''
           Short = 'Tempo da placa por tipo de trabalho no log'
           Long = 'Para comparar GPU time entre combinações.'
           ShortEn = 'Card time per kind of work in the log'
           LongEn = 'For comparing GPU time between combinations.' }
        @{ Id = 'cpu-report'; Var = 'LARP_CPU_REPORT'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-1-fundacao-telemetria.md'
           Short = 'Relatório de CPU por frame no log (bind, barriers, prep)'
           Long = 'Ligado automaticamente com as flags de CPU (como no ab-fase2).'
           ShortEn = 'Per-frame CPU report in the log (bind, barriers, prep)'
           LongEn = 'Turned on automatically with the CPU flags (as in ab-fase2).' }
        @{ Id = 'mem-log'; Var = 'LARP_MEM_LOG'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Linha de memória (RAM/VRAM) a cada 10 s no log'
           Long = 'Para flags de memória (arena-keep, reclaim, alias-overlap-limit).'
           ShortEn = 'Memory line (RAM/VRAM) every 10 s in the log'
           LongEn = 'For memory flags (arena-keep, reclaim, alias-overlap-limit).' }
        @{ Id = 'join-wake-report'; Var = 'LARP_JOIN_WAKE'; On = 'report'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md 3'
           Short = 'JOIN_WAKE=report: conta quando acordar ajudaria (sem mudar nada)'
           Long = 'Rode antes do 2b. Exclui join-wake.'
           ShortEn = 'JOIN_WAKE=report: counts when a wake would help (changes nothing)'
           LongEn = 'Run before 2b. Excludes join-wake.' }
        @{ Id = 'record-priority-report'; Var = 'LARP_RECORD_PRIORITY'; On = 'report'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md 2.3'
           Short = 'RECORD_PRIORITY=report: lista as prioridades que o título pede'
           Long = 'Identifica a thread de áudio do título. Exclui record-above/record-highest.'
           ShortEn = 'RECORD_PRIORITY=report: lists the priorities the title asks for'
           LongEn = 'Identifies the title''s audio thread. Excludes record-above/record-highest.' }
        @{ Id = 'graph-nodes'; Var = 'LARP_GRAPH_NODES'; On = 'report'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md 3'
           Short = 'GRAPH_NODES=report: o que cada join longo esperava'
           Long = 'Adiciona ~7 ms na mediana: NUNCA use em A/B de desempenho.'
           ShortEn = 'GRAPH_NODES=report: what each long join waited for'
           LongEn = 'Adds ~7 ms to the median: NEVER use it in a performance A/B.' }
        @{ Id = 'gpu-timing'; Var = 'LARP_GPU_TIMING'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Sem envio atrasado: cada envio espera a placa (lento)'
           Long = 'Para saber se uma falha depende do envio atrasado. Muito mais lento.'
           ShortEn = 'No late submission: each submit waits for the card (slow)'
           LongEn = 'To tell whether a fault needs late submission. Much slower.' }
        @{ Id = 'pipeline-stats'; Var = 'LARP_PIPELINE_STATS'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Esperas por pipeline por causa, no log'
           Long = 'Para stutter de compilação de shader.'
           ShortEn = 'Pipeline waits by cause, in the log'
           LongEn = 'For shader-compilation stutter.' }
        @{ Id = 'stacks-at-kill'; Var = 'LARP_STACKS_AT_KILL'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Stacks de todas as threads quando o watchdog de 30 s derruba'
           Long = 'Para travamentos que terminam em crash em +0x23cf683.'
           ShortEn = 'Every thread''s stack when the 30 s watchdog kills the run'
           LongEn = 'For hangs that end as a crash at +0x23cf683.' }
        @{ Id = 'title-watchdog-off'; Var = 'LARP_TITLE_WATCHDOG'; On = '0'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Desliga o watchdog de 30 s do título'
           Long = 'Um travamento longo não vira crash: fica travado (para anexar debugger).'
           ShortEn = 'Turns the title''s 30 s watchdog off'
           LongEn = 'A long stall is not ended as a crash: it stays a hang (to attach a debugger).' }
        @{ Id = 'dsp-reverb-off'; Var = 'LARP_DSP_REVERB'; On = '0'; Off = ''; Stable = $false; Group = 'diag'; Area = 'diag'; Order = 0; Advanced = $true
           Risk = 'baixo'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Sem reverb de convolução na CPU (muda o som)'
           Long = 'Para comparar stutter de áudio.'
           ShortEn = 'No CPU convolution reverb (changes the sound)'
           LongEn = 'For comparing audio stutter.' }

        # ================================================================ proibida
        @{ Id = 'copy-enhanced-barrier'; Var = 'LARP_COPY_ENHANCED_BARRIER'; On = '1'; Off = ''; Stable = $false; Group = 'proibida'; Area = 'gpu'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D10'
           Short = 'Barreira GLOBAL na copy queue'
           Long = 'Trava o device na RX 9070 XT (0x887A0006). Fica desligada no AMD.'
           ShortEn = 'GLOBAL barrier on the copy queue'
           LongEn = 'Hangs the device on the RX 9070 XT (0x887A0006). Stays off on AMD.' }
        @{ Id = 'trainer'; Var = 'LARP_TRAINER'; On = '1'; Off = ''; Stable = $false; Group = 'proibida'; Area = 'diag'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = ''
           Short = 'Trainer (F9)'
           Long = 'Crash no F9 em testes anteriores. Não usar em testes de estabilidade. (O ab-fase2 media com ele ligado: só a opção "Reproduzir ambiente do ab-fase2" de uma série o liga.)'
           ShortEn = 'Trainer (F9)'
           LongEn = 'Crashed on F9 in earlier tests. Do not use in stability tests. (ab-fase2 measured with it on: only a series'' "Reproduce the ab-fase2 environment" option turns it on.)' }
        @{ Id = 'amd-glass-prepass'; Var = 'LARP_AMD_GLASS_PREPASS'; On = '1'; Off = ''; Stable = $false; Group = 'proibida'; Area = 'fix'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = 'environment-variables.md'
           Short = 'Shader de vidro quebrável no AMD'
           Long = 'Derruba o amdxc64. Fica desligado no AMD.'
           ShortEn = 'Breakable-glass shader on AMD'
           LongEn = 'Crashes amdxc64. Stays off on AMD.' }
        @{ Id = 'view-heap-uncapped'; Var = 'LARP_VIEW_HEAP'; On = 'uncapped'; Off = ''; Stable = $false; Group = 'proibida'; Area = 'gpu'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = ''
           Short = 'View heap sem limite'
           Long = 'Iluminação e sombras de RT ficam pretas (slots lidos com lixo).'
           ShortEn = 'Uncapped view heap'
           LongEn = 'Lighting and RT shadows render black (slots read garbage).' }
    )

    Profiles = @(
        @{ Key = '1'; Simple = $true; Ids = 'stable'
           Name = 'Estável'; About = 'a combinação de menor risco desta build (comece por aqui)'
           NameEn = 'Stable'; AboutEn = 'the lowest-risk combination of this build (start here)' }
        @{ Key = '2'; Simple = $false; Env = @{}
           Name = 'Recomendado'; About = 'a build como vem, com todos os padrões dela'
           NameEn = 'Recommended'; AboutEn = 'the build as shipped, with all its defaults' }
        @{ Key = '3'; Simple = $true
           Env = @{ LARP_KILLS_GO_ON = '0'; LARP_SCOPED_COPY_BARRIER = '0'; LARP_OVERBUDGET_RECLAIM = '0'; LARP_DETILE_DEFER = '0'; LARP_FRAME_SPIN_US = '0'; LARP_DENORMALS = 'keep' }
           Name = 'Seguro'; About = 'mudanças de GPU da 1.3.0 desligadas (se o Estável cair)'
           NameEn = 'Safe'; AboutEn = '1.3.0 GPU changes off (if Stable crashes)' }
        @{ Key = '4'; Simple = $false; Ids = 'stable'; Minus = @('kills-go-on')
           Name = 'Folhagem off'; About = 'Estável sem o fix de folhagem AMD (se a placa cair com ele)'
           NameEn = 'Foliage off'; AboutEn = 'Stable without the AMD foliage fix (if the card crashes with it)' }
        @{ Key = '5'; Simple = $true; Ids = 'stable'; Plus = @('dred')
           Name = 'Captura de crash'; About = 'Estável + DRED: um crash de placa é descrito no log'
           NameEn = 'Crash capture'; AboutEn = 'Stable + DRED: a card crash is described in the log' }
        @{ Key = '6'; Simple = $false; Ids = 'stable'; Plus = @('card-times')
           Name = 'Medir GPU'; About = 'Estável + tempo da placa por tipo de trabalho no log'
           NameEn = 'Measure GPU'; AboutEn = 'Stable + card time per kind of work in the log' }
    )

    Series = @(
        @{ Id = 'etapa2'; Name = 'Etapa 2 (CPU: scheduling)'; NameEn = 'Stage 2 (CPU: scheduling)'
           Doc = 'perf-plan\fase-2-scheduling.md'; Env = @{ LARP_CPU_REPORT = '1' }
           Steps = @(
               @{ Name = '2a-boost'; On = @('priority-boost') }
               @{ Name = '2b-prime'; On = @('join-wake') }
               @{ Name = '2b-joinwake'; On = @('priority-boost', 'join-wake') }
               @{ Name = '2c-recprio-above'; On = @('priority-boost', 'join-wake', 'record-above') }
               @{ Name = '2d-recprio-high'; On = @('priority-boost', 'join-wake', 'record-highest'); Env = @{ LARP_XMA_PRIORITY = '1' } }
               @{ Name = '2d-xma-high'; On = @('priority-boost', 'join-wake', 'record-highest', 'xma-priority-2') }
               @{ Name = 'report'; On = @('join-wake-report', 'record-priority-report') }
           ) }
        @{ Id = 'etapa3'; Name = 'Etapa 3 (root signatures e tabelas)'; NameEn = 'Stage 3 (root signatures and tables)'
           Doc = 'perf-plan\fase-3-arquitetura-amd.md'; Env = @{ LARP_CPU_REPORT = '1' }
           Steps = @(
               @{ Name = '3a-off'; Off = @('root-constants-first', 'root-deny-unused') }
               @{ Name = '3a-const'; Off = @('root-deny-unused'); Env = @{ LARP_ROOT_CONSTANTS_FIRST = '1' } }
               @{ Name = '3a-deny'; Off = @('root-constants-first'); Env = @{ LARP_ROOT_DENY_UNUSED = '1' } }
               @{ Name = '3a-full'; Env = @{ LARP_ROOT_CONSTANTS_FIRST = '1'; LARP_ROOT_DENY_UNUSED = '1' } }
               @{ Name = '3b-off'; Env = @{ LARP_SHARED_TABLES = '0' } }
               @{ Name = '3b-shared'; On = @('shared-tables') }
               @{ Name = '3b-dred'; On = @('shared-tables', 'dred') }
           ) }
        @{ Id = 'etapa4'; Name = 'Etapa 4 (cada padrão da 1.3.0 desligado)'; NameEn = 'Stage 4 (each 1.3.0 default turned off)'
           Doc = 'amd-1.3.0-commits-ab.md'; Env = @{ LARP_CPU_REPORT = '1' }
           Steps = @(
               @{ Name = '4-kills-off'; Off = @('kills-go-on') }
               @{ Name = '4-antilag-off'; Env = @{ LARP_ANTILAG2 = 'off' } }
               @{ Name = '4-scoped-off'; Off = @('scoped-copy-barrier') }
               @{ Name = '4-reclaim-off'; Off = @('overbudget-reclaim') }
               @{ Name = '4-detile-off'; Off = @('detile-defer') }
               @{ Name = '4-uniform'; On = @('uniform-loads') }
               @{ Name = '4-dred'; On = @('dred') }
           ) }
    )

    Ignored = @(
        # O launcher define (ambiente base de cada partida) ou são caminhos/identidade.
        @{ Why = 'launcher'; Vars = @('LARP_CACHE_DIR', 'LARP_DATA_DIR', 'LARP_DLSS_PATH', 'LARP_FSR_PATH', 'LARP_FRAME_RATE', 'LARP_DS_TRIGGERS',
            'LARP_PROMPTS', 'LARP_FSR_FG_VERSION', 'LARP_WORLD_MENU', 'LARP_GAME_DIR', 'LARP_RELAUNCHED_FROM', 'LARP_HOST_NAME',
            'LARP_PIPELINE_CACHE_DIR', 'LARP_STREAMLINE_DIR', 'LARP_SDL_PATH', 'LARP_DITTOSR_PATH', 'LARP_AFTERMATH_PATH',
            'LARP_MFG_UNLOCKER_DLL', 'LARP_CONTROLS_INI', 'LARP_LOG', 'LARP_LOG_', 'LARP_LOG_FILE') }
        # Opções do jogador: F10, options.ini, controles, tela, upscaler/FG.
        @{ Why = 'opcoes'; Vars = @('LARP_ANTILAG2_*', 'LARP_CONTROLS', 'LARP_CVV', 'LARP_DISPLAY_MODE', 'LARP_DS_*', 'LARP_DUALSENSE', 'LARP_EXPOSURE',
            'LARP_FG_*', 'LARP_FIRST_PERSON', 'LARP_FRAME_GENERATION', 'LARP_FRAME_GENERATOR', 'LARP_HAPTICS_*', 'LARP_HDR*',
            'LARP_HUD_*', 'LARP_LANGUAGE', 'LARP_MFG_UNLOCKER', 'LARP_MOUSE_*', 'LARP_NO_ADVISOR', 'LARP_PANEL_*', 'LARP_PERF_OVERLAY',
            'LARP_REFLEX*', 'LARP_RESOLUTION', 'LARP_SHARPENING', 'LARP_STRETCH', 'LARP_TEXTURE_DETAIL', 'LARP_UPSCALER*',
            'LARP_VEHICLE_AUTO_CENTER', 'LARP_WHEEL_SCROLL_INVERT', 'LARP_ADS_SENS', 'LARP_FLIGHT_MOUSE', 'LARP_KEYBOARD_DRIVING',
            'LARP_LMB_MELEE', 'LARP_MAP_*', 'LARP_STICK_DRAG_RANGE', 'LARP_WALK_*', 'LARP_PAD_*', 'LARP_IME_DETACH',
            'LARP_BORDERLESS_*', 'LARP_DARK_TITLE', 'LARP_NATIVE_OUTPUT', 'LARP_NATIVE_SIZE', 'LARP_NO_TEARING', 'LARP_SKIP_BINK',
            'LARP_SKIP_INTRO', 'LARP_NO_MODS', 'LARP_EXPERIMENTAL_VIRTUAL_HUD', 'LARP_DLSS_*', 'LARP_FSR_*', 'LARP_MVFG_OFF',
            'LARP_SLFG_NO_CAMERA', 'LARP_SL_BUFFERS', 'LARP_STREAMLINE_*') }
        # Desenvolvimento, dumps, captura, testes, tradução offline, depuração D3D12.
        @{ Why = 'dev'; Vars = @('LARP_DUMP_*', 'LARP_CAPTURE*', 'LARP_LIST_BENCH_*', 'LARP_TEST*', 'LARP_METER_TEST_*', 'LARP_SWITCH_TEST_EXPECT',
            'LARP_X', 'LARP_X1', 'LARP_BUILD', 'LARP_COMMIT', 'LARP_COMMIT_BUILT', 'LARP_INPUT_SCRIPT', 'LARP_MENU_SHOT', 'LARP_EMIT_DUMP',
            'LARP_XMA_DUMP', 'LARP_XMA_REFERENCE', 'LARP_XMA_STREAMS', 'LARP_ALIAS_POOL_DUMP', 'LARP_SHADER_*', 'LARP_DXC_JOBS', 'LARP_DXIL',
            'LARP_TRANSLATE_ONLY', 'LARP_HOST_NVIDIA', 'LARP_HOST_MAX_WAVE', 'LARP_HOST_WAVE', 'LARP_VIEW_LIMIT', 'LARP_PIX*', 'LARP_TRACY_*',
            'LARP_D3D12_DEBUG', 'LARP_D3D12_GBV', 'LARP_D3D12_ADAPTER', 'LARP_NAME_OBJECTS', 'LARP_REUSE_LOG', 'LARP_REUSE_DENY', 'LARP_UNIFORM_LOADS_ONLY',
            'LARP_LOOP_EXIT', 'LARP_LOOP_REPORT', 'LARP_WARP', 'LARP_AGILITY', 'LARP_RECORD', 'LARP_RECORD_BACKLOG_MB', 'LARP_RECORD_CHUNK_MB',
            'LARP_RECORD_CONSTANTS', 'LARP_RECORD_COPIES', 'LARP_RECORD_CROP', 'LARP_RECORD_DEPTH', 'LARP_RECORD_FIRST', 'LARP_RECORD_FLASH',
            'LARP_RECORD_POOL_MB', 'LARP_RECORD_RING_MB', 'LARP_RECORD_TOGGLE_GB', 'LARP_ASK_WHY', 'LARP_CRASH_DUMP', 'LARP_AFTERMATH',
            'LARP_DLSS_LOG', 'LARP_HAPTICS_LOG', 'LARP_PERF_LOG', 'LARP_VOICE_LOG', 'LARP_GRAPH_NODES_*', 'LARP_JOIN_WAKE_MS', 'LARP_STACKS',
            'LARP_STALL_S', 'LARP_WATCH_PICKS', 'LARP_WRITERS', 'LARP_NOTE_BUFFERS', 'LARP_KEPT_CHECK', 'LARP_HEAP_CHECK',
            'LARP_STREAMED_FINAL_CHECK', 'LARP_WCHEAP_FINAL_CHECK', 'LARP_DSTORAGE_CACHE_CHECK', 'LARP_BCPACK_OLD_BC7', 'LARP_LEAVE_OUT') }
        # Cache de pipelines e preload: ferramentas próprias (preload, warm), não flags de teste.
        @{ Why = 'pipelines'; Vars = @('LARP_PRELOAD*', 'LARP_WARM_*', 'LARP_KEEP_DRAWN_PIPELINES', 'LARP_KEEP_GRAPHICS_PIPELINES', 'LARP_SKIP_PIPELINES',
            'LARP_PIPELINE_BLOBS', 'LARP_PIPELINE_BLOBS_MEMORY_MB', 'LARP_COMPILER_GUARD', 'LARP_QUAD_VARIANT_WAIT', 'LARP_NATIVE_SHADERS',
            'LARP_NVIDIA_SHADOW_REPLACE', 'LARP_HOST_FLOAT') }
        # Ajustes numéricos e Wine/NVIDIA: o padrão já se adapta à máquina; mexer só com plano próprio.
        @{ Why = 'ajuste'; Vars = @('LARP_DSTORAGE_WORKERS', 'LARP_DSTORAGE_CACHE_GB', 'LARP_DSTORAGE_STAGING_MB', 'LARP_KEPT_MIPS_MB',
            'LARP_HOST_RAM_FLOOR_MB', 'LARP_OWNERLESS_VIEWS', 'LARP_RT_POSITIONS_MB', 'LARP_RT_WHOLE', 'LARP_WORKER_STACK_MB', 'LARP_TITLE_MEMORY',
            'LARP_GUARD_HOT', 'LARP_WINE_NO_SPARSE', 'LARP_RAW_CLAMP', 'LARP_ALLOW_NO_RT', 'LARP_RESIDENCY_*') }
        # Descartadas no plano de CPU (Fase 0) ou substituídas.
        @{ Why = 'descartada'; Vars = @('LARP_SUBRENDER_WORKERS', 'LARP_DESCRIPTOR_STRIPES') }
    )
}
