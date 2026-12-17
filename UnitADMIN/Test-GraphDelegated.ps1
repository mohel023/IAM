#Requires -Modules Microsoft.Graph.Authentication
$ErrorActionPreference = 'Stop'
foreach ($file in Get-ChildItem $PSScriptRoot -File | Where-Object Extension -in '.ps1','.psm1') {
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "Syntax errors in $($file.Name): $errors" }
}
$module = Import-Module (Join-Path $PSScriptRoot 'GraphDelegated.psm1') -Force -PassThru
function Obj($id,$type) { [pscustomobject]@{id=$id; '@odata.type'="#microsoft.graph.$type"} }
$existing = @((Obj 'keep' 'user'),(Obj 'stale' 'user'),(Obj 'device-preserved' 'device'))
$desired = @((Obj 'keep' 'user'),(Obj 'new' 'user'),(Obj 'new' 'user'))
$plan = @(Get-UAMemberPlan -Desired $desired -Existing $existing -MemberType user)
if ($plan.Count -ne 2) { throw 'Expected one deduplicated add and one removal.' }
if (@($plan | Where-Object { $_.Action -eq 'Add' -and $_.ObjectId -eq 'new' }).Count -ne 1) { throw 'Add plan failed.' }
if (@($plan | Where-Object { $_.Action -eq 'Remove' -and $_.ObjectId -eq 'stale' }).Count -ne 1) { throw 'Removal plan failed.' }
if (@($plan | Where-Object ObjectId -eq 'device-preserved').Count) { throw 'Other resource types must be preserved.' }
$empty = @(Get-UAMemberPlan -Desired @() -Existing @() -MemberType user)
if ($empty.Count) { throw 'Empty plan failed.' }

# Mock Graph inside the module: no tenant connection or credentials.
& $module {
    $script:Calls = 0
    function Invoke-MgGraphRequest {
        [CmdletBinding()]
        param($Method,$Uri,$OutputType)
        $script:Calls++
        if ($Method -ne 'GET') { throw 'Unexpected write in pagination test.' }
        if ($Uri.EndsWith('/first')) {
            [pscustomobject]@{value=@([pscustomobject]@{id='one'}); '@odata.nextLink'='https://graph.microsoft.com/v1.0/second'}
        } elseif ($Uri.EndsWith('/second')) {
            [pscustomobject]@{value=@([pscustomobject]@{id='two'})}
        } else { throw 'Simulated read failure' }
    }
    $items = @(Get-UACollection 'https://graph.microsoft.com/v1.0/first')
    if ($items.Count -ne 2 -or $script:Calls -ne 2) { throw 'Pagination failed.' }
    $caught = $false
    try { Get-UACollection 'https://graph.microsoft.com/v1.0/failure' | Out-Null } catch { $caught=$true }
    if (-not $caught) { throw 'Read errors must propagate.' }
    $caught = $false
    try { Get-UACollection 'https://example.com/v1.0/first' | Out-Null } catch { $caught=$true }
    if (-not $caught) { throw 'Unexpected pagination host must be rejected.' }
}
Write-Host 'PASS: syntax, deduplication, membership type preservation, empty plan, pagination, read failure propagation, pagination host validation.'

& (Join-Path $PSScriptRoot 'Test-UAGroupMappingCsv.ps1')

& (Join-Path $PSScriptRoot 'Test-OriginalLogic.ps1')

& (Join-Path $PSScriptRoot 'Test-SiteUserDynamicGroups.ps1')
