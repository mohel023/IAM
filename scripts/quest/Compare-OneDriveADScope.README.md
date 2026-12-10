# Delta OneDrive et utilisateurs AD cibles marques

Comparer le CSV OneDrive fourni par l'operateur avec les comptes AD cible dont extensionAttribute12 vaut BSS_migration. Lecture seule des identites ; aucun appel Graph, aucune modification AD. Le rapport est un rapprochement de perimetres, pas une preuve de succes Quest ni de disponibilite des sites OneDrive.

## 1. Exporter le perimetre AD cible

Depuis un poste avec RSAT ActiveDirectory, choisir explicitement le DC cible :

```powershell
$DCCible = Read-Host 'FQDN du DC cible'
Get-ADUser -Server $DCCible -Filter "extensionAttribute12 -eq 'BSS_migration'" -Properties UserPrincipalName,extensionAttribute12 -ErrorAction Stop |
 Select-Object Name,SamAccountName,UserPrincipalName,Enabled,extensionAttribute12 |
 Export-Csv 'C:\Migration\AD-Cible-BSS.csv' -NoTypeInformation -Encoding UTF8
```

Inclus : actives et desactives portant la valeur exacte (comparaison AD usuelle insensible a la casse). Retirer tout ancien export avant reexecution pour ne pas comparer un fichier obsolete en cas d'echec AD. Ne pas prendre toute la cible sans le filtre attribut si l'objectif est ce perimetre.

Pour compter avec/sans attribut sans export, utiliser le script voisin Get-ADMigrationAttributeCounts.ps1, deja publie, avec -Server $DCCible.

## 2. Comparer les CSV

Placer Onedrive_users.csv et AD-Cible-BSS.csv dans C:\Migration (UTF-8, virgule, avec en-tetes). Depuis le dossier du script :

```powershell
.\Compare-OneDriveADScope.ps1
```

Les chemins peuvent etre modifies avec -OneDriveCsv, -AdCsv, -OutputDirectory. Pour un separateur point-virgule : -OneDriveDelimiter ';' ou -AdDelimiter ';'.

Colonnes : SamAccountName obligatoire ; Name et UserPrincipalName facultatives, conservees pour la lecture du rapport. Les cles sont normalisees par suppression des espaces aux extremites et comparaison sans casse. Aucun rapprochement sur nom affiche, aucun changement de suffixe UPN necessaire.

Resultat Delta-OneDrive-AD-date-guid.csv :
- OneDriveSansADMarque : utilisateur de la liste OneDrive absent du CSV AD marque. Peut exister dans l'AD sans attribut : ce n'est pas une preuve d'absence de compte.
- ADMarqueSansOneDrive : compte du CSV AD marque absent de la liste OneDrive. Ne prouve pas l'absence de site reel.
- PresentDesDeuxCotes : cle unique dans les deux exports.
- DoublonAExaminer : plusieurs lignes avec la meme cle dans au moins un export ; ne pas conclure automatiquement a un rapprochement.
- CleVide : ligne sans SamAccountName, conservee avec cote et numero d'enregistrement CSV.

Le resume distingue nombres de lignes et cles uniques non vides. L'ecart net n'est pas le nombre de OneDriveSansADMarque : les deltas dans les deux sens et les anomalies doivent etre consideres.

SamAccountName doit etre stable entre source et cible et unique dans le perimetre choisi. Si plusieurs domaines sources ont des noms identiques, utiliser un mapping d'identites explicite avant comparaison. Ne pas publier les exports ni rapports client dans GitHub.

Validation : script prevu pour PowerShell 5.1/7 ; pas de validation sur AD ou exports client reels.

## Alternative : exporter depuis Entra cible avec Microsoft Graph

Si l'export AD ne peut pas etre transfere, utiliser Export-EntraMigrationUsers.ps1 dans ce meme dossier. Installer Microsoft.Graph.Authentication et Microsoft.Graph.Users sur le poste, puis se connecter au tenant CIBLE avec User.Read.All (consentement selon la politique du tenant).

```powershell
Connect-MgGraph -TenantId 'GUID-TENANT-CIBLE' -Scopes 'User.Read.All' -UseDeviceAuthentication -ContextScope Process
.\Export-EntraMigrationUsers.ps1 -TenantId (Get-MgContext).TenantId
.\Compare-OneDriveADScope.ps1 -AdCsv 'C:\Migration\Entra-Cible-BSS.csv'
```

Le script exporte seulement les utilisateurs actuellement synchronises (onPremisesSyncEnabled=true) dont onPremisesExtensionAttributes.extensionAttribute12 vaut BSS_migration. -ExpectedValue permet une autre valeur ; -OutputPath permet un autre chemin. Les cles et noms de colonnes restent compatibles avec Compare-OneDriveADScope.ps1 : SamAccountName vient de onPremisesSamAccountName, Name de displayName. Aucun remplacement d'UPN.

Le fichier existant n'est pas ecrase : le renommer ou choisir un nouveau chemin. Zero resultat arrete le script sans produire de CSV. Les cles SAM vides sont conservees et comptees pour apparaitre comme CleVide dans la comparaison.

**Limite importante :** ce perimetre n'est pas identique a une lecture AD directe si certains comptes ou l'attribut ne sont pas synchronises. Un compte AD hors scope Entra, absent du cloud, ou avec un attribut non encore actualise ne sera pas exporte. Le statut OneDriveSansADMarque du comparateur signifie ici absent de l'EXPORT ENTRA MARQUE ; il ne prouve pas une absence dans AD. Actives et desactives inclus. Ne conclut pas au succes Quest.

Lecture seule Graph, aucun acces aux OneDrive eux-memes. Validation : code relu ; pas d'execution sur le tenant client.

References :
- https://learn.microsoft.com/en-us/graph/api/resources/onpremisesextensionattributes
- https://learn.microsoft.com/en-us/graph/api/resources/user
