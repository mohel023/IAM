# Demande de création d’une Azure Function — Groupes appareils Intune

**Objet : Demande de création d’une Azure Function – Population des groupes d’appareils Intune**

Bonjour,

Pour automatiser la population des groupes d’appareils utilisés par Intune, pourriez-vous provisionner une **Azure Function PowerShell avec déclenchement planifié**, dans une souscription Azure rattachée au tenant cible ?

Le script réalise les opérations suivantes :

- Lecture des membres des groupes `AZU-Intune-Site Users <Site>`.
- Identification des appareils gérés par Intune dont le `userPrincipalName` correspond à celui des utilisateurs.
- Ajout des objets appareils Entra dans le groupe `AZU-Intune-Site Devices <Site>` correspondant, selon le suffixe du groupe utilisateurs.

Les groupes doivent être créés au préalable. **Le site est déterminé par le groupe utilisateurs ; le script ne le déduit pas de la localisation de l’appareil.**

Les prérequis demandés sont :

- Une Function App avec un runtime PowerShell supporté.
- Une identité d’exécution approuvée par l’équipe sécurité, avec les permissions Microsoft Graph applicatives nécessaires à la lecture des groupes, des appareils Intune et Entra, ainsi qu’à la modification des appartenances des groupes appareils.
- Une connectivité HTTPS sortante vers Microsoft Graph et les services nécessaires au fonctionnement de la Function App.
- La journalisation des exécutions et erreurs dans Application Insights, avec notification en cas d’échec.
- Une fréquence d’exécution configurable, à valider avec l’équipe Intune, ainsi qu’un mécanisme empêchant les exécutions simultanées.

Le déploiement débutera sur **un site pilote, en mode simulation puis en ajout uniquement**. Le retrait automatique des appartenances sera activé après validation des résultats et des protections contre les suppressions involontaires.

Le script existant devra être adapté au format Azure Functions et testé, notamment pour l’authentification, la pagination Graph, la durée d’exécution et la gestion des erreurs.

Merci de confirmer le responsable du provisionnement, l’identité d’exécution retenue et le créneau de mise à disposition.

Cordialement,  
Mounir

---

## Statut de la demande

Mail prêt à transmettre ; aucun message envoyé et aucune ressource Azure créée par sa publication. Le plan d’hébergement, les dépendances de stockage, les règles réseau et les permissions exactes restent à valider avant déploiement. L’authentification déléguée interactive des scripts actuels ne convient pas à une exécution planifiée sans utilisateur : l’identité applicative et son mode d’authentification doivent être approuvés.

Le pilote avec simulation et ajouts uniquement constitue un comportement à implémenter et vérifier dans la version Azure Functions ; ce document ne garantit pas sa présence dans le script existant. Une liste explicite des groupes autorisés est à prévoir. Les appareils sans UPN ou les utilisateurs présents dans plusieurs groupes de site doivent être signalés comme exceptions. Les permissions Graph applicatives larges ne sont pas limitées aux groupes autorisés par le seul filtrage du script.
