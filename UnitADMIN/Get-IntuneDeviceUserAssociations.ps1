#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication
<#
.SYNOPSIS
Read all Intune managed devices and their associated user identifiers.
.EXAMPLE
.\Get-IntuneDeviceUserAssociations.ps1
.EXAMPLE
.\Get-IntuneDeviceUserAssociations.ps1 -OutputCsv C:\Temp\Intune-Devices.csv
#>
[CmdletBinding()]
param([string]$OutputCsv)
$ErrorActionPreference = 'Stop'
$context = Get-MgContext
if (-not $context -or $context.AuthType -ne 'Delegated') {
    throw 'Connect to the target tenant using your registered application and delegated account first.'
}
$permissions = @('DeviceManagementManagedDevices.Read.All','DeviceManagementManagedDevices.ReadWrite.All')
if (-not @($context.Scopes | Where-Object { $_ -in $permissions }).Count) {
    throw 'Reconnect with the same TenantId and ClientId and delegated DeviceManagementManagedDevices.Read.All.'
}
Write-Host "Account: $($context.Account) / tenant: $($context.TenantId)"
$devices = @()
$uri = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$select=id,deviceName,userPrincipalName,userId,azureADDeviceId'
do {
    if (-not $uri.StartsWith('https://graph.microsoft.com/v1.0/')) {
        throw 'Unexpected Graph pagination URL.'
    }
    $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject -ErrorAction Stop
    $devices += @($page.value)
    $uri = $page.'@odata.nextLink'
} while ($uri)

Write-Host "Intune managed device records: $($devices.Count)"
$devices |
    Select-Object deviceName,userPrincipalName,userId,azureADDeviceId |
    Format-Table -AutoSize -Wrap

if ($OutputCsv) {
    $devices |
        Select-Object id,deviceName,userPrincipalName,userId,azureADDeviceId |
        Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding UTF8 -NoClobber
    Write-Host "CSV exported: $OutputCsv"
}
# Read-only diagnostic: no users, groups, devices or administrative units are modified.
