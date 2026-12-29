# Verification des utilisateurs dans l'AD source

Script : `Test-SourceADUsers.ps1`.

## Usage

Exporter l'onglet Excel en CSV (pas simplement renommer le fichier XLSX), puis executer sur un poste disposant du module RSAT ActiveDirectory et de droits de lecture sur le domaine source :

```powershell
.\Test-SourceADUsers.ps1 -Server 'dc01.source.example.com' -CsvPath 'C:\Migration\Liste.csv' -OutputCsv 'C:\Migration\Verification-AD-Source.csv'
```

Le dossier de sortie doit exister. Sans OutputCsv, un rapport horodate avec GUID est cree dans le dossier temporaire de l'utilisateur.

- Colonne de recherche par defaut : **Elkem UPN**.
- Separateur d'entree par defaut : point-virgule.
- `-UpnColumn` permet un autre en-tete et `-Delimiter ','` un CSV a virgules.
- La colonne facultative **Display name** est recopiee pour faciliter la lecture ; elle ne sert pas au rapprochement.
- La colonne **Matching key / Phone number** n'est pas utilisee : elle peut contenir un UPN cible ou un numero de telephone.
- Aucune substitution automatique du domaine, recherche par nom ou deduction de sAMAccountName.

## Resultats

| Etat | Signification |
|---|---|
| PresentActif | Un utilisateur correspondant, actif |
| PresentDesactive | Un utilisateur correspondant, desactive |
| IntrouvableParUPN | Aucun utilisateur visible avec cet UPN exact dans le domaine interroge |
| UPNSourceVide | Aucune valeur source exploitable ; presence non determinee |
| CorrespondanceMultiple | Plusieurs objets correspondent ; revue manuelle necessaire |

Les espaces de bord des UPN sont retires et la comparaison est insensible a la casse. Les doublons du CSV restent des enregistrements distincts : les compteurs portent sur les lignes d'entree, pas sur des utilisateurs uniques.

**IntrouvableParUPN ne prouve pas une suppression.** Le compte peut avoir change d'UPN, exister dans un autre domaine ou ne pas etre visible avec les droits de lecture disponibles. Les objets supprimes ne sont pas recherches. Une erreur de requete AD arrete le script sans produire de rapport de faux absents ; les comptes deja desactives restent presents.

Le domaine est determine a partir du serveur indique puis interroge entierement, sans filtre OU, etat ou attribut migration. Il ne s'agit pas d'une recherche sur toute la foret. Pour plusieurs domaines, executer des controles separes et consolider avant de conclure a l'absence.

Lecture seule sur AD. Aucun fichier existant n'est ecrase. Aucun CSV utilisateur ne doit etre ajoute au depot. Le script ne lit pas le classeur de la capture : il lit le CSV fourni lors de son execution.

## Validation

Code relu statiquement ; aucun controle sur l'AD client effectue lors de la publication.
