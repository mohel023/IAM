#Requires -Version 5.1
# Read-only diagnostic. Run in an existing Graph session in the TARGET tenant.
[CmdletBinding()]
param([Parameter(Mandatory)][guid]$UserId)
$ErrorActionPreference='Stop'
$u=Get-MgUser -UserId $UserId.ToString() -Property Id,DisplayName,UserPrincipalName,OnPremisesUserPrincipalName,OnPremisesSyncEnabled,OnPremisesImmutableId,OnPremisesSecurityIdentifier,OnPremisesProvisioningErrors
$u | Format-List Id,DisplayName,UserPrincipalName,OnPremisesUserPrincipalName,OnPremisesSyncEnabled,OnPremisesImmutableId,OnPremisesSecurityIdentifier
Write-Host 'Provisioning errors:'
$u.OnPremisesProvisioningErrors | Format-List *
$expected=([string]$u.OnPremisesUserPrincipalName).Trim()
if(!$expected){throw 'No on-premises UPN available; verify the selected object.'}
$escaped=$expected.Replace("'","''")
Write-Host 'Active users holding the expected UPN (compare object IDs):'
Get-MgUser -Filter "userPrincipalName eq '$escaped'" -Property Id,DisplayName,UserPrincipalName | Select-Object Id,DisplayName,UserPrincipalName | Format-Table -AutoSize
