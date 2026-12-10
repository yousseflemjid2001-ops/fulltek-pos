# Full·Tek Hotel — Audit Complet vs Leaders Mondiaux & Feuille de Route Pas à Pas

> **Objectif :** Transformer **Full·Tek Hotel** (`https://hotel.full-tek.com`) en un **PMS + ERP + POS Hôtelier de classe mondiale**, au niveau fonctionnel de **Oracle OPERA Cloud, Mews, Cloudbeds, RoomRaccoon, Clock PMS+ et Apaleo**, tout en conservant nos **avantages uniques** : **Offline-First 24/7**, **POS Resto/Room Service/Parking natif**, **Wallets locaux (Bankily, Masrvi, Sedad…)**, **WhatsApp natif**, **FR/AR RTL** et **Comptabilité USALI intégrée**.

---

## 1. Tableau Comparatif : Où en est Full·Tek Hotel aujourd'hui ?

| # | Pilier Métier Hôtelier | Leaders Mondiaux (OPERA / Mews / Cloudbeds) | Prévu dans notre PDF Étude | État Actuel Full·Tek Hotel | Niveau |
|---|------------------------|----------------------------------------------|----------------------------|----------------------------|--------|
| 1 | **Rack / Tape Chart & Réservations** | Drag & Drop, Groupes/Blocs, Day-Use, Upgrades, No-Show | Oui (Phase 1 & 3) | **FAIT** : Rack Drag & Drop + Filtres + Dispo/%Occ + Groupes/Blocs/Master Folio + Day-Use + Upgrades + No-Show | 🟢 **95 %** |
| 2 | **Front-Office, Police & Cautions** | Scan Passeport OCR, Fiche de Police export, Cautions séparées, Signature tablette | Oui (Phase 2) | **FAIT** : Scan Passeport + Décodeur OCR MRZ ICAO 9303, Fiche & Registre Police PDF/Excel/WhatsApp, Signature Tactile, Cautions séparées & Reçu PDF, Walk-In Express | 🟢 **95 %** |
| 3 | **Folio, Split Folio & Room Charge POS** | Multi-Folios (A/B/C), Master Folio Groupe, Routage auto, Transferts, Avoirs | Oui (Phase 1 & 2) | **FAIT** : Multi-Folios A/B/C + Payeurs, Routage Auto par catégorie, Fractionnement ligne (50/50 / MRU), Transfert inter-chambres, Avoirs officiels & No-Post/Plafond | 🟢 **98 %** |
| 4 | **Housekeeping, Maintenance & Objets Trouvés** | App mobile étages, Départ vs Recouche, DND, Tickets OOO/OOS avec photo, Lost & Found | Oui (Phase 2) | Tableau statuts (Propre/Sale/En cours/Inspecter/OOO) sans tâches, maintenance ni Lost & Found | 🔴 **25 %** |
| 5 | **CRM Client 360° & Corporate B2B** | Historique séjours, VIP/Blacklist, Préférences, Contrats Entreprises, Balance âgée | Oui (Phase 2 & 4) | Aucun répertoire Clients Hôtel 360° ni fiches Corporate/Ambassades dédiées | 🔴 **10 %** |
| 6 | **Services Hôteliers (Room Service, MICE, Valet, Spa)** | Room Service, Minibar déstocké, MICE + BEO, Valet, Spa/Piscine, Conciergerie | Oui (Phase 2 & 3) | Room Service/Extras, MICE basique + PDF/WhatsApp, Parking/Valet Hôtel | 🟡 **55 %** |
| 7 | **Yield Management, Saisons & Multi-Devises** | Saisons, MinLOS, Stop-Sell, Prix dynamique par occupation, MRU/EUR/USD, Taxe séjour | Oui (Phase 2 & 3) | Tarif fixe + Week-end + Taxe fixe simple ; pas de saisons, yield ni multi-devises | 🔴 **20 %** |
| 8 | **Night Audit, Compta USALI & Anti-Fraude** | Night Audit 5 étapes, Main Courante, USALI complet, Budget, Commissions OTA, Audit Trail | Oui (Phase 2) | Night Audit 1-clic simple + P&L USALI basique + vue City Ledger/Arrhes | 🟡 **50 %** |
| 9 | **Parcours Client WhatsApp & Portail QR** | Pré-Check-In mobile, Upsell pré-arrivée, QR Room Service/Concierge, Avis post-séjour | Oui (Phase 2 & 3) | Envoi Facture PDF & Flash Report WhatsApp ; pas de portail QR ni scénarios auto | 🔴 **20 %** |
| 10 | **Moteur de Réservation Direct (0 % com.)** | Site réservation public, dispo temps réel, paiement acompte en ligne | Oui (Phase 3) | Non implémenté | 🔴 **0 %** |
| 11 | **Channel Manager (Booking, Expedia, Airbnb)** | Synchro bi-directionnelle iCal + API (Dispos, Prix, Restrictions, VCC) | Oui (Phase 3) | Non implémenté | 🔴 **0 %** |
| 12 | **IA Hôtelière, Multi-Hôtels & Hardware (Serrures)** | Concierge IA WhatsApp, Yield IA, Audit Anti-Fraude IA, Multi-propriétés, Serrures RFID | Oui (Phase 4) | Non implémenté | 🔴 **0 %** |

> **Score global actuel : ~28 % d'un PMS Entreprise mondial** — Le socle (Architecture, Branding Luxe, Liaison POS ↔ Folio, Cloud Sync) est **solide et propre**, ce qui permet maintenant d'empiler chaque module métier **pas à pas sans rien casser**.

---

## 2. Feuille de Route Pas à Pas (10 Sprints Ordonnés par Valeur Métier)

Chaque sprint est autonome, testable et déployable immédiatement sur `https://hotel.full-tek.com`.

---

### SPRINT 1 — Front-Office Pro, Fiche de Police Réglementaire & Cautions *(Priorité #1)*
*Indispensable dès le Jour 1 pour exploiter un vrai hôtel en Mauritanie, au Maroc ou en Afrique de l'Ouest.*

- [x] **1.1 Fiche de Police & Registre Officiel (Sûreté / Gendarmerie)**
  - Champs réglementaires complets au Check-In : Date & lieu de naissance, Profession, Pays de provenance, Destination, Type de pièce (Passeport / CNI / NNI), Numéro, Date & lieu de délivrance, Véhicule (immatriculation).
  - Capture photo / upload de la pièce d'identité + **décodeur OCR MRZ ICAO 9303** + **signature digitale tactile** du client sur tablette/écran.
  - Génération de la **Fiche de Police Individuelle PDF A4** + **Registre Journalier de Police (PDF A4, Excel CSV & WhatsApp PDF)** prêt à transmettre aux autorités.
- [x] **1.2 Gestion dédiée des Cautions (Dépôts de Garantie)**
  - Encaissement de caution séparé du Folio (`Espèces`, `Bankily`, `Masrvi`, `Pré-autorisation Carte`).
  - Statut de caution (`Bloquée` → `Restituée au Check-Out` ou `Retenue partiellement/totalement` pour dégât/minibar) avec **Reçu de Caution PDF A4**.
- [ ] **1.3 Cycle Front-Office Complet (< 30 secondes)**
  - **Walk-In Express (1 clic)** : client sans réservation → chambre propre proposée automatiquement → Check-In immédiat.
  - **Day-Use (Usage Journée)** : arrivée et départ le même jour (tarif journée sans bloquer la nuitée).
  - **Early Check-In & Late Check-Out** : boutons rapides avec frais automatiques configurables sur le Folio.
  - **Surclassement (Upgrade)** : gratuit (geste commercial tracé) ou payant (calcul auto du supplément).
  - **Gestion No-Show & Annulations** : politiques d'annulation (gratuite, 1 nuitée facturée, acompte conservé) + motif obligatoire.
- [ ] **1.4 Finition Branding Onglet Navigateur**
  - Corriger le `<title>` statique dans `web/index.html` afin que l'onglet sur `hotel.full-tek.com` affiche immédiatement **`Full·Tek Hotel — PMS Cloud & ERP`** (et jamais *Full·Tek Resto*).

---

### SPRINT 2 — Rack / Tape Chart Interactif Avancé, Groupes & Split Folio Pro
*Le poste de pilotage quotidien de la réception (niveau Mews / Cloudbeds).*

- [x] **2.1 Rack / Tape Chart Interactif (Drag & Drop)**
  - Vues commutables **7 / 14 / 30 jours** + sélecteur de date de départ + bouton « Aujourd'hui ».
  - **Glisser-Déposer (Drag & Drop)** d'une réservation vers une autre chambre (contrôle auto de disponibilité et catégorie) et actions rapides **+1 / -1 nuit**.
  - Filtres rapides : par étage, catégorie, statut de propreté, recherche instantanée par nom/code/téléphone/groupe.
  - Indicateur quotidien en tête de colonne : **Chambres restantes à vendre** et **% Occupation prévu** jour par jour.
- [x] **2.2 Réservations de Groupes, Délégations & Tour-Opérateurs**
  - Création d'un **Bloc Groupe** (ex. Délégation Ministère / ONG : multi-chambres).
  - **Date limite de confirmation (Cutoff Date)** avec bouton relâchement des options non confirmées.
  - **Rooming List** : saisie rapide des noms d'occupants chambre par chambre.
  - **Master Folio Groupe** : consolidation 1-clic de toutes les nuitées du groupe sur une seule facture A4/B2B, tout en gardant les extras personnels sur chaque chambre.
- [x] **2.3 Split Folio Pro, Routage & Avoirs**
  - Création des sous-folios (**Folio A, B, C**) avec payeur distinct par folio.
  - **Transfert de lignes inter-chambres** (ex. le père en Ch. 201 paie le restaurant de ses enfants en Ch. 202).
  - **Fractionnement d'une ligne** (diviser un montant en 2 ou en % entre deux folios).
  - **Avoir / Note de Crédit & Correction Folio** avec motif obligatoire (jamais de suppression silencieuse : conformité comptable).

---

### SPRINT 3 — Gouvernance (Housekeeping Pro), Maintenance (GMAO) & Objets Trouvés
*Zéro friction entre la Réception, les Étages et l'Équipe Technique.*

- [ ] **3.1 Module Gouvernance (Housekeeping) Orienté Terrain**
  - **Feuilles de Travail (Task Sheets)** : assigner des chambres par femme de chambre / étage avec charge en points/minutes.
  - Distinction automatique **Départ (Checkout — nettoyage complet)** vs **Recouche (Stayover — rafraîchissement)** vs **Chambre VIP / Arrivée imminente** (tri par priorité automatique).
  - Statut **DND (Ne Pas Déranger)** et **Refus de ménage** horodaté.
  - **Saisie Minibar depuis la chambre** : la gouvernante coche les boissons consommées → **déstockage auto** du stock hôtel + **facturation instantanée sur le Folio** !
  - Vue dédiée **Mobile / Tablette** simplifiée pour les femmes de chambre (gros boutons tactiles FR/AR).
- [ ] **3.2 Module Maintenance & Engineering (Tickets OOO / OOS)**
  - Création de ticket panne avec **photo**, catégorie (Clim, Plomberie, Électricité, TV/Wi-Fi, Serrure), priorité (`Critique` / `Haute` / `Normale`), technicien assigné.
  - Choix **OOO (Out of Order — retirée de la vente & exclue du calcul RevPAR)** ou **OOS (Out of Service — blocage temporaire court)** avec dates de début/fin.
  - Historique technique complet par chambre + alerte à la réception dès que le technicien clôture le ticket.
- [ ] **3.3 Registre Objets Trouvés (Lost & Found)**
  - Enregistrement rapide : photo de l'objet, N° chambre, date, employé découvreur, liaison automatique au dernier client ayant occupé la chambre.
  - Workflow : `Trouvé` → `Client contacté (WhatsApp 1 clic)` → `Restitué (signature)` / `Archivé`.
- [ ] **3.4 Suivi Linge & Produits d'Accueil**
  - Liaison avec le stock Back-Office : comptage draps/serviettes envoyés en blanchisserie et consommation automatique des kits d'accueil (savons, bouteilles d'eau, chaussons) par nettoyage.

---

### SPRINT 4 — CRM Hôtel 360°, Comptes Corporate (B2B) & Parcours Client WhatsApp
*Fidéliser les clients, sécuriser les créances B2B et automatiser la relation client.*

- [ ] **4.1 Répertoire & Fiche Client 360° (Guest CRM)**
  - Base clients hôtel dédiée (créée automatiquement à chaque réservation) avec : nombre de séjours, nuitées cumulées, CA total (Hébergement + Resto + Extras), séjour moyen.
  - **Préférences mémorisées** (étage calme, lit king, allergie, journal, oreiller) affichées automatiquement à la réception à chaque nouvelle arrivée.
  - **Tags & Alertes** : `VIP ★★★`, `Client Fidèle`, `Ambassade`, et **`Blacklist / Alerte Impayé`** (bandeau rouge bloquant/avertissant lors d'une nouvelle réservation).
  - Fusion de doublons (Match & Merge).
- [ ] **4.2 Comptes Corporate, Ambassades, ONG & Agences (City Ledger Pro)**
  - Fiche Société avec : **Tarif contractuel négocié**, **Plafond de crédit autorisé**, délai de paiement (`15j / 30j / 60j`), contact facturation, N° NIF/RC.
  - **Exonération de TVA** (Ambassades / ONG / Diplomates) avec case dédiée et mention légale automatique sur les factures PDF A4.
  - **Balance Âgée City Ledger (`0-30j` / `30-60j` / `+60j`)** + **Relevé de compte mensuel groupé (PDF/Excel)** + **Relance impayés WhatsApp 1 clic**.
- [ ] **4.3 Parcours Client WhatsApp Automatisé (Guest Journey)**
  - Modèles prêts à envoyer en 1 clic (FR / AR / EN) depuis la fiche réservation :
    1. **Confirmation de réservation** (résumé séjour + lien Google Maps de l'hôtel + PDF confirmation).
    2. **Pré-arrivée J-1 + Upselling** (demande heure d'arrivée + proposition Transfert Aéroport / Surclassement Suite / Dîner).
    3. **Message de Bienvenue au Check-In** (code Wi-Fi, horaires petit-déjeuner, lien QR Room Service).
    4. **Post-Check-Out** (Facture PDF A4 + lien avis Google / TripAdvisor).

---

### SPRINT 5 — Tarification Dynamique (Yield / RMS), Taxes & Multi-Devises (MRU / EUR / USD)
*Maximiser le RevPAR et facturer sans friction les clients internationaux.*

- [ ] **5.1 Calendrier Tarifaire, Saisons & Restrictions**
  - Création de **Saisons** (Haute Saison, Basse Saison, Ramadan, Congrès/Événements) avec tarifs différenciés par catégorie de chambre et par jour de la semaine.
  - **Restrictions de vente** : `MinLOS` (séjour minimum ex. 2 nuits), `MaxLOS`, `CTA` (fermé à l'arrivée), `CTD` (fermé au départ), `Stop-Sell` (fermeture catégorie sur une date).
  - **Codes Promo & Packages** (ex. `VIP15`, *Pack Business Nuit + Dîner + Transfert*, *3 nuits payées = 4e offerte*).
- [ ] **5.2 Règles de Yield Management Automatique**
  - Règles conditionnelles basées sur le **Taux d'Occupation** : ex. si TO ≥ 70 % → `+10 %`, si TO ≥ 85 % → `+20 %`, si Last-Minute J-0 et TO < 40 % → `-15 %`.
  - Simulation immédiate de l'impact sur le tarif proposé à la réception.
- [ ] **5.3 Moteur Multi-Devises Complet (MRU / EUR / USD / MAD / XOF)**
  - Table des taux de change du jour (modifiable par la direction avec historique).
  - Émission de **Devis & Factures A4 en EUR ou USD** (très demandé par les ONG, ambassades et voyageurs européens) avec équivalent légal en MRU.
  - Encaissement multi-devises à la réception (ex. client paie 200 EUR en espèces + reste en MRU) avec **conversion comptable automatique** et suivi des **écarts de change**.
- [ ] **5.4 Taxe de Séjour & Fiscalité Multi-Taux**
  - Configuration fine : montant fixe par adulte/nuitée ou % du tarif, exonération enfants/diplomates, isolation sur ligne comptable séparée (`Taxe de Séjour` + `TVA 16 %` + `TPT`).
  - **État mensuel / trimestriel de la Taxe de Séjour** (PDF/Excel) prêt pour déclaration municipale.

---

### SPRINT 6 — Night Audit Professionnel, Main Courante & Comptabilité USALI Complète
*Contrôle financier total de niveau chaîne internationale et anti-fraude.*

- [ ] **6.1 Assistant Night Audit Guidé en 5 Étapes**
  - **Étape 1 :** Contrôle des Arrivées du jour non venues (marquer `No-Show`, reporter ou annuler).
  - **Étape 2 :** Contrôle des Départs du jour non clôturés (prolonger d'une nuit ou forcer Check-Out).
  - **Étape 3 :** Réconciliation des caisses (Réception + Restaurant + Parking + Room Charges POS) par shift et par portefeuille.
  - **Étape 4 :** Posting automatique des nuitées + taxes de séjour + contrôle de l'équilibre **Guest Ledger (`4111`)**, **City Ledger (`4112`)** et **Arrhes (`4191`)**.
  - **Étape 5 :** Clôture & verrouillage de la **Business Date** → génération de la **Main Courante Hôtelière (PDF A4 & Excel)** + **Flash Report Direction WhatsApp** (TO %, ADR, RevPAR, TRevPAR, GOPPAR, comparaison J-1 / N-1).
- [ ] **6.2 Reporting Stratégique & Prévisionnel (Pick-Up & Forecast)**
  - **Pick-Up Report** : combien de réservations ont été prises aujourd'hui / cette semaine pour les 30 prochains jours.
  - **Forecast 30 / 60 / 90 jours** : projection du CA Hébergement et du Taux d'Occupation à venir.
  - **Budget Mensuel vs Réalisé** par département USALI (`706`, `701`, `708`, Charges énergie/paie/linge).
  - **Suivi des Commissions OTAs & Agences** (Booking 15 %, Expedia 18 %, Agences 10 %) avec rapprochement net banque.
- [ ] **6.3 Journal d'Audit (Audit Trail) & Sécurité Anti-Fraude**
  - Traçabilité immuable (Qui / Quand / Avant → Après / Raison) sur toute action sensible : modification de tarif, remise manuelle, annulation/avoir folio, ouverture de chambre, transfert de ligne, déverrouillage caisse.
  - Gestion fine des **Rôles Hôteliers** : `Directeur Général`, `Chef de Réception`, `Réceptionniste`, `Night Auditor`, `Gouvernante`, `Femme de Chambre`, `Technicien Maintenance`, `Comptable`.

---

### SPRINT 7 — Moteur de Réservation Direct (0 % Commission) & Portail Client QR
*Vendre sans payer 15-20 % de commission aux OTAs et digitaliser l'expérience client.*

- [ ] **7.1 Booking Engine Direct (`book.full-tek.com/<hotel>`)**
  - Page web responsive luxe aux couleurs de l'hôtel (FR / AR / EN).
  - Recherche en temps réel sur les disponibilités du Rack PMS (dates, adultes, enfants, code promo).
  - Galerie photos HD des catégories de chambres, équipements, choix du plan tarifaire (RO/BB/HB), ajout d'extras (transfert aéroport, lit bébé).
  - Paiement d'acompte (Bankily / Masrvi / Carte) ou garantie → **injection instantanée dans le Rack PMS** + confirmation WhatsApp auto.
- [ ] **7.2 Portail Client Sans App (QR Code en Chambre)**
  - Le client scanne le QR Code de sa chambre 204 :
    - **Pré-Check-In en ligne** avant l'arrivée (upload passeport + signature).
    - **Commande Room Service / Minibar** directe vers la cuisine & le Folio.
    - **Demandes Conciergerie & Housekeeping** (serviettes supplémentaires, oreiller, ménage maintenant, signaler une panne clim) → crée instantanément une tâche dans le PMS !
    - **Consultation de sa note (Folio) en temps réel** + demande de Check-Out Express.

---

### SPRINT 8 — Channel Manager (Synchronisation Booking.com, Expedia, Airbnb, Agoda)
*Éliminer définitivement les surbookings (Overbookings) et centraliser tous les canaux.*

- [ ] **8.1 Niveau 1 : Synchronisation iCal Bidirectionnelle (Rapide & Gratuite)**
  - Export d'un flux `.ics` par chambre/catégorie vers Airbnb, Booking.com, Vrbo.
  - Import automatique périodique des réservations externes dans le Rack PMS.
- [ ] **8.2 Niveau 2 : Channel Manager API Temps Réel (Type Channex / OTA Gateway)**
  - Mapping des catégories de chambres et plans tarifaires entre Full·Tek Hotel et Booking.com / Expedia / Agoda.
  - Push instantané en temps réel : **Disponibilités + Tarifs + Restrictions (MinLOS / Stop-Sell)**.
  - Pull instantané des réservations OTA avec **source du canal**, **commission calculée automatiquement** et gestion des **Cartes Virtuelles (VCC)**.

---

### SPRINT 9 — Spa / Piscine / Activités, Conciergerie & MICE (Banquets) Pro
*Maximiser le TRevPAR (revenu total par chambre disponible).*

- [ ] **9.1 Module Spa, Piscine & Bien-Être**
  - Planning horaire des cabines/praticiens (massages, hammam, accès piscine visiteurs externes, abonnements gym).
  - Encaissement direct ou **Report sur Chambre (Room Charge)** en 1 clic.
- [ ] **9.2 Conciergerie & Transferts Aéroport**
  - Registre des transferts (N° de vol, heure atterrissage, chauffeur/prestataire assigné, pancarte client, statut `Planifié` / `En route` / `Terminé`).
  - Réservation d'excursions / location véhicules avec suivi automatique de la **commission hôtel**.
- [ ] **9.3 MICE Pro (Conférences & Banquets)**
  - Calendrier visuel des salles de conférence (occupation matin / après-midi / soirée).
  - **BEO (Banquet Event Order)** : fiche opérationnelle PDF imprimable pour la Cuisine (pauses café, déjeuners), la Salle (disposition en U / Théâtre / Banquet) et la Technique (vidéoprojecteur, micros).

---

### SPRINT 10 — Full·Tek Hotel AI, Multi-Propriétés & Hardware (Serrures RFID)
*Passer au niveau des plus grands groupes hôteliers internationaux.*

- [ ] **10.1 Full·Tek Hotel AI**
  - **Concierge WhatsApp IA 24/7 (FR/AR/EN)** : répond aux questions clients, vérifie les disponibilités réelles du PMS, envoie photos & prix, et crée des pré-réservations ou tickets housekeeping.
  - **Smart Pricing (Yield IA)** : analyse quotidienne du Pick-Up, de l'occupation et des saisons pour proposer des recommandations tarifaires en 1 clic.
  - **Audit Anti-Fraude IA** : scan nocturne automatique détectant les anomalies (chambre occupée sans nuitée, remises abusives, annulations tardives, écarts minibar).
- [ ] **10.2 Architecture Multi-Hôtels (Chaînes & Groupes)**
  - Tableau de bord consolidé pour un propriétaire possédant 2, 5 ou 20 hôtels (comparatif TO, ADR, RevPAR, CA consolidé).
  - Partage des profils Clients VIP / Blacklist et comptes Corporate entre tous les hôtels du groupe.
- [ ] **10.3 Écosystème Hardware & IoT**
  - Interface **Serrures Connectées RFID / Mobile Key** (TTLock, Salto, Assa Abloy) : encodage automatique de la carte chambre aux dates exactes du séjour + désactivation au Check-Out.
  - **Scanner Passeport / CNI OCR** (caméra tablette/PC ou scanner dédié) pour remplissage automatique de la Fiche de Police en 2 secondes.

---

## 3. Comment nous allons travailler Pas à Pas

1. Nous avançons **Sprint par Sprint** dans l'ordre (`Sprint 1` → `Sprint 2` → `Sprint 3` → ...), ou dans l'ordre prioritaire que vous choisissez.
2. Pour chaque Sprint :
   - Conception & modèles de données (`hotel_models.dart`, `hotel_store.dart`, API `api.full-tek.com`),
   - Interface 100 % luxe **Full·Tek Hotel** (Or/Marine, fluide, tactile, FR/AR),
   - Tests automatisés (`flutter test`) + Build Web + Déploiement en direct sur `https://hotel.full-tek.com`,
   - Cases `[x]` cochées dans ce fichier au fur et à mesure.

> **Prochaine étape recommandée :** Démarrer le **Sprint 1 (Fiche de Police officielle PDF/Excel + Cautions séparées + Check-In Express / Walk-In / Day-Use / Upgrade / No-Show + Titre navigateur)** dès que vous dites **« Go Sprint 1 »** (ou le numéro du Sprint de votre choix).
