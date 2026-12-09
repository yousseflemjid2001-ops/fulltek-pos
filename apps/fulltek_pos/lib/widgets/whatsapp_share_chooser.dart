import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/shared_doc_service.dart';

/// Unified WhatsApp share dialog with 1-click direct PDF & Excel cloud links:
/// - When [buildPdfHtml] and/or [buildCsvData] are provided alongside [messageText],
///   the dialog pre-uploads the PDF (A4 HTML) and/or Excel (CSV) to api.full-tek.com
///   as soon as it opens so clicking "Envoyer sur WhatsApp" executes synchronously
///   (zero browser popup blocking) with direct clickable PDF & Excel links inside WhatsApp!
/// - Also preserves local PDF print & local CSV download buttons as a bonus.
Future<void> showWhatsAppShareChooser({
  required BuildContext context,
  required String title,
  required VoidCallback onOpenWhatsApp,
  VoidCallback? onExportPdf,
  VoidCallback? onExportCsv,
  String? messageText,
  String? phone,
  String? tenantCode,
  String Function()? buildPdfHtml,
  ({String filename, String content}) Function()? buildCsvData,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _WhatsAppShareDialog(
      title: title,
      onOpenWhatsApp: onOpenWhatsApp,
      onExportPdf: onExportPdf,
      onExportCsv: onExportCsv,
      messageText: messageText,
      phone: phone,
      tenantCode: tenantCode ?? '',
      buildPdfHtml: buildPdfHtml,
      buildCsvData: buildCsvData,
    ),
  );
}

class _WhatsAppShareDialog extends StatefulWidget {
  final String title;
  final VoidCallback onOpenWhatsApp;
  final VoidCallback? onExportPdf;
  final VoidCallback? onExportCsv;
  final String? messageText;
  final String? phone;
  final String tenantCode;
  final String Function()? buildPdfHtml;
  final ({String filename, String content}) Function()? buildCsvData;

  const _WhatsAppShareDialog({
    required this.title,
    required this.onOpenWhatsApp,
    this.onExportPdf,
    this.onExportCsv,
    this.messageText,
    this.phone,
    required this.tenantCode,
    this.buildPdfHtml,
    this.buildCsvData,
  });

  @override
  State<_WhatsAppShareDialog> createState() => _WhatsAppShareDialogState();
}

class _WhatsAppShareDialogState extends State<_WhatsAppShareDialog> {
  bool _includePdf = true;
  bool _includeCsv = true;
  bool _localCsvDownload = false;
  bool _localPdfOpened = false;

  bool _uploadingPdf = false;
  bool _uploadingCsv = false;
  String? _pdfUrl;
  String? _csvUrl;

  bool get _supportsDirectCloudLinks =>
      widget.messageText != null &&
      (widget.buildPdfHtml != null || widget.buildCsvData != null);

  @override
  void initState() {
    super.initState();
    _includePdf = widget.buildPdfHtml != null;
    _includeCsv = widget.buildCsvData != null;
    if (_supportsDirectCloudLinks) {
      _prepareCloudLinks();
    }
  }

  Future<void> _prepareCloudLinks() async {
    if (widget.buildPdfHtml != null) {
      setState(() => _uploadingPdf = true);
      final htmlBody = widget.buildPdfHtml!();
      final url = await uploadSharedDoc(
        kind: 'pdf_html',
        title: widget.title,
        filename: '${_slug(widget.title)}.pdf',
        content: htmlBody,
        tenantCode: widget.tenantCode,
      );
      if (mounted) {
        setState(() {
          _pdfUrl = url;
          _uploadingPdf = false;
        });
      }
    }
    if (widget.buildCsvData != null) {
      setState(() => _uploadingCsv = true);
      final csv = widget.buildCsvData!();
      final url = await uploadSharedDoc(
        kind: 'csv',
        title: widget.title,
        filename: csv.filename,
        content: csv.content,
        tenantCode: widget.tenantCode,
      );
      if (mounted) {
        setState(() {
          _csvUrl = url;
          _uploadingCsv = false;
        });
      }
    }
  }

  String _slug(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  void _sendNow() {
    if (_supportsDirectCloudLinks) {
      final buf = StringBuffer(widget.messageText!.trim());
      if (_includePdf && _pdfUrl != null) {
        buf.write('\n\nDocument PDF (A4) :\n$_pdfUrl');
      }
      if (_includeCsv && _csvUrl != null) {
        buf.write('\n\nFichier Excel (CSV) :\n$_csvUrl');
      }
      final url = buildWhatsAppUrl(buf.toString(), phone: widget.phone);
      Navigator.of(context).pop();
      openExternalUrl(url);
      return;
    }

    if (_localCsvDownload && widget.onExportCsv != null) {
      widget.onExportCsv!();
    }
    Navigator.of(context).pop();
    widget.onOpenWhatsApp();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _uploadingPdf || _uploadingCsv;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.share_rounded, color: Color(0xFF16A34A), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Envoyer sur WhatsApp · ${widget.title}',
              style:
                  const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_supportsDirectCloudLinks) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFF16A34A).withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    if (busy)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(Icons.check_circle_rounded,
                          color: Color(0xFF16A34A), size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        busy
                            ? 'Préparation des documents PDF & Excel pour WhatsApp...'
                            : 'Documents prêts ! Le client ouvrira le PDF et/ou téléchargera Excel directement depuis WhatsApp.',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (widget.buildPdfHtml != null)
                CheckboxListTile(
                  value: _includePdf,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Joindre le Document PDF (A4)',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    _uploadingPdf
                        ? 'Génération du lien PDF...'
                        : (_pdfUrl != null
                            ? 'Lien PDF direct prêt à envoyer dans WhatsApp'
                            : 'Serveur indisponible — utilisez le bouton PDF local ci-dessous'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _pdfUrl != null
                          ? const Color(0xFF15803D)
                          : Colors.orange.shade800,
                    ),
                  ),
                  onChanged: (v) => setState(() => _includePdf = v ?? true),
                ),
              if (widget.buildCsvData != null)
                CheckboxListTile(
                  value: _includeCsv,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Joindre le Fichier Excel (CSV)',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    _uploadingCsv
                        ? 'Génération du lien Excel...'
                        : (_csvUrl != null
                            ? 'Lien téléchargement Excel direct prêt dans WhatsApp'
                            : 'Serveur indisponible — utilisez le bouton Excel local ci-dessous'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _csvUrl != null
                          ? const Color(0xFF15803D)
                          : Colors.orange.shade800,
                    ),
                  ),
                  onChanged: (v) => setState(() => _includeCsv = v ?? true),
                ),
              if (widget.onExportPdf != null || widget.onExportCsv != null) ...[
                const Divider(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (widget.onExportPdf != null)
                      OutlinedButton.icon(
                        onPressed: widget.onExportPdf,
                        icon: const Icon(Icons.picture_as_pdf_rounded,
                            size: 16, color: Colors.redAccent),
                        label: const Text('PDF local (PC)',
                            style: TextStyle(fontSize: 12)),
                      ),
                    if (widget.onExportCsv != null)
                      OutlinedButton.icon(
                        onPressed: widget.onExportCsv,
                        icon: const Icon(Icons.table_view_rounded,
                            size: 16, color: Color(0xFF16A34A)),
                        label: const Text('Excel local (PC)',
                            style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ],
            ] else ...[
              const Text(
                'Préparez vos pièces jointes (PDF / Excel) puis ouvrez WhatsApp :',
                style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
              ),
              const SizedBox(height: 12),
              if (widget.onExportPdf != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    side: BorderSide(
                      color: _localPdfOpened
                          ? const Color(0xFF16A34A)
                          : Colors.blueGrey.withValues(alpha: 0.4),
                    ),
                  ),
                  icon: Icon(
                    _localPdfOpened
                        ? Icons.check_circle_rounded
                        : Icons.picture_as_pdf_rounded,
                    color: _localPdfOpened
                        ? const Color(0xFF16A34A)
                        : Colors.redAccent,
                    size: 20,
                  ),
                  label: Text(
                    _localPdfOpened
                        ? 'PDF ouvert / prêt à joindre (cliquer pour rouvrir)'
                        : '1. Ouvrir / Enregistrer le PDF (A4)',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  onPressed: () {
                    widget.onExportPdf!();
                    setState(() => _localPdfOpened = true);
                  },
                ),
              if (widget.onExportCsv != null) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _localCsvDownload,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Télécharger aussi le fichier Excel (CSV)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                      'Téléchargé automatiquement au clic sur Ouvrir WhatsApp',
                      style: TextStyle(fontSize: 11.5)),
                  onChanged: (v) =>
                      setState(() => _localCsvDownload = v ?? false),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
          ),
          icon: busy
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.send_rounded, size: 16),
          label: Text(
            busy
                ? 'Préparation...'
                : (_supportsDirectCloudLinks
                    ? 'Envoyer sur WhatsApp'
                    : (_localCsvDownload
                        ? 'Excel + Ouvrir WhatsApp'
                        : 'Ouvrir WhatsApp')),
          ),
          onPressed: busy ? null : _sendNow,
        ),
      ],
    );
  }
}
