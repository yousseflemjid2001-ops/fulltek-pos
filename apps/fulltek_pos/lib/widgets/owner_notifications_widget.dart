import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

Color _notifSeverityColor(String severity, PosPalette p) {
  switch (severity) {
    case 'urgent':
      return Colors.redAccent;
    case 'warning':
      return Colors.amber;
    case 'success':
      return p.success;
    default:
      return const Color(0xFF38BDF8);
  }
}

String _notifSeverityLabel(String severity) {
  switch (severity) {
    case 'urgent':
      return '🚨 URGENT';
    case 'warning':
      return '⚠️ ATTENTION';
    case 'success':
      return '✅ NOUVEAUTÉ';
    default:
      return 'ℹ️ INFO';
  }
}

/// Opens the full Owner Notification Center modal dialog.
Future<void> openOwnerNotificationsDialog(
  BuildContext context,
  PosStore store,
) async {
  // Refresh from cloud in background when dialog opens
  store.fetchOwnerNotifications();
  await showDialog<void>(
    context: context,
    builder: (ctx) => AnimatedBuilder(
      animation: store,
      builder: (ctx, _) {
        final p = FullTekThemes.paletteOf(ctx);
        final items = store.visibleOwnerNotifications;
        final unreadCount = store.unreadOwnerNotificationsCount;
        return AlertDialog(
          backgroundColor: p.surface,
          titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
          title: Row(
            children: [
              Icon(Icons.notifications_active_rounded, color: p.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications Full·Tek',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      unreadCount > 0
                          ? '$unreadCount message(s) non lu(s)'
                          : 'Tous les messages sont lus',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                icon: const Icon(Icons.refresh_rounded, size: 20),
                onPressed: () => store.fetchOwnerNotifications(),
              ),
              if (unreadCount > 0)
                TextButton(
                  onPressed: () => store.markAllOwnerNotificationsRead(),
                  child: const Text(
                    'Tout marquer lu',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          content: SizedBox(
            width: 520,
            height: 400,
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 42,
                          color: p.textMuted.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Aucune notification pour le moment.',
                          style: TextStyle(color: p.textMuted),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final n = items[i];
                      final id = '${n['id'] ?? ''}';
                      final sev = '${n['severity'] ?? 'info'}';
                      final c = _notifSeverityColor(sev, p);
                      final isRead = store.isOwnerNotificationRead(n);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isRead
                              ? p.surface
                              : c.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isRead
                                ? p.border
                                : c.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: c.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _notifSeverityLabel(sev),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: c,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${n['createdBy'] ?? 'Full·Tek Admin'}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (!isRead)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        store.markOwnerNotificationRead(id),
                                    icon: const Icon(Icons.check_rounded,
                                        size: 15),
                                    label: const Text(
                                      'OK compris',
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  )
                                else
                                  Text(
                                    '✓ Lu',
                                    style: TextStyle(
                                        fontSize: 11, color: p.textMuted),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${n['title'] ?? ''}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${n['message'] ?? ''}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    ),
  );
}

/// Compact Bell IconButton with live unread counter badge for Caisse & Back-Office headers.
class OwnerNotificationBellButton extends StatelessWidget {
  final PosStore store;
  final bool hideWhenEmpty;

  const OwnerNotificationBellButton({
    super.key,
    required this.store,
    this.hideWhenEmpty = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final list = store.visibleOwnerNotifications;
        if (hideWhenEmpty && list.isEmpty) return const SizedBox.shrink();
        final visible = store.isCurrentStaffOwnerOrManager || list.isNotEmpty;
        if (!visible) return const SizedBox.shrink();
        final p = FullTekThemes.paletteOf(context);
        final unread = store.unreadOwnerNotificationsCount;
        return Tooltip(
          message: unread > 0
              ? '🔔 $unread notification(s) Full·Tek non lue(s)'
              : '🔔 Notifications Full·Tek',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => openOwnerNotificationsDialog(context, store),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: unread > 0
                    ? Colors.redAccent.withValues(alpha: 0.16)
                    : p.surface.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: unread > 0
                      ? Colors.redAccent.withValues(alpha: 0.65)
                      : p.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    unread > 0
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_outlined,
                    size: 18,
                    color: unread > 0 ? Colors.redAccent : p.textPrimary,
                  ),
                  if (unread > 0) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$unread',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Sleek top alert banner shown in Caisse & Back-Office when an unread notification exists.
class OwnerNotificationBanner extends StatelessWidget {
  final PosStore store;

  const OwnerNotificationBanner({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final top = store.topUnreadOwnerNotification;
        if (top == null) return const SizedBox.shrink();
        final p = FullTekThemes.paletteOf(context);
        final sev = '${top['severity'] ?? 'info'}';
        final c = _notifSeverityColor(sev, p);
        final id = '${top['id'] ?? ''}';
        final totalUnread = store.unreadOwnerNotificationsCount;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.16),
            border: Border(
              bottom: BorderSide(color: c.withValues(alpha: 0.55), width: 1.2),
            ),
          ),
          child: Row(
            children: [
              Icon(
                sev == 'urgent'
                    ? Icons.warning_amber_rounded
                    : Icons.campaign_rounded,
                color: c,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () => openOwnerNotificationsDialog(context, store),
                  child: Text(
                    '${top['title'] ?? ''} — ${top['message'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => openOwnerNotificationsDialog(context, store),
                child: Text(
                  totalUnread > 1 ? 'Voir ($totalUnread)' : 'Lire',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: c,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => store.markOwnerNotificationRead(id),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 16, color: p.textMuted),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
