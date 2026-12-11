#!/usr/bin/env bash
# Packages the current release build as a test UPDATE zip.
#
#   tools/package-test.sh <name> [previous-ref]
#
#   <name>          e.g. v1.1.11-amd-redlarp-test1 (see docs/fork-sync.md for
#                   the naming); the zip is larp-<name>-windows-amd-UPDATE.zip
#   [previous-ref]  the build this one replaces, for the cache label
#                   (default: the last -amd tag)
#
# PACKAGE_NOTES=<file> adds that file's text to the LEIA-ME. PACKAGE_EXE=<path>
# packages that larp.exe instead of target/release's (a --profile fast build).
# PACKAGE_KIND=stable labels the LEIA-ME a stable build instead of a test
# one. PACKAGE_LAUNCHER=1 adds tools/redlarp-launch (redlarp.cmd, the window, and
# redlarp-cli.cmd at the top; bin\redlarp-gui.ps1, redlarp.ps1, redlarp-core.psm1,
# redlarp-flags.psd1, redlarp-strings.psd1; a stable zip opens it in simple mode). PACKAGE_DOCS="<files>" puts those
# markdowns in the zip's docs\ folder (default: the A/B plans, docs/*-ab.md and
# docs/vodka-port-nivel*.md; every dev build ships them). PACKAGE_ZNVER5=<path> adds that build as
# bin\larp-zen5.exe beside the portable bin\larp.exe (the launcher starts it
# on Zen 5 processors only). A test zip also takes every program tools/build-dev.ps1
# left in target/dev-variants (larp.exe, larp-fast/-zen5/-diag[/-tracy].exe); see below.
# PACKAGE_PRS=<file> replaces the third-party PR list worked out from the
# titles (a picked commit can end in an issue's "(#N)", not its PR's). Commits titled
# "PR #N: ..." or ending in "(#N)" (third-party PRs picked for a test build) are listed apart
# from our own changes; a PR reverted in the branch ('Revert "PR #N: ...')
# is left out of that list.
#
# The upstream base the LEIA-ME names and the stack is counted from:
# origin/amd-test when the branch has it, else the -amd tag the branch is
# built on (a base frozen at a tag while amd-test moved on, docs/fork-sync.md
# rule 6). PACKAGE_BASE=<ref> overrides it.
#
# Build first: cargo build --release -p larp, after removing
# target/shader-replace when switching branches (build.rs does not delete
# replacements a branch no longer has). Output: ../larp-amd-builds/<name>/.
set -euo pipefail

name=${1:?usage: tools/package-test.sh <name> [previous-ref]}
root=$(git rev-parse --show-toplevel)
cd "$root"
prev=${2:-$(git describe --tags --abbrev=0 --match 'v*-amd' HEAD)}
exe=${PACKAGE_EXE:-target/release/larp.exe}
# The dev programs from tools/build-dev.ps1 (larp-fast/-zen5/-diag/-tracy.exe). A test zip
# takes them, and its larp.exe, from target/dev-variants when it is there; PACKAGE_VARIANTS=
# (empty) leaves them out, PACKAGE_VARIANTS=<dir> points elsewhere.
if [ "${PACKAGE_KIND:-test}" = stable ]; then variants=${PACKAGE_VARIANTS-}; else variants=${PACKAGE_VARIANTS-target/dev-variants}; fi
[ -n "$variants" ] && [ ! -f "$variants/variants.txt" ] && { echo "warning: no $variants/variants.txt (powershell tools/build-dev.ps1); packaging larp.exe only" >&2; variants=; }
if [ -n "$variants" ]; then
    [ -z "${PACKAGE_EXE:-}" ] && exe=$variants/larp.exe
    built=$(sed -n '1s/.*, \([0-9a-f]*\)\(-dirty\)\{0,1\}$/\1/p' "$variants/variants.txt")
    case "$(git rev-parse --short HEAD)" in "$built"*) ;; *) echo "warning: $variants was built at $built, HEAD is $(git rev-parse --short HEAD)" >&2 ;; esac
fi
replace=target/shader-replace
[ -f "$exe" ] || { echo "no $exe: cargo build --release -p larp" >&2; exit 1; }
[ -d "$replace" ] || { echo "no $replace" >&2; exit 1; }
[ "$exe" -nt "$(git rev-parse --git-dir)/HEAD" ] || echo "warning: $exe is older than the last checkout; rebuild?" >&2

if git diff --quiet "$prev" HEAD -- crates/larp-shader crates/larp-gpu/src/shader_cache.rs shaders; then
    cache="NONE ou PARTIAL (nenhuma mudanca no tradutor nem nos shaders substitutos desde $prev)"
else
    cache="FULL em relacao a $prev: o primeiro inicio recompila os shaders. Nao apague a pasta cache\\."
fi

if [ -n "${PACKAGE_BASE:-}" ]; then
    upstream=$PACKAGE_BASE
elif git merge-base --is-ancestor origin/amd-test HEAD; then
    upstream=origin/amd-test
else
    upstream=$(git describe --tags --abbrev=0 --match 'v*-amd' --match 'v*-amd.*' --exclude '*-redlarp*' HEAD)
fi
amd=$(git describe --tags "$upstream" 2>/dev/null || git rev-parse --short "$upstream")
# The newest main release each side has: more in HEAD than in amd-test means
# main was merged on top (the newer build).
main_release() { git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*-*' "$1" 2>/dev/null || echo "?"; }
main_in=$(main_release HEAD)
if [ "$main_in" != "$(main_release "$upstream")" ]; then
    base="upstream amd-test ($amd) + main $main_in (ainda sem -amd oficial)"
else
    base="so upstream amd-test ($amd); main ate $main_in, como na linha AMD do upstream"
fi
# Ours: neither fork-only, nor a third-party PR ("PR #N: <title>", or an
# upstream commit picked as merged, its title ending in "(#N)"), nor the
# revert of one.
stack=$(git log --reverse --no-merges --format='  - %s' HEAD ^"$upstream" ^origin/main \
    | grep -v -e '^  - fork:' -e '^  - PR #' -e '^  - Revert "PR #' -e ' (#[0-9]*)$' || true)
# Third-party upstream PRs picked for testing, one line per PR, with its
# first commit's title.
prs=$(git log --reverse --no-merges --format='%s' HEAD ^"$upstream" ^origin/main \
    | sed -n -e 's/^PR #\([0-9]*\): \(.*\)/\1 \2/p' -e 's/^\([^R].*\) (#\([0-9]*\))$/\2 \1/p' \
    | awk '!seen[$1]++ { n = $1; $1 = ""; print "  - #" n ":" $0 }')
for n in $(git log --no-merges --format='%s' HEAD ^"$upstream" ^origin/main | sed -n 's/^Revert "PR #\([0-9]*\):.*/\1/p'); do
    prs=$(printf '%s\n' "$prs" | grep -v "^  - #$n:" || true)
done
if [ -n "${PACKAGE_PRS:-}" ]; then
    prs=$(cat "$PACKAGE_PRS")
fi
# PACKAGE_NOTES=<file>: text added to the LEIA-ME as is (switches, tests).
notes=
if [ -n "${PACKAGE_NOTES:-}" ]; then
    notes=$(cat "$PACKAGE_NOTES")
fi

out="$root/../larp-amd-builds/$name"
rm -rf "$out"
mkdir -p "$out/stage/bin"
cp "$exe" "$out/stage/bin/larp.exe"
cp -r "$replace" "$out/stage/bin/shader-replace"
sha=$(sha256sum "$exe" | cut -d' ' -f1)
extra=
znver_note=
if [ -n "$variants" ]; then
    cp "$variants/variants.txt" "$out/stage/bin/redlarp-variants.txt"
    for f in "$variants"/larp-*.exe; do
        [ -f "$f" ] || continue
        cp "$f" "$out/stage/bin/"
        extra="${extra:+$extra
}SHA-256 bin\\$(basename "$f"): $(sha256sum "$f" | cut -d' ' -f1)"
    done
    znver_note="
### Programas deste pacote (o mesmo codigo, compilado de jeitos diferentes; escolha em Programa no redlarp.cmd)
- **\`bin\\larp.exe\`** (padrao): como o zip oficial, roda em qualquer CPU. E a referencia dos A/B.
- **\`bin\\larp-fast.exe\`**: perfil \`fast\` (LTO completo) com AVX2 (Intel Haswell+, qualquer Ryzen). Mais rapido na CPU.
- **\`bin\\larp-zen5.exe\`**: perfil \`fast\` com \`target-cpu=znver5\`, so Ryzen 9000 / Ryzen AI 300 (fecha nas outras CPUs).
- **\`bin\\larp-diag.exe\`**: logs de depuracao e as chaves de diagnostico. Para crash e bug visual; **nao use para medir**.
- **\`bin\\larp-tracy.exe\`** (quando houver): zonas para o Tracy Profiler; nao use para medir.
O redlarp.cmd escolhe sozinho o mais rapido que roda na sua CPU (Automatico) e mostra so os que rodam nela.
Para comparar dois programas: Teste A/B > Dois programas."
fi
if [ -n "${PACKAGE_ZNVER5:-}" ]; then
    cp "$PACKAGE_ZNVER5" "$out/stage/bin/larp-zen5.exe"
    extra="SHA-256 bin\\larp-zen5.exe (so Ryzen 9000 / Zen 5): $(sha256sum "$PACKAGE_ZNVER5" | cut -d' ' -f1)"
    znver_note="
### Build comum (\`bin\\larp.exe\`) vs Zen 5 (\`bin\\larp-zen5.exe\`)
- **\`bin\\larp.exe\` (comum / portavel):** compilada para x86-64 generico; roda em qualquer CPU Intel ou AMD.
- **\`bin\\larp-zen5.exe\` (especial Zen 5):** compilada com \`target-cpu=znver5\` (perfil \`fast\` com LTO) exclusivamente para **AMD Ryzen 9000 e Ryzen AI 300**. Acelera o lado da **CPU** (carregamento, descompressao/streaming \`BCPack\`, traducao de shaders e preparacao de comandos) — nao aumenta FPS quando o gargalo e a GPU. Fecha imediatamente em CPUs nao-Zen 5, por isso o \`redlarp.cmd\` so a oferece quando detecta um Zen 5 e usa a \`larp.exe\` portavel nos demais."
fi
launcher=
if [ "${PACKAGE_LAUNCHER:-0}" = 1 ]; then
    cp tools/redlarp-launch/redlarp.cmd tools/redlarp-launch/redlarp-cli.cmd "$out/stage/"
    cp tools/redlarp-launch/redlarp.ps1 tools/redlarp-launch/redlarp-gui.ps1 tools/redlarp-launch/redlarp-core.psm1 \
        tools/redlarp-launch/redlarp-flags.psd1 tools/redlarp-launch/redlarp-strings.psd1 "$out/stage/bin/"
    # A stable zip opens the launcher in simple mode (Estavel / Seguro / Captura de crash + Jogar);
    # the "Modo completo" button at the top still reaches the test tabs.
    if [ "${PACKAGE_KIND:-test}" = stable ]; then echo simple >"$out/stage/bin/redlarp-mode.txt"; fi
    launcher="Iniciar: redlarp.cmd abre a janela do RedLarp (pt-BR / English).
  Modo simples: Estavel (comece por aqui), Seguro, Captura de crash (DRED), Series X/S,
  World Menu no F10 e Relatar problema (zip dos logs).
  Modo completo (botao no topo): perfis, combinacoes salvas (varias, com nome; importar/exportar),
  teste A/B guiado (uma flag, uma serie de casos como a Etapa 2 de CPU, ou duas combinacoes)
  e historico em logs\\combo-historico.csv.
redlarp-cli.cmd mantem os menus de texto; series-x.cmd / series-s.cmd continuam como antes."
fi
docs_list=${PACKAGE_DOCS:-$(ls docs/*-ab.md docs/vodka-port-nivel*.md docs/redlarp-launcher.md docs/environment-variables.md docs/troubleshooting-and-crashes.md 2>/dev/null || true)}
docs_note=
if [ -n "$docs_list" ]; then
    mkdir -p "$out/stage/docs"
    for d in $docs_list; do cp "$d" "$out/stage/docs/"; done
    # The launcher's flag catalog points at the CPU plan's phases (perf-plan\\fase-N-*.md).
    if [ "${PACKAGE_LAUNCHER:-0}" = 1 ] && [ -d docs/perf-plan ]; then
        mkdir -p "$out/stage/docs/perf-plan"
        cp docs/perf-plan/*.md "$out/stage/docs/perf-plan/"
    fi
    docs_note="Planos de A/B (o que mudou, como testar, o que esperar): docs\\ no pacote
$(for d in $docs_list; do echo "  - docs\\$(basename "$d")"; done)"
fi
if [ "${PACKAGE_KIND:-test}" = stable ]; then
    kind="versao estavel"
    base="larp v1.3.0 AMD ($(git describe --tags "$upstream" 2>/dev/null || git rev-parse --short "$upstream"), o zip AMD oficial)"
    kind_note="Canal estavel do RedLarp (validado em hardware AMD antes do lancamento).
O RedLarp e uma versao de testes e desenvolvimento para AMD Radeon em apoio ao larpcity/larp: toda nova implementacao validada aqui e enviada como PR ao upstream."
    rn_badge="Stable"
    rn_warn="Build **estavel** do RedLarp para AMD Radeon (validada em placa Radeon antes da publicacao). O RedLarp e uma trilha de testes e desenvolvimento para o **larpcity/larp**: todas as novas implementacoes validadas aqui sao enviadas como PRs ao upstream."
else
    kind="build de TESTE"
    kind_note="AVISO [Test / Pre-release]: build de testes para desenvolvimento do larpcity/larp em AMD Radeon. Ainda nao foi amplamente testada — toda nova implementacao validada aqui vira PR no upstream.
Comece pelo perfil [1] Estavel do redlarp.cmd. Se houver crash ou problema visual, teste o [3] Seguro (ou [5] Captura de crash para DRED) e envie logs com bin\\larp.exe zip-logs."
    rn_badge="Pre-release [Test]"
    rn_warn="> **Aviso (${rn_badge}):** Esta e uma build de **testes e desenvolvimento** para AMD Radeon em apoio ao **larpcity/larp** e **ainda nao foi amplamente testada**. Todas as novas implementacoes validadas aqui sao enviadas como PRs ao upstream. Comece pelo perfil \`[1] Estavel\` do \`redlarp.cmd\`; se algo falhar, tente \`[3] Seguro\` (ou \`[5] Captura de crash\` para DRED) e reporte com \`bin\\larp.exe zip-logs\`. Os planos de A/B de cada mudanca estao em \`docs\\\` no zip."
fi
cat >"$out/stage/LEIA-ME-$name.txt" <<EOF
RedLarp $name (UPDATE) - Windows, AMD Radeon - $kind

$kind_note

Commit: $(git rev-parse --short HEAD) (branch $(git branch --show-current), codeberg.org/snaked/RedLarp)
Base: $base
Mudancas RedLarp:
$stack
${prs:+
PRs de terceiros incluidos para teste (larpcity/larp):
$prs
}${notes:+
$notes
}
Cache: $cache

Instalar: extraia por cima de uma pasta Larp\\ AMD existente (substitui
bin\\larp.exe e bin\\shader-replace\\).${launcher:+
$launcher}${docs_note:+

$docs_note}

SHA-256 bin\\larp.exe: $sha${extra:+
$extra}
EOF
zip="larp-$name-windows-amd-UPDATE.zip"
(cd "$out/stage" && powershell.exe -NoProfile -Command "Compress-Archive -Path * -DestinationPath '..\\$zip' -Force")
rm -rf "$out/stage"
zip_sha=$(sha256sum "$out/$zip" | cut -d' ' -f1)
cat >"$out/RELEASE-NOTES-$name.md" <<EOF
## RedLarp \`$name\` ($rn_badge — Windows AMD Radeon)

$rn_warn

- **Commit:** \`$(git rev-parse --short HEAD)\` (branch \`$(git branch --show-current)\`)
- **Base:** $base
- **Cache:** $cache

### Mudancas RedLarp
$stack
${prs:+
### PRs em teste (\`larpcity/larp\`)
$prs
}${notes:+
### Notas desta build
$notes
}
### Como instalar e iniciar
1. Extraia o \`$zip\` por cima de uma pasta \`Larp\\\` oficial do **larp v1.3.0** (substitui \`bin\\larp.exe\` e \`bin\\shader-replace\\\`; \`options.ini\`, \`controls.ini\`, \`cache\\\`, \`data\\\` e \`game-dir.txt\` ficam intactos).
2. ${launcher:-Inicie com \`series-x.cmd\` ou \`series-s.cmd\`.}
$znver_note
### Checksums (SHA-256)
- \`$zip\`: \`$zip_sha\`
- \`bin\\larp.exe\`: \`$sha\`${extra:+
- $extra}
EOF
echo "$out/$zip"
echo "$out/RELEASE-NOTES-$name.md"
sha256sum "$out/$zip"
