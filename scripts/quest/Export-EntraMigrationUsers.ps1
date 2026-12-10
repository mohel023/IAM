#Requires -Version 5.1
<#
.SYNOPSIS
Export synced Entra users tagged in extensionAttribute12 for OneDrive scope comparison.
.NOTES
Requires Microsoft.Graph.Authentication and Microsoft.Graph.Users, delegated User.Read.All.
Read-only Graph operations. Does not connect automatically or change tenant.
#>
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$TenantId,
 [string]$OutputPath='C:\Migration\Entra-Cible-BSS.csv',
 [string]$ExpectedValue='BSS_migration'
)
$ErrorActionPreference='Stop'
if([string]::IsNullOrWhiteSpace($ExpectedValue)){throw 'ExpectedValue must not be empty.'}
$ctx=Get-MgContext
if(!$ctx -or $ctx.TenantId -ine $TenantId){throw 'Connect to the target tenant first; TenantId must be its GUID from Get-MgContext.'}
if(Test-Path -LiteralPath $OutputPath){throw 'Output already exists. Rename it or specify a new OutputPath to avoid using stale data.'}
$parent=Split-Path ([IO.Path]::GetFullPath($OutputPath)) -Parent
if(!(Test-Path -LiteralPath $parent -PathType Container)){throw 'Output directory must already exist.'}
$users=@(Get-MgUser -All -Property Id,DisplayName,UserPrincipalName,AccountEnabled,OnPremisesSyncEnabled,OnPremisesSamAccountName,OnPremisesExtensionAttributes -ErrorAction Stop)
$selected=@($users | Where-Object {
 $_.OnPremisesSyncEnabled -eq $true -and $_.OnPremisesExtensionAttributes.ExtensionAttribute12 -eq $ExpectedValue
})
if(!$selected.Count){throw 'No synced tagged users returned. No CSV written. Verify tenant, attribute sync and ExpectedValue before comparing.'}
$rows=@($selected | Select-Object @{N='Name';E={$_.DisplayName}},
 @{N='SamAccountName';E={$_.OnPremisesSamAccountName}},UserPrincipalName,
 @{N='Enabled';E={$_.AccountEnabled}},
 @{N='extensionAttribute12';E={$_.OnPremisesExtensionAttributes.ExtensionAttribute12}},
 Id,OnPremisesSyncEnabled)
$temp=Join-Path $parent ([IO.Path]::GetRandomFileName())
try {
 $rows | Export-Csv -LiteralPath $temp -NoTypeInformation -Encoding UTF8
 Move-Item -LiteralPath $temp -Destination $OutputPath -ErrorAction Stop
} finally {
 if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Force}
}
[pscustomobject]@{
 TenantId=$ctx.TenantId
 TotalEntraRead=$users.Count
 SyncedTaggedUsers=$rows.Count
 MissingSamAccountName=@($rows | Where-Object {[string]::IsNullOrWhiteSpace($_.SamAccountName)}).Count
 ExpectedValue=$ExpectedValue
 Report=$OutputPath
}
