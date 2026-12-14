// Administration screen (administrator accounts only).
// Four tabs: driver applications, car approvals, reports and suspensions.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../lang.dart';
import '../style.dart';
import '../widgets.dart';

// Administrator home screen.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, this.standalone = false});

  final bool standalone;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends LoadState<AdminScreen> {
  int tab = 0;
  Map<String, Json> students = <String, Json>{};
  List<Json> drivers = <Json>[];
  List<Json> vehicles = <Json>[];
  List<Json> reports = <Json>[];
  List<Json> actions = <Json>[];

  @override
  // Loads students, driver applications, cars, reports and suspensions.
  Future<void> fetch() async {
    final list = await table('students');
    students = <String, Json>{for (final s in list) s['university_id'].toString(): s};
    final allDrivers = await table('drivers');
    final allVehicles = await table('vehicles');
    drivers = allDrivers.where((d) => d['approval_status'] == 'PENDING').toList()
      ..sort((a, b) => '${a['applied_at']}'.compareTo('${b['applied_at']}'));
    vehicles = allVehicles;
    reports = asRows(await db.from('reports').select().neq('status', 'CLOSED').order('created_at'));
    actions = asRows(await db.from('admin_actions').select().order('created_at', ascending: false).limit(100));
  }

  String name(dynamic id) => (students[id.toString()]?['full_name'] ?? id).toString();

  List<Json> get pendingVehicles {
    final reviewed = <String>{
      for (final d in drivers) d['university_id'].toString(),
    };
    return vehicles
        .where((v) => v['approval_status'] == 'PENDING' && !reviewed.contains(v['driver_id'].toString()))
        .toList();
  }

  Future<void> act(Future<dynamic> Function() action, String success) async {
    final ok = await runAction(context, action, success: success);
    if (ok) {
      await refresh();
    }
  }

  // Asks for a reason; rejections, decisions and suspensions always need one.
  Future<String?> reasonFor(String title) {
    return askText(
      context,
      title: title,
      message: 'The student will see this reason.',
      label: 'Reason',
      action: 'Continue',
      mustFill: true,
      lines: 3,
    );
  }

  // Approves or rejects a driver application (server function admin_review_driver).
  Future<void> reviewDriver(Json d, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await reasonFor('Reject Application');
      if (reason == null || !mounted) return;
    }
    await act(
      () => rpc('admin_review_driver', {
        'p_admin': Me.adminId,
        'p_driver': d['university_id'],
        'p_approve': approve,
        'p_reason': reason,
      }),
      approve ? 'Driver Approved' : 'Application Rejected',
    );
  }

  // Approves or rejects a car (admin_review_vehicle).
  Future<void> reviewVehicle(Json v, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await reasonFor('Reject Vehicle');
      if (reason == null || !mounted) return;
    }
    await act(
      () => rpc('admin_review_vehicle', {
        'p_admin': Me.adminId,
        'p_vehicle': v['vehicle_id'],
        'p_approve': approve,
        'p_reason': reason,
      }),
      approve ? 'Vehicle Approved' : 'Vehicle Rejected',
    );
  }

  // Actions on a report: start review, close with a decision, suspend driving or the account.
  Future<void> reportMenu(Json r) async {
    final choice = await pickChoice<String>(
      context,
      title: r['reason'].toString(),
      message: 'About ${name(r['reported_id'])}',
      choices: [
        if (r['status'] == 'OPEN') const Choice('Start Review', 'review'),
        const Choice('Close With a Decision', 'close'),
        const Choice('Suspend Driving', 'DRIVING_SUSPENSION', destructive: true),
        const Choice('Suspend Account', 'ACCOUNT_SUSPENSION', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == 'review') {
      await act(() => rpc('admin_start_review', {'p_admin': Me.adminId, 'p_report': r['report_id']}), 'In Review');
      return;
    }
    if (choice == 'close') {
      final decision = await askText(
        context,
        title: 'Close Report',
        label: 'Decision',
        action: 'Close',
        mustFill: true,
        lines: 3,
      );
      if (decision == null || !mounted) return;
      await act(
        () => rpc('admin_close_report', {'p_admin': Me.adminId, 'p_report': r['report_id'], 'p_decision': decision}),
        'Report Closed',
      );
      return;
    }
    final reason = await reasonFor(choice == 'ACCOUNT_SUSPENSION' ? 'Suspend Account' : 'Suspend Driving');
    if (reason == null || !mounted) return;
    await act(
      () => rpc('admin_suspend', {
        'p_admin': Me.adminId,
        'p_student': r['reported_id'],
        'p_type': choice,
        'p_reason': reason,
        'p_report': r['report_id'],
      }),
      'Student Suspended',
    );
  }

  // Lifts a suspension (admin_restore); the record stays as restored.
  Future<void> restore(Json a) async {
    final yes = await confirm(
      context,
      'Restore ${name(a['student_id'])}?',
      'The suspension ends. The record stays in the history.',
      action: 'Restore',
    );
    if (!yes || !mounted) return;
    await act(() => rpc('admin_restore', {'p_admin': Me.adminId, 'p_action': a['action_id']}), 'Student Restored');
  }

  Widget line(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Palette.gray),
          const SizedBox(width: 8),
          Expanded(child: Tx(text, style: Txt.subheadSecondary)),
        ],
      ),
    );
  }

  Widget documents(List<Widget> thumbs) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: i < thumbs.length ? thumbs[i] : const SizedBox.shrink()),
          ],
        ],
      ),
    );
  }

  Widget decisionButtons(VoidCallback reject, VoidCallback approve) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          Expanded(child: TintButton('Reject', onPressed: reject, color: Palette.red, ink: Palette.redInk)),
          const SizedBox(width: 10),
          Expanded(child: TintButton('Approve', onPressed: approve, color: Palette.green, filled: true)),
        ],
      ),
    );
  }

  List<Widget> driversTab() {
    if (drivers.isEmpty) {
      return const [EmptyBox(icon: CupertinoIcons.checkmark_circle_fill, title: 'All Caught Up', text: 'No driver applications are waiting.')];
    }
    return [
      for (final d in drivers)
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PersonLine(
                name: name(d['university_id']),
                detail: '${d['university_id']} · ${students[d['university_id'].toString()]?['university_email'] ?? ''}',
                size: 42,
              ),
              const SizedBox(height: 6),
              line(CupertinoIcons.doc_text, 'Licence ${d['licence_number']}, expires ${fmtDate(d['licence_expiry'])}'),
              for (final v in vehicles.where((x) => x['driver_id'] == d['university_id']))
                line(CupertinoIcons.car_detailed, '${v['model']} · ${v['color']} · ${v['plate_number']} · ${v['seats']} seats'),
              documents([
                DocumentThumb(
                  key: ValueKey<String>('licence ${d['university_id']} ${d['licence_document']}'),
                  label: 'Driving licence',
                  path: d['licence_document'],
                  owner: d['university_id'],
                ),
                for (final v in vehicles.where((x) => x['driver_id'] == d['university_id']).take(1))
                  DocumentThumb(
                    key: ValueKey<String>('car ${v['vehicle_id']} ${v['registration_document']}'),
                    label: 'Registration ${v['plate_number']}',
                    path: v['registration_document'],
                    owner: v['driver_id'],
                  ),
              ]),
              decisionButtons(() => reviewDriver(d, false), () => reviewDriver(d, true)),
            ],
          ),
        ),
    ];
  }

  List<Widget> vehiclesTab() {
    final list = pendingVehicles;
    if (list.isEmpty) {
      return const [EmptyBox(icon: CupertinoIcons.checkmark_circle_fill, title: 'All Caught Up', text: 'No extra vehicles are waiting.')];
    }
    return [
      for (final v in list)
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconTile(icon: CupertinoIcons.car_detailed, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${v['model']} · ${v['color']}', style: Txt.headline),
                        Tx('${v['plate_number']} · ${v['seats']} seats', style: Txt.footnote),
                      ],
                    ),
                  ),
                ],
              ),
              line(CupertinoIcons.person_fill, 'Driver: ${name(v['driver_id'])}'),
              documents([
                DocumentThumb(
                  key: ValueKey<String>('car ${v['vehicle_id']} ${v['registration_document']}'),
                  label: 'Registration ${v['plate_number']}',
                  path: v['registration_document'],
                  owner: v['driver_id'],
                ),
              ]),
              decisionButtons(() => reviewVehicle(v, false), () => reviewVehicle(v, true)),
            ],
          ),
        ),
    ];
  }

  List<Widget> reportsTab() {
    if (reports.isEmpty) {
      return const [EmptyBox(icon: CupertinoIcons.checkmark_circle_fill, title: 'No Open Reports')];
    }
    return [
      for (final r in reports)
        CardBox(
          onTap: () => reportMenu(r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Tx(r['reason'].toString(), style: Txt.headline)),
                  StatusPill(r['status']),
                ],
              ),
              if (r['details'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(r['details'].toString(), style: Txt.subhead)),
              const SizedBox(height: 4),
              line(CupertinoIcons.person_fill, 'About ${name(r['reported_id'])}'),
              line(CupertinoIcons.flag, 'From ${name(r['reporter_id'])}, ${fmtDateTime(r['created_at'])}'),
              const SizedBox(height: 8),
              const Tx('Tap for actions', style: TextStyle(fontFamily: Txt.font, fontFamilyFallback: Txt.fallback, fontSize: 13, color: Palette.tint)),
            ],
          ),
        ),
    ];
  }

  List<Widget> actionsTab() {
    if (actions.isEmpty) {
      return const [EmptyBox(icon: CupertinoIcons.checkmark_circle_fill, title: 'No Suspensions')];
    }
    return [
      Section(
        indent: 66,
        children: [
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
              child: PersonLine(
                name: name(a['student_id']),
                detail: '${a['action_type'] == 'ACCOUNT_SUSPENSION' ? 'Account' : 'Driving'} · ${a['reason']}\n'
                    '${a['active'] == true ? 'Since ${fmtDateTime(a['created_at'])}' : 'Restored ${fmtDateTime(a['restored_at'])}'}',
                trailing: a['active'] == true
                    ? TintButton('Restore', onPressed: () => restore(a))
                    : const Pill('Restored', color: Palette.gray, ink: Palette.grayInk),
              ),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final body = page(
      title: 'Administration',
      trailing: widget.standalone
          ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => db.auth.signOut(), child: const Tx('Sign Out'))
          : null,
      children: () => [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: CupertinoSlidingSegmentedControl<int>(
            groupValue: tab,
            children: {
              0: segment('Drivers', drivers.length),
              1: segment('Cars', pendingVehicles.length),
              2: segment('Reports', reports.length),
              3: segment('Suspended', actions.where((a) => a['active'] == true).length),
            },
            onValueChanged: (value) => setState(() => tab = value ?? 0),
          ),
        ),
        ...(tab == 0 ? driversTab() : tab == 1 ? vehiclesTab() : tab == 2 ? reportsTab() : actionsTab()),
      ],
    );
    return Scaffold(body: body);
  }

  Widget segment(String text, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(count > 0 ? '${tr(text)} $count' : tr(text), style: const TextStyle(fontFamily: Txt.font, fontFamilyFallback: Txt.fallback, fontSize: 13)),
    );
  }
}
