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
    [Parameter(Mandatory)][guid]$AdministrativeUnitId,
    [string]$SourceGroupName='AZU-EMEA-Users'
)
. (Join-Path $PSScriptRoot 'OriginalLogic.Graph.ps1')
Connect-OriginalDelegatedGraph -TenantId $TenantId -ClientId $ClientId -Scopes @('AdministrativeUnit.ReadWrite.All','Group.Read.All','User.Read.All') -UseDeviceCode:$UseDeviceCode
$RunLabel = if ($Apply) { '[APPLY; removals require -AllowRemovals]' } else { '[SIMULATION]' }

# Get the Administrative Unit directly by its known ID
$adminUnitId = [string]$AdministrativeUnitId
$adminUnitUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId"

try {
    $targetAdminUnit = Invoke-OriginalGraphRequest -Uri $adminUnitUri -Method GET -Headers @{}
    Write-Output "$RunLabel Using administrative unit '$($targetAdminUnit.displayName)' (ID: $($targetAdminUnit.id))."
} catch {
    Write-Output "$RunLabel Failed to retrieve administrative unit with ID '$adminUnitId': $($_)"
    exit
}

# Get the source group by its exact display name
$groupName = $SourceGroupName
$groupUri = "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$groupName'"
try {
    $groupResult = Invoke-OriginalGraphRequest -Uri $groupUri -Method GET -Headers @{}
    if ($groupResult.value.Count -eq 0) {
        Write-Output "$RunLabel Group '$groupName' was not found."
        exit
    }
    $group = $groupResult.value[0]
    Write-Output "$RunLabel Retrieved group '$($group.displayName)' (ID: $($group.id))."
} catch {
    Write-Output "$RunLabel Failed to retrieve group '$groupName': $($_)"
    exit
}

# Retrieve users from the group, including those in nested groups
$groupMembersUri = "https://graph.microsoft.com/v1.0/groups/$($group.id)/members?`$top=999"
try {
    $groupMembersResult = Invoke-OriginalGraphRequest -Uri $groupMembersUri -Method GET -Headers @{}
    $directMembers = $groupMembersResult.value
    Write-Output "$RunLabel Retrieved $($directMembers.Count) direct members from group '$($group.displayName)'."
} catch {
    Write-Output "$RunLabel Failed to retrieve members for the group: $($_)"
    exit
}

# Initialize an array for all user members
$allUserMembers = @()

foreach ($member in $directMembers) {
    if ($member.'@odata.type' -eq "#microsoft.graph.user") {
        $allUserMembers += $member
    }
    elseif ($member.'@odata.type' -eq "#microsoft.graph.group") {
        $nestedGroupUri = "https://graph.microsoft.com/v1.0/groups/$($member.id)/members?`$top=999"
        try {
            $nestedResult = Invoke-OriginalGraphRequest -Uri $nestedGroupUri -Method GET -Headers @{}
            $nestedUsers = $nestedResult.value | Where-Object { $_.'@odata.type' -eq "#microsoft.graph.user" }
            Write-Output "$RunLabel Retrieved $($nestedUsers.Count) users from nested group '$($member.displayName)'."
            $allUserMembers += $nestedUsers
        } catch {
            Write-Output "$RunLabel Failed to retrieve members for nested group '$($member.displayName)': $($_)"
        }
    }
}

Write-Output "$RunLabel Total user members collected: $($allUserMembers.Count)"

# Build a hashtable of user member IDs from the group for later comparison
$groupMemberIds = @{} 
foreach ($user in $allUserMembers) {
    $groupMemberIds[$user.id] = $true
}

# Get existing members of the administrative unit
$adminMembersUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId/members?`$top=999"
try {
    $adminMembersResult = Invoke-OriginalGraphRequest -Uri $adminMembersUri -Method GET -Headers @{}
    $adminMembers = $adminMembersResult.value
    Write-Output "$RunLabel Retrieved $($adminMembers.Count) members from administrative unit '$($targetAdminUnit.displayName)'."
} catch {
    Write-Output "$RunLabel Failed to retrieve members for the administrative unit: $($_)"
    exit
}

$adminMemberIds = @{}
foreach ($member in $adminMembers) {
    $adminMemberIds[$member.id] = $true
}

# For each group user not in the administrative unit, add the user
foreach ($user in $allUserMembers) {
    if (-not $adminMemberIds.ContainsKey($user.id)) {
        # Double-check if user is already a member before trying to add them
        $checkMemberUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId/members?`$filter=id eq '$($user.id)'"
        try {
            $checkResult = Invoke-OriginalGraphRequest -Uri $checkMemberUri -Method GET -Headers @{}
            if ($checkResult.value.Count -gt 0) {
                Write-Output "$RunLabel User '$($user.displayName)' is already in the administrative unit (detected by double-check)."
                # Add to our tracking hashtable to avoid future attempts
                $adminMemberIds[$user.id] = $true
                continue
            }
        }
        catch {
            # Continue with the add operation if the check fails
            Write-Output "$RunLabel Membership check failed for user '$($user.displayName)', proceeding with add operation."
        }
        
        # Proceed with add operation
        $addMemberUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId/members/`$ref"
        $body = @{
            "@odata.id" = "https://graph.microsoft.com/beta/users/$($user.id)"
        } | ConvertTo-Json
        
        try {
            Invoke-OriginalGraphRequest -Uri $addMemberUri -Method POST -Headers @{} -Body $body
            Write-Output "$RunLabel Added user '$($user.displayName)' (ID: $($user.id)) to administrative unit."
        } catch {
            $errorContent = $null
            try {
                $errorContent = $_.ErrorDetails.Message | ConvertFrom-Json
            } catch {
            }
            
            if ($errorContent -and 
                $errorContent.error.code -eq "Request_BadRequest" -and 
                $errorContent.error.details -and 
                $errorContent.error.details[0].code -eq "ObjectConflict") {
                
                Write-Output "$RunLabel Detected deletedMembers conflict for user '$($user.displayName)' - attempting cleanup..."
                
                $cleanupUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId/deletedMembers/$($user.id)/`$ref"
                try {
                    Invoke-OriginalGraphRequest -Uri $cleanupUri -Method DELETE -Headers @{}
                    Write-Output "$RunLabel Successfully removed '$($user.displayName)' from deletedMembers."
                    
                    Start-Sleep -Seconds 2
                    try {
                        Invoke-OriginalGraphRequest -Uri $addMemberUri -Method POST -Headers @{} -Body $body
                        Write-Output "$RunLabel Successfully added '$($user.displayName)' after deletedMembers cleanup."
                    } catch {
                        Write-Output "$RunLabel Failed to add user '$($user.displayName)' after deletedMembers cleanup: $($_)"
                    }
                } catch {
                    Write-Output "$RunLabel Failed to clean up deletedMembers for '$($user.displayName)': $($_)"
                }
            } else {
                Write-Output "$RunLabel Failed to add user '$($user.displayName)' (ID: $($user.id)): $($_)"
            }
        }
    } else {
        Write-Output "$RunLabel User '$($user.displayName)' (ID: $($user.id)) is already in the administrative unit."
    }
}

# For each administrative unit member not in the group, remove that member
foreach ($member in $adminMembers) {
    if (-not $groupMemberIds.ContainsKey($member.id)) {
        $removeMemberUri = "https://graph.microsoft.com/beta/directory/administrativeUnits/$adminUnitId/members/$($member.id)/`$ref"
        try {
            Invoke-OriginalGraphRequest -Uri $removeMemberUri -Method DELETE -Headers @{}
            Write-Output "$RunLabel Removed member '$($member.displayName)' (ID: $($member.id)) from administrative unit."
        } catch {
            Write-Output "$RunLabel Failed to remove member '$($member.displayName)' (ID: $($member.id)): $($_)"
        }
    }
}

# Disconnect from Microsoft Graph
#Disconnect-MgGraph
