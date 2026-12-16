#Requires -Modules ActiveDirectory
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$CsvPath,
    [Parameter(Mandatory)][string]$Server,
    [Parameter(Mandatory)][string]$ReportDirectory,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
$rows = @(Import-Csv -LiteralPath $CsvPath)
if (-not $rows.Count) { throw 'CSV is empty; nothing to import.' }
foreach ($column in 'UserPrincipalName','PreferredDataLocation','OnPremisesSyncEnabled') {
    if ($column -notin $rows[0].PSObject.Properties.Name) { throw "Missing column: $column" }
}
$duplicates = @($rows | Group-Object UserPrincipalName | Where-Object Count -gt 1)
if ($duplicates.Count) { throw 'Duplicate UPNs in CSV; resolve before running.' }
New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
# Read AD once, avoiding construction of LDAP filters from CSV content.
$index = @{}
Get-ADUser -Server $Server -Filter * -Properties 'msDS-preferredDataLocation' | ForEach-Object {
    if ($_.UserPrincipalName) {
        $key = $_.UserPrincipalName
        if (-not $index.ContainsKey($key)) { $index[$key] = @() }
        $index[$key] += $_
    }
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$journal = Join-Path $ReportDirectory "PDL-AD-Journal-$stamp.csv"
$report = foreach ($row in $rows) {
    $upn = ([string]$row.UserPrincipalName).Trim()
    $pdl = ([string]$row.PreferredDataLocation).Trim()
    $r = [ordered]@{ UPN=$upn; CloudPDL=$pdl; ADPDL=''; DN=''; ObjectGUID=''; Status=''; Error='' }
    try {
        if (-not $upn -or -not $pdl -or $row.OnPremisesSyncEnabled -ne 'True') {
            $r.Status = 'SkippedInvalidOrCloudOnly'
        } elseif (-not $index.ContainsKey($upn)) {
            $r.Status = 'NotFound'
        } elseif (@($index[$upn]).Count -ne 1) {
            $r.Status = 'Ambiguous'
        } else {
            $ad = $index[$upn][0]
            $current = [string]$ad.'msDS-preferredDataLocation'
            $r.ADPDL = $current
            $r.DN = $ad.DistinguishedName
            $r.ObjectGUID = [string]$ad.ObjectGUID
            if ($current -eq $pdl) {
                $r.Status = 'Identical'
            } elseif (-not [string]::IsNullOrWhiteSpace($current)) {
                $r.Status = 'ConflictNoChange'
            } elseif (-not $Apply) {
                $r.Status = 'SimulationWouldSet'
            } elseif ($PSCmdlet.ShouldProcess($ad.DistinguishedName, "Set PDL to $pdl")) {
                # Persist the old value before writing; failure to journal prevents mutation.
                [pscustomobject]$r | Export-Csv $journal -Append -NoTypeInformation -Encoding UTF8
                Set-ADUser -Server $Server -Identity $ad.ObjectGUID -Replace @{'msDS-preferredDataLocation'=$pdl}
                $check = Get-ADUser -Server $Server -Identity $ad.ObjectGUID -Properties 'msDS-preferredDataLocation'
                if ([string]$check.'msDS-preferredDataLocation' -ne $pdl) { throw 'Read-back verification failed.' }
                $r.Status = 'UpdatedVerified'
            } else {
                $r.Status = 'NotApplied'
            }
        }
    } catch {
        $r.Status = 'Error'
        $r.Error = $_.Exception.Message
    }
    [pscustomobject]$r
}
$path = Join-Path $ReportDirectory "PDL-AD-Report-$stamp.csv"
$report | Export-Csv $path -NoTypeInformation -Encoding UTF8
$report | Group-Object Status | Select-Object Name,Count
Write-Host "Report: $path"
if (@($report | Where-Object Status -eq 'Error').Count) { throw "Some operations failed. Review $path and the journal." }
