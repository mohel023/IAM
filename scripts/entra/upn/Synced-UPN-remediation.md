# UPN cloud incorrect alors que l'UPN AD est correct

Diagnostic pilote en lecture seule. Aucun domaine ou identifiant client n'est inclus.

## Constat
Un UPN de secours du domaine initial peut subsister alors que AD, le metaverse et le connecteur contiennent la valeur attendue. Un export reussi avec zero modification ne prouve pas l'acceptation d'une nouvelle valeur UPN. La creation manuelle initiale ne constitue pas une cause prouvee.

## Execution
Console PowerShell classique, modules Microsoft.Graph.Authentication et Microsoft.Graph.Users, connexion au tenant cible avec User.Read.All et consentement approprie.

```powershell
Connect-MgGraph -TenantId '<tenant-cible>' -Scopes 'User.Read.All' -ContextScope Process
.\Get-SyncedUserUpnDiagnostic.ps1 -UserId '<ObjectId-Entra>'
```

Comparer ObjectId, UPN cloud, UPN local synchronise, erreurs et titulaire eventuel de l'UPN attendu. Le script ne recherche que les utilisateurs actifs ; verifier aussi utilisateurs supprimes, unicite AD et erreurs Connect Health. Il ne valide ni le sourceAnchor ni le domaine verifie.

## Remediation conditionnelle
1. Confirmer le tenant, le domaine verifie, l'unicite UPN AD et la liaison du bon objet AD au bon ObjectId cloud.
2. En cas de conflit, identifier l'objet a conserver, ses donnees et licences, puis corriger le conflit a sa source d'autorite. Ne pas supprimer un compte pour simplement liberer son UPN.
3. En cas de quarantaine, laisser le service reevaluer apres resolution et verifier les erreurs.
4. Si aucun conflit ni erreur et liaison correcte : verifier SynchronizeUpnForManagedUsers et les flux de synchronisation. Ne pas changer cette option tenant sans analyse d'impact.
5. En dernier recours, pilote planifie : UPN AD temporaire unique sur domaine verifie, replication, delta sur Connect Sync actif, verification du meme ObjectId et de l'UPN temporaire. Puis retour UPN final, replication, delta et verification. Arreter si la premiere modification ne remonte pas. Ne pas appliquer ces commandes Connect Sync a Cloud Sync.
6. Valider connexion, licences, Exchange et OneDrive. Aucun changement ImmutableId, hard match ou recreation automatique.

Le changement temporaire peut affecter connexion, applications et adresses proxy ; reserver un creneau et relever les valeurs avant/apres. Procedure non executee sur le tenant client.

References :
- https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/plan-connect-userprincipalname
- https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/how-to-connect-syncservice-duplicate-attribute-resiliency
- https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/how-to-connect-syncservice-features
