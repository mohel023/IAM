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
