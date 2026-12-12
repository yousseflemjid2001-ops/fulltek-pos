# Retours Vocaux Clients — Full·Tek POS

Ce document centralise les notes vocales clients et les exigences métier associées.

---

## Vocal #1 — Architecture Compte Master, Profils RBAC granulaires & Utilisateurs
**Date :** 2026-11-20  

### Transcription fidèle
> Je viens de résoudre le problème avec le client. Normalement, quand on crée un client ou un compte pour la première fois, il y a un compte master et on définit les profils : caissier, superviseur, etc. Le profil dépend du client. Certains clients donnent au caissier l'accès pour imprimer le Z, et d'autres non. Il y a des clients qui ont un caissier qui est à la fois caissier et superviseur, et un autre caissier qui n'est pas superviseur. C'est pour ça que je t'ai dit qu'avant, il fallait que les droits d'accès soient par option. Par exemple, pour le profil caissier, on lui donne l'ouverture de table, servir table, nombre de couverts, ouverture de caisse, etc. Au superviseur, on lui donne les statistiques, plus les options de caissier, et l'administrateur a tout. L'architecture est comme ça. Ensuite, on passe aux utilisateurs. Chaque utilisateur, on lui crée un mot de passe et son badge magnétique, et après on lui attribue le profil. C'est l'architecture des produits que je connais. Il y a un autre profil, serveur. Le serveur, il reçoit les commandes des tables et passe les commandes parfois par tablette et parfois il va en caisse pour passer la commande avec le caissier. C'est un autre profil, il n'a pas beaucoup d'accès.

### Exigences extraites
1. **Compte Master initial (Administrateur client)** :
   - Lors de la création d'un nouveau compte client, un **compte Master** est créé avec tous les droits.
   - Depuis ce compte Master, le client configure ses **profils (rôles)** puis ses **utilisateurs**.
2. **Droits d'accès granulaires par option (Profils personnalisables)** :
   - Les permissions ne doivent pas être figées globalement, mais configurables **option par option** selon chaque client :
     - *Exemples d'options :* ouverture de table, servir table, nombre de couverts, ouverture de caisse, encaissement, impression du Z de caisse, statistiques, annulation/remise, etc.
   - Deux caissiers d'un même établissement peuvent avoir des profils différents (ex. un *Caissier simple* sans impression Z vs un *Caissier-Superviseur* avec impression Z et stats).
   - **Profil Administrateur** : accès total à toutes les options.
   - **Profil Superviseur** : options caissier + statistiques (selon configuration client).
   - **Profil Serveur** : accès restreint (prise de commande sur table via tablette ou passage en caisse avec le caissier ; peu d'accès sensibles).
3. **Gestion des Utilisateurs** :
   - Création de chaque utilisateur avec :
     - **Mot de passe / PIN**
     - **Badge magnétique** (identifiant / lecture badge RFID/MSR)
     - **Attribution d'un profil** défini précédemment.


---

## Vocal #2 — Market (`market.full-tek.com`) : Borne Client Scan & Go (Terminal Portable POS-Q1/Q2 & Panier)
**Date :** 2026-12-12  
**Périmètre :** Partie Market (`market.full-tek.com`) — *À traiter après finalisation de la caisse principale.*

### Transcription fidèle (résumé traduit du vocal)
> Les bornes dont on a parlé à l'intérieur des supermarchés ressemblent parfois à un petit terminal portable Android (type `POS-Q1/Q2`) avec une petite imprimante intégrée qui n'est pas une imprimante 80×80, elle est un peu plus petite (58 mm).
> Pour le fonctionnement de la borne, il manque encore beaucoup de choses : supprimer un article, diminuer la quantité, gérer la quantité directement quand on scanne (indispensable), tous les fonctionnements classiques de la caisse. Mais on laisse ça de côté pour l'instant : une fois qu'on termine la caisse principale, on les ajoute après.

### Exigences extraites (Backlog Borne Market — après caisse principale)
1. **Support matériel Terminal Portable Android (`POS-Q1/Q2`)** :
   - **Impression thermique 58 mm** (format plus étroit que le 80×80 standard) : adapter le layout du ticket borne et la taille du code-barres EAN pour garantir une lecture fiable en caisse.
   - **Interface tactile compacte / mobile-first** adaptée à l'écran vertical d'un terminal portable Android.
2. **Fonctionnalités panier de la Borne Scan & Go** :
   - **Suppression d'article** dans le panier.
   - **Modification des quantités** (`+` / `-` et saisie directe de la quantité au moment du scan).
   - **Alignement avec les actions essentielles de la caisse principale** (ajout rapide, mise à jour en temps réel, vidage, validation ticket EAN).
3. **Priorité** :
   - En attente : **terminer d'abord la caisse principale Market**, puis intégrer ces évolutions sur la Borne Client (`Scan & Go`).
