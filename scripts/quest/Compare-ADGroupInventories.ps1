<#
.SYNOPSIS
Compare group inventories by unchanged sAMAccountName, never by OU.
.DESCRIPTION
Default source types: Security DomainLocal, Security Global, all Distribution.
IncludeUniversalSecurity adds universal security groups.
Duplicate and empty keys are flagged. Presence is not proof of Quest linkage,
membership synchronization, SIDHistory or functional validation.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceCsv,
    [Parameter(Mandatory)][string]$DestinationCsv,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$IncludeUniversalSecurity
)
$ErrorActionPreference='Stop'
$source=@(Import-Csv -LiteralPath $SourceCsv)
$target=@(Import-Csv -LiteralPath $DestinationCsv)
foreach ($dataset in @(@{Name='Source';Rows=$source},@{Name='Destination';Rows=$target})) {
    foreach ($row in $dataset.Rows) {
        foreach ($column in @('SamAccountName','GroupCategory','GroupScope','DistinguishedName','OU')) {
            if ($column -notin $row.PSObject.Properties.Name) {throw "Missing $column in $($dataset.Name) CSV"}
        }
        if ($row.GroupCategory -notin @('Security','Distribution')) {throw 'Invalid group category'}
        if ($row.GroupScope -notin @('DomainLocal','Global','Universal')) {throw 'Invalid group scope'}
    }
}
$index=@{}
foreach ($group in $target) {
    $key=$group.SamAccountName
    if ([string]::IsNullOrWhiteSpace($key)) {throw 'Empty destination sAMAccountName'}
    if (-not $index.ContainsKey($key)) {$index[$key]=@()}
    $index[$key]+=$group
}
$counts=@{}
foreach ($group in $source) {
    $key=$group.SamAccountName
    if ([string]::IsNullOrWhiteSpace($key)) {continue}
    if (-not $counts.ContainsKey($key)) {$counts[$key]=0}
    $counts[$key]++
}
$selected=@($source | Where-Object {
    $_.GroupCategory -eq 'Distribution' -or
    ($_.GroupCategory -eq 'Security' -and
        ($_.GroupScope -in @('DomainLocal','Global') -or $IncludeUniversalSecurity))
})
$results=@(foreach ($group in $selected) {
    $key=$group.SamAccountName
    $matches=@()
    $status='MissingInTarget'
    if ([string]::IsNullOrWhiteSpace($key)) {$status='MissingSourceKey'}
    elseif ($counts[$key] -gt 1) {$status='AmbiguousSourceKey'}
    elseif ($index.ContainsKey($key)) {
        $matches=@($index[$key])
        if ($matches.Count -gt 1) {$status='AmbiguousTargetKey'}
        elseif ($group.GroupCategory -ne $matches[0].GroupCategory -or $group.GroupScope -ne $matches[0].GroupScope) {
            $status='PresentDifferentTypeOrScope'
        }
        else {$status='PresentSameTypeAndScope'}
    }
    [pscustomobject]@{
        SamAccountName=$key
        Name=$group.Name
        SourceCategory=$group.GroupCategory
        SourceScope=$group.GroupScope
        Status=$status
        SourceOU=$group.OU
        SourceDN=$group.DistinguishedName
        TargetOU=(($matches | ForEach-Object {$_.OU}) -join ' | ')
        TargetDN=(($matches | ForEach-Object {$_.DistinguishedName}) -join ' | ')
        TargetCategory=(($matches | ForEach-Object {$_.GroupCategory}) -join ' | ')
        TargetScope=(($matches | ForEach-Object {$_.GroupScope}) -join ' | ')
    }
})
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
function Write-Report($Rows,[string]$Name,[string]$Header) {
    $items=@($Rows)
    $path=Join-Path $OutputDirectory $Name
    if ($items.Count -gt 0) {$items | Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8}
    else {Set-Content -LiteralPath $path -Value $Header -Encoding UTF8}
}
$header='"SamAccountName","Name","SourceCategory","SourceScope","Status","SourceOU","SourceDN","TargetOU","TargetDN","TargetCategory","TargetScope"'
$missing=@($results | Where-Object Status -eq 'MissingInTarget')
Write-Report $results 'Comparison.csv' $header
Write-Report $missing 'Missing-All.csv' $header
Write-Report @($missing | Where-Object {$_.SourceCategory -eq 'Security' -and $_.SourceScope -eq 'DomainLocal'}) 'Missing-Security-DomainLocal.csv' $header
Write-Report @($missing | Where-Object {$_.SourceCategory -eq 'Security' -and $_.SourceScope -eq 'Global'}) 'Missing-Security-Global.csv' $header
Write-Report @($missing | Where-Object SourceCategory -eq 'Distribution') 'Missing-Distribution.csv' $header
Write-Report @($results | Where-Object Status -eq 'PresentDifferentTypeOrScope') 'Different-Type-Or-Scope.csv' $header
Write-Report @($results | Where-Object Status -in @('MissingSourceKey','AmbiguousSourceKey','AmbiguousTargetKey')) 'Ambiguous-Keys.csv' $header
$byOU=@($missing | Group-Object SourceOU | ForEach-Object {
    [pscustomobject]@{SourceOU=$_.Name;MissingCount=$_.Count}
} | Sort-Object MissingCount -Descending)
Write-Report $byOU 'Missing-By-SourceOU.csv' '"SourceOU","MissingCount"'
$summary=@($results | Group-Object SourceCategory,SourceScope,Status | ForEach-Object {
    $first=$_.Group[0]
    [pscustomobject]@{Category=$first.SourceCategory;Scope=$first.SourceScope;Status=$first.Status;Count=$_.Count}
})
Write-Report $summary 'Summary.csv' '"Category","Scope","Status","Count"'
$summary | Format-Table -AutoSize | Out-Host
Write-Host "Selected source groups: $($selected.Count); unmatched: $($missing.Count)"
Write-Warning 'MissingInTarget means no matching sAMAccountName in this export. Check Quest renaming, scope and export dates before concluding migration failure.'
