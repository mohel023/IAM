# Mail — Prérequis VM et réseau Cloud PKI / SCEP avec AD CS

**Objet : Prérequis VM et réseau – Cloud PKI / SCEP avec AD CS**

Bonjour,

Dans le cadre de la préparation de SCEP pour les appareils Intune, voici les besoins pour le scénario **Microsoft Cloud PKI BYOCA**, avec une autorité émettrice cloud rattachée à notre PKI AD CS existante.

## Besoins en infrastructure

- **Aucune VM NDES ni aucun serveur Certificate Connector Intune à déployer pour ce scénario.** L’émission des certificats SCEP est assurée par Cloud PKI.
- L’autorité AD CS existante sera utilisée pour signer la demande de certificat de l’autorité émettrice Cloud PKI. Cette opération passe par un échange contrôlé de fichiers CSR/certificat.
- Un service de publication **CRL/AIA** doit être disponible pour la chaîne AD CS. Si la publication existante est accessible depuis les réseaux concernés, elle pourra être réutilisée. Sinon, prévoir un hébergement web dédié ou un service de publication statique, distinct de la CA. Aucun dimensionnement de VM supplémentaire n’est arrêté avant cet inventaire.
- Les éventuels serveurs NPS/RADIUS ou VPN relèvent des usages à couvrir et doivent être identifiés séparément.

## Flux à prévoir

| Source | Destination | Port / protocole | Usage |
|---|---|---|---|
| Appareils Intune, sur site et hors réseau | Service SCEP Cloud PKI : FQDN fourni après création de la CA, dans `*.manage.microsoft.com` | TCP 443 / HTTPS | Demande et renouvellement des certificats |
| Appareils et serveurs validant les certificats, notamment NPS/VPN | URL CRL/AIA de Cloud PKI et de la chaîne AD CS | TCP 80 et/ou 443, selon les URL inscrites dans les certificats | Construction de la chaîne et contrôle de révocation |
| Postes d’administration autorisés | Portails Intune et Entra et services d’authentification associés | TCP 443 / HTTPS | Administration |
| Appareils et serveurs concernés | Résolveurs DNS autorisés | UDP/TCP 53 | Résolution des destinations |

Cette matrice complète les flux Intune déjà nécessaires ; elle ne remplace pas la liste officielle des endpoints. Les destinations SCEP et CRL/AIA exactes devront être reportées dans la demande d’ouverture après validation de la configuration. Les ports 80 et 443 ne sont à ouvrir que selon les URL effectivement utilisées.

## Points de sécurité réseau

- Prévoir l’exclusion de l’inspection TLS pour les destinations Intune concernées, notamment `*.manage.microsoft.com` et `*.dm.microsoft.com`, conformément aux prérequis Microsoft.
- **Aucun flux entrant Internet vers la CA AD CS n’est nécessaire.** La publication éventuelle des certificats publics et CRL sera séparée du serveur de certification.
- Vérifier l’accès aux points de révocation depuis les appareils hors réseau et depuis les équipements qui valident leurs certificats.
- L’échange CSR/certificat ne nécessite pas de connexion réseau permanente entre Cloud PKI et AD CS. Les flux internes d’administration et de publication dépendent des mécanismes existants ; les documenter séparément.

Merci aux équipes infrastructure, réseau et PKI de confirmer :

1. La CA AD CS qui signera la demande Cloud PKI et son aptitude à signer une CA subordonnée.
2. Les URL CRL/AIA existantes et leur accessibilité.
3. La nécessité éventuelle d’un hébergement de publication complémentaire.
4. Les règles firewall/proxy à adapter et les équipements NPS/VPN concernés.

Ces éléments permettront de finaliser la matrice des flux et de préparer le pilote.

Cordialement,  
Mounir

---

## Références et statut

Proposition de prérequis pour BYOCA ; aucune ouverture réseau ni installation n’est effectuée par ce document. À valider avec les équipes PKI, réseau, sécurité et Intune. Les endpoints Microsoft évoluent : utiliser la liste officielle au moment de la mise en œuvre.

- [Architecture Intune et Cloud PKI](https://learn.microsoft.com/en-us/intune/intune-service/fundamentals/high-level-architecture)
- [Configuration Cloud PKI BYOCA](https://learn.microsoft.com/en-us/intune/cloud-pki/configure-byoca)
- [Endpoints réseau Intune et exclusions d’inspection TLS](https://learn.microsoft.com/en-us/intune/fundamentals/endpoints)
