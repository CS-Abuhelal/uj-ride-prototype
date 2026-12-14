// Profile tab: account details, driver status, rating, My Commute, language and sign out.

import 'package:flutter/cupertino.dart';

import '../api.dart';
import '../lang.dart';
import '../style.dart';
import '../widgets.dart';
import 'admin.dart';
import 'commute.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends LoadState<ProfileScreen> {
  dynamic ratingAverage;
  dynamic ratingCount;

  @override
  // Loads the rating summary (rating_summary).
  Future<void> fetch() async {
    await Me.refresh();
    try {
      final list = await rows('rating_summary', {'p_student': Me.id});
      ratingAverage = list.isEmpty ? null : list.first['average'];
      ratingCount = list.isEmpty ? null : list.first['total'];
    } catch (_) {
      ratingAverage = null;
      ratingCount = null;
    }
  }

  // Changes the name or mobile number (update_profile).
  Future<void> edit(String what) async {
    final student = Me.student!;
    final isName = what == 'name';
    final current = (isName ? student['full_name'] : student['mobile_number']).toString();
    final value = await askText(
      context,
      title: isName ? 'Full Name' : 'Mobile Number',
      initial: current,
      action: 'Save',
      mustFill: true,
      keyboard: isName ? TextInputType.name : TextInputType.phone,
    );
    if (value == null || !mounted) return;
    final ok = await runAction(
      context,
      () => rpc('update_profile', {
        'p_student': Me.id,
        'p_full_name': isName ? value : student['full_name'],
        'p_mobile': isName ? student['mobile_number'] : value,
      }),
      success: 'Saved',
    );
    if (ok) {
      await refresh();
    }
  }

  Future<void> signOut() async {
    final yes = await confirm(context, 'Sign Out?', 'You can sign in again with your university email.', action: 'Sign Out', destructive: true);
    if (yes) {
      await db.auth.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    return page(
      title: 'Profile',
      children: () {
        final s = Me.student;
        if (s == null) {
          return [const EmptyBox(icon: CupertinoIcons.person_crop_circle, title: 'Profile Not Found')];
        }
        return [
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Column(
              children: [
                Avatar(s['full_name'], size: 84),
                const SizedBox(height: 12),
                Text(s['full_name'].toString(), textAlign: TextAlign.center, style: Txt.title2),
                const SizedBox(height: 2),
                Text(s['university_email'].toString(), textAlign: TextAlign.center, style: Txt.subheadSecondary),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    StatusPill(s['account_status']),
                    if (Me.driverStatus == 'APPROVED')
                      const Pill('Driver', color: Palette.indigo, ink: Palette.indigoInk, icon: CupertinoIcons.car_fill)
                    else if (Me.driverStatus != null)
                      Pill('Driver: ${pretty(Me.driverStatus)}', color: Palette.gray, ink: Palette.grayInk),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Section(
            header: 'Personal information',
            indent: 60,
            children: [
              Item(icon: CupertinoIcons.person_fill, title: 'Name', value: s['full_name'].toString(), chevron: true, onTap: () => edit('name')),
              Item(
                icon: CupertinoIcons.phone_fill,
                iconColor: Palette.green,
                title: 'Mobile',
                value: s['mobile_number'].toString(),
                chevron: true,
                onTap: () => edit('mobile'),
              ),
              Item(icon: CupertinoIcons.number, iconColor: Palette.indigo, title: 'University ID', value: s['university_id'].toString()),
              Item(icon: CupertinoIcons.person_2_fill, iconColor: Palette.orange, title: 'Gender', value: pretty(s['gender'])),
              Item(
                icon: CupertinoIcons.star_fill,
                iconColor: Palette.orange,
                title: 'My Rating',
                trailing: RatingBadge(average: ratingAverage, count: ratingCount),
              ),
            ],
          ),
          if (Me.isAdmin)
            Section(
              indent: 60,
              children: [
                Item(
                  icon: CupertinoIcons.shield_lefthalf_fill,
                  iconColor: Palette.gray,
                  title: 'Administration',
                  chevron: true,
                  onTap: () => Navigator.push(context, pageRoute<void>(const AdminScreen())),
                ),
              ],
            ),
          Section(
            indent: 60,
            children: [
              Item(
                icon: CupertinoIcons.house_fill,
                iconColor: Palette.green,
                title: 'My Commute',
                subtitle: 'Home district and class times for ride suggestions',
                chevron: true,
                onTap: () => Navigator.push(context, pageRoute<bool>(const CommuteScreen())),
              ),
              Item(
                icon: CupertinoIcons.globe,
                iconColor: Palette.teal,
                title: 'Language',
                value: isArabic ? 'العربية' : 'English',
                chevron: true,
                onTap: () => chooseLanguage(context),
              ),
            ],
          ),
          Section(
            children: [
              Item(title: 'Sign Out', titleColor: Palette.red, onTap: signOut),
            ],
          ),
          const Tx(
            'UJ Ride · University of Jeddah graduation project',
            textAlign: TextAlign.center,
            style: Txt.footnote,
          ),
        ];
      },
    );
  }
}
