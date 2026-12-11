<#
.SYNOPSIS
    RedLarp (linha de comando): escolhe um perfil ou uma combinação de flags LARP_, joga e registra o resultado.

.DESCRIPTION
    Iniciado pelo redlarp-cli.cmd na pasta Larp (o redlarp.cmd abre a janela, redlarp-gui.ps1). Os dois leem o
    mesmo catálogo (bin\redlarp-flags.psd1), os mesmos textos (bin\redlarp-strings.psd1, pt-BR e en) e o mesmo
    estado em data\ (bin\redlarp-core.psm1).

    Perfis: 1 Estável, 2 Recomendado, 3 Seguro, 4 Folhagem off, 5 Captura de crash, 6 Medir GPU,
    C combinação salva (liga uma flag por vez, joga, registra), T teste A/B de uma flag.

    Arquivos:
      data\redlarp-last.txt            respostas da última vez (Enter repete)
      data\redlarp-combos\<nome>.txt   combinações salvas (flags ligadas)
      data\redlarp-flags-status.txt    aprovada / reprovada / pendente de cada flag, com nota
      logs\combo-historico.csv         uma linha por partida
      logs\redlarp-combo-<nome>-<data>.txt  combinação exportada (comando "e")

.EXAMPLE
    redlarp-cli.cmd
    redlarp-cli.cmd -Profile 1 -SeriesS
    redlarp-cli.cmd -Profile C -Combo "Teste CPU" -DryRun
    redlarp-cli.cmd -Lang en
#>
[CmdletBinding()]
param(
    [ValidatePattern('^(|[1-6]|[cCtT])$')]
    [Alias('Profile')]
    [string]$Pick = '',
    [string]$Combo = '',
    [switch]$SeriesS,
    [switch]$SeriesX,
    [switch]$WorldMenu,
    [switch]$Intro,
    [ValidateSet('', 'auto', 'release', 'fast', 'zen5', 'diag', 'tracy', 'portable', 'znver5')]
    [string]$Exe = '',
    [ValidateSet('', 'auto', 'pt-BR', 'en')]
    [string]$Lang = '',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'redlarp-core.psm1') -Force -DisableNameChecking
$R = Initialize-Redlarp -Bin $PSScriptRoot -Lang $Lang
if ($R.GameError) { throw $R.GameError }

$last = Read-RedlarpLast
if ($Lang) { $last.lang = $Lang }
$profileKeys = @($R.Profiles | ForEach-Object { $_.Key }) + 'C', 'T'
if ($profileKeys -notcontains $last.profile.ToUpper()) { $last.profile = '1' }

function Read-Choice([string]$prompt, [string]$default, [string[]]$allowed) {
    do {
        $ans = "$(Read-Host "$prompt [$($default.ToUpper())]")".Trim().ToLowerInvariant()
        if (-not $ans) { $ans = $default.ToLowerInvariant() }
        if ($ans -notin $allowed) { Write-Host ('  ' + (T 'cli.type' ($allowed -join ' / '))) -ForegroundColor Yellow }
    } until ($ans -in $allowed)
    $ans
}

# --- Menu de perfis ------------------------------------------------------------------------------
$asked = $Pick -ne ''
if (-not $asked) {
    Write-Host ''
    Write-Host ('=== RedLarp - ' + (T 'cli.pickprofile') + ' ===') -ForegroundColor Cyan
    foreach ($p in $R.Profiles) {
        $mark = if ($p.Key -eq $last.profile.ToUpper()) { '*' } else { ' ' }
        Write-Host ("  {0}[{1}] {2,-18} {3}" -f $mark, $p.Key, (Get-ItemName $p), (Get-ItemAbout $p))
    }
    foreach ($k in 'C', 'T') {
        $mark = if ($k -eq $last.profile.ToUpper()) { '*' } else { ' ' }
        Write-Host ("  {0}[{1}] {2,-18} {3}" -f $mark, $k, (T "cli.p$k"), (T "cli.p$k.about"))
    }
    Write-Host ('  ' + (T 'cli.lasthint')) -ForegroundColor DarkGray
    $Pick = Read-Choice (T 'cli.profile') $last.profile ($profileKeys | ForEach-Object { $_.ToLower() })
}
$Pick = $Pick.ToUpper()

if ($SeriesS) { $console = 's' } elseif ($SeriesX) { $console = 'x' }
elseif ($asked) { $console = $last.console }
else { $console = Read-Choice (T 'cli.console') $last.console @('x', 's') }

$runs = @($R.Variants | Where-Object { $_.Runs })
if (-not $Exe) {
    $Exe = Resolve-ExeChoice $last.exe
    if ($runs.Count -gt 1 -and -not $asked) {
        Write-Host (T 'cli.exe')
        $auto = Get-AutoVariant
        Write-Host ("  [0] " + (T 'exe.auto' $(if ($auto) { T "exe.$($auto.Id)" } else { '-' })))
        for ($i = 0; $i -lt $runs.Count; $i++) {
            $v = $runs[$i]
            Write-Host ("  [{0}] {1}  ({2})" -f ($i + 1), (T "exe.$($v.Id)"), (T "exe.$($v.Id).about")) -ForegroundColor $(if ($v.Measure) { 'Gray' } else { 'DarkYellow' })
        }
        $def = [string]([math]::Max(0, [array]::IndexOf(@($runs | ForEach-Object { $_.Id }), $Exe) + 1))
        $ans = Read-Choice (T 'cli.exe.pick') $def @(0..$runs.Count | ForEach-Object { "$_" })
        $Exe = if ($ans -eq '0') { 'auto' } else { $runs[[int]$ans - 1].Id }
    }
}
$Exe = Resolve-ExeChoice $Exe
$chosen = Get-ExeVariant $Exe
if ($Exe -ne 'auto' -and (-not $chosen -or $chosen.Id -ne $Exe)) { Write-Warning (T 'cli.novariant' $Exe $(if ($chosen) { $chosen.File } else { 'larp.exe' })) }
if ($chosen -and -not $chosen.Measure) { Write-Warning (T 'exe.nomeasure') }

if ($WorldMenu) { $world = 'y' }
elseif ($asked) { $world = $last.world }
else { $world = Read-Choice (T 'cli.world') $last.world @('y', 'n') }

$comboNames = @(Get-ComboNames)
if ($Combo) {
    if (-not (Test-ComboName $Combo)) { throw (T 'combo.badname') }
    if ($comboNames -notcontains $Combo) { Save-Combo $Combo (Read-Combo $Combo); $comboNames = @(Get-ComboNames) }
    $last.combo = $Combo
}
if (-not $last.combo -or $comboNames -notcontains $last.combo) { $last.combo = $comboNames[0] }

$last.profile = $Pick; $last.console = $console; $last.world = $world
$last.exe = $Exe
Save-RedlarpLast $last

# --- Uma partida (espera o jogo fechar) -------------------------------------------------------------
function Invoke-Game($envMap, [string]$label) {
    $run = Start-LarpGame $envMap $label $console ($world -eq 'y') ([bool]$Intro) $Exe -DryRun:$DryRun
    Write-Host ''
    Write-Host ((T 'cli.label') + " $label") -ForegroundColor Cyan
    Write-Host ((T 'cli.game') + " $($R.Title), Xbox Series $($console.ToUpper())")
    Write-Host ((T 'cli.program') + " $($run.Exe)")
    Write-Host (T 'cli.options' $R.Opt['frame_rate'] $R.Opt['stream_budget'] $R.Opt['fsr_fg_version'] $(if ($world -eq 'y') { 'on' } else { 'off' }))
    Write-Host ((T 'cli.log') + " $($run.Log)")
    if ($envMap.Count -eq 0) { Write-Host ('  ' + (T 'cli.noflags')) -ForegroundColor DarkGray }
    foreach ($k in $envMap.Keys) { Write-Host ("  {0}={1}" -f $k, $envMap[$k]) -ForegroundColor DarkGray }
    if (Test-Recompile $envMap) { Write-Host ('  ' + (T 'warn.recompile')) -ForegroundColor Yellow }
    if ($DryRun) {
        Write-Host (T 'run.dryrun') -ForegroundColor Yellow
        $run.FullEnv | ForEach-Object { Write-Host $_ -ForegroundColor DarkGray }
        return $null
    }
    $s = Complete-LarpGame $run
    Write-Host ''
    Write-Host (Format-RunSummary $s) -ForegroundColor $(if ($s.Crash) { 'Red' } else { 'Yellow' })
    if ($s.Crash) { Write-Host ('  ' + (T 'run.report')) -ForegroundColor Red }
    [pscustomobject]@{ Run = $run; Summary = $s }
}

function Write-History($g, [string]$testing, [string]$comboName = '') {
    $def = if ($g.Summary.Crash) { 'c' } else { 's' }
    $res = Read-Choice (T 'cli.howwas') $def @('s', 'n', 'c')
    $note = "$(Read-Host (T 'cli.note'))".Trim()
    Add-HistoryRow $g.Run $g.Summary (@{ s = 'ok'; n = 'problema'; c = 'crash' }[$res]) $note $testing $comboName
}

# --- Combinação --------------------------------------------------------------------------------------
function Show-Combo([string]$name, $set, $st) {
    Write-Host ''
    Write-Host ('=== ' + (T 'cli.combo.title' $name) + ' ===') -ForegroundColor Cyan
    Write-Host ('  {0,3} {1,-3} {2,-24} {3,-10} {4,-6} {5,-10} {6}' -f '#', '', 'flag', (T 'col.area'), (T 'col.risk'), (T 'col.status'), (T 'col.what')) -ForegroundColor DarkGray
    $groupColor = @{ base = 'Gray'; nova = 'Yellow'; cpu = 'Magenta'; 'opt-in' = 'White'; diag = 'DarkCyan' }
    $auto = Get-AutoIds @($set)
    for ($i = 0; $i -lt $R.Listed.Count; $i++) {
        $f = $R.Listed[$i]
        $box = if ($set -contains $f.Id) { '[x]' } elseif ($auto -contains $f.Id) { '[a]' } else { '[ ]' }
        $state = $st[$f.Id].State
        if (-not (Test-FlagSupported $f)) { $box = '---'; $state = 'ausente' }
        $color = if ($state -eq 'ausente') { 'DarkGray' } elseif ($state -eq 'reprovada') { 'DarkRed' } elseif ($state -eq 'aprovada') { 'Green' } else { $groupColor[$f.Group] }
        $extra = if ($f.Cache) { ' (' + (T 'col.recompiles') + ')' } else { '' }
        Write-Host ('  {0,3} {1,-3} {2,-24} {3,-10} {4,-6} {5,-10} {6}{7}' -f ($i + 1), $box, $f.Id, (T "area.short.$($f.Area)"), (Get-RiskText $f.Risk), (Get-StateText $state), (Get-FlagText $f 'Short'), $extra) -ForegroundColor $color
    }
    foreach ($f in $R.Forbidden) {
        Write-Host ('  {0,3} {1,-3} {2,-24} {3,-10} {4,-6} {5,-10} {6}' -f '-', '---', $f.Id, (T "area.short.$($f.Area)"), (Get-RiskText $f.Risk), '', (Get-FlagText $f 'Long')) -ForegroundColor DarkGray
    }
    $pend = Get-PendingOn $set $st
    if ($pend.Count -gt 1) { Write-Host ('  ' + (T 'warn.manypending' $pend.Count ($pend -join ', '))) -ForegroundColor Yellow }
    $next = Get-NextFlag $set $st
    if ($next) { Write-Host ('  ' + (T 'cli.next' ([array]::IndexOf($R.Listed, $next) + 1) $next.Id (Get-GroupText $next.Group) (Get-RiskText $next.Risk) (Get-FlagText $next 'Short'))) -ForegroundColor Cyan }
    else { Write-Host ('  ' + (T 'cli.nonext')) -ForegroundColor Cyan }
    Write-Host ('  ' + (T 'cli.combo.help1')) -ForegroundColor DarkGray
    Write-Host ('  ' + (T 'cli.combo.help2')) -ForegroundColor DarkGray
}

function Get-Listed([string]$n) {
    $i = 0
    if ([int]::TryParse($n, [ref]$i) -and $i -ge 1 -and $i -le $R.Listed.Count) { return $R.Listed[$i - 1] }
    Write-Host ('  ' + (T 'cli.number' $R.Listed.Count)) -ForegroundColor Yellow
    $null
}

function Set-Decision($set, $st, $f, [string]$ans) {
    if ($ans -eq 'p') { return }
    $note = "$(Read-Host (T 'cli.decisionnote'))".Trim()
    if ($ans -eq 'a') { $st[$f.Id] = @{ State = 'aprovada'; Note = $note }; $null = Set-FlagOn $set $f.Id }
    else { $st[$f.Id] = @{ State = 'reprovada'; Note = $note }; $null = Set-FlagOff $set $f.Id }
    Save-Status $st; Save-Combo $last.combo $set
    Write-Host ("  {0}: {1}" -f $f.Id, (Get-StateText $st[$f.Id].State)) -ForegroundColor Green
}

# Teste A/B de uma flag sobre a combinação: A sem ela, B com ela, alternando.
function Invoke-AB($set, $st, $f) {
    $rounds = 2
    $ans = "$(Read-Host (T 'cli.rounds'))".Trim()
    if ($ans -match '^[1-5]$') { $rounds = [int]$ans }
    $without = [System.Collections.Generic.List[string]]::new(); foreach ($x in $set) { if ($R.ById[$x].Var -ne $f.Var) { $without.Add($x) } }
    $with = [System.Collections.Generic.List[string]]::new($without); $null = Set-FlagOn $with $f.Id
    $envA = Get-FlagEnv @($without); $envB = Get-FlagEnv @($with)
    Write-Host ''
    Write-Host "=== A/B: $($f.Id) ===" -ForegroundColor Cyan
    Write-Host "  $(Get-FlagText $f 'Long')"
    if ($f.Doc) { Write-Host "  docs\$($f.Doc)" -ForegroundColor DarkGray }
    Write-Host ('  ' + (T 'ab.sameroute')) -ForegroundColor DarkGray
    $results = @()
    for ($i = 1; $i -le $rounds; $i++) {
        foreach ($side in 'A', 'B') {
            $envMap = if ($side -eq 'A') { $envA } else { $envB }
            $label = "A/B $($f.Id) - $side$i"
            $null = Read-Host (T "cli.round$side" "$side$i" $f.Id)
            $g = Invoke-Game $envMap $label
            if ($null -eq $g) { continue }
            $row = Write-History $g $f.Id $last.combo
            $results += [pscustomobject]@{ Lado = $side; Mediano = $g.Summary.Median; P99 = $g.Summary.P99; Travadas = $g.Summary.Hitches; Resultado = $row.Resultado }
        }
    }
    if ($results.Count -eq 0) { return }
    Write-Host ''
    Write-Host "=== A/B: $($f.Id) ===" -ForegroundColor Cyan
    foreach ($side in 'A', 'B') {
        $s = @($results | Where-Object { $_.Lado -eq $side })
        Write-Host ("  {0}: median {1} ms, p99 {2} ms, hitches {3}: {4}" -f $side, (Get-Avg $s.Mediano), (Get-Avg $s.P99), (Get-Avg $s.Travadas), (($s.Resultado) -join ', '))
    }
    $ra = @($results | Where-Object { $_.Lado -eq 'A' }); $rb = @($results | Where-Object { $_.Lado -eq 'B' })
    $v = Get-AbVerdict $ra.Mediano $rb.Mediano $rb.Resultado
    Write-Host ("  B vs A: {0} -> {1}" -f $(if ($null -ne $v.Delta) { '{0:+0.0;-0.0;0.0} %' -f $v.Delta } else { '-' }), (T "verdict.$($v.Key)")) -ForegroundColor Cyan
    $badB = @($results | Where-Object { $_.Lado -eq 'B' -and $_.Resultado -ne 'ok' }).Count
    Set-Decision $set $st $f (Read-Choice (T 'cli.decision') $(if ($badB -gt 0) { 'x' } else { 'a' }) @('a', 'x', 'p'))
}

# --- Execução ------------------------------------------------------------------------------------------
if ($Pick -in 'C', 'T') {
    $set = Read-Combo $last.combo
    $st = Read-Status
    while ($true) {
        if ($Pick -eq 'T') {
            $n = $last.ab
            if (-not $asked -or -not $n) {
                Show-Combo $last.combo $set $st
                $n = "$(Read-Host (T 'cli.abnumber' $last.ab))".Trim()
                if (-not $n) { $n = $last.ab }
            }
            if (-not $n) { Write-Host ('  ' + (T 'cli.noflag')) -ForegroundColor Yellow; break }
            $f = Get-Listed $n
            if (-not $f) { continue }
            $last.ab = $n; Save-RedlarpLast $last
            Invoke-AB $set $st $f
            break
        }
        if ($asked) { break }   # -Profile C sem perguntas: joga a combinação salva
        Show-Combo $last.combo $set $st
        $cmd = "$(Read-Host (T 'cli.command'))".Trim()
        $lc = $cmd.ToLowerInvariant()
        if ($lc -eq '') { break }
        if ($lc -eq 'q') { exit 0 }
        if ($lc -eq 'r') { $set.Clear(); foreach ($id in $R.StableIds) { $set.Add($id) }; Save-Combo $last.combo $set; continue }
        if ($lc -eq 'e') { Write-Host ('  ' + (T 'combo.exported' (Export-Combo $last.combo $set $st (Split-Path -Leaf (Get-LarpExePath $Exe)) $console))) -ForegroundColor Green; continue }
        if ($lc -eq 'p') { $next = Get-NextFlag $set $st; if ($next) { $null = Set-FlagOn $set $next.Id; Save-Combo $last.combo $set }; continue }
        if ($lc -eq 'l') {
            $names = @(Get-ComboNames)
            for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ("  {0}) {1}{2}" -f ($i + 1), $names[$i], $(if ($names[$i] -eq $last.combo) { ' *' })) }
            $k = 0
            if ([int]::TryParse("$(Read-Host (T 'cli.pickcombo'))", [ref]$k) -and $k -ge 1 -and $k -le $names.Count) {
                $last.combo = $names[$k - 1]; Save-RedlarpLast $last; $set = Read-Combo $last.combo
            }
            continue
        }
        if ($cmd -match '^[sS]\s+(.+)$') {
            $name = $Matches[1].Trim()
            if (-not (Test-ComboName $name)) { Write-Host ('  ' + (T 'combo.badname')) -ForegroundColor Yellow; continue }
            Save-Combo $name $set; $last.combo = $name; Save-RedlarpLast $last
            Write-Host ('  ' + (T 'combo.saved' $name)) -ForegroundColor Green
            continue
        }
        if ($lc -match '^(i|ab|a|x)\s+(\d+)$') {
            $f = Get-Listed $Matches[2]
            if (-not $f) { continue }
            switch ($Matches[1]) {
                'i' {
                    Write-Host ''
                    Write-Host "  $($f.Id)  ($($f.Var): on=$(if ($f.On) { $f.On } else { 'default' }), off=$(if ($f.Off) { $f.Off } else { 'default' }))" -ForegroundColor Cyan
                    Write-Host "  $(Get-AreaText $f.Area), $(Get-GroupText $f.Group), $(Get-RiskText $f.Risk)$(if ($f.Cache) { ', ' + (T 'col.recompiles') }), $(Get-StateText $st[$f.Id].State)$(if ($st[$f.Id].Note) { ': ' + $st[$f.Id].Note })"
                    Write-Host "  $(Get-FlagText $f 'Long')"
                    if ($f.Requires.Count) { Write-Host ('  ' + (T 'flag.requires' ($f.Requires -join ', '))) }
                    if ($f.With.Count) { Write-Host ('  ' + (T 'flag.with' ($f.With -join ', '))) }
                    if ($f.Doc) { Write-Host "  docs\$($f.Doc)" -ForegroundColor DarkGray }
                    $null = Read-Host (T 'cli.back')
                }
                'ab' { Invoke-AB $set $st $f }
                'a' { Set-Decision $set $st $f 'a' }
                'x' { Set-Decision $set $st $f 'x' }
            }
            continue
        }
        if ($lc -match '^\d+$') {
            $f = Get-Listed $lc
            if ($f) {
                if ($set -contains $f.Id) { $null = Set-FlagOff $set $f.Id } else { $null = Set-FlagOn $set $f.Id }
                Save-Combo $last.combo $set
            }
            continue
        }
        Write-Host ('  ' + (T 'cli.unknown')) -ForegroundColor Yellow
    }
    if ($Pick -eq 'T') { exit 0 }

    $envMap = Get-FlagEnv @($set)
    $testing = Get-PendingOn $set $st
    $label = "[C] $($last.combo)"
    $g = Invoke-Game $envMap $label
    if ($null -eq $g) { exit 0 }
    $row = Write-History $g ($testing -join ' ') $last.combo
    if ($testing.Count -eq 1) {
        $f = $R.ById[$testing[0]]
        Write-Host ''
        Write-Host (T 'cli.tested' $f.Id) -ForegroundColor Cyan
        Write-Host ('  ' + (T 'cli.approvehint')) -ForegroundColor DarkGray
        Set-Decision $set $st $f (Read-Choice (T 'cli.decision') $(if ($row.Resultado -eq 'ok') { 'a' } else { 'x' }) @('a', 'x', 'p'))
    } elseif ($testing.Count -gt 1 -and $row.Resultado -ne 'ok') {
        Write-Host (T 'warn.manypending' $testing.Count ($testing -join ', ')) -ForegroundColor Yellow
    }
    exit $g.Summary.Exit
}

$p = $R.Profiles | Where-Object { $_.Key -eq $Pick } | Select-Object -First 1
$envMap = Get-ProfileEnv $p
$label = "[$Pick] $(Get-ItemName $p)"
$g = Invoke-Game $envMap $label
if ($null -eq $g) { exit 0 }
$null = Write-History $g ''
exit $g.Summary.Exit
