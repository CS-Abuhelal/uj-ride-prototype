-- Server functions of UJ Ride. Every action of the app is one function that checks the rules
-- before it changes data, so a modified app cannot skip a rule. Also: security helpers,
-- guard triggers on trips and bookings, read functions and the trip suggestion logic.

-- Role of the caller from the sign-in token.
create or replace function ujr_jwt_role()
returns text language sql stable set search_path = public, pg_temp as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role');
$$;

-- True for trusted server-side callers (SQL editor, service role); false for app users.
create or replace function ujr_trusted()
returns boolean language sql stable set search_path = public, pg_temp as $$
  select auth.uid() is null
     and (ujr_jwt_role() = 'service_role' or (ujr_jwt_role() is null and session_user <> 'authenticator'));
$$;

-- University id of the signed-in student.
create or replace function current_student_id()
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select university_id from students where auth_user_id = auth.uid();
$$;

-- Administrator id of the signed-in user, or null.
create or replace function current_admin_id()
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select admin_id from admins where auth_user_id = auth.uid();
$$;

-- True when the signed-in user is an administrator.
create or replace function is_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from admins where auth_user_id = auth.uid());
$$;

-- True for the driver and the confirmed passengers of a trip.
create or replace function ujr_is_trip_member(p_student text, p_trip uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from trips where trip_id = p_trip and driver_id = p_student)
      or exists (select 1 from bookings where trip_id = p_trip and passenger_id = p_student
                 and status in ('CONFIRMED', 'COMPLETED'));
$$;

-- True for the driver and passengers who were confirmed on the trip at some point.
create or replace function ujr_took_part(p_student text, p_trip uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from trips where trip_id = p_trip and driver_id = p_student)
      or exists (select 1 from bookings where trip_id = p_trip and passenger_id = p_student
                 and confirmed_at is not null);
$$;

-- True when the signed-in student is the driver of the trip (used by row level security).
create or replace function is_trip_driver(p_trip uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from trips t join students s on s.university_id = t.driver_id
                 where t.trip_id = p_trip and s.auth_user_id = auth.uid());
$$;

-- True when the signed-in student is a passenger of the trip.
create or replace function is_trip_passenger(p_trip uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from bookings b join students s on s.university_id = b.passenger_id
                 where b.trip_id = p_trip and s.auth_user_id = auth.uid());
$$;

-- True when the signed-in student is the driver or a confirmed passenger.
create or replace function is_trip_member(p_trip uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(ujr_is_trip_member(current_student_id(), p_trip), false);
$$;

-- Today's date in Saudi Arabia (Asia/Riyadh).
create or replace function ujr_today()
returns date language sql stable set search_path = public, pg_temp as $$
  select (now() at time zone 'Asia/Riyadh')::date;
$$;

-- Trims text and collapses spaces; empty text becomes null.
create or replace function ujr_text(p_value text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select nullif(btrim(regexp_replace(p_value, '\s+', ' ', 'g')), '');
$$;

-- Normalises a Saudi plate number, for example "1234abc" -> "1234 ABC".
create or replace function ujr_plate(p_value text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select regexp_replace(upper(btrim(coalesce(p_value, ''))), '^([0-9]{1,4})\s*([A-Z]{3})$', '\1 \2');
$$;

-- Stops the call unless the student id belongs to the signed-in user.
create or replace function ujr_assert_student(p_student text)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if p_student is null then
    raise exception 'A student id is required';
  end if;
  if ujr_trusted() then
    if not exists (select 1 from students where university_id = p_student) then
      raise exception 'Student % not found', p_student;
    end if;
    return;
  end if;
  if not exists (select 1 from students where university_id = p_student and auth_user_id = auth.uid()) then
    raise exception 'You can only act on your own account';
  end if;
end $$;

-- Stops the call unless the caller is that administrator.
create or replace function ujr_assert_admin(p_admin uuid)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if p_admin is null or not exists (select 1 from admins where admin_id = p_admin) then
    raise exception 'Administrator not found';
  end if;
  if not ujr_trusted() and not exists (
    select 1 from admins where admin_id = p_admin and auth_user_id = auth.uid()
  ) then
    raise exception 'Only an administrator can do this';
  end if;
end $$;

-- Stops the call when the student account is suspended.
create or replace function ujr_require_active(p_student text)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_status account_status;
begin
  select account_status into v_status from students where university_id = p_student;
  if v_status is null then
    raise exception 'Student % not found', p_student;
  end if;
  if v_status = 'SUSPENDED' then
    raise exception 'This account is suspended';
  end if;
end $$;

-- Stops the call unless the student is an approved driver whose driving is not suspended.
create or replace function ujr_require_driver(p_student text)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_status approval_status; v_expiry date;
begin
  perform ujr_require_active(p_student);
  select approval_status, licence_expiry into v_status, v_expiry from drivers where university_id = p_student;
  if v_status is null then
    raise exception 'This student has not applied to drive';
  end if;
  if v_status <> 'APPROVED' then
    raise exception 'Driver is not approved (status: %)', v_status;
  end if;
  if v_expiry < ujr_today() then
    raise exception 'The driving licence has expired; apply again with the new licence';
  end if;
end $$;

-- Adds a notification for a student.
create or replace function ujr_notify(p_student text, p_body text)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into notifications (student_id, body) values (p_student, left(p_body, 500));
$$;

-- Explains why a student cannot take a trip at that time (another trip within 60 minutes), or null.
create or replace function ujr_busy_reason(p_student text, p_time timestamptz, p_except_trip uuid)
returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if exists (
    select 1 from trips
     where driver_id = p_student and status in ('PUBLISHED', 'IN_PROGRESS')
       and trip_id is distinct from p_except_trip
       and departure_time > p_time - interval '60 minutes'
       and departure_time < p_time + interval '60 minutes'
  ) then
    return 'DRIVING';
  end if;
  if exists (
    select 1 from bookings b join trips t on t.trip_id = b.trip_id
     where b.passenger_id = p_student and b.status = 'CONFIRMED'
       and t.status in ('PUBLISHED', 'IN_PROGRESS')
       and t.trip_id is distinct from p_except_trip
       and t.departure_time > p_time - interval '60 minutes'
       and t.departure_time < p_time + interval '60 minutes'
  ) then
    return 'RIDING';
  end if;
  return null;
end $$;

-- Trigger on trips: blocks changes that would break a trip (driver, campus, seats below bookings, ...).
create or replace function ujr_trips_guard()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_seats integer; v_taken integer;
begin
  if tg_op = 'UPDATE' then
    if new.driver_id <> old.driver_id then
      raise exception 'The driver of a trip cannot be changed';
    end if;
    if new.campus_id <> old.campus_id or new.to_campus <> old.to_campus or new.district_id <> old.district_id then
      raise exception 'The campus of a trip cannot be changed';
    end if;
    if new.status <> old.status and not (
         (old.status = 'PUBLISHED' and new.status in ('IN_PROGRESS', 'CANCELLED'))
      or (old.status = 'IN_PROGRESS' and new.status = 'COMPLETED')
    ) then
      raise exception 'A trip cannot go from % to %', old.status, new.status;
    end if;
    if new.offered_seats < old.offered_seats then
      select count(*) into v_taken from bookings
       where trip_id = new.trip_id and status in ('CONFIRMED', 'COMPLETED');
      if v_taken > new.offered_seats then
        raise exception 'The trip already has % confirmed passengers', v_taken;
      end if;
    end if;
  end if;
  select seats into v_seats from vehicles where vehicle_id = new.vehicle_id;
  if new.offered_seats > v_seats - 1 then
    raise exception 'The car has only % passenger seats', v_seats - 1;
  end if;
  return new;
end $$;

-- Trigger on bookings: allows only valid status changes and checks seats and the same-gender rule.
create or replace function ujr_bookings_guard()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_trip trips%rowtype; v_taken integer; v_pg gender; v_dg gender;
begin
  if tg_op = 'UPDATE' then
    if new.trip_id <> old.trip_id or new.passenger_id <> old.passenger_id then
      raise exception 'A booking cannot be moved to another trip or passenger';
    end if;
    if new.status <> old.status and not (
         (old.status = 'PENDING' and new.status in ('CONFIRMED', 'REJECTED', 'EXPIRED', 'CANCELLED'))
      or (old.status = 'CONFIRMED' and new.status in ('CANCELLED', 'COMPLETED'))
    ) then
      raise exception 'A booking cannot go from % to %', old.status, new.status;
    end if;
    if new.payment_status <> old.payment_status and not (
         (old.payment_status = 'UNPAID' and new.payment_status in ('PAID_DECLARED', 'CONFIRMED'))
      or (old.payment_status = 'PAID_DECLARED' and new.payment_status = 'CONFIRMED')
    ) then
      raise exception 'A payment cannot go from % to %', old.payment_status, new.payment_status;
    end if;
  end if;
  if new.status not in ('CONFIRMED', 'COMPLETED') then
    new.boarded := false;
  end if;
  if tg_op = 'UPDATE' then
    if new.status = old.status then
      return new;
    end if;
  end if;
  if new.status = 'CONFIRMED' then
    select * into v_trip from trips where trip_id = new.trip_id for update;
  else
    select * into v_trip from trips where trip_id = new.trip_id;
  end if;
  if tg_op = 'INSERT' then
    if v_trip.driver_id = new.passenger_id then
      raise exception 'A driver cannot book a seat on their own trip';
    end if;
    if v_trip.same_gender_only then
      select gender into v_pg from students where university_id = new.passenger_id;
      select gender into v_dg from students where university_id = v_trip.driver_id;
      if v_pg <> v_dg then
        raise exception 'This trip is for % students only', lower(v_dg::text);
      end if;
    end if;
    if (new.status = 'PENDING' and v_trip.status <> 'PUBLISHED')
       or (new.status = 'CONFIRMED' and v_trip.status not in ('PUBLISHED', 'IN_PROGRESS'))
       or (new.status = 'COMPLETED' and v_trip.status <> 'COMPLETED') then
      raise exception 'A % booking cannot be added to a % trip', new.status, v_trip.status;
    end if;
  else
    if new.status = 'CONFIRMED' and v_trip.status <> 'PUBLISHED' then
      raise exception 'The trip is no longer open';
    end if;
    if new.status = 'COMPLETED' and v_trip.status <> 'COMPLETED' then
      raise exception 'A booking is completed only when its trip is completed';
    end if;
    if old.status = 'CONFIRMED' and new.status = 'CANCELLED' and v_trip.status not in ('PUBLISHED', 'CANCELLED') then
      raise exception 'The trip has already started';
    end if;
  end if;
  if new.status in ('CONFIRMED', 'COMPLETED') then
    select count(*) into v_taken from bookings
     where trip_id = new.trip_id and status in ('CONFIRMED', 'COMPLETED') and booking_id <> new.booking_id;
    if v_taken >= v_trip.offered_seats then
      raise exception 'No seats left on this trip';
    end if;
  end if;
  return new;
end $$;

-- Trigger: when a booking closes, removes it from journey plans and tells the passenger.
create or replace function ujr_bookings_closed()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_return uuid;
begin
  update journey_plans set return_booking_id = null where return_booking_id = new.booking_id;
  if found then
    perform ujr_notify(new.passenger_id, 'Your return trip is no longer booked. Remember to book a way back.');
  end if;
  delete from journey_plans where outward_booking_id = new.booking_id returning return_booking_id into v_return;
  if found and v_return is not null then
    perform ujr_notify(new.passenger_id, 'Your outward trip is no longer booked, but your return seat is still booked.');
  end if;
  return null;
end $$;

drop trigger if exists trips_guard on trips;
create trigger trips_guard before insert or update on trips
  for each row execute function ujr_trips_guard();

drop trigger if exists bookings_guard on bookings;
create trigger bookings_guard before insert or update on bookings
  for each row execute function ujr_bookings_guard();

drop trigger if exists bookings_closed on bookings;
create trigger bookings_closed after update of status on bookings
  for each row when (new.status in ('CANCELLED', 'REJECTED', 'EXPIRED') and old.status in ('PENDING', 'CONFIRMED'))
  execute function ujr_bookings_closed();

-- Cancels a published trip and its open bookings, and notifies the passengers.
create or replace function ujr_close_trip(p_trip uuid, p_reason text, p_notice text)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v_status trip_status; r record;
begin
  select status into v_status from trips where trip_id = p_trip for update;
  if v_status is distinct from 'PUBLISHED' then
    return false;
  end if;
  update trips set status = 'CANCELLED', cancelled_at = now(), cancel_reason = left(p_reason, 300) where trip_id = p_trip;
  for r in update bookings set status = 'CANCELLED', decided_at = now(), decision_reason = left(p_reason, 300)
           where trip_id = p_trip and status in ('PENDING', 'CONFIRMED') returning passenger_id loop
    perform ujr_notify(r.passenger_id, p_notice);
  end loop;
  return true;
end $$;

-- Marks a running trip and its confirmed bookings as completed.
create or replace function ujr_finish_trip(p_trip uuid)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n integer := 0; r record;
begin
  update trips set status = 'COMPLETED', completed_at = now() where trip_id = p_trip and status = 'IN_PROGRESS';
  if not found then
    return 0;
  end if;
  for r in update bookings set status = 'COMPLETED'
           where trip_id = p_trip and status = 'CONFIRMED' returning passenger_id, final_share loop
    perform ujr_notify(r.passenger_id, 'Trip completed. Your share is SAR ' || r.final_share || '. Pay the driver, then tap "I have paid".');
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;

-- Closes published trips that were not started 2 hours after departure.
create or replace function ujr_expire_old_trips()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n integer := 0; r record;
begin
  for r in select trip_id, driver_id, origin from trips
            where status = 'PUBLISHED' and departure_time < now() - interval '2 hours'
            order by trip_id for update skip locked loop
    if ujr_close_trip(r.trip_id, 'Trip was not started', 'A trip you booked from ' || r.origin || ' was not started, so it was closed.') then
      perform ujr_notify(r.driver_id, 'Your trip from ' || r.origin || ' was closed because it was not started.');
      v_n := v_n + 1;
    end if;
  end loop;
  for r in select trip_id, driver_id, origin from trips
            where status = 'IN_PROGRESS' and started_at < now() - interval '12 hours'
            order by trip_id for update skip locked loop
    perform ujr_finish_trip(r.trip_id);
    perform ujr_notify(r.driver_id, 'Your trip from ' || r.origin || ' was marked as completed automatically.');
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;

-- Links sign-in accounts to student and admin rows that have the same email (test data).
create or replace function ujr_link_accounts_by_email()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_students integer; v_admins integer;
begin
  update students s set auth_user_id = u.id
    from auth.users u
   where lower(u.email) = s.university_email and s.auth_user_id is null
     and not exists (select 1 from students x where x.auth_user_id = u.id);
  get diagnostics v_students = row_count;
  update admins a set auth_user_id = u.id
    from auth.users u
   where lower(u.email) = a.email and a.auth_user_id is null
     and not exists (select 1 from admins x where x.auth_user_id = u.id);
  get diagnostics v_admins = row_count;
  return v_students + v_admins;
end $$;

-- Creates the student profile after the first sign-in. Checks the uj.edu.sa email,
-- the formats of the IDs and the mobile number, and that none is already registered.
create or replace function register_student(
  p_university_id text, p_national_id text, p_full_name text,
  p_email text, p_mobile text, p_gender gender)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_uid uuid := auth.uid();
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_name text := ujr_text(p_full_name);
  v_mobile text := btrim(coalesce(p_mobile, ''));
  v_auth_email text; v_confirmed timestamptz; v_existing text;
begin
  if not ujr_trusted() then
    if v_uid is null then
      raise exception 'Sign in before registering';
    end if;
    select lower(email), email_confirmed_at into v_auth_email, v_confirmed from auth.users where id = v_uid;
    if v_auth_email is null then
      raise exception 'Sign in before registering';
    end if;
    if v_auth_email <> v_email then
      raise exception 'Register with the same email you signed in with';
    end if;
    if v_confirmed is null then
      raise exception 'Verify your university email first';
    end if;
    if exists (select 1 from students where auth_user_id = v_uid) then
      raise exception 'This account is already registered';
    end if;
    update students set auth_user_id = v_uid
     where university_email = v_email and auth_user_id is null
    returning university_id into v_existing;
    if v_existing is not null then
      return v_existing;
    end if;
  end if;
  if coalesce(p_university_id, '') !~ '^[0-9]{7}$' then
    raise exception 'The university ID must be 7 digits';
  end if;
  if coalesce(p_national_id, '') !~ '^[12][0-9]{9}$' then
    raise exception 'The national ID or Iqama number must be 10 digits and start with 1 or 2';
  end if;
  if v_name is null or length(v_name) not between 3 and 80 then
    raise exception 'Enter your full name (3 to 80 letters)';
  end if;
  if v_email !~ '^[a-z0-9._%+-]+@([a-z0-9-]+\.)*uj\.edu\.sa$' then
    raise exception 'Use your University of Jeddah email (ending in uj.edu.sa)';
  end if;
  if v_mobile !~ '^05[0-9]{8}$' then
    raise exception 'The mobile number must be 10 digits and start with 05';
  end if;
  if p_gender is null then
    raise exception 'Gender is required';
  end if;
  if exists (select 1 from students where university_id = p_university_id) then
    raise exception 'This university ID is already registered';
  end if;
  if exists (select 1 from students where national_id = p_national_id) then
    raise exception 'This national ID is already registered';
  end if;
  if exists (select 1 from students where university_email = v_email) then
    raise exception 'This email is already registered';
  end if;
  if exists (select 1 from students where mobile_number = v_mobile) then
    raise exception 'This mobile number is already registered';
  end if;
  begin
    insert into students (university_id, auth_user_id, national_id, full_name, university_email, mobile_number, gender)
    values (p_university_id, v_uid, p_national_id, v_name, v_email, v_mobile, p_gender);
  exception when unique_violation then
    raise exception 'These details are already registered';
  end;
  perform ujr_notify(p_university_id, 'Welcome to UJ Ride.');
  return p_university_id;
end $$;

-- Changes the name or mobile number of the signed-in student.
create or replace function update_profile(p_student text, p_full_name text, p_mobile text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare v_name text := ujr_text(p_full_name); v_mobile text := btrim(coalesce(p_mobile, ''));
begin
  perform ujr_assert_student(p_student);
  perform ujr_require_active(p_student);
  if v_name is null or length(v_name) not between 3 and 80 then
    raise exception 'Enter your full name (3 to 80 letters)';
  end if;
  if v_mobile !~ '^05[0-9]{8}$' then
    raise exception 'The mobile number must be 10 digits and start with 05';
  end if;
  if exists (select 1 from students where mobile_number = v_mobile and university_id <> p_student) then
    raise exception 'This mobile number is already registered';
  end if;
  begin
    update students set full_name = v_name, mobile_number = v_mobile where university_id = p_student;
  exception when unique_violation then
    raise exception 'This mobile number is already registered';
  end;
  return p_student;
end $$;

-- Checks the plate, model, colour and number of seats of a car.
create or replace function ujr_check_vehicle(p_plate text, p_model text, p_color text, p_seats integer)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  if p_plate !~ '^[0-9]{1,4} [A-Z]{3}$' then
    raise exception 'The plate must be 1 to 4 digits followed by 3 English letters, for example 1234 ABC';
  end if;
  if p_model is null or length(p_model) not between 2 and 40 then
    raise exception 'Enter the car model';
  end if;
  if p_color is null or length(p_color) not between 2 and 30 then
    raise exception 'Enter the car colour';
  end if;
  if p_seats is null or p_seats not between 2 and 8 then
    raise exception 'The number of seats must be between 2 and 8';
  end if;
end $$;

-- Sends a driver application with the licence, the first car and the document photos (status PENDING).
create or replace function apply_to_drive(
  p_student text, p_licence_number text, p_licence_expiry date, p_licence_document text,
  p_plate text, p_model text, p_color text, p_seats integer, p_registration_document text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_vehicle uuid; v_status approval_status; v_expiry date;
  v_plate text := ujr_plate(p_plate); v_model text := ujr_text(p_model); v_color text := ujr_text(p_color);
  v_owner text; v_vstatus approval_status;
begin
  perform ujr_assert_student(p_student);
  perform ujr_require_active(p_student);
  perform 1 from students where university_id = p_student for no key update;
  select approval_status, licence_expiry into v_status, v_expiry from drivers where university_id = p_student;
  if v_status = 'PENDING' then
    raise exception 'Your application is already waiting for review';
  end if;
  if v_status = 'APPROVED' and v_expiry >= ujr_today() then
    raise exception 'You are already an approved driver';
  end if;
  if v_status = 'SUSPENDED' then
    raise exception 'Driving is suspended for this account';
  end if;
  if coalesce(p_licence_number, '') !~ '^[0-9]{10}$' then
    raise exception 'The licence number must be 10 digits';
  end if;
  if p_licence_expiry is null or p_licence_expiry <= ujr_today() then
    raise exception 'The driving licence has expired';
  end if;
  perform ujr_check_vehicle(v_plate, v_model, v_color, p_seats);
  if exists (select 1 from drivers where licence_number = p_licence_number and university_id <> p_student) then
    raise exception 'This licence number is registered to another driver';
  end if;
  select vehicle_id, driver_id, approval_status into v_vehicle, v_owner, v_vstatus from vehicles where plate_number = v_plate;
  if v_owner is not null and v_owner <> p_student then
    raise exception 'This plate number is registered to another driver';
  end if;
  begin
    insert into drivers (university_id, licence_number, licence_expiry, licence_document)
    values (p_student, p_licence_number, p_licence_expiry, ujr_text(p_licence_document))
    on conflict (university_id) do update
      set licence_number = excluded.licence_number,
          licence_expiry = excluded.licence_expiry,
          licence_document = excluded.licence_document,
          approval_status = 'PENDING', reviewed_by = null, reviewed_at = null,
          decision_reason = null, applied_at = now();
    if v_vehicle is null then
      insert into vehicles (driver_id, plate_number, model, color, seats, registration_document)
      values (p_student, v_plate, v_model, v_color, p_seats, ujr_text(p_registration_document))
      returning vehicle_id into v_vehicle;
    elsif v_vstatus <> 'APPROVED' then
      update vehicles
         set model = v_model, color = v_color, seats = p_seats,
             registration_document = ujr_text(p_registration_document),
             approval_status = 'PENDING', reviewed_by = null, reviewed_at = null, decision_reason = null
       where vehicle_id = v_vehicle;
    end if;
  exception when unique_violation then
    raise exception 'This licence or plate number is already registered';
  end;
  return v_vehicle;
end $$;

-- Adds another car for an approved driver; it waits for its own approval.
create or replace function add_vehicle(
  p_driver text, p_plate text, p_model text, p_color text, p_seats integer, p_registration_document text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_vehicle uuid; v_owner text; v_vstatus approval_status;
  v_plate text := ujr_plate(p_plate); v_model text := ujr_text(p_model); v_color text := ujr_text(p_color);
begin
  perform ujr_assert_student(p_driver);
  perform ujr_require_driver(p_driver);
  perform 1 from students where university_id = p_driver for no key update;
  perform ujr_check_vehicle(v_plate, v_model, v_color, p_seats);
  select vehicle_id, driver_id, approval_status into v_vehicle, v_owner, v_vstatus from vehicles where plate_number = v_plate;
  if v_owner is not null and v_owner <> p_driver then
    raise exception 'This plate number is registered to another driver';
  end if;
  if v_vehicle is not null and v_vstatus <> 'REJECTED' then
    raise exception 'This vehicle is already registered (status: %)', v_vstatus;
  end if;
  if (select count(*) from vehicles where driver_id = p_driver and approval_status in ('PENDING', 'APPROVED')) >= 3 then
    raise exception 'A driver can register up to 3 vehicles';
  end if;
  begin
    if v_vehicle is null then
      insert into vehicles (driver_id, plate_number, model, color, seats, registration_document)
      values (p_driver, v_plate, v_model, v_color, p_seats, ujr_text(p_registration_document))
      returning vehicle_id into v_vehicle;
    else
      update vehicles
         set model = v_model, color = v_color, seats = p_seats,
             registration_document = ujr_text(p_registration_document),
             approval_status = 'PENDING', reviewed_by = null, reviewed_at = null, decision_reason = null
       where vehicle_id = v_vehicle;
    end if;
  exception when unique_violation then
    raise exception 'This plate number is already registered';
  end;
  return v_vehicle;
end $$;

-- Administrator approves or rejects a driver application; a rejection needs a reason.
create or replace function admin_review_driver(p_admin uuid, p_driver text, p_approve boolean, p_reason text default null)
returns approval_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_status approval_status; v_expiry date; v_new approval_status; v_reason text := ujr_text(p_reason);
begin
  perform ujr_assert_admin(p_admin);
  if p_approve is null then
    raise exception 'Choose approve or reject';
  end if;
  select approval_status, licence_expiry into v_status, v_expiry from drivers where university_id = p_driver for update;
  if v_status is null then
    raise exception 'No driver application for %', p_driver;
  end if;
  if v_status <> 'PENDING' then
    raise exception 'This application was already reviewed (status: %)', v_status;
  end if;
  if not p_approve and (v_reason is null or length(v_reason) < 3) then
    raise exception 'A reason is required when rejecting';
  end if;
  if p_approve and v_expiry < ujr_today() then
    raise exception 'The licence has expired, so the application cannot be approved';
  end if;
  v_new := case when p_approve then 'APPROVED'::approval_status else 'REJECTED'::approval_status end;
  update drivers
     set approval_status = v_new, reviewed_by = p_admin, reviewed_at = now(), decision_reason = left(v_reason, 300)
   where university_id = p_driver;
  update vehicles
     set approval_status = v_new, reviewed_by = p_admin, reviewed_at = now(), decision_reason = left(v_reason, 300)
   where driver_id = p_driver and approval_status = 'PENDING';
  perform ujr_notify(p_driver,
    case when p_approve then 'Your driver application was approved.'
         else 'Your driver application was rejected: ' || v_reason || '. You can apply again.' end);
  return v_new;
end $$;

-- Administrator approves or rejects a car; a rejection needs a reason.
create or replace function admin_review_vehicle(p_admin uuid, p_vehicle uuid, p_approve boolean, p_reason text default null)
returns approval_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_v vehicles%rowtype; v_dstatus approval_status; v_new approval_status; v_reason text := ujr_text(p_reason);
begin
  perform ujr_assert_admin(p_admin);
  if p_approve is null then
    raise exception 'Choose approve or reject';
  end if;
  select * into v_v from vehicles where vehicle_id = p_vehicle for update;
  if v_v.vehicle_id is null then
    raise exception 'Vehicle not found';
  end if;
  if v_v.approval_status <> 'PENDING' then
    raise exception 'This vehicle was already reviewed (status: %)', v_v.approval_status;
  end if;
  select approval_status into v_dstatus from drivers where university_id = v_v.driver_id;
  if v_dstatus = 'PENDING' then
    raise exception 'Review the driver application first';
  end if;
  if not p_approve and (v_reason is null or length(v_reason) < 3) then
    raise exception 'A reason is required when rejecting';
  end if;
  v_new := case when p_approve then 'APPROVED'::approval_status else 'REJECTED'::approval_status end;
  update vehicles
     set approval_status = v_new, reviewed_by = p_admin, reviewed_at = now(), decision_reason = left(v_reason, 300)
   where vehicle_id = p_vehicle;
  perform ujr_notify(v_v.driver_id,
    case when p_approve then 'Your vehicle ' || v_v.plate_number || ' was approved.'
         else 'Your vehicle ' || v_v.plate_number || ' was rejected: ' || v_reason || '.' end);
  return v_new;
end $$;

-- Publishes a trip. Only approved drivers with an approved car; seats cannot exceed the car;
-- the trip must go to a campus or leave from one; no other trip of the driver within 60 minutes.
create or replace function publish_trip(
  p_driver text, p_vehicle uuid, p_origin text, p_destination text, p_meeting_point text,
  p_departure timestamptz, p_seats integer, p_total_cost numeric, p_same_gender_only boolean default true,
  p_meeting_lat numeric default null, p_meeting_lng numeric default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_seats integer; v_trip uuid; v_busy text; v_expiry date;
  v_origin text := ujr_text(p_origin); v_destination text := ujr_text(p_destination);
  v_meeting text := ujr_text(p_meeting_point);
  v_from_campus text; v_to_campus text; v_campus_name text; v_district text; v_district_name text;
begin
  perform ujr_assert_student(p_driver);
  perform 1 from students where university_id = p_driver for no key update;
  perform ujr_require_driver(p_driver);
  select seats into v_seats from vehicles
   where vehicle_id = p_vehicle and driver_id = p_driver and approval_status = 'APPROVED';
  if v_seats is null then
    raise exception 'This vehicle is not an approved vehicle of the driver';
  end if;
  if v_origin is null or length(v_origin) not between 2 and 120
     or v_destination is null or length(v_destination) not between 2 and 120 then
    raise exception 'Enter where the trip starts and where it ends';
  end if;
  if lower(v_origin) = lower(v_destination) then
    raise exception 'The start and the destination must be different';
  end if;
  v_from_campus := ujr_campus_of(v_origin);
  v_to_campus := ujr_campus_of(v_destination);
  if v_from_campus is null and v_to_campus is null then
    raise exception 'Choose a University of Jeddah campus as the start or the destination';
  end if;
  if v_from_campus is not null and v_to_campus is not null then
    raise exception 'A trip must start or end in a district, not at two campuses';
  end if;
  select name into v_campus_name from campuses where campus_id = coalesce(v_to_campus, v_from_campus);
  v_district := ujr_district_of(case when v_to_campus is not null then v_origin else v_destination end);
  if v_district is null then
    raise exception 'Choose the district from the list';
  end if;
  select name into v_district_name from districts where district_id = v_district;
  if v_to_campus is not null then
    v_origin := v_district_name;
    v_destination := v_campus_name;
  else
    v_origin := v_campus_name;
    v_destination := v_district_name;
  end if;
  if v_meeting is null or length(v_meeting) not between 2 and 120 then
    raise exception 'Enter the meeting point';
  end if;
  if (p_meeting_lat is null) <> (p_meeting_lng is null)
     or p_meeting_lat not between -90 and 90 or p_meeting_lng not between -180 and 180 then
    raise exception 'The meeting point location is not valid';
  end if;
  if p_seats is null or p_seats < 1 then
    raise exception 'Offer at least one seat';
  end if;
  if p_seats > v_seats - 1 then
    raise exception 'The car has only % passenger seats', v_seats - 1;
  end if;
  if p_total_cost is null or p_total_cost <= 0 or p_total_cost > 500 then
    raise exception 'The total cost must be more than 0 and at most SAR 500';
  end if;
  if p_departure is null or p_departure <= now() + interval '15 minutes' then
    raise exception 'Departure must be at least 15 minutes from now';
  end if;
  if p_departure > now() + interval '30 days' then
    raise exception 'A trip can be published up to 30 days ahead';
  end if;
  select licence_expiry into v_expiry from drivers where university_id = p_driver;
  if v_expiry < (p_departure at time zone 'Asia/Riyadh')::date then
    raise exception 'Your driving licence expires before this trip';
  end if;
  v_busy := ujr_busy_reason(p_driver, p_departure, null);
  if v_busy = 'DRIVING' then
    raise exception 'You already have a trip within 60 minutes of this time';
  elsif v_busy = 'RIDING' then
    raise exception 'You have a confirmed seat on another trip at that time';
  end if;
  insert into trips (driver_id, vehicle_id, origin, destination, campus_id, to_campus, district_id, meeting_point, meeting_lat, meeting_lng,
                     departure_time, offered_seats, total_cost, same_gender_only)
  values (p_driver, p_vehicle, v_origin, v_destination, coalesce(v_to_campus, v_from_campus), v_to_campus is not null, v_district,
          v_meeting, p_meeting_lat, p_meeting_lng,
          p_departure, p_seats, round(p_total_cost, 2), coalesce(p_same_gender_only, true))
  returning trip_id into v_trip;
  return v_trip;
end $$;

-- Driver cancels a trip before it starts; bookings are cancelled and passengers notified.
create or replace function cancel_trip(p_driver text, p_trip uuid, p_reason text default null)
returns trip_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_trip trips%rowtype;
begin
  perform ujr_assert_student(p_driver);
  select * into v_trip from trips where trip_id = p_trip for update;
  if v_trip.trip_id is null or v_trip.driver_id <> p_driver then
    raise exception 'Trip not found for this driver';
  end if;
  if v_trip.status <> 'PUBLISHED' then
    raise exception 'Only a trip that has not started can be cancelled (status: %)', v_trip.status;
  end if;
  perform ujr_close_trip(p_trip, coalesce(ujr_text(p_reason), 'Trip cancelled by driver'),
                         'The driver cancelled the trip from ' || v_trip.origin || '.');
  return 'CANCELLED';
end $$;

-- Passenger requests a seat. Checks: active account, not the own trip, no duplicate request,
-- same-gender rule and free seats. Returns the estimated and maximum share. A pending request holds no seat.
create or replace function request_seat(p_passenger text, p_trip uuid, p_pickup text default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_trip trips%rowtype; v_pg gender; v_dg gender; v_est numeric; v_max numeric;
  v_booking uuid; v_taken integer; v_busy text; v_pickup text := ujr_text(p_pickup);
begin
  perform ujr_assert_student(p_passenger);
  if exists (select 1 from trips where trip_id = p_trip and driver_id = p_passenger) then
    raise exception 'A driver cannot book a seat on their own trip';
  end if;
  select * into v_trip from trips where trip_id = p_trip for update;
  if v_trip.trip_id is null then
    raise exception 'Trip not found';
  end if;
  perform 1 from students where university_id = p_passenger for no key update;
  perform ujr_require_active(p_passenger);
  if v_trip.status <> 'PUBLISHED' or v_trip.departure_time <= now() then
    raise exception 'This trip is no longer open for booking';
  end if;
  select gender into v_pg from students where university_id = p_passenger;
  select gender into v_dg from students where university_id = v_trip.driver_id;
  if v_trip.same_gender_only and v_pg <> v_dg then
    raise exception 'This trip is for % students only', lower(v_dg::text);
  end if;
  if exists (select 1 from bookings where trip_id = p_trip and passenger_id = p_passenger
             and status in ('PENDING', 'CONFIRMED', 'COMPLETED')) then
    raise exception 'You already have a request for this trip';
  end if;
  select count(*) into v_taken from bookings where trip_id = p_trip and status = 'CONFIRMED';
  if v_taken >= v_trip.offered_seats then
    raise exception 'This trip is full';
  end if;
  v_busy := ujr_busy_reason(p_passenger, v_trip.departure_time, p_trip);
  if v_busy = 'DRIVING' then
    raise exception 'You are driving another trip at that time';
  elsif v_busy = 'RIDING' then
    raise exception 'You already have a confirmed seat on another trip at that time';
  end if;
  if (select count(*) from bookings b join trips t on t.trip_id = b.trip_id
       where b.passenger_id = p_passenger and b.status = 'PENDING' and t.status = 'PUBLISHED') >= 5 then
    raise exception 'You have too many pending requests; wait for an answer or cancel one';
  end if;
  if v_pickup is not null and length(v_pickup) > 120 then
    raise exception 'The pickup point is too long';
  end if;
  v_max := v_trip.total_cost;
  v_est := round(v_trip.total_cost / (v_taken + 1), 2);
  begin
    insert into bookings (trip_id, passenger_id, pickup_point, estimated_share, max_share)
    values (p_trip, p_passenger, coalesce(v_pickup, v_trip.meeting_point), v_est, v_max)
    returning booking_id into v_booking;
  exception when unique_violation then
    raise exception 'You already have a request for this trip';
  end;
  perform ujr_notify(v_trip.driver_id, 'New seat request for your trip from ' || v_trip.origin || '.');
  return v_booking;
end $$;

-- Driver accepts or rejects a request. On accept the server checks again and takes exactly one seat.
create or replace function respond_to_request(p_driver text, p_booking uuid, p_accept boolean, p_reason text default null)
returns booking_status language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_b bookings%rowtype; v_trip trips%rowtype; v_trip_id uuid; v_passenger text;
  v_confirmed integer; v_busy text; v_reason text := left(ujr_text(p_reason), 300);
begin
  perform ujr_assert_student(p_driver);
  if p_accept is null then
    raise exception 'Choose accept or reject';
  end if;
  select trip_id, passenger_id into v_trip_id, v_passenger from bookings where booking_id = p_booking;
  if v_trip_id is null then
    raise exception 'Booking not found';
  end if;
  select * into v_trip from trips where trip_id = v_trip_id for update;
  if v_trip.driver_id <> p_driver then
    raise exception 'Only the driver of this trip can respond';
  end if;
  if p_accept then
    perform ujr_require_driver(p_driver);
    perform 1 from students where university_id = v_passenger for no key update;
  end if;
  select * into v_b from bookings where booking_id = p_booking for update;
  if v_b.status <> 'PENDING' then
    raise exception 'This request is not pending (status: %)', v_b.status;
  end if;
  if not p_accept then
    update bookings set status = 'REJECTED', decided_at = now(), decision_reason = v_reason where booking_id = p_booking;
    perform ujr_notify(v_passenger, 'Your seat request was not accepted' || coalesce(': ' || v_reason, '') || '.');
    return 'REJECTED';
  end if;
  if v_trip.status <> 'PUBLISHED' or v_trip.departure_time <= now() then
    raise exception 'The trip is no longer open';
  end if;
  if (select account_status from students where university_id = v_passenger) = 'SUSPENDED' then
    raise exception 'This passenger''s account is suspended';
  end if;
  select count(*) into v_confirmed from bookings where trip_id = v_trip_id and status = 'CONFIRMED';
  if v_confirmed >= v_trip.offered_seats then
    raise exception 'No seats left on this trip';
  end if;
  v_busy := ujr_busy_reason(v_passenger, v_trip.departure_time, v_trip_id);
  if v_busy = 'DRIVING' then
    raise exception 'This passenger is driving another trip at that time';
  elsif v_busy = 'RIDING' then
    raise exception 'This passenger already has a confirmed seat on another trip at that time';
  end if;
  update bookings set status = 'CONFIRMED', confirmed_at = now(), decided_at = now(), decision_reason = null
   where booking_id = p_booking;
  perform ujr_notify(v_passenger, 'Your seat from ' || v_trip.origin || ' is confirmed. Meeting point: ' || v_trip.meeting_point || '.');
  return 'CONFIRMED';
end $$;

-- Passenger cancels a booking; a confirmed seat becomes free again.
create or replace function cancel_booking(p_passenger text, p_booking uuid)
returns booking_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_b bookings%rowtype; v_trip trips%rowtype; v_trip_id uuid;
begin
  perform ujr_assert_student(p_passenger);
  select trip_id into v_trip_id from bookings where booking_id = p_booking and passenger_id = p_passenger;
  if v_trip_id is null then
    raise exception 'Booking not found for this passenger';
  end if;
  select * into v_trip from trips where trip_id = v_trip_id for update;
  select * into v_b from bookings where booking_id = p_booking for update;
  if v_b.status not in ('PENDING', 'CONFIRMED') then
    raise exception 'This booking cannot be cancelled (status: %)', v_b.status;
  end if;
  if v_trip.status <> 'PUBLISHED' then
    raise exception 'The trip has already started';
  end if;
  update bookings set status = 'CANCELLED', decided_at = now(), decision_reason = 'Cancelled by passenger'
   where booking_id = p_booking;
  if v_b.status = 'CONFIRMED' then
    perform ujr_notify(v_trip.driver_id, 'A passenger cancelled a confirmed seat on your trip from ' || v_trip.origin || '. One seat is free again.');
  end if;
  return 'CANCELLED';
end $$;

-- Driver marks whether a confirmed passenger got in the car.
create or replace function mark_boarded(p_driver text, p_booking uuid, p_boarded boolean default true)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v_b bookings%rowtype; v_trip trips%rowtype; v_trip_id uuid;
begin
  perform ujr_assert_student(p_driver);
  select trip_id into v_trip_id from bookings where booking_id = p_booking;
  select * into v_trip from trips where trip_id = v_trip_id for update;
  if v_trip.trip_id is null or v_trip.driver_id <> p_driver then
    raise exception 'Booking not found for this driver';
  end if;
  select * into v_b from bookings where booking_id = p_booking for update;
  if v_b.status <> 'CONFIRMED' or v_trip.status <> 'PUBLISHED' then
    raise exception 'Only a confirmed passenger can board before the trip starts';
  end if;
  update bookings set boarded = coalesce(p_boarded, true) where booking_id = p_booking;
  return coalesce(p_boarded, true);
end $$;

-- Starts a trip: from 30 minutes before departure and with at least one passenger on board.
-- Fixes each final share = total cost / passengers on board (the driver pays nothing).
create or replace function start_trip(p_driver text, p_trip uuid)
returns numeric language plpgsql security definer set search_path = public, pg_temp as $$
declare v_trip trips%rowtype; v_n integer; v_share numeric; r record;
begin
  perform ujr_assert_student(p_driver);
  perform ujr_require_driver(p_driver);
  select * into v_trip from trips where trip_id = p_trip for update;
  if v_trip.trip_id is null or v_trip.driver_id <> p_driver then
    raise exception 'Trip not found for this driver';
  end if;
  if v_trip.status <> 'PUBLISHED' then
    raise exception 'The trip cannot be started (status: %)', v_trip.status;
  end if;
  if now() < v_trip.departure_time - interval '30 minutes' then
    raise exception 'The trip can be started from 30 minutes before departure';
  end if;
  if now() > v_trip.departure_time + interval '2 hours' then
    raise exception 'This trip was not started in time and can no longer be started';
  end if;
  perform 1 from bookings where trip_id = p_trip and status = 'CONFIRMED' for update;
  select count(*) into v_n from bookings where trip_id = p_trip and status = 'CONFIRMED' and boarded;
  if v_n = 0 then
    raise exception 'No confirmed passenger is on board';
  end if;
  v_share := round(v_trip.total_cost / v_n, 2);
  for r in update bookings set status = 'CANCELLED', decided_at = now(), decision_reason = 'Did not board'
           where trip_id = p_trip and status = 'CONFIRMED' and not boarded returning passenger_id loop
    perform ujr_notify(r.passenger_id, 'The trip started without you, so your seat was cancelled.');
  end loop;
  for r in update bookings set status = 'EXPIRED', decided_at = now(), decision_reason = 'Trip started'
           where trip_id = p_trip and status = 'PENDING' returning passenger_id loop
    perform ujr_notify(r.passenger_id, 'Your seat request expired because the trip started.');
  end loop;
  for r in update bookings set final_share = v_share
           where trip_id = p_trip and status = 'CONFIRMED' returning passenger_id loop
    perform ujr_notify(r.passenger_id, 'Your trip from ' || v_trip.origin || ' to ' || v_trip.destination || ' has started.');
  end loop;
  update trips set status = 'IN_PROGRESS', started_at = now() where trip_id = p_trip;
  return v_share;
end $$;

-- Completes a running trip; the passengers can now pay.
create or replace function complete_trip(p_driver text, p_trip uuid)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_trip trips%rowtype;
begin
  perform ujr_assert_student(p_driver);
  select * into v_trip from trips where trip_id = p_trip for update;
  if v_trip.trip_id is null or v_trip.driver_id <> p_driver then
    raise exception 'Trip not found for this driver';
  end if;
  if v_trip.status <> 'IN_PROGRESS' then
    raise exception 'Only a trip in progress can be completed (status: %)', v_trip.status;
  end if;
  return ujr_finish_trip(p_trip);
end $$;

-- Passenger declares the share paid (UNPAID -> PAID_DECLARED); only after completion.
create or replace function mark_paid(p_passenger text, p_booking uuid)
returns payment_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_b bookings%rowtype; v_driver text;
begin
  perform ujr_assert_student(p_passenger);
  select * into v_b from bookings where booking_id = p_booking and passenger_id = p_passenger for update;
  if v_b.booking_id is null then
    raise exception 'Booking not found for this passenger';
  end if;
  if v_b.status <> 'COMPLETED' then
    raise exception 'Payment can be marked only after the trip is completed';
  end if;
  if v_b.payment_status <> 'UNPAID' then
    raise exception 'Payment was already marked (status: %)', v_b.payment_status;
  end if;
  update bookings set payment_status = 'PAID_DECLARED', paid_declared_at = now() where booking_id = p_booking;
  select driver_id into v_driver from trips where trip_id = v_b.trip_id;
  perform ujr_notify(v_driver, 'A passenger says they paid SAR ' || v_b.final_share || '. Please confirm.');
  return 'PAID_DECLARED';
end $$;

-- Driver confirms a payment (-> CONFIRMED); only the driver of the trip.
create or replace function confirm_payment(p_driver text, p_booking uuid)
returns payment_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_b bookings%rowtype; v_driver text;
begin
  perform ujr_assert_student(p_driver);
  select * into v_b from bookings where booking_id = p_booking for update;
  select driver_id into v_driver from trips where trip_id = v_b.trip_id;
  if v_b.booking_id is null or v_driver is distinct from p_driver then
    raise exception 'Only the driver of this trip can confirm the payment';
  end if;
  if v_b.status <> 'COMPLETED' then
    raise exception 'Payment can be confirmed only after the trip is completed';
  end if;
  if v_b.payment_status = 'CONFIRMED' then
    raise exception 'This payment is already confirmed';
  end if;
  update bookings
     set payment_status = 'CONFIRMED', paid_declared_at = coalesce(paid_declared_at, now()), payment_confirmed_at = now()
   where booking_id = p_booking;
  perform ujr_notify(v_b.passenger_id, 'The driver confirmed your payment.');
  return 'CONFIRMED';
end $$;

-- Number of unread chat messages of a trip for a student.
create or replace function ujr_unread_messages(p_student text, p_trip uuid)
returns integer language sql stable security definer set search_path = public, pg_temp as $$
  select case when ujr_is_trip_member(p_student, p_trip) then
           (select count(*)::integer from messages m
             where m.trip_id = p_trip and m.sender_id <> p_student
               and m.sent_at > coalesce((select r.last_read_at from chat_reads r
                                          where r.trip_id = p_trip and r.student_id = p_student), '-infinity'))
         else 0 end;
$$;

-- Saves that the student has read the trip chat.
create or replace function mark_chat_read(p_student text, p_trip uuid)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n integer;
begin
  perform ujr_assert_student(p_student);
  if not ujr_is_trip_member(p_student, p_trip) then
    raise exception 'Only the driver and confirmed passengers can use this chat';
  end if;
  v_n := ujr_unread_messages(p_student, p_trip);
  insert into chat_reads (trip_id, student_id, last_read_at) values (p_trip, p_student, clock_timestamp())
  on conflict (trip_id, student_id) do update set last_read_at = excluded.last_read_at;
  return v_n;
end $$;

-- Sends a chat message; only the driver and confirmed passengers.
create or replace function send_message(p_sender text, p_trip uuid, p_body text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid; v_status trip_status; v_body text := btrim(coalesce(p_body, ''));
begin
  perform ujr_assert_student(p_sender);
  perform ujr_require_active(p_sender);
  select status into v_status from trips where trip_id = p_trip;
  if v_status is null then
    raise exception 'Trip not found';
  end if;
  if not ujr_is_trip_member(p_sender, p_trip) then
    raise exception 'Only the driver and confirmed passengers can use this chat';
  end if;
  if v_status in ('COMPLETED', 'CANCELLED') then
    raise exception 'The trip chat is closed; past messages can still be read';
  end if;
  if length(v_body) not between 1 and 1000 then
    raise exception 'A message must have 1 to 1000 characters';
  end if;
  insert into messages (trip_id, sender_id, body, sent_at) values (p_trip, p_sender, v_body, clock_timestamp())
  returning message_id into v_id;
  insert into chat_reads (trip_id, student_id, last_read_at) values (p_trip, p_sender, clock_timestamp())
  on conflict (trip_id, student_id) do update set last_read_at = excluded.last_read_at;
  return v_id;
end $$;

-- Links an outward booking with a return booking (way back).
create or replace function create_journey_plan(p_passenger text, p_outward uuid, p_return uuid default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_out timestamptz; v_ret timestamptz; v_plan uuid;
begin
  perform ujr_assert_student(p_passenger);
  perform 1 from students where university_id = p_passenger for no key update;
  perform 1 from bookings
    where booking_id in (p_outward, p_return) and passenger_id = p_passenger
    order by booking_id for share;
  select t.departure_time into v_out from bookings b join trips t on t.trip_id = b.trip_id
   where b.booking_id = p_outward and b.passenger_id = p_passenger
     and b.status in ('PENDING', 'CONFIRMED') and t.status = 'PUBLISHED';
  if v_out is null then
    raise exception 'The outward booking must be an open booking of this passenger';
  end if;
  if exists (select 1 from journey_plans where return_booking_id = p_outward) then
    raise exception 'This booking is already the return trip of another plan';
  end if;
  if p_return is not null then
    if p_return = p_outward then
      raise exception 'The return booking must be a different booking';
    end if;
    select t.departure_time into v_ret from bookings b join trips t on t.trip_id = b.trip_id
     where b.booking_id = p_return and b.passenger_id = p_passenger
       and b.status in ('PENDING', 'CONFIRMED') and t.status = 'PUBLISHED';
    if v_ret is null then
      raise exception 'The return booking must be an open booking of this passenger';
    end if;
    if v_ret <= v_out then
      raise exception 'The return trip must leave after the outward trip';
    end if;
    if exists (select 1 from journey_plans
                where outward_booking_id = p_return
                   or (return_booking_id = p_return and outward_booking_id <> p_outward)) then
      raise exception 'This return booking is already used in another plan';
    end if;
  end if;
  insert into journey_plans (passenger_id, outward_booking_id, return_booking_id)
  values (p_passenger, p_outward, p_return)
  on conflict (outward_booking_id) do update set return_booking_id = excluded.return_booking_id
  returning plan_id into v_plan;
  if p_return is null then
    perform ujr_notify(p_passenger, 'No return trip is planned yet. Remember to book a way back.');
  end if;
  return v_plan;
end $$;

-- Removes a journey plan.
create or replace function remove_journey_plan(p_passenger text, p_plan uuid)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_passenger);
  delete from journey_plans where plan_id = p_plan and passenger_id = p_passenger;
  if not found then
    raise exception 'Journey plan not found for this passenger';
  end if;
  return true;
end $$;

-- Marks one or all notifications as read.
create or replace function mark_notifications_read(p_student text, p_notification uuid default null)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n integer;
begin
  perform ujr_assert_student(p_student);
  update notifications set is_read = true
   where student_id = p_student and not is_read
     and (p_notification is null or notification_id = p_notification);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- Reports another student from the same trip; one open report per trip and person.
create or replace function report_student(p_reporter text, p_reported text, p_trip uuid, p_reason text, p_details text default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid; v_reason text := ujr_text(p_reason); v_details text := nullif(btrim(coalesce(p_details, '')), '');
begin
  perform ujr_assert_student(p_reporter);
  perform ujr_require_active(p_reporter);
  if p_reported is null or not exists (select 1 from students where university_id = p_reported) then
    raise exception 'The reported student was not found';
  end if;
  if p_reported = p_reporter then
    raise exception 'You cannot report yourself';
  end if;
  if p_trip is null or not exists (select 1 from trips where trip_id = p_trip) then
    raise exception 'Choose the trip this report is about';
  end if;
  if not (ujr_took_part(p_reporter, p_trip) and ujr_took_part(p_reported, p_trip)) then
    raise exception 'Both students must have taken part in the reported trip';
  end if;
  select r into v_reason from unnest(ujr_report_reasons()) as r where lower(r) = lower(v_reason);
  if v_reason is null then
    raise exception 'Choose a reason from the list';
  end if;
  if v_reason = 'Other' and coalesce(length(v_details), 0) < 3 then
    raise exception 'Describe what happened';
  end if;
  if length(v_details) > 1000 then
    raise exception 'The details are too long (1000 characters at most)';
  end if;
  begin
    insert into reports (reporter_id, reported_id, trip_id, reason, details)
    values (p_reporter, p_reported, p_trip, v_reason, v_details)
    returning report_id into v_id;
  exception when unique_violation then
    raise exception 'You already reported this student for this trip';
  end;
  return v_id;
end $$;

-- Administrator starts reviewing a report.
create or replace function admin_start_review(p_admin uuid, p_report uuid)
returns report_status language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_admin(p_admin);
  update reports set status = 'UNDER_REVIEW', reviewed_by = p_admin where report_id = p_report and status = 'OPEN';
  if not found then
    raise exception 'Open report not found';
  end if;
  return 'UNDER_REVIEW';
end $$;

-- Administrator closes a report with a written decision.
create or replace function admin_close_report(p_admin uuid, p_report uuid, p_decision text)
returns report_status language plpgsql security definer set search_path = public, pg_temp as $$
declare v_decision text := ujr_text(p_decision);
begin
  perform ujr_assert_admin(p_admin);
  if v_decision is null or length(v_decision) < 3 then
    raise exception 'Write the decision before closing the report';
  end if;
  update reports set status = 'CLOSED', reviewed_by = p_admin, decision = left(v_decision, 500), closed_at = now()
   where report_id = p_report and status <> 'CLOSED';
  if not found then
    raise exception 'Open report not found';
  end if;
  return 'CLOSED';
end $$;

-- Administrator suspends driving or the whole account, with a reason.
create or replace function admin_suspend(p_admin uuid, p_student text, p_type action_type, p_reason text, p_report uuid default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid; v_reason text := ujr_text(p_reason); v_r reports%rowtype; r record;
begin
  perform ujr_assert_admin(p_admin);
  if p_type is null then
    raise exception 'Choose the type of suspension';
  end if;
  if v_reason is null or length(v_reason) not between 3 and 300 then
    raise exception 'A reason is required (3 to 300 characters)';
  end if;
  perform 1 from students where university_id = p_student for no key update;
  if not found then
    raise exception 'Student not found';
  end if;
  if exists (select 1 from admin_actions where student_id = p_student and action_type = p_type and active) then
    raise exception 'This suspension is already active';
  end if;
  if p_report is not null then
    select * into v_r from reports where report_id = p_report for update;
    if v_r.report_id is null then
      raise exception 'Report not found';
    end if;
    if v_r.reported_id <> p_student then
      raise exception 'This report is about another student';
    end if;
    if v_r.status = 'CLOSED' then
      raise exception 'This report is already closed';
    end if;
  end if;
  if p_type = 'ACCOUNT_SUSPENSION' then
    update students set account_status = 'SUSPENDED' where university_id = p_student;
  else
    update drivers set approval_status = 'SUSPENDED' where university_id = p_student and approval_status = 'APPROVED';
    if not found then
      raise exception 'This student is not an approved driver';
    end if;
  end if;
  for r in select trip_id, origin from trips
            where driver_id = p_student and status = 'PUBLISHED' order by trip_id for update loop
    perform ujr_close_trip(r.trip_id, 'Driver suspended',
                           'The trip from ' || r.origin || ' was cancelled because the driver is no longer available.');
  end loop;
  if p_type = 'ACCOUNT_SUSPENSION' then
    for r in select b.booking_id, b.status, t.driver_id, t.origin
               from bookings b join trips t on t.trip_id = b.trip_id
              where b.passenger_id = p_student and b.status in ('PENDING', 'CONFIRMED') and t.status = 'PUBLISHED'
              order by b.booking_id loop
      begin
        update bookings set status = 'CANCELLED', decided_at = now(), decision_reason = 'Account suspended'
         where booking_id = r.booking_id and status in ('PENDING', 'CONFIRMED');
        if found and r.status = 'CONFIRMED' then
          perform ujr_notify(r.driver_id, 'A confirmed passenger was removed from your trip from ' || r.origin || '. One seat is free again.');
        end if;
      exception when raise_exception then
        null;
      end;
    end loop;
  end if;
  insert into admin_actions (admin_id, student_id, action_type, reason, report_id)
  values (p_admin, p_student, p_type, v_reason, p_report)
  returning action_id into v_id;
  if p_report is not null then
    update reports set status = 'CLOSED', reviewed_by = p_admin,
           decision = left(p_type::text || ': ' || v_reason, 500), closed_at = now()
     where report_id = p_report;
  end if;
  perform ujr_notify(p_student,
    case when p_type = 'ACCOUNT_SUSPENSION' then 'Your account was suspended: ' else 'Your driving was suspended: ' end || v_reason);
  return v_id;
end $$;

-- Administrator lifts a suspension; the record is kept as restored.
create or replace function admin_restore(p_admin uuid, p_action uuid)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v_a admin_actions%rowtype;
begin
  perform ujr_assert_admin(p_admin);
  perform 1 from students
    where university_id = (select student_id from admin_actions where action_id = p_action)
    for no key update;
  select * into v_a from admin_actions where action_id = p_action for update;
  if v_a.action_id is null or not v_a.active then
    raise exception 'No active suspension with this id';
  end if;
  if v_a.action_type = 'ACCOUNT_SUSPENSION' then
    update students set account_status = 'ACTIVE' where university_id = v_a.student_id;
  else
    update drivers set approval_status = 'APPROVED' where university_id = v_a.student_id and approval_status = 'SUSPENDED';
  end if;
  update admin_actions set active = false, restored_by = p_admin, restored_at = now() where action_id = p_action;
  perform ujr_notify(v_a.student_id,
    case when v_a.action_type = 'ACCOUNT_SUSPENSION' then 'Your account was restored.' else 'Your driving was restored.' end);
  return true;
end $$;

drop function if exists search_trips(text, text, text, date);
drop function if exists search_trips(text, text, text, date, text, boolean);

-- Search for published trips by direction, campus, district and day.
create or replace function search_trips(p_student text, p_from text default null, p_to text default null, p_day date default null,
                                        p_campus text default null, p_to_campus boolean default null,
                                        p_district text default null)
returns table (
  trip_id uuid, origin text, destination text, meeting_point text, meeting_lat numeric, meeting_lng numeric,
  departure_time timestamptz, offered_seats integer, available_seats integer, total_cost numeric,
  estimated_share numeric, same_gender_only boolean, driver_name text, driver_gender gender,
  vehicle_model text, vehicle_color text, my_request_status booking_status,
  district_id text, district_km numeric, driver_rating numeric, driver_ratings integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_gender gender; v_from text := ujr_text(p_from); v_to text := ujr_text(p_to); v_campus text;
  v_district text; v_dlat numeric; v_dlng numeric;
begin
  perform ujr_assert_student(p_student);
  if ujr_text(p_campus) is not null then
    v_campus := ujr_campus_of(p_campus);
    if v_campus is null then
      raise exception 'Choose a University of Jeddah campus';
    end if;
  end if;
  if ujr_text(p_district) is not null then
    v_district := ujr_district_of(p_district);
    if v_district is null then
      raise exception 'Choose the district from the list';
    end if;
    select d.lat, d.lng into v_dlat, v_dlng from districts d where d.district_id = v_district;
  end if;
  select s.gender into v_gender from students s where s.university_id = p_student;
  return query
  select t.trip_id, t.origin, t.destination, t.meeting_point, t.meeting_lat, t.meeting_lng,
         t.departure_time, t.offered_seats, t.offered_seats - coalesce(c.n, 0),
         t.total_cost, round(t.total_cost / (coalesce(c.n, 0) + 1), 2), t.same_gender_only,
         ds.full_name, ds.gender, v.model, v.color, mine.status,
         t.district_id,
         case when v_district is not null then ujr_km(v_dlat, v_dlng, td.lat, td.lng) end,
         rt.average, rt.total
    from trips t
    join students ds on ds.university_id = t.driver_id
    join drivers d on d.university_id = t.driver_id
    join vehicles v on v.vehicle_id = t.vehicle_id
    join districts td on td.district_id = t.district_id
    left join lateral (select count(*)::integer as n from bookings b
                        where b.trip_id = t.trip_id and b.status = 'CONFIRMED') c on true
    left join lateral (select b.status from bookings b
                        where b.trip_id = t.trip_id and b.passenger_id = p_student
                          and b.status in ('PENDING', 'CONFIRMED')) mine on true
    left join lateral ujr_rating_of(t.driver_id) rt on true
   where t.status = 'PUBLISHED'
     and t.departure_time > now()
     and t.driver_id <> p_student
     and ds.account_status = 'ACTIVE'
     and d.approval_status = 'APPROVED'
     and (not t.same_gender_only or ds.gender = v_gender)
     and t.offered_seats - coalesce(c.n, 0) > 0
     and (v_from is null or t.origin ilike '%' || v_from || '%')
     and (v_to is null or t.destination ilike '%' || v_to || '%')
     and (v_campus is null or t.campus_id = v_campus)
     and (p_to_campus is null or t.to_campus = p_to_campus)
     and (v_district is null or ujr_km(v_dlat, v_dlng, td.lat, td.lng) <= 6)
     and (p_day is null or (t.departure_time at time zone 'Asia/Riyadh')::date = p_day)
   order by (t.departure_time at time zone 'Asia/Riyadh')::date,
            case when v_district is not null then ujr_km(v_dlat, v_dlng, td.lat, td.lng) else 0 end,
            t.departure_time, t.trip_id;
end $$;

drop function if exists my_bookings(text);

-- Bookings of the signed-in passenger with trip details.
create or replace function my_bookings(p_student text)
returns table (
  booking_id uuid, trip_id uuid, status booking_status, payment_status payment_status, pickup_point text,
  estimated_share numeric, max_share numeric, final_share numeric, boarded boolean, requested_at timestamptz,
  trip_status trip_status, origin text, destination text, meeting_point text, departure_time timestamptz,
  driver_name text, vehicle_model text, vehicle_color text, plate_number text,
  driver_id text, my_rating smallint, driver_rating numeric, driver_ratings integer, unread_messages integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_student);
  return query
  select b.booking_id, b.trip_id, b.status, b.payment_status, b.pickup_point,
         b.estimated_share, b.max_share, b.final_share, b.boarded, b.requested_at,
         t.status, t.origin, t.destination, t.meeting_point, t.departure_time,
         ds.full_name, v.model, v.color,
         case when b.status in ('CONFIRMED', 'COMPLETED') then v.plate_number end,
         t.driver_id,
         (select r.stars from ratings r where r.trip_id = b.trip_id and r.rater_id = p_student and r.rated_id = t.driver_id),
         rt.average, rt.total, ujr_unread_messages(p_student, b.trip_id)
    from bookings b
    join trips t on t.trip_id = b.trip_id
    join students ds on ds.university_id = t.driver_id
    join vehicles v on v.vehicle_id = t.vehicle_id
    left join lateral ujr_rating_of(t.driver_id) rt on true
   where b.passenger_id = p_student
   order by t.departure_time desc, b.requested_at desc;
end $$;

drop function if exists my_trips(text);

-- Trips of the signed-in driver with seat and payment counts.
create or replace function my_trips(p_driver text)
returns table (
  trip_id uuid, status trip_status, origin text, destination text, meeting_point text,
  departure_time timestamptz, offered_seats integer, confirmed_seats integer, pending_requests integer,
  available_seats integer, total_cost numeric, same_gender_only boolean,
  vehicle_model text, vehicle_color text, plate_number text, unread_messages integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_driver);
  return query
  select t.trip_id, t.status, t.origin, t.destination, t.meeting_point, t.departure_time, t.offered_seats,
         coalesce(c.confirmed, 0), coalesce(c.pending, 0), t.offered_seats - coalesce(c.confirmed, 0),
         t.total_cost, t.same_gender_only, v.model, v.color, v.plate_number,
         ujr_unread_messages(p_driver, t.trip_id)
    from trips t
    join vehicles v on v.vehicle_id = t.vehicle_id
    left join lateral (
      select (count(*) filter (where b.status in ('CONFIRMED', 'COMPLETED')))::integer as confirmed,
             (count(*) filter (where b.status = 'PENDING'))::integer as pending
        from bookings b where b.trip_id = t.trip_id) c on true
   where t.driver_id = p_driver
   order by t.departure_time desc, t.trip_id;
end $$;

drop function if exists trip_requests(text, uuid);

-- Requests and bookings of one trip, for its driver.
create or replace function trip_requests(p_driver text, p_trip uuid)
returns table (
  booking_id uuid, passenger_id text, passenger_name text, passenger_gender gender, status booking_status,
  pickup_point text, boarded boolean, estimated_share numeric, final_share numeric,
  payment_status payment_status, requested_at timestamptz,
  my_rating smallint, passenger_rating numeric, passenger_ratings integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_driver);
  if not exists (select 1 from trips t where t.trip_id = p_trip and t.driver_id = p_driver) then
    raise exception 'Trip not found for this driver';
  end if;
  return query
  select b.booking_id, b.passenger_id, s.full_name, s.gender, b.status, b.pickup_point, b.boarded,
         b.estimated_share, b.final_share, b.payment_status, b.requested_at,
         (select r.stars from ratings r where r.trip_id = p_trip and r.rater_id = p_driver and r.rated_id = b.passenger_id),
         rt.average, rt.total
    from bookings b
    join students s on s.university_id = b.passenger_id
    left join lateral ujr_rating_of(b.passenger_id) rt on true
   where b.trip_id = p_trip
   order by b.requested_at, b.booking_id;
end $$;

-- Chat messages of a trip, for its members.
create or replace function trip_messages(p_student text, p_trip uuid)
returns table (message_id uuid, sender_id text, sender_name text, body text, sent_at timestamptz, is_mine boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_student);
  if not ujr_is_trip_member(p_student, p_trip) then
    raise exception 'Only the driver and confirmed passengers can use this chat';
  end if;
  return query
  select m.message_id, m.sender_id, s.full_name, m.body, m.sent_at, m.sender_id = p_student
    from messages m
    join students s on s.university_id = m.sender_id
   where m.trip_id = p_trip
   order by m.sent_at, m.message_id;
end $$;

-- Journey plans of the signed-in passenger.
create or replace function my_journey_plans(p_student text)
returns table (
  plan_id uuid, outward_booking_id uuid, outward_origin text, outward_destination text,
  outward_departure timestamptz, outward_status booking_status,
  return_booking_id uuid, return_origin text, return_destination text,
  return_departure timestamptz, return_status booking_status, has_return boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_student);
  return query
  select p.plan_id, p.outward_booking_id, ot.origin, ot.destination, ot.departure_time, ob.status,
         p.return_booking_id, rt.origin, rt.destination, rt.departure_time, rb.status,
         p.return_booking_id is not null
    from journey_plans p
    join bookings ob on ob.booking_id = p.outward_booking_id
    join trips ot on ot.trip_id = ob.trip_id
    left join bookings rb on rb.booking_id = p.return_booking_id
    left join trips rt on rt.trip_id = rb.trip_id
   where p.passenger_id = p_student
   order by ot.departure_time, p.plan_id;
end $$;

drop function if exists ujr_campus_lat();
drop function if exists ujr_campus_lng();
drop function if exists ujr_is_campus(text);
drop function if exists ujr_travel_minutes(numeric, numeric);
drop function if exists set_commute(text, text, numeric, numeric, jsonb);

-- Finds a district by English or Arabic name or code.
create or replace function ujr_district_of(p_place text)
returns text language sql stable set search_path = public, pg_temp as $$
  select d.district_id from districts d
   where lower(d.name) = lower(btrim(p_place)) or d.name_ar = btrim(p_place) or d.district_id = upper(btrim(p_place))
   order by d.sort_order limit 1;
$$;

-- Allowed report reasons.
create or replace function ujr_report_reasons()
returns text[] language sql immutable set search_path = public, pg_temp as $$
  select array['Late or did not show up', 'Unsafe driving', 'Rude behaviour', 'Payment problem',
               'Trip or car details were wrong', 'Other'];
$$;

-- Average stars and number of ratings of a student.
create or replace function ujr_rating_of(p_student text)
returns table (average numeric, total integer)
language sql stable security definer set search_path = public, pg_temp as $$
  select round(avg(r.stars), 1), count(*)::integer from ratings r where r.rated_id = p_student;
$$;

-- Finds a campus by name or code.
create or replace function ujr_campus_of(p_place text)
returns text language sql stable set search_path = public, pg_temp as $$
  select c.campus_id from campuses c
   where lower(c.name) = lower(btrim(p_place)) or c.campus_id = upper(btrim(p_place));
$$;

-- Straight-line distance in km between two map points (haversine formula).
create or replace function ujr_km(p_lat1 numeric, p_lng1 numeric, p_lat2 numeric, p_lng2 numeric)
returns numeric language sql immutable set search_path = public, pg_temp as $$
  select round((2 * 6371 * asin(least(1, sqrt(
           power(sin(radians((p_lat2 - p_lat1)::double precision) / 2), 2)
         + cos(radians(p_lat1::double precision)) * cos(radians(p_lat2::double precision))
           * power(sin(radians((p_lng2 - p_lng1)::double precision) / 2), 2)))))::numeric, 2);
$$;

-- Estimated minutes from a point to a campus.
create or replace function ujr_travel_minutes(p_lat numeric, p_lng numeric, p_campus text)
returns integer language sql stable set search_path = public, pg_temp as $$
  select case when p_lat is null or p_lng is null then c.typical_minutes::integer
              else greatest(10, least(120, round(ujr_km(p_lat, p_lng, c.lat, c.lng) * 1.25 + 5)::integer))
         end
    from campuses c where c.campus_id = p_campus;
$$;

-- Suggestion score for how close the pickup is to home.
create or replace function ujr_place_score(p_km numeric, p_same_area boolean)
returns integer language sql immutable set search_path = public, pg_temp as $$
  select case when p_km is not null and p_km <= 1 then 50
              when p_km is not null and p_km <= 10 then round(50 * (10 - p_km) / 9)::integer
              when p_km is not null then null
              when p_same_area then 40
              else null
         end;
$$;

-- Suggestion score for how long before the first class the trip arrives.
create or replace function ujr_time_score(p_gap integer)
returns integer language sql immutable set search_path = public, pg_temp as $$
  select case when p_gap is null or p_gap < 0 or p_gap > 150 then null
              when p_gap < 10 then 30
              when p_gap <= 45 then 40
              else round(40 * (150 - p_gap) / 105.0)::integer
         end;
$$;

-- Suggestion score for the expected share.
create or replace function ujr_price_score(p_share numeric)
returns integer language sql immutable set search_path = public, pg_temp as $$
  select case when p_share is null then 0
              when p_share <= 10 then 10
              when p_share >= 40 then 0
              else round(10 * (40 - p_share) / 30)::integer
         end;
$$;

-- Saves My Commute: home district, campus and class times.
create or replace function set_commute(p_student text, p_home_area text, p_home_lat numeric default null,
                                       p_home_lng numeric default null, p_days jsonb default '[]'::jsonb,
                                       p_campus text default null)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_area text := ujr_text(p_home_area);
  v_campus text;
  v_district text;
  v_day jsonb;
  v_weekday integer;
  v_arrive time;
  v_leave time;
  v_seen integer[] := '{}';
begin
  perform ujr_assert_student(p_student);
  if v_area is null or length(v_area) not between 2 and 60 then
    raise exception 'Enter the district you live in (2 to 60 letters)';
  end if;
  v_district := ujr_district_of(v_area);
  if v_district is null then
    raise exception 'Choose your district from the list';
  end if;
  select name into v_area from districts where district_id = v_district;
  if (p_home_lat is null) <> (p_home_lng is null)
     or p_home_lat not between -90 and 90 or p_home_lng not between -180 and 180 then
    raise exception 'The home location is not valid';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array' then
    raise exception 'The class days are not valid';
  end if;
  if ujr_text(p_campus) is not null then
    v_campus := ujr_campus_of(p_campus);
    if v_campus is null then
      raise exception 'Choose your University of Jeddah campus';
    end if;
  else
    select campus_id into v_campus from commute_profiles where student_id = p_student;
    v_campus := coalesce(v_campus, 'ASFAN');
  end if;
  insert into commute_profiles (student_id, campus_id, district_id, home_area, home_lat, home_lng, updated_at)
  values (p_student, v_campus, v_district, v_area, round(p_home_lat, 6), round(p_home_lng, 6), now())
  on conflict (student_id) do update
    set campus_id = excluded.campus_id, district_id = excluded.district_id, home_area = excluded.home_area, home_lat = excluded.home_lat,
        home_lng = excluded.home_lng, updated_at = now();
  delete from class_days where student_id = p_student;
  for v_day in select * from jsonb_array_elements(p_days) loop
    begin
      v_weekday := (v_day ->> 'weekday')::integer;
      v_arrive := (v_day ->> 'arrive_by')::time;
      v_leave := (v_day ->> 'leave_at')::time;
    exception when others then
      raise exception 'The class days are not valid';
    end;
    if v_weekday is null or v_weekday not between 0 and 6 or v_arrive is null or v_leave is null then
      raise exception 'The class days are not valid';
    end if;
    if v_weekday = any (v_seen) then
      raise exception 'Each day can be added only once';
    end if;
    if v_leave - v_arrive < interval '30 minutes' then
      raise exception 'The last class must end at least 30 minutes after the first class starts';
    end if;
    v_seen := v_seen || v_weekday;
    insert into class_days (student_id, weekday, arrive_by, leave_at) values (p_student, v_weekday, v_arrive, v_leave);
  end loop;
  return p_student;
end $$;

drop function if exists suggest_trips(text, integer);

-- Suggested trips for a student, ranked by place, time and price scores, with the reasons.
create or replace function suggest_trips(p_student text, p_days integer default 7)
returns table (
  trip_id uuid, origin text, destination text, meeting_point text, meeting_lat numeric, meeting_lng numeric,
  departure_time timestamptz, offered_seats integer, available_seats integer, total_cost numeric,
  estimated_share numeric, same_gender_only boolean, driver_name text, driver_gender gender,
  vehicle_model text, vehicle_color text, my_request_status booking_status,
  leg text, trip_day date, class_time time, gap_minutes integer, pickup_km numeric,
  place_score integer, time_score integer, price_score integer, score integer,
  district_id text, district_km numeric, driver_rating numeric, driver_ratings integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_gender gender;
  v_area text;
  v_lat numeric;
  v_lng numeric;
  v_campus text;
  v_dlat numeric;
  v_dlng numeric;
  v_days integer := greatest(1, least(coalesce(p_days, 7), 14));
begin
  perform ujr_assert_student(p_student);
  select s.gender into v_gender from students s where s.university_id = p_student;
  select lower(p.home_area), p.home_lat, p.home_lng, p.campus_id, hd.lat, hd.lng
    into v_area, v_lat, v_lng, v_campus, v_dlat, v_dlng
    from commute_profiles p join districts hd on hd.district_id = p.district_id
   where p.student_id = p_student;
  if v_area is null then
    return;
  end if;
  return query
  with open_trips as (
    select t.trip_id as o_trip, t.origin as o_origin, t.destination as o_destination, t.meeting_point as o_meeting,
           t.meeting_lat as o_lat, t.meeting_lng as o_lng, t.departure_time as o_departure,
           t.offered_seats as o_offered, t.offered_seats - coalesce(c.n, 0) as o_free, t.total_cost as o_cost,
           round(t.total_cost / (coalesce(c.n, 0) + 1), 2) as o_share, t.same_gender_only as o_same,
           ds.full_name as o_driver, ds.gender as o_driver_gender, v.model as o_model, v.color as o_color,
           (t.departure_time at time zone 'Asia/Riyadh') as o_local,
           case when t.to_campus then 'GO' else 'BACK' end as o_leg,
           dp.home_area as o_driver_area, dp.home_lat as o_driver_lat, dp.home_lng as o_driver_lng,
           t.district_id as o_district, td.lat as o_dlat, td.lng as o_dlng, rt.average as o_rating, rt.total as o_ratings
      from trips t
      join districts td on td.district_id = t.district_id
      left join lateral ujr_rating_of(t.driver_id) rt on true
      join students ds on ds.university_id = t.driver_id
      join drivers d on d.university_id = t.driver_id
      join vehicles v on v.vehicle_id = t.vehicle_id
      left join commute_profiles dp on dp.student_id = t.driver_id
      left join lateral (select count(*)::integer as n from bookings b
                          where b.trip_id = t.trip_id and b.status = 'CONFIRMED') c on true
     where t.status = 'PUBLISHED'
       and t.departure_time > now()
       and t.departure_time < now() + make_interval(days => v_days)
       and t.driver_id <> p_student
       and t.campus_id = v_campus
       and ds.account_status = 'ACTIVE'
       and d.approval_status = 'APPROVED'
       and (not t.same_gender_only or ds.gender = v_gender)
       and t.offered_seats - coalesce(c.n, 0) > 0
       and not exists (select 1 from bookings b
                        where b.trip_id = t.trip_id and b.passenger_id = p_student
                          and b.status in ('PENDING', 'CONFIRMED'))
  ),
  fitted as (
    select o.*, cd.arrive_by as f_arrive, cd.leave_at as f_leave,
           case o.o_leg
             when 'GO' then floor(extract(epoch from (
                    (o.o_local::date + cd.arrive_by)
                    - (o.o_local + make_interval(mins => ujr_travel_minutes(coalesce(o.o_lat, o.o_dlat), coalesce(o.o_lng, o.o_dlng), v_campus)))
                  )) / 60)::integer
             when 'BACK' then floor(extract(epoch from (o.o_local - (o.o_local::date + cd.leave_at))) / 60)::integer
           end as f_gap,
           case
             when o.o_leg = 'GO' and v_lat is not null and o.o_lat is not null
               then ujr_km(v_lat, v_lng, o.o_lat, o.o_lng)
             when o.o_leg = 'BACK' and v_lat is not null and o.o_driver_lat is not null
                  and position(lower(o.o_driver_area) in lower(o.o_destination)) > 0
               then ujr_km(v_lat, v_lng, o.o_driver_lat, o.o_driver_lng)
           end as f_km,
           case o.o_leg
             when 'GO' then ujr_km(coalesce(v_lat, v_dlat), coalesce(v_lng, v_dlng), coalesce(o.o_lat, o.o_dlat), coalesce(o.o_lng, o.o_dlng))
             else ujr_km(coalesce(v_lat, v_dlat), coalesce(v_lng, v_dlng), o.o_dlat, o.o_dlng)
           end as f_dkm,
           case o.o_leg
             when 'GO' then position(v_area in lower(o.o_origin)) > 0 or position(v_area in lower(o.o_meeting)) > 0
             when 'BACK' then position(v_area in lower(o.o_destination)) > 0
             else false
           end as f_same_area
      from open_trips o
      join class_days cd on cd.student_id = p_student and cd.weekday = extract(dow from o.o_local)::integer
     where o.o_leg is not null
  ),
  scored as (
    select f.*,
           case when f.f_km is not null then ujr_place_score(f.f_km, false)
                when f.f_same_area then 40
                else least(40, ujr_place_score(f.f_dkm, false))
           end as s_place,
           ujr_time_score(f.f_gap) as s_time,
           ujr_price_score(f.o_share) as s_price
      from fitted f
  )
  select s.o_trip, s.o_origin, s.o_destination, s.o_meeting, s.o_lat, s.o_lng, s.o_departure, s.o_offered, s.o_free,
         s.o_cost, s.o_share, s.o_same, s.o_driver, s.o_driver_gender, s.o_model, s.o_color, null::booking_status,
         s.o_leg, s.o_local::date, case s.o_leg when 'GO' then s.f_arrive else s.f_leave end, s.f_gap, s.f_km,
         s.s_place, s.s_time, s.s_price, s.s_place + s.s_time + s.s_price,
         s.o_district, s.f_dkm, s.o_rating, s.o_ratings
    from scored s
   where s.s_place is not null and s.s_time is not null
   order by s.o_local::date, s.o_leg desc, s.s_place + s.s_time + s.s_price desc, s.o_departure, s.o_trip;
end $$;

drop policy if exists students_read on students;
create policy students_read on students for select to authenticated
  using (auth_user_id = (select auth.uid()) or (select is_admin()));

drop policy if exists admins_read on admins;
create policy admins_read on admins for select to authenticated
  using (auth_user_id = (select auth.uid()) or (select is_admin()));

drop policy if exists drivers_read on drivers;
create policy drivers_read on drivers for select to authenticated
  using (university_id = (select current_student_id()) or (select is_admin()));

drop policy if exists vehicles_read on vehicles;
create policy vehicles_read on vehicles for select to authenticated
  using (driver_id = (select current_student_id()) or (select is_admin()));

drop policy if exists trips_read on trips;
create policy trips_read on trips for select to authenticated
  using (driver_id = (select current_student_id()) or (select is_admin()) or is_trip_passenger(trip_id));

drop policy if exists bookings_read on bookings;
create policy bookings_read on bookings for select to authenticated
  using (passenger_id = (select current_student_id()) or (select is_admin()) or is_trip_driver(trip_id));

drop policy if exists journey_plans_read on journey_plans;
create policy journey_plans_read on journey_plans for select to authenticated
  using (passenger_id = (select current_student_id()) or (select is_admin()));

drop policy if exists messages_read on messages;
create policy messages_read on messages for select to authenticated
  using ((select is_admin()) or is_trip_member(trip_id));

drop policy if exists reports_read on reports;
create policy reports_read on reports for select to authenticated
  using (reporter_id = (select current_student_id()) or (select is_admin()));

drop policy if exists admin_actions_read on admin_actions;
create policy admin_actions_read on admin_actions for select to authenticated
  using (student_id = (select current_student_id()) or (select is_admin()));

drop policy if exists notifications_read on notifications;
create policy notifications_read on notifications for select to authenticated
  using (student_id = (select current_student_id()));

drop policy if exists commute_profiles_read on commute_profiles;
create policy commute_profiles_read on commute_profiles for select to authenticated
  using (student_id = (select current_student_id()) or (select is_admin()));

-- Suggested total cost of a trip from the road distance between the district and the campus.
create or replace function suggest_cost(p_district text, p_campus text)
returns table (road_km numeric, suggested_cost numeric)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_district text := ujr_district_of(p_district); v_campus text := ujr_campus_of(p_campus); v_km numeric;
begin
  if v_district is null then
    raise exception 'Choose the district from the list';
  end if;
  if v_campus is null then
    raise exception 'Choose a University of Jeddah campus';
  end if;
  select round(ujr_km(d.lat, d.lng, c.lat, c.lng) * 1.25, 1) into v_km
    from districts d, campuses c where d.district_id = v_district and c.campus_id = v_campus;
  return query select v_km, least(500, greatest(10, round(v_km * 0.75 / 5) * 5))::numeric;
end $$;

-- Rating of 1 to 5 stars after a completed trip, between the driver and the passengers.
create or replace function rate_student(p_rater text, p_trip uuid, p_rated text, p_stars integer, p_comment text default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id uuid; v_trip trips%rowtype;
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
begin
  perform ujr_assert_student(p_rater);
  perform ujr_require_active(p_rater);
  select * into v_trip from trips where trip_id = p_trip;
  if not found then
    raise exception 'Trip not found';
  end if;
  if v_trip.status <> 'COMPLETED' then
    raise exception 'You can rate after the trip is completed';
  end if;
  if p_rated is null or p_rated = p_rater then
    raise exception 'Choose the student to rate';
  end if;
  if p_rater = v_trip.driver_id then
    if not exists (select 1 from bookings b where b.trip_id = p_trip and b.passenger_id = p_rated and b.status = 'COMPLETED') then
      raise exception 'You can only rate passengers who were on this trip';
    end if;
  elsif p_rated = v_trip.driver_id then
    if not exists (select 1 from bookings b where b.trip_id = p_trip and b.passenger_id = p_rater and b.status = 'COMPLETED') then
      raise exception 'You can only rate a trip you took part in';
    end if;
  else
    raise exception 'Passengers rate the driver, and the driver rates the passengers';
  end if;
  if p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Choose 1 to 5 stars';
  end if;
  if length(v_comment) > 300 then
    raise exception 'The comment is too long (300 characters at most)';
  end if;
  begin
    insert into ratings (trip_id, rater_id, rated_id, stars, comment)
    values (p_trip, p_rater, p_rated, p_stars, v_comment)
    returning rating_id into v_id;
  exception when unique_violation then
    raise exception 'You have already rated this student for this trip';
  end;
  perform ujr_notify(p_rated, 'You received a new rating for the trip ' || v_trip.origin || ' → ' || v_trip.destination || '.');
  return v_id;
end $$;

drop function if exists pending_actions(text);

-- Reminders for the home screen: unpaid rides, payments to confirm and unread messages.
create or replace function pending_actions(p_student text)
returns table (unpaid_rides integer, unpaid_booking uuid, payments_to_collect integer, collect_trip uuid,
               unread_messages integer, chat_trip uuid, chat_origin text, chat_destination text, chat_closed boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_unread integer := 0; v_trip uuid; v_origin text; v_destination text; v_closed boolean;
begin
  perform ujr_assert_student(p_student);
  select coalesce(sum(u.n), 0)::integer into v_unread
    from (select ujr_unread_messages(p_student, t.trip_id) as n from trips t
           where t.created_at > now() - interval '60 days'
             and (t.driver_id = p_student
                  or exists (select 1 from bookings b where b.trip_id = t.trip_id and b.passenger_id = p_student
                                and b.status in ('CONFIRMED', 'COMPLETED')))) u;
  if v_unread > 0 then
    select t.trip_id, t.origin, t.destination, t.status in ('COMPLETED', 'CANCELLED')
      into v_trip, v_origin, v_destination, v_closed
      from messages m join trips t on t.trip_id = m.trip_id
     where m.sender_id <> p_student and t.created_at > now() - interval '60 days'
       and ujr_unread_messages(p_student, t.trip_id) > 0
     order by m.sent_at desc limit 1;
  end if;
  return query
  select (select count(*)::integer from bookings b join trips t on t.trip_id = b.trip_id
           where b.passenger_id = p_student and b.status = 'COMPLETED' and b.payment_status = 'UNPAID'
             and t.completed_at > now() - interval '7 days'),
         (select b.booking_id from bookings b join trips t on t.trip_id = b.trip_id
           where b.passenger_id = p_student and b.status = 'COMPLETED' and b.payment_status = 'UNPAID'
             and t.completed_at > now() - interval '7 days'
           order by t.completed_at desc, b.booking_id limit 1),
         (select count(*)::integer from bookings b join trips t on t.trip_id = b.trip_id
           where t.driver_id = p_student and b.status = 'COMPLETED' and b.payment_status <> 'CONFIRMED'
             and t.completed_at > now() - interval '7 days'),
         (select t.trip_id from bookings b join trips t on t.trip_id = b.trip_id
           where t.driver_id = p_student and b.status = 'COMPLETED' and b.payment_status <> 'CONFIRMED'
             and t.completed_at > now() - interval '7 days'
           order by t.completed_at desc, t.trip_id limit 1),
         v_unread, v_trip, v_origin, v_destination, v_closed;
end $$;

-- Rating summary shown on the profile.
create or replace function rating_summary(p_student text)
returns table (average numeric, total integer)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform ujr_assert_student(p_student);
  return query select r.average, r.total from ujr_rating_of(p_student) r;
end $$;

drop policy if exists campuses_read on campuses;
create policy campuses_read on campuses for select to authenticated using (true);

drop policy if exists districts_read on districts;
create policy districts_read on districts for select to authenticated using (true);

drop policy if exists ratings_read on ratings;
create policy ratings_read on ratings for select to authenticated
  using (rater_id = current_student_id() or is_admin());

drop policy if exists class_days_read on class_days;
create policy class_days_read on class_days for select to authenticated
  using (student_id = (select current_student_id()) or (select is_admin()));

do $$
declare
  f record;
  v_api text[] := array[
    'current_student_id', 'current_admin_id', 'is_admin', 'is_trip_driver', 'is_trip_passenger', 'is_trip_member',
    'register_student', 'update_profile', 'apply_to_drive', 'add_vehicle', 'publish_trip', 'cancel_trip',
    'request_seat', 'respond_to_request', 'cancel_booking', 'mark_boarded', 'start_trip', 'complete_trip',
    'mark_paid', 'confirm_payment', 'send_message', 'create_journey_plan', 'remove_journey_plan',
    'mark_notifications_read', 'report_student', 'search_trips', 'my_bookings', 'my_trips', 'trip_requests',
    'trip_messages', 'my_journey_plans', 'admin_review_driver', 'admin_review_vehicle', 'admin_start_review',
    'admin_close_report', 'admin_suspend', 'admin_restore', 'set_commute', 'suggest_trips',
    'suggest_cost', 'rate_student', 'rating_summary', 'pending_actions', 'mark_chat_read'];
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind = 'f'
              and (p.proname like 'ujr\_%' or p.proname = any (v_api)) loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to service_role', f.sig);
    if f.proname = any (v_api) then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';
