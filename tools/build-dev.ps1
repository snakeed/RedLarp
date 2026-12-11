<#
.SYNOPSIS
    Compila os programas de um pacote dev do RedLarp e junta em target\dev-variants\.

.DESCRIPTION
    Cada programa sai da mesma árvore, com o mesmo código; muda só como foi compilado:

      larp.exe        release (LTO thin), x86-64 genérico       a build do zip oficial; referência dos A/B
      larp-fast.exe   perfil fast (LTO fat), x86-64-v3 (AVX2)   Intel Haswell+ e qualquer Ryzen
      larp-zen5.exe   perfil fast, target-cpu=znver5            só Ryzen 9000 / Ryzen AI 300
      larp-diag.exe   perfil diag + feature diagnostics         logs de depuração, captura, stacks; não mede
      larp-tracy.exe  perfil tracy + feature tracy              só com -Variants ...,tracy; não mede

    Cada um tem a própria pasta em target\ (os RUSTFLAGS diferentes não recompilam o outro a cada vez).
    Depois: PACKAGE_LAUNCHER=1 tools/package-test.sh <nome>  (pega target\dev-variants\ sozinho).

.EXAMPLE
    .\tools\build-dev.ps1
.EXAMPLE
    .\tools\build-dev.ps1 -Variants release,fast,zen5,diag,tracy
.EXAMPLE
    .\tools\build-dev.ps1 -SkipBuild     # só junta o que já está compilado
#>
[CmdletBinding()]
param(
    [string[]]$Variants = @('release', 'fast', 'zen5', 'diag'),
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Stop'

# Profile, RUSTFLAGS, features, pasta de target (relativa a target\) e o nome no pacote.
$defs = [ordered]@{
    release = @{ Profile = 'release'; Cpu = ''; Features = ''; Dir = ''; Out = 'larp.exe' }
    fast    = @{ Profile = 'fast'; Cpu = 'x86-64-v3'; Features = ''; Dir = ''; Out = 'larp-fast.exe' }
    zen5    = @{ Profile = 'fast'; Cpu = 'znver5'; Features = ''; Dir = 'zen5'; Out = 'larp-zen5.exe' }
    diag    = @{ Profile = 'diag'; Cpu = ''; Features = 'diagnostics'; Dir = ''; Out = 'larp-diag.exe' }
    tracy   = @{ Profile = 'tracy'; Cpu = 'x86-64-v3'; Features = 'tracy'; Dir = 'tracy-v3'; Out = 'larp-tracy.exe' }
}

function Import-VcVars64 {
    if (Get-Command link.exe -ErrorAction SilentlyContinue) { return }
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $candidates = @()
    if (Test-Path $vswhere) {
        $p = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
        if ($p) { $candidates += Join-Path $p 'VC\Auxiliary\Build\vcvars64.bat' }
    }
    foreach ($ver in '18', '2022', '2019') {
        foreach ($ed in 'Community', 'Professional', 'Enterprise', 'BuildTools') {
            $candidates += "C:\Program Files\Microsoft Visual Studio\$ver\$ed\VC\Auxiliary\Build\vcvars64.bat"
            $candidates += "C:\Program Files (x86)\Microsoft Visual Studio\$ver\$ed\VC\Auxiliary\Build\vcvars64.bat"
        }
    }
    $vcvars = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $vcvars) { throw 'vcvars64.bat nao encontrado. Instale o Visual Studio / Build Tools com C++.' }
    foreach ($line in (cmd /c "`"$vcvars`" >nul && set")) {
        if ($line -match '^([^=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($matches[1], $matches[2], 'Process') }
    }
}

# -File passa "release,fast" como um texto só.
$Variants = @($Variants | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ })
foreach ($v in $Variants) { if (-not $defs.Contains($v)) { throw "variante desconhecida: $v (use $($defs.Keys -join ', '))" } }

$root = (git rev-parse --show-toplevel).Trim()
Push-Location $root
$prevFlags = $env:RUSTFLAGS
try {
    if (-not $SkipBuild) { Import-VcVars64 }
    $out = Join-Path $root 'target\dev-variants'
    if (Test-Path $out) { Remove-Item $out -Recurse -Force }
    New-Item -ItemType Directory -Force $out | Out-Null
    $commit = (git rev-parse --short HEAD).Trim()
    $dirty = if (git status --porcelain --untracked-files=no -- crates apps shaders Cargo.toml Cargo.lock) { '-dirty' } else { '' }
    $manifest = @("# tools/build-dev.ps1, $(Get-Date -Format 'yyyy-MM-dd HH:mm'), $(if ($SkipBuild) { '-SkipBuild (perfil e cpu nao conferidos), ' })$commit$dirty", "# arquivo`tvariante`tperfil`ttarget-cpu`tfeatures`tsha256")

    foreach ($v in $Variants) {
        $d = $defs[$v]
        $targetDir = if ($d.Dir) { Join-Path $root "target\$($d.Dir)" } else { Join-Path $root 'target' }
        $env:RUSTFLAGS = if ($d.Cpu) { (("$prevFlags" -replace '-C target-cpu=\S+', '').Trim() + " -C target-cpu=$($d.Cpu)").Trim() } else { $prevFlags }
        if (-not $SkipBuild) {
            $cargo = @('build', '--profile', $d.Profile, '-p', 'larp')
            if ($d.Features) { $cargo += @('--features', $d.Features) }
            if ($d.Dir) { $cargo += @('--target-dir', $targetDir) }
            Write-Host "== $v : cargo $($cargo -join ' ')   RUSTFLAGS=$($env:RUSTFLAGS)" -ForegroundColor Green
            $sw = [Diagnostics.Stopwatch]::StartNew()
            & cargo @cargo
            if ($LASTEXITCODE -ne 0) { throw "cargo build ($v) falhou com codigo $LASTEXITCODE" }
            Write-Host ("   {0:n1} min" -f $sw.Elapsed.TotalMinutes) -ForegroundColor DarkGray
        }
        $exe = Join-Path $targetDir "$($d.Profile)\larp.exe"
        if (-not (Test-Path $exe)) { throw "nao achei $exe (rode sem -SkipBuild)" }
        $env:RUSTFLAGS = $prevFlags
        Copy-Item $exe (Join-Path $out $d.Out)
        $hash = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLowerInvariant()
        $manifest += "$($d.Out)`t$v`t$($d.Profile)`t$(if ($d.Cpu) { $d.Cpu } else { 'x86-64' })`t$(if ($d.Features) { $d.Features } else { '-' })`t$hash"
        Write-Host ("OK {0,-15} {1,7:n1} MB  {2}" -f $d.Out, ((Get-Item $exe).Length / 1MB), $exe)
    }
    Set-Content -Path (Join-Path $out 'variants.txt') -Value $manifest -Encoding UTF8
    Write-Host "Pronto: $out" -ForegroundColor Green
}
finally {
    $env:RUSTFLAGS = $prevFlags
    Pop-Location
}
