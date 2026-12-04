# Filtres LDAP Quest — Group Filter

Coller un filtre dans GROUP FILTER. Conserver les OU du profil et les options de traitement prévues. Le filtre utilisateur n’est pas appliqué aux groupes.

## Globaux (sécurité et distribution)
```ldap
(&(objectClass=group)(!(adminDescription=Created By DirSync))(groupType:1.2.840.113556.1.4.803:=2))
```
## Globaux de sécurité uniquement
```ldap
(&(objectClass=group)(!(adminDescription=Created By DirSync))(groupType:1.2.840.113556.1.4.803:=2)(groupType:1.2.840.113556.1.4.803:=2147483648))
```
## Domaine local de sécurité uniquement
```ldap
(&(objectClass=group)(!(adminDescription=Created By DirSync))(groupType:1.2.840.113556.1.4.803:=4)(groupType:1.2.840.113556.1.4.803:=2147483648))
```
## Distribution, toutes portées
```ldap
(&(objectClass=group)(!(adminDescription=Created By DirSync))(!(groupType:1.2.840.113556.1.4.803:=2147483648)))
```
Pour trois profils distincts : globaux de sécurité, domaine local de sécurité, distribution. Les universels de sécurité demandent un périmètre supplémentaire. Ajouter le marquage extensionAttribute12 aux groupes seulement s’il est renseigné et requis pour ces objets. Vérifier la simulation et les groupes accompagnants avant activation.

Références :
- https://support.quest.com/technical-documents/directory-sync-pro-for-active-directory/20.11.5/user-guide/11
- https://learn.microsoft.com/en-us/windows/win32/adsi/search-filter-syntax
- https://learn.microsoft.com/en-us/windows/win32/adschema/a-grouptype
