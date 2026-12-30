#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication
<#
.SYNOPSIS
Exporte les politiques Conditional Access, emplacements et forces d'authentification.
.DESCRIPTION
Lecture seule. Utilise une session Graph deleguee existante et verifie tenant/application.
Les exports contiennent des informations sensibles ; les conserver hors du depot.
.EXAMPLE
.\Export-ConditionalAccessAudit.ps1 -TenantId '<GUID-TENANT>' -ClientId '<GUID-APP-LECTURE>'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][guid]$TenantId,
    [Parameter(Mandatory=$true)][guid]$ClientId,
    [ValidateNotNullOrEmpty()][string]$OutputDirectory = (Join-Path ([System.IO.Path]::GetTempPath()) (
        'Audit-CA-{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'),([guid]::NewGuid().ToString('N'))
    ))
)
$ErrorActionPreference = 'Stop'
$context = Get-MgContext
if (-not $context -or $context.AuthType -ne 'Delegated') {
    throw 'Connectez-vous avec une application approuvee en mode Delegated.'
}
if ($context.TenantId -ne $TenantId.ToString() -or $context.ClientId -ne $ClientId.ToString()) {
    throw 'TenantId ou ClientId different de la session attendue.'
}
if (Test-Path -LiteralPath $OutputDirectory) {
    throw 'Le dossier de sortie existe deja. Choisir un nouveau dossier.'
}

$endpoints = [ordered]@{
    Policies = 'https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies'
    NamedLocations = 'https://graph.microsoft.com/v1.0/identity/conditionalAccess/namedLocations'
    AuthenticationStrengths = 'https://graph.microsoft.com/v1.0/identity/conditionalAccess/authenticationStrength/policies'
}
# Lire toutes les collections avant de creer le dossier et les fichiers.
$data = @{}
foreach ($name in $endpoints.Keys) {
    $items = [System.Collections.Generic.List[object]]::new()
    $uri = $endpoints[$name]
    do {
        $parsed = [uri]$uri
        if ($parsed.Scheme -ne 'https' -or $parsed.Host -ne 'graph.microsoft.com' -or $parsed.Port -ne 443 -or -not $parsed.AbsolutePath.StartsWith('/v1.0/identity/conditionalAccess/')) {
            throw 'URL Graph inattendue. Export interrompu.'
        }
        $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject -ErrorAction Stop
        if ($null -eq $page -or 'value' -notin $page.PSObject.Properties.Name) {
            throw "Reponse Graph invalide pour $name."
        }
        foreach ($item in @($page.value)) {
            if ($null -ne $item) { $items.Add($item) }
        }
        $uri = $page.'@odata.nextLink'
    } while ($uri)
    $data[$name] = @($items.ToArray())
}

New-Item -ItemType Directory -Path $OutputDirectory -ErrorAction Stop | Out-Null
foreach ($name in $endpoints.Keys) {
    ConvertTo-Json -InputObject $data[$name] -Depth 100 |
        Set-Content -LiteralPath (Join-Path $OutputDirectory "$name.json") -Encoding UTF8 -ErrorAction Stop
}
[pscustomobject]@{
    ExportedAtUtc = [DateTime]::UtcNow.ToString('o')
    TenantId = $context.TenantId
    ClientId = $context.ClientId
    Policies = $data.Policies.Count
    NamedLocations = $data.NamedLocations.Count
    AuthenticationStrengths = $data.AuthenticationStrengths.Count
    Status = 'Complete'
} | ConvertTo-Json -Depth 5 |
    Set-Content -LiteralPath (Join-Path $OutputDirectory 'Manifest.json') -Encoding UTF8 -ErrorAction Stop

Write-Host "Export termine : $OutputDirectory"
Write-Host 'Donnees sensibles : conserver hors GitHub dans un emplacement protege.'
