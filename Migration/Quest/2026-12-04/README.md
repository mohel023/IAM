# Quest AD — comparaison des utilisateurs et filtres de groupes

## Comparaison hors ligne (méthode retenue)
Les DC source et cible ne communiquent pas. Exécuter Export-QuestUsersOffline.ps1 séparément sur chaque DC, puis copier les deux CSV sur un troisième poste et lancer Compare-QuestUsersOffline.ps1. Le poste de comparaison ne nécessite pas le module ActiveDirectory.

Adapter MIGRATION_SCOPE à la valeur réelle du projet. Les utilisateurs source ET cible conservent extensionAttribute12 : appliquer le même filtre des deux côtés. Recherche depuis la racine du domaine, sans restriction d’OU.

Sur le DC source :
```powershell
.\Export-QuestUsersOffline.ps1 -SearchBase (Get-ADDomain).DistinguishedName -LDAPFilter '(&(objectCategory=person)(objectClass=user)(extensionAttribute12=MIGRATION_SCOPE))' -OutputCsv 'C:\Temp\Users_Source.csv'
```
Sur le DC cible :
```powershell
.\Export-QuestUsersOffline.ps1 -SearchBase (Get-ADDomain).DistinguishedName -LDAPFilter '(&(objectCategory=person)(objectClass=user)(extensionAttribute12=MIGRATION_SCOPE))' -OutputCsv 'C:\Temp\Users_Destination.csv'
```
Le dossier C:\Temp doit exister. Exécuter avec des droits de lecture AD et le module ActiveDirectory. Les fichiers de sortie doivent avoir des noms disponibles.

Sur le troisième poste :
```powershell
.\Compare-QuestUsersOffline.ps1 -SourceCsv .\Users_Source.csv -TargetCsv .\Users_Destination.csv -OutputPath .\Resultats_Comparaison
```

Consulter 02_TargetOnly.csv et les lignes MultipleCandidates de 01_Mapping.csv. Les autres rapports donnent les attributs partagés et les indices de doublon. Une différence de +1 ne prouve pas un doublon. Hypothèse : sAMAccountName conservé ; SIDHistory complète les correspondances lorsqu’il est renseigné. Un objet correspondant ne prouve pas la réussite de tous les traitements Quest. Un compte dont le marquage est absent sera exclu de ce périmètre.

Les scripts ne modifient pas AD. Ne pas publier les exports contenant les identités réelles.

## Ancienne méthode connectée
Compare-QuestUsers.ps1 est conservé comme variante pour un poste ayant accès aux deux domaines. Utiliser la méthode hors ligne dans le contexte présent.

## Validation
Scripts non exécutés sur les AD réels. Aucun moteur PowerShell disponible dans l’environnement de préparation ; validation syntaxique et tests d’exécution PowerShell restent à effectuer.
