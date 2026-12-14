-- Automated tests: 110 scenarios that call the server functions with test accounts and compare
-- the result with the expected one, including failure cases. Run:  select * from run_test_scenarios();

-- Runs all test scenarios and returns one row per scenario with the expected and actual
-- result and PASS, FAIL or SKIP. Each scenario creates its own data and undoes it at the end.
create or replace function run_test_scenarios()
returns table (step integer, scenario text, expected text, actual text, result text)
language plpgsql set search_path = public, pg_temp as $$
declare
  v_admin uuid := 'ad000000-0000-4000-8000-0000000000ff';
  v_uid_a uuid := 'e0000000-0000-4000-8000-00000000000a';
  v_uid_admin uuid := 'e0000000-0000-4000-8000-00000000000b';
  v_uid_g uuid := 'e0000000-0000-4000-8000-00000000000c';
  v_uid_h uuid := 'e0000000-0000-4000-8000-00000000000d';
  v_d text := '9990001'; v_e text := '9990002'; v_r text := '9990003'; v_a text := '9990004';
  v_b text := '9990005'; v_c text := '9990006'; v_f text := '9990007'; v_g text := '9990008'; v_h text := '9990009';
  v_vd uuid; v_ve uuid; v_vr uuid;
  v_t1 uuid; v_t2 uuid; v_t3 uuid; v_t4 uuid; v_t5 uuid;
  v_p text := '9990021'; v_q text := '9990022'; v_vp uuid; v_t6 uuid; v_t7 uuid; v_t8 uuid; v_t9 uuid; v_t10 uuid; v_day timestamp;
  v_ba uuid; v_bb uuid; v_bc uuid; v_bret uuid; v_b4 uuid;
  v_report uuid; v_action uuid;
  v_dep timestamptz := now() + interval '20 minutes';
  v_n integer; v_m integer;
  v_auth boolean := false; v_skip boolean := false;
  v_role text := current_setting('role');
  v_scen text[] := '{}'; v_exp text[] := '{}'; v_act text[] := '{}';
begin
  begin
    insert into admins (admin_id, full_name, email) values (v_admin, 'Scenario Admin', 'scenario.admin@ujride.test');
    insert into districts (district_id, name, name_ar, lat, lng, sort_order) values
      ('TEST_SCENARIO', 'Scenario District', 'حي التجربة', 21.620000, 39.330000, 9001),
      ('TEST_COMMUTE', 'Commute Test Area', 'حي الدوام', 21.624100, 39.328700, 9002),
      ('TEST_FAR', 'Far District', 'حي بعيد', 21.300000, 39.600000, 9003),
      ('TEST_ELSEWHERE', 'Somewhere Else', 'حي آخر', 21.500000, 39.200000, 9004);

    scenario := 'Seven students register with university emails'; expected := '7 students registered'; actual := null;
    begin
      perform register_student(v_d, '1999900001', 'Scenario Driver One', 'scenario9990001@test.uj.edu.sa', '0599990001', 'MALE');
      perform register_student(v_e, '1999900002', 'Scenario Driver Two', 'scenario9990002@test.uj.edu.sa', '0599990002', 'MALE');
      perform register_student(v_r, '1999900003', 'Scenario Applicant', 'scenario9990003@test.uj.edu.sa', '0599990003', 'MALE');
      perform register_student(v_a, '1999900004', 'Scenario Passenger A', 'scenario9990004@test.uj.edu.sa', '0599990004', 'MALE');
      perform register_student(v_b, '1999900005', 'Scenario Passenger B', 'scenario9990005@test.uj.edu.sa', '0599990005', 'MALE');
      perform register_student(v_c, '1999900006', 'Scenario Passenger C', 'scenario9990006@test.uj.edu.sa', '0599990006', 'MALE');
      perform register_student(v_f, '1999900007', 'Scenario Passenger F', 'scenario9990007@test.uj.edu.sa', '0599990007', 'FEMALE');
      select count(*) || ' students registered' into actual from students where university_id between '9990001' and '9990007';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Someone registers with a Gmail address'; expected := 'University of Jeddah email'; actual := null;
    begin
      perform register_student('9990011', '1999900011', 'Outside Person', 'someone@gmail.com', '0599990011', 'MALE');
      actual := 'Registered';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Someone registers with a university ID that is already used'; expected := 'university ID is already registered'; actual := null;
    begin
      perform register_student(v_a, '1999900010', 'Copy Of A', 'scenario9990010@test.uj.edu.sa', '0599990010', 'MALE');
      actual := 'Registered';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D, E and R apply to drive (licence and car are saved, waiting for review)'; expected := '3 applications PENDING, 3 cars PENDING'; actual := null;
    begin
      v_vd := apply_to_drive(v_d, '9099900001', current_date + 700, 'licences/9990001.jpg', '9001 qqc', 'Toyota Camry', 'White', 5, 'registrations/9990001.jpg');
      v_ve := apply_to_drive(v_e, '9099900002', current_date + 700, 'licences/9990002.jpg', '9002QQC', 'Hyundai Elantra', 'Silver', 5, 'registrations/9990002.jpg');
      v_vr := apply_to_drive(v_r, '9099900003', current_date + 700, 'licences/9990003.jpg', '9003 QQC', 'Kia Pegas', 'White', 5, 'registrations/9990003.jpg');
      select (select count(*) from drivers where university_id in (v_d, v_e, v_r) and approval_status = 'PENDING') || ' applications PENDING, '
          || (select count(*) from vehicles where vehicle_id in (v_vd, v_ve, v_vr) and approval_status = 'PENDING') || ' cars PENDING' into actual;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D tries to publish a trip before the admin approves him'; expected := 'Driver is not approved'; actual := null;
    begin
      perform publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', v_dep, 2, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin approves D and E; their cars are approved with them'; expected := '2 drivers APPROVED, 2 cars APPROVED'; actual := null;
    begin
      perform admin_review_driver(v_admin, v_d, true);
      perform admin_review_driver(v_admin, v_e, true);
      select (select count(*) from drivers where university_id in (v_d, v_e) and approval_status = 'APPROVED') || ' drivers APPROVED, '
          || (select count(*) from vehicles where vehicle_id in (v_vd, v_ve) and approval_status = 'APPROVED') || ' cars APPROVED' into actual;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin rejects R without writing a reason'; expected := 'A reason is required'; actual := null;
    begin
      perform admin_review_driver(v_admin, v_r, false, null);
      actual := 'Rejected';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin rejects R with a reason; R applies again with the same car'; expected := 'Application PENDING again, 1 car on file'; actual := null;
    begin
      perform admin_review_driver(v_admin, v_r, false, 'The licence photo is not clear');
      perform apply_to_drive(v_r, '9099900003', current_date + 700, 'licences/9990003-new.jpg', '9003 QQC', 'Kia Pegas', 'White', 5, 'registrations/9990003.jpg');
      select 'Application ' || d.approval_status || ' again, ' || (select count(*) from vehicles where driver_id = v_r) || ' car on file'
        into actual from drivers d where d.university_id = v_r;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A applies to drive with a plate that belongs to D'; expected := 'registered to another driver'; actual := null;
    begin
      perform apply_to_drive(v_a, '9099900004', current_date + 700, 'licences/9990004.jpg', '9001 QQC', 'Toyota Camry', 'White', 5, 'registrations/9990004.jpg');
      actual := 'Application saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D publishes a trip (2 seats, SAR 40, leaving in 20 minutes)'; expected := 'Trip published'; actual := null;
    begin
      v_t1 := publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', v_dep, 2, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D offers more seats than the car has'; expected := 'only 4 passenger seats'; actual := null;
    begin
      perform publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', v_dep + interval '3 hours', 5, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D publishes a second trip 30 minutes after the first one'; expected := 'within 60 minutes'; actual := null;
    begin
      perform publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', v_dep + interval '30 minutes', 2, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D publishes a trip that leaves in 5 minutes'; expected := 'at least 15 minutes'; actual := null;
    begin
      perform publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', now() + interval '5 minutes', 2, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Search: a male student sees D''s trip, a female student does not'; expected := 'Male sees 1, female sees 0'; actual := null;
    begin
      select count(*) into v_n from search_trips(v_a, 'Scenario') s where s.trip_id = v_t1;
      select count(*) into v_m from search_trips(v_f, 'Scenario') s where s.trip_id = v_t1;
      actual := 'Male sees ' || v_n || ', female sees ' || v_m;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A requests a seat and sees the estimate and the maximum'; expected := 'Estimate SAR 40.00, maximum SAR 40.00'; actual := null;
    begin
      v_ba := request_seat(v_a, v_t1);
      select 'Estimate SAR ' || estimated_share || ', maximum SAR ' || max_share into actual from bookings where booking_id = v_ba;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A sends the same request again'; expected := 'already have a request'; actual := null;
    begin
      perform request_seat(v_a, v_t1);
      actual := 'Request created';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'F (female) requests a seat on a male same-gender trip'; expected := 'for male students only'; actual := null;
    begin
      perform request_seat(v_f, v_t1);
      actual := 'Request created';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D tries to book a seat on his own trip'; expected := 'cannot book a seat on their own trip'; actual := null;
    begin
      perform request_seat(v_d, v_t1);
      actual := 'Request created';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'B and C request seats'; expected := '2 pending requests'; actual := null;
    begin
      v_bb := request_seat(v_b, v_t1);
      v_bc := request_seat(v_c, v_t1);
      select count(*) || ' pending requests' into actual from bookings where trip_id = v_t1 and status = 'PENDING' and passenger_id in (v_b, v_c);
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D accepts A and B (the trip is now full)'; expected := '0 seats left'; actual := null;
    begin
      perform respond_to_request(v_d, v_ba, true);
      perform respond_to_request(v_d, v_bb, true);
      select available_seats || ' seats left' into actual from my_trips(v_d) where trip_id = v_t1;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D tries to accept C when no seat is left'; expected := 'No seats left'; actual := null;
    begin
      perform respond_to_request(v_d, v_bc, true);
      actual := 'Accepted';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Someone edits the table directly to confirm C anyway'; expected := 'No seats left'; actual := null;
    begin
      update bookings set status = 'CONFIRMED', confirmed_at = now() where booking_id = v_bc;
      actual := 'Confirmed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Another driver (E) tries to accept a request on D''s trip'; expected := 'Only the driver of this trip'; actual := null;
    begin
      perform respond_to_request(v_e, v_bc, true);
      actual := 'Accepted';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'B cancels, then D accepts C'; expected := 'C is CONFIRMED'; actual := null;
    begin
      perform cancel_booking(v_b, v_bb);
      perform respond_to_request(v_d, v_bc, true);
      select 'C is ' || status into actual from bookings where booking_id = v_bc;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'E publishes a trip that leaves 10 minutes after D''s trip'; expected := 'Trip published'; actual := null;
    begin
      v_t3 := publish_trip(v_e, v_ve, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point 2', v_dep + interval '10 minutes', 3, 45, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A, already confirmed with D, requests a seat on E''s trip at the same time'; expected := 'already have a confirmed seat on another trip'; actual := null;
    begin
      perform request_seat(v_a, v_t3);
      actual := 'Request created';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D publishes the return ride; A books it, D accepts, A saves a journey plan'; expected := 'Journey plan saved with a return'; actual := null;
    begin
      v_t2 := publish_trip(v_d, v_vd, 'UJ Main Campus (Asfan)', 'Scenario District', 'UJ Campus main gate', v_dep + interval '7 hours', 3, 40, true);
      v_bret := request_seat(v_a, v_t2);
      perform respond_to_request(v_d, v_bret, true);
      perform create_journey_plan(v_a, v_ba, v_bret);
      select case when has_return then 'Journey plan saved with a return' else 'No return saved' end
        into actual from my_journey_plans(v_a) where outward_booking_id = v_ba;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D cancels the return ride: the plan loses its return and A is warned'; expected := 'Plan kept, return cleared, A warned'; actual := null;
    begin
      perform cancel_trip(v_d, v_t2, 'Car problem');
      select case when p.return_booking_id is null then 'Plan kept, return cleared' else 'Return still linked' end
          || case when exists (select 1 from notifications where student_id = v_a and body like 'Your return trip is no longer booked%')
                  then ', A warned' else ', A not warned' end
        into actual from journey_plans p where p.outward_booking_id = v_ba;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'B (cancelled) tries to write in the trip chat'; expected := 'Only the driver and confirmed passengers'; actual := null;
    begin
      perform send_message(v_b, v_t1, 'Hello');
      actual := 'Message sent';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D and A write in the trip chat and A reads it'; expected := '2 messages'; actual := null;
    begin
      perform send_message(v_d, v_t1, 'I will be at the meeting point 5 minutes early.');
      perform send_message(v_a, v_t1, 'Okay, thank you.');
      select count(*) || ' messages' into actual from trip_messages(v_a, v_t1);
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Chat: D has 1 unread message (from A); A, who wrote last, has none; a sender''s own messages are not counted'; expected := 'D 1 in the open chat, A 0'; actual := null;
    begin
      select 'D ' || p.unread_messages || ' in the ' || case when p.chat_closed then 'closed' else 'open' end || ' chat' into actual
        from pending_actions(v_d) p where p.chat_trip = v_t1;
      select actual || ', A ' || p.unread_messages into actual from pending_actions(v_a) p;
      select count(*) into v_n from my_trips(v_d) t where t.trip_id = v_t1 and t.unread_messages = 1;
      if v_n <> 1 then actual := actual || ' (trip list wrong)'; end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Chat: C, also on the trip, has 2 unread messages and sees the number on his booking'; expected := 'C 2'; actual := null;
    begin
      select 'C ' || b.unread_messages into actual from my_bookings(v_c) b where b.trip_id = v_t1;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Chat: C opens the chat, so nothing is unread; a new message from D counts again'; expected := 'read 2, then 0, then 1'; actual := null;
    begin
      actual := 'read ' || mark_chat_read(v_c, v_t1);
      select actual || ', then ' || p.unread_messages into actual from pending_actions(v_c) p;
      perform send_message(v_d, v_t1, 'Leaving in ten minutes.');
      select actual || ', then ' || b.unread_messages into actual from my_bookings(v_c) b where b.trip_id = v_t1;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Chat: F, who is not on the trip, cannot mark it as read'; expected := 'Only the driver and confirmed passengers'; actual := null;
    begin
      perform mark_chat_read(v_f, v_t1);
      actual := 'Marked';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D starts the trip before anyone boards'; expected := 'No confirmed passenger is on board'; actual := null;
    begin
      perform start_trip(v_d, v_t1);
      actual := 'Started';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'E publishes a trip for tomorrow; B books it and E accepts'; expected := 'B is CONFIRMED'; actual := null;
    begin
      v_t4 := publish_trip(v_e, v_ve, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point 2', now() + interval '1 day', 3, 45, true);
      v_b4 := request_seat(v_b, v_t4);
      perform respond_to_request(v_e, v_b4, true);
      select 'B is ' || status into actual from bookings where booking_id = v_b4;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'E tries to start tomorrow''s trip today'; expected := 'from 30 minutes before departure'; actual := null;
    begin
      perform mark_boarded(v_e, v_b4);
      perform start_trip(v_e, v_t4);
      actual := 'Started';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A and C board, D starts the trip and the final shares are fixed'; expected := 'Final share SAR 20.00 each'; actual := null;
    begin
      perform mark_boarded(v_d, v_ba);
      perform mark_boarded(v_d, v_bc);
      actual := 'Final share SAR ' || start_trip(v_d, v_t1) || ' each';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Trip start: the passengers on board are told that the trip has started'; expected := 'A told 1, C told 1, B told 0'; actual := null;
    begin
      select 'A told ' || count(*) into actual from notifications where student_id = v_a and body = 'Your trip from Scenario District to UJ Main Campus (Asfan) has started.';
      select count(*) into v_n from notifications where student_id = v_c and body like 'Your trip from % has started.';
      actual := actual || ', C told ' || v_n;
      select count(*) into v_n from notifications where student_id = v_b and body like 'Your trip from % has started.';
      actual := actual || ', B told ' || v_n;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Payment: D tries to confirm a payment while the trip is still in progress'; expected := 'only after the trip is completed'; actual := null;
    begin
      perform confirm_payment(v_d, v_ba);
      actual := 'Confirmed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Someone edits the table directly to move a confirmed booking back to PENDING'; expected := 'cannot go from CONFIRMED to PENDING'; actual := null;
    begin
      update bookings set status = 'PENDING' where booking_id = v_ba;
      actual := 'Changed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A tries to cancel his seat after the trip has started'; expected := 'already started'; actual := null;
    begin
      perform cancel_booking(v_a, v_ba);
      actual := 'Cancelled';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A marks the fee as paid before the trip is completed'; expected := 'only after the trip is completed'; actual := null;
    begin
      perform mark_paid(v_a, v_ba);
      actual := 'Marked as paid';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D completes the trip'; expected := '2 bookings completed'; actual := null;
    begin
      actual := complete_trip(v_d, v_t1) || ' bookings completed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A taps "I have paid" and D confirms'; expected := 'Payment CONFIRMED'; actual := null;
    begin
      perform mark_paid(v_a, v_ba);
      actual := 'Payment ' || confirm_payment(v_d, v_ba);
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'C taps "I have paid", then tries to confirm it himself'; expected := 'Only the driver of this trip can confirm'; actual := null;
    begin
      perform mark_paid(v_c, v_bc);
      perform confirm_payment(v_c, v_bc);
      actual := 'Confirmed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Payment: C has one unpaid ride and D has one payment to collect'; expected := 'C unpaid 1, D to collect 1'; actual := null;
    begin
      select 'C unpaid ' || p.unpaid_rides into actual from pending_actions(v_c) p where p.unpaid_booking = v_bc;
      select actual || ', D to collect ' || p.payments_to_collect into actual from pending_actions(v_d) p where p.collect_trip = v_t1;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Payment: D marks C''s cash as received without waiting for C to tap I have paid, and C is told'; expected := 'Payment CONFIRMED, C told'; actual := null;
    begin
      actual := 'Payment ' || confirm_payment(v_d, v_bc);
      select count(*) into v_n from notifications where student_id = v_c and body = 'The driver confirmed your payment.';
      actual := actual || case when v_n = 1 then ', C told' else ', C not told' end;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Payment: D confirms the same payment again'; expected := 'already confirmed'; actual := null;
    begin
      perform confirm_payment(v_d, v_bc);
      actual := 'Confirmed';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Payment: after that nothing is waiting for C or for D'; expected := 'C unpaid 0, D to collect 0'; actual := null;
    begin
      select 'C unpaid ' || p.unpaid_rides || case when p.unpaid_booking is null then '' else ' (still listed)' end into actual from pending_actions(v_c) p;
      select actual || ', D to collect ' || p.payments_to_collect into actual from pending_actions(v_d) p;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: a trip that is not completed yet cannot be rated'; expected := 'after the trip is completed'; actual := null;
    begin
      perform rate_student(v_b, v_t4, v_e, 5, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: A gives driver D five stars'; expected := 'D has 5.0 from 1 rating'; actual := null;
    begin
      perform rate_student(v_a, v_t1, v_d, 5, 'Careful driver');
      select 'D has ' || r.average || ' from ' || r.total || ' rating' into actual from ujr_rating_of(v_d) r;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: A rates D again for the same trip'; expected := 'already rated'; actual := null;
    begin
      perform rate_student(v_a, v_t1, v_d, 1, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: C tries to give six stars'; expected := 'Choose 1 to 5 stars'; actual := null;
    begin
      perform rate_student(v_c, v_t1, v_d, 6, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: C gives D three stars; the search shows the average to other students'; expected := '4.0 from 2 ratings'; actual := null;
    begin
      perform rate_student(v_c, v_t1, v_d, 3, null);
      select r.average || ' from ' || r.total || ' ratings' into actual from ujr_rating_of(v_d) r;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: passenger A tries to rate passenger C'; expected := 'Passengers rate the driver'; actual := null;
    begin
      perform rate_student(v_a, v_t1, v_c, 5, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: F, who was not on the trip, tries to rate D'; expected := 'only rate a trip you took part in'; actual := null;
    begin
      perform rate_student(v_f, v_t1, v_d, 1, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: D rates passenger A, and A is told'; expected := 'A has 4.0 from 1 rating, A told'; actual := null;
    begin
      perform rate_student(v_d, v_t1, v_a, 4, null);
      select 'A has ' || r.average || ' from ' || r.total || ' rating' into actual from ujr_rating_of(v_a) r;
      select count(*) into v_n from notifications where student_id = v_a and body like 'You received a new rating%';
      actual := actual || case when v_n = 1 then ', A told' else ', A not told' end;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: D tries to rate B, who cancelled before the trip'; expected := 'passengers who were on this trip'; actual := null;
    begin
      perform rate_student(v_d, v_t1, v_b, 1, null);
      actual := 'Rated';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Ratings: A sees his own rating of D on his booking; D sees his rating of A in the passenger list'; expected := 'A gave 5, D gave 4'; actual := null;
    begin
      select 'A gave ' || b.my_rating into actual from my_bookings(v_a) b where b.booking_id = v_ba;
      select actual || ', D gave ' || r.my_rating into actual from trip_requests(v_d, v_t1) r where r.booking_id = v_ba;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Reports: a reason that is not in the list is refused'; expected := 'Choose a reason from the list'; actual := null;
    begin
      perform report_student(v_c, v_a, v_t1, 'He was annoying', null);
      actual := 'Report saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Reports: the reason Other needs a description'; expected := 'Describe what happened'; actual := null;
    begin
      perform report_student(v_c, v_a, v_t1, 'Other', null);
      actual := 'Report saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'F, who was not on the trip, reports A'; expected := 'must have taken part'; actual := null;
    begin
      perform report_student(v_f, v_a, v_t1, 'Rude behaviour', null);
      actual := 'Report saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'C reports A for the trip'; expected := 'Report OPEN'; actual := null;
    begin
      v_report := report_student(v_c, v_a, v_t1, 'Rude behaviour', 'Scenario report');
      select 'Report ' || status into actual from reports where report_id = v_report;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'C sends the same report again while the first one is open'; expected := 'already reported'; actual := null;
    begin
      perform report_student(v_c, v_a, v_t1, 'Rude behaviour', 'Scenario report');
      actual := 'Report saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin suspends A''s account using the report'; expected := 'A is SUSPENDED, report CLOSED'; actual := null;
    begin
      v_action := admin_suspend(v_admin, v_a, 'ACCOUNT_SUSPENSION', 'Scenario suspension after a report', v_report);
      select 'A is ' || s.account_status || ', report ' || r.status into actual
        from students s, reports r where s.university_id = v_a and r.report_id = v_report;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suspended student A requests a seat'; expected := 'account is suspended'; actual := null;
    begin
      perform request_seat(v_a, v_t3);
      actual := 'Request created';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin restores A; the record keeps the reason and the admin'; expected := 'A is ACTIVE, action recorded'; actual := null;
    begin
      perform admin_restore(v_admin, v_action);
      select 'A is ' || s.account_status || case when a.restored_by = v_admin and not a.active and a.reason <> '' then ', action recorded' else '' end
        into actual from students s join admin_actions a on a.student_id = s.university_id
       where s.university_id = v_a and a.action_id = v_action;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'The admin suspends E''s driving: E''s trips and B''s seat are cancelled'; expected := 'E is SUSPENDED, 2 trips CANCELLED, B''s seat CANCELLED, B told'; actual := null;
    begin
      perform admin_suspend(v_admin, v_e, 'DRIVING_SUSPENSION', 'Scenario driving suspension');
      select 'E is ' || (select approval_status from drivers where university_id = v_e)
          || ', ' || (select count(*) from trips where trip_id in (v_t3, v_t4) and status = 'CANCELLED') || ' trips CANCELLED'
          || ', B''s seat ' || (select status from bookings where booking_id = v_b4)
          || case when exists (select 1 from notifications where student_id = v_b and body like '%the driver is no longer available%')
                  then ', B told' else ', B not told' end into actual;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'E (driving suspended) tries to publish a trip'; expected := 'status: SUSPENDED'; actual := null;
    begin
      perform publish_trip(v_e, v_ve, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point 2', now() + interval '2 days', 3, 45, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'D''s licence expires; D tries to publish a trip'; expected := 'licence has expired'; actual := null;
    begin
      update drivers set licence_expiry = current_date - 1 where university_id = v_d;
      perform publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', now() + interval '2 days', 2, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A published trip is never started; the cleanup closes it after 2 hours'; expected := 'Trip CANCELLED (Trip was not started)'; actual := null;
    begin
      v_t5 := publish_trip(v_d, v_vd, 'Scenario District', 'UJ Main Campus (Asfan)', 'Scenario meeting point', now() + interval '3 hours', 2, 40, true);
      update trips set departure_time = now() - interval '3 hours' where trip_id = v_t5;
      perform ujr_expire_old_trips();
      select 'Trip ' || status || ' (' || cancel_reason || ')' into actual from trips where trip_id = v_t5;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Sign-in test: four test logins are created and matched to A and the admin by email'; expected := 'A and the admin are linked to their logins'; actual := null;
    begin
      begin
        insert into auth.users (id, email, email_confirmed_at) values
          (v_uid_a, 'scenario9990004@test.uj.edu.sa', now()),
          (v_uid_admin, 'scenario.admin@ujride.test', now()),
          (v_uid_g, 'scenario9990008@test.uj.edu.sa', null),
          (v_uid_h, 'scenario9990009@test.uj.edu.sa', now());
        v_auth := true;
      exception when others then
        actual := 'SKIPPED: test logins cannot be created from this SQL session (' || sqlerrm || ')';
      end;
      if v_auth then
        perform ujr_link_accounts_by_email();
        select case when s.auth_user_id = v_uid_a and a.auth_user_id = v_uid_admin
                    then 'A and the admin are linked to their logins' else 'Not linked' end
          into actual from students s, admins a where s.university_id = v_a and a.admin_id = v_admin;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Signed in as A, the app tries to request a seat in C''s name'; expected := 'You can only act on your own account'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform request_seat(v_c, v_t1);
        actual := 'Request created';
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Signed in as A, the app tries to use an admin action'; expected := 'Only an administrator can do this'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform admin_suspend(v_admin, v_c, 'ACCOUNT_SUSPENSION', 'Not allowed');
        actual := 'Suspended';
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Signed in as A, the app marks A''s notifications as read'; expected := 'notifications marked as read'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        actual := mark_notifications_read(v_a) || ' notifications marked as read';
        perform set_config('request.jwt.claims', '', true);
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A new user registers before verifying the university email'; expected := 'Verify your university email first'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_g, 'role', 'authenticated')::text, true);
        perform register_student(v_g, '1999900008', 'Scenario New Student', 'scenario9990008@test.uj.edu.sa', '0599990008', 'MALE');
        actual := 'Registered';
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A verified user registers with an email different from the login email'; expected := 'same email you signed in with'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_h, 'role', 'authenticated')::text, true);
        perform register_student(v_h, '1999900009', 'Scenario New Student', 'another9990009@test.uj.edu.sa', '0599990009', 'MALE');
        actual := 'Registered';
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A verified user registers; the profile is tied to the login'; expected := 'Registered and tied to the login'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_h, 'role', 'authenticated')::text, true);
        perform register_student(v_h, '1999900009', 'Scenario New Student', 'scenario9990009@test.uj.edu.sa', '0599990009', 'MALE');
        perform set_config('request.jwt.claims', '', true);
        select case when auth_user_id = v_uid_h then 'Registered and tied to the login' else 'Registered without a login' end
          into actual from students where university_id = v_h;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'A login whose verified email matches a profile without a login claims that profile'; expected := 'Profile claimed by the verified email'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
        update students set auth_user_id = null where university_id = v_h;
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_h, 'role', 'authenticated')::text, true);
        actual := register_student('9990010', '1999900010', 'Ignored Name', 'scenario9990009@test.uj.edu.sa', '0599990010', 'MALE');
        perform set_config('request.jwt.claims', '', true);
        select case when actual = v_h and auth_user_id = v_uid_h and full_name = 'Scenario New Student'
                    then 'Profile claimed by the verified email' else 'Not claimed' end
          into actual from students where university_id = v_h;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, reading the tables directly'; expected := '1 student row, 0 bookings of other students'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        select count(*) into v_n from students;
        select count(*) into v_m from bookings where passenger_id <> v_a;
        actual := v_n || ' student row, ' || v_m || ' bookings of other students';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, searching trips through the app functions'; expected := 'Search works'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        select count(*) into v_n from search_trips(v_a);
        actual := 'Search works (' || v_n || ' trips found)';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, writing a booking straight into the table'; expected := 'permission denied'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        insert into bookings (trip_id, passenger_id, estimated_share, max_share) values (v_t1, v_a, 1, 1);
        actual := 'Row inserted';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, writing a rating straight into the table'; expected := 'permission denied'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        insert into ratings (trip_id, rater_id, rated_id, stars) values (v_t1, v_a, v_d, 5);
        actual := 'Row inserted';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, adding a district to the list'; expected := 'permission denied'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        insert into districts (district_id, name, name_ar, lat, lng, sort_order) values ('HACK', 'Hack', 'اختراق', 21.5, 39.2, 9999);
        actual := 'Row inserted';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as A, calling an internal function'; expected := 'permission denied'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_a, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        perform ujr_notify(v_c, 'Fake notification');
        actual := 'Notification created';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: signed in as the admin, reading the students table'; expected := 'Admin sees all students'; actual := null;
    begin
      if not v_auth then actual := 'SKIPPED: sign-in test could not be prepared'; else
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', v_uid_admin, 'role', 'authenticated')::text, true);
        perform set_config('role', 'authenticated', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the authenticated role';
      else
        select count(*) into v_n from students;
        actual := case when v_n >= 8 then 'Admin sees all students' else 'Admin sees only ' || v_n || ' students' end;
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: not signed in, reading the students table'; expected := 'permission denied'; actual := null;
    begin
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
        perform set_config('role', 'anon', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the anon role';
      else
        select count(*) into v_n from students;
        actual := 'Read ' || v_n || ' rows';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Row security: not signed in, calling an app function'; expected := 'permission denied'; actual := null;
    begin
      v_skip := false;
      begin
        perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
        perform set_config('role', 'anon', true);
      exception when others then v_skip := true; end;
      if v_skip then
        actual := 'SKIPPED: this SQL session cannot switch to the anon role';
      else
        perform search_trips(v_a);
        actual := 'Search returned';
        perform set_config('role', v_role, true);
        perform set_config('request.jwt.claims', '', true);
      end if;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Commute: Q saves his home district and class days; P becomes an approved driver'; expected := 'Saved with 7 class days'; actual := null;
    begin
      perform register_student(v_p, '1999900021', 'Scenario Commute Driver', 'scenario9990021@test.uj.edu.sa', '0599990021', 'MALE');
      perform register_student(v_q, '1999900022', 'Scenario Commute Rider', 'scenario9990022@test.uj.edu.sa', '0599990022', 'MALE');
      v_vp := apply_to_drive(v_p, '9099900021', current_date + 700, 'licences/9990021.jpg', '9021 QQC', 'Toyota Camry', 'White', 5, 'registrations/9990021.jpg');
      perform admin_review_driver(v_admin, v_p, true);
      perform set_commute(v_q, 'Commute Test Area', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g));
      select 'Saved with ' || count(*) || ' class days' into actual from class_days where student_id = v_q;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Commute: a class day that ends 10 minutes after it starts is refused'; expected := 'at least 30 minutes'; actual := null;
    begin
      perform set_commute(v_q, 'Commute Test Area', null, null, '[{"weekday": 1, "arrive_by": "08:00", "leave_at": "08:10"}]'::jsonb);
      actual := 'Saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Commute: the same weekday twice is refused'; expected := 'only once'; actual := null;
    begin
      perform set_commute(v_q, 'Commute Test Area', null, null,
        '[{"weekday": 1, "arrive_by": "08:00", "leave_at": "12:00"}, {"weekday": 1, "arrive_by": "09:00", "leave_at": "13:00"}]'::jsonb);
      actual := 'Saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: three campuses are stored; a campus is recognised by its name or its code in any letter case, a district is not'; expected := '3 campuses: ASFAN FAISALIYAH REHAB, district none'; actual := null;
    begin
      actual := (select count(*) from campuses) || ' campuses: ' || ujr_campus_of('uj main campus (asfan)') || ' '
             || ujr_campus_of('faisaliyah') || ' ' || ujr_campus_of('  UJ Al-Rehab Campus ') || ', district '
             || coalesce(ujr_campus_of('Al-Rawdah'), 'none');
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suggestions: P publishes a morning trip from Q''s district; Q is offered it as the way to campus'; expected := '1 suggestion: GO, place 40, time 40, score 80'; actual := null;
    begin
      v_day := date_trunc('day', now() at time zone 'Asia/Riyadh') + interval '3 days';
      v_t6 := publish_trip(v_p, v_vp, 'Commute Test Area', 'UJ Main Campus (Asfan)', 'Commute test meeting point',
                           (v_day + interval '7 hours') at time zone 'Asia/Riyadh', 3, 40, true);
      select count(*) || ' suggestion: ' || min(s.leg) || ', place ' || min(s.place_score) || ', time ' || min(s.time_score)
             || ', score ' || min(s.score)
        into actual from suggest_trips(v_q) s where s.trip_id = v_t6;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suggestions: a trip that would arrive after the class starts is not offered'; expected := '0 suggestions'; actual := null;
    begin
      perform set_commute(v_q, 'Commute Test Area', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '07:30', 'leave_at', '14:00')) from generate_series(0, 6) g));
      select count(*) || ' suggestions' into actual from suggest_trips(v_q) s where s.trip_id = v_t6;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suggestions: with map points 2 km apart the place score follows the distance'; expected := '2.00 km, place 44'; actual := null;
    begin
      v_t7 := publish_trip(v_p, v_vp, 'Far District', 'UJ Main Campus (Asfan)', 'Far meeting point',
                           (v_day + interval '9 hours 30 minutes') at time zone 'Asia/Riyadh', 3, 40, true, 21.517986, 39.200000);
      perform set_commute(v_q, 'Somewhere Else', 21.500000, 39.200000, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '11:00', 'leave_at', '14:00')) from generate_series(0, 6) g));
      select s.pickup_km || ' km, place ' || s.place_score into actual from suggest_trips(v_q) s where s.trip_id = v_t7;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suggestions: Q is offered a trip back that leaves 30 minutes after his last class; after he books it, it is not offered again'; expected := 'BACK, 30 minutes after class, score 80, after booking 0'; actual := null;
    begin
      v_t8 := publish_trip(v_p, v_vp, 'UJ Main Campus (Asfan)', 'Commute Test Area', 'Campus main gate',
                           (v_day + interval '14 hours 30 minutes') at time zone 'Asia/Riyadh', 3, 40, true);
      perform set_commute(v_q, 'Commute Test Area', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g));
      select s.leg || ', ' || s.gap_minutes || ' minutes after class, score ' || s.score into actual
        from suggest_trips(v_q) s where s.trip_id = v_t8;
      perform request_seat(v_q, v_t8, null);
      select count(*) into v_n from suggest_trips(v_q) s where s.trip_id = v_t8;
      actual := actual || ', after booking ' || v_n;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: a trip between two districts is refused'; expected := 'Choose a University of Jeddah campus'; actual := null;
    begin
      perform publish_trip(v_p, v_vp, 'Commute Test Area', 'Far District', 'Commute test meeting point',
                           (v_day + interval '1 day 7 hours 50 minutes') at time zone 'Asia/Riyadh', 3, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: a trip from one campus to another campus is refused'; expected := 'not at two campuses'; actual := null;
    begin
      perform publish_trip(v_p, v_vp, 'UJ Main Campus (Asfan)', 'UJ Al-Rehab Campus', 'Campus main gate',
                           (v_day + interval '1 day 7 hours 50 minutes') at time zone 'Asia/Riyadh', 3, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: P publishes a trip to the Al-Faisaliyah campus by its code; the full name, the campus and the direction are saved'; expected := 'UJ Al-Faisaliyah Campus, FAISALIYAH, to campus'; actual := null;
    begin
      v_t9 := publish_trip(v_p, v_vp, 'Commute Test Area', 'faisaliyah', 'Commute test meeting point',
                           (v_day + interval '1 day 7 hours 50 minutes') at time zone 'Asia/Riyadh', 3, 40, true);
      select t.destination || ', ' || t.campus_id || ', ' || case when t.to_campus then 'to campus' else 'from campus' end
        into actual from trips t where t.trip_id = v_t9;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: searching by campus and direction finds only the matching trips'; expected := 'Al-Faisaliyah to 1, Al-Faisaliyah from 0, main campus to 0'; actual := null;
    begin
      select count(*) into v_n from search_trips(v_q, null, null, null, 'FAISALIYAH', true) s where s.trip_id = v_t9;
      actual := 'Al-Faisaliyah to ' || v_n;
      select count(*) into v_n from search_trips(v_q, null, null, null, 'FAISALIYAH', false) s where s.trip_id = v_t9;
      actual := actual || ', Al-Faisaliyah from ' || v_n;
      select count(*) into v_n from search_trips(v_q, null, null, null, 'ASFAN', true) s where s.trip_id = v_t9;
      actual := actual || ', main campus to ' || v_n;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: Q studies at the main campus, so the Al-Faisaliyah trip is not suggested; after he changes his campus it is'; expected := 'before 0, after 1, 15 minutes before class, score 80'; actual := null;
    begin
      select count(*) into v_n from suggest_trips(v_q) s where s.trip_id = v_t9;
      perform set_commute(v_q, 'Commute Test Area', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g), 'FAISALIYAH');
      select 'before ' || v_n || ', after ' || count(*) || ', ' || min(s.gap_minutes) || ' minutes before class, score ' || min(s.score)
        into actual from suggest_trips(v_q) s where s.trip_id = v_t9;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: an unknown campus is refused when saving the commute'; expected := 'Choose your University of Jeddah campus'; actual := null;
    begin
      perform set_commute(v_q, 'Commute Test Area', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g), 'MARS');
      actual := 'Saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Campuses: without a map point the travel time is the usual time of that campus'; expected := '45 25 25'; actual := null;
    begin
      actual := ujr_travel_minutes(null, null, 'ASFAN') || ' ' || ujr_travel_minutes(null, null, 'FAISALIYAH') || ' '
             || ujr_travel_minutes(null, null, 'REHAB');
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Districts: a district that is not in the list is refused'; expected := 'Choose the district from the list'; actual := null;
    begin
      perform publish_trip(v_p, v_vp, 'Nowhere Land', 'UJ Main Campus (Asfan)', 'Meeting point',
                           (v_day + interval '2 days 7 hours') at time zone 'Asia/Riyadh', 3, 40, true);
      actual := 'Trip published';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Districts: P publishes from Al-Rawdah written in Arabic; the official name and the district code are saved'; expected := 'Al-Rawdah, AL_RAWDAH'; actual := null;
    begin
      v_t10 := publish_trip(v_p, v_vp, 'الروضة', 'ASFAN', 'Meeting point',
                            (v_day + interval '2 days 7 hours') at time zone 'Asia/Riyadh', 3, 40, true);
      select t.origin || ', ' || t.district_id into actual from trips t where t.trip_id = v_t10;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Districts: a search from Al-Khalidiyah, the next district, finds the Al-Rawdah trip with its distance; a search from Makkah does not'; expected := 'nearby 1 at 2.6 km, far 0'; actual := null;
    begin
      select 'nearby ' || count(*) || ' at ' || round(min(s.district_km), 1) || ' km' into actual
        from search_trips(v_q, null, null, null, null, null, 'Al-Khalidiyah') s where s.trip_id = v_t10;
      select count(*) into v_n from search_trips(v_q, null, null, null, null, null, 'Makkah') s where s.trip_id = v_t10;
      actual := actual || ', far ' || v_n;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Districts: Q lives two districts away and has no map point; the trip is still suggested, by the distance between the districts'; expected := 'district 2.62 km, place 40'; actual := null;
    begin
      perform set_commute(v_q, 'Al-Khalidiyah', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g), 'ASFAN');
      select 'district ' || s.district_km || ' km, place ' || s.place_score into actual from suggest_trips(v_q) s where s.trip_id = v_t10;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Districts: the commute needs a district from the list'; expected := 'Choose your district from the list'; actual := null;
    begin
      perform set_commute(v_q, 'Atlantis', null, null, (select jsonb_agg(jsonb_build_object('weekday', g, 'arrive_by', '08:30', 'leave_at', '14:00')) from generate_series(0, 6) g));
      actual := 'Saved';
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    scenario := 'Suggested cost: Al-Rawdah to the main campus is about 50 km by road and SAR 40; a short trip gets the minimum of SAR 10'; expected := '40 for 50 km, short trip 10'; actual := null;
    begin
      select c.suggested_cost || ' for ' || round(c.road_km) || ' km' into actual from suggest_cost('Al-Rawdah', 'ASFAN') c;
      select actual || ', short trip ' || c.suggested_cost into actual from suggest_cost('الفيصلية', 'faisaliyah') c;
    exception when others then actual := sqlerrm; end;
    v_scen := v_scen || scenario; v_exp := v_exp || expected; v_act := v_act || coalesce(actual, 'no result');

    raise exception using errcode = 'UJ000', message = 'undo scenario data';
  exception
    when sqlstate 'UJ000' then null;
    when others then
      v_scen := v_scen || 'The scenario run stopped early'::text; v_exp := v_exp || 'no error'::text; v_act := v_act || sqlerrm;
  end;
  return query
  select g.i, v_scen[g.i], v_exp[g.i], v_act[g.i],
         case when v_act[g.i] like 'SKIPPED%' then 'SKIP'
              when position(lower(v_exp[g.i]) in lower(v_act[g.i])) > 0 then 'PASS'
              else 'FAIL' end
    from generate_subscripts(v_scen, 1) as g(i)
   order by g.i;
end $$;

revoke execute on function run_test_scenarios() from public, anon, authenticated;

select * from run_test_scenarios();
