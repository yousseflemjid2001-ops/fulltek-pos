import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/hotel_models.dart';

class HotelMrzResult {
  final String guestName;
  final String idNumber;
  final String nationality;
  final String birthDate;
  final String idDocType;

  const HotelMrzResult({
    required this.guestName,
    required this.idNumber,
    required this.nationality,
    required this.birthDate,
    this.idDocType = 'PASSEPORT',
  });
}

class HotelSignaturePadController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];

  List<List<Offset>> get strokes => _strokes;
  bool get isEmpty => _strokes.isEmpty;

  void startStroke(Offset pt) {
    _strokes.add([pt]);
    notifyListeners();
  }

  void appendPoint(Offset pt) {
    if (_strokes.isEmpty) {
      _strokes.add([pt]);
    } else {
      _strokes.last.add(pt);
    }
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  Future<String?> exportPngDataUrl({
    double width = 460,
    double height = 150,
  }) async {
    if (_strokes.isEmpty) return null;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width, height),
        Paint()..color = const Color(0xFFFFFFFF),
      );
      final paint = Paint()
        ..color = const Color(0xFF0F172A)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      for (final stroke in _strokes) {
        if (stroke.length == 1) {
          canvas.drawCircle(stroke.first, 1.5, paint);
        } else {
          final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
          for (int i = 1; i < stroke.length; i++) {
            path.lineTo(stroke[i].dx, stroke[i].dy);
          }
          canvas.drawPath(path, paint);
        }
      }
      final picture = recorder.endRecording();
      final img = await picture.toImage(width.round(), height.round());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      final b64 = base64Encode(byteData.buffer.asUint8List());
      return 'data:image/png;base64,$b64';
    } catch (_) {
      return null;
    }
  }
}

class HotelSignaturePad extends StatelessWidget {
  final HotelSignaturePadController controller;
  final double height;
  final String existingDataUrl;

  const HotelSignaturePad({
    super.key,
    required this.controller,
    this.height = 140,
    this.existingDataUrl = '',
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        Uint8List? existingBytes;
        if (controller.isEmpty && existingDataUrl.contains('base64,')) {
          try {
            existingBytes = base64Decode(existingDataUrl.split('base64,').last);
          } catch (_) {}
        }
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (existingBytes != null)
                Positioned.fill(
                  child: Image.memory(existingBytes, fit: BoxFit.contain),
                ),
              Positioned.fill(
                child: GestureDetector(
                  onPanStart: (d) => controller.startStroke(d.localPosition),
                  onPanUpdate: (d) => controller.appendPoint(d.localPosition),
                  child: CustomPaint(
                    painter: _SignaturePainter(controller.strokes),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              if (controller.isEmpty && existingBytes == null)
                const IgnorePointer(
                  child: Center(
                    child: Text(
                      '✍️ Signez ici avec le doigt, le stylet ou la souris',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: InkWell(
                  onTap: controller.clear,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cleaning_services_rounded,
                            size: 13, color: Color(0xFF475569)),
                        SizedBox(width: 4),
                        Text('Effacer',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF475569))),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SignaturePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawCircle(s.first, 1.4, paint);
      } else {
        final path = Path()..moveTo(s.first.dx, s.first.dy);
        for (int i = 1; i < s.length; i++) {
          path.lineTo(s[i].dx, s[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}

class HotelPoliceService {
  static const Map<String, String> _iso3Countries = {
    'MRT': 'Mauritanie',
    'MAR': 'Maroc',
    'SEN': 'Sénégal',
    'MLI': 'Mali',
    'DZA': 'Algérie',
    'TUN': 'Tunisie',
    'FRA': 'France',
    'ESP': 'Espagne',
    'USA': 'États-Unis',
    'GBR': 'Royaume-Uni',
    'DEU': 'Allemagne',
    'ITA': 'Italie',
    'BEL': 'Belgique',
    'CHE': 'Suisse',
    'CAN': 'Canada',
    'ARE': 'Émirats Arabes Unis',
    'SAU': 'Arabie Saoudite',
    'QAT': 'Qatar',
    'EGY': 'Égypte',
    'CIV': 'Côte d\'Ivoire',
    'GIN': 'Guinée',
    'CHN': 'Chine',
    'TUR': 'Turquie',
  };

  /// Parses an ICAO 9303 TD3 2-line Passport MRZ string into structured guest fields.
  static HotelMrzResult? parseMrz(String raw) {
    final lines = raw
        .trim()
        .toUpperCase()
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.replaceAll(' ', '').trim())
        .where((l) => l.length >= 20)
        .toList();
    if (lines.length < 2) return null;

    final l1 = lines[0];
    final l2 = lines[1];

    String docType = 'PASSEPORT';
    if (l1.startsWith('I') || l1.startsWith('ID')) {
      docType = 'CNI';
    }

    String fullName = '';
    if (l1.length > 5) {
      final namePart = l1.substring(5);
      final parts = namePart.split('<<');
      final surname = parts.first.replaceAll('<', ' ').trim();
      final given = parts.length > 1
          ? parts.sublist(1).join(' ').replaceAll('<', ' ').trim()
          : '';
      String cap(String s) => s
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0]}${w.substring(1).toLowerCase()}')
          .join(' ');
      fullName = [cap(given), surname.toUpperCase()]
          .where((e) => e.isNotEmpty)
          .join(' ');
    }

    final docNum =
        l2.length >= 9 ? l2.substring(0, 9).replaceAll('<', '').trim() : '';
    final natCode = l2.length >= 13
        ? l2.substring(10, 13).replaceAll('<', '').trim()
        : (l1.length >= 5 ? l1.substring(2, 5).replaceAll('<', '').trim() : '');
    final natName = _iso3Countries[natCode] ??
        (natCode.isNotEmpty ? natCode : 'Mauritanie');

    String birthYmd = '';
    if (l2.length >= 19) {
      final yy = int.tryParse(l2.substring(13, 15));
      final mm = l2.substring(15, 17);
      final dd = l2.substring(17, 19);
      if (yy != null) {
        final nowYy = DateTime.now().year % 100;
        final fullYear = yy <= nowYy ? 2000 + yy : 1900 + yy;
        birthYmd = '$fullYear-$mm-$dd';
      }
    }

    if (fullName.isEmpty && docNum.isEmpty) return null;
    return HotelMrzResult(
      guestName: fullName,
      idNumber: docNum,
      nationality: natName,
      birthDate: birthYmd,
      idDocType: docType,
    );
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Generates print-ready A4 HTML for the official individual Fiche de Police.
  static String buildPoliceFicheHtml({
    required String hotelName,
    required String hotelAddress,
    required String hotelPhone,
    required String roomNumber,
    required HotelReservation res,
  }) {
    String val(String v) => v.trim().isEmpty ? '—' : _esc(v.trim());
    final sigHtml = res.signatureDataUrl.contains('base64,')
        ? '<img src="${res.signatureDataUrl}" style="max-height:76px;max-width:210px;object-fit:contain;" />'
        : '<div style="height:68px;"></div>';
    final scanHtml = res.idScanDataUrl.contains('base64,')
        ? '<div style="margin-top:14px;border:1px solid #cbd5e1;border-radius:8px;padding:10px;"><div style="font-size:10px;font-weight:700;color:#475569;margin-bottom:6px;">COPIE PIÈCE D\'IDENTITÉ SCANNÉE</div><img src="${res.idScanDataUrl}" style="max-height:160px;max-width:100%;object-fit:contain;border-radius:6px;" /></div>'
        : '';

    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:780px;margin:0 auto;">
  <div style="background:#0a1426;color:#fff;padding:16px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center;">
    <div>
      <div style="color:#d4af37;font-size:17px;font-weight:900;letter-spacing:.5px;">FICHE INDIVIDUELLE DE POLICE</div>
      <div style="font-size:11px;color:#cbd5e1;margin-top:3px;">${_esc(hotelName)} · ${_esc(hotelAddress)} · ${_esc(hotelPhone)}</div>
    </div>
    <div style="text-align:right;">
      <div style="font-size:15px;font-weight:900;">Chambre ${_esc(roomNumber)}</div>
      <div style="font-size:11px;color:#94a3b8;">Réf. ${_esc(res.code)}</div>
    </div>
  </div>

  <h3 style="margin:16px 0 6px;font-size:12px;color:#0a1426;border-bottom:2px solid #d4af37;padding-bottom:3px;">1. IDENTITÉ DU VOYAGEUR</h3>
  <table style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr>
      <td style="border:1px solid #cbd5e1;padding:7px;width:50%;"><b>Nom &amp; Prénom(s) :</b><br/>${val(res.guestName)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;width:25%;"><b>Nationalité :</b><br/>${val(res.nationality)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;width:25%;"><b>Téléphone :</b><br/>${val(res.guestPhone)}</td>
    </tr>
    <tr>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Date de naissance :</b><br/>${val(res.birthDate)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Lieu de naissance :</b><br/>${val(res.birthPlace)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Profession :</b><br/>${val(res.profession)}</td>
    </tr>
  </table>

  <h3 style="margin:14px 0 6px;font-size:12px;color:#0a1426;border-bottom:2px solid #d4af37;padding-bottom:3px;">2. PIÈCE D'IDENTITÉ OFFICIELLE</h3>
  <table style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr>
      <td style="border:1px solid #cbd5e1;padding:7px;width:25%;"><b>Type :</b><br/>${val(res.idDocType)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;width:35%;"><b>Numéro :</b><br/>${val(res.idNumber)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;width:20%;"><b>Délivré le :</b><br/>${val(res.idIssueDate)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;width:20%;"><b>Lieu :</b><br/>${val(res.idIssuePlace)}</td>
    </tr>
  </table>

  <h3 style="margin:14px 0 6px;font-size:12px;color:#0a1426;border-bottom:2px solid #d4af37;padding-bottom:3px;">3. SÉJOUR &amp; DÉPLACEMENT</h3>
  <table style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Arrivée :</b><br/>${val(res.checkInDate)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Départ prévu :</b><br/>${val(res.checkOutDate)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Occupants :</b><br/>${res.adults} adulte(s), ${res.children} enfant(s)</td>
    </tr>
    <tr>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Venant de :</b><br/>${val(res.comingFrom)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Allant à :</b><br/>${val(res.goingTo)}</td>
      <td style="border:1px solid #cbd5e1;padding:7px;"><b>Véhicule :</b><br/>${val(res.vehiclePlate)}</td>
    </tr>
  </table>

  $scanHtml

  <div style="display:flex;justify-content:space-between;gap:16px;margin-top:20px;">
    <div style="flex:1;font-size:11px;color:#475569;">
      <b>Déclaration du voyageur :</b><br/>
      Je certifie sur l'honneur l'exactitude des renseignements portés sur cette fiche réglementaire et m'engage à respecter le règlement intérieur de l'établissement.
      ${res.policeSignedAt.isNotEmpty ? '<div style="margin-top:6px;font-weight:700;">Signé le : ${_esc(res.policeSignedAt)}</div>' : ''}
    </div>
    <div style="width:240px;border:1px solid #94a3b8;border-radius:8px;padding:8px;text-align:center;">
      <div style="font-size:10px;font-weight:700;color:#475569;margin-bottom:4px;">SIGNATURE DU CLIENT</div>
      $sigHtml
    </div>
  </div>
</div>
''';
  }

  /// Generates print-ready A4 HTML for the official daily Police Register.
  static String buildPoliceRegisterHtml({
    required String hotelName,
    required String businessDate,
    required List<HotelReservation> rows,
    required String Function(String roomId) roomNumberOf,
  }) {
    final tr = rows
        .map((r) => '''
<tr>
  <td style="border:1px solid #cbd5e1;padding:6px;font-weight:800;">${_esc(roomNumberOf(r.roomId))}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;font-weight:700;">${_esc(r.guestName)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.birthDate.isEmpty ? '—' : r.birthDate)} ${_esc(r.birthPlace)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.nationality)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.idDocType)} ${_esc(r.idNumber.isEmpty ? '—' : r.idNumber)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.comingFrom.isEmpty ? '—' : r.comingFrom)} → ${_esc(r.goingTo.isEmpty ? '—' : r.goingTo)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.checkInDate)} → ${_esc(r.checkOutDate)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_esc(r.guestPhone)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:center;font-weight:800;">${r.signatureDataUrl.isNotEmpty ? 'OUI' : 'NON'}</td>
</tr>''')
        .join('\n');

    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;">
  <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:3px solid #0a1426;padding-bottom:8px;margin-bottom:12px;">
    <div>
      <div style="font-size:17px;font-weight:900;color:#0a1426;">REGISTRE OFFICIEL DE POLICE — ${_esc(hotelName)}</div>
      <div style="font-size:11.5px;color:#475569;">Journée : ${_esc(businessDate)} · Total voyageurs : ${rows.length}</div>
    </div>
    <div style="font-size:11px;font-weight:800;color:#0d9488;">Sûreté / Gendarmerie / Police des Frontières</div>
  </div>
  <table style="width:100%;border-collapse:collapse;font-size:11px;">
    <thead>
      <tr style="background:#0a1426;color:#fff;">
        <th style="border:1px solid #0a1426;padding:6px;">Ch.</th>
        <th style="border:1px solid #0a1426;padding:6px;">Nom &amp; Prénom</th>
        <th style="border:1px solid #0a1426;padding:6px;">Né(e) le / à</th>
        <th style="border:1px solid #0a1426;padding:6px;">Nationalité</th>
        <th style="border:1px solid #0a1426;padding:6px;">Pièce &amp; N°</th>
        <th style="border:1px solid #0a1426;padding:6px;">Provenance → Dest.</th>
        <th style="border:1px solid #0a1426;padding:6px;">Arrivée → Départ</th>
        <th style="border:1px solid #0a1426;padding:6px;">Tél.</th>
        <th style="border:1px solid #0a1426;padding:6px;">Signé</th>
      </tr>
    </thead>
    <tbody>$tr</tbody>
  </table>
</div>
''';
  }

  /// Generates Excel-compatible UTF-8 BOM CSV for the official Police Register.
  static String generatePoliceRegisterCsv({
    required List<HotelReservation> rows,
    required String Function(String roomId) roomNumberOf,
  }) {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
        'Code;Chambre;Nom Complet;Date Naissance;Lieu Naissance;Nationalité;Profession;Type Pièce;N° Pièce;Date Délivrance;Lieu Délivrance;Provenance;Destination;Véhicule;Téléphone;Arrivée;Départ;Signée');
    for (final r in rows) {
      buf.writeln([
        esc(r.code),
        esc(roomNumberOf(r.roomId)),
        esc(r.guestName),
        esc(r.birthDate),
        esc(r.birthPlace),
        esc(r.nationality),
        esc(r.profession),
        esc(r.idDocType),
        esc(r.idNumber),
        esc(r.idIssueDate),
        esc(r.idIssuePlace),
        esc(r.comingFrom),
        esc(r.goingTo),
        esc(r.vehiclePlate),
        esc(r.guestPhone),
        esc(r.checkInDate),
        esc(r.checkOutDate),
        esc(r.signatureDataUrl.isNotEmpty ? 'OUI' : 'NON'),
      ].join(';'));
    }
    return buf.toString();
  }

  /// Generates print-ready A4 HTML for a Security Deposit (Caution) Receipt.
  static String buildCautionReceiptHtml({
    required String hotelName,
    required String hotelAddress,
    required String hotelPhone,
    required String roomNumber,
    required HotelReservation res,
  }) {
    final statusFr = switch (res.securityDepositStatus) {
      'HELD' => 'BLOQUÉE EN GARANTIE',
      'REFUNDED' => 'RESTITUÉE INTÉGRALEMENT',
      'RETAINED' => 'RETENUE EN TOTALITÉ',
      'PARTIAL_RETAINED' => 'RETENUE PARTIELLE + SOLDE RESTITUÉ',
      _ => 'AUCUNE',
    };
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:700px;margin:0 auto;">
  <div style="background:#0a1426;color:#fff;padding:16px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center;">
    <div>
      <div style="color:#d4af37;font-size:16px;font-weight:900;">REÇU DE CAUTION / DÉPÔT DE GARANTIE</div>
      <div style="font-size:11px;color:#cbd5e1;margin-top:2px;">${_esc(hotelName)} · ${_esc(hotelAddress)} · ${_esc(hotelPhone)}</div>
    </div>
    <div style="font-weight:900;font-size:14px;">Ch. ${_esc(roomNumber)} · ${_esc(res.code)}</div>
  </div>
  <div style="margin-top:16px;font-size:13px;">
    <b>Client :</b> ${_esc(res.guestName)} (${_esc(res.guestPhone)})<br/>
    <b>Séjour :</b> ${_esc(res.checkInDate)} → ${_esc(res.checkOutDate)}
  </div>
  <div style="margin-top:14px;border:1.5px solid #0d9488;border-radius:10px;padding:14px;background:#f0fdfa;">
    <div style="font-size:13px;font-weight:900;color:#0d9488;margin-bottom:8px;">STATUT : $statusFr</div>
    <div style="font-size:13px;margin-bottom:4px;"><b>Montant Caution déposée :</b> ${res.securityDepositMru.toStringAsFixed(0)} MRU</div>
    <div style="font-size:12px;margin-bottom:4px;"><b>Mode de garantie :</b> ${_esc(res.securityDepositMethod)} · Date : ${_esc(res.securityDepositDate)}</div>
    ${res.securityDepositRetainedMru > 0 ? '<div style="font-size:13px;color:#b91c1c;font-weight:800;margin-top:6px;">Montant retenu : ${res.securityDepositRetainedMru.toStringAsFixed(0)} MRU</div>' : ''}
    ${res.securityDepositRefundedMru > 0 ? '<div style="font-size:13px;color:#047857;font-weight:800;margin-top:4px;">Net restitué au client : ${res.securityDepositRefundedMru.toStringAsFixed(0)} MRU</div>' : ''}
    ${res.securityDepositNote.isNotEmpty ? '<div style="font-size:11.5px;margin-top:6px;color:#475569;"><b>Motif / Référence :</b> ${_esc(res.securityDepositNote)}</div>' : ''}
  </div>
  <div style="display:flex;justify-content:space-between;margin-top:34px;font-size:11.5px;font-weight:700;">
    <div>Signature Réception / Caissier</div>
    <div>Signature du Client (Bon pour accord)</div>
  </div>
</div>
''';
  }
}
