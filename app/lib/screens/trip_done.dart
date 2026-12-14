// End-of-trip sheet for the passenger: the final share, "I have paid" (mark_paid)
// and the driver rating (rate_student).

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';

Future<void> showTripDone(BuildContext context, Json booking) {
  return showCupertinoModalPopup<void>(
    context: context,
    builder: (_) => TripDoneSheet(booking: booking),
  );
}

class TripDoneSheet extends StatefulWidget {
  const TripDoneSheet({super.key, required this.booking});

  final Json booking;

  @override
  State<TripDoneSheet> createState() => _TripDoneSheetState();
}

class _TripDoneSheetState extends State<TripDoneSheet> {
  final comment = TextEditingController();
  String payment = 'UNPAID';
  int? rated;
  int stars = 0;
  bool paying = false;
  bool rating = false;

  @override
  void initState() {
    super.initState();
    payment = (widget.booking['payment_status'] ?? 'UNPAID').toString();
    final given = widget.booking['my_rating'];
    rated = given is num ? given.toInt() : null;
  }

  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  // Tells the driver that the share was paid (mark_paid).
  Future<void> pay() async {
    setState(() => paying = true);
    final ok = await runAction(
      context,
      () => rpc('mark_paid', {'p_passenger': Me.id, 'p_booking': widget.booking['booking_id']}),
      success: 'Driver Notified',
    );
    if (!mounted) return;
    setState(() {
      paying = false;
      if (ok) payment = 'PAID_DECLARED';
    });
  }

  // Rates the driver from 1 to 5 stars (rate_student).
  Future<void> rate() async {
    final text = comment.text.trim();
    final chosen = stars;
    setState(() => rating = true);
    final ok = await runAction(
      context,
      () => rpc('rate_student', {
        'p_rater': Me.id,
        'p_trip': widget.booking['trip_id'],
        'p_rated': widget.booking['driver_id'],
        'p_stars': chosen,
        'p_comment': text.isEmpty ? null : text,
      }),
      success: 'Rating Sent',
    );
    if (!mounted) return;
    setState(() {
      rating = false;
      if (ok) rated = chosen;
    });
  }

  Widget starRow() {
    final given = rated;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 1; i <= 5; i++)
          if (given != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Icon(i <= given ? CupertinoIcons.star_fill : CupertinoIcons.star, size: 28, color: Palette.orange),
            )
          else
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              minimumSize: const Size(44, 44),
              onPressed: () => setState(() => stars = i),
              child: Icon(i <= stars ? CupertinoIcons.star_fill : CupertinoIcons.star, size: 34, color: Palette.orange),
            ),
      ],
    );
  }

  Widget paidLine(String text) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(CupertinoIcons.checkmark_circle_fill, size: 20, color: Palette.green),
        const SizedBox(width: 8),
        Flexible(child: Tx(text, style: Txt.subhead)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final media = MediaQuery.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: Container(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
          decoration: const BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(CupertinoIcons.checkmark_seal_fill, size: 44, color: Palette.green),
                  const SizedBox(height: 8),
                  const Tx('Trip Finished', textAlign: TextAlign.center, style: Txt.headline),
                  const SizedBox(height: 4),
                  Text(routeTitle(b['origin'], b['destination']), textAlign: TextAlign.center, style: Txt.subheadSecondary),
                  const SizedBox(height: 16),
                  CardBox(
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                    child: Column(
                      children: [
                        const Tx('Your share', style: Txt.footnote),
                        const SizedBox(height: 2),
                        Text(money(b['final_share']), style: Txt.largeTitle),
                        const SizedBox(height: 6),
                        const Tx(
                          'Pay the driver in cash, STC Pay or bank transfer.',
                          textAlign: TextAlign.center,
                          style: Txt.footnote,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (payment == 'UNPAID')
                    PrimaryButton('I Have Paid', icon: CupertinoIcons.checkmark_alt, onPressed: paying ? null : pay, busy: paying)
                  else
                    paidLine(payment == 'CONFIRMED' ? 'The driver confirmed your payment.' : 'Marked as paid. The driver will confirm it.'),
                  const SizedBox(height: 20),
                  Tx(
                    rated == null ? 'Rate the driver' : 'Your rating',
                    textAlign: TextAlign.center,
                    style: Txt.subhead.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text('${b['driver_name'] ?? ''}', textAlign: TextAlign.center, style: Txt.footnote),
                  const SizedBox(height: 4),
                  starRow(),
                  if (rated == null && stars > 0) ...[
                    const SizedBox(height: 10),
                    Section(children: [Input(comment, 'Comment (optional)')]),
                    TintButton(
                      'Send Rating',
                      icon: CupertinoIcons.star_fill,
                      onPressed: rating ? null : rate,
                      color: Palette.orange,
                      ink: Palette.orangeInk,
                    ),
                  ],
                  CupertinoButton(
                    onPressed: () => Navigator.pop(context),
                    child: Tx(payment == 'UNPAID' ? 'Later' : 'Done'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
