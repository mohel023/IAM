#Requires -Version 5.1
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
Exporte les utilisateurs d'un domaine AD avec UPN, mail et DN.
.DESCRIPTION
Lecture seule. Tous les utilisateurs du domaine du DC indique, actifs et
desactives, sans filtre OU ou attribut de migration. Ne parcourt pas la foret.
MailAddress correspond a l'attribut mail, pas a tous les proxyAddresses.
.EXAMPLE
.\Export-ADUsersDirectory.ps1 -Server 'dc01.example.com'
.EXAMPLE
.\Export-ADUsersDirectory.ps1 -Server 'dc01.example.com' -OutputCsv 'C:\Migration\AD-Users.csv'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Server,

    [ValidateNotNullOrEmpty()]
    [string]$OutputCsv = (Join-Path ([System.IO.Path]::GetTempPath()) (
        'AD-Users-{0}-{1}.csv' -f (Get-Date -Format 'yyyyMMdd-HHmmss'),([guid]::NewGuid().ToString('N'))
    ))
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory -ErrorAction Stop
$domain = Get-ADDomain -Server $Server -ErrorAction Stop

if (Test-Path -LiteralPath $OutputCsv) {
    throw "Le fichier existe deja : $OutputCsv"
}

# Terminer la lecture avant export pour eviter un inventaire partiel
# si une erreur AD survient pendant la requete.
$query = @{
    Server = $Server
    SearchBase = $domain.DistinguishedName
    SearchScope = 'Subtree'
    Filter = '*'
    Properties = @('UserPrincipalName','mail','Enabled')
    ErrorAction = 'Stop'
}
$users = @(Get-ADUser @query)
if ($users.Count -eq 0) {
    throw "Aucun utilisateur retourne pour $($domain.DNSRoot). Aucun CSV cree."
}
$users |
    Select-Object Name,SamAccountName,UserPrincipalName,
        @{Name='MailAddress';Expression={$_.mail}},
        DistinguishedName,Enabled |
    Export-Csv -LiteralPath $OutputCsv -Delimiter ';' -NoTypeInformation -Encoding UTF8 -NoClobber -ErrorAction Stop

Write-Host "Domaine : $($domain.DNSRoot)"
Write-Host "Utilisateurs exportes : $($users.Count)"
Write-Host "Export cree : $OutputCsv"
