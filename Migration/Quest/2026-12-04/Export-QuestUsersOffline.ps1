#requires -Modules ActiveDirectory
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string[]]$SearchBase,
 [Parameter(Mandatory)][string]$OutputCsv,
 [string]$LDAPFilter = '(&(objectCategory=person)(objectClass=user))',
 [string]$Server
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory
$p = @{LDAPFilter=$LDAPFilter; SearchScope='Subtree'; Properties=@('mail','employeeID','SIDHistory','whenCreated','DisplayName','UserPrincipalName')}
if ($Server) { $p.Server = $Server }
$users = @($SearchBase | ForEach-Object { Get-ADUser @p -SearchBase $_ } | Sort-Object ObjectGUID -Unique)
if (-not $users.Count) { throw 'Aucun utilisateur trouve. Verifier le filtre et les OU.' }
if (Test-Path -LiteralPath $OutputCsv) { throw 'Le fichier existe deja. Choisir un autre nom.' }
$users | ForEach-Object {
 [pscustomobject]@{
 SamAccountName=$_.SamAccountName; DisplayName=$_.DisplayName; UPN=$_.UserPrincipalName;
 Mail=$_.mail; EmployeeID=$_.employeeID; Enabled=$_.Enabled;
 WhenCreated=$_.whenCreated.ToString('o'); SID=[string]$_.SID;
 SIDHistory=(@($_.SIDHistory | ForEach-Object { [string]$_ }) -join ';');
 ObjectGUID=[string]$_.ObjectGUID; DN=$_.DistinguishedName
 }
} | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding UTF8 -Delimiter ';'
[pscustomobject]@{Exported=$users.Count; File=(Resolve-Path -LiteralPath $OutputCsv).Path; LDAPFilter=$LDAPFilter; SearchBase=($SearchBase -join ';')} | Format-List
