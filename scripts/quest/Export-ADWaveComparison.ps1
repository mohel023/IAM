#requires -Modules ActiveDirectory
<#
.SYNOPSIS
Export from a domain member or DC, then compare the CSVs offline.
.DESCRIPTION
Source: export marked users. Destination: export ALL users, including the marker.
Includes disabled accounts. Does not change AD. Keep CSVs outside Git.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Source','Destination')][string]$Role,
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9-]*$')][string]$Attribute,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Value,
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$Server
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory
function Get-ParentDN([string]$DN) {
    for ($i=0; $i -lt $DN.Length; $i++) {
        if ($DN[$i] -ne ',') { continue }
        $slashes=0
        for ($j=$i-1; $j -ge 0 -and $DN[$j] -eq '\'; $j--) { $slashes++ }
        if ($slashes % 2 -eq 0) { return $DN.Substring($i+1) }
    }
    throw "Invalid DN: $DN"
}
if ([string]::IsNullOrWhiteSpace($Server)) {
    $domain = [System.DirectoryServices.ActiveDirectory.Domain]::GetComputerDomain().Name
    $dc = Get-ADDomainController -Discover -DomainName $domain -Service ADWS -ForceDiscover
    $Server = [string]($dc.HostName | Select-Object -First 1)
}
Write-Host "Querying DC: $Server"
$root = Get-ADRootDSE -Server $Server
$literal = $Value.Replace('\','\5c').Replace('*','\2a').Replace('(','\28').Replace(')','\29').Replace([string][char]0,'\00')
$filter = '(objectClass=user)'
if ($Role -eq 'Source') { $filter = "($Attribute=$literal)" }
$users = @(Get-ADUser -Server $server -SearchBase $root.DefaultNamingContext -LDAPFilter $filter -Properties $Attribute)
$rows = @($users | Select-Object SamAccountName,UserPrincipalName,DistinguishedName,
    @{n='OU';e={Get-ParentDN $_.DistinguishedName}},
    @{n='MarkerValue';e={($_.$Attribute -join ';')}},
    @{n='HasExpectedMarker';e={@($_.$Attribute) -contains $Value}},
    @{n='DC';e={$root.DnsHostName}},
    @{n='MarkerAttribute';e={$Attribute}},
    @{n='ExpectedValue';e={$Value}})
$fullPath = [IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Path (Split-Path $fullPath -Parent) -Force | Out-Null
if ($rows.Count -gt 0) {
    $rows | Export-Csv -LiteralPath $fullPath -NoTypeInformation -Encoding UTF8
}
else {
    '"SamAccountName","UserPrincipalName","DistinguishedName","OU","MarkerValue","HasExpectedMarker","DC","MarkerAttribute","ExpectedValue"' |
        Set-Content -LiteralPath $fullPath -Encoding UTF8
}
Write-Host "$Role : $($rows.Count) users exported to $fullPath"
