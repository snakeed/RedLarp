<#
.SYNOPSIS
    Confere o catálogo do launcher contra o código: nenhuma LARP_ faltando, referências válidas, textos pt-BR/en
    completos e as séries iguais aos casos do tools\ab-fase2.ps1.

.EXAMPLE
    powershell -NoProfile -File tools\redlarp-launch\test-catalog.ps1
#>
param([switch]$AllowAbsent)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$repo = (Resolve-Path (Join-Path $here '..\..')).Path
Import-Module (Join-Path $here 'redlarp-core.psm1') -Force -DisableNameChecking
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("redlarp-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
$fail = [System.Collections.Generic.List[string]]::new()
function Fail([string]$m) { $fail.Add($m); Write-Host "FAIL $m" -ForegroundColor Red }

try {
    $R = Initialize-Redlarp -Bin $here -Here $tmp -Lang en
    $strings = Import-PowerShellDataFile (Join-Path $here 'redlarp-strings.psd1')

    # 1. Toda LARP_ lida no código está no catálogo ou em Ignored; toda Var do catálogo existe no código.
    $code = @{}
    Get-ChildItem (Join-Path $repo 'crates'), (Join-Path $repo 'apps') -Recurse -Filter *.rs | ForEach-Object {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($_.FullName), '"(LARP_[A-Z0-9_]+)"')) { $code[$m.Groups[1].Value] = $_.FullName }
    }
    $catVars = @($R.Flags | ForEach-Object { $_.Var } | Select-Object -Unique)
    $ignored = @($R.Ignored | ForEach-Object { $_.Vars })
    foreach ($v in ($code.Keys | Sort-Object)) {
        if ($catVars -contains $v) { continue }
        if (@($ignored | Where-Object { $v -like $_ }).Count) { continue }
        Fail "$v is read in $($code[$v].Substring($repo.Length + 1)) but is neither a flag nor in Ignored (redlarp-flags.psd1)"
    }
    # -AllowAbsent: numa branch mais antiga (stable) o catálogo pode ter flags que o código ainda não tem; o
    # launcher as mostra como ausentes, lendo o larp.exe.
    foreach ($v in $catVars) {
        if ($code.ContainsKey($v)) { continue }
        if ($AllowAbsent) { Write-Host "absent in this tree (shown as absent): $v" -ForegroundColor DarkYellow } else { Fail "catalog var $v is not read anywhere in crates/ or apps/ (on an older branch: -AllowAbsent)" }
    }

    # 2. Ids únicos, campos, referências.
    $ids = @($R.Flags | ForEach-Object { $_.Id })
    foreach ($d in ($ids | Group-Object | Where-Object { $_.Count -gt 1 })) { Fail "duplicate id $($d.Name)" }
    foreach ($f in $R.Flags) {
        foreach ($k in 'Id', 'Var', 'Group', 'Risk', 'Short', 'Long', 'ShortEn', 'LongEn') { if (-not $f[$k]) { Fail "$($f.Id): missing $k" } }
        if ($f.Group -notin 'base', 'nova', 'cpu', 'opt-in', 'diag', 'proibida') { Fail "$($f.Id): group $($f.Group)" }
        if ($f.Area -notin 'cpu', 'gpu', 'mem', 'shader', 'tex', 'visual', 'audio', 'fix', 'diag') { Fail "$($f.Id): area '$($f.Area)' (cpu gpu mem shader tex visual audio fix diag)" }
        if ($f.Group -eq 'diag' -and $f.Area -ne 'diag') { Fail "$($f.Id): a diag flag has area diag" }
        if ($f.Risk -notin 'baixo', 'médio', 'alto') { Fail "$($f.Id): risk $($f.Risk)" }
        if (-not $f.On -and -not $f.Off) { Fail "$($f.Id): On and Off both empty (the flag changes nothing)" }
        foreach ($x in @($f.Requires) + @($f.With)) { if ($x -and $ids -notcontains $x) { Fail "$($f.Id): unknown id $x in Requires/With" } }
        if ($f.Doc) {
            $file = ($f.Doc -split ' ', 2)[0]
            if (-not (Test-Path (Join-Path $repo "docs\$file"))) { Fail "$($f.Id): Doc docs\$file does not exist" }
        }
    }
    foreach ($p in $R.Profiles) { foreach ($x in @($p.Plus) + @($p.Minus)) { if ($x -and $ids -notcontains $x) { Fail "profile $($p.Key): unknown id $x" } } }
    foreach ($s in $R.Series) { foreach ($st in $s.Steps) { foreach ($x in @($st.On) + @($st.Off)) { if ($x -and $ids -notcontains $x) { Fail "series $($s.Id) $($st.Name): unknown id $x" } } } }
    foreach ($k in $R.Renamed.Keys) { if ($ids -notcontains $R.Renamed[$k]) { Fail "Renamed $k -> unknown id" } }

    # 3. Textos: as mesmas chaves nos dois idiomas; as chaves usadas pelo código existem.
    foreach ($k in $strings.en.Keys) { if (-not $strings['pt-BR'].ContainsKey($k)) { Fail "string $k missing in pt-BR" } }
    foreach ($k in $strings['pt-BR'].Keys) { if (-not $strings.en.ContainsKey($k)) { Fail "string $k missing in en" } }
    $src = (Get-Content (Join-Path $here 'redlarp-gui.ps1'), (Join-Path $here 'redlarp.ps1'), (Join-Path $here 'redlarp-core.psm1') -Raw) -join "`n"
    foreach ($m in [regex]::Matches($src, "(?:\(T |[^\w]T )'([a-z][\w.\-]+)'|Tag=""t:([\w.\-]+)""")) {
        $k = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        if (-not $strings.en.ContainsKey($k)) { Fail "string $k used in code but missing" }
    }
    foreach ($g in 'base', 'nova', 'cpu', 'opt-in', 'diag', 'proibida') { foreach ($k in "group.$g", "group.short.$g") { foreach ($l in 'pt-BR', 'en') { if (-not $strings[$l].ContainsKey($k)) { Fail "string $l $k missing" } } } }
    foreach ($a in 'cpu', 'gpu', 'mem', 'shader', 'tex', 'visual', 'audio', 'fix', 'diag') { foreach ($k in "area.$a", "area.short.$a") { foreach ($l in 'pt-BR', 'en') { if (-not $strings[$l].ContainsKey($k)) { Fail "string $l $k missing" } } } }
    foreach ($rk in 'baixo', 'médio', 'alto') { if (-not $strings.en.ContainsKey("risk.$rk")) { Fail "string risk.$rk missing" } }

    # 4. Séries = casos do tools\ab-fase2.ps1 (base = padrões da build, LARP_CPU_REPORT=1 como no ab-fase2).
    $expected = @{
        '2a-boost'         = @{ LARP_PRIORITY_BOOST = 'keep' }
        '2b-prime'         = @{ LARP_JOIN_WAKE = '1' }
        '2b-joinwake'      = @{ LARP_PRIORITY_BOOST = 'keep'; LARP_JOIN_WAKE = '1' }
        '2c-recprio-above' = @{ LARP_PRIORITY_BOOST = 'keep'; LARP_JOIN_WAKE = '1'; LARP_RECORD_PRIORITY = 'above' }
        '2d-recprio-high'  = @{ LARP_PRIORITY_BOOST = 'keep'; LARP_JOIN_WAKE = '1'; LARP_RECORD_PRIORITY = '1'; LARP_XMA_PRIORITY = '1' }
        '2d-xma-high'      = @{ LARP_PRIORITY_BOOST = 'keep'; LARP_JOIN_WAKE = '1'; LARP_RECORD_PRIORITY = '1'; LARP_XMA_PRIORITY = '2' }
        'report'           = @{ LARP_JOIN_WAKE = 'report'; LARP_RECORD_PRIORITY = 'report' }
        '3a-off'           = @{ LARP_ROOT_CONSTANTS_FIRST = '0'; LARP_ROOT_DENY_UNUSED = '0' }
        '3a-const'         = @{ LARP_ROOT_CONSTANTS_FIRST = '1'; LARP_ROOT_DENY_UNUSED = '0' }
        '3a-deny'          = @{ LARP_ROOT_CONSTANTS_FIRST = '0'; LARP_ROOT_DENY_UNUSED = '1' }
        '3a-full'          = @{ LARP_ROOT_CONSTANTS_FIRST = '1'; LARP_ROOT_DENY_UNUSED = '1' }
        '3b-off'           = @{ LARP_SHARED_TABLES = '0' }
        '3b-shared'        = @{ LARP_SHARED_TABLES = '1' }
        '3b-dred'          = @{ LARP_SHARED_TABLES = '1'; LARP_D3D12_DRED = '1' }
        '4-kills-off'      = @{ LARP_KILLS_GO_ON = '0' }
        '4-antilag-off'    = @{ LARP_ANTILAG2 = 'off' }
        '4-scoped-off'     = @{ LARP_SCOPED_COPY_BARRIER = '0' }
        '4-reclaim-off'    = @{ LARP_OVERBUDGET_RECLAIM = '0' }
        '4-detile-off'     = @{ LARP_DETILE_DEFER = '0' }
        '4-uniform'        = @{ LARP_UNIFORM_LOADS = '1' }
        '4-dred'           = @{ LARP_D3D12_DRED = '1' }
    }
    $seen = @{}
    foreach ($s in $R.Series) {
        $runs = Get-SeriesRuns $s $R.BuildIds
        $base = $runs[0].Env
        if ($base.Count -ne 1 -or $base['LARP_CPU_REPORT'] -ne '1') { Fail "series $($s.Id): base env is not just LARP_CPU_REPORT=1 ($(($base.Keys | ForEach-Object { "$_=$($base[$_])" }) -join ' '))" }
        foreach ($run in ($runs | Select-Object -Skip 1)) {
            $seen[$run.Name] = $true
            $want = @{ LARP_CPU_REPORT = '1' } + $expected[$run.Name]
            if (-not $expected.ContainsKey($run.Name)) { Fail "series step $($run.Name) has no ab-fase2 case"; continue }
            $got = $run.Env
            $a = ($want.Keys | Sort-Object | ForEach-Object { "$_=$($want[$_])" }) -join ' '
            $b = ($got.Keys | Sort-Object | ForEach-Object { "$_=$($got[$_])" }) -join ' '
            if ($a -ne $b) { Fail "series step $($run.Name): want [$a] got [$b]" }
        }
    }
    foreach ($k in $expected.Keys) { if (-not $seen[$k]) { Fail "ab-fase2 case $k is not in any series" } }
    # e o ab-fase2.ps1 ainda tem esses casos
    $ab = Get-Content (Join-Path $repo 'tools\ab-fase2.ps1') -Raw
    foreach ($k in $expected.Keys) { if ($ab -notmatch "'$([regex]::Escape($k))'") { Fail "tools\ab-fase2.ps1 no longer has case $k" } }

    # 5. Perfis: o Estável deixa os padrões e desliga só as novas.
    $stable = Get-ProfileEnv ($R.Profiles | Where-Object { $_.Key -eq '1' })
    $want = 'LARP_DENORMALS=keep LARP_FRAME_SPIN_US=0'
    $got = ($stable.Keys | Sort-Object | ForEach-Object { "$_=$($stable[$_])" }) -join ' '
    if ($got -ne $want) { Fail "profile 1 env: want [$want] got [$got]" }

    # 6. Requires / With: record-highest liga join-wake e o cpu-report.
    $set = [System.Collections.Generic.List[string]]::new()
    $null = Set-FlagOn $set 'record-highest'
    if (-not $set.Contains('join-wake')) { Fail 'record-highest does not bring join-wake' }
    $e = Get-FlagEnv @($set)
    if ($e['LARP_CPU_REPORT'] -ne '1' -or $e['LARP_RECORD_PRIORITY'] -ne '1') { Fail 'record-highest env wrong' }
    $null = Set-FlagOn $set 'record-above'
    if ($set.Contains('record-highest')) { Fail 'record-above did not exclude record-highest' }
    $null = Set-FlagOff $set 'join-wake'
    if ($set.Contains('record-above')) { Fail 'record-above stayed without join-wake' }

    # 7. Combinações salvas e migração do arquivo antigo.
    Set-Content (Join-Path $R.DataDir 'redlarp-combo.txt') -Value 'kills-go-on=on', 'record-priority=on', 'trainer=on'
    $names = @(Get-ComboNames)
    if ($names.Count -ne 1 -or $names[0] -ne 'Mine') { Fail "migration: names $($names -join ',')" }
    $c = Read-Combo 'Mine'
    if (-not ($c -contains 'record-above') -or ($c -contains 'trainer')) { Fail "migration: renamed/forbidden ids ($($c -join ','))" }
    Save-Combo 'Teste CPU' $c; Rename-Combo 'Teste CPU' 'CPU 2'
    if ((Get-ComboNames) -notcontains 'CPU 2') { Fail 'rename' }
    $exp = Export-Combo 'CPU 2' $c (Read-Status) 'larp.exe' 'x'
    $imp = Import-Combo $exp 'Imported'
    $ia = ($imp | Sort-Object) -join ","; $ca = ($c | Sort-Object) -join ","; if ($ia -ne $ca) { Fail "export/import round trip: $ia vs $ca" }
    foreach ($bad in '', ' x', 'a/b', ('x' * 41)) { if (Test-ComboName $bad) { Fail "name '$bad' accepted" } }

    # 8. Atualização: o que a combinação não cita segue o catálogo novo.
    $dir = Join-Path $R.DataDir 'redlarp-combos'
    # arquivo de uma versão em que opt-copy-batch (base, Estável) ainda não existia, e arena-keep ligada
    Set-Content (Join-Path $dir 'Old.txt') -Value 'kills-go-on=on', 'arena-keep=on', 'frame-spin=off', 'gone-flag=on'
    $o = Read-Combo 'Old'
    if (-not ($o -contains 'opt-copy-batch')) { Fail 'update: a new Stable flag missing from an old combination is not on' }
    if (-not ($o -contains 'arena-keep') -or ($o -contains 'frame-spin')) { Fail 'update: explicit on/off lost' }
    if ((Get-FlagEnv @($o))['LARP_OPT_COPY_BATCH']) { Fail 'update: an old combination turns a new base flag off' }
    Save-Combo 'Old' $o
    $saved = @(Get-Content (Join-Path $dir 'Old.txt') | Where-Object { $_ -notmatch '^#' })
    if (($saved | Sort-Object) -join ',' -ne 'arena-keep=on') { Fail "save keeps only the changes: $($saved -join ',')" }
    # uma flag que o larp.exe atual não tem continua na combinação
    $R.ExeVars = [System.Collections.Generic.HashSet[string]]::new([string[]]@('LARP_KILLS_GO_ON'))
    if (-not ((Read-Combo 'Old') -contains 'arena-keep')) { Fail 'a flag absent from the current exe is dropped from the combination' }
    $R.ExeVars = $null
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

if ($fail.Count) { Write-Host "$($fail.Count) failure(s)" -ForegroundColor Red; exit 1 }
Write-Host "catalog OK: $($R.Flags.Count) flags, $($R.Series.Count) series, $(@($R.Ignored | ForEach-Object { $_.Vars }).Count) ignored patterns" -ForegroundColor Green
