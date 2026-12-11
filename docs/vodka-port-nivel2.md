# Port VODKA — nível 2 (amd-1.3.0-dev)

Os itens de ganho de CPU no mundo aberto. Todos são **Cache: NONE**: nenhum mexe em `larp-shader/`, `shaders/`
nem `shader_cache.rs`.

| Item | Estado |
|------|--------|
| Detile multi-thread (larpcity #3635) | **Portado** (commit abaixo) |
| Heapfeed com 8 shards (larpcity #3859) | Parado: revisores bloquearam (ver abaixo) |
| `watch.rs` com 64 vias + `LARP_DIRTY_4K` (só na vodka) | Parado: precisa de medição antes |
| Cache de SRV `byte_views` (só na vodka) | Parado: o port como está perde barreiras |

## 1. Detile multi-thread (#3635) — portado

**Commit:** `perf(formats/texture): split large detiles into row bands on up to four threads (#3635)`, o diff
squashado do PR aberto (byburak3525, head `a3f4ac07`, aprovado por lixonik).

**Mudança:** um detile de 16 MiB ou mais (mip 0 de 4K em BC7/RGBA8, mips 3D grandes) é dividido em faixas
disjuntas de linhas de macro-tile. Quem chama faz uma faixa, e helpers fazem as outras. Os helpers vêm de um
orçamento de 3 para o processo todo, então detiles simultâneos (thread de texturas, drains, readback de mips,
cópia do XG) somam no máximo 3 threads extras. Detiles menores e o `tile` continuam numa thread só. Não tem
variável de ambiente.

**Validação:** `cargo test -p larp-formats --lib` (67 ok). O resultado é byte-idêntico (testes de ida e volta 2D,
3D e simultâneos).

**Medição dos revisores (só o kernel, `detile_bench`):** 5950X -25..-38% nos casos de 16 MiB, 5800X -36..-38%,
casos pequenos iguais. Ninguém mediu p95/p99 no jogo. No 5950X + RTX 5080 não houve ganho visível no frametime.

**A/B:** A = build anterior (`4073db6a`) · B = build com o commit. Rota de streaming pesado: carro rápido pela
cidade, entrada em área nova e teleporte (muitas texturas 4K de uma vez). 3 rodadas de cada, PresentMon.

**Esperado:** menos hitch quando um lote de texturas chega: p99 e 1% low melhores nos picos de streaming, e
textura nítida aparecendo um pouco antes. FPS médio igual (o ganho só aparece quando o detile está no caminho
crítico). No 9800X3D (8 núcleos) o custo de 3 threads extras é pequeno.
**Regressão:** CPU já saturada → os helpers competem com as threads do título (p99 pior em cena densa). Não há
kill switch: nesse caso, reverter o commit.

## 2. Heapfeed com 8 shards (#3859) — parado

PR com CHANGES_REQUESTED. Os motivos dos revisores (vanya890, jfm1894):
- `writers_done()` espera sem limite: uma thread do título preemptada no meio segura a submissão.
- Na medição do próprio autor, o caminho novo removeu o device (device removed) uma vez num fechamento, e o caminho
  de rollback (`LARP_OPT_FEED_UNLOCKED=0`) deu page fault em 2 de 4 execuções. A causa não foi explicada.
- Depende do #1309, que ainda está aberto.

Um port com device removal sem explicação não deve entrar no branch dev. Reavaliar quando o PR resolver isso.

## 3. `watch.rs` com 64 vias — parado até medir

O nosso `watch.rs` ainda usa um único `static JOURNAL: RwLock<Journal>`. A versão da vodka reescreve o arquivo
(+2140/-1063 linhas, com a numeração das consultas dividida por faixa de endereço). É código de correção:
um erro ali deixa cópia velha de memória do título (textura ou buffer desatualizado).

Já temos a medição pronta numa build `--features diagnostics`, na linha debug
`the refreshes spread over threads per frame: ... waits for the guards' lock X ms (N of 0.1 ms or more), for
the write-watch journal's Y ms (M), all threads`.

**Próximo passo:** uma volta na cidade com a build diagnostics. Se `Y` ficar perto de 0 (menos de ~0,2 ms por
frame), o port não compensa. Se for alto, vale portar a divisão por faixa.

## 4. Cache de SRV `byte_views` — parado

Na vodka, `view_entry` guarda o slot por (heap, palavras do record, tipo) dentro da lista e, quando encontra
no cache, pula o `readable()`. No nosso código o `readable()` também faz a transição de estado da textura a cada
uso (`list.uses(..., SHADER_READ)`). Para profundidade e alias, o próprio comentário diz que é "asked at every use",
porque um draw no meio pode escrever nela. Ele também declara escrita de UAV a cada uso. Com o cache, um SRV lido
depois de um draw que escreveu na mesma textura fica sem barreira: corrupção visual ou device removed.

Um port seguro precisaria invalidar o cache quando a lista escreve uma textura, ou limitar o cache a buffers que
nunca são escritos pela GPU. Fazer só se uma build diagnostics mostrar `ByteViews` alto por frame.
