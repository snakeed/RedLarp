<#
.SYNOPSIS
    RedLarp: escolhe um perfil (ou monta uma combinação de flags LARP_) a cada início, joga e registra o resultado.

.DESCRIPTION
    Iniciado pelo redlarp.cmd na pasta Larp. Inicia o jogo como o bin\launch.ps1 (game-dir.txt, options.ini,
    cache\, data\, logs\play.log) mais as flags do perfil escolhido. bin\launch.ps1, series-x.cmd e
    series-s.cmd continuam funcionando como antes.

    Perfis:
      1 Estável        a combinação de menor risco desta build (comece por aqui)
      2 Recomendado    a build como vem, com todos os padrões dela
      3 Seguro         as mudanças de GPU da 1.3.0 desligadas (se o Estável cair)
      4 Folhagem off   só o fix de folhagem AMD desligado (se a placa cair com ele)
      5 Captura crash  Estável + DRED: um crash de placa é descrito no log
      6 Medir GPU      Estável + tempo da placa por tipo de trabalho no log
      C Combinação     o Estável mais as flags que você aprovou: liga uma por vez, joga, registra
      T Teste A/B      uma flag desligada (A) contra ligada (B), em rodadas alternadas

    As flags, com descrição, risco e a seção do markdown de cada uma, estão em bin\redlarp-flags.psd1.
    Os planos de A/B completos estão em docs\ no pacote.

    Arquivos:
      data\redlarp-last.txt          respostas da última vez (Enter repete)
      data\redlarp-combo.txt         flags ligadas na sua combinação
      data\redlarp-flags-status.txt  aprovada / reprovada / pendente de cada flag, com nota
      logs\combo-historico.csv       uma linha por partida: flags, frametime, resultado, nota
      logs\redlarp-combo-<data>.txt  combinação exportada (comando "e")

.EXAMPLE
    redlarp.cmd
    redlarp.cmd -Profile 1 -SeriesS
    redlarp.cmd -Profile C -DryRun
#>
[CmdletBinding()]
param(
    [ValidatePattern('^(|[1-6]|[cCtT])$')]
    [Alias('Profile')]
    [string]$Pick = '',
    [switch]$SeriesS,
    [switch]$SeriesX,
    [switch]$WorldMenu,
    [switch]$Intro,
    [ValidateSet('', 'auto', 'portable', 'znver5')]
    [string]$Exe = '',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
$here = Split-Path -Parent $bin
$dataDir = Join-Path $here 'data'
$logs = Join-Path $here 'logs'

# --- Catálogo de flags ------------------------------------------------------------
$catalogFile = Join-Path $bin 'redlarp-flags.psd1'
if (-not (Test-Path $catalogFile)) { throw "sem $catalogFile (ele vem no pacote ao lado deste script)" }
$flags = @((Import-PowerShellDataFile $catalogFile).Flags)
$byId = @{}
foreach ($f in $flags) { $byId[$f.Id] = $f }
$listed = @($flags | Where-Object { $_.Group -ne 'proibida' })   # numerados no menu, 1..N
$forbidden = @($flags | Where-Object { $_.Group -eq 'proibida' })

# O ambiente de um conjunto de flags ligadas: por variável, o valor On da flag ligada; senão o Off
# da primeira que tem um (as que dividem a variável, como as duas de LARP_DENORMALS, se excluem).
function Get-FlagEnv([string[]]$onIds) {
    $envMap = [ordered]@{}
    foreach ($var in ($flags | ForEach-Object { $_.Var } | Select-Object -Unique)) {
        $same = @($flags | Where-Object { $_.Var -eq $var })
        $on = @($same | Where-Object { $onIds -contains $_.Id })
        if ($on.Count -gt 0) { $v = $on[-1].On }
        else { $v = ($same | Where-Object { $_.Off } | Select-Object -First 1).Off }
        if ($v) { $envMap[$var] = $v }
    }
    $envMap
}
$stableIds = @($flags | Where-Object { $_.Stable } | ForEach-Object { $_.Id })

# --- Estado: combinação e status ---------------------------------------------------
New-Item -ItemType Directory -Force $dataDir, $logs | Out-Null
$comboFile = Join-Path $dataDir 'redlarp-combo.txt'
$statusFile = Join-Path $dataDir 'redlarp-flags-status.txt'
$historyFile = Join-Path $logs 'combo-historico.csv'

function Read-Combo {
    $set = [System.Collections.Generic.List[string]]::new()
    if (Test-Path $comboFile) {
        foreach ($line in Get-Content $comboFile -Encoding UTF8) {
            $k, $v = $line -split '=', 2
            if ($v -and $v.Trim() -eq 'on' -and $byId.ContainsKey($k.Trim()) -and $byId[$k.Trim()].Group -ne 'proibida') { $set.Add($k.Trim()) }
        }
    } else { foreach ($id in $stableIds) { $set.Add($id) } }
    , $set
}
function Save-Combo($set) {
    Set-Content -Path $comboFile -Encoding UTF8 -Value ($listed | ForEach-Object { "{0}={1}" -f $_.Id, $(if ($set -contains $_.Id) { 'on' } else { 'off' }) })
}
function Read-Status {
    $st = @{}
    foreach ($f in $flags) { $st[$f.Id] = @{ State = $(if ($f.Group -in 'base', 'diag') { $f.Group } else { 'pendente' }); Note = '' } }
    if (Test-Path $statusFile) {
        foreach ($line in Get-Content $statusFile -Encoding UTF8) {
            $k, $rest = $line -split '=', 2
            if (-not $rest -or -not $st.ContainsKey($k.Trim())) { continue }
            $s, $n = $rest -split '\|', 2
            $st[$k.Trim()] = @{ State = $s.Trim(); Note = "$n".Trim() }
        }
    }
    $st
}
function Save-Status($st) {
    Set-Content -Path $statusFile -Encoding UTF8 -Value ($flags | ForEach-Object { "{0}={1}|{2}" -f $_.Id, $st[$_.Id].State, $st[$_.Id].Note })
}
function Set-FlagOn($set, [string]$id) {
    $f = $byId[$id]
    foreach ($o in @($set)) { if ($o -ne $id -and $byId[$o].Var -eq $f.Var) { [void]$set.Remove($o) } }
    if (-not $set.Contains($id)) { $set.Add($id) }
}

# A próxima flag a testar: a primeira (por Order) pendente e desligada.
function Get-NextFlag($set, $st) {
    $flags | Where-Object { $_.Order -gt 0 -and $st[$_.Id].State -eq 'pendente' -and -not ($set -contains $_.Id) } |
        Sort-Object { $_.Order } | Select-Object -First 1
}

# --- Perfis ------------------------------------------------------------------------
$profiles = [ordered]@{
    '1' = @{ Name = 'Estável'; About = 'a combinação de menor risco desta build (comece por aqui)'; Ids = $stableIds }
    '2' = @{ Name = 'Recomendado'; About = 'a build como vem, com todos os padrões dela'; Env = @{} }
    '3' = @{ Name = 'Seguro'; About = 'mudanças de GPU da 1.3.0 desligadas (se o Estável cair)'
             Env = @{ LARP_KILLS_GO_ON = '0'; LARP_SCOPED_COPY_BARRIER = '0'; LARP_OVERBUDGET_RECLAIM = '0'; LARP_DETILE_DEFER = '0'; LARP_FRAME_SPIN_US = '0'; LARP_DENORMALS = 'keep' } }
    '4' = @{ Name = 'Folhagem off'; About = 'Estável sem o fix de folhagem AMD (se a placa cair com ele)'; Ids = @($stableIds | Where-Object { $_ -ne 'kills-go-on' }) }
    '5' = @{ Name = 'Captura de crash'; About = 'Estável + DRED: um crash de placa é descrito no log'; Ids = $stableIds + 'dred' }
    '6' = @{ Name = 'Medir GPU'; About = 'Estável + tempo da placa por tipo de trabalho no log'; Ids = $stableIds + 'card-times' }
    'C' = @{ Name = 'Minha combinação'; About = 'Estável + as flags que você liga e aprova, uma por vez'; Combo = $true }
    'T' = @{ Name = 'Teste A/B'; About = 'uma flag desligada (A) contra ligada (B), rodadas alternadas'; AB = $true }
}

# --- Última escolha ------------------------------------------------------------------
$lastFile = Join-Path $dataDir 'redlarp-last.txt'
$last = @{ profile = '1'; console = 'x'; exe = 'auto'; world = 'n'; ab = '' }
if (Test-Path $lastFile) {
    foreach ($line in Get-Content $lastFile) {
        $k, $v = $line -split '=', 2
        if ($v -and $last.ContainsKey($k.Trim())) { $last[$k.Trim()] = $v.Trim() }
    }
}
if (-not $profiles.Contains($last['profile'].ToUpper())) { $last['profile'] = '1' }

# --- Jogo e options.ini (como bin\launch.ps1) ------------------------------------------
$gameFile = Join-Path $here 'game-dir.txt'
if (-not (Test-Path $gameFile)) { throw 'sem game-dir.txt: rode configure.cmd primeiro' }
$gameDir = (Get-Content $gameFile -TotalCount 1).Trim()
$title = Join-Path $gameDir 'game_scarlett_master.exe'
if (-not (Test-Path $title)) { throw "jogo não encontrado em ${title}: rode configure.cmd de novo" }

$ini = Join-Path $here 'options.ini'
$opt = @{ frame_rate = '60'; stream_budget = 'default'; fsr_fg_version = 'default' }
if (Test-Path $ini) {
    foreach ($line in Get-Content $ini) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t) { continue }
        $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $v -or -not $opt.ContainsKey($k)) { Write-Warning "${ini}: ignorado, não é opção desta versão: $line"; continue }
        $opt[$k] = $v
    }
}
if ($opt['frame_rate'] -notin '30', '40', '60') { throw "${ini}: frame_rate é 30, 40 ou 60, não $($opt['frame_rate'])" }
if ($opt['stream_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') { throw "${ini}: stream_budget é default ou MB (ex.: 2000), não $($opt['stream_budget'])" }
if ($opt['fsr_fg_version'] -notmatch '^(default|[0-9]+(\.[0-9]+){0,2})$') { throw "${ini}: fsr_fg_version é default ou uma versão (ex.: 3.1), não $($opt['fsr_fg_version'])" }

# --- Qual larp.exe -----------------------------------------------------------------------
# bin\larp-znver5.exe (só no pacote znver5) é para AMD Zen 5 (Ryzen 9000, Ryzen AI 300) e fecha em qualquer outro.
$cpu = ''
try { $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim() } catch { }
$zen5 = $cpu -match 'Ryzen [3579] 9\d{3}' -or $cpu -match 'Ryzen AI'
$portableExe = Join-Path $bin 'larp.exe'
$znverExe = Join-Path $bin 'larp-znver5.exe'
$hasZnver = Test-Path $znverExe

function Read-Choice([string]$prompt, [string]$default, [string[]]$allowed) {
    do {
        $ans = "$(Read-Host "$prompt [$($default.ToUpper())]")".Trim().ToLowerInvariant()
        if (-not $ans) { $ans = $default.ToLowerInvariant() }
        if ($ans -notin $allowed) { Write-Host "  Digite $($allowed -join ' ou ')." -ForegroundColor Yellow }
    } until ($ans -in $allowed)
    $ans
}

# --- Menu de perfis ------------------------------------------------------------------------
$asked = $Pick -ne ''
if (-not $asked) {
    Write-Host ''
    Write-Host '=== RedLarp - escolha um perfil ===' -ForegroundColor Cyan
    foreach ($n in $profiles.Keys) {
        $p = $profiles[$n]
        $mark = if ($n -eq $last['profile'].ToUpper()) { '*' } else { ' ' }
        Write-Host ("  {0}[{1}] {2,-18} {3}" -f $mark, $n, $p.Name, $p.About)
    }
    Write-Host '  (* = última vez; Enter repete. Ctrl+C sai.)' -ForegroundColor DarkGray
    $Pick = Read-Choice 'Perfil' $last['profile'] @('1', '2', '3', '4', '5', '6', 'c', 't')
}
$Pick = $Pick.ToUpper()
$chosen = $profiles[$Pick]

if ($SeriesS) { $console = 's' } elseif ($SeriesX) { $console = 'x' }
elseif ($asked) { $console = $last['console'] }
else { $console = Read-Choice 'Console: X = Xbox Series X, S = Series S (placas de 6-12 GB)' $last['console'] @('x', 's') }

if (-not $Exe) {
    $Exe = $last['exe']
    if ($hasZnver -and $zen5 -and -not $asked) {
        $def = if ($Exe -eq 'portable') { 'p' } else { 'z' }
        $ans = Read-Choice 'Programa: Z = feito para o seu Zen 5 (mais rápido), P = portável' $def @('z', 'p')
        $Exe = if ($ans -eq 'p') { 'portable' } else { 'znver5' }
    }
}
$useZnver = $hasZnver -and $zen5 -and $Exe -ne 'portable'
if ($Exe -eq 'znver5' -and -not $useZnver) {
    Write-Warning "larp-znver5.exe precisa de um AMD Zen 5 e do pacote znver5 ($cpu): roda o larp.exe portável."
}
$larpExe = if ($useZnver) { $znverExe } else { $portableExe }
if (-not (Test-Path $larpExe)) { throw "sem $larpExe" }

if ($WorldMenu) { $world = 'y' }
elseif ($asked) { $world = $last['world'] }
else { $world = Read-Choice 'World menu no F10 (clima, hora, veículo/jogador): Y = sim, N = não' $last['world'] @('y', 'n') }

function Save-Last {
    Set-Content -Path $lastFile -Encoding ASCII -Value @(
        "profile=$Pick", "console=$console", "exe=$(if ($Exe -in 'portable', 'znver5') { $Exe } else { 'auto' })", "world=$world", "ab=$($last['ab'])")
}
Save-Last

# --- Uma partida ---------------------------------------------------------------------------
# Inicia o jogo com $envMap por cima do ambiente base e devolve o resumo: frametime e se caiu.
function Invoke-Game($envMap, [string]$label) {
    Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:LARP_CACHE_DIR = Join-Path $here 'cache'
    $env:LARP_DATA_DIR = $dataDir
    $env:LARP_FRAME_RATE = $opt['frame_rate']
    $env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
    $env:LARP_FSR_PATH = Join-Path $bin 'fsr'
    $env:LARP_DS_TRIGGERS = '1'
    $env:LARP_PROMPTS = 'auto'
    if ($opt['fsr_fg_version'] -ne 'default') { $env:LARP_FSR_FG_VERSION = $opt['fsr_fg_version'] }
    if ($world -eq 'y') { $env:LARP_WORLD_MENU = '1' }
    foreach ($k in $envMap.Keys) { Set-Item "env:$k" $envMap[$k] }

    $argv = @('run', "`"$title`"", '--execute')
    if ($console -eq 's') { $argv += @('--console', 'series-s') }
    if ($opt['stream_budget'] -ne 'default') { $argv += @('--stream-budget', $opt['stream_budget']) }
    $argv += '--'
    if (-not $Intro) { $argv += '-skipToIIS' }

    $log = Join-Path $logs 'play.log'
    Write-Host ''
    Write-Host ("perfil:   {0}" -f $label) -ForegroundColor Cyan
    Write-Host "jogo:     $title, como Xbox Series $($console.ToUpper())"
    Write-Host "programa: $larpExe"
    Write-Host "opções:   $($opt['frame_rate']) fps, stream budget $($opt['stream_budget']), FSR FG $($opt['fsr_fg_version']), world menu $(if ($world -eq 'y') { 'on' } else { 'off' })"
    Write-Host "log:      $log"
    if ($envMap.Count -eq 0) { Write-Host '  (nenhuma flag: os padrões da build)' -ForegroundColor DarkGray }
    foreach ($k in $envMap.Keys) { Write-Host ("  {0}={1}" -f $k, $envMap[$k]) -ForegroundColor DarkGray }
    $recompile = @($flags | Where-Object { $_.Cache -and $envMap.Contains($_.Var) -and $envMap[$_.Var] -eq $_.On -and $_.On })
    if ($recompile.Count -gt 0 -or ($envMap.Contains('LARP_KILLS_GO_ON') -or $envMap.Contains('LARP_HEAP_FIRST_LANE'))) {
        Write-Host '  Algumas flags mudam a tradução de shaders: a primeira partida com elas recompila.' -ForegroundColor Yellow
    }
    if ($DryRun) {
        Write-Host 'dry run: o jogo não é iniciado.' -ForegroundColor Yellow
        Get-ChildItem env:LARP_* | Sort-Object Name | ForEach-Object { Write-Host ("{0}={1}" -f $_.Name, $_.Value) -ForegroundColor DarkGray }
        return $null
    }

    Set-Location $here
    $started = Get-Date
    $p = Start-Process -FilePath $larpExe -ArgumentList $argv -NoNewWindow -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $p.Handle
    $p.WaitForExit()
    if (Test-Path "$log.err") {
        Get-Content "$log.err" | Add-Content $log
        Remove-Item -LiteralPath "$log.err"
    }

    # Frametime: as linhas de janela do log (a primeira, do loading, fica de fora).
    $rx = 'over (\d+) frames: shortest [\d.]+ ms, median ([\d.]+), 95th percentile ([\d.]+), 99th ([\d.]+), longest ([\d.]+)'
    $crashRx = 'device removed|DEVICE_REMOVED|DEVICE_HUNG|887A000[5-7]|panicked at|unhandled exception'
    $crashLine = ''
    $all = foreach ($l in Get-Content $log) {
        $c = $l -replace '\x1b\[[0-9;]*m', ''
        if (-not $crashLine -and $c -match $crashRx) { $crashLine = $c.Trim() }
        $m = [regex]::Match($c, $rx)
        if ($m.Success) { [pscustomobject]@{ Median = [double]$m.Groups[2].Value; P99 = [double]$m.Groups[4].Value; Longest = [double]$m.Groups[5].Value } }
    }
    $rows = @($all | Select-Object -Skip 1)
    $r = [pscustomobject]@{ Exit = $p.ExitCode; Minutes = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
        Median = $null; P99 = $null; Hitches = $null; Crash = ($p.ExitCode -ne 0 -or $crashLine -ne ''); CrashLine = $crashLine; Log = $log }
    if ($rows.Count -gt 0) {
        $r.Median = ($rows.Median | Sort-Object)[[int][math]::Floor($rows.Count / 2)]
        $r.P99 = ($rows.P99 | Sort-Object)[[int][math]::Floor($rows.Count / 2)]
        $r.Hitches = @($rows | Where-Object { $_.Longest -gt 100 }).Count
        Write-Host ''
        Write-Host ("partida: frame mediano {0} ms (~{1} fps), p99 típico {2} ms, {3} trechos com travada > 100 ms, {4} min" -f `
            $r.Median, [math]::Round(1000 / [math]::Max($r.Median, 0.1)), $r.P99, $r.Hitches, $r.Minutes) -ForegroundColor Yellow
    }
    if ($r.Crash) {
        Write-Host ''
        Write-Host "O jogo terminou com código $($p.ExitCode)$(if ($crashLine) { ": $crashLine" })" -ForegroundColor Red
        Write-Host '  Para reportar: bin\larp.exe zip-logs nesta pasta (revise o zip antes de enviar) e diga o perfil e as flags.' -ForegroundColor Red
    }
    $r
}

# Pergunta como foi e grava a linha no histórico.
function Write-History($r, [string]$label, $envMap, [string]$testing) {
    $def = if ($r.Crash) { 'c' } else { 's' }
    $res = Read-Choice 'Como foi? S = rodou bem, N = problema (visual, stutter, áudio), C = crash' $def @('s', 'n', 'c')
    $note = "$(Read-Host 'Nota (opcional, Enter pula)')".Trim()
    $row = [pscustomobject]@{
        Data = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Perfil = $label; Testando = $testing
        Flags = (($envMap.Keys | ForEach-Object { "$_=$($envMap[$_])" }) -join ' ')
        Exe = Split-Path -Leaf $larpExe; Console = $console.ToUpper(); Minutos = $r.Minutes
        MedianoMs = $r.Median; P99Ms = $r.P99; Travadas100ms = $r.Hitches; Saida = $r.Exit
        Resultado = @{ s = 'ok'; n = 'problema'; c = 'crash' }[$res]; Nota = $note
    }
    $row | Export-Csv -Path $historyFile -Append -NoTypeInformation -Encoding UTF8
    $row
}

# --- Montar combinação ------------------------------------------------------------------------
function Show-Combo($set, $st) {
    Write-Host ''
    Write-Host '=== Minha combinação (parte do Estável; [x] = ligada) ===' -ForegroundColor Cyan
    Write-Host ('  {0,3} {1,-3} {2,-22} {3,-7} {4,-6} {5,-10} {6}' -f '#', '', 'flag', 'grupo', 'risco', 'status', 'o que faz') -ForegroundColor DarkGray
    $groupColor = @{ base = 'Gray'; nova = 'Yellow'; 'opt-in' = 'White'; diag = 'DarkCyan' }
    for ($i = 0; $i -lt $listed.Count; $i++) {
        $f = $listed[$i]
        $box = if ($set -contains $f.Id) { '[x]' } else { '[ ]' }
        $state = $st[$f.Id].State
        $color = if ($state -eq 'reprovada') { 'DarkRed' } elseif ($state -eq 'aprovada') { 'Green' } else { $groupColor[$f.Group] }
        $extra = if ($f.Cache) { ' (recompila)' } else { '' }
        Write-Host ('  {0,3} {1,-3} {2,-22} {3,-7} {4,-6} {5,-10} {6}{7}' -f ($i + 1), $box, $f.Id, $f.Group, $f.Risk, $state, $f.Short, $extra) -ForegroundColor $color
    }
    foreach ($f in $forbidden) {
        Write-Host ('  {0,3} {1,-3} {2,-22} {3,-7} {4,-6} {5,-10} {6}' -f '-', '---', $f.Id, 'proibida', $f.Risk, 'travada', $f.Long) -ForegroundColor DarkGray
    }
    $pend = @($set | Where-Object { $st[$_].State -eq 'pendente' -and $byId[$_].Group -ne 'diag' })
    if ($pend.Count -gt 1) {
        Write-Host ("  Atenção: {0} flags pendentes ligadas ({1}). Se der problema, não dá para saber qual." -f $pend.Count, ($pend -join ', ')) -ForegroundColor Yellow
    }
    $next = Get-NextFlag $set $st
    if ($next) {
        Write-Host ("  Próxima sugerida: {0} {1} ({2}, risco {3}) - {4}" -f ([array]::IndexOf($listed, $next) + 1), $next.Id, $next.Group, $next.Risk, $next.Short) -ForegroundColor Cyan
    } else { Write-Host '  Nenhuma flag pendente para sugerir.' -ForegroundColor Cyan }
    Write-Host '  <n> liga/desliga · i <n> detalhes · p liga a próxima · ab <n> teste A/B · a <n> aprova · x <n> reprova' -ForegroundColor DarkGray
    Write-Host '  r volta ao Estável · e exporta · Enter joga com esta combinação · q sai' -ForegroundColor DarkGray
}

function Get-Listed([string]$n) {
    $i = 0
    if ([int]::TryParse($n, [ref]$i) -and $i -ge 1 -and $i -le $listed.Count) { return $listed[$i - 1] }
    Write-Host "  Número de 1 a $($listed.Count)." -ForegroundColor Yellow
    $null
}

function Export-Combo($set, $st) {
    $file = Join-Path $logs ("redlarp-combo-{0}.txt" -f (Get-Date).ToString('yyyy-MM-dd'))
    $envMap = Get-FlagEnv @($set)
    $lines = @("# RedLarp: combinação exportada em $((Get-Date).ToString('yyyy-MM-dd HH:mm')) ($(Split-Path -Leaf $larpExe), Series $($console.ToUpper()))", '',
        '# Variáveis (o que esta combinação define; o resto fica no padrão da build)')
    $lines += $envMap.Keys | ForEach-Object { "$_=$($envMap[$_])" }
    $lines += @('', '# Flags: id, ligada, status, nota')
    $lines += $flags | ForEach-Object { "{0}`t{1}`t{2}`t{3}" -f $_.Id, $(if ($set -contains $_.Id) { 'on' } else { 'off' }), $st[$_.Id].State, $st[$_.Id].Note }
    Set-Content -Path $file -Encoding UTF8 -Value $lines
    Write-Host "  Exportada: $file (mande este arquivo para virar o perfil Recomendado da próxima build)" -ForegroundColor Green
}

# Teste A/B de uma flag sobre a combinação: A sem ela, B com ela, alternando.
function Invoke-AB($set, $st, $f) {
    $rounds = 2
    $ans = "$(Read-Host "Rodadas de cada lado [2]")".Trim()
    if ($ans -match '^[1-5]$') { $rounds = [int]$ans }
    $without = [System.Collections.Generic.List[string]]::new(); foreach ($x in $set) { if ($byId[$x].Var -ne $f.Var) { $without.Add($x) } }
    $with = [System.Collections.Generic.List[string]]::new($without); Set-FlagOn $with $f.Id
    $envA = Get-FlagEnv @($without); $envB = Get-FlagEnv @($with)
    Write-Host ''
    Write-Host "=== Teste A/B: $($f.Id) ===" -ForegroundColor Cyan
    Write-Host "  $($f.Long)"
    if ($f.Doc) { Write-Host "  Plano completo: docs\$($f.Doc)" -ForegroundColor DarkGray }
    Write-Host '  Mesma rota e mesmo save em todas as rodadas (ex.: volta de carro no centro, ~2 min).' -ForegroundColor DarkGray
    $results = @()
    for ($i = 1; $i -le $rounds; $i++) {
        foreach ($side in 'A', 'B') {
            $envMap = if ($side -eq 'A') { $envA } else { $envB }
            $label = "A/B $($f.Id) - $side$i ($(if ($side -eq 'A') { 'sem' } else { 'com' }) a flag)"
            $null = Read-Host "Rodada $side$i ($(if ($side -eq 'A') { 'SEM' } else { 'COM' }) $($f.Id)): Enter inicia"
            $r = Invoke-Game $envMap $label
            if ($null -eq $r) { continue }
            $row = Write-History $r $label $envMap $f.Id
            $results += [pscustomobject]@{ Lado = $side; Mediano = $r.Median; P99 = $r.P99; Travadas = $r.Hitches; Resultado = $row.Resultado }
        }
    }
    if ($results.Count -eq 0) { return }
    Write-Host ''
    Write-Host "=== Resultado A/B: $($f.Id) ===" -ForegroundColor Cyan
    foreach ($side in 'A', 'B') {
        $s = @($results | Where-Object { $_.Lado -eq $side })
        $avg = { param($xs) $v = @($xs | Where-Object { $null -ne $_ }); if ($v.Count) { [math]::Round(($v | Measure-Object -Average).Average, 2) } else { '-' } }
        Write-Host ("  {0} ({1}): mediano {2} ms, p99 {3} ms, travadas {4}, resultados: {5}" -f $side, $(if ($side -eq 'A') { 'sem' } else { 'com' }),
            (& $avg $s.Mediano), (& $avg $s.P99), (& $avg $s.Travadas), (($s.Resultado) -join ', '))
    }
    $badB = @($results | Where-Object { $_.Lado -eq 'B' -and $_.Resultado -ne 'ok' }).Count
    $def = if ($badB -gt 0) { 'x' } else { 'a' }
    $ans = Read-Choice 'Decisão: A = aprovar (entra na combinação), X = reprovar, P = deixar pendente' $def @('a', 'x', 'p')
    Set-Decision $set $st $f $ans
}

function Set-Decision($set, $st, $f, [string]$ans) {
    if ($ans -eq 'p') { return }
    $note = "$(Read-Host 'Nota da decisão (opcional)')".Trim()
    if ($ans -eq 'a') { $st[$f.Id] = @{ State = 'aprovada'; Note = $note }; Set-FlagOn $set $f.Id }
    else { $st[$f.Id] = @{ State = 'reprovada'; Note = $note }; [void]$set.Remove($f.Id) }
    Save-Status $st; Save-Combo $set
    Write-Host ("  {0}: {1}" -f $f.Id, $st[$f.Id].State) -ForegroundColor Green
}

# --- Execução ----------------------------------------------------------------------------------
if ($chosen.Combo -or $chosen.AB) {
    $set = Read-Combo
    $st = Read-Status
    while ($true) {
        if ($chosen.AB) {
            $n = $last['ab']
            if (-not $asked -or -not $n) {
                Show-Combo $set $st
                $n = "$(Read-Host "Número da flag para o teste A/B [$($last['ab'])]")".Trim()
                if (-not $n) { $n = $last['ab'] }
            }
            if (-not $n) { Write-Host '  Nenhuma flag escolhida.' -ForegroundColor Yellow; break }
            $f = Get-Listed $n
            if (-not $f) { continue }
            $last['ab'] = $n; Save-Last
            Invoke-AB $set $st $f
            break
        }
        if ($asked) { break }   # -Profile C sem perguntas: joga a combinação salva
        Show-Combo $set $st
        $cmd = "$(Read-Host 'Comando')".Trim().ToLowerInvariant()
        if ($cmd -eq '') { break }
        if ($cmd -eq 'q') { exit 0 }
        if ($cmd -eq 'r') { $set.Clear(); foreach ($id in $stableIds) { $set.Add($id) }; Save-Combo $set; continue }
        if ($cmd -eq 'e') { Export-Combo $set $st; continue }
        if ($cmd -eq 'p') { $next = Get-NextFlag $set $st; if ($next) { Set-FlagOn $set $next.Id; Save-Combo $set }; continue }
        if ($cmd -match '^(i|ab|a|x)\s+(\d+)$') {
            $f = Get-Listed $Matches[2]
            if (-not $f) { continue }
            switch ($Matches[1]) {
                'i' {
                    Write-Host ''
                    Write-Host "  $($f.Id)  ($($f.Var): ligada=$(if ($f.On) { $f.On } else { 'padrão da build' }), desligada=$(if ($f.Off) { $f.Off } else { 'padrão da build' }))" -ForegroundColor Cyan
                    Write-Host "  grupo $($f.Group), risco $($f.Risk)$(if ($f.Cache) { ', recompila shaders' }), status $($st[$f.Id].State)$(if ($st[$f.Id].Note) { ': ' + $st[$f.Id].Note })"
                    Write-Host "  $($f.Long)"
                    if ($f.Doc) { Write-Host "  A/B completo: docs\$($f.Doc)" -ForegroundColor DarkGray }
                    $null = Read-Host 'Enter volta'
                }
                'ab' { Invoke-AB $set $st $f }
                'a' { Set-Decision $set $st $f 'a' }
                'x' { Set-Decision $set $st $f 'x' }
            }
            continue
        }
        if ($cmd -match '^\d+$') {
            $f = Get-Listed $cmd
            if ($f) {
                if ($set -contains $f.Id) { [void]$set.Remove($f.Id) } else { Set-FlagOn $set $f.Id }
                Save-Combo $set
            }
            continue
        }
        Write-Host '  Comando não reconhecido.' -ForegroundColor Yellow
    }
    if ($chosen.AB) { exit 0 }

    $envMap = Get-FlagEnv @($set)
    $testing = @($set | Where-Object { $st[$_].State -eq 'pendente' -and $byId[$_].Group -ne 'diag' })
    $r = Invoke-Game $envMap "[C] Minha combinação"
    if ($null -eq $r) { exit 0 }
    $row = Write-History $r '[C] Minha combinação' $envMap ($testing -join ' ')
    if ($testing.Count -eq 1) {
        $f = $byId[$testing[0]]
        $def = if ($row.Resultado -eq 'ok') { 'a' } else { 'x' }
        Write-Host ''
        Write-Host "Esta partida testou $($f.Id) (a única pendente ligada)." -ForegroundColor Cyan
        Write-Host '  Aprove só depois de uma sessão longa (30+ min) ou de um A/B; P deixa pendente para jogar mais.' -ForegroundColor DarkGray
        Set-Decision $set $st $f (Read-Choice 'A = aprovar, X = reprovar (sai da combinação), P = pendente' $def @('a', 'x', 'p'))
    } elseif ($testing.Count -gt 1 -and $row.Resultado -ne 'ok') {
        Write-Host "Mais de uma flag pendente ligada ($($testing -join ', ')): desligue todas menos uma e repita." -ForegroundColor Yellow
    }
    exit $r.Exit
}

if ($chosen.Ids) { $envMap = Get-FlagEnv @($chosen.Ids) } else { $envMap = [ordered]@{}; foreach ($k in $chosen.Env.Keys) { $envMap[$k] = $chosen.Env[$k] } }
$label = "[$Pick] $($chosen.Name)"
$r = Invoke-Game $envMap $label
if ($null -eq $r) { exit 0 }
$null = Write-History $r $label $envMap ''
exit $r.Exit
