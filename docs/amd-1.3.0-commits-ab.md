# amd-1.3.0 — commits anteriores ao port VODKA: mudanças, A/B e resultado esperado

Tudo que a linha 1.3.0 tem acima da base `release/amd-v1.3.0` (`5abf5e33`) até o lote VODKA
(`docs/vodka-port-nivel1.md`, que começa em `b0c94ff8`). São 143 commits na `amd-1.3.0` (`5abf5e33..15e897ae`)
e mais 4 que só estão na `amd-1.3.0-dev` (`6ac77f63..4d1f5409`).

## Mapa: onde está o A/B de cada faixa

| Faixa | Commits | O que é | A/B em |
|-------|---------|---------|--------|
| A | `5abf5e33..dfb5a777` (55) | Stack do fork refeito no sync (vindo da 1.2.x); publicado como `v1.3.0-amd-redlarp.1` | seção A (sem A/B novo) |
| B | `fce5514a..6ff1969e` | Fases 0–2 do plano de CPU (PR01–PR15) | `docs/cpu-optimization-ab-plan-1.3.0.md` + `docs/perf-plan/fase-0..2` |
| C | `f98fc58f..eaf617e0` | Fase 3 (3A–3D) e ports Sousa de LOD/CPU | `docs/perf-plan/fase-3-arquitetura-amd.md`, `docs/claude-review-sousa-ports.md` |
| D | `13a8e08d..ce16ab52` | "Fase 4": revisões #3045/#3092, ports Sousa rc.2, picks larpcity, launcher | **seções D1–D12 abaixo** |
| E | `15e897ae..4d1f5409` | Correções de revisão #5402–#5409, picks #5522/#5490 | **seções E1–E6 abaixo** |
| — | `b0c94ff8..` | Port VODKA nível 1 | `docs/vodka-port-nivel1.md` |

**Cache:** quase tudo é **NONE**. Mudam a chave de shader/PSO (primeira partida recompila): `4591e420`/`c08c73b0`
(`LARP_KILLS_GO_ON`), `b7192734` (SSR wave-wide), `399bdd30` (só programas inválidos), `d98568eb` com
`LARP_ANISOTROPY` definido (blobs com nome próprio; sem a variável o cache vale). Na faixa A: `c5725afa`/`c9416152`
(`LARP_UNIFORM_LOADS`), `a3f404f2` (`LARP_RAW_CLAMP`).

**Estado:** faixas A–D estão nas builds publicadas (redlarp.1 só A; redlarp.2/3-rc1 até `ce16ab52`, hoje em
draft). `15e897ae` está na `amd-1.3.0` e na stable (`3865714a`); E2–E6 só na `-dev`. Testes unitários e
`cargo check --workspace --features diagnostics` passaram em cada lote; **E1–E6 e boa parte de D nunca tiveram A/B
no jogo**.

## Como rodar o A/B (vale para todos)

- Mesmo save, mesma rota (volta de carro no centro da cidade, ~2 min), mesmo cap de FPS, 2–3 rodadas alternadas.
- Item com variável: mesma build, mudando **só a variável**. Item sempre ligado: build antes × build depois do
  commit (hash indicado em cada item).
- PresentMon (médio, p95/p99, 1% low) + `play.log` de cada rodada; `LARP_CPU_REPORT=1` quando o item é de CPU.
- `tools/ab-fase2.ps1` já tem os casos da fase 4 (KILLS_GO_ON, barreira da copy queue, Anti-Lag 2, scoped copy
  barriers, over-budget reclaim, detile defer, uniform loads, DRED) e grava o resumo em `logs\ab-resumo.csv`.
- As builds publicadas tinham `LARP_FILES_BUFFERED` **ligado** (ver E2): em A/B entre builds de antes e depois de
  `15e897ae`, fixar `LARP_FILES_BUFFERED=0` nos dois lados.

---

## A. Stack do fork (`5abf5e33..dfb5a777`, já jogado na redlarp.1)

Sem A/B novo: veio da 1.2.x e foi publicado. Referência rápida do que existe e do padrão:

| Tema | Commits principais | Variável / padrão |
|------|--------------------|-------------------|
| Página World no F10 (clima, relógio, spawn, wanted, velocidade) | `44e6de3d..b29c9af7`, `c87ae9aa` | `LARP_WORLD_MENU=1` (off) |
| Uniform loads (#1001, pressão de registradores AMD) | `c5725afa`, `fda556ce`, `c9416152`, `809416b9`, `659987a6` | `LARP_UNIFORM_LOADS=1` (off) |
| Clamp de offset de buffer pulado no AMD (#950) | `a3f404f2`, `622bb631`, `534ba03e` | `LARP_RAW_CLAMP` (por fabricante) |
| Volumes sem cast R9G9B9E5 (#997) | `944d3c90` | `LARP_CAST_VOLUMES=1` restaura |
| Dispatch indireto dividido em 4 (#716) | `e7078e6d..06d8c816` | sempre |
| BCPack SIMD AVX2 (#1881) + SWAR | `ee6cf95b..2a58b07d`, `7d6620a4` | sempre |
| Adaptador e prioridade do processo | `e61c1ccf`, `9fc0d347`, `aa57edca` | `LARP_D3D12_ADAPTER` |
| Dump de memória em exceção não tratada | `6ba3796b` | sempre |
| Painel de performance no log | `89a7b208`, `e78970b7` | `LARP_PERF_LOG` |
| Ajudas de debug (crash do amdxc64, pipeline stats) | `e4b051ea`, `e7c90570`, `c9c80fb1`, `7205195b`, `67090e5e`, `d34d7d88`, `1ab5ead6` | `LARP_TRANSLATE_ONLY`, `LARP_REUSE_DENY`, `LARP_REUSE_LOG`, `LARP_PIPELINE_STATS`, `LARP_UNIFORM_LOADS_ONLY` |
| Ferramentas e docs (sync, package-test) | `c49549af`, `f5389595`, `64c1bb42`, `dfb5a777` e afins | — |

Se algo da faixa A precisar de A/B, a variável da tabela é o A × B (padrão × ligada/desligada).

---

## D. Fase 4 (`13a8e08d..ce16ab52`)

### D1. Detile diferido e textura feita antes (#3045/#3092, revisões) — `LARP_DETILE_DEFER`

**Mudança:** `13a8e08d`, `ba6d237b`, `38a6118e`, `74525d2f`, `97cf0855`, `8dcfc58f`. Detile de textura carregada
vai para uma thread própria (`3c97d171`, faixa C). As revisões: detile perdido em panic não deixa leitor esperando
para sempre; publicação só se o registro ainda vive; orçamento de snapshot = 1/8 da RAM livre/commit livre, sem
piso (0 = detile no thread que coloca, como antes); fila do maker limitada a 256 e sem duplicata; contagem certa.
`LARP_DETILE_DEFER=0` volta ao detile no thread que coloca.

**A/B:** A = `LARP_DETILE_DEFER=0` · B = padrão (on). Rota de carro rápido e um fast-travel/loading.
**Esperado:** B com menos picos de frametime ao carregar texturas (p99/1% low melhores), mesma imagem.
**Regressão:** textura preta/lixo por um instante, travada em loading, RAM/pagefile subindo → `=0`.

### D2. Barreiras de cópia com escopo — `LARP_SCOPED_COPY_BARRIER` (on)

**Mudança:** `1f031f2f`. Cópias só de buffer esperam só os estágios que usam buffer, não `SYNC_ALL` (render target,
depth e resolve deixam de ser drenados). Cópia com textura mantém `SYNC_ALL`.
**A/B:** A = `LARP_SCOPED_COPY_BARRIER=0` · B = padrão. Cena pesada (cidade à noite).
**Esperado:** GPU time um pouco menor e p99 melhor em B; imagem igual.
**Regressão:** flicker/corrupção em objetos atualizados por cópia, device hung → `=0`.

### D3. Memória da placa: pools D3D12MA, residency e reclaim

**Mudança:**
- `665e31df`: bloco do pool de texturas adaptativo (`LARP_TEX_BLOCK_MB`: 32 MB com orçamento ≤ 8 GiB, 64 acima),
  alias pool com residency HIGH (via `LARP_RESIDENCY_PRIORITY`), `LARP_MEM_LOG=1` imprime memória a cada 10 s.
- `c841c5db` + `d5742f26`: `LARP_OVERBUDGET_RECLAIM` (on) libera mips ociosos, heaps vazios, scratch, snapshots e
  os caches de reset do upscaler quando o uso passa do orçamento DXGI.

**A/B:** com `LARP_MEM_LOG=1` nos dois: (1) A = `LARP_OVERBUDGET_RECLAIM=0` · B = padrão, em sessão longa com
textura no máximo (forçar pressão com resolução/RT alto); (2) A = `LARP_TEX_BLOCK_MB=64` · B = padrão (na 16 GB o
padrão já é 64: só faz diferença testando `32`).
**Esperado:** (1) B fica abaixo do orçamento com menos stutter de paginação; nada muda se nunca passa do
orçamento. (2) blocos menores = menos VRAM ociosa, talvez mais alocações.
**Regressão:** pop-in/hitch quando o reclaim dispara (linha de reclaim no log coincidindo com o pico).

### D4. LOD de sampler e filtro

**Mudança:**
- `1b28373c` (sempre): o bias secundário do sampler do console (onde o título põe o bias do upscaler) chega ao
  host. Antes, com qualquer upscaler, texturas eram amostradas 1–2 níveis mais grossas.
- `57e3a7ee`: `LARP_MIP_BIAS=auto/auto-soft` (opt-in, faixa C) só soma o que falta ao bias do título (antes
  somava duas vezes).
- `d98568eb`: `LARP_ANISOTROPY=<2..16>` (off) piso de filtro anisotrópico.

**A/B:** (1) build `1b28373c`^ × build `1b28373c` com FSR/DLSS em modo Performance: prints no chão/asfalto/placas
à distância. (2) A = sem variável · B = `LARP_ANISOTROPY=16`, chão em ângulo raso.
**Esperado:** (1) texturas mais nítidas com upscaler; FPS igual ou levemente menor. (2) chão nítido mais longe,
custo pequeno de GPU.
**Regressão:** shimmering/moiré em grades e folhagem com upscaler (bias negativo demais).

### D5. Draws que derrubam o driver AMD — `LARP_AMD_LEAVE_OUT` (on em AMD)

**Mudança:** `3f1dda8f`, `9a4e2906` (do jaxe). Pula dois programas de mesh em cujo `DispatchMesh` o driver das
RX 9000 perde o device (loja de armas, zoom de festa, hospital). O draw do mergulho só é pulado com
`LARP_HEAP_FIRST_LANE=0` ou se listado. `off` desliga; lista de hashes substitui.
**A/B:** A = `LARP_AMD_LEAVE_OUT=off` · B = padrão, nos lugares citados (com DRED: `LARP_D3D12_DRED=1`).
**Esperado:** A pode dar 0x887A0006/0x887A0005; B não. Algum efeito pequeno ausente nesses pontos.
**Regressão:** elemento visível faltando no dia a dia → informar o hash do `play.log`.

### D6. CPU: ports Sousa rc.2 e caminhos rápidos (sempre ligados)

**Mudança:** `feed5a11` (finals sem alocação), `f677100a` (lookups `OnceLock`/`RwLock` em resource),
`b384d133` (mips com fast paths atômicos), `e445cfc1` (cache de 1 slot do contexto DLSS/FSR, drop antes de
realocar, barreiras de FG na pilha), `b9f20d90` (DLSS com auto-exposure serve dispatch com exposure: sem
recriar), `2d6daf4e` (scratch de tabelas, poda do write-watch, limites de pool), `90ce555f` (`prev_made` sem
lock), `c2bfeeb3`, `8f745ff1` (pools de scratch/draw-state limitados), `2c9b4a4d`/`206e5633` (DRAW_FAST do jaxe:
`List7` guardado, set por thread), `a5091e9f` (chunk de scratch intermediário), `895bfa35`, `f110fc0a`.

**A/B:** build `895bfa35` × build `ce16ab52` (com `LARP_FILES_BUFFERED=0`; o intervalo também traz D7–D12), `LARP_CPU_REPORT=1`, cidade à noite.
**Esperado:** menos ms de CPU por frame no render thread (prep/draw/bind), p99 melhor em cena com muitos draws;
mudar upscaler/resolução no F10 sem pico de VRAM dobrado nem ~1 s de stall.
**Regressão:** crash ou device removed novo, objeto com textura errada, travada ao trocar de upscaler.

### D7. Correções pontuais (sempre ligadas)

| Commit | O que corrige | Onde olhar |
|--------|---------------|------------|
| `3471f7c7` (#5145) | Slots de descriptor devolvidos ainda apontavam para o recurso velho | texturas trocadas/piscando após streaming |
| `3eb820ad` (#4726) | Snapshot de spans segurava cópias removidas (memória) | RAM em sessão longa |
| `95b94311` (#4912) | XMA: overlap entre contextos em 16 bits cortava picos → clique a cada costura | estalos em voz/música alta |
| `ec39b81b` (#3292) | DirectStorage: falha ao abrir drena a fila e desliga escrita | travada em loading com arquivo faltando |
| `399bdd30` (#4293) | Tradutor recusa código escalar ≥ 128 em vez de panic | crash na compilação de shader |
| `b1090fc2`, `2500767f` | Workers de pipeline e estado do shader se recuperam de panic | crash raro durante compilação |
| `da3e9fd5` | Contadores de RT só com `LARP_RT_COUNTS=1` | custo de CPU com RT ligado |

**A/B:** build antes × depois; esperado = sintoma da coluna some, sem mudança de FPS (exceto `da3e9fd5`: CPU um
pouco menor com RT).

### D8. Kill que mantém o quad — `LARP_KILLS_GO_ON` (padrão `all` no AMD/Windows) — **muda o cache**

**Mudança:** `c08c73b0`, `df47ab32`, `4591e420` (#3027). Pixel shaders de alpha-test continuam até o fim depois
do discard, então os vizinhos do quad mantêm derivadas. Sem isso, a folhagem contra o céu tinha contornos em
degrau na RX 9070 XT. `0` volta à forma anterior.
**A/B:** A = `LARP_KILLS_GO_ON=0` · B = padrão (cada um recompila na primeira vez). Árvores/arbustos contra o céu.
**Esperado:** B sem contorno em degrau na folhagem; custo de GPU pequeno (pixels descartados vão até o fim).
**Regressão:** device removed em algum shader → `=0` e reportar o hash.

### D9. SSR wave-wide (`b7192734`) — **muda o cache**

**Mudança:** pré-passes de raio do SSR em modo wave-wide; leituras LDS ociosas em mais 4 programas (frontier).
**A/B:** build antes × depois; reflexos em poça/vidro/carro molhado.
**Esperado:** reflexos iguais, GPU time do SSR menor. **Regressão:** ruído ou blocos no reflexo.

### D10. Cópias e copy queue

**Mudança:** `32bcb87a..3e5d23e6`: `copy_into_block` com barreira `COPY_SOURCE` para readback de textura,
layout exato por subresource, `CopyAfter` no caminho sem bracket, falha fechada em subresource inválido.
`5e6ff178` (#2593): no AMD, a copy queue não usa a barreira GLOBAL `COPY_DEST` numa lista só (travava o device,
0x887A0006); `LARP_COPY_ENHANCED_BARRIER=1` volta.
**A/B:** A = `LARP_COPY_ENHANCED_BARRIER=1` · B = padrão (off no AMD). Rota com muito streaming, 15+ min.
**Esperado:** A pode dar device hung; B estável, frametime igual.
**Regressão:** em B, stutter de upload (listas separadas) — comparar p99.

### D11. Anti-Lag 2 funcionando (`6bbe1400`)

**Mudança:** o atraso do Anti-Lag 2 só é inserido com `UpdateAntiLagState(nullptr)` a cada tick, e o max FPS
agora é o cap do título. Antes o delay nunca era inserido.
**Log:** a linha do Anti-Lag 2 mostra o cap passado ao driver.
**A/B:** A = `LARP_ANTILAG2=0` · B = `LARP_ANTILAG2=1`, sem frame generation, cap 60. Medir latência
(PresentMon "Click To Photon"/"All Input to Photon" ou sensação no mouse).
**Esperado:** B com latência menor e FPS igual ou levemente menor. **Regressão:** frametime instável com B.

### D12. Nuvens volumétricas (#3845) e DoF no F10

**Mudança:** `bff9af5c`, `ddb14f91`, `a04836e7`: texturas 3D grossas voltam ao layout do addrlib (cada slab com a
cadeia inteira de mips); quebrado desde a v1.2.1, afetava as nuvens. `02ee86bd` (#4784): opção Depth of Field
em F10 → Picture (on por padrão).
**A/B:** (1) build antes × depois: céu com nuvens, dia e pôr do sol. (2) F10 DoF on × off em cutscene/mira.
**Esperado:** (1) nuvens corretas (sem bandas/blocos repetidos). (2) off tira o desfoque, GPU time um pouco menor.

### Sem A/B (ferramentas e pacote)

`eba3f90e`, `7fc45d9f` (`ab-fase2.ps1`), `a1e38048`, `7e67c1fe`, `ce16ab52` (launcher `redlarp.cmd`,
`package-test.sh`, RELEASE-NOTES), `77517a71` (doc).

---

## E. Correções de revisão e picks (`15e897ae..4d1f5409`)

| # | Commit | O que muda | Variável | Padrão |
|---|--------|------------|----------|--------|
| E1 | `15e897ae` | Hudless do FG, `pieces::acquire_room`, `poolheap::gone` | — | sempre |
| E2 | `15e897ae` | `LARP_FILES_BUFFERED` e `LARP_FILLED_LEVELS` passam a opt-in | as duas | off (antes on) |
| E3 | `6ac77f63` | `tables_done` com lock por lista (#5408) | só age com `LARP_GPU_TIMING=1` | sempre |
| E4 | `b8738455` | Correções do cache de tabelas compartilhadas (#5402) | `LARP_SHARED_TABLES` | off |
| E5 | `d9bb34d7` | Typed buffer views até 4 KiB além do fim (#5522) | — | sempre |
| E6 | `4d1f5409` | XAsync guarda fila e callback antes de publicar o status (#5490) | — | sempre |

Validação: larp-gpu 572 → 575 ok, larp-hle 330 → 332 ok, workspace check com e sem diagnostics limpo.

### E1. Hudless, `pieces` e `poolheap`

**Mudança:** (a) um draw que não é um triângulo marcava o pipeline como "não é o composite da interface" para
sempre e o FG perdia a cor sem HUD; agora os hashes são comparados uma vez por pipeline, só em draws de um
triângulo. (b) Duas threads sem espaço criavam dois buffers de 256 MiB e um nunca era liberado; agora uma por vez,
com nova busca depois do lock. (c) Membro do alias pool cujo pool foi trocado/cortado não era removido.
**Log:** com FG, `frame generation: the colour without the interface is copied in front of the title's
interface composite (first time)`.
**A/B:** build `ce16ab52` × `15e897ae`. FG ligado: cutscene/menu e volta; HUD em giro rápido de câmera. Sessão de
30+ min por várias áreas olhando a VRAM no fim.
**Esperado:** HUD sem fantasma com FG mesmo depois de cutscenes; VRAM estável em sessão longa. FPS igual.
**Regressão:** HUD sumindo ou cor errada com FG; artefato em render target após loading.

### E2. `LARP_FILES_BUFFERED` e `LARP_FILLED_LEVELS` opt-in

**Mudança:** `LARP_FILES_BUFFERED` (antes on, com `SEQUENTIAL_SCAN`) agora off; com `1`/`on`/`true` só tira o
`NO_BUFFERING`, sem read-ahead. A/B do lixonik na forma antiga (RTX 5070, #5404): 25,5 × 27,1 FPS, +0,9 ms de
preparo, +138 MB. `LARP_FILLED_LEVELS` (texturas mostradas a partir do primeiro mip completo) também off.
**Log:** `files: the title's opens for reading keep FILE_FLAG_NO_BUFFERING (LARP_FILES_BUFFERED=0)`;
`textures: views start at the first level whose bytes are there (LARP_FILLED_LEVELS)` com `on=...`.
**A/B:** (1) A = sem variável · B = `LARP_FILES_BUFFERED=1`, partida fria e quente: tempo de loading, p99,
memória commitada. (2) A = sem variável · B = `LARP_FILLED_LEVELS=1`, carro rápido, texturas pretas ao surgir.
**Esperado:** (1) B pode carregar mais rápido na partida quente; se FPS/p99 piorarem como no #5404, fica off.
(2) B com menos textura preta momentânea, talvez blur momentâneo.
**Regressão:** (1) stutter de streaming, RAM maior. (2) textura borrada que não firma, flicker de mip.

### E3. `tables_done` com lock (#5408)

**Mudança:** com `LARP_GPU_TIMING=1`, `tables_done` roda em cada thread que submete e uma lista fechada pode ir a
duas filas: duas threads escreviam o estado sem lock. Agora `UnsafeCell` + `Mutex` só de `tables_done`.
**A/B:** padrão: build anterior × atual, frametime igual. Caso: `LARP_GPU_TIMING=1` 10+ min em `15e897ae` × atual.
**Esperado:** padrão: nada muda. Com `GPU_TIMING`: sem crash aleatório. **Regressão:** nenhuma esperada.

### E4. `LARP_SHARED_TABLES` (#5402)

**Mudança:** picos de 6–9x medidos pelo lixonik (bind max 38 ms, barrier groups max 28 ms) com `=1`. Corrigido:
view usada só por acerto de cache não marcava uso (varrida em 4 frames → todas as tabelas movidas); read guard
segurado no corpo inteiro; tabelas com nulo dentro do heap não são mais compartilhadas. Continua off.
**Log:** `perf: inter-list shared persistent table cache (LARP_SHARED_TABLES)` com `on=true`.
**A/B:** A = sem variável · B = `LARP_SHARED_TABLES=1`, `LARP_CPU_REPORT=1` nos dois, cidade à noite.
**Esperado:** B sem os picos (max de bind/barrier na ordem de A), bind médio menor; ganho pode ser menor que o do
PR original. **Regressão:** picos de 20+ ms, textura errada/faltando → off.

### E5. Typed buffer views além do fim (#5522)

**Mudança:** o `CS_GenerateRayCoords` da névoa escreve 80 entradas além de uma view R32 de 7200 elementos em céu
aberto; no host isso era descartado e lido como zero → blocos nunca reconstruídos, névoa/nuvens de dois frames
antes: **quadrados no céu ao girar a câmera**. Views SRV/UAV de typed buffer vão 4 KiB além do fim.
**A/B:** build `b8738455` × `d9bb34d7`. Céu aberto com nuvens/névoa, girar a câmera rápido parado.
**Esperado:** A com blocos quadrados no céu durante o giro; B contínuo. FPS igual.
**Regressão:** artefato novo em compute (improvável: só deixa de descartar).

### E6. XAsync (#5490)

**Mudança:** `complete_call` relia o bloco depois de publicar o status; o título já podia ter liberado o bloco e
fechado a fila (use-after-free). Fila e rotina agora são resolvidas antes de publicar.
**A/B:** build `d9bb34d7` × `4d1f5409`: salvar várias vezes, carregar save, ir ao menu e voltar.
**Esperado:** nada visível; menos crash raro em save/load/menu (access violation em `xasync`).
**Regressão:** jogo parado em "salvando" (callback não chega) → `play.log`.

---

## Testar pelo `redlarp.cmd`

- **[1] Estável:** a base (`LARP_FRAME_SPIN_US=0`, `LARP_DENORMALS=keep`; o resto no padrão da build).
- **[C] Minha combinação:** lista todas as flags de `bin\redlarp-flags.psd1` com descrição, risco, se recompila
  shaders e a seção deste markdown (`i <n>`). `p` liga a próxima sugerida; Enter joga. Ao fechar, o resumo de
  frametime e a sua resposta (ok / problema / crash) vão para `logs\combo-historico.csv`; com uma só flag pendente
  ligada, o launcher pergunta se ela é aprovada (entra na combinação) ou reprovada (sai). `e` exporta
  `logs\redlarp-combo-<data>.txt`, que vira o perfil Recomendado da próxima build.
- **[T] Teste A/B:** escolhe uma flag e roda A (sem) e B (com) alternados, depois mostra a média de cada lado.
- Itens sem variável (sempre ligados) só se comparam entre builds.

## Ordem sugerida de teste

1. Regressão geral da `-dev` sem variáveis (E1, E3, E6, D6, D7): rota + save/load + cutscene + 30 min.
2. Efeitos visíveis e rápidos: E5 e D12 (céu), D8 (folhagem), D4 (nitidez com upscaler).
3. Switches ligados por padrão contra o desligado: D1, D2, D3 (reclaim), D5, D10 — confirmar que o padrão ganha.
4. Opt-in: E2, E4, D11, `LARP_ANISOTROPY`. Só virar padrão o que ganhar sem regressão.
