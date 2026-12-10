/// Complete FR / AR / EN localization helper for the Full·Tek Hotel PMS / ERP suite.
class HotelI18n {
  final String lang;
  const HotelI18n(this.lang);

  bool get isAr => lang == 'ar';
  bool get isEn => lang == 'en';
  bool get isFr => !isAr && !isEn;

  /// Inline trilingual selector: `h.tr('Français', 'العربية', 'English')`.
  String tr(String fr, String ar, String en) {
    if (isAr) return ar;
    if (isEn) return en;
    return fr;
  }

  // --- Sidebar Group Labels ---
  String get grpOps => tr('OPÉRATIONS HÔTEL', 'عمليات الفندق', 'HOTEL OPERATIONS');
  String get grpServices => tr('SERVICES HÔTELIERS', 'خدمات الفندق', 'HOTEL SERVICES');
  String get grpFinance => tr('FINANCE & COMPTA USALI', 'المالية والمحاسبة', 'FINANCE & USALI');

  // --- Sidebar Items ---
  String get navDashboard => tr('Tableau de Bord', 'لوحة القيادة', 'Dashboard');
  String get navRack => tr('Rack / Planning', 'جدول الغرف', 'Tape Chart / Rack');
  String get navFrontDesk => tr('Réception & Séjours', 'الاستقبال والإقامة', 'Front Desk');
  String get navFolios => tr('Folios & Check-Out', 'الفواتير والمغادرة', 'Folios & Check-Out');
  String get navHousekeeping => tr('Gouvernance', 'التدبير المنزلي', 'Housekeeping');
  String get navCrm => tr('CRM Clients & Corporate', 'العملاء والشركات', 'CRM & Corporate');
  String get navNightAudit => tr('Night Audit USALI', 'الإغلاق الليلي', 'Night Audit USALI');
  String get navDirectPortal => tr('Booking Direct & QR', 'الحجز المباشر و QR', 'Direct Booking & QR');
  String get navChannelManager => tr('Channel Manager OTA', 'ربط منصات الحجز', 'Channel Manager OTA');
  String get navRoomService => tr('Room Service & Extras', 'خدمة الغرف', 'Room Service & Extras');
  String get navSpa => tr('Spa, Piscine & Gym', 'السبا والمسبح', 'Spa, Pool & Gym');
  String get navConcierge => tr('Conciergerie & Vols', 'الكونسيرج والرحلات', 'Concierge & Flights');
  String get navMice => tr('MICE & Fiches BEO', 'القاعات والفعاليات', 'MICE & BEO Sheets');
  String get navValet => tr('Parking & Valet Hôtel', 'الموقف وخدمة الصف', 'Hotel Parking & Valet');
  String get navRevenue => tr('Tarifs, Yield & Devises', 'الأسعار والعملات', 'Rates, Yield & FX');
  String get navIntelligence => tr('Pilotage, Groupe & RFID', 'الذكاء والمجموعة و RFID', 'Intelligence, Group & RFID');
  String get navFinance => tr('Finance Hôtel & USALI', 'مالية الفندق USALI', 'Hotel Finance & USALI');
  String get navCityLedger => tr('Créances & Arrhes', 'ذمم الشركات والعربون', 'City Ledger & Deposits');

  // --- Header Meta (title, subtitle) ---
  (String, String) headerMeta(String section) {
    switch (section) {
      case 'rack':
        return (
          tr('Rack & Planning des Chambres', 'مخطط وحجوزات الغرف', 'Room Rack & Tape Chart'),
          tr(
            'Calendrier interactif 7 / 14 / 30 jours · cliquez sur une case pour réserver ou ouvrir un folio',
            'تقويم تفاعلي 7 / 14 / 30 يوماً · انقر على أي خانة للحجز أو فتح الفاتورة',
            'Interactive 7 / 14 / 30-day calendar · click any cell to book or open a folio',
          ),
        );
      case 'front_desk':
        return (
          tr('Réception · Arrivées, Séjournants & Départs', 'الاستقبال · الوصول والمقيمون والمغادرة', 'Front Desk · Arrivals, In-House & Departures'),
          tr(
            'Check-In Express, Fiche Individuelle de Police & gestion quotidienne Front-Desk',
            'تسجيل الدخول السريع، استمارة الشرطة وإدارة الاستقبال اليومية',
            'Express Check-In, Official Police Form & daily Front-Desk operations',
          ),
        );
      case 'folios':
        return (
          tr('Folios Chambres, Division A/B & Check-Out', 'فواتير الغرف والتقسيم والمغادرة', 'Room Folios, Split A/B/C & Check-Out'),
          tr(
            'Notes de chambre, Folio A / B / C, Factures A4 PDF & WhatsApp',
            'فواتير الغرف (أ / ب / ج)، فواتير PDF A4 وإرسال عبر واتساب',
            'Guest folios (A/B/C), routing rules, A4 PDF invoices & WhatsApp',
          ),
        );
      case 'housekeeping':
        return (
          tr('Gouvernance (Housekeeping) & Maintenance', 'التدبير المنزلي والصيانة (OOO/OOS)', 'Housekeeping Pro & Maintenance'),
          tr(
            'Feuilles d\'étages, DND, Minibar chambre, Maintenance OOO & Objets Trouvés',
            'جداول الطوابق، عدم الإزعاج، الميني بار، الصيانة والمفقودات',
            'Task sheets, DND, Room Minibar, Maintenance OOO & Lost & Found',
          ),
        );
      case 'crm_clients':
        return (
          tr('CRM Clients 360°, Corporate (B2B) & WhatsApp', 'إدارة العملاء 360° والشركات وواتساب', 'Guest CRM 360°, Corporate (B2B) & WhatsApp'),
          tr(
            'Fiches clients VIP / Blacklist, contrats Ambassades/ONG, Balance âgée & Parcours WhatsApp',
            'ملفات كبار الشخصيات، القائمة السوداء، عقود السفارات والمنظمات ورسائل واتساب',
            'VIP / Blacklist profiles, Embassy/NGO contracts, Aging Balance & WhatsApp Journey',
          ),
        );
      case 'night_audit':
        return (
          tr('Night Audit & KPIs Direction (USALI)', 'الإغلاق الليلي ومؤشرات الأداء USALI', 'Night Audit & Executive KPIs (USALI)'),
          tr(
            'Clôture guidée 5 étapes · TO, ADR, RevPAR, TRevPAR, Main Courante & Audit Trail',
            'إغلاق ليلي في 5 خطوات · نسبة الإشغال، ADR، RevPAR وسجل التدقيق',
            '5-step guided closing · Occupancy, ADR, RevPAR, TRevPAR & Audit Trail',
          ),
        );
      case 'direct_portal':
        return (
          tr('Moteur de Réservation Direct (0 %) & Portail Client QR', 'محرك الحجز المباشر (0%) وبوابة النزيل QR', 'Direct Booking Engine (0%) & QR Guest Portal'),
          tr(
            'Lien réservation en ligne sans commission, Chevalets QR Chambres & Boîte de réception',
            'رابط حجز مباشر بدون عمولة، بطاقات QR للغرف وصندوق طلبات النزلاء',
            'Zero-commission direct booking link, printable Room QR cards & Guest Inbox',
          ),
        );
      case 'channel_manager':
        return (
          tr('Channel Manager OTA · Booking.com, Expedia & Airbnb', 'مدير القنوات · Booking.com و Expedia و Airbnb', 'OTA Channel Manager · Booking.com, Expedia & Airbnb'),
          tr(
            'Synchronisation iCal 2-voies (.ics), Push ARI temps réel, parité tarifaire & anti-overbooking',
            'مزامنة iCal ثنائية الاتجاه، تحديث فوري للأسعار والتوافر ومنع الحجز المزدوج',
            '2-way iCal (.ics) sync, real-time ARI push, rate parity & anti-overbooking',
          ),
        );
      case 'room_service':
        return (
          tr('Room Service, Minibar, Pressing & Extras', 'خدمة الغرف والميني بار والغسيل', 'Room Service, Minibar & Laundry'),
          tr(
            'Sélectionnez une chambre occupée et postez directement sur son Folio',
            'اختر غرفة مشغولة وأضف الطلب مباشرة إلى فاتورة الغرفة',
            'Select an occupied room and post charges directly to its Folio',
          ),
        );
      case 'spa_wellness':
        return (
          tr('Spa, Piscine & Bien-Être', 'السبا والمسبح واللياقة', 'Spa, Pool & Wellness'),
          tr(
            'Planning cabines, Hammam, Day-Pass visiteurs, Gym & report 1-clic sur Folio chambre',
            'حجز غرف المساج والحمام المغربي وتذاكر المسبح والترحيل لفاتورة الغرفة',
            'Cabin scheduling, Hammam, visitor Day-Pass, Gym & 1-click Room Charge',
          ),
        );
      case 'concierge':
        return (
          tr('Conciergerie, Transferts Aéroport & Excursions', 'الكونسيرج وتوصيل المطار والرحلات', 'Concierge, Airport Transfers & Excursions'),
          tr(
            'Suivi des vols, Pancarte Accueil A4, chauffeurs, locations véhicules & commissions hôtel',
            'متابعة الرحلات الجوية، لافتة الاستقبال A4، السائقين وعمولات الفندق',
            'Flight tracking, A4 Welcome Sign, drivers, car rentals & hotel commissions',
          ),
        );
      case 'mice':
        return (
          tr('Salles de Conférence, Banquets & BEO (MICE Pro)', 'قاعات المؤتمرات والحفلات وأوامر التشغيل BEO', 'Conferences, Banquets & BEO (MICE Pro)'),
          tr(
            'Calendrier visuel des salles 7j, fiches BEO Cuisine / Salle / Technique en PDF A4 & WhatsApp',
            'تقويم القاعات 7 أيام وبطاقات التشغيل BEO للمطبخ والقاعة والتقنية PDF A4',
            '7-day hall calendar, printable A4 BEO sheets (Kitchen / Hall / AV Tech) & WhatsApp',
          ),
        );
      case 'valet_parking':
        return (
          tr('Parking Hôtel & Service Valet', 'موقف الفندق وخدمة صف السيارات', 'Hotel Parking & Valet Service'),
          tr(
            'Résidents hôtel (inclus), report sur Folio Chambre, ou visiteurs externes',
            'نزلاء الفندق (مجاني)، ترحيل على فاتورة الغرفة أو الزوار الخارجيين',
            'Hotel guests (complimentary), room folio posting, or external visitors',
          ),
        );
      case 'pos_resto_full':
        return (
          tr('Caisse Restaurant Complet (POS)', 'نقطة بيع المطعم الكاملة', 'Full Restaurant POS Register'),
          tr(
            'Mode restaurant complet relié aux chambres via Note de Chambre',
            'وضع المطعم الكامل المرتبط بالغرف عبر فاتورة الغرفة',
            'Full restaurant POS linked to hotel rooms via Room Charge',
          ),
        );
      case 'revenue_rms':
        return (
          tr('Tarification Dynamique (Yield / RMS) & Devises', 'التسعير الديناميكي والمواسم والعملات', 'Dynamic Pricing (Yield / RMS) & Currencies'),
          tr(
            'Saisons, Restrictions (MinLOS / Stop-Sell), Promos, MRU/EUR/USD & Taxe de Séjour',
            'المواسم، قيود الإقامة، رموز الخصم، أسعار الصرف وضريبة الإقامة',
            'Seasons, MinLOS / Stop-Sell, Promo Codes, MRU/EUR/USD & City Tax',
          ),
        );
      case 'intelligence_hub':
        return (
          tr('Pilotage Intelligent, Multi-Hôtels & Serrures RFID', 'القيادة الذكية، الفنادق المتعددة وأقفال RFID', 'Intelligence Hub, Multi-Hotel & RFID Locks'),
          tr(
            'Smart Pricing, Audit Anti-Fraude, Concierge WhatsApp 24/7, Multi-Hôtels & RFID',
            'التسعير الذكي، مكافحة الاحتيال، كونسيرج واتساب 24/7، إدارة المجموعة و RFID',
            'Smart Pricing, Anti-Fraud Audit, 24/7 WhatsApp Concierge, Multi-Hotel & RFID',
          ),
        );
      case 'hotel_finance':
        return (
          tr('Finance Hôtel & Comptabilité Analytique (USALI)', 'مالية الفندق والمحاسبة التحليلية USALI', 'Hotel Finance & USALI Accounting'),
          tr(
            'Compte de résultat par département, Trésorerie 19 portefeuilles & Exports PDF A4',
            'قائمة الدخل حسب الأقسام، الخزينة (19 محفظة) وتقارير PDF A4',
            'Departmental P&L (USALI), 19-wallet Treasury & A4 PDF reports',
          ),
        );
      case 'city_ledger':
        return (
          tr('Créances Sociétés (4112) & Arrhes Clients (4191)', 'ذمم الشركات (4112) وعربون النزلاء (4191)', 'City Ledger (4112) & Guest Deposits (4191)'),
          tr(
            'Suivi des comptes Corporate, Ambassades, ONG et avances de réservations',
            'متابعة حسابات الشركات والسفارات والمنظمات والدفعات المقدمة',
            'Corporate accounts, Embassies, NGOs and reservation advance deposits',
          ),
        );
      default:
        return (
          tr('Tableau de Bord Direction Hôtel', 'لوحة قيادة إدارة الفندق', 'Hotel Executive Dashboard'),
          tr(
            'Vue temps réel · Occupation, Arrivées, Départs, Folios, Gouvernance & Chiffre d\'Affaires',
            'نظرة فورية · الإشغال، الوصول، المغادرة، الفواتير، التدبير المنزلي والإيرادات',
            'Real-time overview · Occupancy, Arrivals, Departures, Folios, Housekeeping & Revenue',
          ),
        );
    }
  }
}
