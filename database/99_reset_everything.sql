-- Removes all UJ Ride tables, functions and types (sign-in accounts are not touched).

do $$
begin
  if to_regclass('storage.objects') is not null then
    execute 'drop policy if exists "ujr documents upload" on storage.objects';
    execute 'drop policy if exists "ujr documents read" on storage.objects';
  end if;
end $$;

drop view if exists trip_overview;

drop table if exists chat_reads, ratings, class_days, commute_profiles, notifications, admin_actions, reports, messages, journey_plans,
  bookings, trips, campuses, districts, vehicles, drivers, admins, students;

do $$
declare
  f record;
  v_names text[] := array[
    'run_test_scenarios', 'trip_share_preview',
    'current_student_id', 'current_admin_id', 'is_admin', 'is_trip_driver', 'is_trip_passenger', 'is_trip_member',
    'register_student', 'update_profile', 'apply_to_drive', 'add_vehicle', 'publish_trip', 'cancel_trip',
    'request_seat', 'respond_to_request', 'cancel_booking', 'mark_boarded', 'start_trip', 'complete_trip',
    'mark_paid', 'confirm_payment', 'send_message', 'create_journey_plan', 'remove_journey_plan',
    'mark_notifications_read', 'report_student', 'search_trips', 'my_bookings', 'my_trips', 'trip_requests',
    'trip_messages', 'my_journey_plans', 'admin_review_driver', 'admin_review_vehicle', 'admin_start_review',
    'admin_close_report', 'admin_suspend', 'admin_restore', 'set_commute', 'suggest_trips',
    'suggest_cost', 'rate_student', 'rating_summary', 'pending_actions', 'mark_chat_read'];
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind = 'f'
              and (p.proname like 'ujr\_%' or p.proname = any (v_names)) loop
    execute format('drop function %s', f.sig);
  end loop;
end $$;

drop type if exists gender, account_status, approval_status, trip_status, booking_status, payment_status,
  report_status, action_type;
