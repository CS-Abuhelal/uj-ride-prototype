// Trip screen for the driver: requests, boarding, start, completion, payments and reports.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';
import 'chat.dart';
import 'map.dart';

class TripManageScreen extends StatefulWidget {
  const TripManageScreen({super.key, required this.tripId});

  final String tripId;

  @override
  State<TripManageScreen> createState() => _TripManageScreenState();
}

class _TripManageScreenState extends LoadState<TripManageScreen> {
  Json? trip;
  List<Json> requests = <Json>[];
  bool busy = false;

  @override
  // Loads the trip (my_trips) and its requests and bookings (trip_requests).
  Future<void> fetch() async {
    final all = await rows('my_trips', {'p_driver': Me.id});
    Json? found;
    for (final t in all) {
      if (t['trip_id'].toString() == widget.tripId) {
        found = t;
      }
    }
    trip = found;
    requests = await rows('trip_requests', {'p_driver': Me.id, 'p_trip': widget.tripId});
  }

  Future<void> act(Future<dynamic> Function() action, {String? success}) async {
    final ok = await runAction(context, action, success: success);
    if (ok) {
      await refresh();
    }
  }

  // Accepts or declines a request (respond_to_request); a seat is taken only on accept.
  Future<void> respond(Json b, bool accept) async {
    String? reason;
    if (!accept) {
      reason = await askText(
        context,
        title: 'Decline Request',
        message: '${b['passenger_name']} will be told. A reason is optional.',
        label: 'Reason',
        action: 'Decline',
        lines: 3,
      );
      if (reason == null || !mounted) return;
    }
    final String? reasonText = (reason == null || reason.isEmpty) ? null : reason;
    await act(
      () => rpc('respond_to_request', {
        'p_driver': Me.id,
        'p_booking': b['booking_id'],
        'p_accept': accept,
        'p_reason': reasonText,
      }),
      success: accept ? 'Seat Confirmed' : 'Request Declined',
    );
  }

  // Marks whether a confirmed passenger got in the car (mark_boarded).
  Future<void> board(Json b, bool value) async {
    await act(() => rpc('mark_boarded', {'p_driver': Me.id, 'p_booking': b['booking_id'], 'p_boarded': value}));
  }

  // Starts the trip (start_trip): allowed from 30 minutes before departure with at least one
  // passenger on board. The final share (total cost / passengers on board) is fixed here.
  Future<void> start() async {
    final departure = localTime(trip?['departure_time']);
    if (departure != null) {
      final opens = departure.subtract(const Duration(minutes: 30));
      if (DateTime.now().isBefore(opens)) {
        await showError(
          context,
          'Too Early to Start',
          detail: 'A trip can be started from 30 minutes before departure. This one opens ${fmtDateTime(opens)}.',
        );
        return;
      }
    }
    if (!requests.any((b) => b['status'] == 'CONFIRMED' && b['boarded'] == true)) {
      await showError(
        context,
        'Nobody Is on Board',
        detail: 'Switch on each passenger who is in the car, then start the trip.',
      );
      return;
    }
    if (!mounted) return;
    final yes = await confirm(
      context,
      'Start the Trip?',
      'Confirmed passengers who are not switched to "On board" lose their seat. The cost is split between the passengers on board.',
      action: 'Start',
    );
    if (!yes || !mounted) return;
    setState(() => busy = true);
    try {
      final share = await rpc('start_trip', {'p_driver': Me.id, 'p_trip': widget.tripId});
      if (mounted) {
        showDone(context, 'Trip Started\nEach pays ${money(share)}');
      }
      await refresh();
    } catch (e) {
      if (mounted) {
        await showError(context, errorText(e));
      }
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  // Completes the trip on arrival (complete_trip).
  Future<void> complete() async {
    setState(() => busy = true);
    await act(
      () => rpc('complete_trip', {'p_driver': Me.id, 'p_trip': widget.tripId}),
      success: 'Trip Completed',
    );
    if (mounted) {
      setState(() => busy = false);
    }
  }

  // Cancels the trip before it starts (cancel_trip); passengers are notified.
  Future<void> cancelTrip() async {
    final reason = await askText(
      context,
      title: 'Cancel This Trip?',
      message: 'Every passenger will be told.',
      label: 'Reason (optional)',
      action: 'Cancel Trip',
      lines: 3,
    );
    if (reason == null || !mounted) return;
    await act(
      () => rpc('cancel_trip', {
        'p_driver': Me.id,
        'p_trip': widget.tripId,
        'p_reason': reason.isEmpty ? null : reason,
      }),
      success: 'Trip Cancelled',
    );
  }

  // Confirms that a passenger paid (confirm_payment); only the driver of the trip can do this.
  Future<void> confirmPayment(Json b) async {
    await act(
      () => rpc('confirm_payment', {'p_driver': Me.id, 'p_booking': b['booking_id']}),
      success: 'Payment Confirmed',
    );
  }

  // Reports a passenger to the administrators (report_student).
  Future<void> report(Json b) async {
    final input = await askReport(context, title: 'Report Passenger');
    if (input == null || !mounted) return;
    await act(
      () => rpc('report_student', {
        'p_reporter': Me.id,
        'p_reported': b['passenger_id'],
        'p_trip': widget.tripId,
        'p_reason': input.reason,
        'p_details': input.details,
      }),
      success: 'Report Sent',
    );
  }

  // Rates a passenger after the trip (rate_student).
  Future<void> rate(Json b) async {
    final input = await askRating(context, title: 'Rate the Passenger', name: '${b['passenger_name']}');
    if (input == null || !mounted) return;
    await act(
      () => rpc('rate_student', {
        'p_rater': Me.id,
        'p_trip': widget.tripId,
        'p_rated': b['passenger_id'],
        'p_stars': input.stars,
        'p_comment': input.comment,
      }),
      success: 'Rating Sent',
    );
  }

  Future<void> more(Json b) async {
    final canRate = b['status'] == 'COMPLETED' && b['my_rating'] == null;
    final choice = await pickChoice<String>(
      context,
      title: '${b['passenger_name']}',
      choices: [
        if (canRate) const Choice('Rate Passenger', 'rate'),
        const Choice('Report Passenger', 'report', destructive: true),
      ],
    );
    if (!mounted) return;
    if (choice == 'rate') {
      await rate(b);
    } else if (choice == 'report') {
      await report(b);
    }
  }

  Widget requestRow(Json b) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PersonLine(
            name: b['passenger_name'],
            badge: RatingBadge(average: b['passenger_rating'], count: b['passenger_ratings']),
            detail: 'Pickup: ${b['pickup_point'] ?? 'meeting point'}',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TintButton('Decline', onPressed: () => respond(b, false), color: Palette.red, ink: Palette.redInk),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TintButton('Accept', onPressed: () => respond(b, true), color: Palette.green, filled: true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget passengerRow(Json b, String tripStatus) {
    final status = b['status'];
    Widget trailing;
    String detail;
    if (status == 'CONFIRMED' && tripStatus == 'PUBLISHED') {
      detail = b['boarded'] == true ? 'On board' : 'Not on board yet';
      trailing = CupertinoSwitch(value: b['boarded'] == true, onChanged: (v) => board(b, v));
    } else if (status == 'COMPLETED' && b['payment_status'] == 'PAID_DECLARED') {
      detail = 'Says paid ${money(b['final_share'])}';
      trailing = TintButton('Confirm', onPressed: () => confirmPayment(b), color: Palette.green, filled: true);
    } else if (status == 'COMPLETED' && b['payment_status'] == 'UNPAID') {
      detail = 'Share ${money(b['final_share'])}';
      trailing = TintButton('Received', onPressed: () => confirmPayment(b), color: Palette.green, ink: Palette.greenInk);
    } else if (status == 'COMPLETED') {
      detail = 'Share ${money(b['final_share'])}';
      trailing = StatusPill(b['payment_status'], payment: true);
    } else if (status == 'CONFIRMED') {
      detail = b['final_share'] == null ? 'Confirmed' : 'Share ${money(b['final_share'])}';
      trailing = const StatusPill('CONFIRMED');
    } else {
      detail = (b['pickup_point'] ?? '').toString();
      trailing = StatusPill(status);
    }
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: PersonLine(
        name: b['passenger_name'],
        badge: RatingBadge(average: b['passenger_rating'], count: b['passenger_ratings']),
        detail: detail,
        trailing: tripStatus == 'PUBLISHED'
            ? trailing
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  trailing,
                  const SizedBox(width: 6),
                  const Icon(CupertinoIcons.ellipsis, size: 18, color: Palette.tertiary),
                ],
              ),
      ),
    );
    if (tripStatus == 'PUBLISHED') return row;
    return Pressable(onTap: () => more(b), child: row);
  }

  Widget passengersSection(List<Json> riders, String tripStatus) {
    String? footer;
    if (tripStatus == 'PUBLISHED') {
      footer = 'Switch on each passenger when they get in the car, then start the trip. You can start from 30 minutes before departure.';
    } else if (tripStatus == 'COMPLETED') {
      footer = 'Tap Received when a passenger gives you his share. You do not need to wait for him to tap I Have Paid.';
    }
    return Section(
      header: tripStatus == 'COMPLETED' ? 'Payments' : 'Passengers',
      footer: footer,
      indent: 63,
      children: riders.isEmpty
          ? [const Item(title: 'No confirmed passengers yet', titleColor: Palette.secondary)]
          : [for (final b in riders) passengerRow(b, tripStatus)],
    );
  }

  Widget? bottomAction(String status) {
    if (status == 'PUBLISHED') {
      return Row(
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onPressed: busy ? null : cancelTrip,
            child: const Tx('Cancel Trip', style: TextStyle(color: Palette.red)),
          ),
          const SizedBox(width: 8),
          Expanded(child: PrimaryButton('Start Trip', icon: CupertinoIcons.play_fill, onPressed: start, busy: busy)),
        ],
      );
    }
    if (status == 'IN_PROGRESS') {
      return PrimaryButton('Complete Trip', icon: CupertinoIcons.flag_fill, color: Palette.green, onPressed: complete, busy: busy);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final tripStatus = (t?['status'] ?? '').toString();
    return Scaffold(
      body: page(
        title: 'Trip',
        bottom: t == null ? null : bottomAction(tripStatus),
        children: () {
          if (t == null) {
            return [const EmptyBox(icon: CupertinoIcons.car, title: 'Trip Not Found')];
          }
          final pending = requests.where((b) => b['status'] == 'PENDING').toList();
          final unread = t['unread_messages'];
          final riders = requests.where((b) => b['status'] == 'CONFIRMED' || b['status'] == 'COMPLETED').toList();
          final others = requests.where((b) => !pending.contains(b) && !riders.contains(b)).toList();
          return [
            TripCard(
              departure: t['departure_time'],
              origin: t['origin'],
              destination: t['destination'],
              topRight: StatusPill(tripStatus),
              footer: Row(
                children: [
                  const Icon(CupertinoIcons.person_2_fill, size: 17, color: Palette.gray),
                  const SizedBox(width: 6),
                  Tx('${t['confirmed_seats']} of ${t['offered_seats']} seats', style: Txt.subheadSecondary),
                  const Spacer(),
                  Tx('Total ${money(t['total_cost'])}', style: Txt.subheadSecondary),
                ],
              ),
            ),
            if (tripStatus == 'COMPLETED') passengersSection(riders, tripStatus),
            Section(
              indent: 60,
              children: [
                Item(
                  icon: CupertinoIcons.location_solid,
                  iconColor: Palette.red,
                  title: 'Meeting point',
                  subtitle: '${t['meeting_point']}',
                  chevron: true,
                  onTap: () => openTripMap(context, widget.tripId, routeTitle(t['origin'], t['destination'])),
                ),
                Item(
                  icon: CupertinoIcons.car_detailed,
                  title: '${t['vehicle_model']} · ${t['vehicle_color']}',
                  subtitle: '${t['plate_number']}',
                ),
                Item(
                  icon: CupertinoIcons.chat_bubble_2_fill,
                  iconColor: Palette.green,
                  title: 'Trip chat',
                  trailing: unread is num && unread > 0 ? CountBadge(unread.toInt()) : null,
                  chevron: true,
                  onTap: () async {
                    await Navigator.push<void>(
                      context,
                      pageRoute<void>(
                        ChatScreen(
                          tripId: widget.tripId,
                          title: routeTitle(t['origin'], t['destination']),
                          closed: tripStatus == 'COMPLETED' || tripStatus == 'CANCELLED',
                        ),
                      ),
                    );
                    if (mounted) {
                      await refresh();
                    }
                  },
                ),
              ],
            ),
            if (pending.isNotEmpty)
              Section(
                header: pending.length == 1 ? '1 seat request' : '${pending.length} seat requests',
                indent: 0,
                children: [for (final b in pending) requestRow(b)],
              ),
            if (tripStatus != 'COMPLETED') passengersSection(riders, tripStatus),
            if (others.isNotEmpty)
              Section(
                header: 'Other requests',
                indent: 63,
                children: [for (final b in others) passengerRow(b, tripStatus)],
              ),
          ];
        },
      ),
    );
  }
}
