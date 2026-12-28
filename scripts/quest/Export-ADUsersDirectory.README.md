# Export des utilisateurs AD : UPN, mail et DN

`Export-ADUsersDirectory.ps1` exporte tous les utilisateurs du domaine interroge, actifs et desactives, sans filtre OU ou attribut de migration.

## Prerequis et execution

- Windows PowerShell 5.1 ou environnement compatible avec le module RSAT ActiveDirectory.
- Acces au controleur de domaine indique et droits de lecture sur le domaine.
- Le dossier de sortie doit exister et etre accessible en ecriture.
- Pas de connexion Microsoft Graph ni de role Global Administrator necessaire.

```powershell
.\Export-ADUsersDirectory.ps1 -Server 'dc01.example.com'

# Choisir le chemin :
.\Export-ADUsersDirectory.ps1 -Server 'dc01.example.com' -OutputCsv 'C:\Migration\AD-Users.csv'
```

Sans OutputCsv, un fichier horodate avec identifiant unique est cree dans le dossier temporaire de l'utilisateur.

## Colonnes et perimetre

| Colonne | Attribut AD |
|---|---|
| Name | Name |
| SamAccountName | sAMAccountName |
| UserPrincipalName | userPrincipalName |
| MailAddress | mail |
| DistinguishedName | distinguishedName |
| Enabled | Etat actif/desactive |

Le CSV utilise le point-virgule et UTF-8. Les attributs mail ou UPN non renseignes restent vides. MailAddress ne remplace pas un inventaire des alias SMTP : proxyAddresses n'est pas exporte.

Le domaine est determine par Get-ADDomain sur le serveur indique puis utilise comme SearchBase explicite. Pour plusieurs domaines, executer un export distinct par domaine. Ce script n'exporte pas automatiquement toute la foret.

Lecture seule sur AD. Aucun fichier existant n'est ecrase. La lecture AD est entierement terminee avant export ; en cas d'erreur AD ou de resultat vide, aucun nouvel export n'est produit. Conserver les CSV contenant les donnees utilisateurs dans un emplacement protege, hors du depot GitHub.

## Validation

Code relu statiquement. Aucune execution sur un domaine AD client n'a ete effectuee lors de la publication.
