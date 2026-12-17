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
    [string]$UserGroupNames='AZU-Intune-Site Users',
    [string]$DeviceGroupNames='AZU-Intune-Site Devices'
)
. (Join-Path $PSScriptRoot 'OriginalLogic.Graph.ps1')
Connect-OriginalDelegatedGraph -TenantId $TenantId -ClientId $ClientId -Scopes @('Group.Read.All','GroupMember.ReadWrite.All','Device.Read.All','DeviceManagementManagedDevices.Read.All','User.Read.All') -UseDeviceCode:$UseDeviceCode
$RunLabel = if ($Apply) { '[APPLY; removals require -AllowRemovals]' } else { '[SIMULATION]' }

<#

# Description
    This script helps to dynamically add/remove users devices to a corresponding device group based on user groups.
    This can be used to automate scope tags among other things.

# Make sure to update the following custom variables before running:
    $UserGroupNames = ""
    $DeviceGroupNames = ""

# User and device group names
    It's critical that the user and device group names are consistent and have a matching ending.
    If you enter the following Custom Variables:
        $UserGroupNames = "Endpoint-DUDE Users"
        $DeviceGroupNames = "Endpoint-DUDE Devices"
    
    All your user group names should start with "Endpoint-DUDE Users" and all your device group names should start with "Endpoint-DUDE Devices".
    Whatever you choose to put after this in the group names have to match between the two.

.Example
    User Group Names:
        Endpoint-DUDE Users HR
        Endpoint-DUDE Users IT
        Endpoint-DUDE Users Sweden
        Endpoint-DUDE Users North Europe

    Device Group Names:
        Endpoint-DUDE Devices HR
        Endpoint-DUDE Devices IT
        Endpoint-DUDE Devices Sweden
        Endpoint-DUDE Devices North Europe

# Release Notes
    2.0 - 2021-10-10 - Changed from client secret to managed identity
    1.0 - 2021-10-09 - Initial version

#>

# Custom Variables
Write-Output "$RunLabel Loading Custom Variables..."
# UserGroupNames supplied as a parameter
# DeviceGroupNames supplied as a parameter
Write-Output "$RunLabel Custom Variables loaded"

# Global Variables
Write-Output "$RunLabel Loading Global Variables..."
$GraphVersion = "beta"
$GraphHost = "https://graph.microsoft.com"
Write-Output "$RunLabel Global Variables loaded"

# Get AllManagedDevices
Write-Output "$RunLabel Loading AllManagedDevices..."
$AllManagedDevices = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/deviceManagement/managedDevices" -Headers @{}
$Total = @()
$Pages = @()
$Addtional = @()
$Total = $AllManagedDevices.value
$Pages = $AllManagedDevices.'@odata.nextLink'
while ($null -ne $Pages) {
    $Addtional = Invoke-OriginalGraphRequest -Method Get -Uri $Pages -Headers @{}
    if ($Pages) {
        $Pages = $Addtional."@odata.nextLink"
    }
    $Total += $Addtional.value
}
$AllManagedDevices = $Total | Select-Object id, deviceName, userPrincipalName, azureADDeviceId
Write-Output "$RunLabel Found $($AllManagedDevices.id.count) AllManagedDevices"
if ($AllManagedDevices.id.count -eq "0") {
    Write-Error "Could not load AllManagedDevices" -ErrorAction Stop
}

# Get AllUserGroups
Write-Output "$RunLabel Loading AllUserGroups..."
$AllUserGroups = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/groups?`$filter=startswith(displayName,'$($UserGroupNames)')" -Headers @{}
$Total = @()
$Pages = @()
$Addtional = @()
$Total = $AllUserGroups.value
$Pages = $AllUserGroups.'@odata.nextLink'
while ($null -ne $Pages) {
    $Addtional = Invoke-OriginalGraphRequest -Method Get -Uri $Pages -Headers @{}
    if ($Pages) {
        $Pages = $Addtional."@odata.nextLink"
    }
    $Total += $Addtional.value
}
$AllUserGroups = $Total | Select-Object id, displayName
Write-Output "$RunLabel Found $($AllUserGroups.id.count) AllUserGroups"
if ($AllUserGroups.id.count -eq "0") {
    Write-Error "Could not load AllUserGroups" -ErrorAction Stop
}

# Get AllDeviceGroups
Write-Output "$RunLabel Loading AllDeviceGroups..."
$AllDeviceGroups = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/groups?`$filter=startswith(displayName,'$($DeviceGroupNames)')" -Headers @{}
$Total = @()
$Pages = @()
$Addtional = @()
$Total = $AllDeviceGroups.value
$Pages = $AllDeviceGroups.'@odata.nextLink'
while ($null -ne $Pages) {
    $Addtional = Invoke-OriginalGraphRequest -Method Get -Uri $Pages -Headers @{}
    if ($Pages) {
        $Pages = $Addtional."@odata.nextLink"
    }
    $Total += $Addtional.value
}
$AllDeviceGroups = $Total | Select-Object id, displayName
Write-Output "$RunLabel Found $($AllDeviceGroups.id.count) AllDeviceGroups"
if ($AllDeviceGroups.id.count -eq "0") {
    Write-Error "Could not load AllDeviceGroups" -ErrorAction Stop
}

# Optional pilot filter. Without Code, the original all-groups scope is retained.
if ($Code) {
    $AllUserGroups = @($AllUserGroups | Where-Object {
        $_.displayName.EndsWith($Code,[StringComparison]::OrdinalIgnoreCase)
    })
    if (-not $AllUserGroups.Count) { throw "No user group for code $Code" }
}
# Manage Groups
$GroupCount = 0
foreach ($Group in $AllUserGroups) {
    $GroupCount++
    Write-Output "$RunLabel Running group $($Group.displayName) (Group $($GroupCount) of $($AllUserGroups.id.count))..."
    
    # Get usergroup members
    Write-Output "$RunLabel Loading UserGroupMembers..."
    $UserGroupMembers = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/groups/$($Group.id)/members" -Headers @{}
    $Total = @()
    $Pages = @()
    $Addtional = @()
    $Total = $UserGroupMembers.value
    $Pages = $UserGroupMembers.'@odata.nextLink'
    while ($null -ne $Pages) {
        $Addtional = Invoke-OriginalGraphRequest -Method Get -Uri $Pages -Headers @{}
        if ($Pages) {
            $Pages = $Addtional."@odata.nextLink"
        }
        $Total += $Addtional.value
    }
    $UserGroupMembers = $Total | Select-Object id, userPrincipalName
    if ($UserGroupMembers.id.count -eq "0") {
        Write-Output "$RunLabel Could not find any UserGroupMembers in $($Group.displayName)"
    }
    else {
        Write-Output "$RunLabel Found $($UserGroupMembers.id.count) UserGroupMembers"

        # Get usergroup members devices
        Write-Output "$RunLabel Loading UserGroupMembersDevices..."
        $UserGroupMembersDevices = $AllManagedDevices | Where-Object { $UserGroupMembers.UserPrincipalName -contains $_.UserPrincipalName }
        if ($UserGroupMembersDevices.id.count -eq "0") {
            Write-Output "$RunLabel Could not find any UserGroupMembersDevices"
        }
        else {
            Write-Output "$RunLabel Found $($UserGroupMembersDevices.id.count) UserGroupMembersDevices"

            # Get matching device group
            Write-Output "$RunLabel Loading matching DeviceGroup..."
            $MatchName = $Group.displayName -replace $UserGroupNames
            $DeviceGroupName = $DeviceGroupNames + $MatchName
            $DeviceGroup = $AllDeviceGroups | Where-Object { $_.DisplayName -eq $DeviceGroupName }
            if ($DeviceGroup.count -eq "0") {
                Write-Error "Could not find any matching device group" -ErrorAction Continue
            }
            else {
                Write-Output "$RunLabel Matching device group is $($DeviceGroup.displayName)"

                # Get devicegroup members
                Write-Output "$RunLabel Loading DeviceGroupMembers..."
                $DeviceGroupMembers = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/groups/$($DeviceGroup.id)/members" -Headers @{}
                $Total = @()
                $Pages = @()
                $Addtional = @()
                $Total += $DeviceGroupMembers.value
                $Pages = $DeviceGroupMembers.'@odata.nextLink'
                while ($null -ne $Pages) {
                    $Addtional = Invoke-OriginalGraphRequest -Method Get -Uri $Pages -Headers @{}
                    if ($Pages) {
                        $Pages = $Addtional."@odata.nextLink"
                    }
                    $Total += $Addtional.value
                }
                $DeviceGroupMembers = $Total | Select-Object id, DeviceId, userPrincipalName
                Write-Output "$RunLabel Found $($DeviceGroupMembers.id.count) DeviceGroupMembers"

                # Get devices to add
                Write-Output "$RunLabel Loading DevicesToAdd..."
                $DevicesToAdd = $UserGroupMembersDevices | Where-Object { $DeviceGroupMembers.DeviceId -notcontains $_.azureADDeviceId }
                Write-Output "$RunLabel Found $($DevicesToAdd.id.count) DevicesToAdd"
 
                # Get devices to remove
                Write-Output "$RunLabel Loading DevicesToRemove..."
                $DevicesToRemove = $DeviceGroupMembers | Where-Object { ($UserGroupMembersDevices.azureADDeviceId -notcontains $_.DeviceId) -and ($DevicesToAdd.azureADDeviceId -notcontains $_.DeviceId) }
                Write-Output "$RunLabel Found $($DevicesToRemove.id.count) DevicesToRemove"

                # Add devices
                $DeviceCount = 0
                foreach ($Device in $DevicesToAdd) {
                    $DeviceCount++
                    Write-Output "$RunLabel Running device $($Device.deviceName) (Device $($DeviceCount) of $($DevicesToAdd.id.count) to add)..."
                    try {
                        Write-Output "$RunLabel Trying to add the device..."
                        $DeviceAddFilter = "DeviceID eq '$($Device.azureADDeviceId)'"
                        $DeviceAddInfo = Invoke-OriginalGraphRequest -Method Get -uri "$GraphHost/$GraphVersion/devices?`$filter=$($DeviceAddFilter)" -Headers @{} | Select-Object -ExpandProperty Value | Select-Object id, displayName
                        $BodyContent = @{
                            "@odata.id" = "$GraphHost/$GraphVersion/devices/$($DeviceAddInfo.id)"
                        } | ConvertTo-Json
                        Invoke-OriginalGraphRequest -Method POST -uri "$GraphHost/$GraphVersion/groups/$($DeviceGroup.id)/members/`$ref" -Headers @{} -Body $BodyContent
                        Write-Output "$RunLabel Device added successfully"
                    }
                    catch {
                        Write-Error "Could not add $($Device.deviceName) to $($DeviceGroup.DisplayName)" -ErrorAction Continue
                    }
                }

                # Remove devices
                $DeviceCount = 0
                foreach ($Device in $DevicesToRemove) {
                    $DeviceCount++
                    Write-Output "$RunLabel Running device $($Device.id) (Device $($DeviceCount) of $($DevicesToRemove.id.count) to remove)..."
                    try {
                        Write-Output "$RunLabel Trying to remove the device..."
                        Invoke-OriginalGraphRequest -Method Delete -uri "$GraphHost/$GraphVersion/groups/$($DeviceGroup.id)/members/$($Device.id)/`$ref" -Headers @{}
                        Write-Output "$RunLabel Device removed successfully"
                    }
                    catch {
                        Write-Error "Could not remove $($Device.id) from $($DeviceGroup.DisplayName)" -ErrorAction Continue
                    }
                }
            }
        }        
    }
}