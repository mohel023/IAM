<#
.SYNOPSIS
Read-only local diagnostics for SceCli 1202 / error 0x534.
.DESCRIPTION
Run in an elevated PowerShell session on an affected DC.
Does not change registry, GPOs, AD, or refresh policy.
Output may contain directory identities: do not publish it.
.EXAMPLE
.\Get-GPO534Diagnostics.ps1
.EXAMPLE
.\Get-GPO534Diagnostics.ps1 -AccountName 'EXAMPLE\ExampleGroup'
#>
[CmdletBinding()]
param(
    [string]$AccountName,
    [ValidateRange(1,90)][int]$Days = 7
)
$ErrorActionPreference = 'Stop'
Write-Host 'Recent SceCli events'
try {
    Get-WinEvent -FilterHashtable @{
        LogName='Application'
        ProviderName='SceCli'
        Id=1202
        StartTime=(Get-Date).AddDays(-$Days)
    } -MaxEvents 20 | Select-Object TimeCreated,Id,Message | Format-List | Out-Host
}
catch { Write-Warning "No events returned or event log unavailable: $($_.Exception.Message)" }

$logPath = Join-Path $env:windir 'Security\Logs\winlogon.log'
if (Test-Path -LiteralPath $logPath) {
    Select-String -LiteralPath $logPath -Pattern 'Cannot find','1332','0x534' -Context 2,2 |
        Format-List Path,LineNumber,Line,Context | Out-Host
}
else {
    Write-Warning 'winlogon.log absent. See the runbook for temporary debug logging.'
}

if ([string]::IsNullOrWhiteSpace($AccountName)) {
    Write-Host 'Rerun with -AccountName using the unresolved identity from the log.'
    return
}
Write-Host 'Testing identity resolution on this DC'
try {
    $identity = New-Object System.Security.Principal.NTAccount($AccountName)
    $identity.Translate([System.Security.Principal.SecurityIdentifier]).Value | Out-Host
}
catch { Write-Warning "Identity resolution failed: $($_.Exception.Message)" }

$cache = Join-Path $env:windir 'Security\Templates\Policies'
if (-not (Test-Path -LiteralPath $cache)) {
    Write-Warning 'Cached policy templates directory absent.'
    return
}
$files = @(Get-ChildItem -LiteralPath $cache -Filter 'gpt*.*' -File)
$hits = @($files | Select-String -Pattern $AccountName -SimpleMatch)
$hits | Select-Object Path,LineNumber,Line | Format-List | Out-Host
foreach ($path in @($hits.Path | Sort-Object -Unique)) {
    Select-String -LiteralPath $path -Pattern 'GPOPath=' -SimpleMatch |
        Select-Object Path,Line | Format-List | Out-Host
}
Write-Host 'Resolve the GPO GUID with Get-GPO -Guid <GUID>; verify the effective setting before remediation.'
