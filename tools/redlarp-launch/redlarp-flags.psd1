#
# Catálogo de flags do redlarp.ps1 (modo "Montar combinação").
#
# Cada entrada:
#   Id      nome curto e único (o que aparece no histórico)
#   Var     a variável LARP_ que ela muda
#   On      valor quando a flag está LIGADA na combinação ('' = deixar a variável sem valor: o padrão da build)
#   Off     valor quando DESLIGADA ('' = padrão da build)
#   Stable  $true se o perfil Estável a deixa ligada
#   Group   base | nova | opt-in | diag | proibida
#           base:     já ia nos pacotes publicados; o Estável a deixa como está
#           nova:     ligada por padrão nesta dev, sem teste no jogo: o Estável a desliga
#           opt-in:   desligada por padrão; entra na combinação só depois do A/B
#           diag:     só para medir ou diagnosticar; não conta para a estabilidade
#           proibida: não pode ser ligada pelo launcher (motivo em Long)
#   Order   ordem em que a próxima flag a testar é sugerida (0 = nunca sugerida)
#   Risk    baixo | médio | alto
#   Cache   $true se muda a tradução de shaders (a primeira partida recompila)
#   Doc     seção do markdown em docs\ (amd-1.3.0-commits-ab.md / vodka-port-nivel1.md)
#   Short   uma linha
#   Long    o que muda, como testar, o que esperar
#
# Ao acrescentar uma implementação nova: uma entrada aqui, no mesmo commit do código e do markdown.
@{
    Flags = @(
        # ---------------------------------------------------------------- base
        @{ Id = 'kills-go-on'; Var = 'LARP_KILLS_GO_ON'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'médio'; Cache = $true; Doc = 'amd-1.3.0-commits-ab.md D8'
           Short = 'Folhagem sem contorno em degrau contra o céu (kill que mantém o quad, AMD)'
           Long = 'Pixel shaders de alpha-test continuam até o fim depois do discard, e os vizinhos mantêm as derivadas. Desligada: contornos em degrau em árvores contra o céu. Desligue só se a placa cair (device removed) com ela.' }
        @{ Id = 'scoped-copy-barrier'; Var = 'LARP_SCOPED_COPY_BARRIER'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D2'
           Short = 'Cópias de buffer esperam só os estágios de buffer (não SYNC_ALL)'
           Long = 'Render target, depth e resolve não são mais drenados a cada cópia de buffer. Esperado: GPU time um pouco menor e p99 melhor. Desligue se aparecer flicker em objetos atualizados por cópia.' }
        @{ Id = 'overbudget-reclaim'; Var = 'LARP_OVERBUDGET_RECLAIM'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Libera memória ociosa quando a VRAM passa do orçamento do Windows'
           Long = 'Mips ociosos, heaps vazios, scratch, snapshots e caches do upscaler são liberados acima do orçamento DXGI. Só age com a VRAM cheia; esperado menos stutter de paginação. Desligue se houver hitch no instante do reclaim.' }
        @{ Id = 'detile-defer'; Var = 'LARP_DETILE_DEFER'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D1'
           Short = 'Detile de texturas carregadas numa thread própria'
           Long = 'Tira o detile do thread que coloca a textura. Esperado: menos picos ao carregar texturas. Desligue se aparecer textura preta/lixo ou travada em loading.' }
        @{ Id = 'amd-leave-out'; Var = 'LARP_AMD_LEAVE_OUT'; On = ''; Off = 'off'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D5'
           Short = 'Pula dois draws de mesh que derrubam o driver das RX 9000'
           Long = 'Sem ela: device removed na loja de armas, no zoom de festa e no hospital (0x887A0006/0x887A0005). Mantenha ligada; desligue só para reproduzir o crash com DRED.' }
        @{ Id = 'heap-first-lane'; Var = 'LARP_HEAP_FIRST_LANE'; On = ''; Off = '0'; Stable = $true; Group = 'base'; Order = 0
           Risk = 'alto'; Cache = $true; Doc = 'docs\environment-variables.md'
           Short = 'Índices de heap uniformes escalarizados (evita 0x887A0006 no amdxc64)'
           Long = 'Corrige page faults de view-heap no driver AMD (RDNA 2/3/4). Mantenha ligada.' }

        # ---------------------------------------------------------------- nova (ligada na dev, sem teste)
        @{ Id = 'frame-spin'; Var = 'LARP_FRAME_SPIN_US'; On = ''; Off = '0'; Stable = $false; Group = 'nova'; Order = 1
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 0'
           Short = 'Cap de FPS: dorme e faz spin nos últimos 1,5 ms (frametime mais reto)'
           Long = 'O sleep do Windows passa do ponto em 0,5-1,5 ms. Com o spin: p99 e desvio menores com cap, FPS médio igual, um pouco mais de CPU. Regressão: CPU no limite em cena pesada.' }
        @{ Id = 'denormals-audio'; Var = 'LARP_DENORMALS'; On = ''; Off = 'keep'; Stable = $false; Group = 'nova'; Order = 2
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'FTZ/DAZ na thread do decoder XMA (menos estalo de áudio)'
           Long = 'Float subnormal custa caro em x86, e áudio caindo para silêncio gera muitos. Esperado: menos crackling em cena carregada (trânsito, rádio, cutscene), CPU igual ou menor.' }

        # ---------------------------------------------------------------- opt-in
        @{ Id = 'arena-keep'; Var = 'LARP_ARENA_KEEP'; On = '256'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 3
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 5'
           Short = 'Arena de streaming mantém até 256 MB de páginas livres commitadas'
           Long = 'Menos VirtualAlloc/VirtualFree e page faults durante streaming: menos micro-stutter (p99/1% low). RAM commitada até 256 MB maior. Regressão: textura/malha com lixo ao carregar (página reaproveitada não é zerada).' }
        @{ Id = 'alias-overlap-limit'; Var = 'LARP_ALIAS_OVERLAP_LIMIT'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 4
           Risk = 'baixo'; Cache = $false; Doc = 'vodka-port-nivel1.md 2'
           Short = 'Alias pool: sobreposição limitada aos bytes comuns (halos na água)'
           Long = 'Tira contornos vermelho/azul/roxo na borda da água e em silhuetas sobre a água. Heaps do alias pool crescem dezenas de MB. Teste na orla/píer de dia e ao pôr do sol.' }
        @{ Id = 'shared-tables'; Var = 'LARP_SHARED_TABLES'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 5
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E4'
           Short = 'Cache de tabelas de descriptors entre command lists'
           Long = 'Bind mais barato na CPU. A versão antiga dava picos de 6-9x; corrigida, mas sem teste no jogo. Use com a flag de diagnóstico cpu-report. Regressão: picos de 20+ ms, textura errada.' }
        @{ Id = 'files-buffered'; Var = 'LARP_FILES_BUFFERED'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 6
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E2'
           Short = 'Arquivos do jogo lidos pelo cache do Windows'
           Long = 'Partida quente pode carregar mais rápido. Na RTX 5070 do #5404 a forma antiga deu menos FPS e mais RAM. Compare loading, p99 e memória.' }
        @{ Id = 'filled-levels'; Var = 'LARP_FILLED_LEVELS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 7
           Risk = 'médio'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md E2'
           Short = 'Textura mostrada a partir do primeiro mip completo (menos preto ao carregar)'
           Long = 'Em vez de preto/zeros enquanto os mips finos chegam, mostra o mip mais grosso completo. Regressão: textura borrada que não firma, flicker de mip.' }
        @{ Id = 'denormals-all'; Var = 'LARP_DENORMALS'; On = 'all'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 8
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'FTZ/DAZ também em todas as threads do jogo (inclui o mixer)'
           Long = 'Mais amplo que denormals-audio (as duas usam LARP_DENORMALS: ligar uma desliga a outra). Regressão: física/animação/IA estranha.' }
        @{ Id = 'xma-mmcss'; Var = 'LARP_XMA_MMCSS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 9
           Risk = 'médio'; Cache = $false; Doc = 'vodka-port-nivel1.md 1'
           Short = 'Decoder XMA registrado no MMCSS como Pro Audio'
           Long = 'Áudio mais firme com CPU saturada. Regressão: stutter de vídeo ou input atrasado em CPU de 8 núcleos (#1970).' }
        @{ Id = 'antilag2'; Var = 'LARP_ANTILAG2'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 10
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D11'
           Short = 'AMD Anti-Lag 2 (menos latência de input; desliga com frame generation)'
           Long = 'Agora o atraso do driver é inserido de fato e recebe o cap do jogo. Esperado: latência menor, FPS igual ou um pouco menor.' }
        @{ Id = 'anisotropy'; Var = 'LARP_ANISOTROPY'; On = '16'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 11
           Risk = 'baixo'; Cache = $true; Doc = 'amd-1.3.0-commits-ab.md D4'
           Short = 'Filtro anisotrópico mínimo 16x'
           Long = 'Chão nítido mais longe em ângulo raso; custo pequeno de GPU.' }
        @{ Id = 'uniform-loads'; Var = 'LARP_UNIFORM_LOADS'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 12
           Risk = 'médio'; Cache = $true; Doc = 'docs\environment-variables.md'
           Short = 'Menos registradores de GPU em programas de compute (AMD)'
           Long = 'Experimental desde a 1.2.x. Pode ganhar GPU time; regressão: artefato em compute ou device removed.' }
        @{ Id = 'priority-boost'; Var = 'LARP_PRIORITY_BOOST'; On = 'keep'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 13
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR04'
           Short = 'Mantém o boost de prioridade do Windows ao acordar threads'
           Long = 'Para CPU ocupada ou mais lenta. Regressão: corte de áudio, stutter.' }
        @{ Id = 'join-wake'; Var = 'LARP_JOIN_WAKE'; On = '1'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 14
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR05'
           Short = 'Acorda as threads de join do título mais cedo'
           Long = 'Menos espera entre jobs do título. Regressão: travamento ou stutter.' }
        @{ Id = 'record-priority'; Var = 'LARP_RECORD_PRIORITY'; On = 'above'; Off = ''; Stable = $false; Group = 'opt-in'; Order = 15
           Risk = 'médio'; Cache = $false; Doc = 'perf-plan\fase-2-scheduling.md PR07'
           Short = 'Threads de gravação de render acima do normal'
           Long = 'Render threads com mais prioridade. Regressão: corte de áudio (visto na perf9).' }

        # ---------------------------------------------------------------- diag
        @{ Id = 'dred'; Var = 'LARP_D3D12_DRED'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = ''
           Short = 'DRED: um crash de placa é descrito no log'
           Long = 'Ligue ao investigar device removed. Custo pequeno.' }
        @{ Id = 'card-times'; Var = 'LARP_CARD_TIMES'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = ''
           Short = 'Tempo da placa por tipo de trabalho no log'
           Long = 'Para comparar GPU time entre combinações.' }
        @{ Id = 'cpu-report'; Var = 'LARP_CPU_REPORT'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'perf-plan\fase-1-fundacao-telemetria.md'
           Short = 'Relatório de CPU por frame no log (bind, barriers, prep)'
           Long = 'Para flags de CPU (shared-tables, prioridades).' }
        @{ Id = 'mem-log'; Var = 'LARP_MEM_LOG'; On = '1'; Off = ''; Stable = $false; Group = 'diag'; Order = 0
           Risk = 'baixo'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D3'
           Short = 'Linha de memória (RAM/VRAM) a cada 10 s no log'
           Long = 'Para flags de memória (arena-keep, reclaim, alias-overlap-limit).' }

        # ---------------------------------------------------------------- proibida
        @{ Id = 'copy-enhanced-barrier'; Var = 'LARP_COPY_ENHANCED_BARRIER'; On = '1'; Off = ''; Stable = $false; Group = 'proibida'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = 'amd-1.3.0-commits-ab.md D10'
           Short = 'Barreira GLOBAL na copy queue'
           Long = 'Trava o device na RX 9070 XT (0x887A0006). Fica desligada no AMD.' }
        @{ Id = 'trainer'; Var = 'LARP_TRAINER'; On = '1'; Off = ''; Stable = $false; Group = 'proibida'; Order = 0
           Risk = 'alto'; Cache = $false; Doc = ''
           Short = 'Trainer (F9)'
           Long = 'Crash no F9 em testes anteriores. Não usar em testes de estabilidade.' }
    )
}
