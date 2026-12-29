#Requires -Version 5.1
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
Verifie la presence des utilisateurs d'un CSV dans le domaine AD source, par UPN exact.
.EXAMPLE
.\Test-SourceADUsers.ps1 -Server 'dc01.source.example.com' -CsvPath 'C:\Migration\Liste.csv'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateNotNullOrEmpty()][string]$Server,
    [Parameter(Mandatory=$true)][ValidateNotNullOrEmpty()][string]$CsvPath,
    [ValidateNotNullOrEmpty()][string]$UpnColumn = 'Elkem UPN',
    [char]$Delimiter = ';',
    [ValidateNotNullOrEmpty()][string]$OutputCsv = (Join-Path ([System.IO.Path]::GetTempPath()) (
        'Verification-AD-Source-{0}-{1}.csv' -f (Get-Date -Format 'yyyyMMdd-HHmmss'),([guid]::NewGuid().ToString('N'))
    ))
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory -ErrorAction Stop
if (Test-Path -LiteralPath $OutputCsv) { throw "Le fichier existe deja : $OutputCsv" }
$liste = @(Import-Csv -LiteralPath $CsvPath -Delimiter $Delimiter -ErrorAction Stop)
if ($liste.Count -eq 0) { throw 'Le CSV est vide.' }
if ($UpnColumn -notin $liste[0].PSObject.Properties.Name) {
    throw "Colonne '$UpnColumn' absente : verifier les en-tetes et le separateur."
}

# La lecture doit reussir integralement avant toute classification.
$domaine = Get-ADDomain -Server $Server -ErrorAction Stop
$query = @{
    Server = $Server
    SearchBase = $domaine.DistinguishedName
    SearchScope = 'Subtree'
    Filter = '*'
    Properties = @('UserPrincipalName','Enabled')
    ErrorAction = 'Stop'
}
$users = @(Get-ADUser @query)
if ($users.Count -eq 0) {
    throw 'Aucun utilisateur AD retourne. Verifier le domaine et les droits ; aucun rapport produit.'
}

# Hashtable PowerShell : comparaison insensible a la casse.
$index = @{}
foreach ($u in $users) {
    if (-not [string]::IsNullOrWhiteSpace($u.UserPrincipalName)) {
        $cle = $u.UserPrincipalName.Trim()
        if (-not $index.ContainsKey($cle)) {
            $index[$cle] = [System.Collections.Generic.List[object]]::new()
        }
        $index[$cle].Add($u)
    }
}
$ligneCSV = 1
$resultats = @(foreach ($ligne in $liste) {
    $ligneCSV++
    $upn = ([string]$ligne.$UpnColumn).Trim()
    $correspondances = @()
    if ($upn -and $index.ContainsKey($upn)) {
        $correspondances = @($index[$upn].ToArray())
    }
    $etat = if (-not $upn) {
        'UPNSourceVide'
    } elseif ($correspondances.Count -eq 0) {
        'IntrouvableParUPN'
    } elseif ($correspondances.Count -gt 1) {
        'CorrespondanceMultiple'
    } elseif ($correspondances[0].Enabled) {
        'PresentActif'
    } else {
        'PresentDesactive'
    }
    [pscustomobject]@{
        NumeroEnregistrement = $ligneCSV - 1
        DomaineSource = $domaine.DNSRoot
        ServeurInterroge = $Server
        UPNSource = $upn
        NomListe = $ligne.'Display name'
        Etat = $etat
        NombreCorrespondances = $correspondances.Count
        SamAccountName = ($correspondances.SamAccountName -join ' | ')
        DistinguishedName = ($correspondances.DistinguishedName -join ' | ')
    }
})
$resultats | Export-Csv -LiteralPath $OutputCsv -Delimiter ';' -NoTypeInformation -Encoding UTF8 -NoClobber -ErrorAction Stop
$resultats | Group-Object Etat | Select-Object Count,Name | Format-Table -AutoSize
Write-Host "Rapport : $OutputCsv"
