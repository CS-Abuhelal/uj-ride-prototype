// Data layer shared by all screens.
// Every change to the data goes through a server function (rpc) in the database, which checks
// the rules (approved driver, free seats, same-gender trips, payment steps, ...). The app never
// writes to the tables directly. This file also holds the campus and district lists, the upload
// of driver documents, formatting helpers and the signed-in user (Me).

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';

typedef Json = Map<String, dynamic>;

SupabaseClient get db => Supabase.instance.client;

// Turns a database, sign-in or storage error into the message shown to the user.
String errorText(Object e) {
  if (e is PostgrestException) return e.message;
  if (e is AuthException) return e.message;
  if (e is StorageException) return e.message;
  return e.toString();
}

List<Json> asRows(dynamic data) {
  if (data is List) {
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }
  return <Json>[];
}

// Calls a server function in the database, for example rpc('request_seat', {...}).
Future<dynamic> rpc(String fn, Map<String, dynamic> params) async {
  return await db.rpc(fn, params: params);
}

// Calls a server function that returns rows, for example rows('my_bookings', {...}).
Future<List<Json>> rows(String fn, Map<String, dynamic> params) async {
  return asRows(await db.rpc(fn, params: params));
}

// Reads a whole table; row level security decides which rows this user may see.
Future<List<Json>> table(String name) async {
  return asRows(await db.from(name).select());
}

// A University of Jeddah campus (fixed list kept in the campuses table).
class Campus {
  const Campus(this.id, this.name);

  final String id;
  final String name;
}

// Used until the campus list has been loaded from the database.
const List<Campus> defaultCampuses = <Campus>[
  Campus('ASFAN', 'UJ Main Campus (Asfan)'),
  Campus('FAISALIYAH', 'UJ Al-Faisaliyah Campus'),
  Campus('REHAB', 'UJ Al-Rehab Campus'),
];

List<Campus> campuses = defaultCampuses;

List<Campus> campusesFromRows(List<Json> list) {
  final loaded = <Campus>[];
  for (final c in list) {
    final id = c['campus_id'];
    final name = c['name'];
    if (id is String && name is String && id.isNotEmpty && name.isNotEmpty) {
      loaded.add(Campus(id, name));
    }
  }
  return loaded;
}

// Loads the campus list from the database.
Future<void> loadCampuses() async {
  try {
    final loaded = campusesFromRows(asRows(await db.from('campuses').select('campus_id, name').order('sort_order')));
    campuses = loaded.isEmpty ? defaultCampuses : loaded;
  } catch (_) {
    campuses = defaultCampuses;
  }
}

Campus? campusById(dynamic id) {
  for (final c in campuses) {
    if (c.id == id) return c;
  }
  return null;
}

Campus get homeCampus => campusById(Me.campusId) ?? campuses.first;

String placeName(dynamic place) {
  final text = (place ?? '').toString();
  for (final c in campuses) {
    if (c.name == text) return tr(text);
  }
  if (isArabic) {
    final d = districtByName(text);
    if (d != null) return d.nameAr;
  }
  return text;
}

String routeTitle(dynamic origin, dynamic destination) {
  return '${placeName(origin)} → ${placeName(destination)}';
}

// A district of Jeddah (or a nearby place) with its English and Arabic name and a map point.
class District {
  const District(this.id, this.name, this.nameAr);

  final String id;
  final String name;
  final String nameAr;

  String get label => isArabic ? nameAr : name;

  bool matches(String query) {
    final q = searchKey(query);
    if (q.isEmpty) return true;
    return searchKey(name).contains(q) || searchKey(nameAr).contains(q);
  }
}

String searchKey(String text) {
  var out = text.trim().toLowerCase();
  out = out.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي');
  out = out.replaceAll(RegExp(r'[-_]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (out == 'al') return '';
  if (out.startsWith('al ')) out = out.substring(3);
  if (out.startsWith('ال')) out = out.substring(2);
  return out;
}

List<District> districts = <District>[];

List<District> districtsFromRows(List<Json> list) {
  final loaded = <District>[];
  for (final d in list) {
    final id = d['district_id'];
    final name = d['name'];
    final nameAr = d['name_ar'];
    if (id is String && name is String && id.isNotEmpty && name.isNotEmpty) {
      loaded.add(District(id, name, nameAr is String && nameAr.isNotEmpty ? nameAr : name));
    }
  }
  return loaded;
}

// Loads the district list from the database.
Future<void> loadDistricts() async {
  try {
    final loaded = districtsFromRows(
      asRows(await db.from('districts').select('district_id, name, name_ar').order('sort_order')),
    );
    if (loaded.isNotEmpty) {
      districts = loaded;
      placeTranslator = (text) => districtByName(text)?.nameAr;
      forgetTranslations();
    }
  } catch (_) {
    return;
  }
}

District? districtById(dynamic id) {
  for (final d in districts) {
    if (d.id == id) return d;
  }
  return null;
}

District? districtByName(dynamic name) {
  for (final d in districts) {
    if (d.name == name) return d;
  }
  return null;
}

// District search used by the pickers; matches English or Arabic spelling.
List<District> findDistricts(String query) {
  final found = <District>[
    for (final d in districts)
      if (d.matches(query)) d,
  ];
  found.sort((x, y) => x.label.compareTo(y.label));
  return found;
}

// Reasons a student can choose when reporting another student.
const List<String> reportReasons = <String>[
  'Late or did not show up',
  'Unsafe driving',
  'Rude behaviour',
  'Payment problem',
  'Trip or car details were wrong',
  'Other',
];

// Private storage bucket for licence and car registration photos; only administrators can open them.
const String documentsBucket = 'driver-documents';
const int maxPhotoBytes = 5 * 1024 * 1024;

// A photo chosen by the user, checked before upload.
class Photo {
  const Photo(this.bytes, this.extension, this.contentType);

  final Uint8List bytes;
  final String extension;
  final String contentType;
}

// Accepts only JPEG, PNG or WebP files up to 5 MB, recognised by their first bytes.
Photo? photoFromBytes(Uint8List b) {
  if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return Photo(b, 'jpg', 'image/jpeg');
  }
  if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    return Photo(b, 'png', 'image/png');
  }
  if (b.length > 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return Photo(b, 'webp', 'image/webp');
  }
  return null;
}

// Storage path of a document; it starts with the student id so the storage rules can check the owner.
String documentPath(String folder, String studentId, int stamp, String extension) {
  return '$folder/$studentId-$stamp.$extension';
}

bool documentBelongsTo(dynamic path, dynamic studentId) {
  final name = (path ?? '').toString().split('/').last;
  return name.startsWith('$studentId-') || name.startsWith('$studentId.');
}

// Uploads a driver document to the private bucket and returns its path.
Future<String> uploadDocument(String folder, Photo photo) async {
  final path = documentPath(folder, Me.id, DateTime.now().millisecondsSinceEpoch, photo.extension);
  await db.storage.from(documentsBucket).uploadBinary(
        path,
        photo.bytes,
        fileOptions: FileOptions(contentType: photo.contentType),
      );
  return path;
}

Future<Uint8List> downloadDocument(String path) {
  return db.storage.from(documentsBucket).download(path);
}

String two(int n) => n.toString().padLeft(2, '0');

String dateParam(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _daysAr = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const _monthsAr = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

DateTime? localTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  return DateTime.tryParse(value.toString())?.toLocal();
}

String fmtDate(dynamic value) {
  final d = localTime(value);
  if (d == null) return '-';
  return '${d.day} ${(isArabic ? _monthsAr : _months)[d.month - 1]} ${d.year}';
}

String fmtTime(dynamic value) {
  final d = localTime(value);
  if (d == null) return '-';
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  if (isArabic) return '$hour:${two(d.minute)} ${d.hour < 12 ? 'ص' : 'م'}';
  return '$hour:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String fmtDay(dynamic value) {
  final d = localTime(value);
  if (d == null) return '-';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Tomorrow');
  if (diff == -1) return tr('Yesterday');
  if (isArabic) return '${_daysAr[d.weekday - 1]} ${d.day} ${_monthsAr[d.month - 1]}';
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String fmtDateTime(dynamic value) {
  if (localTime(value) == null) return '-';
  return '${fmtDay(value)}${isArabic ? '،' : ','} ${fmtTime(value)}';
}

// Formats an amount in SAR without needless decimals.
String money(dynamic value) {
  if (value == null) return '-';
  final n = value is num ? value : (num.tryParse(value.toString()) ?? 0);
  final amount = n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(2);
  return isArabic ? '$amount ر.س' : 'SAR $amount';
}

// Turns a database status such as PAID_DECLARED into readable text.
String pretty(dynamic status) {
  final text = (status ?? '').toString().replaceAll('_', ' ').toLowerCase();
  if (text.isEmpty) return text;
  return tr(text[0].toUpperCase() + text.substring(1));
}

String initials(dynamic name) {
  final parts = (name ?? '').toString().trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
}

// The signed-in user: student row, driver row, administrator id and saved campus and district.
class Me {
  static Json? student;
  static Json? driver;
  static String? adminId;
  static String? campusId;
  static String? districtId;

  static String get id => student!['university_id'] as String;
  static bool get isAdmin => adminId != null;
  static String? get driverStatus => driver?['approval_status'] as String?;
  static bool get suspended => student?['account_status'] == 'SUSPENDED';
  static String get firstName => (student?['full_name'] ?? '').toString().split(' ').first;

  // Reloads the signed-in account after sign-in or after a change.
  static Future<void> refresh() async {
    final user = db.auth.currentUser;
    if (user == null) {
      student = null;
      driver = null;
      adminId = null;
      campusId = null;
      districtId = null;
      return;
    }
    student = await db.from('students').select().eq('auth_user_id', user.id).maybeSingle();
    final admin = await db.rpc('current_admin_id', params: <String, dynamic>{});
    adminId = admin?.toString();
    if (student == null) {
      driver = null;
      campusId = null;
      districtId = null;
    } else {
      driver = await db.from('drivers').select().eq('university_id', id).maybeSingle();
      await loadCampuses();
      await loadDistricts();
      await loadCampusChoice();
    }
  }

  static Future<void> loadCampusChoice() async {
    try {
      final profile = await db.from('commute_profiles').select('campus_id, district_id').eq('student_id', id).maybeSingle();
      final value = profile?['campus_id'];
      final home = profile?['district_id'];
      campusId = value is String ? value : null;
      districtId = home is String ? home : null;
    } catch (_) {
      campusId = null;
      districtId = null;
    }
  }
}
