#requires -Modules ActiveDirectory
<#
.SYNOPSIS
Read-only AD wave inventory, unique parent containers and source/target comparison.
.DESCRIPTION
Requires RSAT ActiveDirectory and read access to both domains.
Matching uses sAMAccountName by default; choose a shared, unique attribute if renamed.
Counts include disabled users. No AD or Quest configuration is modified.
Exported CSVs contain sensitive directory data: keep them outside Git repositories.
.EXAMPLE
.\Compare-ADMigrationWave.ps1 -SourceServer dc1.source.example -TargetServer dc1.target.example -Attribute extensionAttribute12 -Value WAVE_01 -OutputDirectory C:\Reports\Wave01
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceServer,
    [Parameter(Mandatory)][string]$TargetServer,
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9-]*$')][string]$Attribute,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Value,
    [ValidatePattern('^[A-Za-z][A-Za-z0-9-]*$')][string]$MatchAttribute = 'sAMAccountName',
    [string]$SourceSearchBase,
    [string]$TargetSearchBase,
    [System.Management.Automation.PSCredential]$SourceCredential,
    [System.Management.Automation.PSCredential]$TargetCredential,
    [Parameter(Mandatory)][string]$OutputDirectory
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

function ConvertTo-LdapLiteral([string]$Text) {
    $Text.Replace('\','\5c').Replace('*','\2a').Replace('(','\28').Replace(')','\29').Replace([string][char]0,'\00')
}
function Get-ContainerDN([string]$DN) {
    for ($i = 0; $i -lt $DN.Length; $i++) {
        if ($DN[$i] -ne ',') { continue }
        $slashes = 0
        for ($j = $i - 1; $j -ge 0 -and $DN[$j] -eq '\'; $j--) { $slashes++ }
        if (($slashes % 2) -eq 0) { return $DN.Substring($i + 1) }
    }
    throw "Cannot determine parent container: $DN"
}
$properties = @($Attribute, $MatchAttribute, 'sAMAccountName', 'userPrincipalName', 'Enabled') | Select-Object -Unique
$sourceArgs = @{ Server=$SourceServer; Properties=$properties; ErrorAction='Stop' }
$targetArgs = @{ Server=$TargetServer; Properties=$properties; ErrorAction='Stop' }
if ($SourceCredential) { $sourceArgs.Credential = $SourceCredential }
if ($TargetCredential) { $targetArgs.Credential = $TargetCredential }
if ($SourceSearchBase) { $sourceArgs.SearchBase = $SourceSearchBase }
if ($TargetSearchBase) { $targetArgs.SearchBase = $TargetSearchBase }
$filter = '(' + $Attribute + '=' + (ConvertTo-LdapLiteral $Value) + ')'
$source = @(Get-ADUser @sourceArgs -LDAPFilter $filter)
$targetWave = @(Get-ADUser @targetArgs -LDAPFilter $filter)

# Query all target users so a missing wave marker is not reported as an absent account.
$targetAll = @(Get-ADUser @targetArgs -LDAPFilter '(objectClass=user)')
$index = @{}
foreach ($user in $targetAll) {
    $key = [string]$user.$MatchAttribute
    if ([string]::IsNullOrWhiteSpace($key)) { continue }
    if (-not $index.ContainsKey($key)) { $index[$key] = @() }
    $index[$key] += $user
}
$sourceKeys = @{}
foreach ($user in $source) {
    $key = [string]$user.$MatchAttribute
    if (-not [string]::IsNullOrWhiteSpace($key)) {
        if (-not $sourceKeys.ContainsKey($key)) { $sourceKeys[$key] = 0 }
        $sourceKeys[$key]++
    }
}
$comparison = @(foreach ($user in $source) {
    $key = [string]$user.$MatchAttribute
    $matches = @()
    $status = 'MissingInTarget'
    if ([string]::IsNullOrWhiteSpace($key)) { $status = 'MissingSourceMatchKey' }
    elseif ($sourceKeys[$key] -gt 1) { $status = 'AmbiguousSourceMatchKey' }
    elseif ($index.ContainsKey($key)) {
        $matches = @($index[$key])
        if ($matches.Count -gt 1) { $status = 'AmbiguousTargetMatchKey' }
        elseif (@($matches[0].$Attribute) -contains $Value) { $status = 'PresentWithMarker' }
        else { $status = 'PresentWithoutMarker' }
    }
    [pscustomobject]@{
        MatchKey=$key; Status=$status; SourceSam=$user.SamAccountName
        SourceDN=$user.DistinguishedName
        TargetDN=(($matches | ForEach-Object { $_.DistinguishedName }) -join ' | ')
    }
})
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
foreach ($side in @('Source','Target')) {
    $users = @(if ($side -eq 'Source') { $source } else { $targetWave })
    $rows = @($users | Select-Object SamAccountName,UserPrincipalName,Enabled,DistinguishedName,
        @{n='ContainerDN';e={Get-ContainerDN $_.DistinguishedName}})
    $rows | Export-Csv (Join-Path $OutputDirectory "$side-Users.csv") -NoTypeInformation -Encoding UTF8
    $containers = @($rows | Group-Object ContainerDN | ForEach-Object {
        [pscustomobject]@{
            ContainerDN=$_.Name
            ContainerType=$(if ($_.Name -like 'OU=*') {'OU'} else {'OtherContainer'})
            UserCount=$_.Count
        }
    } | Sort-Object ContainerDN)
    $containers | Export-Csv (Join-Path $OutputDirectory "$side-Containers.csv") -NoTypeInformation -Encoding UTF8
    $containers | Where-Object ContainerType -eq 'OU' | Select-Object -ExpandProperty ContainerDN |
        Set-Content (Join-Path $OutputDirectory "$side-OUs.txt") -Encoding UTF8
    Write-Host "$side : $($users.Count) marked users; $($containers.Count) unique parent containers"
}
$comparison | Export-Csv (Join-Path $OutputDirectory 'Comparison.csv') -NoTypeInformation -Encoding UTF8
$summary = [pscustomobject]@{
    CapturedAt=(Get-Date).ToString('o')
    SourceServer=$SourceServer; TargetServer=$TargetServer
    Attribute=$Attribute; Value=$Value; MatchAttribute=$MatchAttribute
    SourceMarked=$source.Count; TargetMarked=$targetWave.Count
    DeltaMarked=($source.Count - $targetWave.Count)
    PresentWithMarker=@($comparison | Where-Object Status -eq 'PresentWithMarker').Count
    PresentWithoutMarker=@($comparison | Where-Object Status -eq 'PresentWithoutMarker').Count
    MissingInTarget=@($comparison | Where-Object Status -eq 'MissingInTarget').Count
    AmbiguousOrMissingKey=@($comparison | Where-Object Status -in @('MissingSourceMatchKey','AmbiguousSourceMatchKey','AmbiguousTargetMatchKey')).Count
}
$summary | Export-Csv (Join-Path $OutputDirectory 'Summary.csv') -NoTypeInformation -Encoding UTF8
$summary
Write-Warning 'Matching is an inventory aid, not proof of Quest linkage or successful migration. Counts reflect sequential reads, not an atomic snapshot.'
Write-Warning 'Quest subtree selection can include unmarked users and nested OUs. Preserve the wave attribute filter; review accompanying groups separately.'
