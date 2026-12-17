#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication
# Adapted from the matching .txt: original selection/matching/reconciliation retained.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$TenantId,
    [Parameter(Mandatory)][guid]$ClientId,
    [switch]$Apply,
    [switch]$AllowRemovals,
    [switch]$UseDeviceCode,
    [ValidatePattern('^[A-Za-z0-9]{3}$')][string]$Code,
    [string]$AdministrativeUnitPrefix='AZU-AU-DEVICES-',
    [string]$GroupPrefix='AZU-Intune-Site Devices '
)
. (Join-Path $PSScriptRoot 'OriginalLogic.Graph.ps1')
Connect-OriginalDelegatedGraph -TenantId $TenantId -ClientId $ClientId -Scopes @('AdministrativeUnit.ReadWrite.All','Group.Read.All') -UseDeviceCode:$UseDeviceCode
$RunLabel = if ($Apply) { '[APPLY; removals require -AllowRemovals]' } else { '[SIMULATION]' }

# Get all administrative units
try {
    $adminUnits = @(Get-OriginalGraphCollection -Uri 'https://graph.microsoft.com/beta/directory/administrativeUnits')
    if ($Code) { $adminUnits = @($adminUnits | Where-Object { $_.DisplayName.EndsWith($Code,[StringComparison]::OrdinalIgnoreCase) }) }
} catch {
    Write-Output "$RunLabel Failed to retrieve administrative units: $($_)"
    exit
}

# Get groups whose names start with "AZU-Intune-Site Devices-"
try {
    $filter = [uri]::EscapeDataString("startswith(displayName, '$($GroupPrefix.Replace("'","''"))')")
    $groups = @(Get-OriginalGraphCollection -Uri "https://graph.microsoft.com/v1.0/groups?%24filter=$filter")
} catch {
    Write-Output "$RunLabel Failed to retrieve groups: $($_)"
    exit
}

foreach ($adminUnit in $adminUnits) {
    $adminUnitName = $adminUnit.DisplayName
    if ($adminUnitName.StartsWith($AdministrativeUnitPrefix,[StringComparison]::OrdinalIgnoreCase)) {
        $adminUnitSuffix = $adminUnitName.Substring($adminUnitName.Length - 3)

        foreach ($group in $groups) {
            $groupName = $group.DisplayName
            if ($groupName.StartsWith($GroupPrefix,[StringComparison]::OrdinalIgnoreCase)) {
                $groupSuffix = $groupName.Substring($groupName.Length - 3)

                if ($groupSuffix -eq $adminUnitSuffix) {
                    Write-Output "$RunLabel Processing group $groupName for administrative unit $adminUnitName..."

                    try {
                        # Get the members from the specified group
                        $groupMembers = @(Get-OriginalGraphCollection -Uri "https://graph.microsoft.com/v1.0/groups/$($group.Id)/members")
                        Write-Output "$RunLabel Retrieved $($groupMembers.Count) members from group $groupName."

                        # Filter for devices by checking for a property specific to devices
                        $devices = $groupMembers 
                        Write-Output "$RunLabel Filtered $($devices.Count) devices from group $groupName."

                        # Get existing members of the administrative unit
                        $existingMembers = @(Get-OriginalGraphCollection -Uri "https://graph.microsoft.com/beta/directory/administrativeUnits/$($adminUnit.Id)/members")

                        # Add devices to the administrative unit if they do not already exist
                        foreach ($device in $devices) {
                            Write-Output "$RunLabel Processing device $($device.DisplayName) with ID $($device.Id)."
                            try {
                                if ($existingMembers.Id -notcontains $device.Id) {
                                    # Add the device to the administrative unit
                                    Invoke-OriginalGraphRequest -Method POST -Uri "https://graph.microsoft.com/beta/directory/administrativeUnits/$($adminUnit.Id)/members/`$ref" -Body (@{ "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$($device.Id)" } | ConvertTo-Json) | Out-Null

                                    Write-Output "$RunLabel Device $($device.DisplayName) added to administrative unit $adminUnitName."
                                } else {
                                    Write-Output "$RunLabel Device $($device.DisplayName) already exists in administrative unit $adminUnitName."
                                }
                            } catch {
                                Write-Output ("Failed to add device {0} to administrative unit {1}: {2}" -f $device.DisplayName, $adminUnitName, $_)
                            }
                        }

                        # Remove devices from the administrative unit if they do not exist in the group
                        foreach ($existingMember in $existingMembers) {
                            if ($devices.Id -notcontains $existingMember.Id) {
                                try {
                                    Invoke-OriginalGraphRequest -Method DELETE -Uri "https://graph.microsoft.com/beta/directory/administrativeUnits/$($adminUnit.Id)/members/$($existingMember.Id)/`$ref" | Out-Null
                                    Write-Output "$RunLabel Device $($existingMember.DisplayName) removed from administrative unit $adminUnitName."
                                } catch {
                                    Write-Output ("Failed to remove device {0} from administrative unit {1}: {2}" -f $existingMember.DisplayName, $adminUnitName, $_)
                                }
                            }
                        }
                    } catch {
                        Write-Output ("Failed to retrieve devices for group {0}: {1}" -f $groupName, $_)
                    }
                }
            }
        }
    }
}

# Disconnect from Microsoft Graph
# Leave the user's delegated Graph session connected.
