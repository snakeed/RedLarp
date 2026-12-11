# Revisão Técnica — Ports de LOD de Texturas e Otimizações de CPU (`SousaTrashBin/larp` -> `amd-1.3.0`)

Documento estruturado para revisão no Claude, cobrindo todas as etapas commitadas na branch `amd-1.3.0` a partir do fork `SousaTrashBin/larp` (`v1.2.4-amd-full` e `amd-perf-visual-test`), incluindo decisões de merge com a stack Phase 1–3 (`PR01`–`PR15`, `3A`–`3D`), impacto de cache de shaders (`AGENTS.md`) e itens deliberadamente não portados.

---

## 1. Resumo dos Commits (em ordem de aplicação sobre `49c6fe76`)

| Etapa | Commit Local | Origem (`SousaTrashBin/larp`) | Cache Shader | Escopo / Objetivo |
|---|---|---|---|---|
| **1a** | `f72a0cf7` | `8fa996aa` + `b05d0d57` | `Cache: NONE` | Manter última textura completa quando upload de mip falha + iniciar SRVs no primeiro nível com bytes (`LARP_FILLED_LEVELS`; desligado por padrão desde 2026-12-11, `=1` liga). |
| **1b** | `92966303` | `5e7772e1` + `556806a8` + `03a8becf` (`manifest.rs`) | `Cache: NONE` | `LARP_MIP_BIAS` (`auto` / `auto-soft` / `<offset>`) nos samplers do console sob DLSS/FSR, mantendo identidade do warm manifest inalterada. |
| **2** | `2e3e7838` | `9378635d` (adaptado sem `f16_vals`) | `Cache: FULL` | `image_get_lod` (op 81) sem leitura de VGPR de slice inexistente + `Lower::src_bits` (bitwise `abs`/`neg` em `v_mov_b32`/`v_cndmask_b32`) + `v_cvt_rpi_i32_f32` exato (`floor` + `frac >= 0.5`). |
| **3a** | `3c97d171` | `0cc00352` + `906f87b2` | `Cache: NONE` | Tira detile de texturas carregadas da thread de placement (`larp-detile`, orçamento 256 MiB) + cria `HostTexture` de mips em thread única (`larp-mips-textures`) antes do drain. |
| **3b** | `ad3b34c8` | `c61f2bcd` (PR #4434, adaptado) | `Cache: NONE` | Evita que dois workers de pipeline compilem o mesmo shader novo simultaneamente (`Queue::pop_graphics`, janela `GRAPHICS_SCAN = 256`). |
| **4** | `8f1d5e70` | `061c3a6b` + `a01c4557` + `38e999f9` + `b6d7705e` | `Cache: NONE` | Batch de GPU-owned copy holds (`OwnedBatch` / `Picks::update` preservando Phase 3C), `Memo::find_ref` / `fed_held` / `decode_carried` (preservando Phase 3B), stack `user_data` / `HOST_SIGNATURES` (preservando Phase 3A), e skip de `SlotTable` não usados / `Taken::is_texture`. |
| **5a** | `50b56873` | `a6a2be22` (`fillclose.rs`, `hudless.rs`) + `f89e1072` (`poolheap.rs`, `pieces.rs`) | `Cache: NONE` | `fillclose` em lote, `hudless` lock-free, `poolheap::pack_members` O(N²), e `pieces::FreeRuns` indexado por classe de tamanho. |
| **5b** | `eaf617e0` | `a6a2be22` (`list.rs`, `barriers.rs`) + `f89e1072` (`sparse.rs`) | `Cache: NONE` | Remoção de `Mutex` em `List::state`/`uploads` + `WAITED` `RwLock` (preservando Phase 3D), `Read::dedup_kept()` + `Read::last_tex`, e batching de unmaps de 500 ms + `coalesce_runs` em `sparse.rs`. |

---

## 2. Pontos Críticos para Revisão no Claude

### 2.1. Preservação da Stack Phase 1–3 (`PR01`–`PR15`, `3A`–`3D`)
- **Phase 3A (`f98fc58f` / `72f99022` — `hoist_user_data`):** Preservado em `draw.rs` ao portar `38e999f9`; o fast path de stack `[0u32; 64]` para `stage.user_data` em `bind` convive com o hoisting da 3A.
- **Phase 3B (`6cb4da06` / `88bbab16` — `LARP_SHARED_TABLES` / `SharedTableCache`):** Preservado em `draw.rs` ao portar `a01c4557` (`shared_words_stand` e `SlotTable::reuse` não quebram o cache inter-listas).
- **Phase 3C (`778b808e` / `80cade7b` — `resolve_heap_slot` paralelo):** Preservado em `State::heap_buffers` (`draw.rs`) ao portar `061c3a6b`:
  - Os workers paralelos continuam retornando `Vec<Option<Picked>>`.
  - Nos dois loops de merge (paralelo e cauda sequencial `seq_start..`), `picks.take(index)` + `picks.put(index, now)` foram substituídos por `picks.update(index, now)` (comparando `was.same(&now)` para não sujar `spans_dirty` / `by_entry` / `by_watch` quando nada mudou).
  - **Verificar na revisão:** Garantir que em `#[cfg(feature = "diagnostics")]` a leitura de `picks.slots.get(&index)` antes de `picks.update` mantém a mesma semântica de contagem de trocas.
- **Phase 3D (`9e364897` — `transient_copy_buffer`):** Preservado intacto em `list.rs` (`copy_owned` e `owned_footprint_source`); de `a6a2be22` foram portados apenas a remoção dos `Mutex` internos de `List::state`/`uploads` e o `WAITED` `RwLock`.

### 2.2. Correções de LOD / Texturas (Etapas 1 e 2)
- **`LARP_FILLED_LEVELS` (`f72a0cf7`):** Desligado por padrão desde 2026-12-11 (`=1` liga; ver larpcity/larp#5405). Se páginas de mips mais finos ainda não estão mapeadas, a SRV começa em `first_level_with_bytes` e é refeita no drain quando novos mips chegam.
  - **Verificar na revisão:** Checar se o polling a cada 8 frames (`filled_watch`) adiciona overhead perceptível em cenas com muitas texturas *placed* parciais e se a remoção de `#[cfg(feature = "diagnostics")]` de `mapped_bytes` (`K32QueryWorkingSetEx`) está segura fora de diagnósticos.
- **`LARP_MIP_BIAS` (`92966303`):** Opt-in (`unset` por padrão), `RUNTIME_ONLY` no `manifest.rs` (não invalida PSO blobs nem warm manifest). **Nota `AGENTS.md`:** Por ser nova env var `LARP_*`, documentar plano de promoção para default ou remoção após testes A/B.
- **`image_get_lod` (`2e3e7838`):** Adaptado sem `f16_vals`/`native_f16()` (ausentes no `HEAD`).
  - **Verificar na revisão:** Confirmar que `v_mov_b32` e `v_cndmask_b32` usando `self.src_bits(inst, ...)` preservam denormais e NaN payloads sem regressão em **wave32 (NVIDIA)** e **wave64 (AMD)**, e que este commit entra no próximo milestone **`Cache: FULL`**.

### 2.3. Pipeline & Mip Streaming (Etapa 3)
- **`0cc00352` + `906f87b2` (`3c97d171`):** O `HAS_OPS` atômico de `f89e1072` não foi incluído em `mips.rs` neste commit, mas `made_ahead(&job.hosted)` foi conectado tanto no caminho imediato quanto no caminho diferido (`run_detile`) quando `d.upload.is_some()`.
- **`c61f2bcd` (`ad3b34c8`):** Portado sobre `Queue::pop` (nosso `HEAD` não tem `pretranslate`). `spawn_worker_slot` limpa `QUEUE.lock()...done(slot)` na saída do worker.

### 2.4. Sparse & Poolheap & Barriers (Etapa 5)
- **`sparse.rs` (`eaf617e0`):** Batching de 500 ms para unmaps ociosos (`UNMAP_BATCH_US`), preservando aritmética saturante (`#1450` / `555f4531`).
  - **Verificar na revisão:** Confirmar que atrasar unmaps ociosos em até 500 ms não interfere na ordenação de `tiles_send` / copy-queue antes de unmaps em `host.rs` (`#2378`).

---

## 3. Itens do `SousaTrashBin/larp` NÃO Portados (e Por Quê)

| Commit (`sousa`) | Motivo para Não Portar |
|---|---|
| `6182436c` (`regions.rs` seqlocks) | Já presente no `HEAD` em versão mais nova pós-revisão (`9a119007`, PR #1526). |
| `334c20aa` (`bufobj.rs` fast path) | Já presente no `HEAD` em versão mais nova pós-revisão (`e81f3a05`, PR #1537). |
| `a6a2be22` (`finals.rs`) | Já coberto no `HEAD` por `#1566` (`0db921c3`). |
| `03a8becf` (`fsrrr.rs` Catmull-Rom) | Específico do denoiser experimental `fsrrr.rs`; apenas o hunk de `manifest.rs` (`LARP_MIP_BIAS`) foi portado. |
| `a6a2be22` (`resource.rs`), `f89e1072` (`mips.rs`, `dlss`/`fsr`/`dlssfg`), `04533d1b`, `a153b8d6` (RT), `e85d4b39` (HLE) | Deixados para uma possível Fase 2 de ports caso os testes A/B atuais indiquem necessidade, por terem maior divergência estrutural com o `HEAD`. |

---

## 4. Checklist de Verificação Pós-Port

- [x] `cargo check -p larp-gpu --lib --tests` (0 erros)
- [x] `cargo check -p larp-gpu --lib --tests --features diagnostics` (0 erros)
- [x] `cargo check -p larp-shader --lib --tests` (0 erros)
- [x] `cargo test -p larp-shader --lib` (**112 passed; 0 failed; 4 ignored**)
- [ ] `cargo test -p larp-gpu --lib` (pendente — a execução via `vcvars64.bat` travou no ambiente e foi cancelada; rodar manualmente no Developer PowerShell)
- [ ] Teste em hardware AMD (wave64) e NVIDIA (wave32) validando:
  - Nitidez/LOD de texturas de árvores e folhagens com `LARP_FILLED_LEVELS=1` e `LARP_MIP_BIAS=auto-soft` / `auto`.
  - CPU frame-time / p99 e tempo de compilação de pipelines no cold load.
  - Validação D3D12 Debug Layer (sem erros de barrier/sparse/heap_buffers).
