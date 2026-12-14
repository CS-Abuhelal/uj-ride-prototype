# UJ Ride: carpooling for University of Jeddah students

UJ Ride lets University of Jeddah students share rides to and from campus. A student who drives offers the empty seats, other students on the same route request them, and the passengers share the cost of the trip. The driver pays nothing.

> **Prototype.** This repository holds the prototype built during **Graduation Project 1 (Fall 2026)** to test the design and demonstrate the main journey. It is not the final code: the final version will be developed in Graduation Project 2.

**Team:** Mussab Kenkar, Ahmed Helal, Saqer Al-Zahrani, Abdulrahman Salah, Ibrahim Louai, Eyad Shawli
**Supervisor:** Dr. Skandar Htiouech
College of Computer Science and Engineering, University of Jeddah

## What the prototype does

- Sign-up with a university email (`@uj.edu.sa`) and a password; the account is confirmed by an emailed link
- A required profile: name, university ID, national ID, mobile number and gender
- Apply to drive with photos of the driving licence and the car registration; an administrator approves or rejects
- Publish a trip: direction, district and campus from fixed lists, a meeting point on the map, time, seats, total cost (a suggested cost comes from the road distance) and a same-gender option
- Search for trips, plus "Suggested for you" based on the student's home district and class times
- Request a seat, accept or decline, cancel, and plan a way back
- Boarding, the start rule (from 30 minutes before departure), completion and cost sharing
- "I have paid" by the passenger and confirmation by the driver; payment itself happens outside the app
- Ratings, trip chat, alerts, reports and suspensions
- An administration screen for drivers, cars, reports and suspensions
- English and Arabic

## How it is built

| Part | Technology |
|---|---|
| App | Flutter (Dart), one code base for the web and Android |
| Sign-in | Supabase Auth (email and password) |
| Database | PostgreSQL on Supabase: 17 tables, row level security and server functions |
| Documents | Supabase Storage, private bucket for licence and registration photos |
| Maps | Google Maps (optional) |

Every action in the app is a **server function** in the database. The function checks the rules (approved driver, free seats, same-gender trips, the start window, payment steps) before it changes any data, so a modified app cannot skip a rule. Row level security decides which rows each user can read.

## Repository structure

```
app/
  lib/                Flutter app
    main.dart         entry point
    config.dart       Supabase URL and public key (fill in your own)
    api.dart          calls to the database, lists, formatting, signed-in user
    auth_gate.dart    chooses the first screen after sign-in
    lang.dart         English / Arabic
    widgets.dart      shared UI parts
    style.dart        colours and text styles
    screens/          one file per screen (search, bookings, drive, trip_manage, chat, admin, ...)
  test/               unit tests of the app helpers
  assets/fonts/       Inter and IBM Plex Sans Arabic
  pubspec.yaml
database/
  00_fresh_start_all_in_one.sql   everything in one file
  01_schema.sql                   types, tables, row level security
  02_functions.sql                server functions (all app actions and rules)
  03_seed_data.sql                fake test data (50 test students)
  04_test_scenarios.sql           110 automated test scenarios
  05_useful_queries.sql           example queries
  06_live_demo_step_by_step.sql   a full trip, one step at a time
  07_document_storage.sql         private storage for driver documents
  99_reset_everything.sql         removes all UJ Ride objects
  README.txt                      full database notes
docs/screens/                     screenshots of the prototype
```

## Running the prototype

### 1. Database
1. Create a free project on [Supabase](https://supabase.com).
2. In **SQL Editor**, run `database/00_fresh_start_all_in_one.sql`.
3. Run the tests: `select * from run_test_scenarios();`. All 110 rows should say PASS.

`database/README.txt` explains how to add sign-in accounts for the test students and the administrators.

### 2. App
Install [Flutter](https://docs.flutter.dev/get-started/install), then:

```bash
cd app
flutter create --org sa.edu.uj --project-name uj_ride --platforms web,android .
flutter pub get
```

Open `lib/config.dart` and set your project URL and the **anon (publishable)** key (Supabase > Project Settings > API Keys). Never use the service_role (secret) key in the app. Then:

```bash
flutter run -d chrome
```

For Android, add `<uses-permission android:name="android.permission.INTERNET"/>` to `android/app/src/main/AndroidManifest.xml`. The map is optional: without a Google Maps key, `googleMapsReady` stays `false` and places are shown as text.

## Testing

- **Database:** `database/04_test_scenarios.sql` has 110 scenarios. Each one calls the server functions with test accounts and compares the result with the expected one, including failure cases such as a full trip, a same-gender trip, a suspended account or a payment confirmed by the wrong person. Each scenario undoes its own data.
- **App:** `app/test/widget_test.dart` has unit tests for formatting, translation, photos, map links, campuses, districts and class times. Run `flutter test` inside `app`.

## Screens

| | | | |
|---|---|---|---|
| ![Find a ride](docs/screens/s01_find_a_ride.png) | ![Ride details](docs/screens/s09_ride_details.png) | ![Publish a trip](docs/screens/s04_new_trip.png) | ![Meeting point](docs/screens/s05_meeting_point.png) |
| Find a ride | Ride details | Publish a trip | Meeting point |
| ![Accept or decline](docs/screens/s12_accept_decline.png) | ![Start rule](docs/screens/s13_start_rule.png) | ![Pay and rate](docs/screens/s16_pay_and_rate.png) | ![Confirm payment](docs/screens/s17_confirm_payment.png) |
| Accept or decline | Start rule | Pay and rate | Confirm payment |
| ![Apply to drive](docs/screens/s08_apply_to_drive.png) | ![Driver applications](docs/screens/s19_admin_drivers.png) | ![Report actions](docs/screens/s22_admin_report_actions.png) | ![Suspensions](docs/screens/s23_admin_suspended.png) |
| Apply to drive | Driver applications (admin) | Report actions (admin) | Suspensions (admin) |

## Notes

- All test data is invented: names, IDs, emails and phone numbers are not real people.
- No secret keys are stored in this repository. `lib/config.dart` holds placeholders only.
