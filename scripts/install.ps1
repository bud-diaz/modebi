[CmdletBinding()]
param(
    [string]$ReleaseTag = 'gnomad',
    [string]$Repository = 'bud-diaz/paper-packs'
)
$ErrorActionPreference = 'Stop'
$asset = 'gnomad-host-windows-x64.msi'
$base = "https://github.com/$Repository/releases/download/$ReleaseTag"
$temp = Join-Path ([IO.Path]::GetTempPath()) ("gnomad-install-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    $msi = Join-Path $temp $asset
    $checksum = Join-Path $temp "$asset.sha256"
    Invoke-WebRequest -Uri "$base/$asset" -OutFile $msi
    Invoke-WebRequest -Uri "$base/$asset.sha256" -OutFile $checksum
    $expected = ((Get-Content -LiteralPath $checksum -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
    if ($expected -notmatch '^[0-9a-f]{64}$') { throw 'Release checksum file is malformed.' }
    $actual = (Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw 'GNOMAD MSI SHA-256 verification failed.' }
    $install = Start-Process msiexec.exe -ArgumentList @('/i', "`"$msi`"", '/passive', '/norestart') -Wait -PassThru
    if ($install.ExitCode -notin @(0, 3010)) { throw "MSI installation failed with exit code $($install.ExitCode)." }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}

$bin = Join-Path $env:ProgramFiles 'GNOMAD'
$daemon = Join-Path $bin 'gnomadd.exe'
$cli = Join-Path $bin 'gnomad.exe'
if (!(Test-Path -LiteralPath $daemon) -or !(Test-Path -LiteralPath $cli)) { throw 'GNOMAD MSI completed but expected binaries are missing.' }
$taskName = 'GNOMAD'
$action = New-ScheduledTaskAction -Execute $daemon -WorkingDirectory $bin
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Host 'GNOMAD Host installed. Starting pairing-code command:'
& $cli pair
if ($LASTEXITCODE -ne 0) { throw "gnomad pair failed with exit code $LASTEXITCODE." }
