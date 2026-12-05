# Analyse, elaborate and run the self-checking testbench with GHDL (Windows).
#
#   .\scripts\run_sim.ps1                 VHDL-2008
#   .\scripts\run_sim.ps1 -Std 93c        VHDL-93
#   .\scripts\run_sim.ps1 -Wave           also write build\tb_sram_controller.ghw
#
# Exits with code 1 if GHDL fails or the testbench reports any failed check.
param(
    [string]$Std  = "08",
    [string]$Ghdl = "ghdl",
    [switch]$Wave
)

$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$build = "build"
$top   = "tb_sram_controller"
New-Item -ItemType Directory -Force $build | Out-Null

& $Ghdl -a "--std=$Std" "--workdir=$build" rtl/sram_controller.vhd tb/tb_sram_controller.vhd
if ($LASTEXITCODE -ne 0) { Write-Error "Analysis failed."; exit 1 }

$runArgs = @("--elab-run", "--std=$Std", "--workdir=$build", $top, "--assert-level=error")
if ($Wave) { $runArgs += "--wave=$build/$top.ghw" }

$log = & $Ghdl @runArgs 2>&1 | ForEach-Object { "$_" }
$code = $LASTEXITCODE
$log | Tee-Object -FilePath "$build/sim.log"

if ($code -ne 0) { Write-Error "Simulation failed (exit $code)."; exit 1 }
if (-not ($log -match "FAILED\s*=\s*0")) { Write-Error "Testbench reported failures."; exit 1 }
Write-Host "All checks passed." -ForegroundColor Green
