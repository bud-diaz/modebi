$ErrorActionPreference = 'Stop'
$taskName = 'GNOMAD'
$daemon = Join-Path $PSScriptRoot 'gnomadd.exe'
$workingDirectory = $PSScriptRoot
if (!(Test-Path -LiteralPath $daemon)) { throw "GNOMAD daemon not found: $daemon" }

# The daemon's built-in default (127.0.0.1:8765) is unreachable over
# LAN/Tailscale; pairing requires the iPhone to reach it. The .deb already
# ships this same override via /etc/gnomad/gnomad.env (docs/security.md) --
# this is the Windows equivalent, set once at install time rather than per
# session. Does not open a firewall rule by itself; Gnomad.wxs's firewall
# component handles that.
[Environment]::SetEnvironmentVariable('GNOMAD_BIND', '0.0.0.0:8765', 'Machine')
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute $daemon -WorkingDirectory $workingDirectory
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
