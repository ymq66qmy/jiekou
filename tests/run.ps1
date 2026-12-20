param([string]$VivadoRoot = $env:XILINX_VIVADO)
$ErrorActionPreference = "Stop"
Push-Location "$PSScriptRoot/.."
try {
    if (!(Test-Path work/_info)) {
        vlib work
        if ($LASTEXITCODE) { throw "vlib failed" }
    }
    $files = (Get-ChildItem -Path ./*/*.sv).FullName
    vlog -sv @files
    if ($LASTEXITCODE) { throw "RTL compile failed" }

    $tops = 'tb','tb_drivers','tb_canopen','tb_dual','tb_mac','tb_peripherals'
    if ($VivadoRoot) {
        $src = Join-Path $VivadoRoot 'data/verilog/src'
        vlog "$src/glbl.v" "$src/unisims/IBUFDS.v" "$src/unisims/OBUFDS.v"
        if ($LASTEXITCODE) { throw "UNISIM compile failed" }
        $tops += 'tb_lvds'
    } else {
        Write-Warning "LVDS skipped. Supply -VivadoRoot to load UNISIM."
    }
    foreach ($top in $tops) {
        $units = @("work.$top")
        if ($top -eq 'tb_lvds') { $units += 'work.glbl' }
        vsim -c @units -do "run -all; quit -f" | Tee-Object -Variable report
        if ($LASTEXITCODE -or !($report -match "^# PASS ")) { throw "simulation failed $top" }
    }
} finally {
    Pop-Location
}
