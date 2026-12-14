// My Commute: home district, campus and class times. They are used to suggest trips that
// leave near home and arrive before the first class.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../style.dart';
import '../widgets.dart';
import 'map.dart';

const List<String> weekdayNames = <String>[
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

int clockMinutes(dynamic value, int fallback) {
  final parts = (value ?? '').toString().split(':');
  if (parts.length < 2) return fallback;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return fallback;
  return h * 60 + m;
}

String clockParam(int minutes) => '${two(minutes ~/ 60)}:${two(minutes % 60)}';

String clockText(int minutes) => fmtTime(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

class ClassDay {
  ClassDay(this.arrive, this.leave);

  int arrive;
  int leave;
}

// Screen for the commute profile.
class CommuteScreen extends StatefulWidget {
  const CommuteScreen({super.key});

  @override
  State<CommuteScreen> createState() => _CommuteScreenState();
}

class _CommuteScreenState extends LoadState<CommuteScreen> {
  District? district;
  final Map<int, ClassDay> days = <int, ClassDay>{};
  MapPoint? home;
  Campus campus = homeCampus;
  bool busy = false;

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Future<void> fetch() async {
    final profile = await db.from('commute_profiles').select().eq('student_id', Me.id).maybeSingle();
    final saved = asRows(await db.from('class_days').select().eq('student_id', Me.id).order('weekday'));
    district = districtById(profile?['district_id']) ?? districtById(Me.districtId);
    home = pointOf(profile?['home_lat'], profile?['home_lng']);
    campus = campusById(profile?['campus_id']) ?? homeCampus;
    days.clear();
    for (final d in saved) {
      final weekday = d['weekday'];
      if (weekday is int && weekday >= 0 && weekday <= 6) {
        days[weekday] = ClassDay(clockMinutes(d['arrive_by'], 480), clockMinutes(d['leave_at'], 840));
      }
    }
  }

  Future<void> pickHome() async {
    final picked = await Navigator.push<MapPoint>(
      context,
      pageRoute<MapPoint>(
        MapPickScreen(
          initial: home,
          title: 'Home',
          hint: 'Move the map until the pin is on your home or on a place near it.',
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => home = picked);
    }
  }

  Future<void> chooseDistrict() async {
    final picked = await pickDistrict(context);
    if (picked != null && mounted) {
      setState(() => district = picked);
    }
  }

  Future<void> chooseCampus() async {
    final picked = await pickCampus(context);
    if (picked != null && mounted) {
      setState(() => campus = picked);
    }
  }

  void toggle(int weekday, bool on) {
    setState(() {
      if (on) {
        days[weekday] = ClassDay(480, 840);
      } else {
        days.remove(weekday);
      }
    });
  }

  Future<void> pickTime(int weekday, bool first) async {
    final day = days[weekday];
    if (day == null) return;
    final current = first ? day.arrive : day.leave;
    final rounded = current - current % 5;
    final picked = await pickDateTime(
      context,
      mode: CupertinoDatePickerMode.time,
      initial: DateTime(2000, 1, 1, rounded ~/ 60, rounded % 60),
      minuteInterval: 5,
      title: first ? 'First class starts' : 'Last class ends',
    );
    if (picked == null || !mounted) return;
    setState(() {
      final minutes = picked.hour * 60 + picked.minute;
      if (first) {
        day.arrive = minutes;
      } else {
        day.leave = minutes;
      }
    });
  }

  // Saves the home district, campus and class days (set_commute).
  Future<void> save() async {
    final place = district;
    if (place == null) {
      showMessage(context, 'Choose the district you live in.', error: true);
      return;
    }
    if (days.isEmpty) {
      showMessage(context, 'Switch on at least one day you go to campus.', error: true);
      return;
    }
    for (final entry in days.entries) {
      if (entry.value.leave - entry.value.arrive < 30) {
        showMessage(context, 'The last class must end at least 30 minutes after the first class starts.', error: true);
        return;
      }
    }
    final list = <Map<String, dynamic>>[
      for (final weekday in days.keys.toList()..sort())
        <String, dynamic>{
          'weekday': weekday,
          'arrive_by': clockParam(days[weekday]!.arrive),
          'leave_at': clockParam(days[weekday]!.leave),
        },
    ];
    setState(() => busy = true);
    final ok = await runAction(
      context,
      () => rpc('set_commute', {
        'p_student': Me.id,
        'p_home_area': place.id,
        'p_home_lat': home?.latitude,
        'p_home_lng': home?.longitude,
        'p_days': list,
        'p_campus': campus.id,
      }),
      success: 'Commute Saved',
    );
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) {
      Me.campusId = campus.id;
      Me.districtId = place.id;
      Navigator.pop(context, true);
    }
  }

  Widget timeBox(String label, int minutes, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      color: Palette.fill,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tx(label, style: Txt.caption),
            const SizedBox(height: 2),
            Text(clockText(minutes), style: Txt.headline.copyWith(color: Palette.tint)),
          ],
        ),
      ),
    );
  }

  List<Widget> dayRows(int weekday) {
    final day = days[weekday];
    return [
      Item(
        title: weekdayNames[weekday],
        trailing: CupertinoSwitch(value: day != null, onChanged: (v) => toggle(weekday, v)),
      ),
      if (day != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: timeBox('First class starts', day.arrive, () => pickTime(weekday, true)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: timeBox('Last class ends', day.leave, () => pickTime(weekday, false)),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: page(
        title: 'My Commute',
        bottom: BottomBar(child: PrimaryButton('Save', onPressed: save, busy: busy)),
        children: () => [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 16),
            child: Tx(
              'Tell UJ Ride where you live and when your classes are. It then suggests the rides that fit your week.',
              style: Txt.subheadSecondary,
            ),
          ),
          Section(
            header: 'Campus',
            footer: 'Suggestions show rides to and from this campus only.',
            children: [
              Item(title: 'Campus', value: campus.name, valueWidth: 240, chevron: true, onTap: chooseCampus),
            ],
          ),
          Section(
            header: 'Home',
            footer: 'Used only to find rides near you. Other students never see it.',
            children: [
              Item(title: 'District', value: district?.label ?? 'Choose', valueWidth: 240, chevron: true, onTap: chooseDistrict),
              if (googleMapsReady)
                Item(
                  title: 'On the map',
                  value: home == null ? 'Add' : 'Added',
                  chevron: true,
                  onTap: pickHome,
                ),
            ],
          ),
          Section(
            header: 'Days on campus',
            footer: 'For each day: when your first class starts and when your last class ends.',
            children: [
              for (var weekday = 0; weekday < 7; weekday++)
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: dayRows(weekday)),
            ],
          ),
        ],
      ),
    );
  }
}
