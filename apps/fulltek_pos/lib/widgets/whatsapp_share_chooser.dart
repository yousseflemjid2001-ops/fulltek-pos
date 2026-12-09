import 'package:flutter/material.dart';

/// Unified WhatsApp share dialog allowing the user to pick whether to attach /
/// download PDF, Excel (CSV), or BOTH alongside opening WhatsApp with the summary.
Future<void> showWhatsAppShareChooser({
  required BuildContext context,
  required String title,
  required VoidCallback onOpenWhatsApp,
  VoidCallback? onExportPdf,
  VoidCallback? onExportCsv,
}) async {
  bool includePdf = onExportPdf != null;
  bool includeCsv = false;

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
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choisissez les formats à préparer pour votre envoi WhatsApp :',
                style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
              ),
              const SizedBox(height: 10),
              if (onExportPdf != null)
                CheckboxListTile(
                  value: includePdf,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('📄 Document PDF (A4)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Ouvre / télécharge le PDF prêt à joindre',
                      style: TextStyle(fontSize: 11.5)),
                  onChanged: (v) => setD(() => includePdf = v ?? false),
                ),
              if (onExportCsv != null)
                CheckboxListTile(
                  value: includeCsv,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('📊 Fichier Excel (CSV)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Télécharge le tableau Excel/CSV prêt à joindre',
                      style: TextStyle(fontSize: 11.5)),
                  onChanged: (v) => setD(() => includeCsv = v ?? false),
                ),
              if (onExportPdf != null && onExportCsv != null) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(Icons.done_all_rounded, size: 15),
                    label: const Text('Cocher PDF + Excel ensemble',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onPressed: () => setD(() {
                      includePdf = true;
                      includeCsv = true;
                    }),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.send_rounded, size: 16),
            label: Text(
              includePdf && includeCsv
                  ? 'PDF + Excel + WhatsApp'
                  : (includePdf
                      ? 'PDF + WhatsApp'
                      : (includeCsv ? 'Excel + WhatsApp' : 'Ouvrir WhatsApp')),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              if (includeCsv && onExportCsv != null) onExportCsv();
              if (includePdf && onExportPdf != null) onExportPdf();
              onOpenWhatsApp();
            },
          ),
        ],
      ),
    ),
  );
}
