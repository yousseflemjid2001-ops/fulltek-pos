import 'package:flutter/material.dart';

/// Unified WhatsApp share dialog that avoids browser multi-popup blocking:
/// - Opening PDF uses its own dedicated click (1st window.open) so Chrome never blocks WhatsApp.
/// - Excel (CSV) downloads via <a download> (zero popup conflict) and can run together with WhatsApp.
/// - Clicking "Ouvrir WhatsApp" ALWAYS opens WhatsApp reliably (1 single window.open).
Future<void> showWhatsAppShareChooser({
  required BuildContext context,
  required String title,
  required VoidCallback onOpenWhatsApp,
  VoidCallback? onExportPdf,
  VoidCallback? onExportCsv,
}) async {
  bool includeCsv = false;
  bool pdfOpened = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.share_rounded, color: Color(0xFF16A34A), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Envoyer sur WhatsApp · $title',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Préparez vos pièces jointes (PDF / Excel) puis ouvrez WhatsApp :',
                style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
              ),
              const SizedBox(height: 12),
              if (onExportPdf != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    side: BorderSide(
                      color: pdfOpened
                          ? const Color(0xFF16A34A)
                          : Colors.blueGrey.withValues(alpha: 0.4),
                    ),
                  ),
                  icon: Icon(
                    pdfOpened
                        ? Icons.check_circle_rounded
                        : Icons.picture_as_pdf_rounded,
                    color:
                        pdfOpened ? const Color(0xFF16A34A) : Colors.redAccent,
                    size: 20,
                  ),
                  label: Text(
                    pdfOpened
                        ? '✅ PDF ouvert / prêt à joindre (cliquer pour rouvrir)'
                        : '1. Ouvrir / Enregistrer le PDF (A4)',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  onPressed: () {
                    onExportPdf();
                    setD(() => pdfOpened = true);
                  },
                ),
              if (onExportCsv != null) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: includeCsv,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('📊 Télécharger aussi le fichier Excel (CSV)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                      'Téléchargé automatiquement au clic sur Ouvrir WhatsApp',
                      style: TextStyle(fontSize: 11.5)),
                  onChanged: (v) => setD(() => includeCsv = v ?? false),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.send_rounded, size: 16),
            label: Text(
              includeCsv ? 'Excel + Ouvrir WhatsApp' : '💬 Ouvrir WhatsApp',
            ),
            onPressed: () {
              if (includeCsv && onExportCsv != null) onExportCsv();
              Navigator.of(ctx).pop();
              onOpenWhatsApp();
            },
          ),
        ],
      ),
    ),
  );
}
