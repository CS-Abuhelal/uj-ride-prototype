// Trip chat. Only the driver and confirmed passengers of a trip can read and send messages;
// the database enforces this.

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../lang.dart';
import '../style.dart';
import '../widgets.dart';

// Chat of one trip.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.tripId, required this.title, this.closed = false});

  final String tripId;
  final String title;
  final bool closed;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends LoadState<ChatScreen> {
  final input = TextEditingController();
  List<Json> messages = <Json>[];
  Timer? timer;
  bool sending = false;
  int seen = -1;

  @override
  void initState() {
    super.initState();
    if (widget.closed) return;
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!loading && error == null) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  // Loads the messages (trip_messages) and marks them as read (mark_chat_read).
  Future<void> fetch() async {
    messages = await rows('trip_messages', {'p_student': Me.id, 'p_trip': widget.tripId});
    if (messages.length != seen) {
      seen = messages.length;
      try {
        await rpc('mark_chat_read', {'p_student': Me.id, 'p_trip': widget.tripId});
      } catch (_) {
        seen = -1;
      }
    }
  }

  // Sends a message (send_message).
  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    final ok = await runAction(
      context,
      () => rpc('send_message', {'p_sender': Me.id, 'p_trip': widget.tripId, 'p_body': text}),
    );
    if (ok) {
      input.clear();
      await refresh();
    }
    if (mounted) {
      setState(() => sending = false);
    }
  }

  Widget bubble(Json m, bool showName) {
    final mine = m['is_mine'] == true;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (showName && !mine)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, top: 8, bottom: 2),
              child: Text(m['sender_name'].toString(), style: Txt.caption),
            ),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            constraints: const BoxConstraints(maxWidth: 290),
            decoration: BoxDecoration(
              color: mine ? Palette.tint : Palette.bubble,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              m['body'].toString(),
              style: Txt.body.copyWith(color: mine ? CupertinoColors.white : Palette.label),
            ),
          ),
        ],
      ),
    );
  }

  Widget list() {
    if (loading) return const LoadingBox();
    if (error != null) return ErrorBox(message: error!, onRetry: reload);
    if (messages.isEmpty) {
      return Center(
        child: EmptyBox(
          icon: CupertinoIcons.chat_bubble_2,
          title: widget.closed ? 'No Messages' : 'No Messages Yet',
          text: widget.closed ? null : 'Agree on the meeting point and time here.',
        ),
      );
    }
    final reversed = messages.reversed.toList();
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      itemCount: reversed.length,
      itemBuilder: (context, i) {
        final m = reversed[i];
        final older = i + 1 < reversed.length ? reversed[i + 1] : null;
        final showName = older == null || older['sender_id'] != m['sender_id'];
        final showTime = older == null ||
            (localTime(m['sent_at'])?.difference(localTime(older['sent_at']) ?? DateTime(2000)).inMinutes ?? 0) > 30;
        return Column(
          children: [
            if (showTime)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Text(fmtDateTime(m['sent_at']), style: Txt.caption),
              ),
            bubble(m, showName),
          ],
        );
      },
    );
  }

  Widget closedNote() {
    return const SizedBox(
      width: double.infinity,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Tx(
          'This trip has ended. The chat can only be read.',
          textAlign: TextAlign.center,
          style: Txt.footnote,
        ),
      ),
    );
  }

  Widget composer() {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CupertinoTextField(
              controller: input,
              placeholder: tr('Message'),
              minLines: 1,
              maxLines: 4,
              style: Txt.body,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Palette.separator, width: 0.8),
              ),
              onSubmitted: (_) => send(),
            ),
          ),
          const SizedBox(width: 6),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(36, 36),
            onPressed: sending ? null : send,
            child: const Icon(CupertinoIcons.arrow_up_circle_fill, size: 34, color: Palette.tint),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.card,
      appBar: CupertinoNavigationBar(
        middle: Text(widget.title, overflow: TextOverflow.ellipsis),
        backgroundColor: Palette.bar,
        transitionBetweenRoutes: false,
      ),
      body: Column(
        children: [
          Expanded(child: list()),
          Container(
            decoration: const BoxDecoration(
              color: Palette.bar,
              border: Border(top: BorderSide(color: Palette.separator, width: 0.0)),
            ),
            child: SafeArea(top: false, child: widget.closed ? closedNote() : composer()),
          ),
        ],
      ),
    );
  }
}
