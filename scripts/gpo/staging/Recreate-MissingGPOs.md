# Recréer les GPO confirmées absentes des DC cibles

Procédure d'exploitation — 7 décembre 2026. Utiliser uniquement après diagnostic : le mode Resume échoue parce que les anciens GUID ET les noms ne sont plus retrouvés sur les DC cibles. L'origine de cette absence reste à investiguer ; cette procédure ne conclut pas à une suppression.

Le mode ImportNew crée de nouveaux GUID. Il ne faut donc plus utiliser l'ancien rapport comme mapping cible après réussite. Conserver les anciens rapports pour traçabilité.

## Préparer le périmètre

Exécuter depuis Windows PowerShell 5.1, dans le dossier contenant Import-GpoStaging.ps1 et GpoStaging.psm1 à jour. Réutiliser la table $Recovery de la procédure principale avec NameColumn='Name', IdColumn='ID', ActionColumn='Final Action'.

Remplacer les deux valeurs de configuration ci-dessous. Le nom de la GPO sans sauvegarde est celui identifié dans le rapport Blocked.

```powershell
$DeuxiemeDC = 'FQDN-DU-DEUXIEME-DC-CIBLE'
$GpoSansSauvegarde = 'NOM EXACT DE LA GPO SANS SAUVEGARDE'

$Exclusions = @(
    'Default Domain Policy'
    'Default Domain Controllers Policy'
    $GpoSansSauvegarde
)

# Lire les deux DC : toute erreur interrompt la préparation.
$Existantes = @(
    foreach ($DC in @($Recovery.TargetServer, $DeuxiemeDC) | Select-Object -Unique) {
        Get-GPO -All -Domain $Recovery.TargetDomain -Server $DC -ErrorAction Stop |
            Select-Object -ExpandProperty DisplayName
    }
)

# Respecter l'onglet et la ligne d'en-têtes déjà configurés, s'ils existent.
$LectureExcel = @{ Path = $Recovery.ExcelPath; ErrorAction = 'Stop' }
if ($Recovery.ContainsKey('WorksheetName')) {
    $LectureExcel.WorksheetName = $Recovery.WorksheetName
}
if ($Recovery.ContainsKey('HeaderRow')) {
    $LectureExcel.StartRow = $Recovery.HeaderRow
}

$AImporter = @(
    Import-Excel @LectureExcel |
    Where-Object {
        ([string]$_.'Final Action').Trim() -ieq 'To keep' -and
        ([string]$_.Name).Trim() -notin $Exclusions -and
        ([string]$_.Name).Trim() -notin $Existantes
    } |
    ForEach-Object { ([string]$_.Name).Trim() }
)

if (!$AImporter.Count) { throw 'Aucune GPO absente à importer.' }

$Nouveau = $Recovery.Clone()
$Nouveau.Mode = 'ImportNew'
$Nouveau.Remove('PreviousReportPath')

# Les filtres seront fournis explicitement ci-dessous.
$Nouveau.Remove('OnlyName')
$Nouveau.Remove('ExcludeName')
$Nouveau.Remove('ReportPath')
$Nouveau.Remove('Apply')

"Nombre de GPO à recréer : $($AImporter.Count)"
$AImporter
```

Cette liste ne contient que les lignes Excel Final Action=To keep, hors exceptions et hors noms déjà présents sur AU MOINS UN des deux DC. Une divergence entre DC doit être examinée, pas contournée. Ne pas supprimer une GPO existante pour permettre l'import.

## Précontrôler tout le lot

```powershell
.\Import-GpoStaging.ps1 @Nouveau -OnlyName $AImporter `
    -ReportPath "$MigrationRoot\ImportNew-preview01.csv"

Import-Csv "$MigrationRoot\ImportNew-preview01.csv" |
    Group-Object Status | Select-Object Count, Name
```

Continuer seulement si toutes les lignes sélectionnées sont Preview. Le moteur vérifie les sauvegardes par GUID source et bloque le lot entier si un précontrôle échoue. Aucun paramètre n'est importé pendant cette étape.

## Appliquer et vérifier

Après revue de la liste et du rapport :

```powershell
.\Import-GpoStaging.ps1 @Nouveau -OnlyName $AImporter `
    -ReportPath "$MigrationRoot\ImportNew-apply01.csv" `
    -Apply -Confirm:$false

Import-Csv "$MigrationRoot\ImportNew-apply01.csv" |
    Group-Object Status | Select-Object Count, Name
```

Un ReportPath existant n'est jamais écrasé : changer le suffixe pour une nouvelle exécution. Le moteur vérifie à nouveau l'absence du nom juste avant chaque création, désactive la GPO avant et après l'import, et n'ajoute aucun lien.

Les statuts ImportedVerifiedStructure et ImportedReviewRequired ne remplacent pas la recette fonctionnelle. Examiner les rapports XML/HTML, les valeurs, références source, scripts et tables de migration. La GPO doit rester AllSettingsDisabled et sans lien. Contrôler ensuite AD/SYSVOL sur les deux DC.

Le lot n'est pas transactionnel : après une erreur d'exécution, des GPO précédentes peuvent avoir été importées et la GPO courante partiellement traitée. Refaire l'inventaire des deux DC avant toute nouvelle préparation ; ne pas relancer avec une ancienne liste sans examiner le rapport. Ne jamais convertir automatiquement ces objets en cible Resume si leur contenu est déjà présent.

## Périmètre et limites

- Default Domain Policy et Default Domain Controllers Policy sont exclues de ce chantier ; leur traitement est séparé.
- La GPO sans sauvegarde reste exclue jusqu'à récupération/validation de sa sauvegarde source.
- Les GPO déjà présentes, y compris les pilotes réussis, sont exclues par inventaire.
- Les nouveaux GUID du rapport d'application constituent le mapping à conserver pour ce nouvel import.
- L'absence sur deux DC n'établit pas à elle seule une réplication saine : contrôler la réplication et le contexte domaine/DC avant ce changement.
- La procédure réutilise le moteur testé par 24 assertions simulées. Ce runbook et le moteur ne constituent pas une validation d'exécution sur un AD réel.
- Conserver Excel, sauvegardes et rapports réels localement ; ne pas les publier dans le dépôt.


## Accompagnement pas à pas — état de progression

Étapes de préparation validées : paramètres source/backup/cible renseignés ; colonnes Excel réelles Name, ID et Final Action ; copie des paramètres vers une table Nouveau avec Mode=ImportNew et suppression de PreviousReportPath.

Pour afficher les valeurs d'une table de hachage PowerShell, utiliser GetEnumerator (un Select-Object sur la table elle-même n'affiche pas ses clés comme propriétés) :

```powershell
$Nouveau.GetEnumerator() |
    Sort-Object Key |
    Format-Table Key, Value -AutoSize -Wrap
```

**Point d'arrêt actuel : construire puis examiner la liste AImporter**, selon les commandes du présent guide. Contrôler le nombre et les premiers noms :

```powershell
"Nombre de GPO à importer : $($AImporter.Count)"
$AImporter | Select-Object -First 10
```

La liste doit provenir exclusivement des lignes Excel Final Action=To keep, hors exceptions et hors GPO existantes. Pour le contrôle final de présence, conserver l'inventaire des deux DC décrit plus haut. Aucune exécution ImportNew réussie n'est attestée à ce stade. Ne pas interpréter la préparation des paramètres ou de la liste comme un import réalisé.

Après examen de la liste : lancer le précontrôle sans Apply, examiner son rapport, puis seulement effectuer l'application prévue dans ce guide.


## Poursuite automatique après une erreur individuelle

Le moteur accepte désormais `-ContinueOnError` pour continuer les imports séquentiels après une erreur individuelle tout en écrivant le rapport principal et un rapport `.errors.csv`. Les erreurs restent à examiner. Voir la section **Version 2.1.0** du [README](README.md) pour reprendre exclusivement les lignes Ready du dernier rapport. Les précontrôles globaux, les échecs critiques de désactivation et les erreurs d'écriture du journal restent bloquants.
