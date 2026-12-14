// Main screen after sign-in: the five tabs (Rides, Bookings, Drive, Alerts, Profile),
// the unread-alerts badge and reminders such as unpaid rides or unread messages.

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../lang.dart';
import '../style.dart';
import '../widgets.dart';
import 'bookings.dart';
import 'chat.dart';
import 'drive.dart';
import 'notifications.dart';
import 'profile.dart';
import 'search.dart';
import 'trip_done.dart';
import 'trip_manage.dart';

// Tab container of the student app.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final keys = List<GlobalKey>.generate(5, (_) => GlobalKey());
  final opened = <int>{0};
  int index = 0;
  int unread = 0;
  Json? pending;
  final shown = <String>{};
  bool sheetOpen = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    loadUnread();
    loadPending(show: true);
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      loadUnread();
      loadPending();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> loadUnread() async {
    int count;
    try {
      count = asRows(await db.from('notifications').select('notification_id').eq('is_read', false)).length;
    } catch (_) {
      return;
    }
    setUnread(count);
  }

  int pendingCount(String field) {
    final value = pending?[field];
    return value is num ? value.toInt() : 0;
  }

  // Loads reminders that need action (pending_actions): unpaid rides, payments to confirm, unread messages.
  Future<void> loadPending({bool show = false}) async {
    Json? next;
    try {
      final list = await rows('pending_actions', {'p_student': Me.id});
      next = list.isEmpty ? null : list.first;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => pending = next);
    final booking = next?['unpaid_booking'];
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (show && onTop && booking is String && !shown.contains(booking)) {
      await openTripDone(booking);
    }
  }

  // Opens the end-of-trip sheet for a booking: final share, "I have paid" and rating.
  Future<void> openTripDone(String bookingId) async {
    if (sheetOpen) return;
    shown.add(bookingId);
    Json? booking;
    try {
      for (final b in await rows('my_bookings', {'p_student': Me.id})) {
        if (b['booking_id'] == bookingId) booking = b;
      }
    } catch (_) {
      return;
    }
    if (booking == null || !mounted) return;
    sheetOpen = true;
    await showTripDone(context, booking);
    sheetOpen = false;
    if (!mounted) return;
    refreshTab(1);
    await loadPending();
    loadUnread();
  }

  Future<void> openChat(String tripId) async {
    final p = pending;
    await Navigator.push<void>(
      context,
      pageRoute<void>(
        ChatScreen(
          tripId: tripId,
          title: routeTitle(p?['chat_origin'], p?['chat_destination']),
          closed: p?['chat_closed'] == true,
        ),
      ),
    );
    if (!mounted) return;
    refreshTab(1);
    refreshTab(2);
    await loadPending();
  }

  Future<void> openCollect(String tripId) async {
    await Navigator.push<void>(context, pageRoute<void>(TripManageScreen(tripId: tripId)));
    if (!mounted) return;
    refreshTab(2);
    await loadPending();
    loadUnread();
  }

  void refreshTab(int i) {
    final state = keys[i].currentState;
    if (state is LoadState) {
      state.refresh();
    }
  }

  Widget banner(String text, Color color, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: CupertinoColors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Tx(text, style: Txt.subhead.copyWith(color: CupertinoColors.white, fontWeight: FontWeight.w600)),
            ),
            const Chevron(color: CupertinoColors.white),
          ],
        ),
      ),
    );
  }

  List<Widget> banners() {
    final unpaid = pendingCount('unpaid_rides');
    final collect = pendingCount('payments_to_collect');
    final booking = pending?['unpaid_booking'];
    final trip = pending?['collect_trip'];
    final unread = pendingCount('unread_messages');
    final chat = pending?['chat_trip'];
    return [
      if (unread > 0 && chat is String)
        banner(
          unread == 1 ? '1 new message in a trip chat' : '$unread new messages in the trip chat',
          Palette.tint,
          CupertinoIcons.chat_bubble_2_fill,
          () => openChat(chat),
        ),
      if (unpaid > 0 && booking is String)
        banner(
          unpaid == 1 ? 'You have a ride to pay for' : 'You have $unpaid rides to pay for',
          Palette.red,
          CupertinoIcons.money_dollar_circle_fill,
          () => openTripDone(booking),
        ),
      if (collect > 0 && trip is String)
        banner(
          collect == 1 ? '1 payment to collect' : '$collect payments to collect',
          Palette.green,
          CupertinoIcons.money_dollar_circle_fill,
          () => openCollect(trip),
        ),
    ];
  }

  void setUnread(int value) {
    if (mounted && value != unread) {
      setState(() => unread = value);
    }
  }

  void select(int i) {
    final state = keys[i].currentState;
    if (state is LoadState) {
      state.refresh();
    }
    setState(() {
      index = i;
      opened.add(i);
    });
    loadUnread();
    loadPending(show: true);
  }

  Widget tab(int i) {
    if (!opened.contains(i)) return const SizedBox.shrink();
    switch (i) {
      case 0:
        return SearchScreen(key: keys[0]);
      case 1:
        return BookingsScreen(key: keys[1]);
      case 2:
        return DriveScreen(key: keys[2]);
      case 3:
        return NotificationsScreen(key: keys[3], onUnread: setUnread);
      default:
        return ProfileScreen(key: keys[4]);
    }
  }

  Widget bell(IconData icon) => badged(icon, unread);

  Widget badged(IconData icon, int unread) {
    if (unread == 0) return Icon(icon);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        PositionedDirectional(
          end: -7,
          top: -3,
          child: Container(
            height: 16,
            constraints: const BoxConstraints(minWidth: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Palette.red, borderRadius: BorderRadius.circular(8)),
            child: Text(
              unread > 99 ? '99+' : '$unread',
              style: const TextStyle(
                fontFamily: Txt.font, fontFamilyFallback: Txt.fallback,
                fontSize: 10.5,
                height: 1.1,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: CupertinoColors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bars = banners();
    final stack = IndexedStack(
      index: index,
      sizing: StackFit.expand,
      children: [for (var i = 0; i < 5; i++) tab(i)],
    );
    return Scaffold(
      body: bars.isEmpty
          ? stack
          : Column(
              children: [
                Container(
                  color: pendingCount('unread_messages') > 0
                      ? Palette.tint
                      : (pendingCount('unpaid_rides') > 0 ? Palette.red : Palette.green),
                  child: SafeArea(bottom: false, child: Column(mainAxisSize: MainAxisSize.min, children: bars)),
                ),
                Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: stack)),
              ],
            ),
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: index,
        onTap: select,
        activeColor: Palette.tint,
        backgroundColor: Palette.bar,
        items: [
          BottomNavigationBarItem(icon: const Icon(CupertinoIcons.search), label: tr('Rides')),
          BottomNavigationBarItem(
            icon: badged(CupertinoIcons.ticket, pendingCount('unpaid_rides')),
            activeIcon: badged(CupertinoIcons.ticket_fill, pendingCount('unpaid_rides')),
            label: tr('Bookings'),
          ),
          BottomNavigationBarItem(
            icon: badged(CupertinoIcons.car, pendingCount('payments_to_collect')),
            activeIcon: badged(CupertinoIcons.car_fill, pendingCount('payments_to_collect')),
            label: tr('Drive'),
          ),
          BottomNavigationBarItem(
            icon: bell(CupertinoIcons.bell),
            activeIcon: bell(CupertinoIcons.bell_fill),
            label: tr('Alerts'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(CupertinoIcons.person_crop_circle),
            activeIcon: const Icon(CupertinoIcons.person_crop_circle_fill),
            label: tr('Profile'),
          ),
        ],
      ),
    );
  }
}
