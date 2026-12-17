# Unites administratives : connexion Graph deleguee

Les nouvelles versions .ps1 utilisent votre application enregistree et votre compte avec MFA :
Connect-MgGraph -TenantId ... -ClientId ... -Scopes ...
Aucun compte Automation, Managed Identity, secret client ou certificat n'est necessaire pour cette connexion interactive. Les anciens .txt sont conserves comme reference ; executer les .ps1.

## Permissions deleguees
Configurer Microsoft Graph > Delegated permissions sur la meme application et faire accorder le consentement administrateur requis.

| Script | Permissions demandees |
|---|---|
| New-AdministrativeUnits.ps1 | AdministrativeUnit.ReadWrite.All |
| Entra-AU-Users-Import.ps1 | AdministrativeUnit.ReadWrite.All, Group.Read.All |
| Entra-AU-Device-Import.ps1 | AdministrativeUnit.ReadWrite.All, Group.Read.All |
| Copy_Devices_From_Users_To_Device_Groups.ps1 | Group.Read.All, GroupMember.ReadWrite.All, Device.Read.All, DeviceManagementManagedDevices.Read.All |

Les droits effectifs dependent aussi des roles du compte connecte. Pour la creation et gestion des UA ordinaires, Microsoft documente Privileged Role Administrator ou un role personnalise approprie ; activer votre attribution PIM si necessaire. Les affectations de roles aux UA ne sont pas creees par ces scripts. Group.Read.All sert ici a lire les groupes sources et leurs membres ; seuls les IDs/types sont requis pour peupler une UA. Les appartenances masquees exigent Member.Read.Hidden en supplement et ne sont pas configurees automatiquement.

Authentification : conserver la configuration existante si Connect-MgGraph fonctionne deja. Si necessaire, verifier la plateforme Mobile and desktop applications, la redirection http://localhost et, pour WAM, ms-appx-web://Microsoft.AAD.BrokerPlugin/CLIENT_ID. -UseDeviceCode est une option uniquement si les strategies du tenant l'autorisent. Les scripts verifient TenantId, ClientId, AuthType et scopes avant traitement.

## Preparation
PowerShell 5.1 ou 7 avec Microsoft.Graph.Authentication :
```powershell
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
```

Copier AdministrativeUnits.example.csv vers AdministrativeUnits.local.csv. Remplacer les noms d'UA et les SourceGroupId par les vrais Object ID des groupes du tenant cible. MemberType vaut user ou device. Les exemples sont des placeholders, pas des donnees client.

Chaque ligne associe explicitement une UA a un groupe source. Le matching automatique sur les trois dernieres lettres des noms a ete remplace pour eviter les collisions. Pour une meme UA, une ligne user et une ligne device peuvent coexister lors des imports separes, mais la creation exige un nom unique par ligne (utiliser un CSV de creation deduplique).

Pour creer uniquement, un CSV contenant seulement la colonne AdministrativeUnitName suffit. La creation ne requiert pas de SourceGroupId valide.

## Execution : creer d'abord, puis peupler
```powershell
cd C:\Migration\System\IAM
git pull --ff-only origin main
cd .\UnitADMIN

$tenant = 'GUID-TENANT-CIBLE'
$app = 'GUID-APPLICATION-GRAPH-CLI'
$map = '.\AdministrativeUnits.local.csv'

# Simulation de creation, puis application apres lecture du rapport
.\New-AdministrativeUnits.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map
.\New-AdministrativeUnits.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map -Apply

# Simulation de peuplement utilisateurs et appareils
.\Entra-AU-Users-Import.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map
.\Entra-AU-Device-Import.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map

# Application des ajouts
.\Entra-AU-Users-Import.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map -Apply
.\Entra-AU-Device-Import.ps1 -TenantId $tenant -ClientId $app -MappingCsv $map -Apply
```

Les rapports sont ecrits sous %TEMP%\UA-Reports (ou -ReportDirectory). Lire la sortie Report/journal pour le fichier exact. Aucune donnees du tenant ne doit etre commitee.

## Groupes appareils a partir des utilisateurs
Copier DeviceGroups.example.csv vers DeviceGroups.local.csv et fournir SourceUserGroupId et TargetDeviceGroupId.
```powershell
.\Copy_Devices_From_Users_To_Device_Groups.ps1 -TenantId $tenant -ClientId $app -MappingCsv .\DeviceGroups.local.csv
.\Copy_Devices_From_Users_To_Device_Groups.ps1 -TenantId $tenant -ClientId $app -MappingCsv .\DeviceGroups.local.csv -Apply
```
Le groupe cible doit deja exister : securite, cloud, statique, non mail-enabled, non role-assignable.
Les appareils Intune sont relies aux utilisateurs par managedDevice.userId ; azureADDeviceId est ensuite resolu en Object ID Entra. Ce n'est pas une recherche de tous les proprietaires/enregistrements Entra ou de tous les utilisateurs partages d'un appareil. Les appareils sans utilisateur Intune associe ne sont pas selectionnes.

Ordre si ce script sert a construire vos groupes appareils : synchroniser les groupes appareils, puis lancer Entra-AU-Device-Import.ps1.

## Comportement et retraits
- Simulation par defaut : -Apply est obligatoire pour toute ecriture ; -WhatIf est aussi pris en charge.
- Toutes les pages Graph sont lues ; les utilisateurs/appareils de groupes imbriques sont lus via transitiveMembers.
- Les membres deja presents sont conserves sans nouvel ajout.
- Ajouts uniquement par defaut. Les retraits apparaissent comme Preserved dans le rapport.
- Pour une reconciliation, simuler avec -RemoveStale, puis appliquer avec -Apply -RemoveStale apres examen.
- Les retraits ne concernent que le type gere (user ou device). Les autres types restent presents.
- Une source vide bloque les retraits. Par defaut, plus de 10 % de retraits sur le type gere bloque le traitement avant les ecritures pour cette cible ; -MaxRemovalPercent permet de fixer un seuil explicite apres verification.
- Une erreur de lecture interrompt le traitement ; une erreur d'ajout empeche les retraits suivants pour cette cible.
- Pas de transaction globale : les changements deja appliques aux lignes precedentes restent effectifs. Les journaux indiquent Planned puis Applied ; une ligne Planned sans Applied doit etre controlee.
- Les UA dynamiques ou restreintes sont refusees. Les groupes dynamiques sont utilisables comme sources ; leur evaluation doit etre a jour.
- Aucun changement des regles dynamiques, aucune attribution de role, aucun effacement d'objet annuaire.

## Validation
Test-GraphDelegated.ps1 verifie la syntaxe, les differences de membres, les doublons, la preservation des autres types, la pagination et la propagation des erreurs avec Graph simule. Il ne valide pas les permissions effectives ni les reponses de votre tenant. Realiser le premier essai sur une UA pilote.

## Sources Microsoft
- https://learn.microsoft.com/en-us/powershell/microsoftgraph/authentication-commands
- https://learn.microsoft.com/en-us/graph/api/directory-post-administrativeunits
- https://learn.microsoft.com/en-us/graph/api/administrativeunit-post-members
- https://learn.microsoft.com/en-us/graph/api/group-list-transitivemembers
- https://learn.microsoft.com/en-us/graph/api/intune-devices-manageddevice-list
- https://learn.microsoft.com/en-us/graph/api/group-post-members


## Generer automatiquement le CSV groupes -> UA appareils
New-UAGroupMappingCsv.ps1 reprend la logique historique : groupes commencant par AZU-Intune-Site Devices (avec espace final), UA commencant par AZU-AU-DEVICES-, matching sur les trois derniers caracteres, sans distinction de casse. Cette convention de nommage n'est pas une liaison native Entra.
Utiliser le CSV ayant servi a creer les UA (colonne AdministrativeUnitName).

```powershell
# Session deleguee existante, permission Group.Read.All
# Pilote JOI uniquement
.\New-UAGroupMappingCsv.ps1 -AdministrativeUnitsCsv .\UA-Creation.local.csv -Code JOI -OutputCsv .\UA-Pilote.local.csv

# Tous les sites
.\New-UAGroupMappingCsv.ps1 -AdministrativeUnitsCsv .\UA-Creation.local.csv -OutputCsv .\AdministrativeUnits.local.csv

# Simulation du peuplement pilote
$ctx = Get-MgContext
.\Entra-AU-Device-Import.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -MappingCsv .\UA-Pilote.local.csv
```
Adapter le nom du CSV source si different. Le generateur lit toutes les pages Graph et ne modifie aucun objet du tenant. Un rapport *.control.local.csv est genere. Un groupe absent, plusieurs groupes pour un meme suffixe, ou un ID invalide bloquent le fichier final entier. Un code absent ou un CSV sans UA appareils provoque une erreur. Les UA non appareils sont ignorees.
Si le fichier final existe deja, choisir un autre chemin ou ajouter -Force apres examen. En cas d'echec avec -Force, l'ancien fichier reste intact et ne represente pas le resultat de cette execution.
-GroupInventoryCsv permet un test hors ligne avec un inventaire Id,DisplayName ; verifier son tenant d'origine. Le generateur ne verifie pas que les UA du CSV existent deja : le script de peuplement le fait.
