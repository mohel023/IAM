# Tests transport without any tenant connection.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'OriginalLogic.Graph.ps1')
$Apply=$false
$AllowRemovals=$false
$script:OriginalCalls=New-Object 'System.Collections.Generic.List[string]'
function Invoke-MgGraphRequest {
    [CmdletBinding()]
    param($Uri,$Method,$OutputType,$Body,$ContentType)
    $script:OriginalCalls.Add("$Method $Uri")
    if ($Uri.EndsWith('/first')) {
        return [pscustomobject]@{value=@([pscustomobject]@{id='one'});'@odata.nextLink'='https://graph.microsoft.com/beta/second'}
    }
    if ($Uri.EndsWith('/second')) { return [pscustomobject]@{value=@([pscustomobject]@{id='two'})} }
}
$members=@(Get-OriginalGraphCollection -Uri 'https://graph.microsoft.com/beta/first')
if ($members.Count -ne 2) { throw 'Original SDK -All compatibility pagination failed.' }
$script:OriginalCalls.Clear()
Invoke-OriginalGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/groups/test/members/$ref' -Body '{}'
Invoke-OriginalGraphRequest -Method DELETE -Uri 'https://graph.microsoft.com/v1.0/groups/test/members/item/$ref'
if ($script:OriginalCalls.Count) { throw 'Simulation performed a write.' }
$Apply=$true
Invoke-OriginalGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/groups/test/members/$ref' -Body '{}'
Invoke-OriginalGraphRequest -Method DELETE -Uri 'https://graph.microsoft.com/v1.0/groups/test/members/item/$ref'
if ($script:OriginalCalls.Count -ne 1 -or $script:OriginalCalls[0] -notlike 'POST *') { throw 'Default apply must preserve removals.' }
$AllowRemovals=$true
Invoke-OriginalGraphRequest -Method DELETE -Uri 'https://graph.microsoft.com/v1.0/groups/test/members/item/$ref'
if ($script:OriginalCalls.Count -ne 2 -or $script:OriginalCalls[1] -notlike 'DELETE */$ref') { throw 'Explicit original removal path failed.' }
foreach ($name in 'Copy_Devices_From_Users_To_Device_Groups','Entra-AU-Device-Import','Entra-AU-Users-Import') {
    $text=Get-Content (Join-Path $PSScriptRoot "$name.ps1") -Raw
    if ($text -match 'Connect-AzAccount|Get-AzAccessToken|env:IDENTITY_ENDPOINT|\$AccessToken') {
        throw "Managed identity token logic remains in $name"
    }
    if ($text -match '\$MappingCsv') { throw "CSV requirement remains in $name" }
}
$device=Get-Content (Join-Path $PSScriptRoot 'Entra-AU-Device-Import.ps1') -Raw
if ($device -notmatch 'Substring\(\$adminUnitName.Length - 3\)' -or
    $device -notmatch '\$devices = \$groupMembers' -or
    $device -match 'transitiveMembers') { throw 'Original device selection/matching changed.' }
$users=Get-Content (Join-Path $PSScriptRoot 'Entra-AU-Users-Import.ps1') -Raw
if ($users -notmatch '\$nestedGroupUri' -or $users -match 'transitiveMembers') {
    throw 'Original one-level nested user logic changed.'
}
$copy=Get-Content (Join-Path $PSScriptRoot 'Copy_Devices_From_Users_To_Device_Groups.ps1') -Raw
if ($copy -notmatch '\$UserGroupMembers.UserPrincipalName -contains \$_.UserPrincipalName') {
    throw 'Original UPN-based Intune association changed.'
}
Write-Host 'PASS: original suffix, direct membership, one-level nesting, UPN association, delegated transport, pagination, simulation, explicit removals.'
