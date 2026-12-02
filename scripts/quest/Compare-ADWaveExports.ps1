<#
.SYNOPSIS
Compare separate source and destination exports by unchanged sAMAccountName.
.DESCRIPTION
CSV-only; no domain connectivity required. Duplicate/empty keys are reported
as ambiguous, never silently overwritten. MissingInTarget is not proof of failure:
renaming and export scope must be checked. Reports contain sensitive identities.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceCsv,
    [Parameter(Mandatory)][string]$DestinationCsv,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
$source = @(Import-Csv -LiteralPath $SourceCsv)
$target = @(Import-Csv -LiteralPath $DestinationCsv)
$required = @('SamAccountName','OU','DistinguishedName','HasExpectedMarker','MarkerAttribute','ExpectedValue')
foreach ($path in @($SourceCsv,$DestinationCsv)) {
    $header = @(Import-Csv -LiteralPath $path | Select-Object -First 1)
    if ($header.Count -gt 0) {
        foreach ($column in $required) {
            if ($column -notin $header[0].PSObject.Properties.Name) { throw "Missing $column in $path" }
        }
    }
}
$config = @(@($source) + @($target) | ForEach-Object {
    "$($_.MarkerAttribute)=$($_.ExpectedValue)"
} | Sort-Object -Unique)
if ($config.Count -gt 1) { throw 'Exports use different marker attributes or values.' }
$index = @{}
foreach ($user in $target) {
    $key = $user.SamAccountName
    if ([string]::IsNullOrWhiteSpace($key)) { throw 'Destination export contains an empty sAMAccountName.' }
    if (-not $index.ContainsKey($key)) { $index[$key]=@() }
    $index[$key] += $user
}
$counts = @{}
foreach ($user in $source) {
    $key=$user.SamAccountName
    if ([string]::IsNullOrWhiteSpace($key)) { continue }
    if (-not $counts.ContainsKey($key)) { $counts[$key]=0 }
    $counts[$key]++
}
$results = @(foreach ($user in $source) {
    $key=$user.SamAccountName
    $matches=@()
    $status='MissingInTarget'
    if ([string]::IsNullOrWhiteSpace($key)) { $status='MissingSourceKey' }
    elseif ($counts[$key] -gt 1) { $status='AmbiguousSourceKey' }
    elseif ($index.ContainsKey($key)) {
        $matches=@($index[$key])
        if ($matches.Count -gt 1) { $status='AmbiguousTargetKey' }
        elseif ($matches[0].HasExpectedMarker -eq 'True') { $status='PresentWithMarker' }
        else { $status='PresentWithoutMarker' }
    }
    [pscustomobject]@{
        SamAccountName=$key
        Status=$status
        SourceOU=$user.OU
        SourceDN=$user.DistinguishedName
        TargetDN=(($matches | ForEach-Object {$_.DistinguishedName}) -join ' | ')
    }
})
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
function Write-Report($Rows, [string]$Name, [string]$Header) {
    $path=Join-Path $OutputDirectory $Name
    $items=@($Rows)
    if ($items.Count -gt 0) { $items | Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8 }
    else { Set-Content -LiteralPath $path -Value $Header -Encoding UTF8 }
}
$missing=@($results | Where-Object Status -eq 'MissingInTarget')
$noMarker=@($results | Where-Object Status -eq 'PresentWithoutMarker')
$header='"SamAccountName","Status","SourceOU","SourceDN","TargetDN"'
Write-Report $results 'Comparison.csv' $header
Write-Report $missing 'Absents_Destination.csv' $header
Write-Report $noMarker 'Presents_Sans_Marqueur.csv' $header
$byOU=@($missing | Group-Object SourceOU | ForEach-Object {
    [pscustomobject]@{OU=$_.Name; NombreAbsents=$_.Count}
} | Sort-Object NombreAbsents -Descending)
Write-Report $byOU 'OU_Absents.csv' '"OU","NombreAbsents"'
$summary=[pscustomobject]@{
    SourceCount=$source.Count
    DestinationAllCount=$target.Count
    DestinationMarkedCount=@($target | Where-Object HasExpectedMarker -eq 'True').Count
    MissingInTarget=$missing.Count
    PresentWithoutMarker=$noMarker.Count
    PresentWithMarker=@($results | Where-Object Status -eq 'PresentWithMarker').Count
    AmbiguousOrEmptyKey=@($results | Where-Object Status -in @('MissingSourceKey','AmbiguousSourceKey','AmbiguousTargetKey')).Count
}
$summary | Export-Csv (Join-Path $OutputDirectory 'Summary.csv') -NoTypeInformation -Encoding UTF8
$summary
$byOU | Format-Table -AutoSize | Out-Host
