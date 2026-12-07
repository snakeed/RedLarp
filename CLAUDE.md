# RedLarp (fork AMD do LARP)

Atualizar a partir do upstream segue `docs/fork-sync.md`: a branch
`amd-<versão>` é refeita sobre `origin/amd-test` (+ `origin/main`) com
`tools/sync-upstream.sh`, nunca com merge da `main` por cima. Cada mudança
nossa tem um PR em `larpcity/larp` a partir de `pr/<tema>`
(remote `redlarp-gh`), seguindo `AGENTS.md` (seção 3) e
`.github/PULL_REQUEST_TEMPLATE.md` (`Before / After Evidence`,
`Shader / Pipeline Cache Impact`, `cargo check --workspace --features diagnostics`,
wave32 + wave64 em `larp-shader/`, Debug Layer/DRED em `larp-gpu/`). Commits
só do fork começam com `fork:`.
