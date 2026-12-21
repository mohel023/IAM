#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication, Microsoft.Graph.Users
<#
.SYNOPSIS
Compte les utilisateurs du tenant par preferredDataLocation (lecture seule).
.DESCRIPTION
Utilise la session Graph deleguee existante. Inclut les invites et les PDL vides.
Ne filtre pas sur un attribut de migration et ne deduit pas la region des PDL vides.
.EXAMPLE
.\Get-CloudPDLCounts.ps1 -TenantId '<GUID-TENANT>' -ClientId '<GUID-APPLICATION-APPROUVEE>'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][guid]$TenantId,
    [Parameter(Mandatory = $true)][guid]$ClientId
)
$ErrorActionPreference = 'Stop'
$context = Get-MgContext
if (-not $context -or $context.AuthType -ne 'Delegated') {
    throw 'Connectez-vous avec votre application approuvee en mode Delegated.'
}
if ($context.TenantId -ne $TenantId.ToString() -or $context.ClientId -ne $ClientId.ToString()) {
    throw 'La session Graph ne correspond pas au TenantId et au ClientId attendus.'
}
Write-Host "Tenant : $($context.TenantId) / Application : $($context.ClientId)"
$users = @(Get-MgUser -All -Property Id,PreferredDataLocation -ErrorAction Stop)
$repartition = @(
    $users | Group-Object -Property {
        if ([string]::IsNullOrWhiteSpace($_.PreferredDataLocation)) {
            'VIDE'
        } else {
            $_.PreferredDataLocation.Trim().ToUpperInvariant()
        }
    }
)
$vides = 0
foreach ($groupe in $repartition) {
    if ($groupe.Name -eq 'VIDE') { $vides = $groupe.Count }
}
[pscustomobject]@{
    Total = $users.Count
    Renseignes = $users.Count - $vides
    Vides = $vides
} | Format-Table -AutoSize
$repartition |
    Sort-Object Count -Descending |
    Select-Object @{Name='PreferredDataLocation';Expression={$_.Name}},Count |
    Format-Table -AutoSize
