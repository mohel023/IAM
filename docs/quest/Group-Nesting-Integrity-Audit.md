# Controle des groupes imbriques

Scripts en lecture seule. Execution separee depuis un serveur membre ou un DC
dans chaque domaine, avec RSAT ActiveDirectory et droits de lecture.
Sans -Server, le script trouve un DC ADWS du domaine de la machine.
Les exports contiennent des identites : ne pas les publier dans Git.

## 1. Auditer des groupes precis

Source :

~~~powershell
.\Export-ADGroupNestingAudit.ps1 -Server "dc-source.example.local" -Group "DL_App_Read","DL_App_Write" -OutputDirectory "C:\Reports\Nesting_Source"
~~~

Destination (les chemins OU peuvent etre differents) :

~~~powershell
.\Export-ADGroupNestingAudit.ps1 -Server "dc-target.example.local" -Group "DL_App_Read","DL_App_Write" -OutputDirectory "C:\Reports\Nesting_Target"
~~~

Utiliser un dossier vide a chaque lancement. Get-ADGroup accepte sAMAccountName,
DN, SID ou GUID, mais comparer les exports suppose que les sAMAccountName sont
conserves pour les groupes et les membres. Les renommages Quest exigent un
mapping adapte avant de conclure a une absence.

## 2. Decouvrir les groupes avec plusieurs niveaux

~~~powershell
.\Export-ADGroupNestingAudit.ps1 -Server "dc-source.example.local" -AllGroups -OutputDirectory "C:\Reports\Nesting_Source_All"

Import-Csv "C:\Reports\Nesting_Source_All\Summary.csv" |
    Where-Object { [int]$_.MaxGroupDepthObserved -ge 2 } |
    Sort-Object { [int]$_.MaxGroupDepthObserved } -Descending |
    Format-Table Root,MaxGroupDepthObserved,DistinctGroups,AuditStatus
~~~

-AllGroups parcourt chaque groupe comme racine : peut etre couteux sur un grand
domaine. Preferer des groupes d'acces precis pour les pilotes.
Racine = profondeur 0, groupe enfant direct = 1, petit-enfant = 2.
La profondeur compte les liens groupe vers groupe, pas les utilisateurs.
Un groupe sans imbrication a une profondeur 0, meme s'il contient des utilisateurs.

## 3. Comparer hors ligne

Rassembler les deux dossiers complets sur une machine :

~~~powershell
.\Compare-ADGroupNestingAudits.ps1 -SourceDirectory "C:\Reports\Nesting_Source" -DestinationDirectory "C:\Reports\Nesting_Target" -OutputDirectory "C:\Reports\Nesting_Comparison"
~~~

Comparer la meme liste de racines. Le script compare les racines source et ignore
les racines supplementaires cible. Un groupe source absent en cible apparait
INCOMPLETE si son export a echoue, ou ROOT_NOT_AUDITED_IN_TARGET si aucun audit
de cette racine n'existe dans le dossier cible.

Resultats :
- Comparison.csv : profondeurs, OU source/cible et statut par racine.
- Membership-Differences.csv : liens directs manquants ou supplementaires.
- Nesting-Differences.csv : chemins imbriques ou categorie/portee differents.

OK_MEMBERSHIP exige deux parcours complets, les memes liens directs et les memes
chemins de groupes avec categorie/portee. Une profondeur egale seule ne suffit pas.
DIFFERENT : ecarts a analyser. Un merge/conversion Quest approuve peut expliquer
un ecart, mais ne doit pas etre accepte automatiquement.
INCOMPLETE : erreur de lecture, membre externe/FSP non resolu, cycle, limite ou
export incoherent. Aucun OK ne doit etre emis pour ces parcours.
Consulter Issues.csv dans chacun des dossiers source et cible.

## Limites du parcours

MaxDepth = 32 par defaut et MaxVisitsPerRoot = 100000 sont des limites du script,
pas de Quest. Si une limite coupe le parcours, le statut devient INCOMPLETE.
Augmenter ces valeurs uniquement apres examen du volume.
Les chemins multiples sont conserves. Les groupes vides ont aussi un chemin.
Les membres directs utilisateurs/ordinateurs font partie de la comparaison.
Les erreurs de resolution ne sont pas traitees comme une absence de membres.

Les membres d'autres domaines et Foreign Security Principals demandent un
controle avec les DC et mappings SID appropries. Ils bloquent la validation
automatique plutot que produire un resultat trompeur.
Les appartenances via primaryGroupID ne figurent pas dans member et ne sont
pas couvertes. Le parcours ne prouve ni SIDHistory, ni ACL NTFS/partage, ni acces
applicatif. Tester les acces effectifs avec un compte cible separement.

Validation : revue statique seulement. PowerShell et AD indisponibles dans
l'environnement de preparation, aucun resultat client pretendument verifie.
