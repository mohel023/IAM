# Sauvegarde et reprise du PDL

Ces scripts lisent preferredDataLocation dans Entra ID et remplissent uniquement les attributs msDS-preferredDataLocation vides dans l'AD cible.

## Utilisation
Prérequis : Microsoft.Graph.Users, Microsoft.Graph.Authentication, ActiveDirectory (RSAT pour l'import). Permission Graph déléguée User.Read.All avec consentement administrateur ; droits AD d'écriture sur l'attribut pour l'application.

```powershell
.\Export-CloudPDL.ps1 -TenantId 'GUID-TENANT-CIBLE' -OutputDirectory 'C:\Temp\PDL'
.\Import-CloudPDLToAD.ps1 -CsvPath 'C:\Temp\PDL\PDL-Cloud-ToAD-HORODATAGE.csv' -Server 'dc.example.com' -ReportDirectory 'C:\Temp\PDL'
# Apres examen du rapport :
.\Import-CloudPDLToAD.ps1 -CsvPath 'C:\Temp\PDL\PDL-Cloud-ToAD-HORODATAGE.csv' -Server 'dc.example.com' -ReportDirectory 'C:\Temp\PDL' -Apply
```

L'import simule par défaut ; -Apply autorise l'écriture et -WhatIf reste disponible. Matching exact par UPN, sans rapprochement automatique par nom. Les UPN introuvables ou ambigus et les valeurs AD différentes sont laissés en l'état. Les CSV dupliqués sont refusés. Un journal des anciennes valeurs est écrit avant chaque modification et la valeur est relue sur le même DC après écriture.

Les sauvegardes incluent tous les comptes cloud, même avec PDL vide. Seuls les comptes synchronisés avec PDL renseigné sont candidats à l'import. Un PDL cloud vide ne signifie pas une absence de stockage de données : ces scripts ne déduisent aucune région par défaut.

## Enchainement Quest / Entra Connect Sync
1. Suspendre le planificateur Connect et attendre la fin des opérations.
2. Exporter le tenant cible avant généralisation des règles PDL.
3. Vérifier la cohérence avec la source Quest et empêcher qu'un traitement ultérieur écrase les valeurs reprises.
4. Simuler, résoudre les écarts, puis appliquer la reprise AD.
5. Attendre/vérifier la réplication sur le DC lu par Connect.
6. Généraliser la règle Inbound : msDS-preferredDataLocation -> preferredDataLocation (person).
7. Généraliser la règle Outbound : preferredDataLocation -> preferredDataLocation (Entra user), avec sourceObjectType EQUAL User et cloudMastered NOTEQUAL True dans le même groupe.
8. Full Import AD, Full Import Entra, Full Synchronization AD ; examiner tous les Pending Exports avant Export Entra et Delta Import Entra.
9. Vérifier les PDL cloud, puis réactiver le planificateur.

Une source AD vide peut supprimer un PDL cloud existant lors de l'activation du mapping. Ne pas généraliser avant la reprise des valeurs existantes.

Documentation : https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/how-to-connect-sync-feature-preferreddatalocation

## Validation et données
Scripts relus statiquement ; exécution Graph/AD à valider dans l'environnement cible. Aucun test de production n'est effectué par leur publication.
Conserver CSV, journaux et rapports dans un emplacement protégé hors du dépôt. Aucun identifiant client n'est inclus dans ces scripts.

## Compter les PDL cloud par valeur

`Get-CloudPDLCounts.ps1` affiche le total, le nombre de PDL renseignes/vides et la repartition par valeur. Lecture seule, tous les utilisateurs du tenant (invites compris), sans filtre migration. Les valeurs sont normalisees en majuscules et les espaces de bord retires. Un tenant vide donne trois compteurs a zero.

Installer au besoin les modules Microsoft.Graph.Authentication et Microsoft.Graph.Users. Utiliser l'application de lecture approuvee, avec permission deleguee User.Read.All consentie. Le script ne se connecte pas et ne demande aucun consentement ; il verifie que la session est deleguee et correspond aux deux identifiants fournis. Le controle local du ClientId est un garde-fou, pas une restriction d'acces au niveau du tenant.

```powershell
Connect-MgGraph -TenantId '<GUID-TENANT-CIBLE>' -ClientId '<GUID-APPLICATION-APPROUVEE>' -Scopes 'User.Read.All' -ContextScope Process
.\Get-CloudPDLCounts.ps1 -TenantId '<GUID-TENANT-CIBLE>' -ClientId '<GUID-APPLICATION-APPROUVEE>'
```

Aucun compte, PDL ou fichier n'est modifie. Aucun identifiant client ni resultat de production n'est publie. Relecture statique uniquement ; execution Graph non realisee lors de la publication.
