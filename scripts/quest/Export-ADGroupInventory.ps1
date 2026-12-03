#requires -Modules ActiveDirectory
<#
.SYNOPSIS
Read-only group inventory from a member server or DC.
.DESCRIPTION
Source scope is configurable. Export destination without SearchBase/LDAPFilter
restrictions to detect groups moved to different OUs. No marker required.
All categories/scopes are exported; offline comparison selects requested types.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$Server,
    [string]$SearchBase,
    [ValidateNotNullOrEmpty()][string]$LDAPFilter='(objectClass=group)'
)
$ErrorActionPreference='Stop'
Import-Module ActiveDirectory
if ([string]::IsNullOrWhiteSpace($Server)) {
    $domain=[System.DirectoryServices.ActiveDirectory.Domain]::GetComputerDomain().Name
    $dc=Get-ADDomainController -Discover -DomainName $domain -Service ADWS -ForceDiscover
    $Server=[string]($dc.HostName | Select-Object -First 1)
}
$root=Get-ADRootDSE -Server $Server
if ([string]::IsNullOrWhiteSpace($SearchBase)) { $SearchBase=$root.DefaultNamingContext }
function Get-ParentDN([string]$DN) {
    for ($i=0; $i -lt $DN.Length; $i++) {
        if ($DN[$i] -ne ',') {continue}
        $slashes=0
        for ($j=$i-1; $j -ge 0 -and $DN[$j] -eq '\'; $j--) {$slashes++}
        if ($slashes % 2 -eq 0) {return $DN.Substring($i+1)}
    }
    throw "Invalid DN: $DN"
}
$captured=(Get-Date).ToString('o')
$rows=@(Get-ADGroup -Server $Server -SearchBase $SearchBase -SearchScope Subtree -LDAPFilter $LDAPFilter |
    Select-Object SamAccountName,Name,
        @{n='GroupCategory';e={[string]$_.GroupCategory}},
        @{n='GroupScope';e={[string]$_.GroupScope}},
        DistinguishedName,@{n='OU';e={Get-ParentDN $_.DistinguishedName}},
        @{n='DC';e={$root.DnsHostName}},@{n='CapturedAt';e={$captured}},
        @{n='SearchBase';e={$SearchBase}},@{n='LDAPFilter';e={$LDAPFilter}})
$path=[IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
if ($rows.Count -gt 0) {$rows | Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8}
else {
    '"SamAccountName","Name","GroupCategory","GroupScope","DistinguishedName","OU","DC","CapturedAt","SearchBase","LDAPFilter"' |
        Set-Content -LiteralPath $path -Encoding UTF8
}
Write-Host "$($rows.Count) groups exported from $($root.DnsHostName) to $path"
