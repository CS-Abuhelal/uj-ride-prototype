// Sign-up with the university email and a password; the account is confirmed by an emailed link.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final again = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    again.dispose();
    super.dispose();
  }

  // Creates the sign-in account; Supabase sends the confirmation link to the email.
  Future<void> signUp() async {
    final address = email.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._%+-]+@([a-z0-9-]+\.)*uj\.edu\.sa$').hasMatch(address)) {
      showMessage(context, 'Use your University of Jeddah email (ending in uj.edu.sa).', error: true);
      return;
    }
    if (password.text.length < 8) {
      showMessage(context, 'The password must have at least 8 characters.', error: true);
      return;
    }
    if (password.text != again.text) {
      showMessage(context, 'The two passwords are not the same.', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      final response = await db.auth.signUp(email: address, password: password.text);
      if (!mounted) return;
      if (response.session == null) {
        await showCupertinoDialog<void>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Tx('Check Your Email'),
            content: Tx('We sent a confirmation link to $address. Open it, then come back and sign in.'),
            actions: [
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(ctx),
                child: const Tx('OK'),
              ),
            ],
          ),
        );
      }
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        showMessage(context, errorText(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageScroll(
        title: 'Create Account',
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 18),
            child: Tx(
              'UJ Ride is only for University of Jeddah students. Use your university email.',
              style: Txt.subheadSecondary,
            ),
          ),
          Section(
            footer: 'At least 8 characters.',
            children: [
              Input(email, 'name@uj.edu.sa', label: 'Email', keyboard: TextInputType.emailAddress),
              Input(password, 'Required', label: 'Password', obscure: true),
              Input(again, 'Required', label: 'Confirm', obscure: true),
            ],
          ),
          PrimaryButton('Create Account', onPressed: signUp, busy: busy),
        ],
      ),
    );
  }
}
