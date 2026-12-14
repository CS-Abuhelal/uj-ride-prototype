// Bookings tab: the passenger's requests and bookings, journey plans (way back),
// cancel, "I have paid", rating the driver, reporting and the trip chat.

import 'package:flutter/cupertino.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';
import 'chat.dart';
import 'map.dart';

// Passenger bookings screen.
class BookingsScreen extends StatefulWidget {
  const BookingsScreen({super.key});

  @override
  State<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends LoadState<BookingsScreen> {
  List<Json> bookings = <Json>[];
  List<Json> plans = <Json>[];
  int tab = 0;

  @override
  // Loads the bookings (my_bookings) and journey plans (my_journey_plans).
  Future<void> fetch() async {
    bookings = await rows('my_bookings', {'p_student': Me.id});
    plans = await rows('my_journey_plans', {'p_student': Me.id});
  }

  bool isOpen(Json b) {
    return (b['status'] == 'PENDING' || b['status'] == 'CONFIRMED') && b['trip_status'] == 'PUBLISHED';
  }

  bool isUpcoming(Json b) {
    return (b['status'] == 'PENDING' || b['status'] == 'CONFIRMED') &&
        (b['trip_status'] == 'PUBLISHED' || b['trip_status'] == 'IN_PROGRESS');
  }

  // Cancels a booking (cancel_booking).
  Future<void> cancel(Json b) async {
    final yes = await confirm(
      context,
      'Cancel This Seat?',
      'The driver will be told and the seat becomes free for someone else.',
      action: 'Cancel Seat',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('cancel_booking', {'p_passenger': Me.id, 'p_booking': b['booking_id']}),
      success: 'Seat Cancelled',
    );
    if (ok) {
      await refresh();
    }
  }

  // Tells the driver that the share was paid (mark_paid); allowed only after the trip is completed.
  Future<void> markPaid(Json b) async {
    final yes = await confirm(
      context,
      'Have You Paid?',
      'Tap "I Have Paid" only after you gave ${money(b['final_share'])} to the driver (cash, STC Pay or bank transfer).',
      action: 'I Have Paid',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('mark_paid', {'p_passenger': Me.id, 'p_booking': b['booking_id']}),
      success: 'Driver Notified',
    );
    if (ok) {
      await refresh();
    }
  }

  // Reports the driver to the administrators (report_student).
  Future<void> report(Json b) async {
    final input = await askReport(context, title: 'Report the Driver');
    if (input == null || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('report_student', {
        'p_reporter': Me.id,
        'p_reported': b['driver_id'],
        'p_trip': b['trip_id'],
        'p_reason': input.reason,
        'p_details': input.details,
      }),
      success: 'Report Sent',
    );
    if (ok) {
      await refresh();
    }
  }

  Future<void> openChat(Json b, bool closed) async {
    await Navigator.push<void>(
      context,
      pageRoute<void>(
        ChatScreen(
          tripId: b['trip_id'].toString(),
          title: routeTitle(b['origin'], b['destination']),
          closed: closed,
        ),
      ),
    );
    if (mounted) {
      await refresh();
    }
  }

  // Rates the driver from 1 to 5 stars (rate_student).
  Future<void> rate(Json b) async {
    final input = await askRating(context, title: 'Rate the Driver', name: '${b['driver_name']}');
    if (input == null || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('rate_student', {
        'p_rater': Me.id,
        'p_trip': b['trip_id'],
        'p_rated': b['driver_id'],
        'p_stars': input.stars,
        'p_comment': input.comment,
      }),
      success: 'Rating Sent',
    );
    if (ok) {
      await refresh();
    }
  }

  // Plans a way back: links a return trip to this booking (create_journey_plan).
  Future<void> plan(Json b) async {
    final outward = localTime(b['departure_time']) ?? DateTime.now();
    final candidates = bookings.where((other) {
      final time = localTime(other['departure_time']);
      return other['booking_id'] != b['booking_id'] && isOpen(other) && time != null && time.isAfter(outward);
    }).toList();
    final choice = await pickChoice<String>(
      context,
      title: 'Way Back',
      message: candidates.isEmpty
          ? 'You have no later booking yet. You can save the plan now and add the way back later.'
          : 'Choose the booking that brings you back.',
      choices: [
        for (final c in candidates)
          Choice('${routeTitle(c['origin'], c['destination'])}, ${fmtDateTime(c['departure_time'])}', c['booking_id'].toString()),
        const Choice('No way back yet', ''),
      ],
    );
    if (choice == null || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('create_journey_plan', {
        'p_passenger': Me.id,
        'p_outward': b['booking_id'],
        'p_return': choice.isEmpty ? null : choice,
      }),
      success: 'Plan Saved',
    );
    if (ok) {
      await refresh();
    }
  }

  // Removes a journey plan (remove_journey_plan).
  Future<void> removePlan(Json p) async {
    final ok = await runAction(
      context,
      () => rpc('remove_journey_plan', {'p_passenger': Me.id, 'p_plan': p['plan_id']}),
      success: 'Plan Removed',
    );
    if (ok) {
      await refresh();
    }
  }

  Widget plansSection() {
    return Section(
      header: 'Journey plans',
      indent: 60,
      children: [
        for (final p in plans)
          Item(
            icon: p['has_return'] == true ? CupertinoIcons.arrow_2_squarepath : CupertinoIcons.exclamationmark_triangle_fill,
            iconColor: p['has_return'] == true ? Palette.indigo : Palette.orange,
            title: routeTitle(p['outward_origin'], p['outward_destination']),
            subtitle: p['has_return'] == true
                ? 'Go ${fmtDateTime(p['outward_departure'])}\nBack ${fmtDateTime(p['return_departure'])}'
                : 'Go ${fmtDateTime(p['outward_departure'])}\nNo way back booked yet',
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(32, 32),
              onPressed: () => removePlan(p),
              child: const Icon(CupertinoIcons.trash, size: 20, color: Palette.red),
            ),
          ),
      ],
    );
  }

  Widget bookingCard(Json b) {
    final status = b['status'];
    final open = isOpen(b);
    final completed = status == 'COMPLETED';
    final canChat = status == 'CONFIRMED' || completed;
    final share = b['final_share'] ?? b['estimated_share'];
    final car = '${b['vehicle_model']} · ${b['vehicle_color']}';
    final given = b['my_rating'];
    final unread = b['unread_messages'];
    final actions = <Widget>[
      if (completed && given == null)
        TintButton('Rate Driver', icon: CupertinoIcons.star_fill, onPressed: () => rate(b), color: Palette.orange, ink: Palette.orangeInk),
      if (completed && b['payment_status'] == 'UNPAID')
        TintButton('I Have Paid', onPressed: () => markPaid(b), icon: CupertinoIcons.checkmark_alt, filled: true, color: Palette.green),
      if (canChat)
        TintButton(
          unread is num && unread > 0 ? 'Chat ($unread)' : 'Chat',
          icon: CupertinoIcons.chat_bubble_2_fill,
          filled: unread is num && unread > 0,
          onPressed: () => openChat(b, completed),
        ),
      if (isUpcoming(b))
        TintButton(
          'Map',
          icon: CupertinoIcons.map_fill,
          onPressed: () => openTripMap(context, b['trip_id'], routeTitle(b['origin'], b['destination'])),
          color: Palette.teal,
          ink: const Color(0xFF1F7A8C),
        ),
      if (open)
        TintButton('Way Back', icon: CupertinoIcons.arrow_2_squarepath, onPressed: () => plan(b), color: Palette.indigo, ink: Palette.indigoInk),
      if (open)
        TintButton('Cancel', onPressed: () => cancel(b), color: Palette.red, ink: Palette.redInk),
      if (completed)
        TintButton('Report', icon: CupertinoIcons.flag, onPressed: () => report(b), color: Palette.gray, ink: Palette.grayInk),
    ];
    return TripCard(
      departure: b['departure_time'],
      origin: b['origin'],
      destination: b['destination'],
      topRight: StatusPill(status),
      footer: PersonLine(
        name: b['driver_name'],
        badge: RatingBadge(average: b['driver_rating'], count: b['driver_ratings']),
        detail: b['plate_number'] == null ? car : '$car · ${b['plate_number']}',
        trailing: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(money(share), style: Txt.headline),
            Tx(b['final_share'] == null ? 'estimated' : 'your share', style: Txt.caption),
          ],
        ),
      ),
      children: [
        if (b['pickup_point'] != null && open)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Icon(CupertinoIcons.location, size: 15, color: Palette.gray),
                const SizedBox(width: 6),
                Expanded(child: Tx('Pickup: ${b['pickup_point']}', style: Txt.footnote)),
              ],
            ),
          ),
        if (completed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Tx('Payment', style: Txt.footnote),
                const SizedBox(width: 8),
                StatusPill(b['payment_status'], payment: true),
              ],
            ),
          ),
        if (given is num)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Tx('Your rating', style: Txt.footnote),
                const SizedBox(width: 8),
                for (var i = 1; i <= 5; i++)
                  Icon(i <= given ? CupertinoIcons.star_fill : CupertinoIcons.star, size: 15, color: Palette.orange),
              ],
            ),
          ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(spacing: 8, runSpacing: 8, children: actions),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return page(
      title: 'Bookings',
      children: () {
        final list = bookings.where((b) => tab == 0 ? isUpcoming(b) : !isUpcoming(b)).toList();
        return [
          ...suspendedNotice(),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: tab,
              children: const {
                0: Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Tx('Upcoming')),
                1: Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Tx('Past')),
              },
              onValueChanged: (value) => setState(() => tab = value ?? 0),
            ),
          ),
          if (tab == 0 && plans.isNotEmpty) plansSection(),
          if (list.isEmpty)
            EmptyBox(
              icon: CupertinoIcons.ticket,
              title: tab == 0 ? 'No Upcoming Rides' : 'No Past Rides',
              text: tab == 0 ? 'Find a ride and request a seat.' : null,
            ),
          for (final b in list) bookingCard(b),
        ];
      },
    );
  }
}
