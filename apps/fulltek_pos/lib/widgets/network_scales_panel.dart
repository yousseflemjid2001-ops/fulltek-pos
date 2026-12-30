import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/market_models.dart';
import '../services/http_bridge.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Panneau « Balances Réseau Direct (TCP/IP 3000/3001 & DWS HTTP — Sans DFS/RGI) »
/// permettant d'ajouter les balances Dibal / Rongta / Aclas par adresse IP,
/// tester la connexion LAN et pousser les PLU + prix en 1 clic via le Bridge Local Full·Tek.
class NetworkScalesPanel extends StatefulWidget {
  final PosStore store;
  final List<MarketArticle> weighedArticles;
  final String defaultBrand;
  final String defaultEanPrefix;

  const NetworkScalesPanel({
    super.key,
    required this.store,
    required this.weighedArticles,
    required this.defaultBrand,
    required this.defaultEanPrefix,
  });

  @override
  State<NetworkScalesPanel> createState() => _NetworkScalesPanelState();
}

class _NetworkScalesPanelState extends State<NetworkScalesPanel> {
  final Set<String> _busyScaleIds = {};
  final Map<String, String> _progressByScaleId = {};
  // Cache mémoire des signatures PLU déjà poussées par balance (Delta Sync < 1s)
  static final Map<String, Map<String, String>> _syncedPluSigsByScale = {};
  bool _syncingAll = false;

  String get _bridgeBaseUrl {
    final relay = widget.store.lanRelayUrl.trim();
    if (widget.store.lanRelayEnabled &&
        relay.isNotEmpty &&
        !relay.contains('127.0.0.1') &&
        !relay.contains('localhost')) {
      return relay.endsWith('/') ? relay.substring(0, relay.length - 1) : relay;
    }
    return 'http://127.0.0.1:19100';
  }

  Future<HttpBridgeResponse> _bridgeCall(
    String method,
    String path, {
    Map<String, String>? headers,
    String? body,
    int timeoutMs = 4500,
  }) async {
    final localResp = await httpBridgeRequest(
      method,
      'http://127.0.0.1:19100$path',
      headers: headers,
      body: body,
      timeoutMs: timeoutMs,
    );
    if (localResp.statusCode != 0) return localResp;
    final alt = _bridgeBaseUrl;
    if (alt != 'http://127.0.0.1:19100') {
      return httpBridgeRequest(
        method,
        '$alt$path',
        headers: headers,
        body: body,
        timeoutMs: timeoutMs,
      );
    }
    return localResp;
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _testScale(MarketNetworkScale sc) async {
    setState(() => _busyScaleIds.add(sc.id));
    try {
      final resp = await _bridgeCall(
        'POST',
        '/scale/test',
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'ip': sc.ip,
          'rxPort': sc.rxPort,
        }),
        timeoutMs: 4000,
      );
      if (resp.statusCode == 0) {
        _toast(
          '⚠️ Bridge Local Full·Tek non détecté sur ce PC (port 19100). Installez/lancez Print Bridge (v2.6.0+) dans Imprimantes.',
          isError: true,
        );
        return;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && data['ok'] == true) {
        _toast('✅ ${data['message'] ?? 'Balance joignable !'}');
      } else {
        _toast('⚠️ ${data['error'] ?? 'Balance injoignable'}', isError: true);
      }
    } catch (e) {
      _toast(
        '⚠️ Bridge Local Full·Tek injoignable (127.0.0.1:19100). Mettez à jour Print Bridge (v2.6.0+) dans Imprimantes.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyScaleIds.remove(sc.id));
    }
  }

  Future<bool> _pushToScale(
    MarketNetworkScale sc, {
    bool silent = false,
    bool forceFull = false,
  }) async {
    final mkt = widget.store.market;
    final filtered = sc.rayonId == 'ALL'
        ? widget.weighedArticles
        : widget.weighedArticles
            .where((a) => a.rayonId == sc.rayonId || a.familleId == sc.rayonId)
            .toList();
    if (filtered.isEmpty) {
      final totalWeighed = widget.weighedArticles.length;
      final msg = totalWeighed == 0
          ? 'Aucun article pesé (Balance PLU / Kg) dans votre catalogue — créez au moins 1 article pesé.'
          : '0 article pesé dans le rayon sélectionné ($totalWeighed article(s) pesé(s) existent — modifiez la balance et choisissez "Tous les Rayons").';
      mkt.recordNetworkScaleSync(sc.id, ok: false, count: 0, message: msg);
      if (!silent) {
        _toast('⚠️ ${sc.name} : $msg', isError: true);
      }
      return false;
    }

    setState(() {
      _busyScaleIds.add(sc.id);
      _progressByScaleId[sc.id] = 'Test connexion ${sc.ip}:${sc.rxPort}...';
    });
    try {
      // 1. Pré-test rapide (/scale/test) AVANT tout envoi massif :
      //    évite de bloquer le Print Bridge mono-thread si la balance est éteinte/injoignable !
      final testResp = await _bridgeCall(
        'POST',
        '/scale/test',
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'ip': sc.ip,
          'rxPort': sc.rxPort,
        }),
        timeoutMs: 4500,
      );
      if (testResp.statusCode == 0) {
        const msg =
            'Bridge Local Full·Tek non démarré sur ce PC (127.0.0.1:19100)';
        mkt.recordNetworkScaleSync(sc.id, ok: false, count: 0, message: msg);
        if (!silent) _toast('⚠️ $msg', isError: true);
        return false;
      }
      if (testResp.statusCode == 404) {
        const msg =
            'Print Bridge ancien sur ce PC — cliquez sur « Installer Print Bridge (Windows) » dans Imprimantes.';
        mkt.recordNetworkScaleSync(sc.id, ok: false, count: 0, message: msg);
        if (!silent) _toast('⚠️ $msg', isError: true);
        return false;
      }
      Map<String, dynamic> testData = const {};
      try {
        testData = jsonDecode(testResp.body) as Map<String, dynamic>;
      } catch (_) {}
      if (testResp.statusCode != 200 || testData['ok'] != true) {
        final err =
            '${testData['error'] ?? 'Balance injoignable sur ${sc.ip}:${sc.rxPort} (vérifiez IP fixe de la balance et câble RJ45)'}';
        mkt.recordNetworkScaleSync(sc.id, ok: false, count: 0, message: err);
        if (!silent) _toast('⚠️ ${sc.name} : $err', isError: true);
        return false;
      }

      // Détecter si le Print Bridge est en v2.7.5+ (mode Turbo 50ms/PLU → lots de 15 PLU en ~15s pour 251 articles)
      bool fastBridge = false;
      try {
        final hResp = await _bridgeCall('GET', '/health', timeoutMs: 2000);
        if (hResp.statusCode == 200 &&
            (hResp.body.contains('2.7.5') ||
                hResp.body.contains('2.7.6') ||
                hResp.body.contains('2.8.'))) {
          fastBridge = true;
        }
      } catch (_) {}

      final allArticlesPayload = filtered.asMap().entries.map((entry) {
        final a = entry.value;
        final rawDigits = a.pluCode.replaceAll(RegExp(r'\D'), '');
        final parsedPlu = int.tryParse(rawDigits);
        final plu = (parsedPlu != null && parsedPlu > 0)
            ? parsedPlu.toString()
            : (entry.key + 1).toString();
        final promoHit = mkt.bestPromoForLine(
          article: a,
          qty: 1,
          unitPriceMru: a.retailPriceMru,
        );
        final promoPrice = promoHit != null
            ? (a.retailPriceMru - promoHit.discountMru)
                .clamp(0.0, a.retailPriceMru)
            : 0.0;
        return {
          'plu': plu,
          'nameFr': a.nameFr,
          'priceMru': a.retailPriceMru,
          'promoPriceMru': promoPrice,
          'isWeighed': a.isWeighed,
          'section': '01',
          'dlcDays': 0,
        };
      }).toList();

      // Delta Sync intelligent : si la balance a déjà été synchronisée et forceFull == false,
      // n'envoyer QUE les PLU nouveaux ou dont le nom/prix/promo a changé (< 1 seconde !)
      final prevSigs = _syncedPluSigsByScale.putIfAbsent(sc.id, () => {});
      final canDelta = !forceFull &&
          prevSigs.isNotEmpty &&
          sc.lastSyncStatus == 'OK';
      final articlesPayload = canDelta
          ? allArticlesPayload.where((item) {
              final plu = '${item['plu']}';
              final sig =
                  '${item['nameFr']}|${item['priceMru']}|${item['promoPriceMru']}|${item['isWeighed']}';
              return prevSigs[plu] != sig;
            }).toList()
          : allArticlesPayload;

      if (articlesPayload.isEmpty) {
        final msg =
            'Déjà à jour (${allArticlesPayload.length} PLU — aucun prix modifié)';
        mkt.recordNetworkScaleSync(
          sc.id,
          ok: true,
          count: allArticlesPayload.length,
          message: msg,
        );
        if (!silent) _toast('⚡ ${sc.name} : $msg');
        return true;
      }

      // 2. Mode Turbo sur Bridge v2.7.5+ (lots de 15 PLU, pause 60ms → ~15s pour 251 PLU !)
      //    Mode Sécurisé sur Bridge v2.7.4 (lots de 4 PLU, pause 80ms → 35% plus rapide sans coupure)
      final batchSize = fastBridge ? 15 : 4;
      final pauseMs = fastBridge ? 60 : 80;
      final swTotal = Stopwatch()..start();
      int sentTotal = 0;
      for (int offset = 0; offset < articlesPayload.length; offset += batchSize) {
        final end = (offset + batchSize).clamp(0, articlesPayload.length);
        final batch = articlesPayload.sublist(offset, end);
        if (mounted) {
          setState(() {
            _progressByScaleId[sc.id] =
                'Envoi PLU $offset/${articlesPayload.length}...';
          });
        }
        final resp = await _bridgeCall(
          'POST',
          '/scale/dibal/push',
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'ip': sc.ip,
            'rxPort': sc.rxPort,
            'txPort': sc.txPort,
            'brand': sc.brand,
            'protocol': sc.protocol,
            'scaleGroup': sc.scaleGroup,
            'eanPrefix': sc.eanPrefix,
            'articles': batch,
          }),
          timeoutMs: 14000,
        );

        if (resp.statusCode == 0) {
          final msg =
              'Délai dépassé après $sentTotal/${articlesPayload.length} PLU envoyés vers ${sc.ip}:${sc.rxPort}';
          mkt.recordNetworkScaleSync(
              sc.id, ok: false, count: sentTotal, message: msg);
          if (!silent) _toast('⚠️ ${sc.name} : $msg', isError: true);
          return false;
        }

        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        if (resp.statusCode != 200 || data['ok'] != true) {
          final err = '${data['error'] ?? 'Erreur envoi balance'}';
          mkt.recordNetworkScaleSync(
              sc.id, ok: false, count: sentTotal, message: err);
          if (!silent) _toast('⚠️ ${sc.name} : $err', isError: true);
          return false;
        }
        for (final item in batch) {
          final plu = '${item['plu']}';
          prevSigs[plu] =
              '${item['nameFr']}|${item['priceMru']}|${item['promoPriceMru']}|${item['isWeighed']}';
        }
        sentTotal += batch.length;
        if (end < articlesPayload.length) {
          await Future<void>.delayed(Duration(milliseconds: pauseMs));
        }
      }
      swTotal.stop();
      final modeTag = canDelta ? '⚡ Modifiés' : 'Complet';
      final msg =
          '$sentTotal/${articlesPayload.length} PLU ($modeTag · ${(swTotal.elapsedMilliseconds / 1000).toStringAsFixed(1)} s)';
      mkt.recordNetworkScaleSync(
        sc.id,
        ok: true,
        count: sentTotal,
        message: msg,
      );
      if (!silent) _toast('✅ ${sc.name} : $msg');
      return true;
    } catch (e) {
      final msg = 'Erreur synchronisation balance (${sc.ip}:${sc.rxPort})';
      mkt.recordNetworkScaleSync(sc.id, ok: false, count: 0, message: msg);
      if (!silent) _toast('⚠️ $msg', isError: true);
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _busyScaleIds.remove(sc.id);
          _progressByScaleId.remove(sc.id);
        });
      }
    }
  }

  Future<void> _syncAllScales() async {
    final active =
        widget.store.market.networkScales.where((s) => s.enabled).toList();
    if (active.isEmpty) return;
    setState(() => _syncingAll = true);
    int okCount = 0;
    String? firstFailureDetail;
    for (final sc in active) {
      final ok = await _pushToScale(sc, silent: true);
      if (ok) {
        okCount++;
      } else if (firstFailureDetail == null) {
        final updated = widget.store.market.networkScales
            .where((x) => x.id == sc.id)
            .firstOrNull;
        final reason = (updated?.lastSyncMessage ?? '').trim();
        firstFailureDetail =
            '${sc.name} (${sc.ip}:${sc.rxPort})${reason.isNotEmpty ? ' → $reason' : ''}';
      }
    }
    if (mounted) {
      setState(() => _syncingAll = false);
      _toast(
        okCount == active.length
            ? '✅ $okCount/${active.length} balance(s) synchronisée(s) avec succès !'
            : '⚠️ $okCount/${active.length} balance(s) synchronisée(s) : ${firstFailureDetail ?? 'vérifiez IP / Port TCP 3000'}',
        isError: okCount < active.length,
      );
    }
  }

  Future<void> _openScaleEditor({MarketNetworkScale? existing}) async {
    final p = FullTekThemes.paletteOf(context);
    final mkt = widget.store.market;
    final nameCtrl = TextEditingController(
        text: existing?.name ?? 'Balance Fruits & Légumes');
    final modelCtrl =
        TextEditingController(text: existing?.model ?? 'Dibal M-525 / D-900');
    final ipCtrl = TextEditingController(text: existing?.ip ?? '192.168.1.50');
    final rxCtrl =
        TextEditingController(text: '${existing?.rxPort ?? 3000}');
    final txCtrl =
        TextEditingController(text: '${existing?.txPort ?? 3001}');
    final groupCtrl =
        TextEditingController(text: existing?.scaleGroup ?? '00');
    String brand = existing?.brand ?? widget.defaultBrand;
    String protocol = existing?.protocol ?? 'TCP_RAW';
    String eanPrefix = existing?.eanPrefix ?? widget.defaultEanPrefix;
    String rayonId = existing?.rayonId ?? 'ALL';
    final rayons = mkt.rayons;

    bool scanningLan = false;
    String scanInfo = '';
    List<String> pcSubnets = const [];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.scale_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  existing == null
                      ? '➕ Ajouter une Balance Réseau (Direct TCP/IP)'
                      : '✏️ Modifier ${existing.name}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nom / Emplacement (ex: Fruits & Légumes)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: brand,
                          decoration: const InputDecoration(
                            labelText: 'Marque',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'DIBAL', child: Text('Dibal')),
                            DropdownMenuItem(
                                value: 'RONGTA', child: Text('Rongta')),
                            DropdownMenuItem(
                                value: 'ACLAS', child: Text('Aclas')),
                            DropdownMenuItem(
                                value: 'SUPREMA', child: Text('Suprema (Divon)')),
                          ],
                          onChanged: (v) {
                            if (v != null) setDlg(() => brand = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: modelCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Modèle (M-525, D-900…)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: ipCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Adresse IP LAN',
                            hintText: '192.168.1.50',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rxCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Port RX',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: txCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Port TX',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: scanningLan
                              ? null
                              : () async {
                                  setDlg(() {
                                    scanningLan = true;
                                    scanInfo =
                                        'Lecture des cartes réseau du PC (Bridge 19100)…';
                                  });
                                  try {
                                    final st = await _bridgeCall(
                                      'GET',
                                      '/lan/state?tenant=scan',
                                      timeoutMs: 2500,
                                    );
                                    if (st.statusCode == 0) {
                                      setDlg(() {
                                        scanningLan = false;
                                        scanInfo =
                                            '⚠️ Bridge Local (127.0.0.1:19100) non détecté sur ce PC.';
                                      });
                                      return;
                                    }
                                    final stMap = jsonDecode(st.body);
                                    final ips = <String>[];
                                    if (stMap is Map &&
                                        stMap['lanIps'] is List) {
                                      for (final rawIp
                                          in (stMap['lanIps'] as List)) {
                                        final s = '$rawIp'.trim();
                                        if (s.split('.').length == 4) {
                                          ips.add(s);
                                        }
                                      }
                                    }
                                    final prefixes = <String>{};
                                    for (final ip in ips) {
                                      final parts = ip.split('.');
                                      prefixes.add(
                                          '${parts[0]}.${parts[1]}.${parts[2]}');
                                    }
                                    final curParts =
                                        ipCtrl.text.trim().split('.');
                                    if (curParts.length == 4) {
                                      prefixes.add(
                                          '${curParts[0]}.${curParts[1]}.${curParts[2]}');
                                    }
                                    pcSubnets = ips;
                                    final portToTest =
                                        int.tryParse(rxCtrl.text.trim()) ??
                                            3000;
                                    const candidateHosts = [
                                      50,
                                      51,
                                      100,
                                      101,
                                      150,
                                      200,
                                      201,
                                      10,
                                      20,
                                      30,
                                      60,
                                      250,
                                    ];
                                    String? foundIp;
                                    for (final pref in prefixes) {
                                      for (final h in candidateHosts) {
                                        final cand = '$pref.$h';
                                        if (ips.contains(cand)) continue;
                                        setDlg(() {
                                          scanInfo =
                                              'Test TCP $cand:$portToTest…';
                                        });
                                        final r = await _bridgeCall(
                                          'POST',
                                          '/scale/test',
                                          headers: const {
                                            'Content-Type': 'application/json'
                                          },
                                          body: jsonEncode({
                                            'ip': cand,
                                            'rxPort': portToTest,
                                          }),
                                          timeoutMs: 1200,
                                        );
                                        if (r.statusCode == 200) {
                                          final m = jsonDecode(r.body);
                                          if (m is Map && m['ok'] == true) {
                                            foundIp = cand;
                                            break;
                                          }
                                        }
                                      }
                                      if (foundIp != null) break;
                                    }
                                    setDlg(() {
                                      scanningLan = false;
                                      if (foundIp != null) {
                                        ipCtrl.text = foundIp;
                                        scanInfo =
                                            '✅ Balance détectée sur $foundIp:$portToTest !';
                                      } else {
                                        scanInfo =
                                            'ℹ️ Cartes PC : ${ips.join(' · ')}. Saisissez ci-dessus l\'IP exacte de la balance (celle qui répond au ping) et vérifiez que son port TCP RX = $portToTest est ouvert.';
                                      }
                                    });
                                  } catch (_) {
                                    setDlg(() {
                                      scanningLan = false;
                                      scanInfo =
                                          '⚠️ Erreur lors du scan LAN Bridge.';
                                    });
                                  }
                                },
                          icon: Icon(
                            scanningLan
                                ? Icons.hourglass_top_rounded
                                : Icons.radar_rounded,
                            size: 15,
                          ),
                          label: Text(
                            scanningLan
                                ? 'Scan en cours…'
                                : '🔍 Détecter IP Balance sur LAN',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        if (pcSubnets.isNotEmpty)
                          Text(
                            'Cartes PC : ${pcSubnets.join(' · ')}',
                            style:
                                TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                      ],
                    ),
                  ),
                  if (scanInfo.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        scanInfo,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: scanInfo.startsWith('✅')
                              ? const Color(0xFF15803D)
                              : (scanInfo.startsWith('⚠️')
                                  ? const Color(0xFFDC2626)
                                  : p.textPrimary),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: protocol,
                          decoration: const InputDecoration(
                            labelText: 'Protocole Direct',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'TCP_RAW',
                              child: Text('TCP Direct 3000/3001 (Dibal H2)'),
                            ),
                            DropdownMenuItem(
                              value: 'DWS_HTTP',
                              child: Text('DWS HTTP (D-900 / CS-1100)'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setDlg(() {
                                protocol = v;
                                if (v == 'DWS_HTTP' && rxCtrl.text == '3000') {
                                  rxCtrl.text = '80';
                                } else if (v == 'TCP_RAW' &&
                                    rxCtrl.text == '80') {
                                  rxCtrl.text = '3000';
                                }
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: groupCtrl,
                          decoration: const InputDecoration(
                            labelText: 'N° Maître',
                            hintText: '00',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: eanPrefix,
                          decoration: const InputDecoration(
                            labelText: 'Préfixe EAN',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const ['20', '21', '22', '23', '24', '25', '28']
                              .map((pr) => DropdownMenuItem(
                                  value: pr, child: Text('Préfixe $pr')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setDlg(() => eanPrefix = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue:
                              rayons.any((r) => r.id == rayonId) ? rayonId : 'ALL',
                          decoration: const InputDecoration(
                            labelText: 'Rayon filtré',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: 'ALL',
                              child: Text('Tous les articles pesés'),
                            ),
                            ...rayons.map((r) => DropdownMenuItem(
                                  value: r.id,
                                  child: Text(r.nameFr),
                                )),
                          ],
                          onChanged: (v) {
                            if (v != null) setDlg(() => rayonId = v);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () {
                  mkt.deleteNetworkScale(existing.id);
                  Navigator.of(ctx).pop();
                },
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626)),
                child: const Text('Supprimer'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              onPressed: () {
                final ip = ipCtrl.text.trim();
                final name = nameCtrl.text.trim();
                if (ip.isEmpty || name.isEmpty) return;
                final sc = MarketNetworkScale(
                  id: existing?.id ??
                      'scale-${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  brand: brand,
                  model: modelCtrl.text.trim(),
                  ip: ip,
                  rxPort: int.tryParse(rxCtrl.text.trim()) ?? 3000,
                  txPort: int.tryParse(txCtrl.text.trim()) ?? 3001,
                  protocol: protocol,
                  scaleGroup: groupCtrl.text.trim().isEmpty
                      ? '00'
                      : groupCtrl.text.trim(),
                  eanPrefix: eanPrefix,
                  rayonId: rayonId,
                  enabled: existing?.enabled ?? true,
                  lastSyncAt: existing?.lastSyncAt,
                  lastSyncStatus: existing?.lastSyncStatus ?? '',
                  lastSyncMessage: existing?.lastSyncMessage ?? '',
                  lastSyncCount: existing?.lastSyncCount ?? 0,
                );
                mkt.upsertNetworkScale(sc);
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save_rounded, size: 16),
              label: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    modelCtrl.dispose();
    ipCtrl.dispose();
    rxCtrl.dispose();
    txCtrl.dispose();
    groupCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final scales = widget.store.market.networkScales;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0EA5E9).withValues(alpha: 0.07),
        border: Border(
          top: BorderSide(color: p.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.lan_rounded,
                  size: 16, color: Color(0xFF0284C7)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '⚡ Balances Réseau Direct (${scales.length}) · Sans DFS/RGI',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => _openScaleEditor(),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('+ Balance IP',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
              if (scales.isNotEmpty) ...[
                const SizedBox(width: 4),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _syncingAll ? null : _syncAllScales,
                  icon: _syncingAll
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.bolt_rounded, size: 14),
                  label: const Text('Tout Sync',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ],
            ],
          ),
          if (scales.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Ajoutez l’IP de votre balance Dibal (ex: 192.168.1.50 · Port 3000/3001) pour pousser les prix directement via le Bridge Local Full·Tek.',
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            ...scales.map((sc) {
              final busy = _busyScaleIds.contains(sc.id);
              final statusDot = sc.lastSyncStatus == 'OK'
                  ? '🟢'
                  : (sc.lastSyncStatus == 'ERROR' ? '🔴' : '⚪');
              return Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Text(statusDot, style: const TextStyle(fontSize: 12)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: InkWell(
                        onTap: () => _openScaleEditor(existing: sc),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${sc.name} (${sc.brand} · ${sc.ip}:${sc.rxPort})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            if (_progressByScaleId[sc.id] != null ||
                                sc.lastSyncMessage.isNotEmpty)
                              Text(
                                _progressByScaleId[sc.id] ?? sc.lastSyncMessage,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10, color: p.textMuted),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tester connexion TCP',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4),
                      icon: const Icon(Icons.wifi_tethering_rounded,
                          size: 16, color: Color(0xFF0284C7)),
                      onPressed: busy ? null : () => _testScale(sc),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: busy
                          ? null
                          : () => _openConfigureBalanceDialog(sc),
                      icon: const Icon(Icons.palette_rounded, size: 13),
                      label: const Text('Configurer Balance',
                          style: TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: busy ? null : () => _pushToScale(sc),
                      icon: busy
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.bolt_rounded, size: 14),
                      label: const Text('Sync PLU',
                          style: TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 3),
                    IconButton(
                      tooltip: 'Forcer renvoi complet de tous les PLU',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4),
                      icon: Icon(Icons.sync_rounded,
                          size: 15, color: p.textMuted),
                      onPressed: busy
                          ? null
                          : () => _pushToScale(sc, forceFull: true),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Future<void> _openConfigureBalanceDialog(MarketNetworkScale sc) async {
    final p = FullTekThemes.paletteOf(context);
    final mkt = widget.store.market;
    String savedB64 = mkt.dibalLabelTemplateB64;
    bool working = false;
    String statusMsg = savedB64.isNotEmpty
        ? '✅ Modèle Étiquette + MRU + EAN prêt (${(savedB64.length * 3 ~/ 4)} octets) — réutilisable sur toutes vos balances Dibal 500 !'
        : 'Aucun modèle enregistré pour le moment. Capturez-le 1 seule fois depuis DFS (ou collez un modèle Base64).';
    final importCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Future<void> runCapture() async {
            setDlg(() {
              working = true;
              statusMsg =
                  '⏳ Écoute active sur 127.0.0.1:3000 (45 sec)... Dans DFS, mettez IP = 127.0.0.1 et envoyez le design d\'étiquette + MRU + EAN 25CCCCCIIIII.';
            });
            try {
              final resp = await httpBridgeRequest(
                'POST',
                '$_bridgeBaseUrl/scale/dibal/template/capture',
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode({'port': 3000, 'timeoutSec': 45}),
                timeoutMs: 48000,
              );
              if (resp.statusCode == 0) {
                setDlg(() => statusMsg =
                    '⚠️ Print Bridge v2.6.6+ non détecté sur 127.0.0.1:19100.');
              } else {
                final data = jsonDecode(resp.body) as Map<String, dynamic>;
                if (data['ok'] == true &&
                    '${data['base64'] ?? ''}'.isNotEmpty) {
                  savedB64 = '${data['base64']}';
                  mkt.setDibalLabelTemplateB64(savedB64);
                  setDlg(() => statusMsg =
                      '${data['message'] ?? '✅ Modèle capturé et sauvegardé !'}');
                } else {
                  setDlg(() => statusMsg =
                      '⚠️ ${data['error'] ?? 'Aucune trame capturée.'}');
                }
              }
            } catch (e) {
              setDlg(() => statusMsg = '⚠️ Erreur capture : $e');
            } finally {
              setDlg(() => working = false);
            }
          }

          Future<void> runApply() async {
            setDlg(() {
              working = true;
              statusMsg =
                  '🚀 Envoi du modèle Étiquette + MRU + EAN vers ${sc.ip}:${sc.rxPort}...';
            });
            try {
              final resp = await httpBridgeRequest(
                'POST',
                '$_bridgeBaseUrl/scale/dibal/template/apply',
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'ip': sc.ip,
                  'rxPort': sc.rxPort,
                  'base64': savedB64,
                }),
                timeoutMs: 60000,
              );
              if (resp.statusCode == 0) {
                setDlg(() => statusMsg =
                    '⚠️ Print Bridge v2.6.6+ non détecté sur 127.0.0.1:19100.');
              } else {
                final data = jsonDecode(resp.body) as Map<String, dynamic>;
                if (data['ok'] == true) {
                  setDlg(() => statusMsg =
                      '${data['message'] ?? '✅ Modèle appliqué sur la balance !'}');
                } else {
                  setDlg(() => statusMsg =
                      '⚠️ ${data['error'] ?? 'Erreur envoi modèle.'}');
                }
              }
            } catch (e) {
              setDlg(() => statusMsg = '⚠️ Erreur application : $e');
            } finally {
              setDlg(() => working = false);
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.palette_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '🎨 Configurer Balance — ${sc.name} (${sc.ip})',
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        statusMsg,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Cloner un modèle d\'étiquette sur vos balances réseau (option avancée) :',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: working ? null : runCapture,
                          icon: const Icon(Icons.download_for_offline_rounded,
                              size: 16),
                          label: const Text('📥 Capturer depuis DFS (1 fois)'),
                        ),
                        FilledButton.icon(
                          onPressed: (working || savedB64.isEmpty)
                              ? null
                              : runApply,
                          icon: working
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.rocket_launch_rounded,
                                  size: 16),
                          label: Text(
                              '🚀 Appliquer sur ${sc.ip}:${sc.rxPort}'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 6),
                    Text(
                      'Partager / Importer un modèle déjà capturé (0 DFS sur les nouveaux PC)',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: importCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Coller un modèle Base64 ici...',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: working
                              ? null
                              : () {
                                  final v = importCtrl.text.trim();
                                  if (v.isNotEmpty) {
                                    savedB64 = v;
                                    mkt.setDibalLabelTemplateB64(v);
                                    importCtrl.clear();
                                    setDlg(() => statusMsg =
                                        '✅ Modèle importé (${v.length * 3 ~/ 4} octets) — prêt à appliquer !');
                                  }
                                },
                          child: const Text('Importer'),
                        ),
                        if (savedB64.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Copier le modèle (Base64)',
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: savedB64));
                              _toast(
                                  '📋 Modèle Balance copié (réutilisable sur tous vos clients) !');
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: working ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
            ],
          );
        },
      ),
    );
    importCtrl.dispose();
  }
}
