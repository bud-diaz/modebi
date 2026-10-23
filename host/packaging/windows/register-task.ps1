$ErrorActionPreference = 'Stop'
$taskName = 'GNOMAD'
$daemon = Join-Path $PSScriptRoot 'gnomadd.exe'
$workingDirectory = $PSScriptRoot
if (!(Test-Path -LiteralPath $daemon)) { throw "GNOMAD daemon not found: $daemon" }
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute $daemon -WorkingDirectory $workingDirectory
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
