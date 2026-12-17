# Shared transport only. Source selection and reconciliation remain in the original scripts.
function Connect-OriginalDelegatedGraph {
    param([guid]$TenantId,[guid]$ClientId,[string[]]$Scopes,[switch]$UseDeviceCode)
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
    $context = Get-MgContext
    $missing = @($Scopes | Where-Object { -not $context -or $_ -notin $context.Scopes })
    if (-not $context -or $context.AuthType -ne 'Delegated' -or
        $context.TenantId -ne [string]$TenantId -or $context.ClientId -ne [string]$ClientId -or $missing.Count) {
        $login = @{TenantId=[string]$TenantId;ClientId=[string]$ClientId;Scopes=$Scopes;ContextScope='Process';NoWelcome=$true}
        if ($UseDeviceCode) { $login.UseDeviceCode=$true }
        Connect-MgGraph @login | Out-Null
    }
    $context=Get-MgContext
    if ($context.AuthType -ne 'Delegated' -or $context.TenantId -ne [string]$TenantId -or
        $context.ClientId -ne [string]$ClientId) { throw 'Unexpected Graph tenant/application/authentication mode.' }
    foreach ($scope in $Scopes) {
        if ($scope -notin $context.Scopes) { throw "Missing delegated scope: $scope" }
    }
    Write-Host "Delegated Graph: $($context.Account) / tenant $($context.TenantId)"
}
function Invoke-OriginalGraphRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [ValidateSet('GET','POST','DELETE','PATCH')][string]$Method='GET',
        [hashtable]$Headers,
        [object]$Body
    )
    if (([uri]$Uri).Scheme -ne 'https' -or ([uri]$Uri).Host -ne 'graph.microsoft.com') {
        throw 'Unexpected Graph URL.'
    }
    if ($Method -ne 'GET') {
        if (-not $Apply) {
            Write-Host "[SIMULATION] $Method $Uri"
            return
        }
        if ($Method -eq 'DELETE' -and -not $AllowRemovals) {
            Write-Host "[PRESERVED: add -AllowRemovals to execute original removals] $Uri"
            return
        }
    }
    # The SDK manages the delegated token and its refresh. No bearer token is exposed.
    $request=@{Uri=$Uri;Method=$Method;OutputType='PSObject';ErrorAction='Stop'}
    if ($PSBoundParameters.ContainsKey('Body')) {
        $request.Body=$Body
        $request.ContentType='application/json'
    }
    Invoke-MgGraphRequest @request
}
function Get-OriginalGraphCollection {
    param([Parameter(Mandatory)][string]$Uri)
    do {
        $page=Invoke-OriginalGraphRequest -Uri $Uri -Method GET
        foreach ($item in $page.value) { $item }
        $Uri=$page.'@odata.nextLink'
    } while ($Uri)
}
