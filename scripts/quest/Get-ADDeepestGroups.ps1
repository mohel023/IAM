#Requires -Version 5.1
<#
.SYNOPSIS
Classe les groupes du domaine par profondeur descendante d'imbrication.
.DESCRIPTION
Lecture seule. Profondeur 0 = aucun sous-groupe du domaine inventorie.
Les groupes lies a une boucle sont exclus avec avertissement.
Les groupes d'autres domaines et les FSP ne sont pas parcourus.
Necessite RSAT ActiveDirectory et des droits de lecture complets.
.EXAMPLE
.\Get-ADDeepestGroups.ps1 | Format-List
.EXAMPLE
.\Get-ADDeepestGroups.ps1 -Server dc01.target.example -Top 20
#>
[CmdletBinding()]
param(
    [string]$Server,
    [ValidateRange(1, 2147483647)]
    [int]$Top = 10
)

$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory -ErrorAction Stop

if ([string]::IsNullOrWhiteSpace($Server)) {
    $Server = [string](Get-ADDomainController -Discover -Service ADWS -ErrorAction Stop).HostName
}
$Base = (Get-ADRootDSE -Server $Server -ErrorAction Stop).defaultNamingContext
$Groupes = @(Get-ADGroup -Filter * -Server $Server -SearchBase $Base -SearchScope Subtree -Properties member -ErrorAction Stop)
$Index = @{}
foreach ($Groupe in $Groupes) {
    $Index[$Groupe.DistinguishedName] = $Groupe
}
$Cache = @{}
$EnCours = @{}
$Exclus = [System.Collections.Generic.List[string]]::new()

function Get-Profondeur {
    param([string]$DN)
    if ($EnCours.ContainsKey($DN)) {
        throw "Imbrication circulaire detectee : $DN"
    }
    if ($Cache.ContainsKey($DN)) { return $Cache[$DN] }
    $EnCours[$DN] = $true
    try {
        $Maximum = 0
        foreach ($Membre in $Index[$DN].member) {
            if ($Index.ContainsKey($Membre)) {
                $Niveau = 1 + (Get-Profondeur -DN $Membre)
                if ($Niveau -gt $Maximum) { $Maximum = $Niveau }
            }
        }
        $Cache[$DN] = $Maximum
        return $Maximum
    }
    finally { $EnCours.Remove($DN) }
}

$Resultats = foreach ($Groupe in $Groupes) {
    try {
        $Profondeur = Get-Profondeur -DN $Groupe.DistinguishedName
        [PSCustomObject]@{
            Groupe     = $Groupe.SamAccountName
            Profondeur = $Profondeur
            CheminAD   = $Groupe.DistinguishedName
            Serveur    = $Server
        }
    }
    catch {
        if ($_.Exception.Message -like 'Imbrication circulaire detectee*') {
            $Exclus.Add($Groupe.SamAccountName)
            Write-Warning "Boucle accessible depuis : $($Groupe.SamAccountName)"
        }
        else { throw }
    }
}
if ($Exclus.Count -gt 0) {
    Write-Warning "Classement partiel : $($Exclus.Count) groupes lies a une boucle exclus."
}
$Resultats |
    Sort-Object @{ Expression = 'Profondeur'; Descending = $true }, Groupe |
    Select-Object -First $Top
