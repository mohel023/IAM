#requires -Modules ActiveDirectory
<#
.SYNOPSIS
Count marked users and list unique parent OUs on this DC.
.DESCRIPTION
Run separately on source and target DCs. Includes disabled users.
Read-only. Keep exported directory data outside Git.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9-]*$')][string]$Attribute,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Value,
    [string]$OutputDirectory = (Join-Path $env:TEMP ("ADWave-" + (Get-Date -Format 'yyyyMMdd-HHmmss')))
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory
function Get-ParentContainer([string]$DN) {
    for ($i = 0; $i -lt $DN.Length; $i++) {
        if ($DN[$i] -ne ',') { continue }
        $slashes = 0
        for ($j = $i - 1; $j -ge 0 -and $DN[$j] -eq '\'; $j--) { $slashes++ }
        if (($slashes % 2) -eq 0) { return $DN.Substring($i + 1) }
    }
    throw "Cannot determine parent container: $DN"
}
# Bind explicitly to this computer, not an automatically discovered DC.
$server = $env:COMPUTERNAME
$root = Get-ADRootDSE -Server $server
$literal = $Value.Replace('\','\5c').Replace('*','\2a').Replace('(','\28').Replace(')','\29').Replace([string][char]0,'\00')
$query = @{
    Server = $server
    SearchBase = $root.DefaultNamingContext
    SearchScope = 'Subtree'
    LDAPFilter = "($Attribute=$literal)"
    Properties = 'Enabled'
}
$users = @(Get-ADUser @query | Select-Object SamAccountName,Enabled,DistinguishedName,
    @{n='ContainerDN';e={Get-ParentContainer $_.DistinguishedName}})
$containers = @($users | Group-Object ContainerDN | ForEach-Object {
    [pscustomobject]@{
        ContainerDN = $_.Name
        UserCount = $_.Count
        Type = $(if ($_.Name -like 'OU=*') {'OU'} else {'OtherContainer'})
    }
} | Sort-Object ContainerDN)
$ous = @($containers | Where-Object Type -eq 'OU')
$summary = [pscustomobject]@{
    Date = (Get-Date).ToString('o')
    DC = $root.DnsHostName
    DomainDN = $root.DefaultNamingContext
    Attribute = $Attribute
    Value = $Value
    UserCount = $users.Count
    UniqueOUCount = $ous.Count
    OtherContainerCount = @($containers | Where-Object Type -ne 'OU').Count
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$summary | Export-Csv (Join-Path $OutputDirectory 'Summary.csv') -NoTypeInformation -Encoding UTF8
'"SamAccountName","Enabled","DistinguishedName","ContainerDN"' |
    Set-Content (Join-Path $OutputDirectory 'Users.csv') -Encoding UTF8
if ($users.Count -gt 0) {
    $users | Export-Csv (Join-Path $OutputDirectory 'Users.csv') -NoTypeInformation -Encoding UTF8
}
'"ContainerDN","UserCount","Type"' |
    Set-Content (Join-Path $OutputDirectory 'Containers.csv') -Encoding UTF8
if ($containers.Count -gt 0) {
    $containers | Export-Csv (Join-Path $OutputDirectory 'Containers.csv') -NoTypeInformation -Encoding UTF8
}
$ouText = ($ous | ForEach-Object { $_.ContainerDN }) -join [Environment]::NewLine
Set-Content (Join-Path $OutputDirectory 'OUs.txt') -Value $ouText -Encoding UTF8
$summary | Format-List | Out-Host
$ous | Format-Table ContainerDN,UserCount -AutoSize | Out-Host
Write-Host "Reports: $OutputDirectory"
if ($summary.OtherContainerCount -gt 0) {
    Write-Warning 'Some users are in non-OU containers; see Containers.csv.'
}
$summary
