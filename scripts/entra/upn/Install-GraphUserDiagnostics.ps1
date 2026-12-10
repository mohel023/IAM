#Requires -Version 5.1
# Install only the Graph modules needed for read-only user diagnostics.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -ErrorAction Stop | Out-Null
Install-Module Microsoft.Graph.Authentication,Microsoft.Graph.Users -Scope CurrentUser -Repository PSGallery -ErrorAction Stop
Write-Host "Installation complete. Connect using: Connect-MgGraph -Scopes 'User.Read.All'"
