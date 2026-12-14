// Alerts tab: notifications created by the database at every step of a request and a trip.

import 'package:flutter/cupertino.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onUnread});

  final ValueChanged<int>? onUnread;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends LoadState<NotificationsScreen> {
  List<Json> items = <Json>[];

  @override
  Future<void> fetch() async {
    items = asRows(await db.from('notifications').select().order('created_at', ascending: false).limit(100));
    widget.onUnread?.call(items.where((n) => n['is_read'] != true).length);
  }

  // Marks all notifications as read (mark_notifications_read).
  Future<void> markAll() async {
    final ok = await runAction(context, () => rpc('mark_notifications_read', {'p_student': Me.id}));
    if (ok) {
      await refresh();
    }
  }

  Widget row(Json n) {
    final unread = n['is_read'] != true;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 18,
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: unread
                  ? Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(color: Palette.tint, shape: BoxShape.circle),
                    )
                  : const SizedBox(height: 9),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tx(
                  n['body'].toString(),
                  style: unread ? Txt.callout.copyWith(fontWeight: FontWeight.w600) : Txt.callout,
                ),
                const SizedBox(height: 3),
                Text(fmtDateTime(n['created_at']), style: Txt.footnote),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unread = items.where((n) => n['is_read'] != true).length;
    return page(
      title: 'Alerts',
      trailing: unread == 0
          ? null
          : CupertinoButton(padding: EdgeInsets.zero, onPressed: markAll, child: const Tx('Read All')),
      children: () => [
        if (items.isEmpty)
          const EmptyBox(
            icon: CupertinoIcons.bell_slash,
            title: 'No Alerts',
            text: 'Seat requests, confirmations and payments will appear here.',
          )
        else
          Section(indent: 30, children: [for (final n in items) row(n)]),
      ],
    );
  }
}
