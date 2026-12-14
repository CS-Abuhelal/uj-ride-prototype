// Profile form shown after the first sign-in: full name, university ID, national ID,
// mobile number and gender. The database checks the formats, that the email ends with
// uj.edu.sa and that none of these details is already registered (register_student).

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.onDone});

  final Future<void> Function() onDone;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final universityId = TextEditingController();
  final nationalId = TextEditingController();
  final fullName = TextEditingController();
  final mobile = TextEditingController();
  String gender = 'MALE';
  bool busy = false;

  @override
  void dispose() {
    universityId.dispose();
    nationalId.dispose();
    fullName.dispose();
    mobile.dispose();
    super.dispose();
  }

  // Sends the profile to the database (register_student). Gender cannot be changed later.
  Future<void> save() async {
    setState(() => busy = true);
    final ok = await runAction(
      context,
      () => rpc('register_student', {
        'p_university_id': universityId.text.trim(),
        'p_national_id': nationalId.text.trim(),
        'p_full_name': fullName.text.trim(),
        'p_email': db.auth.currentUser?.email ?? '',
        'p_mobile': mobile.text.trim(),
        'p_gender': gender,
      }),
    );
    if (ok) {
      await widget.onDone();
    } else if (mounted) {
      setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageScroll(
        title: 'Your Profile',
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => db.auth.signOut(),
          child: const Tx('Sign Out'),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 18),
            child: Tx(
              'Signed in as ${db.auth.currentUser?.email ?? ''}. Add your details once to start using UJ Ride.',
              style: Txt.subheadSecondary,
            ),
          ),
          Section(
            header: 'Student',
            children: [
              Input(fullName, 'As on your university card', label: 'Full name'),
              Input(universityId, '7 digits', label: 'University ID', keyboard: TextInputType.number),
              Input(nationalId, '10 digits', label: 'National ID', keyboard: TextInputType.number),
              Input(mobile, '05xxxxxxxx', label: 'Mobile', keyboard: TextInputType.phone),
            ],
          ),
          Section(
            header: 'Gender',
            footer: 'Used for same-gender trips. It cannot be changed later.',
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: CupertinoSlidingSegmentedControl<String>(
                  groupValue: gender,
                  children: const {
                    'MALE': Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Tx('Male')),
                    'FEMALE': Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Tx('Female')),
                  },
                  onValueChanged: (value) {
                    if (value != null) setState(() => gender = value);
                  },
                ),
              ),
            ],
          ),
          PrimaryButton('Continue', onPressed: save, busy: busy),
        ],
      ),
    );
  }
}
