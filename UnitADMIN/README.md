# Unites administratives : logique originale, connexion Graph deleguee

Les trois .txt sont les originaux fournis. Les trois .ps1 de meme nom reprennent maintenant leur logique de selection, matching et reconciliation. La version precedente imposait des CSV et changeait la recherche des membres ; cette approche a ete retiree des trois scripts.

## Logique reellement presente dans les originaux

| Script | Source | Matching / destination | Objets ecrits |
|---|---|---|---|
| Copy_Devices_From_Users_To_Device_Groups.ps1 | Groupes AZU-Intune-Site Users, membres directs ; appareils Intune relies par userPrincipalName | Suffixe complet apres le prefixe utilisateurs, reutilise apres AZU-Intune-Site Devices | Ajout/retrait des appareils dans les groupes appareils |
| Entra-AU-Device-Import.ps1 | Membres directs des groupes AZU-Intune-Site Devices (espace final) | Trois derniers caracteres du groupe et de l'UA AZU-AU-DEVICES- | Ajout/retrait des membres dans les UA appareils |
| Entra-AU-Users-Import.ps1 | Groupe AZU-EMEA-Users, utilisateurs directs et utilisateurs de ses groupes enfants directs | UA cible designee par ID | Ajout/retrait des utilisateurs dans l'UA cible |

Aucun des scripts d'origine n'ajoute le groupe source lui-meme comme membre de l'UA. Le groupe sert a calculer les objets a copier.
Le commentaire "Filter for devices" du script appareils ne filtrait rien : $devices = $groupMembers. Cette affectation est conservee, donc employer des groupes sources dedies aux appareils.

## Ce qui change
- Connexion Connect-MgGraph -TenantId -ClientId -Scopes, avec le compte utilisateur et sa MFA.
- Plus de Connect-AzAccount -Identity, Get-AzAccessToken, IDENTITY_ENDPOINT ni jeton Bearer extrait.
- Invoke-MgGraphRequest gere le transport authentifie et le renouvellement du jeton.
- Les anciens noms de cmdlets beta sont remplaces par les endpoints equivalentes. Les lectures qui utilisaient -All gardent leur pagination.
- Prefixes parametrables ; comparaison du prefixe UA sans distinction de casse pour accepter AZU-AU-DEVICES- et AZU-AU-Devices-.
- -Code JOI limite le pilote pour les deux scripts par site. Sans -Code : perimetre original complet.
- L'ID d'UA utilisateurs n'est plus fige sur l'ancien tenant : -AdministrativeUnitId est obligatoire.
- Simulation par defaut. -Apply execute les ajouts. -Apply -AllowRemovals execute aussi les retraits calcules par l'original.
Ces deux protections d'execution ne changent pas les calculs de matching ou de differences. Les messages sont prefixes par le mode d'execution ; les lignes [SIMULATION] ou [PRESERVED] ne signifient pas une ecriture reelle.

## Recuperation et pilote appareils
```powershell
cd C:\Migration\System\IAM
git pull --ff-only origin main
cd .\UnitADMIN
$ctx = Get-MgContext

# Simulation du peuplement de JOI avec le matching automatique original
.\Entra-AU-Device-Import.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -Code JOI

# Application des ajouts JOI
.\Entra-AU-Device-Import.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -Code JOI -Apply
```
Pas de CSV obligatoire. Sans -Code, toutes les UA/groupes correspondant aux prefixes seront traites.

Si le groupe appareils JOI est vide, le script original ne peut ajouter aucun appareil dans l'UA. Pour l'alimenter selon la logique originale :
```powershell
.\Copy_Devices_From_Users_To_Device_Groups.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -Code JOI
# Puis, apres examen des appareils trouves :
.\Copy_Devices_From_Users_To_Device_Groups.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -Code JOI -Apply
# Relancer ensuite Entra-AU-Device-Import.ps1.
```

## UA utilisateurs
```powershell
.\Entra-AU-Users-Import.ps1 -TenantId $ctx.TenantId -ClientId $ctx.ClientId -AdministrativeUnitId 'GUID-UA-CIBLE' -SourceGroupName 'AZU-EMEA-Users'
# Ajouter -Apply pour les ajouts ; -Apply -AllowRemovals pour la reconciliation originale complete.
```

## Permissions deleguees et roles
| Script | Scopes demandes |
|---|---|
| Appareils vers UA | AdministrativeUnit.ReadWrite.All, Group.Read.All |
| Utilisateurs vers UA | AdministrativeUnit.ReadWrite.All, Group.Read.All, User.Read.All |
| Utilisateurs -> appareils Intune -> groupes appareils | Group.Read.All, GroupMember.ReadWrite.All, Device.Read.All, DeviceManagementManagedDevices.Read.All, User.Read.All |

Le compte doit aussi disposer des roles permettant les operations, actives via PIM si necessaire. Les scopes seuls ne remplacent pas ces roles. Les scripts ne modifient pas les permissions ou affectations de roles.
Le flux de connexion existant est reutilise si tenant, application et scopes correspondent ; -UseDeviceCode est optionnel si autorise par les strategies du tenant.

## Limites originales conservees, a examiner avant les retraits
- Utilisateurs : un seul niveau de groupes imbriques, pas de suivi des nextLink dans ce script original. Ne pas activer les retraits sur des inventaires potentiellement incomplets.
- Appareils vers UA : membres directs, pas de parcours recursif. Tous les membres existants absents de la source entrent dans le calcul des retraits, pas seulement les appareils.
- Groupes appareils : association Intune par UPN, pas par userId, et membres utilisateurs directs.
- Les suffixes ne sont pas verifies pour unicite dans les originaux. Une collision de suffixe peut faire traiter plusieurs groupes pour une meme UA.
- Le comportement de poursuite apres certaines erreurs vient des originaux ; il n'y a pas de transaction globale.
- Un groupe vide peut entrainer le calcul d'un vidage d'UA dans le script appareils. Les suppressions effectives restent bloquees sans -AllowRemovals.
- Des branches beta et un traitement deletedMembers du script utilisateurs sont conserves ; ils ne sont pas valides par un test sur votre tenant.
Les tests automatiques utilisent des mocks, aucune operation sur un tenant reel.

## Creation des UA et outils facultatifs
New-AdministrativeUnits.ps1 conserve son CSV de noms et le module GraphDelegated.psm1.
New-UAGroupMappingCsv.ps1 reste disponible pour un inventaire de correspondances ; il n'est plus requis pour les trois scripts originaux.
Les anciens AdministrativeUnits.example.csv et DeviceGroups.example.csv restent des exemples historiques de la premiere adaptation.
Les CSV locaux et sorties doivent rester hors des commits.

## Sources
- https://learn.microsoft.com/en-us/powershell/microsoftgraph/authentication-commands
- https://learn.microsoft.com/en-us/graph/api/administrativeunit-post-members
- https://learn.microsoft.com/en-us/entra/identity/role-based-access-control/administrative-units


## Creer les groupes utilisateurs dynamiques par site
New-SiteUserDynamicGroups.ps1 lit le CSV de creation des UA appareils. Pour chaque nom AZU-AU-DEVICES-CODE (code de trois caracteres), il cree AZU-Intune-Site Users CODE, groupe de securite dynamique avec la regle (user.extensionAttribute7 -startsWith "CODE") et traitement On.
Cette convention applique le modele visible de la regle source YON aux codes presents dans le CSV ; elle ne constitue pas un export complet du tenant source inaccessible.

```powershell
cd C:\Migration\System\IAM
git pull --ff-only origin main
cd .\UnitADMIN
# Verification sans creation
.\New-SiteUserDynamicGroups.ps1 -CsvPath .\UA-Creation.local.csv -WhatIf
# Creation effective des groupes manquants
.\New-SiteUserDynamicGroups.ps1 -CsvPath .\UA-Creation.local.csv
```
Le script reutilise votre application et session deleguee du tenant cible, et demande Group.ReadWrite.All si necessaire. Le compte doit avoir les droits de creation des groupes et le consentement requis. Aucun secret ou certificat. Seul Microsoft.Graph.Authentication est requis.
Les noms existants sont controles : AlreadyCompliant si meme type, meme regle et traitement On ; ExistingPaused si meme definition mais traitement non actif ; ExistingNeedsReview si conflit de nom/type/regle ou doublon. Aucune modification des groupes existants. Failed signale une erreur pour un site ; les sites precedents peuvent deja avoir ete crees.
Sans -WhatIf, les groupes manquants sont effectivement crees. Leur appartenance est ensuite calculee par Entra : extensionAttribute7 doit etre synchronise dans le cloud. La regle ne filtre pas extensionAttribute12 ou accountEnabled, conformement au modele source visible. Aucun membre n'est ajoute manuellement et aucune UA n'est creee par ce script.


## Demande d’hébergement Azure Functions

- [Mail de demande de création de la Function App](Azure-Function-Intune-Device-Groups-Mail.md) : population planifiée des groupes appareils à partir des groupes utilisateurs et des UPN Intune. Adaptation, identité applicative et pilote à valider avant déploiement.
