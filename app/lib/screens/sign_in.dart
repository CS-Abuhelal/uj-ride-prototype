// Sign-in with the university email and a password.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../style.dart';
import '../widgets.dart';
import 'sign_up.dart';

class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.23),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF34AADC), Color(0xFF007AFF), Color(0xFF5856D6)],
        ),
        boxShadow: const [BoxShadow(color: Color(0x33007AFF), blurRadius: 24, offset: Offset(0, 10))],
      ),
      child: Icon(CupertinoIcons.car_detailed, color: CupertinoColors.white, size: size * 0.5),
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  // Signs in with Supabase Auth; the session then opens the right screen (auth_gate.dart).
  Future<void> signIn() async {
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      showMessage(context, 'Enter your email and password.', error: true);
      return;
    }
    setState(() => busy = true);
    await runAction(
      context,
      () => db.auth.signInWithPassword(email: email.text.trim().toLowerCase(), password: password.text),
    );
    if (mounted) {
      setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(alignment: AlignmentDirectional.centerEnd, child: LanguageButton()),
                  const SizedBox(height: 8),
                  const Center(child: AppMark()),
                  const SizedBox(height: 22),
                  const Tx('UJ Ride', textAlign: TextAlign.center, style: Txt.largeTitle),
                  const SizedBox(height: 6),
                  const Tx(
                    'Share the ride to campus with\nUniversity of Jeddah students.',
                    textAlign: TextAlign.center,
                    style: Txt.subheadSecondary,
                  ),
                  const SizedBox(height: 36),
                  Section(
                    children: [
                      Input(email, 'University email', keyboard: TextInputType.emailAddress),
                      Input(password, 'Password', obscure: true),
                    ],
                  ),
                  PrimaryButton('Sign In', onPressed: signIn, busy: busy),
                  const SizedBox(height: 10),
                  CupertinoButton(
                    onPressed: busy ? null : () => Navigator.push(context, pageRoute<void>(const SignUpScreen())),
                    child: const Tx('Create an Account'),
                  ),
                  const SizedBox(height: 18),
                  const Tx(
                    'Only students with a uj.edu.sa email can join.',
                    textAlign: TextAlign.center,
                    style: Txt.footnote,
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
