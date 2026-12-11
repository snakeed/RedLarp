<#
.SYNOPSIS
    Testes A/B das flags (Fases 2, 3 e 4) a partir da pasta do pacote, por menu ou -Case.

.DESCRIPTION
    SUBSTITUIDO pelo launcher (redlarp.cmd, aba Teste A/B > Uma serie): os casos 2a..4-dred vivem agora
    em tools\redlarp-launch\redlarp-flags.psd1 (Series) com os mesmos nomes e o mesmo ambiente, conferidos
    por tools\redlarp-launch\test-catalog.ps1. Este script fica para reproduzir os numeros de 2026-12-09
    (que foram medidos com LARP_TRAINER=1, LARP_WORLD_MENU=1 e LARP_CPU_REPORT=1 em todos os casos).

    Copie para a pasta do pacote (ao lado de bin\, game-dir.txt e options.ini) e rode por
    ab-fase2.cmd. O ambiente base e o mesmo do bin\launch.ps1: as LARP_* do shell sao
    apagadas e so as do caso entram. Cada execucao grava logs\ab-<caso>-<exe>-<data>.log e,
    ao sair, imprime um resumo dos tempos entre apresentacoes e o acrescenta a
    logs\ab-resumo.csv, para comparar os casos lado a lado.

    Executaveis (-Exe):
      ideal     bin\larp.exe           build ideal: perfil fast (LTO fat), target-cpu=znver5
      portable  bin\larp-portable.exe  build de release normal (a que vai no zip de teste)
      <caminho> qualquer outro larp.exe (deve ficar em bin\, ao lado de shader-replace\)

.EXAMPLE
    .\ab-fase2.ps1
    .\ab-fase2.ps1 -Case base -Exe portable
    .\ab-fase2.ps1 -Case 4-kills-off
#>
[CmdletBinding()]
param(
    [ValidateSet("", "base", "ideal", "report",
        "2a-boost", "2b-prime", "2b-joinwake", "2c-recprio-above", "2d-recprio-high", "2d-xma-high",
        "3a-off", "3a-const", "3a-deny", "3a-full", "3b-off", "3b-shared", "3b-dred",
        "4-kills-off", "4-copybarrier-old", "4-antilag-off", "4-scoped-off", "4-reclaim-off",
        "4-detile-off", "4-uniform", "4-dred")]
    [string]$Case = "",

    [string]$Exe = "",

    [switch]$WithoutBoost,
    [switch]$Intro,
    [switch]$SeriesS
)

$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$bin = Join-Path $here 'bin'

$gameFile = Join-Path $here 'game-dir.txt'
if (-not (Test-Path $gameFile)) { throw 'no game-dir.txt: run configure.cmd first' }
$gameDir = (Get-Content $gameFile -TotalCount 1).Trim()
$title = Join-Path $gameDir 'game_scarlett_master.exe'
if (-not (Test-Path $title)) { throw "no game at ${title}: run configure.cmd again" }

$cases = [ordered]@{
    '1'  = @('base', 'padroes da build, igual ao launch.ps1 (referencia)')
    '2'  = @('ideal', 'preset recomendado: padroes + antilag2=on (ver LEIA-ME)')
    '3'  = @('report', 'JOIN_WAKE=report + RECORD_PRIORITY=report (so diagnostico)')
    '--2' = 'Fase 2 (prioridades de threads)'
    '4'  = @('2a-boost', 'PRIORITY_BOOST=keep')
    '5'  = @('2b-prime', 'JOIN_WAKE=1, sem boost')
    '6'  = @('2b-joinwake', 'PRIORITY_BOOST=keep + JOIN_WAKE=1')
    '7'  = @('2c-recprio-above', '2b + RECORD_PRIORITY=above')
    '8'  = @('2d-recprio-high', '2b + RECORD_PRIORITY=1 + XMA_PRIORITY=1')
    '9'  = @('2d-xma-high', '2b + RECORD_PRIORITY=1 + XMA_PRIORITY=2')
    '--3' = 'Fase 3 (root signatures AMD e tabelas compartilhadas)'
    '10' = @('3a-off', 'ROOT_CONSTANTS_FIRST=0 + ROOT_DENY_UNUSED=0')
    '11' = @('3a-const', 'so ROOT_CONSTANTS_FIRST')
    '12' = @('3a-deny', 'so ROOT_DENY_UNUSED')
    '13' = @('3a-full', 'ambos ligados (padrao AMD)')
    '14' = @('3b-off', '3A + SHARED_TABLES=0 (padrao)')
    '15' = @('3b-shared', '3A + SHARED_TABLES=1 (experimental)')
    '16' = @('3b-dred', '3A + SHARED_TABLES=1 + D3D12_DRED=1')
    '--4' = 'Fase 4 (v1.3.0 redlarp.2: PRs novos e ports do sousa; cada caso desliga um padrao)'
    '17' = @('4-kills-off', 'KILLS_GO_ON=0: sem a correcao da folhagem (#3535); RECOMPILA shaders')
    '18' = @('4-copybarrier-old', 'COPY_ENHANCED_BARRIER=1: barreira antiga da fila de copia (#2593); pode travar')
    '19' = @('4-antilag-off', 'ANTILAG2=off: compara com o Anti-Lag 2 consertado (#5248)')
    '20' = @('4-scoped-off', 'SCOPED_COPY_BARRIER=0: barreiras de copia cheias (port 7aa8d050)')
    '21' = @('4-reclaim-off', 'OVERBUDGET_RECLAIM=0: sem liberar memoria acima do orcamento (port 58e14ea6)')
    '22' = @('4-detile-off', 'DETILE_DEFER=0: detile na thread que coloca a textura')
    '23' = @('4-uniform', 'UNIFORM_LOADS=1: leituras uniformes em registradores escalares; RECOMPILA shaders')
    '24' = @('4-dred', 'padroes + D3D12_DRED=1 (para capturar um travamento da placa)')
}

if (-not $Case) {
    Write-Host ""
    Write-Host "=== Testes A/B - escolha o caso ===" -ForegroundColor Cyan
    foreach ($k in $cases.Keys) {
        if ($k -like '--*') { Write-Host "  --- $($cases[$k]) ---" -ForegroundColor DarkCyan; continue }
        Write-Host ("  [{0,2}] {1,-18} {2}" -f $k, $cases[$k][0], $cases[$k][1])
    }
    Write-Host "  [ 0] Sair"
    Write-Host ""
    $choice = (Read-Host "Numero do caso").Trim()
    if ($choice -eq '0' -or -not $choice) { exit 0 }
    if (-not $cases.Contains($choice) -or $choice -like '--*') { throw "Opcao invalida: $choice" }
    $Case = $cases[$choice][0]

    if ($Case -in '2c-recprio-above', '2d-recprio-high', '2d-xma-high') {
        $ans = (Read-Host "Incluir PRIORITY_BOOST=keep? [S/n]").Trim()
        if ($ans -match '^[nN]') { $WithoutBoost = $true }
    }
    if (-not $Exe -and (Test-Path (Join-Path $bin 'larp-portable.exe'))) {
        $ans = (Read-Host "Executavel: [1] ideal (bin\larp.exe, znver5)  [2] portable (bin\larp-portable.exe) [1]").Trim()
        if ($ans -eq '2') { $Exe = 'portable' }
    }
}

switch ($Exe) {
    { $_ -in '', 'ideal' } { $exeName = 'ideal'; $larpExe = Join-Path $bin 'larp.exe' }
    'portable' { $exeName = 'portable'; $larpExe = Join-Path $bin 'larp-portable.exe' }
    default { $larpExe = (Resolve-Path $Exe).Path; $exeName = [IO.Path]::GetFileNameWithoutExtension($larpExe) }
}
if (-not (Test-Path $larpExe)) { throw "larp.exe nao encontrado em $larpExe" }

$ini = Join-Path $here 'options.ini'
$opt = @{ frame_rate = '60'; stream_budget = 'default'; fsr_fg_version = 'default' }
if (Test-Path $ini) {
    foreach ($line in Get-Content $ini) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t) { continue }
        $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $v -or -not $opt.ContainsKey($k)) { continue }
        $opt[$k] = $v
    }
}

# Ambiente base identico ao bin\launch.ps1.
Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
$env:LARP_CACHE_DIR = Join-Path $here 'cache'
$env:LARP_DATA_DIR = Join-Path $here 'data'
$env:LARP_FRAME_RATE = $opt['frame_rate']
$env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
$env:LARP_FSR_PATH = Join-Path $bin 'fsr'
$env:LARP_DS_TRIGGERS = '1'
$env:LARP_PROMPTS = 'auto'
$env:LARP_TRAINER = '1'
$env:LARP_CPU_REPORT = '1'
$env:LARP_WORLD_MENU = '1'
if ($opt['fsr_fg_version'] -ne 'default') { $env:LARP_FSR_FG_VERSION = $opt['fsr_fg_version'] }

function Set-Phase2([string]$rec, [string]$xma) {
    if (-not $WithoutBoost) { $env:LARP_PRIORITY_BOOST = 'keep' }
    $env:LARP_JOIN_WAKE = '1'
    $env:LARP_RECORD_PRIORITY = $rec
    if ($xma) { $env:LARP_XMA_PRIORITY = $xma }
}

switch ($Case) {
    'base' { }
    'ideal' {
        # Tudo o que ja e padrao nesta build fica como esta (3A, copias, reclaim, detile,
        # KILLS_GO_ON, barreira de copia separada na AMD). As flags das Fases 2 e 3B nao
        # mostraram ganho fora do ruido nos logs de 2026-12-09 e ficam desligadas.
        $env:LARP_ANTILAG2 = 'on'
    }
    'report' { $env:LARP_JOIN_WAKE = 'report'; $env:LARP_RECORD_PRIORITY = 'report' }
    '2a-boost' { $env:LARP_PRIORITY_BOOST = 'keep' }
    '2b-prime' { $env:LARP_JOIN_WAKE = '1' }
    '2b-joinwake' { $env:LARP_PRIORITY_BOOST = 'keep'; $env:LARP_JOIN_WAKE = '1' }
    '2c-recprio-above' { Set-Phase2 'above' '' }
    '2d-recprio-high' { Set-Phase2 '1' '1' }
    '2d-xma-high' { Set-Phase2 '1' '2' }
    '3a-off' { $env:LARP_ROOT_CONSTANTS_FIRST = '0'; $env:LARP_ROOT_DENY_UNUSED = '0' }
    '3a-const' { $env:LARP_ROOT_CONSTANTS_FIRST = '1'; $env:LARP_ROOT_DENY_UNUSED = '0' }
    '3a-deny' { $env:LARP_ROOT_CONSTANTS_FIRST = '0'; $env:LARP_ROOT_DENY_UNUSED = '1' }
    '3a-full' { $env:LARP_ROOT_CONSTANTS_FIRST = '1'; $env:LARP_ROOT_DENY_UNUSED = '1' }
    '3b-off' { $env:LARP_SHARED_TABLES = '0' }
    '3b-shared' { $env:LARP_SHARED_TABLES = '1' }
    '3b-dred' { $env:LARP_SHARED_TABLES = '1'; $env:LARP_D3D12_DRED = '1' }
    '4-kills-off' { $env:LARP_KILLS_GO_ON = '0' }
    '4-copybarrier-old' { $env:LARP_COPY_ENHANCED_BARRIER = '1' }
    '4-antilag-off' { $env:LARP_ANTILAG2 = 'off' }
    '4-scoped-off' { $env:LARP_SCOPED_COPY_BARRIER = '0' }
    '4-reclaim-off' { $env:LARP_OVERBUDGET_RECLAIM = '0' }
    '4-detile-off' { $env:LARP_DETILE_DEFER = '0' }
    '4-uniform' { $env:LARP_UNIFORM_LOADS = '1' }
    '4-dred' { $env:LARP_D3D12_DRED = '1' }
}

# Resumo dos tempos entre apresentacoes (linhas "times between presents" do log).
function Get-PresentSummary([string]$path) {
    $rx = 'over (\d+) frames: shortest [\d.]+ ms, median ([\d.]+), 95th percentile ([\d.]+), 99th ([\d.]+), longest ([\d.]+)'
    $rows = foreach ($l in Get-Content $path) {
        $m = [regex]::Match(($l -replace '\x1b\[[0-9;]*m', ''), $rx)
        if ($m.Success) {
            [pscustomobject]@{
                Frames = [int]$m.Groups[1].Value; Median = [double]$m.Groups[2].Value
                P95 = [double]$m.Groups[3].Value; P99 = [double]$m.Groups[4].Value; Longest = [double]$m.Groups[5].Value
            }
        }
    }
    # A primeira janela (carregamento) fica de fora.
    $rows = @($rows | Select-Object -Skip 1)
    if ($rows.Count -eq 0) { return $null }
    $p99 = @($rows.P99 | Sort-Object)
    [pscustomobject]@{
        Windows   = $rows.Count
        Frames    = ($rows | Measure-Object Frames -Sum).Sum
        MedianMs  = [math]::Round((($rows.Median | Sort-Object)[[int]($rows.Count / 2)]), 1)
        MeanP95   = [math]::Round(($rows | Measure-Object P95 -Average).Average, 1)
        MedianP99 = [math]::Round($p99[[int]($p99.Count / 2)], 1)
        P99Over20 = @($rows | Where-Object { $_.P99 -gt 20 }).Count
        Hitch50   = @($rows | Where-Object { $_.Longest -gt 50 }).Count
        Hitch100  = @($rows | Where-Object { $_.Longest -gt 100 }).Count
        Longest   = ($rows | Measure-Object Longest -Maximum).Maximum
    }
}

$logs = Join-Path $here 'logs'
New-Item -ItemType Directory -Force $env:LARP_CACHE_DIR, $env:LARP_DATA_DIR, $logs | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$caseLog = Join-Path $logs "ab-$Case-$exeName-$stamp.log"

Push-Location $here
try {
    $args_ = @('run', "`"$title`"", '--execute')
    if ($SeriesS) { $args_ += @('--console', 'series-s') }
    if ($opt['stream_budget'] -ne 'default') { $args_ += @('--stream-budget', $opt['stream_budget']) }
    $args_ += '--'
    if (-not $Intro) { $args_ += '-skipToIIS' }

    Write-Host ""
    Write-Host "=== A/B: $Case ($exeName) ===" -ForegroundColor Cyan
    Write-Host "exe:  $larpExe"
    Write-Host "game: $title"
    Write-Host "log:  $caseLog"
    Get-ChildItem env:LARP_* | Sort-Object Name | ForEach-Object {
        Write-Host ("  {0}={1}" -f $_.Name, $_.Value) -ForegroundColor DarkGray
    }
    if ($Case -in '4-kills-off', '4-uniform') {
        Write-Host "  aviso: este caso muda a traducao de shaders; o primeiro inicio recompila." -ForegroundColor Yellow
    }

    $p = Start-Process -FilePath $larpExe -ArgumentList $args_ -NoNewWindow -PassThru `
        -RedirectStandardOutput $caseLog -RedirectStandardError "$caseLog.err"
    $null = $p.Handle
    $p.WaitForExit()
    if (Test-Path "$caseLog.err") {
        Get-Content "$caseLog.err" | Add-Content $caseLog
        Remove-Item -LiteralPath "$caseLog.err"
    }

    $s = Get-PresentSummary $caseLog
    if ($s) {
        Write-Host ""
        Write-Host ("resumo: {0} janelas, {1} quadros | mediana {2} ms | p95 medio {3} | p99 mediano {4} | janelas p99>20ms {5} | picos >50ms {6}, >100ms {7} | maior {8} ms" -f `
            $s.Windows, $s.Frames, $s.MedianMs, $s.MeanP95, $s.MedianP99, $s.P99Over20, $s.Hitch50, $s.Hitch100, $s.Longest) -ForegroundColor Yellow
        $csv = Join-Path $logs 'ab-resumo.csv'
        [pscustomobject]@{
            Data = $stamp; Caso = $Case; Exe = $exeName; Saida = $p.ExitCode
            Janelas = $s.Windows; Quadros = $s.Frames; MedianaMs = $s.MedianMs; P95Medio = $s.MeanP95
            P99Mediano = $s.MedianP99; JanelasP99Acima20 = $s.P99Over20; Picos50 = $s.Hitch50; Picos100 = $s.Hitch100
            MaiorMs = $s.Longest; Log = (Split-Path $caseLog -Leaf)
        } | Export-Csv -Path $csv -Append -NoTypeInformation -Encoding UTF8
        Write-Host "resumo acrescentado a $csv"
    }
    Write-Host "exit $($p.ExitCode) | log: $caseLog" -ForegroundColor Green
    exit $p.ExitCode
}
finally {
    Pop-Location
}
