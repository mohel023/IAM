# ADGroupAuditor v2 — audit et réparation des appartenances AD

Version 2.0.0, 7 décembre 2026. PowerShell 5.1 / Windows avec RSAT ActiveDirectory pour les opérations AD. Comparaison hors ligne entre deux domaines qui n'ont pas besoin de communiquer. Interface graphique Windows et commandes séparées.

## Ce que la v2 corrige

Elle reconstitue sur la **cible uniquement** les appartenances directes présentes dans l'export source et absentes de l'export cible, si les deux objets sont déjà présents et correctement appariés. Restaurer les liens parent → sous-groupe reconstitue les chemins d'imbrication, y compris au-delà de cinq niveaux. L'outil ne présuppose aucune limite de profondeur propre à Quest.

- Par défaut : ajouts de **groupes membres de groupes**, pour réparer l'imbrication.
- Option `-IncludePrincipals` : ajoute également les appartenances manquantes des utilisateurs, ordinateurs et comptes de service pris en charge.
- Aucun retrait d'appartenance existante lors de la réparation ; les membres supplémentaires de la cible sont rapportés séparément.
- Aucun déplacement d'OU, création d'objet, changement de scope, modification de SIDHistory ou de compte utilisateur.
- Les OU source et cible peuvent être différentes. Les GUID source et cible peuvent être différents.
- Le matching automatique utilise **sAMAccountName + type d'objet**. Il faut le valider explicitement pour appliquer le plan. Les renommages se traitent par un CSV de mapping GUID source → GUID cible.

## Démarrage avec l'interface graphique

1. Décompresser/télécharger tous les fichiers de ce dossier dans le même répertoire.
2. Exporter sur chaque domaine séparément, depuis un serveur membre ou un poste RSAT disposant de la lecture complète du périmètre :

```powershell
# Domaine source : préciser un DC source
.\Export-ADSnapshot.ps1 -Server dc01.source.example -OutputPath C:\Audit\source.json

# Domaine cible : préciser un DC cible
.\Export-ADSnapshot.ps1 -Server dc01.target.example -OutputPath C:\Audit\target.json
```

Créer `C:\Audit` si nécessaire. Le module découvre un DC du domaine local si `-Server` est omis. Ne pas exécuter l'export cible depuis la source sans choisir explicitement un DC cible joignable.

3. Copier les deux JSON sur le poste d'audit. L'export inclut les identités lisibles et **tous les types de groupes** du domaine afin de parcourir les groupes Universal/Distribution intermédiaires. Les racines de migration sont les groupes de sécurité Global et DomainLocal.
4. Sur Windows, lancer :

```powershell
powershell.exe -STA -File .\Start-ADGroupAuditor.ps1
```

5. Choisir les deux exports et un **nouveau dossier de sortie**. Mapping facultatif. Cocher l'option utilisateurs/ordinateurs uniquement si ces appartenances doivent aussi être réparées.
6. Cliquer **Build plan**. Examiner `Memberships.csv`, `Depths.csv`, `TargetExtras.csv`, `Summary.json` et les objets source/target correspondants avant toute écriture.
7. Saisir le FQDN d'un **DC cible accessible en écriture**. Valider le matching sAMAccountName si utilisé. Sélectionner les lignes `Ready` à appliquer, ou **Select all Ready rows**, puis **Apply selected Ready rows**. Confirmer le lot dans la fenêtre. La session Windows doit disposer du droit de modification de `member` sur les groupes cibles concernés.
8. Refaire un export cible sur **le même DC**, puis un nouveau plan dans un nouveau dossier. Les liens appliqués doivent être `Present` et les profondeurs doivent correspondre si aucun autre écart ne subsiste. Contrôler ensuite la réplication vers les autres DC avant recette.

L'interface peut rester occupée pendant un long calcul : les opérations sont synchrones. Aucun lancement automatique de synchronisation Quest n'est effectué.

## Utilisation en ligne de commande

### Construire le plan (aucune écriture AD)

```powershell
.\New-RepairPlan.ps1 -SourcePath C:\Audit\source.json `
    -TargetPath C:\Audit\target.json -OutputDirectory C:\Audit\Plan01
```

Pour inclure les membres utilisateurs/ordinateurs/comptes de service : ajouter `-IncludePrincipals`.

CSV facultatif de mapping explicite, en-têtes exacts :

```csv
SourceGuid,TargetGuid
11111111-1111-1111-1111-111111111111,22222222-2222-2222-2222-222222222222
```

Ajouter `-MappingCsv C:\Audit\mapping.csv`. Les GUID sont ceux des **objets dans les exports respectifs**, pas ceux des domaines. Le mapping doit être univoque, sans plusieurs sources vers une seule cible. Les objets non mappés explicitement sont proposés par sAMAccountName/type s'il existe une seule correspondance.

### Prévisualiser

```powershell
# Sans -Apply : affichage hors ligne, aucune connexion AD, aucun journal créé
.\Invoke-Repair.ps1 -PlanPath C:\Audit\Plan01\Plan.json `
    -TargetServer dc01.target.example -JournalPath C:\Audit\Repair01.jsonl

# Contrôles sur le domaine cible + ShouldProcess WhatIf, sans écriture
.\Invoke-Repair.ps1 -PlanPath C:\Audit\Plan01\Plan.json `
    -TargetServer dc01.target.example -JournalPath C:\Audit\Repair01.jsonl `
    -Apply -AcceptSamMatching -WhatIf
```

### Appliquer un plan ou un sous-ensemble revu

```powershell
.\Invoke-Repair.ps1 -PlanPath C:\Audit\Plan01\Plan.json `
    -TargetServer dc01.target.example -JournalPath C:\Audit\Repair01.jsonl `
    -Apply -AcceptSamMatching
```

`-AcceptSamMatching` est requis uniquement pour les opérations utilisant un appariement automatique. Le flag signifie que l'opérateur a contrôlé ces identités, notamment les collisions de noms. Pour éviter une confirmation par lien **après revue du lot**, ajouter `-Confirm:$false`. Pour restreindre le lot, utiliser `-OperationIds` avec les identifiants `Id` du CSV. Les lignes `Blocked` ne sont pas applicables.

Le journal doit être **un nouveau fichier**, sur un emplacement local fiable accessible en écriture. Un nom déjà existant arrête le traitement avant une nouvelle écriture AD.

## États et contrôles

| État / motif | Traitement |
| --- | --- |
| Ready | Lien manquant proposé ; éligible à l'application après revue |
| Present | Lien déjà présent dans l'export cible |
| ParentMissingOrAmbiguous / MemberMissingOrAmbiguous | Migration ou mapping de l'objet à résoudre ; aucune création automatique |
| UnresolvedSourceMember / UnresolvedParentMembership | Lecture incomplète ou membre externe ; investigation manuelle |
| ScopeOrCategoryMismatch / MemberScopeOrCategoryMismatch | Scopes/catégories à réconcilier avant réparation |
| InvalidTargetNestingScope | Imbrication incompatible avec le scope du parent |
| ProtectedOrBuiltinGroup / ProtectedOrBuiltinMemberGroup | adminCount=1 ou SID RID<1000 ; intervention manuelle distincte |
| WouldReachOrCreateCycle | Ajout bloqué : la réunion des liens cibles et proposés formerait/rejoindrait une boucle |

Le précontrôle vérifie le GUID du domaine cible, l'identité et le scope des objets, la protection des groupes et l'absence de changement des appartenances des parents depuis l'export. Le contrôle de boucle est répété sur les données vivantes avant chaque ajout de groupe. La première erreur arrête le lot ; les ajouts déjà réussis restent journalisés.

Le module AD doit supporter `-DisablePermissiveModify` pour différencier une écriture réussie d'un lien déjà ajouté par un autre processus. Les erreurs sont laissées à AD pour les autres contraintes de sécurité/annuaire.

## Journal et retour arrière

Chaque ajout écrit d'abord un `Intent`, puis un `Added` si la commande AD a réussi, puis `Verified` après relecture sur le même DC. Une erreur de transport est marquée `Uncertain`, car l'état serveur peut être indéterminé.

Prévisualiser le retrait des **seuls liens dont l'ajout est enregistré comme réussi** :

```powershell
.\Undo-Repair.ps1 -JournalPath C:\Audit\Repair01.jsonl `
    -TargetServer dc01.target.example -RollbackJournalPath C:\Audit\Undo01.jsonl
```

Appliquer : même commande avec `-Apply`. `-WhatIf` est également disponible. Le retrait des liens ajoutés est effectué en ordre inverse et journalisé. Les intentions sans événement `Added` ne sont **jamais** retirées automatiquement : vérifier manuellement l'état du lien.

Le journal n'est pas une sauvegarde AD ni une preuve cryptographique contre la modification. Le protéger avec des ACL locales adaptées. **Suspendre les écritures concurrentes Quest/autres administrateurs sur les groupes concernés pendant la réparation et le retour arrière.** Si un lien a été supprimé puis recréé indépendamment entre-temps, le journal ne permet pas de reconnaître le nouveau propriétaire de cet ajout ; revoir le rollback avant exécution. Une erreur de rollback peut laisser un état partiel ; réauditer les liens restants.

## Périmètre et limites de recette

- Les exports couvrent tout le domaine : les groupes hors migration sont donc présents. Les compteurs Global/DomainLocal ne prouvent pas à eux seuls que le périmètre migré est correct. Appliquer uniquement les lignes correspondant au périmètre validé.
- Groupes externes/autres domaines/FSP non parcourus automatiquement. Les liens non résolus sont signalés. Les appartenances `primaryGroupID` ne sont pas des liens `member` et ne sont pas restaurées.
- Les droits insuffisants peuvent masquer des objets ou des valeurs sans erreur LDAP explicite : utiliser des exports complets autorisés et des DC dont la réplication est saine.
- Profondeur = nombre de liens groupe→groupe ; racine = 0. `CYCLE`, `LIMIT` ou `UNRESOLVED` => profondeur vide, résultat incomplet. Limites de parcours : 64 niveaux, 200 000 visites par racine.
- Les parcours de profondeur incluent les sous-groupes Universal et Distribution ; les droits effectifs sur les ressources, ACL/SIDHistory, tokens, applications et permissions cloud ne sont pas testés.
- Les fichiers CSV sont des rapports. Le plan exécuté est `Plan.json` : ne pas éditer arbitrairement ce fichier. Filtrer avec `OperationIds`, ou reconstruire un nouveau plan.
- Les instantanés ne constituent pas une transaction distribuée. Si les appartenances ont changé depuis l'export, le lot est bloqué et doit être reconstruit.
- Un audit après réparation reste obligatoire pour constater l'égalité des liens et des profondeurs. L'outil ne garantit pas la persistance des ajouts si un profil Quest réécrit ensuite les appartenances.

## Validation livrée

Tests hors ligne exécutés avec PowerShell 7.4.19 sur Linux :

```powershell
.\Test-ADGroupAuditor.ps1
.\Test-RepairSafety.ps1
```

17 assertions de planification et 11 assertions de réparation simulée : profondeur 6, cycles existants et projetés, mapping renommé/ambigu, groupes protégés, éléments non résolus, prévisualisation par défaut, WhatIf, domaine incorrect, plan périmé, ajout vérifié/journalisé et rollback. Les fonctions AD sont simulées dans les tests de réparation ; **aucun AD réel n'a été modifié**. Analyse syntaxique des scripts passée. **GUI Windows, RSAT et Windows PowerShell 5.1 non exécutés dans cet environnement** : valider sur un lot de laboratoire avant déploiement opérationnel.

Références : [Add-ADGroupMember](https://learn.microsoft.com/en-us/powershell/module/activedirectory/add-adgroupmember) ; [Remove-ADGroupMember](https://learn.microsoft.com/en-us/powershell/module/activedirectory/remove-adgroupmember).

Ne pas publier les snapshots, plans, CSV ou journaux réels dans le dépôt GitHub public.
