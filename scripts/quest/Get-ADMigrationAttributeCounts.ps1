#Requires -Version 5.1
# Read-only AD user counts: enabled and disabled accounts.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Server,
    [string]$SearchBase,
    [string]$ExpectedValue = 'BSS_migration'
)
$ErrorActionPreference = 'Stop'
$p = @{Filter='*'; Server=$Server; Properties='extensionAttribute12'; ErrorAction='Stop'}
if ($SearchBase) { $p.SearchBase = $SearchBase }
$users = @(Get-ADUser @p)
[pscustomobject]@{
    Server = $Server
    Total = $users.Count
    AvecAttribut = @($users | Where-Object { -not [string]::IsNullOrWhiteSpace($_.extensionAttribute12) }).Count
    SansAttribut = @($users | Where-Object { [string]::IsNullOrWhiteSpace($_.extensionAttribute12) }).Count
    ValeurAttendue = $ExpectedValue
    AvecValeurAttendue = @($users | Where-Object { $_.extensionAttribute12 -eq $ExpectedValue }).Count
}
