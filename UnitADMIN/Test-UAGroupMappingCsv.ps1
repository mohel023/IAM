$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $ua = Join-Path $root 'ua.csv'
    $inventory = Join-Path $root 'groups.csv'
    $output = Join-Path $root 'output.csv'
    $scriptPath = Join-Path $PSScriptRoot 'New-UAGroupMappingCsv.ps1'
    @(
        [pscustomobject]@{AdministrativeUnitName='AZU-AU-DEVICES-JOI'}
        [pscustomobject]@{AdministrativeUnitName='AZU-AU-DEVICES-SPO'}
        [pscustomobject]@{AdministrativeUnitName='UA-USERS-EMEA'}
    ) | Export-Csv $ua -NoTypeInformation
    @(
        [pscustomobject]@{Id='11111111-1111-1111-1111-111111111111';DisplayName='AZU-Intune-Site Devices JOI'}
        [pscustomobject]@{Id='22222222-2222-2222-2222-222222222222';DisplayName='AZU-Intune-Site Devices SPO'}
        [pscustomobject]@{Id='33333333-3333-3333-3333-333333333333';DisplayName='Unrelated JOI'}
    ) | Export-Csv $inventory -NoTypeInformation
    & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output -Code JOI
    $result = @(Import-Csv $output)
    if ($result.Count -ne 1 -or $result[0].SourceGroupId -ne '11111111-1111-1111-1111-111111111111') { throw 'Pilot mapping failed.' }
    & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output -Force
    if (@(Import-Csv $output).Count -ne 2) { throw 'Full mapping failed.' }
    $caught=$false
    try { & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output } catch { $caught=$true }
    if (-not $caught) { throw 'Existing output should require Force.' }
    Remove-Item $output
    [pscustomobject]@{Id='44444444-4444-4444-4444-444444444444';DisplayName='AZU-Intune-Site Devices Extra JOI'} |
        Export-Csv $inventory -NoTypeInformation -Append
    $caught=$false
    try { & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output -Code JOI } catch { $caught=$true }
    if (-not $caught -or (Test-Path $output)) { throw 'Ambiguous match must not produce a final CSV.' }
    $caught=$false
    try { & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output -Code XXX } catch { $caught=$true }
    if (-not $caught -or (Test-Path $output)) { throw 'Unknown code must fail without final CSV.' }
    # Missing group case.
    @(Import-Csv $inventory | Where-Object DisplayName -notlike '*SPO') | Export-Csv $inventory -NoTypeInformation
    $caught=$false
    try { & $scriptPath -AdministrativeUnitsCsv $ua -GroupInventoryCsv $inventory -OutputCsv $output -Code SPO } catch { $caught=$true }
    if (-not $caught -or (Test-Path $output)) { throw 'Missing group must fail without final CSV.' }
    Write-Host 'PASS: pilot and full mapping, prefix isolation, overwrite protection, ambiguity, unknown code, missing group.'
} finally {
    Remove-Item $root -Recurse -Force
}
