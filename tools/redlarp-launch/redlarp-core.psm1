<#
    RedLarp: lógica comum do launcher (janela redlarp-gui.ps1 e CLI redlarp.ps1).

    Catálogo (redlarp-flags.psd1), textos pt-BR/en (redlarp-strings.psd1), estado em data\ (combinações,
    status das flags, última escolha), ambiente de cada partida, início do jogo e resumo do log.
    Nada aqui pergunta nada ao usuário: quem chama decide (Read-Host no CLI, botões na janela).
#>
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'

$script:R = $null

# ------------------------------------------------------------------------------------------ contexto
function Initialize-Redlarp {
    param([Parameter(Mandatory)][string]$Bin, [string]$Lang = '', [string]$Here = '')
    $bin = (Resolve-Path $Bin).Path
    if (-not $Here) { $Here = Split-Path -Parent $bin }
    $catalogFile = Join-Path $bin 'redlarp-flags.psd1'
    $stringsFile = Join-Path $bin 'redlarp-strings.psd1'
    foreach ($f in $catalogFile, $stringsFile) { if (-not (Test-Path $f)) { throw "missing $f" } }
    $cat = Import-PowerShellDataFile $catalogFile
    $str = Import-PowerShellDataFile $stringsFile

    $flags = @($cat.Flags)
    $byId = @{}
    foreach ($f in $flags) {
        foreach ($k in 'Requires', 'With') { if (-not $f.ContainsKey($k)) { $f[$k] = @() } }
        if (-not $f.ContainsKey('Advanced')) { $f.Advanced = $false }
        $byId[$f.Id] = $f
    }
    $r = [pscustomobject]@{
        Bin = $bin; Here = $Here; DataDir = (Join-Path $Here 'data'); Logs = (Join-Path $Here 'logs'); Docs = (Join-Path $Here 'docs')
        Flags = $flags; ById = $byId; Renamed = $(if ($cat.Renamed) { $cat.Renamed } else { @{} })
        Listed = @($flags | Where-Object { $_.Group -ne 'proibida' }); Forbidden = @($flags | Where-Object { $_.Group -eq 'proibida' })
        StableIds = @($flags | Where-Object { $_.Stable } | ForEach-Object { $_.Id })
        BuildIds = @($flags | Where-Object { $_.Group -in 'base', 'nova' } | ForEach-Object { $_.Id })
        Profiles = @($cat.Profiles); Series = @($cat.Series); Ignored = @($cat.Ignored)
        Strings = $str; Lang = 'en'; Mode = 'full'
        GameDir = ''; Title = ''; GameError = ''; Opt = $null
        ExeVars = $null; ExeVarsFor = ''; Machine = $null
        Cpu = ''; Zen5 = $false; Avx2 = $true; Variants = @(); PortableExe = (Join-Path $bin 'larp.exe')
    }
    $script:R = $r
    New-Item -ItemType Directory -Force $r.DataDir, $r.Logs | Out-Null

    $last = Read-RedlarpLast
    if (-not $Lang) { $Lang = $last.lang }
    if (-not $Lang -or $Lang -eq 'auto') { $Lang = if ((Get-UICulture).Name -like 'pt*') { 'pt-BR' } else { 'en' } }
    $r.Lang = if ($Lang -like 'pt*') { 'pt-BR' } else { 'en' }

    # O modo escolhido no botão vale (data\redlarp-last.txt sobrevive às atualizações); sem escolha, o do pacote.
    $modeFile = Join-Path $bin 'redlarp-mode.txt'
    if ($last.mode -in 'simple', 'full') { $r.Mode = $last.mode }
    elseif (Test-Path $modeFile) { if ((Get-Content $modeFile -TotalCount 1).Trim() -eq 'simple') { $r.Mode = 'simple' } }

    try { $r.Cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim() } catch { }
    $r.Zen5 = $r.Cpu -match 'Ryzen [3579] 9\d{3}' -or $r.Cpu -match 'Ryzen AI'
    try {
        if (-not ('RlNative.RlCpu' -as [type])) {
            Add-Type -Namespace RlNative -Name RlCpu -MemberDefinition '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint f);'
        }
        $r.Avx2 = [RlNative.RlCpu]::IsProcessorFeaturePresent(40)   # PF_AVX2_INSTRUCTIONS_AVAILABLE
    } catch { }
    Update-Variants

    Update-RedlarpGame | Out-Null
    $last2 = Read-RedlarpLast
    Update-ExeVars (Get-LarpExePath $last2.exe)
    $r
}

# ------------------------------------------------------------------------------------------ o que esta build lê
# As LARP_ que o larp.exe contém (os nomes ficam no binário como texto). Uma flag cuja variável não está lá
# não existe nesta build: aparece travada e não entra no ambiente. Lido uma vez por exe (cache em data\).
function Update-ExeVars([string]$Exe) {
    $r = $script:R
    if ($r.ExeVarsFor -eq $Exe) { return }
    $r.ExeVarsFor = $Exe; $r.ExeVars = $null
    if (-not $Exe -or -not (Test-Path $Exe)) { return }
    $item = Get-Item $Exe
    $key = "$($item.FullName)|$($item.Length)|$($item.LastWriteTimeUtc.Ticks)"
    $cache = Join-Path $r.DataDir 'redlarp-exe-vars.txt'
    $set = [System.Collections.Generic.HashSet[string]]::new()
    if ((Test-Path $cache) -and (Get-Content $cache -TotalCount 1 -Encoding UTF8) -eq $key) {
        foreach ($l in (Get-Content $cache -Encoding UTF8 | Select-Object -Skip 1)) { [void]$set.Add($l) }
    } else {
        try {
            $text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($item.FullName))
            foreach ($m in [regex]::Matches($text, 'LARP_[A-Z0-9_]+')) {
                # literais vizinhos sem separador: LARP_ALARP_B são duas
                foreach ($part in ($m.Value -split '(?=LARP_)')) { if ($part.Length -gt 6) { [void]$set.Add($part) } }
            }
        } catch { return }
        Set-Content -Path $cache -Encoding UTF8 -Value (@($key) + @($set | Sort-Object))
    }
    # Um exe falso ou estranho (quase nenhum nome): não dá para saber, então tudo vale.
    if ($set.Count -ge 20) { $r.ExeVars = $set }
}
function Test-FlagSupported($f) {
    $r = $script:R
    if ($null -eq $r.ExeVars) { return $true }
    $r.ExeVars.Contains($f.Var)
}
function Get-UnsupportedIds {
    @($script:R.Flags | Where-Object { -not (Test-FlagSupported $_) } | ForEach-Object { $_.Id })
}

# ------------------------------------------------------------------------------------------ a máquina
# GPU, driver, VRAM, CPU e RAM, para cada linha do histórico dizer onde rodou.
function Get-MachineInfo {
    $r = $script:R
    if ($r.Machine) { return $r.Machine }
    $m = [pscustomobject]@{ Gpu = ''; Driver = ''; VramGB = ''; Cpu = $r.Cpu; RamGB = '' }
    try {
        $vcs = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic Display|Remote|Virtual|Parsec|Meta' })
        $cls = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        $mem = @{}
        foreach ($k in (Get-ChildItem $cls -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
            $p = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ($p.DriverDesc -and $p.'HardwareInformation.qwMemorySize') { $mem[$p.DriverDesc] = [double]$p.'HardwareInformation.qwMemorySize' }
        }
        $best = $vcs | Sort-Object { if ($mem.ContainsKey($_.Name)) { $mem[$_.Name] } else { [double]$_.AdapterRAM } } -Descending | Select-Object -First 1
        if ($best) {
            $m.Gpu = $best.Name.Trim(); $m.Driver = $best.DriverVersion
            $bytes = if ($mem.ContainsKey($best.Name)) { $mem[$best.Name] } else { [double]$best.AdapterRAM }
            if ($bytes -gt 0) { $m.VramGB = [math]::Round($bytes / 1GB) }
        }
    } catch { }
    try { $m.RamGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch { }
    $r.Machine = $m
    $m
}

function Get-Redlarp { $script:R }

# Texto localizado: T <chave> arg0 arg1 ... (formato do -f). Cai para en e depois para a própria chave.
function T {
    param([string]$Key)   # sem [Parameter]: os argumentos de formato chegam em $args
    $s = $script:R.Strings
    $v = $null
    if ($s.ContainsKey($script:R.Lang) -and $s[$script:R.Lang].ContainsKey($Key)) { $v = $s[$script:R.Lang][$Key] }
    elseif ($s.en.ContainsKey($Key)) { $v = $s.en[$Key] }
    else { $v = $Key }
    if ($args.Count -gt 0) { return ($v -f $args) }
    $v
}

function Get-FlagText($f, [string]$Field) {
    if ($script:R.Lang -eq 'en' -and $f["${Field}En"]) { return $f["${Field}En"] }
    $f[$Field]
}
function Get-ItemName($item) { if ($script:R.Lang -eq 'en' -and $item.NameEn) { $item.NameEn } else { $item.Name } }
function Get-ItemAbout($item) { if ($script:R.Lang -eq 'en' -and $item.AboutEn) { $item.AboutEn } else { $item.About } }
function Get-RiskText([string]$risk) { T "risk.$risk" }
function Get-GroupText([string]$group) { T "group.$group" }
# Áreas na ordem em que aparecem agrupadas.
$script:AreaOrder = @('cpu', 'gpu', 'mem', 'shader', 'tex', 'visual', 'audio', 'fix', 'diag')
function Get-AreaOrder { $script:AreaOrder }
function Get-AreaText([string]$area) { T "area.$area" }
function Get-StateText([string]$state) { T "state.$state" }

# ------------------------------------------------------------------------------------------ jogo e opções
# Lê game-dir.txt e options.ini (como bin\launch.ps1). Devolve '' se está tudo certo, senão a mensagem.
function Update-RedlarpGame {
    $r = $script:R
    $r.GameError = ''
    $gameFile = Join-Path $r.Here 'game-dir.txt'
    if (-not (Test-Path $gameFile)) { $r.GameError = T 'err.nogamedir'; return $r.GameError }
    $r.GameDir = (Get-Content $gameFile -TotalCount 1).Trim()
    $r.Title = Join-Path $r.GameDir 'game_scarlett_master.exe'
    if (-not (Test-Path $r.Title)) { $r.GameError = T 'err.nogame' $r.Title; return $r.GameError }

    $ini = Join-Path $r.Here 'options.ini'
    $opt = @{ frame_rate = '60'; stream_budget = 'default'; fsr_fg_version = 'default' }
    if (Test-Path $ini) {
        foreach ($line in Get-Content $ini) {
            $t = ($line -replace '[;#].*$', '').Trim()
            if (-not $t) { continue }
            $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
            if ($null -eq $v -or -not $opt.ContainsKey($k)) { Write-Warning "${ini}: ignored, not an option of this version: $line"; continue }
            $opt[$k] = $v
        }
    }
    if ($opt['frame_rate'] -notin '30', '40', '60') { $r.GameError = "${ini}: frame_rate = 30, 40, 60 ($($opt['frame_rate']))" }
    elseif ($opt['stream_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') { $r.GameError = "${ini}: stream_budget = default | MB ($($opt['stream_budget']))" }
    elseif ($opt['fsr_fg_version'] -notmatch '^(default|[0-9]+(\.[0-9]+){0,2})$') { $r.GameError = "${ini}: fsr_fg_version = default | x.y ($($opt['fsr_fg_version']))" }
    $r.Opt = $opt
    $r.GameError
}

# ------------------------------------------------------------------------------------------ qual larp.exe
# Os programas que um pacote dev traz em bin\ (tools/build-dev.ps1). Measure = $false: o programa muda o que
# é medido (logs de depuração, profiler); serve para achar um crash ou um gargalo, não para comparar tempos.
$script:VariantDefs = @(
    @{ Id = 'release'; Files = @('larp.exe'); Needs = ''; Measure = $true }
    @{ Id = 'fast'; Files = @('larp-fast.exe'); Needs = 'avx2'; Measure = $true }
    @{ Id = 'zen5'; Files = @('larp-zen5.exe', 'larp-znver5.exe'); Needs = 'zen5'; Measure = $true }
    @{ Id = 'diag'; Files = @('larp-diag.exe'); Needs = ''; Measure = $false }
    @{ Id = 'tracy'; Files = @('larp-tracy.exe'); Needs = 'avx2'; Measure = $false }
)
function Update-Variants {
    $r = $script:R
    $r.Variants = @(foreach ($d in $script:VariantDefs) {
            $file = $d.Files | ForEach-Object { Join-Path $r.Bin $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
            if (-not $file) { continue }
            $ok = switch ($d.Needs) { 'avx2' { $r.Avx2 } 'zen5' { $r.Zen5 } default { $true } }
            [pscustomobject]@{ Id = $d.Id; Path = $file; File = (Split-Path -Leaf $file); Runs = [bool]$ok; Needs = $d.Needs; Measure = $d.Measure }
        })
}
function Get-Variant([string]$Id) { $script:R.Variants | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }
# Escolha antiga do redlarp-last.txt: znver5 -> zen5, portable -> release.
function Resolve-ExeChoice([string]$Choice) {
    switch ($Choice) { 'znver5' { 'zen5' } 'portable' { 'release' } '' { 'auto' } default { $Choice } }
}
# 'auto' = o mais rápido que roda nesta CPU e serve para medir: zen5, senão fast, senão larp.exe.
function Get-AutoVariant {
    foreach ($id in 'zen5', 'fast', 'release') { $v = Get-Variant $id; if ($v -and $v.Runs) { return $v } }
    $null
}
function Get-ExeVariant([string]$Choice) {
    $Choice = Resolve-ExeChoice $Choice
    $v = if ($Choice -ne 'auto') { Get-Variant $Choice }
    if (-not $v -or -not $v.Runs) { $v = Get-AutoVariant }
    $v
}
function Get-LarpExePath([string]$Choice) {
    $v = Get-ExeVariant $Choice
    if ($v) { $v.Path } else { $script:R.PortableExe }
}

# ------------------------------------------------------------------------------------------ última escolha
function Read-RedlarpLast {
    $file = Join-Path $script:R.DataDir 'redlarp-last.txt'
    $last = @{ profile = '1'; console = 'x'; exe = 'auto'; world = 'n'; intro = 'n'; ab = ''; combo = ''; lang = 'auto'; advanced = 'n'; series = ''; groupby = 'state'; area = ''; mode = '' }
    if (Test-Path $file) {
        foreach ($line in Get-Content $file -Encoding UTF8) {
            $k, $v = $line -split '=', 2
            if ($null -ne $v -and $last.ContainsKey($k.Trim())) { $last[$k.Trim()] = $v.Trim() }
        }
    }
    $last
}
function Save-RedlarpLast($last) {
    $file = Join-Path $script:R.DataDir 'redlarp-last.txt'
    Set-Content -Path $file -Encoding UTF8 -Value ($last.Keys | Sort-Object | ForEach-Object { "$_=$($last[$_])" })
}

# ------------------------------------------------------------------------------------------ flags e ambiente
function Resolve-Id([string]$id) {
    $id = $id.Trim()
    if ($script:R.Renamed.ContainsKey($id)) { return $script:R.Renamed[$id] }
    $id
}

# Liga uma flag no conjunto: desliga as que dividem a variável e liga as Requires. Devolve as ligadas por tabela.
# -Any: liga mesmo que o larp.exe atual não tenha a variável (ao ler uma combinação: ela não pode perder a flag
# só porque foi aberta com um programa mais antigo).
function Set-FlagOn($set, [string]$id, [switch]$Any) {
    $r = $script:R
    $f = $r.ById[$id]
    if (-not $f -or $f.Group -eq 'proibida' -or -not ($Any -or (Test-FlagSupported $f))) { return @() }
    foreach ($o in @($set)) { if ($o -ne $id -and $r.ById[$o].Var -eq $f.Var) { [void]$set.Remove($o) } }
    if (-not $set.Contains($id)) { $set.Add($id) }
    $added = @()
    foreach ($req in $f.Requires) {
        if (-not $set.Contains($req)) { $added += $req; $added += @(Set-FlagOn $set $req -Any:$Any) }
    }
    $added
}
# Desliga: também as que exigem esta (record-* sem join-wake não é o caso 2c/2d).
function Set-FlagOff($set, [string]$id) {
    $r = $script:R
    [void]$set.Remove($id)
    $removed = @()
    foreach ($o in @($set)) { if ($r.ById[$o].Requires -contains $id) { [void]$set.Remove($o); $removed += $o } }
    $removed
}

# As flags With puxadas automaticamente pelo conjunto (sem as que já estão nele).
function Get-AutoIds($onIds) {
    $r = $script:R
    $auto = @()
    foreach ($id in $onIds) { foreach ($w in $r.ById[$id].With) { if ($onIds -notcontains $w -and $auto -notcontains $w) { $auto += $w } } }
    $auto
}

# O ambiente de um conjunto de flags ligadas: por variável, o On da flag ligada; senão o Off da primeira que
# tem um. As With entram quando a variável delas não foi decidida por uma flag ligada.
function Get-FlagEnv($onIds, $Extra = $null) {
    $r = $script:R
    $onIds = @($onIds | Where-Object { $r.ById.ContainsKey($_) -and $r.ById[$_].Group -ne 'proibida' })
    $known = $r.ExeVars
    $all = @($onIds) + @(Get-AutoIds $onIds)
    $envMap = [ordered]@{}
    foreach ($var in ($r.Flags | ForEach-Object { $_.Var } | Select-Object -Unique)) {
        $same = @($r.Flags | Where-Object { $_.Var -eq $var })
        $on = @($same | Where-Object { $onIds -contains $_.Id })
        if ($on.Count -eq 0) { $on = @($same | Where-Object { $all -contains $_.Id }) }
        if ($on.Count -gt 0) { $v = $on[-1].On }
        else { $v = ($same | Where-Object { $_.Off } | Select-Object -First 1).Off }
        if ($v -and ($null -eq $known -or $known.Contains($var))) { $envMap[$var] = $v }
    }
    if ($Extra) { foreach ($k in $Extra.Keys) { $envMap[$k] = $Extra[$k] } }
    $envMap
}

function Get-NextFlag($set, $st) {
    $script:R.Flags | Where-Object { $_.Order -gt 0 -and $st[$_.Id].State -eq 'pendente' -and -not ($set -contains $_.Id) -and (Test-FlagSupported $_) } |
        Sort-Object { $_.Order } | Select-Object -First 1
}

function Get-PendingOn($set, $st) {
    @($set | Where-Object { $st[$_].State -eq 'pendente' -and $script:R.ById[$_].Group -ne 'diag' })
}

function Test-Recompile($envMap) {
    $r = $script:R
    $hit = @($r.Flags | Where-Object { $_.Cache -and $envMap.Contains($_.Var) -and $envMap[$_.Var] -eq $_.On -and $_.On })
    $off = @($r.Flags | Where-Object { $_.Cache -and $_.Off -and $envMap.Contains($_.Var) -and $envMap[$_.Var] -eq $_.Off })
    ($hit.Count + $off.Count) -gt 0
}

# ------------------------------------------------------------------------------------------ perfis e séries
function Get-ProfileIds($p) {
    $r = $script:R
    if ($p.Ids -eq 'stable') { $ids = @($r.StableIds) } elseif ($p.Ids) { $ids = @($p.Ids) } else { return $null }
    if ($p.Minus) { $ids = @($ids | Where-Object { $p.Minus -notcontains $_ }) }
    if ($p.Plus) { $ids += $p.Plus }
    $ids
}
function Get-ProfileEnv($p) {
    $ids = Get-ProfileIds $p
    if ($null -ne $ids) { return Get-FlagEnv $ids }
    $m = [ordered]@{}
    if ($p.Env) { foreach ($k in ($p.Env.Keys | Sort-Object)) { $m[$k] = $p.Env[$k] } }
    $m
}

# Passos de uma série sobre uma base (Ids). O primeiro é a própria base (lado A).
function Get-SeriesRuns($series, $baseIds, [switch]$AbEnv) {
    $r = $script:R
    $common = @{}
    if ($series.Env) { foreach ($k in $series.Env.Keys) { $common[$k] = $series.Env[$k] } }
    if ($AbEnv) { $common['LARP_TRAINER'] = '1' }
    $runs = @([pscustomobject]@{ Name = 'base'; Ids = @($baseIds); Env = (Get-FlagEnv $baseIds $common) })
    foreach ($s in $series.Steps) {
        $set = [System.Collections.Generic.List[string]]::new()
        foreach ($i in $baseIds) { $set.Add($i) }
        foreach ($i in @($s.Off)) { if ($i) { [void]$set.Remove($i) } }
        foreach ($i in @($s.On)) { if ($i) { $null = Set-FlagOn $set $i } }
        $extra = @{} + $common
        if ($s.Env) { foreach ($k in $s.Env.Keys) { $extra[$k] = $s.Env[$k] } }
        $runs += [pscustomobject]@{ Name = $s.Name; Ids = @($set); Env = (Get-FlagEnv @($set) $extra) }
    }
    $runs
}

# ------------------------------------------------------------------------------------------ combinações salvas
function Get-ComboDir { Join-Path $script:R.DataDir 'redlarp-combos' }
function Test-ComboName([string]$name) { $name -match '^[\p{L}\p{N} _.\-]{1,40}$' -and $name.Trim() -eq $name }

function Get-ComboNames {
    $dir = Get-ComboDir
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Force $dir | Out-Null
        $old = Join-Path $script:R.DataDir 'redlarp-combo.txt'   # versão anterior: uma combinação só
        $first = T 'combo.default'
        if (Test-Path $old) { Copy-Item $old (Join-Path $dir "$first.txt") }
        else { Save-Combo $first ([System.Collections.Generic.List[string]]::new([string[]]$script:R.StableIds)) }
    }
    $names = @(Get-ChildItem $dir -Filter *.txt | Sort-Object Name | ForEach-Object { $_.BaseName })
    if ($names.Count -eq 0) {
        $first = T 'combo.default'
        Save-Combo $first ([System.Collections.Generic.List[string]]::new([string[]]$script:R.StableIds))
        $names = @($first)
    }
    $names
}

# Uma combinação guarda só o que o testador mudou em relação ao Estável do catálogo. Tudo o que o arquivo não
# cita segue o catálogo da versão instalada: uma flag nova que entra ligada no Estável (base) vem ligada, uma
# que sai do Estável sai também, e uma flag removida do catálogo é ignorada. Arquivos antigos (lista completa)
# e exportados continuam valendo do mesmo jeito: o que citam vale, o que não citam vem do catálogo.
function Read-ComboFile([string]$path) {
    $r = $script:R
    $set = [System.Collections.Generic.List[string]]::new([string[]]$r.StableIds)
    foreach ($line in Get-Content $path -Encoding UTF8) {
        if ($line -match '^\s*#' -or -not $line.Trim()) { continue }
        # formato salvo: id=on|off ; formato exportado: id<TAB>on<TAB>status<TAB>nota
        if ($line -match '^\s*([\w\-]+)\s*=\s*(on|off)\s*$') { $id = Resolve-Id $Matches[1]; $v = $Matches[2] }
        elseif ($line -match '^([\w\-]+)\t(on|off)\b') { $id = Resolve-Id $Matches[1]; $v = $Matches[2] }
        else { continue }
        if (-not $r.ById.ContainsKey($id) -or $r.ById[$id].Group -eq 'proibida') { continue }
        if ($v -eq 'on') { $null = Set-FlagOn $set $id -Any } else { $null = Set-FlagOff $set $id }
    }
    , $set
}
function Read-Combo([string]$name) {
    $path = Join-Path (Get-ComboDir) "$name.txt"
    if (-not (Test-Path $path)) { return , ([System.Collections.Generic.List[string]]::new([string[]]$script:R.StableIds)) }
    Read-ComboFile $path
}
function Save-Combo([string]$name, $set) {
    $dir = Get-ComboDir
    New-Item -ItemType Directory -Force $dir | Out-Null
    $stable = $script:R.StableIds
    $lines = @('# redlarp-combo v2: so o que difere do Estavel; o resto segue o catalogo da versao instalada')
    $lines += @($script:R.Listed | Where-Object { ($set -contains $_.Id) -ne ($stable -contains $_.Id) } | ForEach-Object {
            "{0}={1}" -f $_.Id, $(if ($set -contains $_.Id) { 'on' } else { 'off' }) })
    Set-Content -Path (Join-Path $dir "$name.txt") -Encoding UTF8 -Value $lines
}
function Remove-Combo([string]$name) { Remove-Item -LiteralPath (Join-Path (Get-ComboDir) "$name.txt") -ErrorAction SilentlyContinue }
function Rename-Combo([string]$from, [string]$to) {
    Rename-Item -LiteralPath (Join-Path (Get-ComboDir) "$from.txt") -NewName "$to.txt"
}
function Import-Combo([string]$path, [string]$name) {
    $set = Read-ComboFile $path
    Save-Combo $name $set
    $set
}
function Export-Combo([string]$name, $set, $st, [string]$exeName, [string]$console) {
    $r = $script:R
    $safe = $name -replace '[^\w\-]', '_'
    $file = Join-Path $r.Logs ("redlarp-combo-{0}-{1}.txt" -f $safe, (Get-Date).ToString('yyyy-MM-dd'))
    $envMap = Get-FlagEnv @($set)
    $lines = @("# RedLarp: $name, $((Get-Date).ToString('yyyy-MM-dd HH:mm')) ($exeName, Series $($console.ToUpper()))", '',
        '# LARP_ (the rest stays at the build default)')
    $lines += $envMap.Keys | ForEach-Object { "$_=$($envMap[$_])" }
    $lines += @('', '# id, on/off, status, note')
    $lines += $r.Flags | ForEach-Object { "{0}`t{1}`t{2}`t{3}" -f $_.Id, $(if ($set -contains $_.Id) { 'on' } else { 'off' }), $st[$_.Id].State, $st[$_.Id].Note }
    Set-Content -Path $file -Encoding UTF8 -Value $lines
    $file
}

# ------------------------------------------------------------------------------------------ status das flags
function Read-Status {
    $r = $script:R
    $st = @{}
    foreach ($f in $r.Flags) { $st[$f.Id] = @{ State = $(if ($f.Group -in 'base', 'diag') { $f.Group } else { 'pendente' }); Note = '' } }
    $file = Join-Path $r.DataDir 'redlarp-flags-status.txt'
    if (Test-Path $file) {
        foreach ($line in Get-Content $file -Encoding UTF8) {
            $k, $rest = $line -split '=', 2
            if (-not $rest) { continue }
            $k = Resolve-Id $k
            if (-not $st.ContainsKey($k)) { continue }
            $s, $n = $rest -split '\|', 2
            $st[$k] = @{ State = $s.Trim(); Note = "$n".Trim() }
        }
    }
    $st
}
function Save-Status($st) {
    $r = $script:R
    Set-Content -Path (Join-Path $r.DataDir 'redlarp-flags-status.txt') -Encoding UTF8 -Value ($r.Flags | ForEach-Object { "{0}={1}|{2}" -f $_.Id, $st[$_.Id].State, $st[$_.Id].Note })
}

# ------------------------------------------------------------------------------------------ partida
# Ambiente base do bin\launch.ps1 + as flags. As LARP_ do shell são apagadas antes.
function Set-GameEnv($envMap, [bool]$World) {
    $r = $script:R
    Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:LARP_CACHE_DIR = Join-Path $r.Here 'cache'
    $env:LARP_DATA_DIR = $r.DataDir
    $env:LARP_FRAME_RATE = $r.Opt['frame_rate']
    $env:LARP_DLSS_PATH = Join-Path $r.Bin 'dlss'
    $env:LARP_FSR_PATH = Join-Path $r.Bin 'fsr'
    $env:LARP_DS_TRIGGERS = '1'
    $env:LARP_PROMPTS = 'auto'
    if ($r.Opt['fsr_fg_version'] -ne 'default') { $env:LARP_FSR_FG_VERSION = $r.Opt['fsr_fg_version'] }
    if ($World) { $env:LARP_WORLD_MENU = '1' }
    foreach ($k in $envMap.Keys) { Set-Item "env:$k" $envMap[$k] }
}

function Get-GameArgs([string]$Console, [bool]$Intro) {
    $r = $script:R
    $argv = @('run', "`"$($r.Title)`"", '--execute')
    if ($Console -eq 's') { $argv += @('--console', 'series-s') }
    if ($r.Opt['stream_budget'] -ne 'default') { $argv += @('--stream-budget', $r.Opt['stream_budget']) }
    $argv += '--'
    if (-not $Intro) { $argv += '-skipToIIS' }
    $argv
}

# Inicia o jogo sem esperar. Devolve o objeto da partida (Process é $null em dry run).
function Start-LarpGame($envMap, [string]$Label, [string]$Console, [bool]$World, [bool]$Intro, [string]$ExeChoice, [switch]$DryRun) {
    $r = $script:R
    if ($r.GameError) { throw $r.GameError }
    $exe = Get-LarpExePath $ExeChoice
    Update-ExeVars $exe
    if (-not $DryRun -and -not (Test-Path $exe)) { throw (T 'err.noexe' $exe) }
    Set-GameEnv $envMap $World
    $argv = Get-GameArgs $Console $Intro
    $log = Join-Path $r.Logs 'play.log'
    $run = [pscustomobject]@{ Label = $Label; Env = $envMap; Exe = $exe; Console = $Console; Log = $log; Started = (Get-Date); Process = $null; DryRun = [bool]$DryRun
        FullEnv = (Get-ChildItem env:LARP_* | Sort-Object Name | ForEach-Object { "{0}={1}" -f $_.Name, $_.Value }) }
    if ($DryRun) { return $run }
    Set-Location $r.Here
    $run.Process = Start-Process -FilePath $exe -ArgumentList $argv -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $run.Process.Handle
    $run
}

# Depois que o processo saiu: junta stderr no log e resume frametime e crash.
function Complete-LarpGame($run) {
    $log = $run.Log
    $exit = 0
    if ($run.Process) {
        $run.Process.WaitForExit()
        $exit = $run.Process.ExitCode
        if (Test-Path "$log.err") { Get-Content "$log.err" | Add-Content $log; Remove-Item -LiteralPath "$log.err" }
    }
    $s = [pscustomobject]@{ Exit = $exit; Minutes = [math]::Round(((Get-Date) - $run.Started).TotalMinutes, 1)
        Median = $null; P99 = $null; Hitches = $null; Crash = $false; CrashLine = ''; Log = $log; DryRun = $run.DryRun }
    if ($run.DryRun -or -not (Test-Path $log)) { return $s }
    $rx = 'over (\d+) frames: shortest [\d.]+ ms, median ([\d.]+), 95th percentile ([\d.]+), 99th ([\d.]+), longest ([\d.]+)'
    $crashRx = 'device removed|DEVICE_REMOVED|DEVICE_HUNG|887A000[5-7]|panicked at|unhandled exception'
    $crashLine = ''
    $all = foreach ($l in Get-Content $log) {
        $c = $l -replace '\x1b\[[0-9;]*m', ''
        if (-not $crashLine -and $c -match $crashRx) { $crashLine = $c.Trim() }
        $m = [regex]::Match($c, $rx)
        if ($m.Success) { [pscustomobject]@{ Median = [double]$m.Groups[2].Value; P99 = [double]$m.Groups[4].Value; Longest = [double]$m.Groups[5].Value } }
    }
    $rows = @($all | Select-Object -Skip 1)   # a primeira janela é o loading
    if ($rows.Count -gt 0) {
        $s.Median = ($rows.Median | Sort-Object)[[int][math]::Floor($rows.Count / 2)]
        $s.P99 = ($rows.P99 | Sort-Object)[[int][math]::Floor($rows.Count / 2)]
        $s.Hitches = @($rows | Where-Object { $_.Longest -gt 100 }).Count
    }
    $s.CrashLine = $crashLine
    $s.Crash = ($exit -ne 0 -or $crashLine -ne '')
    $s
}

function Format-RunSummary($s) {
    if ($s.DryRun) { return T 'run.dryrun' }
    $text = if ($null -ne $s.Median) {
        T 'run.summary' $s.Median ([math]::Round(1000 / [math]::Max($s.Median, 0.1))) $s.P99 $s.Hitches $s.Minutes
    } else { T 'run.nosummary' $s.Minutes }
    if ($s.Crash) { $text += "`n" + (T 'run.crash' $s.Exit $s.CrashLine) }
    $text
}

# ------------------------------------------------------------------------------------------ histórico
$script:HistoryColumns = 'Data', 'Perfil', 'Combinacao', 'Serie', 'Testando', 'Flags', 'Exe', 'Console', 'Minutos', 'MedianoMs', 'P99Ms', 'Travadas100ms', 'Saida', 'Resultado', 'Nota',
    'Gpu', 'Driver', 'VramGB', 'Cpu', 'RamGB'

function Get-HistoryFile { Join-Path $script:R.Logs 'combo-historico.csv' }

# Resultado: ok | problema | crash | '' (não informado).
function Add-HistoryRow($run, $s, [string]$Result, [string]$Note, [string]$Testing = '', [string]$Combo = '', [string]$Series = '') {
    $file = Get-HistoryFile
    $row = [pscustomobject][ordered]@{
        Data = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Perfil = $run.Label; Combinacao = $Combo; Serie = $Series; Testando = $Testing
        Flags = (($run.Env.Keys | ForEach-Object { "$_=$($run.Env[$_])" }) -join ' ')
        Exe = (Split-Path -Leaf $run.Exe); Console = $run.Console.ToUpper(); Minutos = $s.Minutes
        MedianoMs = $s.Median; P99Ms = $s.P99; Travadas100ms = $s.Hitches; Saida = $s.Exit; Resultado = $Result; Nota = $Note
        Gpu = ''; Driver = ''; VramGB = ''; Cpu = ''; RamGB = ''
    }
    $m = Get-MachineInfo
    foreach ($k in 'Gpu', 'Driver', 'VramGB', 'Cpu', 'RamGB') { $row.$k = $m.$k }
    # Um histórico de versão anterior (sem as colunas novas) é regravado com elas.
    if (Test-Path $file) {
        $header = @(((Get-Content $file -TotalCount 1 -Encoding UTF8) -replace '"', '') -split ',')
        if (@($script:HistoryColumns | Where-Object { $header -notcontains $_ }).Count) {
            $old = @(Import-Csv $file -Encoding UTF8)
            $old | Select-Object $script:HistoryColumns | Export-Csv -Path $file -NoTypeInformation -Encoding UTF8
        }
    }
    $row | Export-Csv -Path $file -Append -NoTypeInformation -Encoding UTF8
    $row
}
function Read-History {
    $file = Get-HistoryFile
    if (-not (Test-Path $file)) { return @() }
    @(Import-Csv $file -Encoding UTF8)
}

# Média de uma coluna, ignorando vazios.
function Get-Avg($xs) {
    $v = @($xs | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { [double]$_ })
    if ($v.Count) { [math]::Round(($v | Measure-Object -Average).Average, 2) } else { $null }
}

# Veredito de um lado/passo contra a referência (A ou base): medianos das rodadas de cada um.
# Menor é melhor. Devolve @{ Delta (%, B contra A); Key ('better'|'worse'|'noise'|'oneround'|'problem'|'ref') }.
function Get-AbVerdict($refMedians, $medians, $results, [switch]$IsRef) {
    if ($IsRef) { return @{ Delta = $null; Key = 'ref' } }
    if (@($results | Where-Object { $_ -in 'crash', 'problema' }).Count) { $key = 'problem' } else { $key = $null }
    $a = @($refMedians | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { [double]$_ })
    $b = @($medians | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { [double]$_ })
    if (-not $a.Count -or -not $b.Count) { return @{ Delta = $null; Key = $(if ($key) { $key } else { 'oneround' }) } }
    $ma = ($a | Measure-Object -Average).Average; $mb = ($b | Measure-Object -Average).Average
    $delta = [math]::Round(($mb - $ma) / [math]::Max($ma, 0.001) * 100, 1)
    if ($key) { return @{ Delta = $delta; Key = $key } }
    if ($a.Count -lt 2 -or $b.Count -lt 2) { return @{ Delta = $delta; Key = 'oneround' } }
    $sd = { param($xs) $m0 = ($xs | Measure-Object -Average).Average; [math]::Sqrt((($xs | ForEach-Object { ($_ - $m0) * ($_ - $m0) }) | Measure-Object -Sum).Sum / ($xs.Count - 1)) }
    $noise = [math]::Max((& $sd $a), (& $sd $b)) / [math]::Max($ma, 0.001) * 100
    if ([math]::Abs($delta) -le [math]::Max($noise, 1.0)) { return @{ Delta = $delta; Key = 'noise' } }
    @{ Delta = $delta; Key = $(if ($delta -lt 0) { 'better' } else { 'worse' }) }
}

# Abre o markdown de uma flag (Doc = 'arquivo seção'). Devolve o caminho ou $null.
function Get-DocPath([string]$Doc) {
    if (-not $Doc) { return $null }
    $file = ($Doc -split ' ', 2)[0] -replace '^docs\\', ''
    $p = Join-Path $script:R.Docs $file
    if (Test-Path $p) { return $p }
    $null
}

Export-ModuleMember -Function *
