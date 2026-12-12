import os
import subprocess

html_content = """<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="UTF-8">
<title>Étude Comparative : Full·Tek Market vs Full·Tek Pharmacie (Mauritanie)</title>
<style>
  @import url('https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@400;500;600&display=swap');

  :root {
    --navy: #0A2540;
    --navy-light: #133B63;
    --emerald: #059669;
    --emerald-bright: #10B981;
    --emerald-bg: #ECFDF5;
    --teal: #0D9488;
    --teal-bg: #F0FDFA;
    --blue: #2563EB;
    --blue-bg: #EFF6FF;
    --amber: #D97706;
    --amber-bg: #FFFBEB;
    --red: #DC2626;
    --red-bg: #FEF2F2;
    --purple: #7C3AED;
    --purple-bg: #F5F3FF;
    --slate-900: #0F172A;
    --slate-800: #1E293B;
    --slate-700: #334155;
    --slate-600: #475569;
    --slate-500: #64748B;
    --slate-300: #CBD5E1;
    --slate-200: #E2E8F0;
    --slate-100: #F1F5F9;
    --slate-50: #F8FAFC;
  }

  @page {
    size: A4 portrait;
    margin: 0mm;
  }

  * {
    box-sizing: border-box;
    -webkit-print-color-adjust: exact !important;
    print-color-adjust: exact !important;
  }

  body {
    margin: 0;
    padding: 0;
    font-family: 'Inter', 'Segoe UI', Arial, sans-serif;
    color: var(--slate-800);
    background: #FFFFFF;
    font-size: 9.4pt;
    line-height: 1.44;
  }

  .page {
    width: 210mm;
    height: 297mm;
    padding: 15mm 16mm 14mm 16mm;
    position: relative;
    page-break-after: always;
    overflow: hidden;
    display: flex;
    flex-direction: column;
  }
  .page:last-child { page-break-after: auto; }

  /* Cover Hero */
  .hero {
    background: linear-gradient(135deg, #071A2F 0%, #0A2540 55%, #065F46 100%);
    color: #FFFFFF;
    border-radius: 16px;
    padding: 24px 26px;
    margin-bottom: 16px;
    position: relative;
    overflow: hidden;
  }
  .hero::after {
    content: '';
    position: absolute;
    right: -40px;
    top: -40px;
    width: 190px;
    height: 190px;
    border-radius: 50%;
    background: radial-gradient(circle, rgba(16,185,129,0.28) 0%, transparent 70%);
  }
  .brand-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 14px;
  }
  .brand-pill {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    background: rgba(255,255,255,0.12);
    border: 1px solid rgba(255,255,255,0.22);
    padding: 5px 12px;
    border-radius: 999px;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 8.5pt;
    letter-spacing: 0.6px;
    text-transform: uppercase;
    color: #6EE7B7;
  }
  .meta-date {
    font-size: 8.5pt;
    color: #CBD5E1;
    font-weight: 600;
  }
  .hero h1 {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 20.5pt;
    font-weight: 800;
    margin: 0 0 8px 0;
    line-height: 1.18;
    letter-spacing: -0.4px;
  }
  .hero p {
    margin: 0;
    font-size: 9.8pt;
    color: #E2E8F0;
    max-width: 94%;
  }

  /* KPI Grid */
  .kpi-grid {
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 10px;
    margin-bottom: 14px;
  }
  .kpi-card {
    background: var(--slate-50);
    border: 1px solid var(--slate-200);
    border-radius: 12px;
    padding: 11px 12px;
    border-top: 3.5px solid var(--emerald);
  }
  .kpi-card.blue { border-top-color: var(--blue); }
  .kpi-card.amber { border-top-color: var(--amber); }
  .kpi-card.purple { border-top-color: var(--purple); }
  .kpi-val {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 16.5pt;
    font-weight: 800;
    color: var(--navy);
    line-height: 1.1;
  }
  .kpi-lbl {
    font-size: 7.8pt;
    font-weight: 700;
    color: var(--slate-600);
    text-transform: uppercase;
    letter-spacing: 0.3px;
    margin-top: 3px;
  }
  .kpi-sub {
    font-size: 7.5pt;
    color: var(--slate-500);
    margin-top: 3px;
  }

  /* Section Titles */
  .sec-header {
    display: flex;
    align-items: center;
    gap: 9px;
    margin: 8px 0 10px 0;
    padding-bottom: 6px;
    border-bottom: 2px solid var(--slate-200);
  }
  .sec-num {
    background: var(--navy);
    color: #FFFFFF;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 8.5pt;
    padding: 3px 8px;
    border-radius: 6px;
  }
  .sec-title {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 12.5pt;
    font-weight: 800;
    color: var(--navy);
    margin: 0;
  }

  /* Page Header (Inner pages) */
  .page-top {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-bottom: 8px;
    margin-bottom: 12px;
    border-bottom: 1.5px solid var(--slate-200);
  }
  .page-top-brand {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 9.5pt;
    color: var(--navy);
  }
  .page-top-brand span { color: var(--emerald); }
  .page-top-tag {
    font-size: 8pt;
    font-weight: 700;
    color: var(--slate-500);
    background: var(--slate-100);
    padding: 3px 9px;
    border-radius: 999px;
  }

  /* Boxes */
  .callout {
    background: var(--emerald-bg);
    border: 1px solid #A7F3D0;
    border-left: 4px solid var(--emerald);
    border-radius: 10px;
    padding: 11px 14px;
    margin-bottom: 12px;
  }
  .callout.amber {
    background: var(--amber-bg);
    border-color: #FDE68A;
    border-left-color: var(--amber);
  }
  .callout.blue {
    background: var(--blue-bg);
    border-color: #BFDBFE;
    border-left-color: var(--blue);
  }
  .callout.red {
    background: var(--red-bg);
    border-color: #FECACA;
    border-left-color: var(--red);
  }
  .callout-title {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 9.5pt;
    color: var(--navy);
    margin-bottom: 4px;
  }

  .two-col {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 12px;
    margin-bottom: 10px;
  }
  .card {
    background: #FFFFFF;
    border: 1px solid var(--slate-200);
    border-radius: 11px;
    padding: 11px 13px;
  }
  .card h3 {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 9.8pt;
    font-weight: 800;
    color: var(--navy);
    margin: 0 0 6px 0;
  }
  .card ul {
    margin: 0;
    padding-left: 16px;
  }
  .card li {
    margin-bottom: 4px;
    font-size: 8.7pt;
    color: var(--slate-700);
  }

  /* Tables */
  table {
    width: 100%;
    border-collapse: collapse;
    margin-bottom: 10px;
    font-size: 8.3pt;
  }
  th {
    background: var(--navy);
    color: #FFFFFF;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 700;
    text-align: left;
    padding: 7px 8px;
    font-size: 8pt;
    letter-spacing: 0.2px;
  }
  th:first-child { border-top-left-radius: 8px; }
  th:last-child { border-top-right-radius: 8px; }
  td {
    padding: 6.2px 8px;
    border-bottom: 1px solid var(--slate-200);
    vertical-align: top;
    color: var(--slate-700);
  }
  tr:nth-child(even) td { background: var(--slate-50); }
  td strong { color: var(--slate-900); }

  /* Badges */
  .badge {
    display: inline-block;
    padding: 2px 7px;
    border-radius: 999px;
    font-size: 7.3pt;
    font-weight: 800;
    white-space: nowrap;
  }
  .b-green { background: #D1FAE5; color: #065F46; }
  .b-blue { background: #DBEAFE; color: #1E40AF; }
  .b-amber { background: #FEF3C7; color: #92400E; }
  .b-red { background: #FEE2E2; color: #991B1B; }
  .b-purple { background: #EDE9FE; color: #5B21B6; }

  /* Visual Progress Bar */
  .bar-wrap {
    background: var(--slate-200);
    border-radius: 999px;
    height: 16px;
    overflow: hidden;
    display: flex;
    margin: 8px 0 6px 0;
  }
  .bar-reuse {
    width: 78%;
    background: linear-gradient(90deg, #059669, #10B981);
    color: #fff;
    font-size: 7.5pt;
    font-weight: 800;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .bar-new {
    width: 22%;
    background: linear-gradient(90deg, #2563EB, #7C3AED);
    color: #fff;
    font-size: 7.5pt;
    font-weight: 800;
    display: flex;
    align-items: center;
    justify-content: center;
  }

  /* Alert levels */
  .alert-grid {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 8px;
    margin-bottom: 10px;
  }
  .alert-card {
    border-radius: 10px;
    padding: 9px 11px;
    border: 1px solid var(--slate-200);
  }
  .alert-card.r { background: #FEF2F2; border-color: #FCA5A5; }
  .alert-card.o { background: #FFF7ED; border-color: #FDBA74; }
  .alert-card.y { background: #FEFCE8; border-color: #FDE047; }
  .alert-card.b { background: #EFF6FF; border-color: #93C5FD; }
  .alert-title {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 8.6pt;
    margin-bottom: 3px;
  }
  .alert-card.r .alert-title { color: #991B1B; }
  .alert-card.o .alert-title { color: #9A3412; }
  .alert-card.y .alert-title { color: #854D0E; }
  .alert-card.b .alert-title { color: #1E40AF; }
  .alert-card p { margin: 0; font-size: 8pt; color: var(--slate-700); }

  /* Sprint timeline */
  .sprint-grid {
    display: grid;
    grid-template-columns: repeat(2, 1fr);
    gap: 10px;
    margin-bottom: 10px;
  }
  .sprint-box {
    border: 1px solid var(--slate-200);
    border-radius: 11px;
    padding: 10px 12px;
    background: var(--slate-50);
  }
  .sprint-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 5px;
  }
  .sprint-name {
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 9.2pt;
    color: var(--navy);
  }
  .sprint-box ul { margin: 0; padding-left: 15px; }
  .sprint-box li { font-size: 8.2pt; margin-bottom: 3px; color: var(--slate-700); }

  .mono {
    font-family: 'JetBrains Mono', monospace;
    font-size: 7.8pt;
    background: var(--slate-100);
    padding: 1px 5px;
    border-radius: 4px;
    color: var(--navy);
  }

  /* Footer */
  .doc-footer {
    margin-top: auto;
    padding-top: 8px;
    border-top: 1px solid var(--slate-200);
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 7.6pt;
    color: var(--slate-500);
  }
  .page-pill {
    background: var(--navy);
    color: #FFFFFF;
    font-weight: 800;
    padding: 2px 9px;
    border-radius: 999px;
    font-size: 7.4pt;
  }
</style>
</head>
<body>

<!-- ═══════════════════════════════════════════════════════════════════════ -->
<!-- PAGE 1 : COUVERTURE & SYNTHÈSE EXÉCUTIVE                               -->
<!-- ═══════════════════════════════════════════════════════════════════════ -->
<div class="page">
  <div class="hero">
    <div class="brand-row">
      <div class="brand-pill">Full·Tek ERP · Étude Stratégique Produit</div>
      <div class="meta-date">Mauritanie &amp; Afrique de l'Ouest · Décembre 2026</div>
    </div>
    <h1>Market vs Pharmacie d'Officine :<br/>Analyse Comparative &amp; Plan d'Extension Full·Tek Pharma</h1>
    <p>Étude technique et métier complète identifiant les briques déjà opérationnelles dans <strong>Full·Tek Market</strong> et les modules pharmaceutiques spécifiques à développer pour lancer une solution officinale professionnelle (<strong>pharma.full-tek.com</strong>).</p>
  </div>

  <div class="kpi-grid">
    <div class="kpi-card">
      <div class="kpi-val">~78 %</div>
      <div class="kpi-lbl">Socle Déjà Prêt</div>
      <div class="kpi-sub">Caisse, FEFO/Lots, Multi-Unités, X/Z, Compta, RBAC, QR</div>
    </div>
    <div class="kpi-card blue">
      <div class="kpi-val">~22 %</div>
      <div class="kpi-lbl">Spécifique Pharma</div>
      <div class="kpi-sub">DCI, Interactions, Ordonnances, DataMatrix, CNAM</div>
    </div>
    <div class="kpi-card amber">
      <div class="kpi-val">3 – 4 sem.</div>
      <div class="kpi-lbl">Délai de Lancement</div>
      <div class="kpi-sub">4 sprints ciblés sur la même architecture Cloud/Offline</div>
    </div>
    <div class="kpi-card purple">
      <div class="kpi-val">100 %</div>
      <div class="kpi-lbl">Adapté Mauritanie</div>
      <div class="kpi-sub">DPM, CNAM, Bankily/Sedad/Masrivi, FR &amp; عربي</div>
    </div>
  </div>

  <div class="sec-header">
    <span class="sec-num">01</span>
    <h2 class="sec-title">Verdict Stratégique : Une Extension Naturelle à Très Fort Levier</h2>
  </div>

  <div class="callout">
    <div class="callout-title">✅ Confirmation de votre intuition métier</div>
    Sur le plan de la <strong>vente au comptoir</strong>, de la <strong>gestion des stocks par lots/dates d'expiration (FEFO)</strong>, du <strong>multi-conditionnement</strong>, des <strong>encaissements mixtes (Espèces + Bankily/Sedad/Masrivi/BIM-Bank)</strong>, des <strong>clôtures X/Z</strong> et de la <strong>comptabilité</strong>, une pharmacie partage près de <strong>78 % de son fonctionnement avec Full·Tek Market</strong>. Il ne s'agit pas de reconstruire un logiciel de zéro, mais d'ajouter une <strong>couche métier pharmaceutique (sécurité clinique + réglementation + tiers-payant)</strong> au-dessus de notre socle déjà éprouvé.
  </div>

  <div style="margin-bottom: 10px;">
    <div style="font-size:8.4pt;font-weight:700;color:var(--navy);">Répartition fonctionnelle estimée d'une solution Full·Tek Pharma :</div>
    <div class="bar-wrap">
      <div class="bar-reuse">78 % Socle Full·Tek Market existant (prêt)</div>
      <div class="bar-new">22 % Couche Pharma</div>
    </div>
  </div>

  <div class="two-col">
    <div class="card">
      <h3>🟢 Ce que Full·Tek Market couvre déjà à 100 %</h3>
      <ul>
        <li><strong>Caisse ultra-rapide</strong> : scan douchette code-barres, mode clavier F1–F12 + mode tactile, attente/rappel ticket.</li>
        <li><strong>Lots &amp; Dates de Péremption (FEFO)</strong> : <span class="mono">MarketStockLot</span>, alertes DLC 30/60/90 jours et déduction automatique du lot le plus proche d'expiration.</li>
        <li><strong>Multi-conditionnement</strong> : logique <span class="mono">Carton → Pack → Unité</span> directement transposable en <span class="mono">Boîte → Plaquette → Comprimé</span>.</li>
        <li><strong>Encaissements &amp; Multi-Règlements</strong> : Espèces + Portefeuilles mauritaniens, Écran Client arrière + QR officiel, contrôle anti-sous-paiement.</li>
        <li><strong>ERP Complet</strong> : Achats/Réceptions (BR), PMP, Inventaire, Casse, Journal des ventes, Clôtures X/Z, Comptabilité, RBAC granulaires.</li>
      </ul>
    </div>
    <div class="card">
      <h3>🔵 Les 5 vraies différences propres à la Pharmacie</h3>
      <ul>
        <li><strong>1. Fiche Médicament &amp; DCI</strong> : principe actif (molécule), dosage, forme galénique, classe ATC et <strong>substitution générique en 1 clic</strong>.</li>
        <li><strong>2. Moteur d'Interactions Médicamenteuses</strong> : alerte automatique si deux médicaments incompatibles ou redondants (même DCI) sont scannés sur le même ticket.</li>
        <li><strong>3. Blocage Strict Périmés &amp; GS1 DataMatrix</strong> : interdiction absolue de vendre un lot expiré + lecture 2D (CIP13 + Lot + Exp en 1 bip) + rappels de lots.</li>
        <li><strong>4. Ordonnances, Listes I/II &amp; Stupéfiants</strong> : registre légal (médecin, patient, renouvellement) exigé par les inspections sanitaires (DPM).</li>
        <li><strong>5. Tiers-Payant (CNAM / Assurances / Sociétés)</strong> : partage automatique Part Assurance vs Part Patient + bordereaux mensuels.</li>
      </ul>
    </div>
  </div>

  <div class="callout blue" style="margin-bottom:0;">
    <div class="callout-title">💡 Opportunité Marché en Mauritanie</div>
    Les pharmacies d'officine à Nouakchott, Nouadhibou et à l'intérieur du pays ont un besoin critique d'un outil <strong>simple, bilingue FR/عربي, fonctionnant hors-ligne</strong>, intégrant les portefeuilles locaux et la gestion des péremptions / interactions. En capitalisant sur <strong>Full·Tek Market</strong>, Full·Tek peut commercialiser <strong>Full·Tek Pharma</strong> en moins d'un mois avec un abonnement SaaS à forte valeur ajoutée.
  </div>

  <div class="doc-footer">
    <span>Full·Tek ERP &mdash; Étude Comparative Market vs Pharmacie (Document Stratégique)</span>
    <span class="page-pill">Page 01 / 05</span>
  </div>
</div>

<!-- ═══════════════════════════════════════════════════════════════════════ -->
<!-- PAGE 2 : MATRICE COMPARATIVE EXHAUSTIVE                                -->
<!-- ═══════════════════════════════════════════════════════════════════════ -->
<div class="page">
  <div class="page-top">
    <div class="page-top-brand">Full·<span>Tek</span> ERP · Étude Produit</div>
    <div class="page-top-tag">Matrice Comparative : Market vs Pharmacie</div>
  </div>

  <div class="sec-header">
    <span class="sec-num">02</span>
    <h2 class="sec-title">Matrice Comparative Détaillée (14 Domaines Fonctionnels)</h2>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width:20%;">Domaine</th>
        <th style="width:29%;">Full·Tek Market (Actuel)</th>
        <th style="width:35%;">Full·Tek Pharmacie (Cible Officine)</th>
        <th style="width:16%;">Statut / Effort</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td><strong>1. Caisse &amp; Scan</strong></td>
        <td>EAN-13, Mode Clavier F1–F12, Tactile, Attente/Rappel, Multi-Règlement.</td>
        <td>Identique + support douchette 2D <strong>GS1 DataMatrix</strong> (CIP13 + Lot + Date Exp en 1 scan).</td>
        <td><span class="badge b-green">90 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Parseur GS1 léger</span></td>
      </tr>
      <tr>
        <td><strong>2. Fiche Produit / Médicament</strong></td>
        <td>Nom FR/AR, Rayon/Famille, Marque, Prix détail/gros, TVA.</td>
        <td>+ <strong>DCI (Molécule)</strong>, Dosage (ex. 500mg), Forme (Cp, Sirop, Inj.), Classe ATC, Laboratoire, Liste (Libre/I/II/Stup.), Prix Public Officiel.</td>
        <td><span class="badge b-blue">Extension</span><br/><span style="font-size:7pt;color:#64748B;">~10 champs</span></td>
      </tr>
      <tr>
        <td><strong>3. Génériques &amp; Substitutions</strong></td>
        <td>Non applicable en supermarché.</td>
        <td>Bouton <strong>« Équivalents / Génériques »</strong> affichant les médicaments en stock de même DCI + dosage + forme si rupture ou choix prix.</td>
        <td><span class="badge b-purple">Spécifique</span><br/><span style="font-size:7pt;color:#64748B;">Requête DCI</span></td>
      </tr>
      <tr>
        <td><strong>4. Interactions &amp; Double Emploi</strong></td>
        <td>Non applicable.</td>
        <td>Contrôle temps réel sur le ticket : alerte <strong>Rouge / Orange / Jaune</strong> si 2 médicaments incompatibles ou même DCI en doublon.</td>
        <td><span class="badge b-purple">Spécifique</span><br/><span style="font-size:7pt;color:#64748B;">Moteur règles DCI</span></td>
      </tr>
      <tr>
        <td><strong>5. Lots &amp; Dates d'Expiration</strong></td>
        <td>Déjà implémenté : lots, alertes DLC, déduction FEFO automatique.</td>
        <td>Même moteur FEFO + <strong>blocage strict à la vente si lot périmé</strong> + fonction <strong>Rappel de lot</strong> (blocage sanitaire instantané).</td>
        <td><span class="badge b-green">85 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Verrou périmé</span></td>
      </tr>
      <tr>
        <td><strong>6. Vente au Détail / Déconditionnement</strong></td>
        <td>Multi-colisage : Carton (12/24) → Pack (6) → Unité (1).</td>
        <td>Même logique : <strong>Boîte → Plaquette → Comprimé</strong> avec calcul prix proportionnel et déduction exacte du stock.</td>
        <td><span class="badge b-green">95 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Renommage UI</span></td>
      </tr>
      <tr>
        <td><strong>7. Ordonnances &amp; Stupéfiants</strong></td>
        <td>Non applicable.</td>
        <td>Saisie rapide Ordonnance (Patient, Médecin, Date, Renouvellement) + <strong>Ordonnancier numérique</strong> obligatoire pour Listes I/II &amp; Stupéfiants.</td>
        <td><span class="badge b-purple">Spécifique</span><br/><span style="font-size:7pt;color:#64748B;">Registre légal</span></td>
      </tr>
      <tr>
        <td><strong>8. Tiers-Payant &amp; Assurances</strong></td>
        <td>Comptes Clients (411) &amp; Karni (crédit simple).</td>
        <td><strong>CNAM Mauritanie, CNASS, Assurances privées, Conventions Sociétés</strong> : split auto Part Assurance (ex. 80 %) / Part Patient (20 %) + bordereaux mensuels.</td>
        <td><span class="badge b-purple">Spécifique</span><br/><span style="font-size:7pt;color:#64748B;">Module clé</span></td>
      </tr>
      <tr>
        <td><strong>9. Achats &amp; Grossistes</strong></td>
        <td>Réceptions BR, Fournisseurs (401), PMP, Réassort Min/Max.</td>
        <td>Identique (grossistes locaux CAMEC, répartiteurs privés) + saisie obligatoire N° Lot &amp; Date Exp à chaque réception.</td>
        <td><span class="badge b-green">95 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Déjà en place</span></td>
      </tr>
      <tr>
        <td><strong>10. Encaissements &amp; Écran Client</strong></td>
        <td>Espèces, Bankily, Sedad, Masrivi, BIM-Bank, Mixte, Écran Client QR, Anti-sous-paiement.</td>
        <td><strong>100 % identique</strong> (avec affichage clair Part Patient à payer sur l'Écran Client lors d'un tiers-payant).</td>
        <td><span class="badge b-green">100 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Zéro modif.</span></td>
      </tr>
      <tr>
        <td><strong>11. Clôtures X/Z &amp; Comptabilité</strong></td>
        <td>X/Z ventilé par mode de paiement, Journal ventes, TVA, Charges, Grand Livre.</td>
        <td>Identique + gestion exonération TVA sur médicaments essentiels vs TVA 16 % sur parapharmacie / cosmétique.</td>
        <td><span class="badge b-green">95 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Taux TVA 0%/16%</span></td>
      </tr>
      <tr>
        <td><strong>12. Parapharmacie &amp; Cosmétique</strong></td>
        <td>Articles classiques EAN-13, promotions 2+1 / -X%.</td>
        <td><strong>100 % identique</strong> (une officine réalise 20–35 % de son CA en parapharmacie, laits infantiles, hygiène).</td>
        <td><span class="badge b-green">100 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">Atout majeur</span></td>
      </tr>
      <tr>
        <td><strong>13. Droits d'Accès (RBAC)</strong></td>
        <td>Profils granulaires (Admin, Superviseur, Caissier) + Badges/PIN.</td>
        <td>Même moteur RBAC avec profils pré-configurés : <strong>Pharmacien Titulaire</strong>, <strong>Pharmacien Assistant</strong>, <strong>Préparateur / Vendeur</strong>, <strong>Caissier</strong>.</td>
        <td><span class="badge b-green">95 % Prêt</span><br/><span style="font-size:7pt;color:#64748B;">4 presets RBAC</span></td>
      </tr>
      <tr>
        <td><strong>14. Étiquettes &amp; Inventaire</strong></td>
        <td>Étiquettes prix, Inventaire au scan, Casse/Pertes.</td>
        <td>Identique + étiquettes posologie (ex. <em>« 1 cp matin &amp; soir · 5 jours »</em>) et registre de destruction des périmés.</td>
        <td><span class="badge b-blue">Extension</span><br/><span style="font-size:7pt;color:#64748B;">Modèle ticket</span></td>
      </tr>
    </tbody>
  </table>

  <div class="doc-footer">
    <span>Full·Tek ERP &mdash; Étude Comparative Market vs Pharmacie (Matrice Fonctionnelle)</span>
    <span class="page-pill">Page 02 / 05</span>
  </div>
</div>

<!-- ═══════════════════════════════════════════════════════════════════════ -->
<!-- PAGE 3 : ZOOM MÉTIER #1 & #2 — FICHE DCI & MOTEUR D'INTERACTIONS       -->
<!-- ═══════════════════════════════════════════════════════════════════════ -->
<div class="page">
  <div class="page-top">
    <div class="page-top-brand">Full·<span>Tek</span> ERP · Étude Produit</div>
    <div class="page-top-tag">Cœur Pharmaceutique : Fiche Médicament &amp; Interactions</div>
  </div>

  <div class="sec-header">
    <span class="sec-num">03</span>
    <h2 class="sec-title">Fiche Technique Médicament (DCI) &amp; Substitution Générique</h2>
  </div>

  <p style="margin:0 0 8px 0;">Contrairement à un produit de supermarché identifié uniquement par sa marque commerciale, un médicament est défini par sa <strong>composition moléculaire (DCI — Dénomination Commune Internationale)</strong>. C'est cette fiche enrichie qui débloque automatiquement la substitution générique et la sécurité clinique au comptoir.</p>

  <div class="two-col">
    <div class="card">
      <h3>🧬 Champs de la Fiche Médicament Full·Tek Pharma</h3>
      <ul>
        <li><strong>Nom commercial</strong> : ex. <em>Augmentin 1g</em>, <em>Doliprane 500mg</em>.</li>
        <li><strong>DCI / Principe(s) actif(s)</strong> : ex. <span class="mono">AMOXICILLINE + ACIDE CLAVULANIQUE</span>, <span class="mono">PARACETAMOL</span> (multi-molécules supportées).</li>
        <li><strong>Dosage &amp; Forme galénique</strong> : <em>1g / 125mg</em> · <em>Comprimé pelliculé, Sirop, Sachet, Injectable, Pommade</em>.</li>
        <li><strong>Classe thérapeutique (ATC)</strong> : ex. <em>Antibiotique Bêta-lactamine</em>, <em>AINS</em>, <em>Anticoagulant</em>, <em>Antihypertenseur</em>.</li>
        <li><strong>Statut réglementaire</strong> : <span class="badge b-green">Libre / OTC</span> · <span class="badge b-amber">Liste I / II (Ordonnance)</span> · <span class="badge b-red">Stupéfiant</span>.</li>
        <li><strong>Conditionnement</strong> : Boîte de 16 cp (2 plaquettes × 8 cp) · Autoriser vente à la plaquette (Oui/Non).</li>
        <li><strong>Tarification &amp; CNAM</strong> : Prix Public Officiel (PPO), Taux remboursement CNAM (0 %, 70 %, 80 %, 100 %), TVA (0 % médicament / 16 % para).</li>
      </ul>
    </div>
    <div class="card">
      <h3>🔄 Substitution Générique Intelligente (Gain de CA)</h3>
      <ul>
        <li><strong>Problème terrain fréquent</strong> : le patient demande <em>Augmentin 1g</em> mais le stock est à 0 (ou le prix est trop élevé pour son budget).</li>
        <li><strong>Réponse instantanée en caisse</strong> : un bouton <strong>« Équivalents (DCI) »</strong> liste immédiatement tous les produits en stock partageant la <strong>même DCI + même dosage + même forme</strong> (ex. <em>Amoksiklav 1g</em>, <em>Clamoxyl/Clavulanate 1g</em>) avec leur prix et leur stock exact.</li>
        <li><strong>Impact business</strong> : évite les ventes perdues par rupture sur une marque spécifique et accélère le conseil du préparateur.</li>
        <li><strong>Recherche multi-critères</strong> : le vendeur peut taper soit le nom commercial, soit la molécule (ex. taper <em>« paracetamol »</em> affiche tous les dosages &amp; marques disponibles).</li>
      </ul>
    </div>
  </div>

  <div class="sec-header" style="margin-top:10px;">
    <span class="sec-num">04</span>
    <h2 class="sec-title">Moteur d'Interactions Médicamenteuses sur le Même Ticket</h2>
  </div>

  <p style="margin:0 0 8px 0;">Point essentiel que vous avez souligné : <strong>empêcher la délivrance simultanée sur un même ticket de deux médicaments dangereux ou redondants pour un patient</strong>. Dès qu'un 2ᵉ médicament est scanné, le moteur compare instantanément les <strong>DCI</strong> et <strong>Classes ATC</strong> de toutes les lignes du panier (en moins de 5 ms, <strong>100 % hors-ligne</strong>).</p>

  <div class="alert-grid">
    <div class="alert-card r">
      <div class="alert-title">🔴 NIVEAU 1 — Contre-Indication Absolue (Blocage)</div>
      <p><strong>Exemples :</strong> AINS (<em>Ibuprofène, Diclofénac</em>) + Anticoagulant AVK (<em>Warfarine</em>) = risque hémorragique majeur ; Macrolide (<em>Clarithromycine</em>) + Statine (<em>Simvastatine</em>) = toxicité musculaire.<br/><strong>Action POS :</strong> Blocage de l'encaissement. Dérogation possible uniquement par badge/PIN du <strong>Pharmacien Titulaire</strong> avec motif tracé.</p>
    </div>
    <div class="alert-card o">
      <div class="alert-title">🟠 NIVEAU 2 — Double Emploi / Surdosage (Même DCI)</div>
      <p><strong>Exemples :</strong> <em>Doliprane 1g</em> + <em>Fervex</em> ou <em>Efferalgan</em> (contiennent tous du <strong>Paracétamol</strong> → risque toxique hépatique) ; deux AINS différents sur le même ticket.<br/><strong>Action POS :</strong> Alerte visuelle forte demandant confirmation explicite (ex. <em>« 2 patients différents ? »</em>) avant validation.</p>
    </div>
    <div class="alert-card y">
      <div class="alert-title">🟡 NIVEAU 3 — Association Déconseillée / Précaution</div>
      <p><strong>Exemples :</strong> Antibiotique <em>Fluoroquinolone</em> + Pansement gastrique / Fer / Calcium (diminue l'absorption de l'antibiotique).<br/><strong>Action POS :</strong> Bandeau d'alerte + message conseil imprimable : <em>« Espacer les prises de 2 heures minimum »</em>.</p>
    </div>
    <div class="alert-card b">
      <div class="alert-title">🔵 NIVEAU 4 — Alerte Terrain &amp; Posologie</div>
      <p><strong>Exemples :</strong> Médicament déconseillé chez la femme enceinte (ex. AINS au 3ᵉ trimestre, certains antibiotiques) ou dosage adulte vs pédiatrique.<br/><strong>Action POS :</strong> Badge discret sur la ligne du panier pour rappeler le conseil officinal au comptoir.</p>
    </div>
  </div>

  <div class="callout amber" style="margin-bottom:0;">
    <div class="callout-title">⚙️ Comment alimenter la base d'interactions sans coût d'abonnement lourd ?</div>
    Full·Tek Pharma peut embarquer nativement une <strong>base locale optimisée des ~350–500 interactions cliniques majeures</strong> (référentiel public ANSM / OMS basé sur les couples DCI &amp; Classes ATC) — <strong>0 MRU de frais mensuels, 100 % offline, mise à jour Cloud automatique</strong>. En option pour les grandes officines, une passerelle API vers une base clinique tierce (Vidal / Thériaque) pourra être branchée ultérieurement.
  </div>

  <div class="doc-footer">
    <span>Full·Tek ERP &mdash; Fiche Médicament (DCI) &amp; Moteur d'Interactions Cliniques</span>
    <span class="page-pill">Page 03 / 05</span>
  </div>
</div>

<!-- ═══════════════════════════════════════════════════════════════════════ -->
<!-- PAGE 4 : PÉREMPTIONS, ORDONNANCES & TIERS-PAYANT CNAM                  -->
<!-- ═══════════════════════════════════════════════════════════════════════ -->
<div class="page">
  <div class="page-top">
    <div class="page-top-brand">Full·<span>Tek</span> ERP · Étude Produit</div>
    <div class="page-top-tag">Traçabilité Lots, Réglementation DPM &amp; Tiers-Payant CNAM</div>
  </div>

  <div class="sec-header">
    <span class="sec-num">05</span>
    <h2 class="sec-title">Traçabilité Lots, Péremptions (FEFO) &amp; Scan GS1 DataMatrix</h2>
  </div>

  <div class="two-col">
    <div class="card">
      <h3>📦 Ce qui existe déjà dans Market</h3>
      <ul>
        <li>Table <span class="mono">MarketStockLot</span> avec numéro de lot, date de péremption et quantité restante.</li>
        <li>Déduction automatique <strong>FEFO</strong> (<em>First Expired, First Out</em>) à chaque vente.</li>
        <li>Tableau d'alertes des produits périmés et proches de la péremption (30 / 60 / 90 jours).</li>
      </ul>
    </div>
    <div class="card">
      <h3>🛡️ Les 3 renforcements indispensables en Pharmacie</h3>
      <ul>
        <li><strong>Blocage strict de vente périmée</strong> : impossible de valider un ticket si le lot scanné a une date d'expiration dépassée.</li>
        <li><strong>Décodeur GS1 DataMatrix (2D)</strong> : les boîtes de médicaments modernes portent un carré 2D contenant <span class="mono">(01) CIP13 + (17) Date Exp + (10) N° Lot</span> → 1 seul bip remplit tout !</li>
        <li><strong>Rappel de lot (Pharmacovigilance)</strong> : 1 clic pour bloquer un N° de lot rappelé par le Ministère/laboratoire sur toutes les caisses.</li>
      </ul>
    </div>
  </div>

  <div class="sec-header">
    <span class="sec-num">06</span>
    <h2 class="sec-title">Ordonnances, Listes I/II &amp; Registre Stupéfiants (DPM Mauritanie)</h2>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width:22%;">Catégorie</th>
        <th style="width:38%;">Exigence Réglementaire Officine</th>
        <th style="width:40%;">Comportement dans Full·Tek Pharma</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td><span class="badge b-green">Libre / OTC &amp; Para</span></td>
        <td>Vente directe sans ordonnance (parapharmacie, vitamines, OTC).</td>
        <td>Encaissement direct identique à Market (1 scan → encaisser).</td>
      </tr>
      <tr>
        <td><span class="badge b-amber">Liste I &amp; Liste II</span></td>
        <td>Délivrance sur ordonnance médicale (antibiotiques, chroniques…).</td>
        <td>Pop-up rapide optionnelle/obligatoire : Nom Patient, Médecin prescripteur, Date ordonnance, Photo/Scan ordonnance, suivi des renouvellements.</td>
      </tr>
      <tr>
        <td><span class="badge b-red">Stupéfiants / Psychotropes</span></td>
        <td>Traçabilité stricte contrôlée par les inspecteurs DPM (registre coté et paraphé).</td>
        <td>Saisie <strong>obligatoire</strong> : Identité Patient (NNI/CIN), Médecin, Quantité délivrée, Validation PIN Pharmacien + Export PDF du <strong>Registre des Stupéfiants</strong>.</td>
      </tr>
    </tbody>
  </table>

  <div class="sec-header">
    <span class="sec-num">07</span>
    <h2 class="sec-title">Tiers-Payant, CNAM Mauritanie &amp; Conventions Assurances</h2>
  </div>

  <p style="margin:0 0 8px 0;">En Mauritanie, une part importante du chiffre d'affaires des officines provient de la <strong>CNAM</strong>, de la <strong>CNASS</strong>, des <strong>assurances privées</strong> et des <strong>conventions d'entreprises</strong> (banques, mines, télécoms). La gestion du tiers-payant est donc un levier commercial décisif.</p>

  <div class="two-col">
    <div class="card">
      <h3>💳 Mécanisme Automatique au Comptoir</h3>
      <ul>
        <li>Sélection de l'organisme tiers-payant (ex. <strong>CNAM 80 %</strong>, <strong>Assurance X 90 %</strong>, <strong>Société Y 100 %</strong>) + saisie N° Assuré / Matricule.</li>
        <li>Calcul instantané sur le ticket :
          <br/>• <strong>Total Ordonnance</strong> : 1 000 MRU
          <br/>• <strong>Part Assurance (Tiers-Payant 80 %)</strong> : 800 MRU → basculé en créance organisme (Compte 411 Assurance).
          <br/>• <strong>Part Patient (Ticket Modérateur 20 %)</strong> : 200 MRU → encaissé en Espèces / Bankily / Sedad (affiché sur l'Écran Client).</li>
        <li>Gestion des <strong>produits non remboursables</strong> (parapharmacie = 100 % Part Patient automatiquement).</li>
      </ul>
    </div>
    <div class="card">
      <h3>📑 Facturation &amp; Bordereaux de Remboursement</h3>
      <ul>
        <li>Génération en 1 clic du <strong>Bordereau Récapitulatif Mensuel</strong> par organisme (CNAM, Assurances, Sociétés) en PDF &amp; Excel.</li>
        <li>Détail par dossier : Date, N° Ticket, N° Assuré, Nom Patient, Montant Brut, Part Patient, <strong>Net à Rembourser</strong>.</li>
        <li>Suivi des <strong>règlements reçus des assurances</strong> (virement/chèque) et des impayés / rejets partiels directement dans la trésorerie ERP.</li>
      </ul>
    </div>
  </div>

  <div class="doc-footer">
    <span>Full·Tek ERP &mdash; Traçabilité Lots, Ordonnancier DPM &amp; Tiers-Payant CNAM</span>
    <span class="page-pill">Page 04 / 05</span>
  </div>
</div>

<!-- ═══════════════════════════════════════════════════════════════════════ -->
<!-- PAGE 5 : ARCHITECTURE, ROADMAP & CONCLUSION STRATÉGIQUE                -->
<!-- ═══════════════════════════════════════════════════════════════════════ -->
<div class="page">
  <div class="page-top">
    <div class="page-top-brand">Full·<span>Tek</span> ERP · Étude Produit</div>
    <div class="page-top-tag">Architecture, Plan d'Exécution &amp; Recommandations</div>
  </div>

  <div class="sec-header">
    <span class="sec-num">08</span>
    <h2 class="sec-title">Architecture Technique : Un Seul Codebase, 3 Verticaux SaaS</h2>
  </div>

  <div class="callout blue">
    <div class="callout-title">🏗️ Stratégie Multi-Verticale Full·Tek (Zéro Duplication d'Infrastructure)</div>
    Tout comme <span class="mono">app.full-tek.com</span> (Resto) et <span class="mono">market.full-tek.com</span> (Market) partagent la même plateforme Flutter Web/Windows + Cloudflare Pages + Backend Cloud API + Print Bridge, <strong>Full·Tek Pharma</strong> sera déployé sur son domaine dédié <span class="mono">pharma.full-tek.com</span> en réutilisant directement les briques socles (Auth, RBAC, Encaissement, Multi-Règlement, Écran Client QR, X/Z, Comptabilité, Sync Offline) et en activant le module <span class="mono">PharmaStore</span> + <span class="mono">PharmaPosView</span>.
  </div>

  <div class="sec-header">
    <span class="sec-num">09</span>
    <h2 class="sec-title">Roadmap de Développement Pragmatique (4 Sprints · 3 à 4 Semaines)</h2>
  </div>

  <div class="sprint-grid">
    <div class="sprint-box">
      <div class="sprint-head">
        <span class="sprint-name">Sprint 1 — Catalogue DCI &amp; Sécurité Lots</span>
        <span class="badge b-green">Semaine 1</span>
      </div>
      <ul>
        <li>Extension Fiche Produit : <strong>DCI, Dosage, Forme, Classe ATC, Liste I/II/Stup., PPO, Taux CNAM</strong>.</li>
        <li>Bouton <strong>« Équivalents Génériques »</strong> (même DCI + dosage + forme en stock).</li>
        <li><strong>Blocage strict vente lot périmé</strong> + Rappel de lot.</li>
        <li>Décodeur <strong>GS1 DataMatrix 2D</strong> (CIP13 + Lot + Date Exp).</li>
      </ul>
    </div>
    <div class="sprint-box">
      <div class="sprint-head">
        <span class="sprint-name">Sprint 2 — Moteur d'Interactions Cliniques</span>
        <span class="badge b-blue">Semaine 2</span>
      </div>
      <ul>
        <li>Base embarquée hors-ligne (~400 couples DCI/ATC à risque).</li>
        <li>Détection temps réel sur le ticket : <strong>Contre-indication Rouge</strong>, <strong>Double emploi même DCI</strong>, <strong>Précaution Orange/Jaune</strong>.</li>
        <li>Dérogation sécurisée par PIN/Badge Pharmacien + journal d'audit.</li>
        <li>Impression optionnelle de l'étiquette <strong>Posologie</strong>.</li>
      </ul>
    </div>
    <div class="sprint-box">
      <div class="sprint-head">
        <span class="sprint-name">Sprint 3 — Ordonnances &amp; Déconditionnement</span>
        <span class="badge b-amber">Semaine 3</span>
      </div>
      <ul>
        <li>Vente <strong>Boîte / Plaquette / Comprimé</strong> adaptée du multi-colisage Market.</li>
        <li>Module <strong>Ordonnances</strong> (Patient, Médecin, N° Ordonnance, Renouvellement).</li>
        <li><strong>Ordonnancier numérique &amp; Registre Stupéfiants</strong> (Export PDF inspection DPM).</li>
        <li>Presets RBAC : Titulaire, Assistant, Préparateur, Caissier.</li>
      </ul>
    </div>
    <div class="sprint-box">
      <div class="sprint-head">
        <span class="sprint-name">Sprint 4 — Tiers-Payant CNAM &amp; Lancement</span>
        <span class="badge b-purple">Semaine 4</span>
      </div>
      <ul>
        <li>Gestion organismes <strong>CNAM, CNASS, Assurances &amp; Sociétés</strong>.</li>
        <li>Split automatique <strong>Part Assurance / Part Patient</strong> au comptoir + Écran Client.</li>
        <li>Génération <strong>Bordereaux mensuels PDF/Excel</strong> &amp; suivi encaissements assurances.</li>
        <li>Déploiement <span class="mono">pharma.full-tek.com</span> + tests officine pilote.</li>
      </ul>
    </div>
  </div>

  <div class="sec-header">
    <span class="sec-num">10</span>
    <h2 class="sec-title">Synthèse Business &amp; Recommandation</h2>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width:26%;">Critère</th>
        <th style="width:37%;">Full·Tek Market (Supérette / Supermarché)</th>
        <th style="width:37%;">Full·Tek Pharma (Officine / Pharmacie)</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td><strong>Effort additionnel</strong></td>
        <td>Déjà finalisé et déployé sur <span class="mono">market.full-tek.com</span>.</td>
        <td><strong>Faible (~22 % d'ajouts ciblés)</strong> grâce à la réutilisation du socle Market.</td>
      </tr>
      <tr>
        <td><strong>Facteur différenciant clé</strong></td>
        <td>Vitesse de passage caisse, Balances PLU, Multi-colisage, Borne Scan &amp; Go.</td>
        <td><strong>Sécurité interactions DCI</strong>, <strong>Génériques 1-clic</strong>, <strong>Zéro périmé vendu</strong>, <strong>Tiers-Payant CNAM</strong>.</td>
      </tr>
      <tr>
        <td><strong>Potentiel SaaS Mauritanie</strong></td>
        <td>Très fort volume (supérettes, alimentations générales, grossistes).</td>
        <td><strong>Très forte fidélisation &amp; ARPU élevé</strong> (officines prêtes à investir pour fiabilité &amp; conformité).</td>
      </tr>
    </tbody>
  </table>

  <div class="callout" style="margin-bottom:0;">
    <div class="callout-title">🎯 Recommandation Immédiate</div>
    1. <strong>Finaliser les derniers tests terrain de Full·Tek Market</strong> (déjà opérationnel à >95 %).<br/>
    2. <strong>Démarrer Full·Tek Pharma dès validation Market</strong> en suivant les 4 Sprints ci-dessus : avec une seule équipe et la même infrastructure Cloudflare/API, vous débloquez un <strong>3ᵉ marché vertical ultra-rentable</strong> en moins d'un mois.
  </div>

  <div class="doc-footer">
    <span>CONFIDENTIEL &mdash; Full·Tek ERP · Étude Comparative Market vs Pharmacie (Mauritanie)</span>
    <span class="page-pill">Page 05 / 05</span>
  </div>
</div>

</body>
</html>
"""

output_dir = r"d:\_Documents\Bureau\caissamrr\docs"
os.makedirs(output_dir, exist_ok=True)
html_path = os.path.join(output_dir, "ETUDE_COMPARATIVE_MARKET_VS_PHARMACIE_FULLTEK.html")
pdf_path = os.path.join(output_dir, "ETUDE_COMPARATIVE_MARKET_VS_PHARMACIE_FULLTEK.pdf")

with open(html_path, "w", encoding="utf-8") as f:
    f.write(html_content)

print(f"HTML written to: {html_path}")

chrome_path = r"C:\Program Files\Google\Chrome\Application\chrome.exe"
edge_path = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
browser = chrome_path if os.path.exists(chrome_path) else edge_path

cmd = [
    browser,
    "--headless=new",
    "--disable-gpu",
    "--no-pdf-header-footer",
    "--print-to-pdf-no-header",
    f"--print-to-pdf={pdf_path}",
    html_path,
]

subprocess.run(cmd, check=True)
print(f"PDF successfully generated at: {pdf_path} ({os.path.getsize(pdf_path)} bytes)")
