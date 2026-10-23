# Starts the Windows Home desktop spike for the iPhone test (HANDOFF-windows.md, Step 1).
# Generates a throwaway login for this run and prints it, so no real Windows password is used.
#
# Usage (normal, non-admin PowerShell, from the repo root):
#   .\host\gnomad-desktop-spike\run-spike.ps1
#   .\host\gnomad-desktop-spike\run-spike.ps1 -Security tls -Codecs "remotefx:off,qoi:off,qoiz:off"
param(
    [string]$Bind = "0.0.0.0:3390",
    [ValidateSet("hybrid", "tls")] [string]$Security = "hybrid",
    [string]$Codecs = "",
    [ValidateSet("on", "off")] [string]$Touch = "on",
    [string]$LogLevel = "info"
)

$exe = Join-Path $PSScriptRoot "target\release\gnomad-desktop-spike.exe"
if (-not (Test-Path $exe)) {
    Write-Host "Building release binary first..."
    cargo build --release --manifest-path (Join-Path $PSScriptRoot "Cargo.toml")
    if (-not $?) { exit 1 }
}

$chars = [char[]]"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
$password = -join (1..16 | ForEach-Object { $chars | Get-Random })

$env:GNOMAD_SPIKE_USER = "gnomadtest"
$env:GNOMAD_SPIKE_PASSWORD = $password
$env:GNOMAD_SPIKE_BIND = $Bind
$env:GNOMAD_SPIKE_SECURITY = $Security
$env:GNOMAD_SPIKE_CODECS = $Codecs
$env:GNOMAD_SPIKE_TOUCH = $Touch
$env:RUST_LOG = $LogLevel

$lan = Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.InterfaceAlias -notmatch "Loopback|VMware|vEthernet" -and $_.PrefixOrigin -ne "WellKnown" } |
    Select-Object -ExpandProperty IPAddress

Write-Host ""
Write-Host "Phone host profile:"
Write-Host "  address : $($lan -join ' or ')"
Write-Host "  port    : $($Bind.Split(':')[-1])"
Write-Host "  username: gnomadtest"
Write-Host "  password: $password"
Write-Host ""
Write-Host "Ctrl+C to stop. Watch for 'first full frame', 'capture fps=', and (touch) 'RDPEI client ready'."
Write-Host ""

& $exe
