# Port VODKA — nível 1 (amd-1.3.0-dev)

Ports da fork [skuza-oss/vodka](https://github.com/skuza-oss/vodka) (v0.5.4, 901ec6ca) e do PR larpcity #3746.
A vodka tem histórico próprio (squash), então tudo foi adaptado à mão ao nosso código. Nenhum item mexe em
`larp-shader/`, `shaders/` ou `shader_cache.rs`: **Cache: NONE** em todos (o cache de shaders e de PSOs não é
invalidado).

| # | Commit | O que muda | Variável | Padrão |
|---|--------|------------|----------|--------|
| 0 | `b0c94ff8` | Espera de frame: spin no fim | `LARP_FRAME_SPIN_US` | `1500` (ligado) |
| 1 | `b6f2cfc1` | FTZ/DAZ em threads de áudio/título; MMCSS no XMA | `LARP_DENORMALS`, `LARP_XMA_MMCSS` | `audio`, off |
| 2 | `458b7fdf` | Alias pool: overlap limitado aos bytes comuns | `LARP_ALIAS_OVERLAP_LIMIT` | off |
| 3 | `f2d16a69` | Fallback quando o D3D12 recusa um shader-replace | — | sempre ligado |
| 4 | `d5871756` | Pager: backoff nas recusas de orçamento (#3746) | — | sempre ligado |
| 5 | `46711036` | Arena de streaming mantém páginas livres commitadas | `LARP_ARENA_KEEP` | `0` (off) |

Validação feita: `cargo test -p larp-gpu --lib` (583 ok), `cargo test -p larp-hle --lib` (334 ok),
`cargo check --workspace --features diagnostics` limpo; testes também com `LARP_ARENA_KEEP=64` e
`LARP_DENORMALS=all`. **Nada foi testado no jogo ainda.**

## Como rodar o A/B (vale para todos)

- Mesma build, mesmo save, mesma rota (ex.: volta de carro no centro da cidade, ~2 min), mesmo cap de FPS.
- Rodar **A** e **B** alternados, 2–3 vezes cada, mudando **só a variável do item**.
- Medir com PresentMon (frametime médio, p95/p99, 1% low) e guardar o `play.log` de cada rodada.
- Antes de comparar, conferir no `play.log` a linha de log do item (abaixo): ela confirma que a variável pegou.

---

## 0. Spin no fim da espera de frame (`LARP_FRAME_SPIN_US`)

**Mudança:** `frame.rs::wait` dorme até 1,5 ms antes do tick e faz spin no resto, em vez de dormir tudo
(o `sleep` do Windows passa do ponto em 0,5–1,5 ms).

**A/B:** A = `LARP_FRAME_SPIN_US=0` · B = sem variável (1500). Com cap de 60 (ou 40/30).

**Esperado:** frametime mais reto com cap: p99 e desvio do frametime menores, menos “dentes” no gráfico do
PresentMon. FPS médio igual. Custo: até 1,5 ms de um núcleo por frame (uso de CPU um pouco maior).
**Regressão:** CPU no limite (frametime pior em cena pesada) → testar `LARP_FRAME_SPIN_US=500`.

## 1. Denormais (FTZ/DAZ) e MMCSS no áudio

**Mudança:** `placement::flush_denormals` liga os bits FTZ+DAZ (`0x8040`) do MXCSR. Float subnormal custa
uma microcode assist em x86, e áudio que cai para silêncio gera sequências deles.
- `LARP_DENORMALS=audio` (padrão): só a thread `larp XMA decoder`.
- `LARP_DENORMALS=all`: também toda thread que roda código do título (`title_thread()` e as threads que o
  título cria via `CreateThread`, que começam num wrapper), incluindo o mixer do título.
- `LARP_DENORMALS=keep`: nenhuma thread muda (comportamento antigo).
- `LARP_XMA_MMCSS=1`: registra o decoder XMA no MMCSS como "Pro Audio". É opt-in, porque o padrão do decoder
  é o nível dos helpers de propósito (#1970: em CPU de 8 núcleos, decoder alto demais causou starvation).

**Log:** `float mode: denormals flushed to zero on ...` e `XMA decoder: thread (... mmcss=...)`
(com MMCSS: `registered with MMCSS as Pro Audio`).

**A/B:**
1. A = `LARP_DENORMALS=keep` · B = padrão (`audio`).
2. A = padrão · B = `LARP_DENORMALS=all`.
3. A = padrão · B = `LARP_XMA_MMCSS=1`.
Lugares com muita voz e fade (trânsito, rádio no carro, cutscene), fone de ouvido para estalos.

**Esperado:** em (1) e (2), menos estalos/crackling em cena carregada e uso de CPU igual ou menor. Diferença de
FPS pequena ou nenhuma. Em (3), áudio mais firme com CPU saturada.
**Regressão:** em (2), qualquer coisa estranha de física/animação/IA (o título passa a zerar denormais;
improvável, mas é a mudança mais ampla). Em (3), stutter de vídeo ou input atrasado com CPU cheia (decoder
roubando tempo) → manter off.

## 2. Alias pool: overlap limitado (`LARP_ALIAS_OVERLAP_LIMIT`)

**Mudança:** dois membros do alias pool que dividem uma página de 64 KiB do console podiam se sobrepor em
qualquer lugar no host. Muitas vezes eles dividem só parte da página, e o título relê o que deixou no resto.
Com `=1`, cada par só se sobrepõe no host até os bytes que tem em comum no console (escalado ao tamanho do
host). A sobreposição maior sobrescrevia esses bytes: contornos vermelho/azul/roxo na borda da água e em
silhuetas sobre a água (issue #215 da vodka).

**Log:** `alias pool: host overlap limited to the title's common bytes (... on=true)`. O tamanho dos heaps
do pool aparece na linha `alias pool` do report (só com `--features diagnostics` / nível debug).

**A/B:** A = sem variável · B = `LARP_ALIAS_OVERLAP_LIMIT=1`. Orla/píer/lago de dia e ao pôr do sol, câmera
baixa olhando personagens e carros contra a água. Prints na mesma posição.

**Esperado:** se o bug aparece em A, some em B. Os heaps do alias pool crescem um pouco (dezenas de MB de VRAM,
no máximo). FPS igual.
**Regressão:** VRAM mais alta perto do limite em placa < 10 GiB; algum outro artefato novo em render target
(não deveria: só diminui overlap). Se o bug não aparece em A nesta GPU, o item não muda nada visível para nós.

## 3. Fallback de shader-replace recusado (sempre ligado)

**Mudança:** quando o D3D12 recusa a root signature ou a PSO de um pipeline que usa um arquivo de
`shader-replace/` (ex.: pack de outra fork copiado para a pasta, `E_INVALIDARG`), o pipeline é feito de novo
uma vez com a tradução original no lugar da substituição. Perde o visual da substituição, não os draws
(antes: mundo 3D preto ou faltando pedaços).

**Log:** `host pipeline: refused with a shader replacement, made again with the translation in its place`
(ou `host root signature: ...` / `host mesh pipeline: ...`).

**A/B:** não há variável. Teste de regressão: com a pasta `shader-replace/` normal, o jogo deve ficar idêntico
e essa linha **não** deve aparecer no log. Teste do caso: copiar um replace de outra fork que se sabe
incompatível → antes, tela/mundo preto; agora, imagem normal e a linha no log.

**Esperado:** nenhuma mudança no uso normal. Só age quando há recusa.

## 4. Pager: backoff nas recusas (#3746)

**Mudança:** PR aprovado da larpcity (shreezzz), aplicado igual. Depois de 16 recusas seguidas sem nada
liberado, o `alloc_map` estaciona a thread de streaming por no máximo 1 ms e acorda antes se um `free_map`
compatível liberar orçamento ou slots, em vez de girar no lock do pager.

**A/B:** sem variável; comparar com a build anterior (`b0c94ff8`). Só age com o orçamento de streaming
saturado: placa < 10 GiB (pool automático reduzido) ou `--stream-budget` baixo. Na RX 9070 XT (16 GB), forçar
com um `--stream-budget` baixo para ver o efeito.

**Esperado (medição do PR, RTX 3070 8 GB):** recusas 41,9 M/min → ~71; CPU do larp.exe 71% → 60%; p95 do
frametime 66,7 → 56,9 ms. Na 16 GB sem budget forçado: nada muda.
**Regressão:** pop-in de textura mais lento com o orçamento saturado (a thread espera até 1 ms por tentativa).

## 5. Arena de streaming mantém páginas commitadas (`LARP_ARENA_KEEP`)

**Mudança:** todo bloco devolvido era decommitado e todo bloco entregue era commitado de novo
(`VirtualFree`/`VirtualAlloc` + page faults de zeragem). `LARP_ARENA_KEEP=<MB>` deixa até esse tanto de
páginas livres commitadas; uma entrega toda sobre páginas guardadas pula o commit.
Atenção: a página reaproveitada volta com os bytes antigos (não zerada). A vodka usa 256 por padrão; aqui é
opt-in até o A/B.

**Log:** `streamed memory: up to N MB of the arena's free pages stay committed (LARP_ARENA_KEEP)`. Na linha
debug do pager: `hand-outs on kept pages a frame` e `MB kept`, ao lado de `commits`/`decommits` e `ms in them`.

**A/B:** A = sem variável · B = `LARP_ARENA_KEEP=256`. Rota de carro rápido pela cidade (muito streaming).

**Esperado:** menos commits/decommits e menos ms neles por frame; menos micro-stutter durante streaming
(p99/1% low melhores); RAM commitada do processo até 256 MB maior.
**Regressão:** textura/malha com lixo ou flicker logo ao carregar (o título esperava página zerada) → manter
off. Mais pressão de RAM/pagefile em PC de 16 GB.

---

## Ordem sugerida de teste

1. Item 3 (regressão rápida: log limpo, jogo igual) e item 4 (nada muda na 16 GB sem budget forçado).
2. Item 0 e item 1 (`keep` × `audio`), que já estão ligados por padrão.
3. Itens opt-in: 1 (`all`, MMCSS), 2 e 5. Só virar padrão o que ganhar no A/B sem regressão.
