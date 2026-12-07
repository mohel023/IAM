#Requires -Version 5.1
<#
.SYNOPSIS
Consolide les CSV GPO locaux en un bilan unique, sans connexion ni modification AD.
.NOTES
Deduplication par GUID source (nom si aucun GUID disponible). La derniere execution
prime sur les lignes Ready/Preview des lots suivants. Chronologie: LastWriteTimeUtc
locale des fichiers. Les anciens rapports copies peuvent modifier cette chronologie.
#>
[CmdletBinding()]
param(
    [string]$Root='D:\Project\MigrationData',
    [string]$OutputPath,
    [string[]]$Patterns=@('ImportNew*.csv','Recovery*.csv','ImportReport*.csv')
)
$ErrorActionPreference='Stop'
if(!(Test-Path -LiteralPath $Root -PathType Container)){throw 'Report directory not found.'}
if(!$OutputPath){$OutputPath=Join-Path $Root ('Gpo-Bilan-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.csv')}
if(Test-Path -LiteralPath $OutputPath){throw 'Choose a new OutputPath.'}
$known=@('ImportedVerifiedStructure','ImportedReviewRequired','Imported','Error','Blocked','InProgress','Ready','Preview','Simulation','WhatIf','WhatIfOrDeclined','Skipped')
$executed=@('ImportedVerifiedStructure','ImportedReviewRequired','Imported','Error','InProgress')
$files=@(Get-ChildItem -LiteralPath $Root -File -Filter '*.csv' | Where-Object {
    $name=$_.Name; @($Patterns | Where-Object {$name -like $_}).Count -gt 0
} | Sort-Object LastWriteTimeUtc,FullName)
$all=@(foreach($file in $files){
    foreach($row in @(Import-Csv -LiteralPath $file.FullName)){
        if($row.PSObject.Properties.Name -notcontains 'Status' -or $row.PSObject.Properties.Name -notcontains 'Name'){continue}
        if($row.Status -notin $known -or [string]::IsNullOrWhiteSpace([string]$row.Name)){continue}
        function Cell([string]$Column){if($row.PSObject.Properties.Name -contains $Column){return [string]$row.$Column};return ''}
        $source=(Cell 'SourceGpoId').Trim().Trim('{}').ToLowerInvariant()
        if($source){$source=([guid]$source).ToString()}
        [pscustomobject]@{
            SourceGpoId=$source;Name=([string]$row.Name).Trim();TargetGpoId=(Cell 'TargetGpoId')
            Status=[string]$row.Status;Stage=(Cell 'Stage');Detail=(Cell 'Detail')
            Report=$file.FullName;ReportTimeUtc=$file.LastWriteTimeUtc
        }
    }
})
if(!$all.Count){throw 'No recognized GPO report rows found.'}
# Complete missing GUIDs only where the same name unambiguously maps to one source GUID.
$idsByName=@{}
foreach($row in $all){if(!$idsByName.ContainsKey($row.Name)){$idsByName[$row.Name]=@()};if($row.SourceGpoId){$idsByName[$row.Name]+=$row.SourceGpoId}}
$groups=@{}
foreach($row in $all){
    $ids=@($idsByName[$row.Name] | Sort-Object -Unique)
    $key=if($row.SourceGpoId){'guid:'+$row.SourceGpoId}elseif($ids.Count -eq 1){'guid:'+$ids[0]}else{'name:'+$row.Name.ToLowerInvariant()}
    if(!$groups.ContainsKey($key)){$groups[$key]=@()};$groups[$key]+=$row
}
$result=@(foreach($key in $groups.Keys){
    $history=@($groups[$key] | Sort-Object ReportTimeUtc,Report)
    $operations=@($history | Where-Object {$_.Status -in $executed -and $_.Stage -ne 'Preflight'})
    $last=if($operations.Count){$operations[-1]}else{$history[-1]}
    $targets=@($history | Where-Object Status -in @('ImportedVerifiedStructure','ImportedReviewRequired','Imported') | ForEach-Object {$_.TargetGpoId} | Where-Object {$_} | Sort-Object -Unique)
    $ambiguous=($key -like 'name:*' -and @($idsByName[$last.Name] | Sort-Object -Unique).Count -gt 1)
    $category=switch($last.Status){
        'ImportedVerifiedStructure' {'ImporteVerifie'}
        'ImportedReviewRequired' {'ImporteAVerifier'}
        'Imported' {'ImporteNonVerifie'}
        'Error' {'Erreur'}
        'Blocked' {'Blocage'}
        'InProgress' {'EtatIndetermine'}
        default {'NonTraite'}
    }
    $intervention=($category -in @('ImporteAVerifier','ImporteNonVerifie','Erreur','Blocage','EtatIndetermine') -or $targets.Count -gt 1 -or $ambiguous)
    [pscustomobject]@{
        Name=$last.Name;SourceGpoId=if($key -like 'guid:*'){$key.Substring(5)}else{''}
        TargetGpoId=$last.TargetGpoId;Statut=$last.Status;Categorie=$category
        InterventionRequise=if($intervention){'Oui'}else{'Non'}
        MotifIdentite=if($targets.Count -gt 1){'Plusieurs GUID cibles avec import signale: verifier objets actifs'}elseif($ambiguous){'Nom ambigu sans GUID source'}else{''}
        Stage=$last.Stage;Detail=$last.Detail;RapportRetenu=$last.Report
        DateRapportUtc=$last.ReportTimeUtc.ToString('o')
        HistoriqueErreurs=(@($history | Where-Object Status -in @('Error','Blocked') | ForEach-Object {$_.Detail} | Where-Object {$_} | Sort-Object -Unique) -join ' | ')
    }
})
$total=$result.Count
$imported=@($result | Where-Object Categorie -in @('ImporteVerifie','ImporteAVerifier','ImporteNonVerifie')).Count
$verified=@($result | Where-Object Categorie -eq 'ImporteVerifie').Count
$errors=@($result | Where-Object Statut -eq 'Error').Count
$interventions=@($result | Where-Object InterventionRequise -eq 'Oui').Count
$pending=@($result | Where-Object Categorie -eq 'NonTraite').Count
$result | Sort-Object @{Expression='InterventionRequise';Descending=$true},Name |
    Select-Object @{N='TotalGPO';E={$total}},@{N='TotalImportesSignales';E={$imported}},@{N='TotalImportesVerifies';E={$verified}},@{N='TotalErreurs';E={$errors}},@{N='TotalInterventions';E={$interventions}},@{N='TotalNonTraites';E={$pending}},* |
    Export-Csv -LiteralPath $OutputPath -NoTypeInformation -Encoding UTF8
[pscustomobject]@{TotalGPO=$total;ImportesSignales=$imported;ImportesVerifies=$verified;Erreurs=$errors;Interventions=$interventions;NonTraites=$pending;Rapport=$OutputPath} | Format-List
