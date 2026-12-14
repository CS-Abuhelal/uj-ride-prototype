// Drive tab: apply to drive, add cars, publish trips and open the driver's trips.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../style.dart';
import '../widgets.dart';
import 'map.dart';
import 'trip_manage.dart';

// Driver home: application status, approved cars and upcoming trips.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends LoadState<DriveScreen> {
  List<Json> vehicles = <Json>[];
  List<Json> trips = <Json>[];

  @override
  // Loads the driver's cars and trips (my_trips).
  Future<void> fetch() async {
    await Me.refresh();
    vehicles = <Json>[];
    trips = <Json>[];
    if (Me.driver == null) return;
    vehicles = asRows(await db.from('vehicles').select().eq('driver_id', Me.id).order('created_at'));
    if (Me.driverStatus == 'APPROVED') {
      trips = await rows('my_trips', {'p_driver': Me.id});
    }
  }

  bool get licenceExpired {
    final expiry = localTime(Me.driver?['licence_expiry']);
    if (expiry == null) return false;
    final now = DateTime.now();
    return expiry.isBefore(DateTime(now.year, now.month, now.day));
  }

  List<Json> get approvedVehicles => vehicles.where((v) => v['approval_status'] == 'APPROVED').toList();

  Future<void> addVehicle() async {
    final added = await Navigator.push<bool>(context, pageRoute<bool>(const AddVehicleScreen()));
    if (added == true) {
      if (mounted) showDone(context, 'Vehicle Sent for Review');
      await refresh();
    }
  }

  Future<void> publish() async {
    if (approvedVehicles.isEmpty) {
      showMessage(context, 'You need an approved vehicle first.', error: true);
      return;
    }
    final published = await Navigator.push<bool>(
      context,
      pageRoute<bool>(PublishTripScreen(vehicles: approvedVehicles)),
    );
    if (published == true) {
      if (mounted) showDone(context, 'Trip Published');
      await refresh();
    }
  }

  Future<void> openTrip(Json trip) async {
    await Navigator.push<void>(context, pageRoute<void>(TripManageScreen(tripId: trip['trip_id'].toString())));
    await refresh();
  }

  Widget banner(IconData icon, Color color, String title, String text) {
    return CardBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tx(title, style: Txt.headline),
                const SizedBox(height: 3),
                Tx(text, style: Txt.subheadSecondary),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget vehiclesSection() {
    return Section(
      header: 'My vehicles',
      indent: 60,
      children: [
        for (final v in vehicles)
          Item(
            icon: CupertinoIcons.car_detailed,
            iconColor: v['approval_status'] == 'APPROVED' ? Palette.tint : Palette.gray,
            title: '${v['model']}',
            subtitle: v['approval_status'] == 'REJECTED'
                ? '${v['plate_number']} · ${v['color']}\nRejected: ${v['decision_reason'] ?? ''}'
                : '${v['plate_number']} · ${v['color']} · ${v['seats']} seats',
            trailing: StatusPill(v['approval_status']),
          ),
        if (Me.driverStatus == 'APPROVED')
          Item(
            icon: CupertinoIcons.plus,
            iconColor: Palette.green,
            title: 'Add Vehicle',
            titleColor: Palette.tint,
            onTap: addVehicle,
          ),
      ],
    );
  }

  Widget tripCard(Json t) {
    final waiting = t['pending_requests'] ?? 0;
    final unread = t['unread_messages'];
    return TripCard(
      departure: t['departure_time'],
      origin: t['origin'],
      destination: t['destination'],
      topRight: StatusPill(t['status']),
      onTap: () => openTrip(t),
      footer: Row(
        children: [
          const Icon(CupertinoIcons.person_2_fill, size: 17, color: Palette.gray),
          const SizedBox(width: 6),
          Tx('${t['confirmed_seats']} of ${t['offered_seats']} seats', style: Txt.subheadSecondary),
          const Spacer(),
          if (unread is num && unread > 0) ...[
            const Icon(CupertinoIcons.chat_bubble_2_fill, size: 16, color: Palette.tint),
            const SizedBox(width: 4),
            CountBadge(unread.toInt()),
            const SizedBox(width: 8),
          ],
          if (waiting is num && waiting > 0)
            Pill('$waiting waiting', color: Palette.orange, ink: Palette.orangeInk)
          else
            Text(money(t['total_cost']), style: Txt.subheadSecondary),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_forward, size: 16, color: Palette.tertiary),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return page(
      title: 'Drive',
      children: () {
        final status = Me.driverStatus;
        if (status == null) {
          return [
            ...suspendedNotice(),
            banner(
              CupertinoIcons.car_fill,
              Palette.tint,
              'Share Your Empty Seats',
              'Drive to campus with students going your way and split the cost. An administrator checks your licence and car first.',
            ),
            ApplyForm(onDone: reload),
          ];
        }
        if (status == 'PENDING') {
          return [
            banner(
              CupertinoIcons.hourglass,
              Palette.orange,
              'Application Sent',
              'An administrator is reviewing your licence and car. Pull down to check again.',
            ),
            if (vehicles.isNotEmpty) vehiclesSection(),
          ];
        }
        if (status == 'REJECTED') {
          return [
            banner(
              CupertinoIcons.xmark_circle_fill,
              Palette.red,
              'Application Not Approved',
              '${Me.driver?['decision_reason'] ?? ''}\nYou can correct the details and apply again.',
            ),
            ApplyForm(onDone: reload),
          ];
        }
        if (status == 'SUSPENDED') {
          return [
            banner(
              CupertinoIcons.nosign,
              Palette.red,
              'Driving Suspended',
              'An administrator suspended your driving. You can still book seats as a passenger.',
            ),
          ];
        }
        if (licenceExpired) {
          return [
            banner(
              CupertinoIcons.exclamationmark_triangle_fill,
              Palette.orange,
              'Your Licence Has Expired',
              'Enter your new licence to drive again. An administrator will review it.',
            ),
            ApplyForm(onDone: reload),
          ];
        }
        final active = trips.where((t) => t['status'] == 'PUBLISHED' || t['status'] == 'IN_PROGRESS').toList();
        final past = trips.where((t) => t['status'] != 'PUBLISHED' && t['status'] != 'IN_PROGRESS').toList();
        return [
          ...suspendedNotice(),
          PrimaryButton('Publish a Trip', icon: CupertinoIcons.plus_circle_fill, onPressed: publish),
          const SizedBox(height: 24),
          vehiclesSection(),
          const SectionTitle('Upcoming trips'),
          if (active.isEmpty)
            const EmptyBox(icon: CupertinoIcons.car, title: 'No Upcoming Trips', text: 'Publish a trip and students can request seats.'),
          for (final t in active) tripCard(t),
          if (past.isNotEmpty) const SectionTitle('Past trips'),
          for (final t in past) tripCard(t),
        ];
      },
    );
  }
}

// Application to become a driver: licence number and expiry, the car,
// and photos of the licence and the car registration (Istimara).
class ApplyForm extends StatefulWidget {
  const ApplyForm({super.key, required this.onDone});

  final Future<void> Function() onDone;

  @override
  State<ApplyForm> createState() => _ApplyFormState();
}

class _ApplyFormState extends State<ApplyForm> {
  final licence = TextEditingController();
  final plate = TextEditingController();
  final model = TextEditingController();
  final color = TextEditingController();
  int seats = 5;
  DateTime? expiry;
  Photo? licencePhoto;
  Photo? carPhoto;
  bool busy = false;

  @override
  void dispose() {
    licence.dispose();
    plate.dispose();
    model.dispose();
    color.dispose();
    super.dispose();
  }

  Future<void> pickExpiry() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await pickDateTime(
      context,
      mode: CupertinoDatePickerMode.date,
      initial: expiry ?? today.add(const Duration(days: 365)),
      minimum: today,
      maximum: today.add(const Duration(days: 3650)),
      title: 'Licence Expiry',
    );
    if (picked != null) {
      setState(() => expiry = DateTime(picked.year, picked.month, picked.day));
    }
  }

  // Uploads the photos, then sends the application (apply_to_drive) for an administrator to review.
  Future<void> submit() async {
    if (expiry == null) {
      showMessage(context, 'Choose the licence expiry date.', error: true);
      return;
    }
    final licenceFile = licencePhoto;
    final carFile = carPhoto;
    if (licenceFile == null || carFile == null) {
      showMessage(context, 'Add a photo of your driving licence and of the car registration (Istimara).', error: true);
      return;
    }
    setState(() => busy = true);
    final ok = await runAction(
      context,
      () async {
        final licencePath = await uploadDocument('licences', licenceFile);
        final carPath = await uploadDocument('registrations', carFile);
        await rpc('apply_to_drive', {
          'p_student': Me.id,
          'p_licence_number': licence.text.trim(),
          'p_licence_expiry': dateParam(expiry!),
          'p_licence_document': licencePath,
          'p_plate': plate.text.trim(),
          'p_model': model.text.trim(),
          'p_color': color.text.trim(),
          'p_seats': seats,
          'p_registration_document': carPath,
        });
      },
      success: 'Application Sent',
    );
    if (ok) {
      await widget.onDone();
    } else if (mounted) {
      setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Section(
          header: 'Driving licence',
          children: [
            Input(licence, '10 digits', label: 'Number', keyboard: TextInputType.number),
            Item(
              title: 'Expires',
              value: expiry == null ? 'Choose' : fmtDate(expiry),
              chevron: true,
              onTap: pickExpiry,
            ),
          ],
        ),
        Section(
          header: 'Car',
          footer: 'Seats include the driver. You can add more cars later.',
          children: [
            Input(plate, '1234 ABC', label: 'Plate'),
            Input(model, 'Toyota Camry', label: 'Model'),
            Input(color, 'White', label: 'Colour'),
            Item(
              title: 'Seats',
              trailing: CountStepper(value: seats, min: 2, max: 8, onChanged: (v) => setState(() => seats = v)),
            ),
          ],
        ),
        Section(
          header: 'Documents',
          footer: 'Only the administrators can see these photos.',
          indent: 86,
          children: [
            PhotoField(
              title: 'Driving licence',
              photo: licencePhoto,
              onChanged: (p) => setState(() => licencePhoto = p),
            ),
            PhotoField(
              title: 'Car registration (Istimara)',
              photo: carPhoto,
              onChanged: (p) => setState(() => carPhoto = p),
            ),
          ],
        ),
        PrimaryButton('Send Application', onPressed: submit, busy: busy),
      ],
    );
  }
}

// Adds another car; it needs its own registration photo and approval (add_vehicle).
class AddVehicleScreen extends StatefulWidget {
  const AddVehicleScreen({super.key});

  @override
  State<AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<AddVehicleScreen> {
  final plate = TextEditingController();
  final model = TextEditingController();
  final color = TextEditingController();
  int seats = 5;
  Photo? carPhoto;
  bool busy = false;

  @override
  void dispose() {
    plate.dispose();
    model.dispose();
    color.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final carFile = carPhoto;
    if (carFile == null) {
      showMessage(context, 'Add a photo of the car registration (Istimara).', error: true);
      return;
    }
    setState(() => busy = true);
    final ok = await runAction(
      context,
      () async {
        final carPath = await uploadDocument('registrations', carFile);
        await rpc('add_vehicle', {
          'p_driver': Me.id,
          'p_plate': plate.text.trim(),
          'p_model': model.text.trim(),
          'p_color': color.text.trim(),
          'p_seats': seats,
          'p_registration_document': carPath,
        });
      },
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageScroll(
        title: 'Add Vehicle',
        children: [
          Section(
            children: [
              Input(plate, '1234 ABC', label: 'Plate'),
              Input(model, 'Toyota Camry', label: 'Model'),
              Input(color, 'White', label: 'Colour'),
              Item(
                title: 'Seats',
                trailing: CountStepper(value: seats, min: 2, max: 8, onChanged: (v) => setState(() => seats = v)),
              ),
            ],
          ),
          Section(
            footer: 'Only the administrators can see the photo. You can use the car after an administrator approves it.',
            children: [
              PhotoField(
                title: 'Car registration (Istimara)',
                photo: carPhoto,
                onChanged: (p) => setState(() => carPhoto = p),
              ),
            ],
          ),
          PrimaryButton('Save', onPressed: submit, busy: busy),
        ],
      ),
    );
  }
}

// Publishes a trip: direction, district and campus from fixed lists, meeting point on the map,
// time, car, seats, total cost and the same-gender option (publish_trip).
class PublishTripScreen extends StatefulWidget {
  const PublishTripScreen({super.key, required this.vehicles});

  final List<Json> vehicles;

  @override
  State<PublishTripScreen> createState() => _PublishTripScreenState();
}

class _PublishTripScreenState extends State<PublishTripScreen> {
  District? district = districtById(Me.districtId);
  final meeting = TextEditingController();
  Campus campus = homeCampus;
  num? suggested;
  num? roadKm;
  String filled = '';
  bool toCampus = true;
  final cost = TextEditingController();
  late Json vehicle;
  DateTime? departure;
  MapPoint? meetingSpot;
  int seats = 3;
  bool sameGender = true;
  bool busy = false;

  int get maxSeats {
    final s = vehicle['seats'];
    final total = s is num ? s.toInt() : int.tryParse('$s') ?? 5;
    return total - 1 < 1 ? 1 : total - 1;
  }

  String get costNote {
    final total = num.tryParse(cost.text.trim());
    if (total == null || total <= 0) {
      return 'Passengers split the total cost. Each one pays the total divided by the passengers on board.';
    }
    if (seats == 1) {
      return 'Your passenger pays ${money(total)}.';
    }
    return 'Passengers split the total: ${money(total / seats)} each with $seats on board, ${money(total)} with only one.';
  }

  void costChanged() {
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    vehicle = widget.vehicles.first;
    if (seats > maxSeats) seats = maxSeats;
    cost.addListener(costChanged);
    loadSuggestion();
  }

  @override
  void dispose() {
    meeting.dispose();
    cost.dispose();
    super.dispose();
  }

  Future<void> chooseVehicle() async {
    if (widget.vehicles.length < 2) return;
    final picked = await pickChoice<Json>(
      context,
      title: 'Vehicle',
      choices: [
        for (final v in widget.vehicles) Choice('${v['model']} · ${v['plate_number']} · ${v['seats']} seats', v),
      ],
    );
    if (picked != null) {
      setState(() {
        vehicle = picked;
        if (seats > maxSeats) seats = maxSeats;
      });
    }
  }

  Future<void> chooseCampus() async {
    final picked = await pickCampus(context);
    if (picked != null && mounted) {
      setState(() => campus = picked);
      await loadSuggestion();
    }
  }

  Future<void> chooseDistrict() async {
    final picked = await pickDistrict(context);
    if (picked != null && mounted) {
      setState(() => district = picked);
      await loadSuggestion();
    }
  }

  String plain(num value) {
    return value == value.roundToDouble() ? '${value.toInt()}' : value.toStringAsFixed(2);
  }

  // Asks the database for a cost based on the road distance (suggest_cost).
  Future<void> loadSuggestion() async {
    final place = district;
    if (place == null) return;
    try {
      final list = await rows('suggest_cost', {'p_district': place.id, 'p_campus': campus.id});
      if (!mounted || list.isEmpty) return;
      final value = list.first['suggested_cost'];
      final km = list.first['road_km'];
      if (value is! num) return;
      final current = cost.text.trim();
      final fill = current.isEmpty || current == filled;
      setState(() {
        suggested = value;
        roadKm = km is num ? km : null;
      });
      if (fill) {
        filled = plain(value);
        cost.text = filled;
      }
    } catch (_) {
      return;
    }
  }

  void useSuggestion() {
    final value = suggested;
    if (value == null) return;
    filled = plain(value);
    cost.text = filled;
  }

  Future<void> pickSpot() async {
    final picked = await Navigator.push<MapPoint>(context, pageRoute<MapPoint>(MapPickScreen(initial: meetingSpot)));
    if (picked != null && mounted) {
      setState(() => meetingSpot = picked);
    }
  }

  Future<void> pickDeparture() async {
    final now = DateTime.now();
    final earliest = now.add(const Duration(minutes: 16));
    var start = now.add(const Duration(minutes: 30));
    start = DateTime(start.year, start.month, start.day, start.hour, start.minute - start.minute % 5).add(const Duration(minutes: 5));
    final current = departure;
    final picked = await pickDateTime(
      context,
      mode: CupertinoDatePickerMode.dateAndTime,
      initial: current != null && current.isAfter(earliest) ? current : start,
      minimum: earliest,
      maximum: now.add(const Duration(days: 30)),
      minuteInterval: 5,
      title: 'Departure',
    );
    if (picked != null) {
      setState(() => departure = picked);
    }
  }

  Future<void> submit() async {
    final place = district;
    if (place == null) {
      showMessage(context, 'Choose the district.', error: true);
      return;
    }
    if (departure == null) {
      showMessage(context, 'Choose the departure date and time.', error: true);
      return;
    }
    setState(() => busy = true);
    final ok = await runAction(
      context,
      () => rpc('publish_trip', {
        'p_driver': Me.id,
        'p_vehicle': vehicle['vehicle_id'],
        'p_origin': toCampus ? place.id : campus.id,
        'p_destination': toCampus ? campus.id : place.id,
        'p_meeting_point': meeting.text.trim(),
        'p_departure': departure!.toUtc().toIso8601String(),
        'p_seats': seats,
        'p_total_cost': num.tryParse(cost.text.trim()),
        'p_same_gender_only': sameGender,
        'p_meeting_lat': meetingSpot?.latitude,
        'p_meeting_lng': meetingSpot?.longitude,
      }),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final female = Me.student?['gender'] == 'FEMALE';
    return Scaffold(
      body: PageScroll(
        title: 'New Trip',
        children: [
          Section(
            header: 'Route',
            footer: googleMapsReady ? 'Mark the meeting point on the map so passengers can find it and get directions.' : null,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: DirectionSwitch(toCampus: toCampus, onChanged: (v) => setState(() => toCampus = v)),
              ),
              if (toCampus)
                Item(title: 'From', value: district?.label ?? 'Choose', valueWidth: 240, chevron: true, onTap: chooseDistrict)
              else
                Item(title: 'From', value: campus.name, valueWidth: 240, chevron: true, onTap: chooseCampus),
              if (toCampus)
                Item(title: 'To', value: campus.name, valueWidth: 240, chevron: true, onTap: chooseCampus)
              else
                Item(title: 'To', value: district?.label ?? 'Choose', valueWidth: 240, chevron: true, onTap: chooseDistrict),
              Input(meeting, 'A place that is easy to find', label: 'Meet at'),
              if (googleMapsReady)
                Item(
                  title: 'On the map',
                  value: meetingSpot == null ? 'Add' : 'Added',
                  chevron: true,
                  onTap: pickSpot,
                ),
            ],
          ),
          Section(
            header: 'When',
            footer: 'Between 15 minutes and 30 days from now.',
            children: [
              Item(
                icon: CupertinoIcons.clock_fill,
                iconColor: Palette.orange,
                title: 'Departure',
                value: departure == null ? 'Choose' : fmtDateTime(departure),
                chevron: true,
                onTap: pickDeparture,
              ),
            ],
          ),
          Section(
            header: 'Seats and cost',
            footer: costNote,
            children: [
              Item(
                title: 'Vehicle',
                value: '${vehicle['model']}',
                chevron: widget.vehicles.length > 1,
                onTap: widget.vehicles.length > 1 ? chooseVehicle : null,
              ),
              Item(
                title: 'Seats offered',
                trailing: CountStepper(value: seats, min: 1, max: maxSeats, onChanged: (v) => setState(() => seats = v)),
              ),
              Input(cost, 'e.g. 40', label: 'Total (SAR)', keyboard: const TextInputType.numberWithOptions(decimal: true)),
              if (suggested != null)
                Item(
                  icon: CupertinoIcons.lightbulb_fill,
                  iconColor: Palette.orange,
                  title: 'Suggested cost',
                  subtitle: roadKm == null ? 'Tap to use it.' : 'About ${roadKm!.round()} km by road. Tap to use it.',
                  value: money(suggested),
                  onTap: useSuggestion,
                ),
            ],
          ),
          Section(
            children: [
              Item(
                title: 'Same gender only',
                subtitle: !sameGender
                    ? 'All students can see and book'
                    : (female ? 'Only female students can see and book' : 'Only male students can see and book'),
                trailing: CupertinoSwitch(value: sameGender, onChanged: (v) => setState(() => sameGender = v)),
              ),
            ],
          ),
          PrimaryButton('Publish Trip', onPressed: submit, busy: busy),
        ],
      ),
    );
  }
}
