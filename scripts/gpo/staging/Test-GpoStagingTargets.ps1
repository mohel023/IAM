#Requires -Version 5.1
<#
.SYNOPSIS
Read-only comparison of selected Excel GPOs, old target GUIDs and current target inventory.
.NOTES
Writes a local CSV only. Never imports, creates, disables, deletes or remaps a GPO.
Name candidates require manual validation; no automatic recovery approval is produced.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExcelPath,
    [Parameter(Mandatory)][string]$PreviousReportPath,
    [Parameter(Mandatory)][string]$TargetDomain,
    [Parameter(Mandatory)][string]$TargetServer,
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$NameColumn='Name',
    [string]$IdColumn='ID',
    [string]$ActionColumn='Final Action',
    [string]$WorksheetName,
    [ValidateRange(1,1048576)][int]$HeaderRow=1
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Use Windows PowerShell 5.1 (powershell.exe).'}
Import-Module GroupPolicy -ErrorAction Stop
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module ImportExcel -ErrorAction Stop
if(Test-Path -LiteralPath $OutputPath){throw 'Choose a new OutputPath; diagnostic reports are not overwritten.'}
$domain=Get-ADDomain -Identity $TargetDomain -Server $TargetServer
$root=Get-ADRootDSE -Server $TargetServer
if($root.defaultNamingContext -ine $domain.DistinguishedName){throw 'Selected DC does not host requested target domain.'}
$excelArgs=@{Path=$ExcelPath;StartRow=$HeaderRow};if($WorksheetName){$excelArgs.WorksheetName=$WorksheetName}
$rows=@(Import-Excel @excelArgs)
if(!$rows.Count){throw 'Excel has no data rows.'}
foreach($column in @($NameColumn,$IdColumn,$ActionColumn)){
    if($rows[0].PSObject.Properties.Name -notcontains $column){throw "Missing Excel column: $column"}
}
$history=@(Import-Csv -LiteralPath $PreviousReportPath)
$all=@(Get-GPO -All -Domain $TargetDomain -Server $TargetServer)
$byId=@{};foreach($g in $all){$byId[([guid]$g.Id).ToString()]=$g}
$result=@(foreach($row in $rows){
    if(([string]$row.PSObject.Properties[$ActionColumn].Value).Trim() -ine 'To keep'){continue}
    $name=([string]$row.PSObject.Properties[$NameColumn].Value).Trim()
    $source=([guid]([string]$row.PSObject.Properties[$IdColumn].Value)).ToString()
    $prior=@($history | Where-Object {([string]$_.SourceGpoId).Trim('{}') -ieq $source})
    $recorded='';$current=$null;$status='';$detail=''
    $candidates=@($all | Where-Object DisplayName -ieq $name)
    if($prior.Count -ne 1){$status='HistoryMissingOrAmbiguous';$detail='Expected one old report row for source GUID.'}
    else{
        $ids=@()
        if($prior[0].PSObject.Properties.Name -contains 'TargetGpoId' -and [string]$prior[0].TargetGpoId){$ids+=([guid]$prior[0].TargetGpoId).ToString()}
        foreach($m in [regex]::Matches([string]$prior[0].Detail,'(?i)GPO\s+cible\s+\{?([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})\}?')){$ids+=([guid]$m.Groups[1].Value).ToString()}
        $ids=@($ids | Sort-Object -Unique)
        if($ids.Count -ne 1){$status='HistoryGuidMissingOrConflicting'}
        else{
            $recorded=$ids[0]
            if($byId.ContainsKey($recorded)){
                $current=$byId[$recorded]
                $status=if($current.DisplayName -ieq $name){'RecordedGuidFound'}else{'RecordedGuidNameMismatch'}
            }
            elseif($candidates.Count -eq 1){$status='RecordedGuidMissingNameCandidate';$detail='Different GUID found by name. Manual validation required; no remapping performed.'}
            elseif($candidates.Count -gt 1){$status='RecordedGuidMissingAmbiguousName'}
            else{$status='RecordedGuidAndNameMissing';$detail='Check domain/DC, replication, deletion or previous report provenance.'}
        }
    }
    [pscustomobject]@{
        SourceGpoId=$source;Name=$name;RecordedTargetGuid=$recorded;Status=$status
        GuidMatchedName=if($current){$current.DisplayName}else{''}
        CurrentGpoStatus=if($current){[string]$current.GpoStatus}else{''}
        NameCandidateGuids=(@($candidates | ForEach-Object {[string]$_.Id}) -join ';')
        Domain=$TargetDomain;Server=$TargetServer;Detail=$detail
    }
})
$result | Export-Csv -LiteralPath $OutputPath -NoTypeInformation -Encoding UTF8
$result | Group-Object Status | Select-Object Count,Name
Write-Host "Read-only diagnosis complete. CSV: $OutputPath"
