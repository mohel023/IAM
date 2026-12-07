## Démarrage rapide — une seule commande (2.1.1)

Télécharger **GpoStaging-v2.1.1.zip**, extraire tous les fichiers ensemble dans le dossier du script, puis exécuter dans la session où `$Nouveau` existe :

```powershell
.\Continue-GpoImport.ps1 -Settings $Nouveau -Apply
```

Une confirmation pour le lot est demandée ; aucune commande par GPO n'est à saisir. Sans `-Apply`, le lanceur ne fait que la prévisualisation. Il retrouve le dernier rapport d'application principal dans le dossier de l'Excel, sélectionne uniquement ses lignes Ready, active ContinueOnError et crée automatiquement les noms des rapports et le bilan. Les GPO déjà traitées ou en erreur ne sont pas reprises.

Pour choisir un rapport précis, ajouter `-PreviousReportPath 'D:\Project\MigrationData\ImportNew-rest203-apply01.csv'` (adapter au dernier lot réel). Le rapport retenu et le DC cible sont affichés avant confirmation. Les précontrôles restent actifs et l'échec critique de maintien de la désactivation reste bloquant.

Le lanceur ne modifie pas `$Nouveau`. Pour une autre racine de rapports, utiliser `-Root`. Garder le lanceur, Import-GpoStaging.ps1 et GpoStaging.psm1 dans le même dossier.

Validation du lanceur : 4 scénarios hors ligne passent avec un faux moteur (Ready uniquement, transmission Apply/ContinueOnError, WhatIf, paramètres d'origine conservés). Pas d'exécution sur un AD réel dans cet environnement.

---
# Import-GpoStaging — correctif et reprise des GPO vides

Version 2.1.0, 7 décembre 2026. **Windows PowerShell 5.1**, GPMC/RSAT GroupPolicy et ActiveDirectory, module ImportExcel déjà installé. Deux fichiers doivent rester ensemble : `Import-GpoStaging.ps1` et `GpoStaging.psm1`.

## Incident traité

L'ancienne version exécutée créait la GPO avec `New-GPO`, puis appelait `Set-GPO` avant `Import-GPO` et dans le bloc `finally`. `Set-GPO` n'est pas une cmdlet du module GroupPolicy. L'import n'était donc pas atteint et les GPO restaient vides, révisions 0, statut Enabled. L'ancienne copie conservée utilisait également une commande non native `Get-GPOBackup`.

Le correctif n'utilise aucune de ces deux commandes :

- lecture des métadonnées natives `bkupInfo.xml` pour distinguer **GUID de la GPO source** et **GUID de la sauvegarde** ;
- désactivation par la propriété `GpoStatus = 'AllSettingsDisabled'`, suivie d'une relecture sur le même DC ;
- `Import-GPO -BackupId ... -TargetGuid ...`, puis nouvelle désactivation dans le `finally` ;
- rapports XML/HTML, contrôle de structure User/Computer, contrôle de révisions AD/SYSVOL et vérification de l'absence de liens.

**Aucune écriture GPO sans `-Apply`.** Le nom du rapport ne définit jamais si une exécution est une simulation. `-WhatIf` est aussi pris en charge. Des rapports locaux de précontrôle sont produits même en simulation.

## Installation sur ton serveur cible

1. Conserver l'ancien script et l'ancien rapport sans les modifier.
2. Télécharger les deux fichiers dans :

```text
D:\Project\MigrationData\Scripts\GpoStaging-v2\
    Import-GpoStaging.ps1
    GpoStaging.psm1
```

3. Ouvrir **Windows PowerShell 5.1** avec un compte pouvant lire le domaine/configuration/SYSVOL et sauvegarder, modifier et importer les GPO concernées. Les créations de nouvelles GPO nécessitent en plus le droit de création. Utiliser un DC cible accessible en écriture et conserver ce même DC pour la vérification.
4. Ne pas faire modifier ces GPO par un autre administrateur pendant la reprise. Le traitement ne constitue pas une transaction AD et n'impose pas de verrou distribué.

## Reprise de tes GPO déjà créées — mode Resume

Le fichier Excel conserve ses en-têtes : `Final Action`, `GPO ID`, `GPO Name`. Seules les lignes `To keep` sont sélectionnées. Les filtres `OnlyName` / `ExcludeName` sont des noms exacts, pas des motifs génériques.

Le rapport de l'ancienne exécution doit contenir `SourceGpoId`, `Name`, `Status`, `Detail`, et idéalement `TargetGpoId`. Le GUID cible est lu dans `TargetGpoId` ou, si absent, dans le texte `GPO cible <GUID>`. Un désaccord entre ces valeurs bloque la reprise. Seules les erreurs contenant `Set-GPO` sont acceptées : ce mode traite cet incident précis, pas n'importe quel import échoué.

### 1. Préparer les paramètres

Depuis le serveur membre du **domaine cible** :

```powershell
$MigrationRoot = 'D:\Project\MigrationData'
Set-Location "$MigrationRoot\Scripts\GpoStaging-v2"

$TargetDC = 'dc01.target.example' # REMPLACER par le FQDN du DC cible
$TargetDNS = (Get-ADDomain -Server $TargetDC).DNSRoot

$Recovery = @{
    ExcelPath          = "$MigrationRoot\GPO-List.xlsx"
    BackupPath         = "$MigrationRoot\Backups"
    TargetDomain       = $TargetDNS
    TargetServer       = $TargetDC
    Mode               = 'Resume'
    PreviousReportPath = "$MigrationRoot\ImportReport-simulation.csv"
}

# Si une table de migration a été préparée et validée :
# $Recovery.MigrationTable = "$MigrationRoot\Mapping.migtable"
```

`BackupPath` doit pointer sur la racine contenant directement les dossiers `{BackupId}` issus de GPMC/Backup-GPO. Ne pas fournir une simple copie de SYSVOL ni un dossier parent de plusieurs racines. Conserver tous les fichiers natifs de chaque sauvegarde, notamment `bkupInfo.xml`, `gpreport.xml`, `Backup.xml` et `DomainSysvol`.

### 2. Simuler UNE GPO témoin

Choisir dans l'Excel le nom exact d'une GPO concernée et le mettre dans `$PilotName`.

```powershell
$PilotName = 'NOM EXACT DE LA GPO TEMOIN'

.\Import-GpoStaging.ps1 @Recovery -OnlyName $PilotName `
    -ReportPath "$MigrationRoot\Recovery-pilot-preview.csv"
```

Résultat attendu : `Preview`. Aucune sauvegarde de GPO, création, modification de statut ou import n'a été exécuté. Si la ligne est `Blocked`, lire `Detail` avant toute autre action.

### 3. Appliquer sur la GPO témoin

```powershell
.\Import-GpoStaging.ps1 @Recovery -OnlyName $PilotName `
    -ReportPath "$MigrationRoot\Recovery-pilot-apply.csv" -Apply
```

Confirmer le lot demandé. La reprise :

1. contrôle source/backup/identités et GPO cible ;
2. sauvegarde la GPO cible existante dans un nouveau dossier `GpoStaging-<RunId>\SafetyBackups` ;
3. désactive les deux sections ;
4. importe les paramètres dans **le GUID cible existant** ;
5. désactive de nouveau, même après une erreur d'import ;
6. relit XML/HTML sur le même DC et écrit le résultat détaillé.

Le contrôle `Resume` exige une GPO **vide, versions User/Computer à 0 côté AD et SYSVOL**, sans lien domaine/OU/site (même désactivé), sans fichier dans son SYSVOL autre que `GPT.INI`. Il ne remplace jamais silencieusement les paramètres d'une GPO déjà remplie. Un accès SYSVOL impossible bloque le traitement.

### 4. Vérifier le pilote

```powershell
Import-Csv "$MigrationRoot\Recovery-pilot-apply.csv" |
    Format-List Name,TargetGpoId,Status,Stage,Detail,SafetyBackupId,ValueComparison,ResultDirectory
```

Dans GPMC, choisir **le même DC cible** et actualiser la GPO :

- les paramètres source attendus apparaissent dans Settings ;
- `GPO Status` = **All settings disabled** ;
- aucun lien domaine/OU/site n'a été ajouté ;
- la section contenant des paramètres n'a plus une révision 0 ;
- les révisions AD/SYSVOL sont cohérentes.

Ouvrir également le fichier `<TargetGpoId>-after.html` dans le dossier `ResultDirectory`.

### 5. Traiter le reste du lot en excluant le pilote

La GPO témoin est désormais remplie ; il faut donc l'exclure de la reprise restante :

```powershell
.\Import-GpoStaging.ps1 @Recovery -ExcludeName $PilotName `
    -ReportPath "$MigrationRoot\Recovery-rest-preview.csv"

# Après examen du rapport de précontrôle :
.\Import-GpoStaging.ps1 @Recovery -ExcludeName $PilotName `
    -ReportPath "$MigrationRoot\Recovery-rest-apply.csv" -Apply
```

Pour ne confirmer qu'une fois le lot déjà revu, ajouter `-Confirm:$false` à la commande d'application. Pour plusieurs GPO témoins, `-ExcludeName` accepte un tableau de noms.

**Chaque ReportPath doit être nouveau.** L'ancien rapport, y compris celui portant le mot `simulation`, ne doit pas être écrasé. Si UNE ligne échoue au précontrôle, aucune GPO du lot sélectionné n'est modifiée. Si une erreur survient pendant l'exécution, le lot s'arrête ; les GPO déjà traitées restent dans leur état final journalisé. Pour poursuivre, exclure les GPO traitées avec succès et examiner séparément toute GPO partiellement importée. Ne pas utiliser Resume sur une GPO devenue non vide.

## Lecture des résultats

| Status | Signification |
| --- | --- |
| Preview | Précontrôle réussi, sans écriture GPO |
| WhatIfOrDeclined | Application non exécutée par ShouldProcess |
| Blocked | Condition de reprise non satisfaite ; aucune écriture du lot |
| InProgress | État persistant avant modification ; une interruption nécessite une inspection |
| ImportedVerifiedStructure | Paramètres présents, structure User/Computer identique au rapport source, versions cohérentes, désactivation vérifiée ; recette fonctionnelle encore nécessaire |
| ImportedReviewRequired | Même contrôle de structure, mais les textes de valeurs rapportées diffèrent ; examiner le mapping et les références |
| Error | Traitement interrompu ; examiner Stage, Detail, GUID et sauvegarde cible |

`ValueComparison = ReportedElementTextEqual` compare les textes des éléments rapportés, sans garantir l'identité de tous les attributs XML, scripts ou fichiers binaires. Une table de migration peut légitimement produire `DifferentReviewRequired`.

## Import de nouvelles GPO — mode ImportNew

Utiliser ce mode seulement pour des noms qui **n'existent pas encore** dans la cible :

```powershell
.\Import-GpoStaging.ps1 -ExcelPath "$MigrationRoot\GPO-List.xlsx" `
    -BackupPath "$MigrationRoot\Backups" -TargetDomain $TargetDNS -TargetServer $TargetDC `
    -Mode ImportNew -OnlyName 'AUTRE GPO A CREER' `
    -ReportPath "$MigrationRoot\NewGpo-preview.csv"
```

Puis réexécuter avec un nouveau rapport et `-Apply` après revue. Ce mode crée une GPO, la désactive et importe ses paramètres. Aucun lien n'est créé. Il ne contient pas de fonction de suppression automatique des GPO en erreur.

## Retour arrière sur une GPO récupérée

Le rapport contient `SafetyBackupId` et `ResultDirectory`. Pour revenir à la sauvegarde **cible** antérieure à la reprise, utiliser `Restore-GPO` dans le domaine cible. Ne pas confondre avec l'import d'une sauvegarde provenant du domaine source.

```powershell
# Renseigner les valeurs EXACTES du rapport d'application après revue :
$TargetGuid = [guid]'00000000-0000-0000-0000-000000000001'
$SafetyBackupId = [guid]'00000000-0000-0000-0000-000000000002'
$SafetyPath = 'D:\Project\MigrationData\GpoStaging-RUNID\SafetyBackups'

# Prévisualisation du restore natif :
Restore-GPO -BackupId $SafetyBackupId -Path $SafetyPath `
    -Domain $TargetDNS -Server $TargetDC -WhatIf

# Après validation :
Restore-GPO -BackupId $SafetyBackupId -Path $SafetyPath `
    -Domain $TargetDNS -Server $TargetDC -Confirm

# Maintenir la GPO en staging même si la sauvegarde était Enabled :
$Gpo = Get-GPO -Guid $TargetGuid -Domain $TargetDNS -Server $TargetDC
$Gpo.GpoStatus = 'AllSettingsDisabled'
Get-GPO -Guid $TargetGuid -Domain $TargetDNS -Server $TargetDC
```

Ce retour arrière est manuel, par GPO et après contrôle de l'absence de liens. Ne jamais restaurer globalement toutes les sauvegardes source sur le domaine cible. Pour une GPO créée par `ImportNew`, le script conserve son GUID en cas d'erreur ; il ne la supprime pas automatiquement.

## Contrôles qui restent nécessaires

- L'import ne recrée pas les liens, le filtrage de sécurité, les délégations ni les objets WMI du domaine source. Une GPO importée doit être revue avant tout déploiement.
- Adapter les comptes/groupes et chemins UNC via une table de migration validée. Les URL, noms de domaines, serveurs de fichiers, applications et chemins intégrés à des scripts nécessitent une revue complémentaire.
- La vérification automatique est **structurelle**, complétée par une comparaison des textes XML. Elle ne constitue pas une égalité sémantique complète de tous les paramètres et fichiers. Les paramètres non représentés par le rapport standard nécessitent une vérification manuelle ; un rapport source sans extension de paramètres est bloqué.
- Examiner la réplication AD/SYSVOL sur les autres DC avant activation. Le traitement lit/écrit sur un DC choisi ; il ne répare pas la réplication.
- Les rapports, sauvegardes et Excel peuvent contenir des données sensibles : les conserver localement, pas sur le dépôt GitHub public.

## Validation

24 assertions sur données simulées ont passé sous PowerShell 7.4.19/Linux : prévisualisation, WhatIf, GPO liée/site, fichiers SYSVOL cachés, échec de sauvegarde sans modification, échec d'import avec maintien de la désactivation, import retournant vide, reprise par GUID, vérification de contenu, refus d'écraser une GPO remplie, changement concurrent et nouvelle création. Syntaxe PowerShell contrôlée. Les fonctions GroupPolicy/AD/ImportExcel sont simulées dans les tests.

**Aucune exécution sur un AD réel, GPMC ou Windows PowerShell 5.1 n'a été effectuée dans cet environnement.** Valider le pilote avant le lot complet.

```powershell
.\Test-GpoStaging.ps1
```

Références Microsoft : [Import-GPO](https://learn.microsoft.com/en-us/powershell/module/grouppolicy/import-gpo), [Backup-GPO](https://learn.microsoft.com/en-us/powershell/module/grouppolicy/backup-gpo), [GpoStatus](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/wmi_v2/class-library/gpo-gpostatus-property-microsoft-grouppolicy), [opérations GPMC](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/gpmc/gpo-operations-supported-by-the-gpmc).

## Correctif 2.0.1 — en-têtes Excel

Les colonnes sont contrôlées AVANT le filtrage `OnlyName` et avant les opérations GPO. Le script accepte les variantes d'espacement (y compris espaces insécables), casse, tirets et underscores : `GPO Name`, `GPO_Name`, `GPOName`. Alias explicites supplémentaires : `DisplayName`, `GPODisplayName`, `Nom GPO` ; `SourceGpoId`, `GPO GUID` ; `Action finale`. Plusieurs colonnes candidates bloquent le traitement au lieu de choisir arbitrairement.

Pour un autre format, préciser les colonnes exactes et l'onglet :

```powershell
$Recovery.NameColumn = 'Nom exact de la colonne des noms'
$Recovery.IdColumn = 'Nom exact de la colonne des GUID source'
$Recovery.ActionColumn = 'Nom exact de la colonne des decisions'
$Recovery.WorksheetName = 'Nom exact de l onglet'
$Recovery.HeaderRow = 1 # Numero de la ligne des en-tetes dans Excel
```

La valeur de sélection reste `To keep`. `HeaderRow` est passé au paramètre `StartRow` d'Import-Excel. En cas d'erreur, les noms réellement importés sont affichés. Ne pas mettre automatiquement la première colonne comme nom ou GUID : contrôler son contenu.

Diagnostic local :

```powershell
$Rows = @(Import-Excel -Path $Recovery.ExcelPath)
$Rows[0].PSObject.Properties.Name
# Si besoin, ajouter -WorksheetName 'Onglet' -StartRow 3 à Import-Excel.
```

Retélécharger **les deux fichiers**, script et module, pour utiliser les nouveaux paramètres. Six assertions de compatibilité des en-têtes complètent les 18 tests de reprise.


## Diagnostic des GUID cibles introuvables — 7 décembre 2026

Le message « A GPO with ID {...} was not found » pendant Resume signifie que le GUID cible de l'ancien rapport n'a pas été retrouvé sur le DC interrogé. Il ne prouve pas à lui seul une suppression. Le nouveau script `Test-GpoStagingTargets.ps1` compare le périmètre Excel To keep, les GUID enregistrés et les noms actuels, en lecture seule.

```powershell
.\Test-GpoStagingTargets.ps1 -ExcelPath $Recovery.ExcelPath `
    -PreviousReportPath $Recovery.PreviousReportPath `
    -TargetDomain $Recovery.TargetDomain -TargetServer $Recovery.TargetServer `
    -OutputPath "$MigrationRoot\GpoTargets-diagnostic.csv"
```

Par défaut : colonnes Excel `Name`, `ID`, `Final Action`. Paramètres optionnels `NameColumn`, `IdColumn`, `ActionColumn`, `WorksheetName` et `HeaderRow` pour un autre fichier. Ce diagnostic utilise les noms exacts fournis.

| Status | Interprétation |
| --- | --- |
| RecordedGuidFound | Ancien GUID présent avec le nom attendu ; le précontrôle complet de Resume reste nécessaire |
| RecordedGuidNameMismatch | GUID présent mais nom différent ; investigation |
| RecordedGuidMissingNameCandidate | Même nom trouvé sous un autre GUID ; candidat à valider manuellement, sans remapping automatique |
| RecordedGuidMissingAmbiguousName | Plusieurs objets de même nom ; ne pas choisir arbitrairement |
| RecordedGuidAndNameMissing | Ni le GUID ni le nom retrouvés ; contrôler domaine/DC, réplication et provenance du rapport |
| HistoryMissingOrAmbiguous / HistoryGuidMissingOrConflicting | Ancien rapport insuffisant ou incohérent |

Aucune création, importation, suppression, désactivation ou modification du fichier de correspondance. Analyse syntaxique réussie ; exécution sur un AD réel non effectuée dans l'environnement de développement. Ne pas basculer automatiquement en ImportNew pour contourner ces anomalies.

Pour les deux exceptions déjà identifiées : Default Domain Policy ne correspondait pas à une erreur Set-GPO éligible ; une autre GPO n'avait pas de sauvegarde source pour son GUID. Les traiter séparément sans écraser la stratégie de domaine par défaut.


## Recréation après confirmation d'absence

Si les anciens GUID et les noms sont absents des deux DC, consulter [Recreate-MissingGPOs.md](Recreate-MissingGPOs.md). Ce parcours ImportNew conserve la sélection Excel To keep, exclut les GPO présentes sur l'un des DC et les exceptions, puis exige un précontrôle réussi avant application. Aucun changement de GPO n'est exécuté par la publication de cette procédure.

## Version 2.1.0 — continuer après une erreur de GPO

Ajouter `-ContinueOnError` à la commande d'application pour enregistrer l'échec d'une GPO puis passer à la suivante. Sans ce paramètre, le comportement initial d'arrêt à la première erreur reste inchangé.

- Les erreurs d'import et de contrôle XML restent au statut **Error** ; elles ne sont pas transformées en réussite.
- Le rapport principal est mis à jour au fil du traitement.
- Un second fichier, obtenu en remplaçant `.csv` par `.errors.csv`, contient les GPO en erreur/bloquées : noms, GUID source/cible, BackupId, étape, détail, heure UTC de l'erreur d'exécution et dossier des preuves.
- La désactivation de la GPO est toujours tentée après l'import. Un échec critique de maintien de la désactivation arrête encore le lot, même avec ContinueOnError.
- Une impossibilité d'écrire les rapports arrête le traitement. Les précontrôles globaux du lot restent bloquants.
- La journalisation accompagne l'import **séquentiel**. Cette option ne lance pas des imports AD concurrents.
- Les objets déjà en Error ne sont pas automatiquement réimportés ou recréés. Préparer la suite à partir des seules lignes Ready du dernier rapport d'application.

### Reprendre les GPO non traitées du dernier lot

Windows PowerShell 5.1, mêmes variables Nouveau et MigrationRoot que précédemment. Retélécharger les DEUX fichiers Import-GpoStaging.ps1 et GpoStaging.psm1 avant d'utiliser le nouveau paramètre.

```powershell
# Trouver le dernier rapport d'application principal, sans prendre son errors.csv.
$DernierRapport = Get-ChildItem -LiteralPath $MigrationRoot -Filter 'ImportNew*-apply*.csv' |
    Where-Object Name -NotLike '*.errors.csv' |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (!$DernierRapport) { throw 'Aucun rapport d application trouve.' }

$Suite = @(
    Import-Csv -LiteralPath $DernierRapport.FullName |
    Where-Object Status -eq 'Ready' |
    Select-Object -ExpandProperty Name
)

if (!$Suite.Count) { throw 'Aucune ligne Ready restante dans ce rapport.' }

"Rapport utilise : $($DernierRapport.FullName)"
"GPO restantes : $($Suite.Count)"
$RapportSuite = Join-Path $MigrationRoot ("ImportNew-suite-apply-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')

.\Import-GpoStaging.ps1 @Nouveau -OnlyName $Suite `
    -ReportPath $RapportSuite -Apply -Confirm:$false -ContinueOnError

Import-Csv -LiteralPath $RapportSuite |
    Group-Object Status | Select-Object Count, Name

$RapportErreurs = [IO.Path]::ChangeExtension($RapportSuite, 'errors.csv')
Import-Csv -LiteralPath $RapportErreurs |
    Format-Table Name, Stage, Detail -Wrap
```

Vérifier que le rapport utilisé est bien celui du dernier lot. En cas de doute, affecter explicitement DernierRapport avec Get-Item du chemin voulu. Le moteur refait les précontrôles avant toute écriture ; cette reprise est destinée aux lignes Ready de lots précédemment précontrôlés.

Validation 2.1.0 : **30 assertions simulées passent** (24 précédentes + continuation après erreur d'import, journal d'erreurs, continuation après différence XML, maintien du statut Error, arrêt critique sur désactivation impossible et journal de cette erreur). Syntaxe contrôlée. Pas de nouvelle validation AD réelle.


## Consolider tous les lots et erreurs en un seul bilan

Script en lecture seule `Merge-GpoReports.ps1`. Une seule commande dans le dossier des scripts :

```powershell
.\Merge-GpoReports.ps1
```

Dossier par défaut : `D:\Project\MigrationData`. Pour un autre dossier : `-Root 'D:\AutreDossier'`. Le script lit les CSV locaux ImportNew*, Recovery* et ImportReport*, rapports principaux et erreurs, et produit **un seul fichier** `Gpo-Bilan-<date-heure>.csv`. Il affiche aussi les totaux dans la console.

- Une ligne par GUID source ; rapprochement par nom uniquement si le GUID manque et si le nom correspond à un seul GUID connu.
- Les erreurs des fichiers principaux et .errors.csv ne sont pas additionnées deux fois.
- La dernière exécution significative prime sur Ready/Preview : une prévisualisation ultérieure ne masque pas un échec ni une réussite.
- Une réussite plus récente remplace une ancienne erreur ; les anciens détails restent dans HistoriqueErreurs.
- ImportesSignales inclut ImportedVerifiedStructure, ImportedReviewRequired et les anciens Imported. ImportesVerifies compte seulement ImportedVerifiedStructure.
- InterventionRequise=Oui pour Error, Blocked, InProgress, ImportedReviewRequired, les anciens Imported non vérifiés, un nom ambigu sans GUID ou plusieurs GUID cibles ayant chacun un import signalé.
- Une ancienne erreur sur un GUID cible remplacé ne suffit pas à marquer une intervention après un import réussi sur le nouvel objet.
- Les lignes Ready/Preview seules sont NonTraite. Les erreurs de vérification ne sont pas comptées comme imports validés.
- Les totaux sont répétés dans les colonnes du CSV pour permettre de conserver **un seul document**, avec noms, états, étapes, erreurs et rapports de provenance.

**Limites :** la chronologie repose sur LastWriteTimeUtc des CSV. Ne pas modifier artificiellement les dates/copies ; limiter le dossier aux rapports du projet concerné ou régler Patterns. Le script établit un bilan des rapports, sans relecture AD ni validation des valeurs GPO. Le compteur concerne les GPO trouvées dans les rapports, pas l'intégralité de l'Excel si certaines n'ont jamais été rapportées.

Test hors ligne passé : déduplication principal/erreur, échec résolu sur un nouveau GUID, ancienne erreur non masquée par Ready, intervention de revue et totaux.
