# Installer Microsoft Graph pour le diagnostic UPN

Dans Windows PowerShell 5.1, depuis le dossier contenant le script :

```powershell
.\Install-GraphUserDiagnostics.ps1
```

Le script active TLS 1.2 pour la session en conservant les protocoles deja actifs, installe NuGet puis Microsoft.Graph.Authentication et Microsoft.Graph.Users pour l'utilisateur courant. Il s'arrete a la premiere erreur. Il ne modifie aucun compte AD ou Entra et ne lance pas de synchronisation.

Accepter la confirmation PSGallery seulement si ce depot est autorise dans votre environnement. Un acces HTTPS aux services de distribution NuGet et PowerShell Gallery est necessaire. TLS 1.2 ne corrige pas un blocage proxy, pare-feu ou une inspection TLS. Si le telechargement echoue encore, conserver l'erreur et utiliser un poste autorise ou une distribution hors ligne approuvee.

Apres installation :

```powershell
Connect-MgGraph -Scopes 'User.Read.All'
$u = Get-MgUser -UserId 'utilisateur@tenant.onmicrosoft.com' -Property Id,UserPrincipalName,OnPremisesUserPrincipalName,OnPremisesProvisioningErrors
$u | Select-Object Id,UserPrincipalName,OnPremisesUserPrincipalName,@{N='Erreurs';E={$_.OnPremisesProvisioningErrors | ConvertTo-Json -Depth 6}} | Format-List
```

Remplacer l'UPN par la valeur cloud actuelle exacte, ou utiliser l'ID d'objet. Se connecter au tenant cible. Le consentement User.Read.All peut necessiter un administrateur. Des erreurs vides ne prouvent pas a elles seules l'absence de conflit d'UPN.

Validation : commandes relues ; installation reseau non executee sur le serveur Windows du client.
