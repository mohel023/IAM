# Audit Conditional Access dans le contexte de migration

## Export en lecture seule

Script : Export-ConditionalAccessAudit.ps1. Prerequis : Microsoft.Graph.Authentication, permission deleguee Policy.Read.All consentie sur l'application de lecture approuvee, et role Entra de lecture compatible (par exemple Security Reader). Aucun Global Administrator ni droit d'ecriture Graph n'est necessaire pour cet export.

```powershell
Connect-MgGraph -TenantId '<GUID-TENANT-CIBLE>' -ClientId '<GUID-APP-LECTURE-APPROUVEE>' -Scopes 'Policy.Read.All' -ContextScope Process

.\Export-ConditionalAccessAudit.ps1 -TenantId '<GUID-TENANT-CIBLE>' -ClientId '<GUID-APP-LECTURE-APPROUVEE>' -OutputDirectory 'C:\Migration\Audit-CA-20261230'
```

Le script reutilise la session existante ; il ne demande pas de consentement et ne change pas d'application. Le controle local ClientId/TenantId est un garde-fou, pas une frontiere de securite du tenant.

Le dossier de sortie doit etre nouveau, hors d'un depot Git, dans un emplacement protege. Sans OutputDirectory, un dossier unique est utilise dans le repertoire temporaire. Le script ne definit pas d'ACL particulieres : choisir un emplacement aux droits adaptes.

Fichiers :
- Policies.json : politiques actives, desactivees et Report-only, avec conditions, controles d'octroi et de session.
- NamedLocations.json : emplacements nommes, potentiellement plages IP internes au projet.
- AuthenticationStrengths.json : forces d'authentification disponibles.
- Manifest.json : contexte, date UTC, compteurs et marqueur de fin d'export.

Pagination incluse. Aucune modification du tenant. Toutes les lectures Graph sont terminees avant creation des fichiers. En cas d'erreur d'ecriture, un dossier partiel peut subsister : Manifest.json avec Status Complete n'est produit qu'en dernier. Un export sans politique est valide et comporte une liste vide, sans conclure a l'absence de toute autre protection.

## Grille d'analyse

| Axe | Verification dans le contexte projet |
|---|---|
| Couverture | Populations, roles, invites, applications incluses, exclusions et modes des politiques |
| Administrateurs | Authentification forte adaptee, prerequis effectivement disponibles et parcours PIM |
| Inscription MFA/passkey | Parcours d'amorcage TAP et absence de boucle demandant une cle inexistante |
| Intune | Absence de dependance circulaire entre enrolement et conformite exigee |
| Migration | Connexions deleguees Graph, BitTitan et ShareGate ; exceptions justifiees, limitees et datees |
| Named locations | IP de sortie sites, VPN et proxy ; ne pas assimiler un emplacement a une preuve d'identite |
| Authentification heritee | Blocage et dependances SMTP/applications a qualifier separement |
| Appareils et sessions | Plateformes, conformite, filtres appareils, frequence et persistance de session |
| Risques | Controles de risques et licences disponibles ; decisions valides avec la securite |
| Resilience | Comptes d'urgence utilisables, authentification independante, surveillance et tests |
| Coherence | Effet cumule des politiques, AND/OR, contradictions, doublons et absence de couverture |
| Gouvernance | Propriete, justification, phase pilote, retour arriere et revue des exceptions |

Livrable attendu : politique / objectif / constat / preuve / ecart / impact migration / correction proposee / scenario de test / priorite / responsable.

## Limites de l'export et preuves complementaires

Cet inventaire ne constitue pas un verdict automatique de conformite. Les references aux utilisateurs, groupes, roles et applications restent des identifiants ; il faut resoudre leur contenu et leur appartenance effective pour qualifier la couverture.

Il n'exporte pas les journaux de connexion, politiques des methodes d'authentification/TAP, parametres d'enrolement et conformite Intune, configuration PIM, politiques cross-tenant ou parametres Security Defaults. Leurs controles restent necessaires selon les constats. Les identites applicatives sans utilisateur ne sont pas couvertes comme des utilisateurs delegues : leur protection doit etre analysee separement.

Examiner quelques connexions representatives et utiliser What If, puis un vrai pilote. Ne pas desactiver globalement MFA ou Conditional Access pour resoudre un blocage d'amorcage.

Ne publier aucun export client, IP, UPN ou resultat de connexion dans ce depot. Aucun export de production n'a ete effectue. Code relu statiquement ; execution Graph a valider dans le tenant cible.

## References Microsoft

- [Planifier Conditional Access](https://learn.microsoft.com/en-us/entra/identity/conditional-access/plan-conditional-access)
- [Permissions de lecture des politiques Graph](https://learn.microsoft.com/en-us/graph/api/conditionalaccessroot-list-policies)
- [Protection de l'inscription des informations de securite](https://learn.microsoft.com/en-us/entra/identity/conditional-access/policy-all-users-security-info-registration)
- [Comptes d'acces d'urgence](https://learn.microsoft.com/en-us/entra/identity/role-based-access-control/security-emergency-access)
