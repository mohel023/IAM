#Requires -Version 5.1
<#
.SYNOPSIS
Reprend les seules lignes Ready du dernier rapport, avec continuation sur erreur.
.EXAMPLE
.\Continue-GpoImport.ps1 -Settings $Nouveau
.EXAMPLE
.\Continue-GpoImport.ps1 -Settings $Nouveau -Apply
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][hashtable]$Settings,
    [string]$Root,
    [string]$PreviousReportPath,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
$engine=Join-Path $PSScriptRoot 'Import-GpoStaging.ps1'
if(!(Test-Path -LiteralPath $engine)){throw 'Place Continue-GpoImport.ps1 next to Import-GpoStaging.ps1 and GpoStaging.psm1.'}
foreach($key in @('ExcelPath','BackupPath','TargetDomain','TargetServer')){
    if(!$Settings.ContainsKey($key) -or [string]::IsNullOrWhiteSpace([string]$Settings[$key])){throw "Missing Settings key: $key"}
}
if(!$Root){$Root=Split-Path -Parent ([IO.Path]::GetFullPath([string]$Settings.ExcelPath))}
if(!(Test-Path -LiteralPath $Root -PathType Container)){throw 'Report root directory does not exist.'}
if($PreviousReportPath){$previous=Get-Item -LiteralPath $PreviousReportPath -ErrorAction Stop}
else{
    $previous=Get-ChildItem -LiteralPath $Root -Filter 'ImportNew*-apply*.csv' -File |
        Where-Object Name -NotLike '*.errors.csv' |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
}
if(!$previous){throw 'No application report found. Specify -PreviousReportPath.'}
if($previous.Name -like '*.errors.csv'){throw 'Use a MAIN application report, not errors.csv.'}
$rows=@(Import-Csv -LiteralPath $previous.FullName -ErrorAction Stop)
if(!$rows.Count){throw 'Previous application report is empty.'}
foreach($key in @('Name','Status','SourceGpoId')){
    if($rows[0].PSObject.Properties.Name -notcontains $key){throw "Not a staging application report: missing $key"}
}
$ready=@($rows | Where-Object Status -eq 'Ready')
if(!$ready.Count){Write-Host "No Ready rows in $($previous.FullName). Review previous Error / ImportedReviewRequired rows separately.";return}
$names=@();$seen=@{}
foreach($row in $ready){
    $name=([string]$row.Name).Trim()
    if(!$name){throw 'A Ready row has an empty name.'}
    [void][guid]$row.SourceGpoId
    if($seen.ContainsKey($name)){throw "Duplicate Ready name: $name"}
    $seen[$name]=$true;$names+=$name
}
$p=$Settings.Clone()
foreach($key in @('PreviousReportPath','OnlyName','ExcludeName','ReportPath','Apply','ContinueOnError','WhatIf','Confirm')){$p.Remove($key)}
$p.Mode='ImportNew'
$stamp=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)
$kind=if($Apply){'apply'}else{'preview'}
$report=Join-Path $Root ("ImportNew-suite-$kind-$stamp.csv")
Write-Host "Previous report: $($previous.FullName)"
Write-Host "Selected Ready GPOs: $($names.Count)"
Write-Host "Target DC: $($p.TargetServer)"
Write-Host "New report: $report"
if($Apply -and !$PSCmdlet.ShouldProcess("$($names.Count) GPOs on $($p.TargetServer)",'Import remaining GPOs; continue after individual errors')){return}
$failure=$null
try{
    & $engine @p -OnlyName $names -ReportPath $report -Apply:$Apply -ContinueOnError -Confirm:$false
}
catch{$failure=$_}
finally{
    if(Test-Path -LiteralPath $report){
        Write-Host 'Summary:'
        Import-Csv -LiteralPath $report | Group-Object Status | Select-Object Count,Name | Format-Table -AutoSize | Out-Host
        $errors=[IO.Path]::ChangeExtension($report,'errors.csv')
        Write-Host "Main report: $report"
        if(Test-Path -LiteralPath $errors){
            Write-Host "Errors: $errors"
            $failed=@(Import-Csv -LiteralPath $errors)
            if($failed.Count){$failed | Select-Object Name,Stage,Detail | Format-Table -Wrap | Out-Host}
        }
    }
}
if($failure){throw $failure}
