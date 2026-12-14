// Chooses the first screen after the app starts.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'screens/admin.dart';
import 'screens/home.dart';
import 'screens/register.dart';
import 'screens/sign_in.dart';
import 'widgets.dart';

// No session: the sign-in screen. A session: ProfileGate, which loads the account.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: db.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = db.auth.currentSession;
        if (session == null) {
          return const SignInScreen();
        }
        return ProfileGate(key: ValueKey<String>(session.user.id));
      },
    );
  }
}

// Loads the signed-in account (Me.refresh) and opens the right screen:
// administrator account -> Administration, new student -> profile form (RegisterScreen),
// student with a profile -> the main tabs (HomeScreen).
class ProfileGate extends StatefulWidget {
  const ProfileGate({super.key});

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends LoadState<ProfileGate> {
  @override
  Future<void> fetch() => Me.refresh();

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: LoadingBox());
    }
    if (error != null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: ErrorBox(message: error!, onRetry: reload)),
              CupertinoButton(onPressed: () => db.auth.signOut(), child: const Tx('Sign Out')),
            ],
          ),
        ),
      );
    }
    if (Me.student == null && Me.isAdmin) {
      return const AdminScreen(standalone: true);
    }
    if (Me.student == null) {
      return RegisterScreen(onDone: reload);
    }
    return const HomeScreen();
  }
}
