// Rides tab: search for trips and the "Suggested for you" list, then the ride details
// and the seat request.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../style.dart';
import '../widgets.dart';
import 'commute.dart';
import 'map.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends LoadState<SearchScreen> {
  District? district = districtById(Me.districtId);
  bool toCampus = true;
  String? campusId = Me.campusId;
  DateTime? day;
  List<Json> trips = <Json>[];
  List<Json> suggestions = <Json>[];
  bool suggestionsReady = false;
  bool hasCommute = false;
  bool searching = false;

  @override
  // Searches trips by direction, campus, district and day (search_trips).
  Future<void> fetch() async {
    trips = await rows('search_trips', {
      'p_student': Me.id,
      'p_from': null,
      'p_to': null,
      'p_day': day == null ? null : dateParam(day!),
      'p_campus': campusId,
      'p_to_campus': toCampus,
      'p_district': district?.id,
    });
    await fetchSuggestions();
  }

  // Loads suggestions that fit the commute profile (suggest_trips).
  Future<void> fetchSuggestions() async {
    try {
      final profile = await db.from('commute_profiles').select('student_id').eq('student_id', Me.id).maybeSingle();
      hasCommute = profile != null;
      suggestions = hasCommute ? await rows('suggest_trips', {'p_student': Me.id, 'p_days': 7}) : <Json>[];
      suggestionsReady = true;
    } catch (_) {
      suggestionsReady = false;
      suggestions = <Json>[];
    }
  }

  List<Json> bestSuggestions() {
    final seen = <String>{};
    final best = <Json>[];
    for (final s in suggestions) {
      final score = s['score'];
      if (score is! num || score < 50) continue;
      if (seen.add('${s['trip_day']} ${s['leg']}')) {
        best.add(s);
      }
      if (best.length == 4) break;
    }
    return best;
  }

  Future<void> openCommute() async {
    final saved = await Navigator.push<bool>(context, pageRoute<bool>(const CommuteScreen()));
    if (saved == true && mounted) {
      await refresh();
    }
  }

  // Explains why a trip is suggested: how far the pickup is from home.
  String placeReason(Json s) {
    final km = s['pickup_km'];
    final near = s['district_km'];
    final back = s['leg'] == 'BACK';
    if (km is num) {
      final text = km.toStringAsFixed(1);
      return back ? 'Drop-off $text km from your home' : 'Pickup $text km from your home';
    }
    if (near is num && near >= 0.3) {
      final text = near.toStringAsFixed(1);
      return back ? 'Drop-off about $text km from your district' : 'Pickup about $text km from your district';
    }
    return back ? 'Goes to your district' : 'Pickup in your district';
  }

  // Explains why a trip is suggested: how long before the first class it arrives.
  String timeReason(Json s) {
    final gap = s['gap_minutes'];
    final clock = clockText(clockMinutes(s['class_time'], 0));
    if (s['leg'] == 'BACK') {
      return 'Leaves $gap min after your last class ($clock)';
    }
    return 'Arrives about $gap min before your $clock class';
  }

  Widget reasonLine(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: Palette.greenInk),
          ),
          const SizedBox(width: 7),
          Expanded(child: Tx(text, style: Txt.footnote)),
        ],
      ),
    );
  }

  Widget suggestionCard(Json s) {
    final seats = s['available_seats'];
    return TripCard(
      departure: s['departure_time'],
      origin: s['origin'],
      destination: s['destination'],
      topRight: Price(s['estimated_share'], note: 'per seat'),
      onTap: () => openTrip(s),
      footer: PersonLine(
        name: s['driver_name'],
        badge: RatingBadge(average: s['driver_rating'], count: s['driver_ratings']),
        detail: '${s['vehicle_model']} · ${s['vehicle_color']}',
        trailing: Pill('$seats ${seats == 1 ? 'seat' : 'seats'} left', icon: CupertinoIcons.person_2_fill),
      ),
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Pill('${s['score']}% match', color: Palette.green, ink: Palette.greenInk, icon: CupertinoIcons.sparkles),
            const SizedBox(width: 8),
            Pill(
              s['leg'] == 'BACK' ? 'From campus' : 'To campus',
              color: Palette.gray,
              ink: Palette.grayInk,
            ),
          ],
        ),
        const SizedBox(height: 4),
        reasonLine(CupertinoIcons.location_fill, placeReason(s)),
        reasonLine(CupertinoIcons.clock_fill, timeReason(s)),
      ],
    );
  }

  List<Widget> suggestionSection() {
    if (!suggestionsReady || Me.suspended) return const <Widget>[];
    if (!hasCommute) {
      return [
        CardBox(
          onTap: openCommute,
          child: Row(
            children: [
              const IconTile(icon: CupertinoIcons.sparkles, color: Palette.green, size: 38),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tx('Get Ride Suggestions', style: Txt.headline),
                    SizedBox(height: 2),
                    Tx('Add your district and class times, and UJ Ride finds the rides that fit your week.', style: Txt.footnote),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Chevron(),
            ],
          ),
        ),
      ];
    }
    final best = bestSuggestions();
    return [
      SectionTitle(
        'Suggested for you',
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(30, 24),
          onPressed: openCommute,
          child: Tx('My Commute', style: Txt.subhead.copyWith(color: Palette.tint)),
        ),
      ),
      if (best.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 18),
          child: Tx('No ride fits your district and class times in the next 7 days yet.', style: Txt.footnote),
        ),
      for (final s in best) suggestionCard(s),
    ];
  }

  Future<void> search() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => searching = true);
    await refresh();
    if (mounted) {
      setState(() => searching = false);
    }
  }

  Future<void> pickDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = day ?? today;
    final picked = await pickDateTime(
      context,
      mode: CupertinoDatePickerMode.date,
      initial: current.isBefore(today) ? today : current,
      minimum: today,
      maximum: today.add(const Duration(days: 30)),
      title: 'Day',
    );
    if (picked != null) {
      setState(() => day = DateTime(picked.year, picked.month, picked.day));
      await search();
    }
  }

  void clearDay() {
    setState(() => day = null);
    search();
  }

  Future<void> openTrip(Json trip) async {
    final pickup = await showCupertinoModalPopup<String>(
      context: context,
      builder: (_) => TripSheet(trip: trip),
    );
    if (pickup == null || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('request_seat', {
        'p_passenger': Me.id,
        'p_trip': trip['trip_id'],
        'p_pickup': pickup.isEmpty ? null : pickup,
      }),
      success: 'Request Sent',
    );
    if (ok) {
      await refresh();
    }
  }

  void setDirection(bool value) {
    if (value == toCampus) return;
    setState(() => toCampus = value);
    search();
  }

  Future<void> chooseCampus() async {
    final picked = await pickChoice<String>(
      context,
      title: 'Campus',
      choices: [
        const Choice<String>('All Campuses', ''),
        for (final c in campuses) Choice<String>(c.name, c.id),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => campusId = picked.isEmpty ? null : picked);
    await search();
  }

  Future<void> chooseDistrict() async {
    final picked = await pickDistrict(context, title: toCampus ? 'From (district)' : 'To (district)');
    if (picked == null || !mounted) return;
    setState(() => district = picked);
    await search();
  }

  void clearDistrict() {
    setState(() => district = null);
    search();
  }

  Widget districtField() {
    final chosen = district;
    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: chooseDistrict,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 8, 14),
              child: chosen == null
                  ? Tx('Any district', style: Txt.body.copyWith(color: Palette.tertiary))
                  : Text(chosen.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.body),
            ),
          ),
        ),
        if (chosen != null)
          CupertinoButton(
            padding: const EdgeInsetsDirectional.only(end: 12),
            minimumSize: const Size(32, 32),
            onPressed: clearDistrict,
            child: const Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: Palette.tertiary),
          )
        else
          const Padding(
            padding: EdgeInsetsDirectional.only(end: 14),
            child: Icon(CupertinoIcons.chevron_up_chevron_down, size: 15, color: Palette.tertiary),
          ),
      ],
    );
  }

  Widget campusField() {
    final campus = campusById(campusId);
    return Pressable(
      onTap: chooseCampus,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Tx(
                campus?.name ?? 'All Campuses',
                style: Txt.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(CupertinoIcons.chevron_up_chevron_down, size: 15, color: Palette.tertiary),
          ],
        ),
      ),
    );
  }

  Widget searchPanel() {
    return CardBox(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: DirectionSwitch(toCampus: toCampus, onChanged: setDirection),
          ),
          const Hairline(indent: 0),
          Row(
            children: [
              const SizedBox(width: 16),
              const Icon(CupertinoIcons.circle, size: 13, color: Palette.tint),
              Expanded(child: toCampus ? districtField() : campusField()),
            ],
          ),
          const Hairline(indent: 41),
          Row(
            children: [
              const SizedBox(width: 16),
              const Icon(CupertinoIcons.location_solid, size: 14, color: Palette.tint),
              Expanded(child: toCampus ? campusField() : districtField()),
            ],
          ),
          const Hairline(indent: 0),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 12, 8),
            child: Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onPressed: pickDay,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.calendar, size: 20),
                      const SizedBox(width: 6),
                      Tx(day == null ? 'Any day' : fmtDay(day)),
                    ],
                  ),
                ),
                if (day != null)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(30, 30),
                    onPressed: clearDay,
                    child: const Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: Palette.tertiary),
                  ),
                const Spacer(),
                TintButton('Search', onPressed: searching ? null : search, icon: CupertinoIcons.search, filled: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget tripCard(Json trip) {
    final status = trip['my_request_status'];
    final seats = trip['available_seats'];
    final near = trip['district_km'];
    final chosen = district;
    return TripCard(
      departure: trip['departure_time'],
      origin: trip['origin'],
      destination: trip['destination'],
      topRight: Price(trip['estimated_share'], note: 'per seat'),
      onTap: status == null ? () => openTrip(trip) : null,
      footer: PersonLine(
        name: trip['driver_name'],
        badge: RatingBadge(average: trip['driver_rating'], count: trip['driver_ratings']),
        detail: '${trip['vehicle_model']} · ${trip['vehicle_color']}',
        trailing: status == null
            ? Pill('$seats ${seats == 1 ? 'seat' : 'seats'} left', icon: CupertinoIcons.person_2_fill)
            : StatusPill(status),
      ),
      children: [
        if (near is num && near >= 0.3 && chosen != null)
          reasonLine(CupertinoIcons.location_fill, 'About ${near.toStringAsFixed(1)} km from ${chosen.label}'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return page(
      title: 'Find a Ride',
      children: () => [
        ...suspendedNotice(),
        searchPanel(),
        ...suggestionSection(),
        SectionTitle(
          trips.isEmpty ? 'No rides' : (trips.length == 1 ? '1 ride' : '${trips.length} rides'),
          trailing: searching ? const CupertinoActivityIndicator() : null,
        ),
        if (trips.isEmpty)
          const EmptyBox(
            icon: CupertinoIcons.car,
            title: 'No Rides Found',
            text: 'Try another campus, district or day. A search by district also shows rides from districts up to 6 km away.',
          ),
        for (final trip in trips) tripCard(trip),
      ],
    );
  }
}

// Ride details: driver, car, meeting point, free seats and the estimated and maximum share.
// Request Seat sends a request (request_seat); a pending request does not hold a seat.
class TripSheet extends StatefulWidget {
  const TripSheet({super.key, required this.trip});

  final Json trip;

  @override
  State<TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends State<TripSheet> {
  final pickup = TextEditingController();

  @override
  void dispose() {
    pickup.dispose();
    super.dispose();
  }

  Widget fact(IconData icon, String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: Palette.gray),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tx(title, style: Txt.footnote),
                Tx(value, style: Txt.callout),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final spot = pointOf(t['meeting_lat'], t['meeting_lng']);
    final media = MediaQuery.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: Container(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.88),
          decoration: const BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(color: Palette.tertiary, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TripCard(
                    departure: t['departure_time'],
                    origin: t['origin'],
                    destination: t['destination'],
                    topRight: Price(t['estimated_share'], note: 'estimated'),
                    footer: PersonLine(
                      name: t['driver_name'],
                      badge: RatingBadge(average: t['driver_rating'], count: t['driver_ratings']),
                      detail: '${t['vehicle_model']} · ${t['vehicle_color']}',
                    ),
                  ),
                  CardBox(
                    child: Column(
                      children: [
                        fact(CupertinoIcons.location, 'Meeting point', '${t['meeting_point']}'),
                        fact(
                          CupertinoIcons.person_2,
                          'Seats',
                          '${t['available_seats']} of ${t['offered_seats']} free',
                        ),
                        fact(
                          CupertinoIcons.money_dollar_circle,
                          'Your share',
                          'About ${money(t['estimated_share'])}, never more than ${money(t['total_cost'])}. '
                              'The final share is the trip cost divided by the passengers on board. '
                              'You pay the driver directly.',
                        ),
                        if (t['same_gender_only'] == true)
                          fact(CupertinoIcons.lock_shield, 'Same gender only', t['driver_gender'] == 'FEMALE' ? 'Only female students.' : 'Only male students.'),
                      ],
                    ),
                  ),
                  if (spot != null && googleMapsReady)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: MapPreview(
                        point: spot,
                        onTap: () => Navigator.push<void>(
                          context,
                          pageRoute<void>(
                            TripMapScreen(
                              title: routeTitle(t['origin'], t['destination']),
                              place: '${t['meeting_point']}',
                              point: spot,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Section(
                    header: 'Pickup point',
                    footer: 'Optional. Leave empty to meet at the meeting point.',
                    children: [Input(pickup, 'e.g. near the mosque gate')],
                  ),
                  PrimaryButton(
                    'Request Seat',
                    icon: CupertinoIcons.paperplane_fill,
                    onPressed: () => Navigator.pop(context, pickup.text.trim()),
                  ),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Tx('Not Now'),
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
