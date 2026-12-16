#Requires -Modules Microsoft.Graph.Users, Microsoft.Graph.Authentication
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$TenantId,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
Connect-MgGraph -TenantId $TenantId -Scopes 'User.Read.All' -ContextScope Process
if ((Get-MgContext).TenantId -ne $TenantId) { throw 'Unexpected tenant.' }
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$users = @(Get-MgUser -All -Property Id,DisplayName,UserPrincipalName,PreferredDataLocation,OnPremisesSyncEnabled)
$columns = 'Id','DisplayName','UserPrincipalName','PreferredDataLocation','OnPremisesSyncEnabled'
$backup = Join-Path $OutputDirectory "PDL-Cloud-All-$stamp.csv"
$users | Select-Object $columns | Export-Csv $backup -NoTypeInformation -Encoding UTF8
$candidates = @($users | Where-Object {
    $_.OnPremisesSyncEnabled -eq $true -and
    -not [string]::IsNullOrWhiteSpace($_.PreferredDataLocation)
})
$import = Join-Path $OutputDirectory "PDL-Cloud-ToAD-$stamp.csv"
if ($candidates.Count) {
    $candidates | Select-Object $columns | Export-Csv $import -NoTypeInformation -Encoding UTF8
} else {
    '"Id","DisplayName","UserPrincipalName","PreferredDataLocation","OnPremisesSyncEnabled"' |
        Set-Content $import -Encoding UTF8
}
$users | Group-Object PreferredDataLocation | Select-Object Name,Count
Write-Host "Backup: $backup"
Write-Host "AD candidates ($($candidates.Count)): $import"
