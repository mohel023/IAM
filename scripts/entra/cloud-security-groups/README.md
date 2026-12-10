# Groupes de securite cloud : creation et appartenances directes

Le script lit deux CSV UTF-8 : inventaire des groupes et onglet User memberships exporte sans filtres. Les donnees restent locales. Aucun export client ne doit etre publie dans GitHub.

## Premiere execution : simulation

Installer uniquement Microsoft.Graph.Authentication (Invoke-MgGraphRequest et Get-MgContext). Le script n'utilise pas Microsoft.Graph.Groups et ne se connecte pas automatiquement.

Dans Windows PowerShell 5.1 ou PowerShell 7 :

```powershell
Connect-MgGraph -TenantId 'GUID-TENANT-CIBLE' -Scopes 'Group.ReadWrite.All','User.Read.All' -UseDeviceAuthentication
```

Compte cible avec role Groups Administrator (ou droits equivalents adaptes), consentement administrateur aux permissions. Les groupes assignables a un role sont exclus. En simulation, Group.Read.All et User.Read.All suffisent. Ne pas desactiver une strategie d'acces conditionnel pour utiliser le code appareil : employer une connexion interactive autorisee si ce flux est bloque.

Telecharger Import-CloudSecurityGroups.ps1 puis, depuis son dossier :

```powershell
.\Import-CloudSecurityGroups.ps1 -GroupsCsv 'C:\Migration\Groups.csv' -MembershipsCsv 'C:\Migration\UserMemberships.csv' -TenantId 'GUID-TENANT-CIBLE' -SourceUpnSuffix 'source.example' -TargetUpnSuffix 'target.example' -StatePath 'C:\Migration\CloudGroups-state.json' -ReportDirectory 'C:\Migration'
```

Remplacer les suffixes et chemins par les valeurs du projet. TenantId est obligatoirement le GUID du tenant cible, tel que retourne par Get-MgContext. Le dossier parent du fichier StatePath doit exister.

Aucune ecriture Graph sans -Apply. La simulation ecrit un rapport CSV local et un fichier de verrouillage. Verifier WouldCreate, WouldAdd et Error dans le rapport avant d'appliquer. Pour une simulation sous permissions d'ecriture avec verification ShouldProcess, -Apply -WhatIf ne modifie pas Graph ni les correspondances persistantes.

Pour appliquer, reprendre exactement la commande et ajouter -Apply. Chaque ajout est suivi d'une lecture de verification. Un groupe peut etre cree meme si certains utilisateurs manquent : le rapport les signale et le lot continue. La simulation ne garantit pas les autorisations d'ecriture ni l'absence de changement concurrent.

## Colonnes et exclusions

Groupes : id, displayName, groupType, membershipType, mailEnabled, source, onPremisesSyncEnabled.

Conserver seulement groupType=Security, source=Cloud, membershipType=assigned, mailEnabled=false/FAUX/0 et onPremisesSyncEnabled vide/false/FAUX/0. Toute valeur inconnue est exclue. Les doublons d'ID source ou de nom dans l'inventaire eligible sont bloques. L'ID est un GUID source, jamais un ID cible. Les membres d'un groupe exclu ne sont pas ajoutes.

Appartenances : User UPN, Group ID, Group name, Group type. Group type doit etre Security ou Security group. Group ID doit correspondre a id de l'inventaire eligible, et Group name doit confirmer exactement displayName. Appartenances DIRECTES seulement.

Le script remplace uniquement le suffixe source exact par le suffixe cible explicite. Aucun rapprochement sur nom affiche ou adresse mail, aucun emploi des ID utilisateur source dans la cible. Un utilisateur doit exister avec exactement l'UPN cible et userType=Member. Les autres suffixes, utilisateurs introuvables ou invites sont signales.

Separateurs par defaut : point-virgule pour les deux fichiers. Pour un inventaire a virgules : -GroupsDelimiter ','. Si l'en-tete exact n'est pas membershipType, utiliser -MembershipTypeColumn 'EN-TETE-EXACT'. Un en-tete absent arrete le script avant les appels d'ecriture.

## Reprise et groupes existants

Conserver le meme fichier StatePath a chaque execution. Il contient TenantId, SourceGroupId, TargetGroupId et DisplayName, est sauvegarde apres chaque creation et verrouille pendant le lot. Il ne contient pas de mot de passe.

Les groupes deja mappes sont relus et doivent rester cloud, securite, non mail-enabled, non dynamiques, non assignables a un role et avec le meme nom. Aucune modification de leurs proprietes. Les liens directs existants sont AlreadyMember ; les lignes repetees sont DuplicateRow.

Sans correspondance persistante, un nom cible existant est bloque par defaut. Apres verification du groupe et de son usage, -ReuseExistingGroups autorise explicitement la reutilisation d'un seul groupe compatible de nom identique. Un nom ambigu reste bloque. Ce parametre peut accorder des acces via un groupe deja utilise : examiner d'abord la simulation.

Pas de retry automatique des POST : un timeout peut cacher une creation reussie. Le rapport ecrit CreateIntent/AddIntent avant l'appel. En cas d'incertitude, inspecter le groupe cible et ses membres avant reprise. La verification d'un ajout peut echouer apres une ecriture reussie ; le prochain passage relit les membres et les reconnait AlreadyMember. Le mailNickname cree est deterministe : mig suivi du GUID source sans tirets. Une creation reussie sans sauvegarde du mapping arrete le lot avec CRITICAL_STATE.

Les erreurs Graph ordinaires sont journalisees et le traitement continue. Une erreur de rapport ou d'etat persistant doit arreter le traitement. Ne pas lancer deux migrations concurrentes avec des fichiers d'etat differents sur les memes groupes.

## Rapports et limites

Un CSV CloudGroups-date-guid.csv est ecrit progressivement : groupe, IDs source/cible, UPN cible, statut, detail et heure UTC. Le resume console compte les evenements par statut (ce ne sont pas des nombres de groupes uniques ; Created puis Resolved concernent le meme groupe).

Filtrer Kind=Membership et Status=Error pour les utilisateurs a traiter ; Kind=Group et Status=Error pour les groupes bloques. AddedAndVerified confirme l'ajout direct relu. Conserver tous les rapports de reprise.

Les fichiers ne permettent pas de recreer proprietaires, roles Entra, groupes imbriques, appareils, applications, licences de groupe, affectations Intune ou droits sur les ressources. Aucun de ces elements n'est copie ; aucun membre n'est supprime. Ce script n'est pas une migration de configuration Intune ni d'affectations applicatives. Les noms contenant Intune ne changent pas cette limite.

Validation : analyse syntaxique et 9 assertions avec Graph simule sous PowerShell 7 Linux : exclusions M365/dynamiques, simulation sans POST ni mapping, UPN, poursuite apres utilisateur absent, creation, mapping, reprise sans doublon et mauvais tenant. Aucun test sur un tenant reel ni execution Windows PowerShell 5.1.

References :
- https://learn.microsoft.com/en-us/graph/api/group-post-groups
- https://learn.microsoft.com/en-us/graph/api/group-post-members
- https://learn.microsoft.com/en-us/graph/api/resources/groups-overview

