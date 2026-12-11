# Sincronizar o fork AMD com o LARP (procedimento padrão)

Este fork (RedLarp) é uma versão de **testes e desenvolvimento para AMD Radeon** em apoio ao `larpcity/larp` (upstream), com uma pilha pequena de mudanças nossas por cima. O objetivo é manter essa pilha o menor possível: **toda nova implementação validada aqui é enviada como pull request para o `larpcity/larp`**, e o que o upstream aceita sai da pilha.

## Remotes

| Remote       | Repositório                                  | Uso |
|--------------|----------------------------------------------|-----|
| `origin`     | `github.com/gamingwithhomie/larp`            | Upstream. Só leitura. |
| `codeberg`   | `codeberg.org/snaked/RedLarp`                | Nossa branch publicada. |
| `fork`       | `github.com/gabrielcorreabsb/larp`            | Cópia no GitHub. |
| `redlarp-gh` | `github.com/snakeed/RedLarp`                 | Origem dos PRs abertos no upstream (`pr/*`). |

Num clone novo: `git remote add redlarp-gh https://github.com/snakeed/RedLarp.git`.

## Branches

- **`amd-<versão>`** (ex.: `amd-1.1.12`): a nossa build. Sempre
  `origin/amd-test` + `origin/main` (merge, quando a amd-test está atrás) +
  a nossa pilha.
- **`pr/<tema>`**: um PR no upstream cada. Um commit (ou poucos) em cima da
  base do PR (`main` ou `amd-test`, a que o PR usa).
- **A pilha**: os commits da `amd-<versão>` que nem `origin/amd-test` nem
  `origin/main` têm.
  `git log --no-merges amd-<versão> ^origin/amd-test ^origin/main`.

### Duas builds por versão

O upstream lança a `main` (NVIDIA/Linux) antes da linha AMD: pode existir
`v1.1.12` sem `v1.1.12-amd`. Por isso cada sincronização gera duas branches:

| Branch | Base | Para quê |
|---|---|---|
| `amd-<última -amd>-amdtest` (ex.: `amd-1.1.11-amdtest`) | só `origin/amd-test` + a pilha (`SYNC_MAIN=0`) | Build conservadora: o que o upstream já testou em AMD. |
| `amd-<última main>` (ex.: `amd-1.1.12`) | `origin/amd-test` + `origin/main` + a pilha | Build nova: inclui a `main` ainda não validada em AMD. |

O nome da build diz isso: `v1.1.11-amd-redlarp-testN` para a conservadora,
`v1.1.11-amd+1.1.12-redlarp-testN` para a nova. Nunca `v1.1.12-amd-...`
enquanto o upstream não tiver lançado a `v1.1.12-amd`. Se um problema
aparece só na nova, a causa está nos commits da `main`
(`git log --no-merges origin/amd-test..origin/main`).

Quando o upstream lança a `-amd` da mesma versão da `main`, as duas
branches convergem e basta uma.

## Regras

1. **Nunca fazer merge da `main` em cima da nossa branch.** A branch é
   refeita a partir do upstream e a pilha é reaplicada. Merges sucessivos já
   perderam mudanças antes (o caso do `8d0aa67`).
2. **Toda mudança nossa vira PR no upstream.** Desligada por padrão atrás de
   uma variável `LARP_*`, documentada em `docs/environment-variables.md`, um
   assunto por PR.
3. **O título do commit é o identificador.** O mantenedor costuma recriar o
   commit na `amd-test` com o mesmo título, então o patch muda e o título
   não. O script detecta pelo título o que o upstream absorveu. Não mude o
   título de um commit que já tem PR.
4. **Commits só do fork** (este documento, o script) começam com `fork:` e
   nunca viram PR.
5. **Nada de push forçado em `amd-<versão>` já publicada.** Cada versão do
   upstream ganha uma branch nova. Push forçado só em `pr/*`, com
   `--force-with-lease`.
6. **A base da build só muda numa tag `-amd` nova.** Entre uma tag e a
   seguinte, a `amd-<versão>` fica congelada (hoje `amd-1.3.0`, sobre a
   `release/amd-v1.3.0` @ `5abf5e33`), mesmo que a `amd-test` ou a `main` andem. Cada sincronização
   recompila os shaders do zero e muda a base dos testes no jogo; com a base
   fixa, um A/B compara só o que mudamos. Exceções:
   - um commit do upstream que corrige algo que atrapalha os testes entra
     como cherry-pick avulso na base congelada, sem refazer a pilha;
   - os **PRs não congelam**: o commit testado na base congelada vai para
     `pr/<tema>` sobre a `origin/amd-test` ou `origin/main` atual (passo 6
     abaixo) ao abrir ou atualizar o PR, para chegar sem conflito.

   PRs de terceiros para teste ficam numa `amd-<versão>-prs` em cima da base
   congelada; a versão nova de um PR entra quando quisermos, e um PR que o
   upstream absorver só sai da lista na próxima tag.

   Desde a v1.3.0 o upstream pode lançar um release único (NVIDIA, AMD e
   Linux) sem tag `-amd`. Nesse caso a base é o commit de que o zip AMD foi
   feito, que as notas do release dão (`release/amd-v1.3.0` @ `5abf5e33`
   na v1.3.0), com um ref local no lugar da tag:

   ```sh
   git update-ref refs/remotes/origin/tag-v1.3.0-amd 5abf5e33
   SYNC_MAIN=0 UPSTREAM_AMD=tag-v1.3.0-amd bash tools/sync-upstream.sh
   ```

   Para enxugar a pilha numa versão nova, reverta os commits que saem numa
   cópia da branch anterior (`amd-<versão>-slim`) antes do sync: o script
   descarta cada par commit + revert. Um PR que o upstream absorveu com outro
   título (por exemplo `... (supersedes #665) (#3196)`) não é detectado e
   sai do mesmo jeito.

## A cada versão nova do upstream

"Versão nova" é uma tag `vX.Y.Z-amd` (regra 6), não cada commit novo da
`amd-test` ou da `main`.

### 1. Ver o que vai acontecer

```sh
tools/sync-upstream.sh --plan amd-1.1.11
```

Lista a pilha e marca cada commit como `ours` (será reaplicado),
`upstream has` (o upstream já tem; sai da pilha) ou `reverted in the stack`
(commit e revert, os dois somem).

### 2. Criar as branches e reconstruir

```sh
git switch -c amd-1.1.12 amd-1.1.11
tools/sync-upstream.sh                        # amd-test + main + pilha

git switch -c amd-1.1.11-amdtest amd-1.1.12
SYNC_MAIN=0 tools/sync-upstream.sh            # só amd-test + pilha
```

O script:

- liga o `git rerere`, que lembra cada conflito resolvido e o resolve
  sozinho na próxima vez (útil na tabela de `docs/environment-variables.md`,
  que conflita quase sempre);
- guarda a ponta antiga em `refs/sync-backup/<branch>/<data>`;
- parte da `origin/amd-test`, faz merge da `origin/main` se a amd-test
  estiver atrás (não com `SYNC_MAIN=0`), e reaplica a pilha;
- roda `cargo test --workspace` (`SYNC_TEST=0` pula) e mostra o relatório.

### 3. Conflitos

O script para no conflito e diz o arquivo. Resolva, `git add`, e:

```sh
bash .git/sync-upstream/sync-upstream.sh --continue
```

(Durante a sincronização a branch em construção ainda não tem
`tools/sync-upstream.sh`, então o script roda uma cópia guardada em
`.git/sync-upstream/`. A mensagem de conflito mostra o comando exato.)

`bash .git/sync-upstream/sync-upstream.sh --abort` desiste e volta para onde
estava.

Na primeira sincronização o rerere ainda não sabe nada; a partir da
segunda, os conflitos repetidos (tabela de variáveis, `fsr.rs`,
`shader_replace.rs`) se resolvem sozinhos.

Critérios usados até aqui:

- **O upstream fez a mesma coisa de outro jeito:** fica a versão do
  upstream. Por cima dela entra só o que é só nosso. Exemplos: exposição do
  FSR (#1206 no lugar do port antigo); escolha do adaptador (#852 no lugar
  da nossa, ficou só `LARP_D3D12_ADAPTER`).
- **O upstream reorganizou o código que mudamos:** a nossa mudança é
  reescrita na estrutura nova, sem trazer a antiga de volta. Exemplo:
  `shader_replace.rs` (`entry` / `pick_heap_variant`).
- **O upstream absorveu um port nosso e depois o melhorou na `main`:**
  fica o arquivo da `main` inteiro. Exemplo: `dlssfg.rs` e `slfg.rs` (MFG
  da NVIDIA, #1298).
- **Tabela de variáveis:** as linhas dos dois lados ficam. Se a mesma
  variável aparece dos dois lados, vale o texto do upstream, com as opções
  novas que a nossa mudança acrescenta.

### 4. Compilar e empacotar (as duas builds)

Para cada branch, com `target/shader-replace` limpo (o `build.rs` não apaga
substitutos que a outra branch tinha, como `nvidia-od/`):

```sh
git switch amd-1.1.11-amdtest
rm -rf target/shader-replace && cargo build --release -p larp
tools/package-test.sh v1.1.11-amd-redlarp-test1 v1.1.11-amd

git switch amd-1.1.12
rm -rf target/shader-replace && cargo build --release -p larp
tools/package-test.sh "v1.1.11-amd+1.1.12-redlarp-test1" v1.1.11-amd
```

O zip UPDATE (`bin\larp.exe` + `bin\shader-replace\`) e um `RELEASE-NOTES-<nome>.md` (pronto para colar no GitHub/Codeberg) ficam em
`..\larp-amd-builds\<nome>\`, fora do repositório, com um LEIA-ME que diz
o commit, a base, as nossas mudanças, o rótulo de cache (FULL quando
`crates/larp-shader`, `shader_cache.rs` ou `shaders/` mudaram desde a build
anterior) e o SHA-256 do `larp.exe`.

Opções extras de empacotamento e nomes:
- **Nomenclatura:** `vX.Y.Z-amd-redlarp.N` para builds **Stable** (`PACKAGE_KIND=stable`), e `vX.Y.Z-amd-redlarp.N-rcM` para **Pre-release / RC** (`[Test]`).
- **`PACKAGE_LAUNCHER=1`:** inclui `redlarp.cmd`, `bin\redlarp.ps1` e `bin\redlarp-flags.psd1` (perfis `LARP_*`, Estável, modo `[C]` para montar a combinação estável uma flag por vez com histórico em `logs\combo-historico.csv`, modo `[T]` de A/B, `Series X` / `Series S`, `larp-znver5.exe` em Zen 5 e World Menu no `F10`). Toda flag nova ganha uma entrada no `redlarp-flags.psd1` no mesmo commit do código.
- **`PACKAGE_DOCS`:** markdowns copiados para `docs\` no zip; o padrão são os planos de A/B (`docs/*-ab.md`, `docs/vodka-port-nivel*.md`). Toda build dev leva esses arquivos.
- **`PACKAGE_ZNVER5=<caminho>`:** inclui `bin\larp-znver5.exe` ao lado do `bin\larp.exe` portável.

Build de teste com PRs de terceiros: branch `amd-<versão>-prs` a partir da
`amd-<versão>`, um cherry-pick por commit do PR com o título
`PR #N: <título original>` (dá para reverter um PR inteiro pelo número). O
`package-test.sh` lista esses commits à parte, e `PACKAGE_NOTES=<arquivo>`
acrescenta ao LEIA-ME as variáveis e o padrão de cada PR.
Um PR revertido na branch (`Revert "PR #N: ..."`) sai dessa lista. Com a
base congelada numa tag enquanto a `amd-test` andou (regra 6), o script
conta a pilha a partir da tag `-amd` da branch, não da `origin/amd-test`;
`PACKAGE_BASE=<ref>` escolhe outra base.

### 5. Publicar

```sh
git push -u codeberg amd-1.1.12
git push fork amd-1.1.12
```

### 6. Atualizar os PRs no upstream

```sh
gh pr list -R larpcity/larp --author @me --state open \
  --json number,title,baseRefName,headRefName,mergeable
```

Todo PR aberto ou atualizado deve seguir `AGENTS.md` (seção 3) e
`.github/PULL_REQUEST_TEMPLATE.md`:

- **Template obrigatório:** `Summary`, `Root Cause / Motivation`,
  `Shader / Pipeline Cache Impact` (`NONE` / `PARTIAL` / `FULL`),
  `Before / After Evidence`, `Target Track & Risk Scope`,
  `Testing & Verification` (incluindo `cargo check --workspace --features diagnostics`,
  marcando apenas o que foi realmente executado) e `PR Quality & Hygiene Checklist`.
- **Evidência Antes/Depois obrigatória em PRs `perf`, `shader` e `gpu`:**
  números medidos (`larp translate --jobs 8 <path>`, delta DXIL, FPS / p99 ou
  VRAM/RAM), confirmação de impacto **wave32 (NVIDIA) + wave64 (AMD)** em
  `larp-shader/`, e checagem de spec D3D12/Vulkan (Debug Layer / DRED) em
  `larp-gpu/`.
- **Teste de regressão** obrigatório em todo PR de código/bugfix; módulos novos
  em `crates/larp-shader/src/` fora de `emit/by_hash/*.rs` e
  `emit/sites/table.rs` devem constar em `larp_shader::sources()`
  (`crates/larp-shader/src/lib.rs`).

- **Absorvido** (aparece em "Upstream already has these" no relatório):
  fechar o PR com um comentário apontando o commit do upstream.
- **`CONFLICTING`:** refazer a branch `pr/<tema>` em cima da base do PR,
  com o commit já resolvido da `amd-<versão>`:

  ```sh
  git switch -C pr/<tema> origin/<base-do-PR>
  git cherry-pick <commit da amd-versão>
  cargo check --workspace --all-targets && cargo check --workspace --features diagnostics && cargo test -p <crate>
  git push --force-with-lease redlarp-gh pr/<tema>
  git push --force-with-lease codeberg pr/<tema>
  git push --force-with-lease fork pr/<tema>
  ```

  Se o conteúdo mudou (por exemplo, metade já está no upstream), atualizar
  o título e a descrição do PR: `gh pr edit <n> -R larpcity/larp`.
- Conferir de novo: todos `MERGEABLE`.

### 7. Testar no jogo

Os testes não cobrem a GPU. Antes de divulgar a build, rodar numa placa
AMD e olhar o `play.log`, principalmente o que mudou no upstream nessa
versão.

## Conflito que não se repete

Se o rerere resolveu algo errado: `git rerere forget <arquivo>` durante o
conflito, e resolva de novo.
