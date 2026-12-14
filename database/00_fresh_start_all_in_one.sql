-- UJ Ride database, all in one file (prototype, database version 8).
-- Removes old UJ Ride objects, then creates the types, tables, row level security, server functions,
-- fake test data and the private storage for driver documents. Run it in the Supabase SQL Editor.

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

-- MALE or FEMALE; used for same-gender trips.
create type gender as enum ('MALE', 'FEMALE');
-- ACTIVE or SUSPENDED student account.
create type account_status as enum ('ACTIVE', 'SUSPENDED');
-- Review state of a driver application or a car.
create type approval_status as enum ('PENDING', 'APPROVED', 'REJECTED', 'SUSPENDED');
-- Life of a trip: published, in progress, completed or cancelled.
create type trip_status as enum ('PUBLISHED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED');
-- Life of a seat request: pending, confirmed, rejected, cancelled, completed, ...
create type booking_status as enum ('PENDING', 'CONFIRMED', 'REJECTED', 'EXPIRED', 'CANCELLED', 'COMPLETED');
-- UNPAID -> PAID_DECLARED (passenger) -> CONFIRMED (driver).
create type payment_status as enum ('UNPAID', 'PAID_DECLARED', 'CONFIRMED');
-- Life of a report: new, in review, closed.
create type report_status as enum ('OPEN', 'UNDER_REVIEW', 'CLOSED');
-- Kind of suspension: driving only or the whole account.
create type action_type as enum ('ACCOUNT_SUSPENSION', 'DRIVING_SUSPENSION');

-- Every UJ student account (one row per student, linked to the sign-in account).
create table students (
  university_id    text primary key check (university_id ~ '^[0-9]{7}$'),
  auth_user_id     uuid unique references auth.users (id) on delete set null,
  national_id      text not null unique check (national_id ~ '^[12][0-9]{9}$'),
  full_name        text not null check (length(btrim(full_name)) between 3 and 80),
  university_email text not null unique check (university_email ~ '^[a-z0-9._%+-]+@([a-z0-9-]+\.)*uj\.edu\.sa$'),
  mobile_number    text not null unique check (mobile_number ~ '^05[0-9]{8}$'),
  gender           gender not null,
  account_status   account_status not null default 'ACTIVE',
  created_at       timestamptz not null default now()
);

-- Administrator accounts.
create table admins (
  admin_id     uuid primary key default gen_random_uuid(),
  auth_user_id uuid unique references auth.users (id) on delete set null,
  full_name    text not null check (length(btrim(full_name)) between 3 and 80),
  email        text not null unique check (email = lower(email) and email ~ '^[^@ ]+@[^@ ]+\.[^@ ]+$'),
  created_at   timestamptz not null default now()
);

-- Driver applications: licence number, expiry, document photos and the review decision.
create table drivers (
  university_id    text primary key references students (university_id) on delete cascade,
  licence_number   text not null unique check (licence_number ~ '^[0-9]{10}$'),
  licence_expiry   date not null,
  licence_document text check (length(licence_document) <= 300),
  approval_status  approval_status not null default 'PENDING',
  reviewed_by      uuid references admins (admin_id),
  reviewed_at      timestamptz,
  decision_reason  text check (length(decision_reason) <= 300),
  applied_at       timestamptz not null default now(),
  check (approval_status = 'PENDING' or (reviewed_by is not null and reviewed_at is not null)),
  check (approval_status <> 'REJECTED' or coalesce(length(btrim(decision_reason)), 0) >= 3)
);

-- Cars of drivers; each car is approved on its own.
create table vehicles (
  vehicle_id            uuid primary key default gen_random_uuid(),
  driver_id             text not null references drivers (university_id) on delete cascade,
  plate_number          text not null unique check (plate_number ~ '^[0-9]{1,4} [A-Z]{3}$'),
  model                 text not null check (length(btrim(model)) between 2 and 40),
  color                 text not null check (length(btrim(color)) between 2 and 30),
  seats                 integer not null check (seats between 2 and 8),
  registration_document text check (length(registration_document) <= 300),
  approval_status       approval_status not null default 'PENDING' check (approval_status <> 'SUSPENDED'),
  reviewed_by           uuid references admins (admin_id),
  reviewed_at           timestamptz,
  decision_reason       text check (length(decision_reason) <= 300),
  created_at            timestamptz not null default now(),
  unique (vehicle_id, driver_id),
  check (approval_status = 'PENDING' or (reviewed_by is not null and reviewed_at is not null)),
  check (approval_status <> 'REJECTED' or coalesce(length(btrim(decision_reason)), 0) >= 3)
);

-- Fixed list of UJ campuses with a map point and a typical travel time.
create table campuses (
  campus_id       text primary key check (campus_id ~ '^[A-Z]{3,12}$'),
  name            text not null unique check (length(btrim(name)) between 2 and 60),
  lat             numeric(9, 6) not null check (lat between -90 and 90),
  lng             numeric(9, 6) not null check (lng between -180 and 180),
  typical_minutes smallint not null check (typical_minutes between 10 and 120),
  sort_order      smallint not null unique
);

insert into campuses (campus_id, name, lat, lng, typical_minutes, sort_order) values
  ('ASFAN', 'UJ Main Campus (Asfan)', 21.905000, 39.260000, 45, 1),
  ('FAISALIYAH', 'UJ Al-Faisaliyah Campus', 21.578000, 39.182000, 25, 2),
  ('REHAB', 'UJ Al-Rehab Campus', 21.554600, 39.218500, 25, 3);

-- Fixed list of districts (English and Arabic names and a map point).
create table districts (
  district_id text primary key check (district_id ~ '^[A-Z][A-Z0-9_]{2,29}$'),
  name        text not null unique check (length(btrim(name)) between 2 and 60),
  name_ar     text not null unique check (length(btrim(name_ar)) between 2 and 60),
  lat         numeric(9, 6) not null check (lat between -90 and 90),
  lng         numeric(9, 6) not null check (lng between -180 and 180),
  sort_order  smallint not null unique
);

insert into districts (district_id, name, name_ar, lat, lng, sort_order) values
  ('OBHUR_AL_SHAMALIYAH', 'Obhur Al-Shamaliyah', 'أبحر الشمالية', 21.770000, 39.105000, 1),
  ('OBHUR_AL_JANUBIYAH', 'Obhur Al-Janubiyah', 'أبحر الجنوبية', 21.690000, 39.110000, 2),
  ('AL_HAMDANIYAH', 'Al-Hamdaniyah', 'الحمدانية', 21.755000, 39.200000, 3),
  ('AL_SALEHIYAH', 'Al-Salehiyah', 'الصالحية', 21.735000, 39.225000, 4),
  ('AL_FALAH', 'Al-Falah', 'الفلاح', 21.775000, 39.215000, 5),
  ('AL_RAYYAN', 'Al-Rayyan', 'الريان', 21.685000, 39.225000, 6),
  ('AL_KAWTHAR', 'Al-Kawthar', 'الكوثر', 21.705000, 39.215000, 7),
  ('AL_MURJAN', 'Al-Murjan', 'المرجان', 21.665000, 39.110000, 8),
  ('AL_BASATEEN', 'Al-Basateen', 'البساتين', 21.640000, 39.140000, 9),
  ('AL_MOHAMMADIYAH', 'Al-Mohammadiyah', 'المحمدية', 21.650000, 39.125000, 10),
  ('AL_SHATI', 'Al-Shati', 'الشاطئ', 21.590000, 39.110000, 11),
  ('AL_NAEEM', 'Al-Naeem', 'النعيم', 21.608000, 39.150000, 12),
  ('AL_NAHDAH', 'Al-Nahdah', 'النهضة', 21.620000, 39.130000, 13),
  ('AL_ZAHRA', 'Al-Zahra', 'الزهراء', 21.595000, 39.130000, 14),
  ('AL_SALAMAH', 'Al-Salamah', 'السلامة', 21.590000, 39.150000, 15),
  ('AL_RAWDAH', 'Al-Rawdah', 'الروضة', 21.556000, 39.160000, 16),
  ('AL_KHALIDIYAH', 'Al-Khalidiyah', 'الخالدية', 21.560000, 39.135000, 17),
  ('AL_ANDALUS', 'Al-Andalus', 'الأندلس', 21.545000, 39.145000, 18),
  ('AL_HAMRA', 'Al-Hamra', 'الحمراء', 21.525000, 39.155000, 19),
  ('AL_FAISALIYAH', 'Al-Faisaliyah', 'الفيصلية', 21.565000, 39.165000, 20),
  ('AL_BAWADI', 'Al-Bawadi', 'البوادي', 21.600000, 39.165000, 21),
  ('AL_RABWAH', 'Al-Rabwah', 'الربوة', 21.590000, 39.190000, 22),
  ('AL_NUZHA', 'Al-Nuzha', 'النزهة', 21.615000, 39.190000, 23),
  ('AL_SAFA', 'Al-Safa', 'الصفا', 21.585000, 39.210000, 24),
  ('AL_MARWAH', 'Al-Marwah', 'المروة', 21.625000, 39.205000, 25),
  ('AL_AZIZIYAH', 'Al-Aziziyah', 'العزيزية', 21.555000, 39.195000, 26),
  ('AL_REHAB', 'Al-Rehab', 'الرحاب', 21.555000, 39.210000, 27),
  ('MISHRIFAH', 'Mishrifah', 'مشرفة', 21.540000, 39.195000, 28),
  ('BANI_MALIK', 'Bani Malik', 'بني مالك', 21.530000, 39.215000, 29),
  ('AL_WOROUD', 'Al-Woroud', 'الورود', 21.525000, 39.200000, 30),
  ('AL_NASIM', 'Al-Nasim', 'النسيم', 21.515000, 39.230000, 31),
  ('AL_SHARAFIYAH', 'Al-Sharafiyah', 'الشرفية', 21.520000, 39.185000, 32),
  ('AL_RUWAIS', 'Al-Ruwais', 'الرويس', 21.510000, 39.165000, 33),
  ('AL_BAGHDADIYAH', 'Al-Baghdadiyah', 'البغدادية', 21.497000, 39.178000, 34),
  ('AL_BALAD', 'Al-Balad', 'البلد', 21.485000, 39.187000, 35),
  ('AL_KANDARAH', 'Al-Kandarah', 'الكندرة', 21.495000, 39.197000, 36),
  ('AL_HINDAWIYAH', 'Al-Hindawiyah', 'الهنداوية', 21.470000, 39.187000, 37),
  ('AL_SABEEL', 'Al-Sabeel', 'السبيل', 21.475000, 39.200000, 38),
  ('GHULAIL', 'Ghulail', 'غليل', 21.455000, 39.205000, 39),
  ('PETROMIN', 'Petromin', 'بترومين', 21.445000, 39.205000, 40),
  ('AL_THAGHR', 'Al-Thaghr', 'الثغر', 21.470000, 39.220000, 41),
  ('AL_JAMIAH', 'Al-Jamiah', 'الجامعة', 21.490000, 39.240000, 42),
  ('AL_SULAYMANIYAH', 'Al-Sulaymaniyah', 'السليمانية', 21.505000, 39.255000, 43),
  ('AL_FAIHA', 'Al-Faiha', 'الفيحاء', 21.505000, 39.215000, 44),
  ('AL_RAWABI', 'Al-Rawabi', 'الروابي', 21.468000, 39.240000, 45),
  ('AL_WAHAH', 'Al-Wahah', 'الواحة', 21.560000, 39.235000, 46),
  ('AL_SAMER', 'Al-Samer', 'السامر', 21.585000, 39.250000, 47),
  ('AL_MANAR', 'Al-Manar', 'المنار', 21.600000, 39.255000, 48),
  ('AL_AJWAD', 'Al-Ajwad', 'الأجواد', 21.565000, 39.285000, 49),
  ('BRIMAN', 'Briman', 'بريمان', 21.650000, 39.250000, 50),
  ('QUWAIZAH', 'Quwaizah', 'قويزة', 21.500000, 39.285000, 51),
  ('KILO_14', 'Kilo 14', 'كيلو 14', 21.440000, 39.290000, 52),
  ('AL_HARAZAT', 'Al-Harazat', 'الحرازات', 21.455000, 39.330000, 53),
  ('AL_SANABEL', 'Al-Sanabel', 'السنابل', 21.385000, 39.275000, 54),
  ('AL_AJAWEED', 'Al-Ajaweed', 'الأجاويد', 21.370000, 39.290000, 55),
  ('AL_KHUMRAH', 'Al-Khumrah', 'الخمرة', 21.360000, 39.225000, 56),
  ('DHAHBAN', 'Dhahban', 'ذهبان', 21.940000, 39.120000, 57),
  ('ASFAN', 'Asfan', 'عسفان', 21.925000, 39.365000, 58),
  ('THUWAL', 'Thuwal', 'ثول', 22.280000, 39.100000, 59),
  ('KHULAIS', 'Khulais', 'خليص', 22.150000, 39.320000, 60),
  ('RABIGH', 'Rabigh', 'رابغ', 22.800000, 39.035000, 61),
  ('BAHRAH', 'Bahrah', 'بحرة', 21.400000, 39.450000, 62),
  ('AL_JUMUM', 'Al-Jumum', 'الجموم', 21.615000, 39.700000, 63),
  ('MAKKAH', 'Makkah', 'مكة المكرمة', 21.420000, 39.825000, 64);

-- Published trips: driver, car, direction, district, campus, meeting point, time, seats, total cost.
create table trips (
  trip_id          uuid primary key default gen_random_uuid(),
  driver_id        text not null references drivers (university_id),
  vehicle_id       uuid not null,
  origin           text not null check (length(btrim(origin)) between 2 and 120),
  destination      text not null check (length(btrim(destination)) between 2 and 120),
  campus_id        text not null references campuses (campus_id),
  to_campus        boolean not null,
  district_id      text not null references districts (district_id),
  meeting_point    text not null check (length(btrim(meeting_point)) between 2 and 120),
  meeting_lat      numeric(9, 6) check (meeting_lat between -90 and 90),
  meeting_lng      numeric(9, 6) check (meeting_lng between -180 and 180),
  departure_time   timestamptz not null,
  offered_seats    integer not null check (offered_seats between 1 and 7),
  total_cost       numeric(8, 2) not null check (total_cost > 0 and total_cost <= 500),
  same_gender_only boolean not null default true,
  status           trip_status not null default 'PUBLISHED',
  created_at       timestamptz not null default now(),
  started_at       timestamptz,
  completed_at     timestamptz,
  cancelled_at     timestamptz,
  cancel_reason    text check (length(cancel_reason) <= 300),
  foreign key (vehicle_id, driver_id) references vehicles (vehicle_id, driver_id),
  check (lower(btrim(origin)) <> lower(btrim(destination))),
  check ((meeting_lat is null) = (meeting_lng is null)),
  check ((status in ('IN_PROGRESS', 'COMPLETED')) = (started_at is not null)),
  check ((status = 'COMPLETED') = (completed_at is not null)),
  check ((status = 'CANCELLED') = (cancelled_at is not null))
);

-- One row per seat request; holds the status, the estimated, maximum and final share and the payment state.
create table bookings (
  booking_id           uuid primary key default gen_random_uuid(),
  trip_id              uuid not null references trips (trip_id) on delete cascade,
  passenger_id         text not null references students (university_id),
  status               booking_status not null default 'PENDING',
  pickup_point         text check (length(pickup_point) <= 120),
  estimated_share      numeric(8, 2) not null check (estimated_share >= 0),
  max_share            numeric(8, 2) not null check (max_share >= estimated_share),
  final_share          numeric(8, 2) check (final_share >= 0 and final_share <= max_share),
  boarded              boolean not null default false,
  payment_status       payment_status not null default 'UNPAID',
  requested_at         timestamptz not null default now(),
  confirmed_at         timestamptz,
  decided_at           timestamptz,
  decision_reason      text check (length(decision_reason) <= 300),
  paid_declared_at     timestamptz,
  payment_confirmed_at timestamptz,
  unique (booking_id, passenger_id),
  check (payment_status = 'UNPAID' or status = 'COMPLETED'),
  check (status <> 'COMPLETED' or (boarded and final_share is not null)),
  check (status not in ('CONFIRMED', 'COMPLETED') or confirmed_at is not null),
  check (not boarded or status in ('CONFIRMED', 'COMPLETED')),
  check ((payment_status = 'UNPAID') = (paid_declared_at is null)),
  check ((payment_status = 'CONFIRMED') = (payment_confirmed_at is not null))
);

create unique index bookings_one_active_per_trip
  on bookings (trip_id, passenger_id)
  where status in ('PENDING', 'CONFIRMED', 'COMPLETED');

-- Links an outward booking to an optional return booking (way back).
create table journey_plans (
  plan_id            uuid primary key default gen_random_uuid(),
  passenger_id       text not null references students (university_id) on delete cascade,
  outward_booking_id uuid not null unique,
  return_booking_id  uuid unique,
  created_at         timestamptz not null default now(),
  foreign key (outward_booking_id, passenger_id) references bookings (booking_id, passenger_id) on delete cascade,
  foreign key (return_booking_id, passenger_id) references bookings (booking_id, passenger_id) on delete set null (return_booking_id),
  check (return_booking_id is null or return_booking_id <> outward_booking_id)
);

-- Trip chat messages.
create table messages (
  message_id uuid primary key default gen_random_uuid(),
  trip_id    uuid not null references trips (trip_id) on delete cascade,
  sender_id  text not null references students (university_id),
  body       text not null check (length(btrim(body)) between 1 and 1000),
  sent_at    timestamptz not null default now()
);

-- Reports between students, handled by administrators.
create table reports (
  report_id   uuid primary key default gen_random_uuid(),
  reporter_id text not null references students (university_id),
  reported_id text not null references students (university_id),
  trip_id     uuid not null references trips (trip_id),
  reason      text not null check (reason in ('Late or did not show up', 'Unsafe driving', 'Rude behaviour', 'Payment problem', 'Trip or car details were wrong', 'Other')),
  details     text check (length(details) <= 1000),
  status      report_status not null default 'OPEN',
  reviewed_by uuid references admins (admin_id),
  decision    text check (length(decision) <= 500),
  created_at  timestamptz not null default now(),
  closed_at   timestamptz,
  check (reporter_id <> reported_id),
  check (status = 'OPEN' or reviewed_by is not null),
  check ((status = 'CLOSED') = (closed_at is not null)),
  check (status <> 'CLOSED' or coalesce(length(btrim(decision)), 0) >= 3)
);

create unique index reports_one_open_per_trip
  on reports (reporter_id, reported_id, trip_id)
  where status <> 'CLOSED';

-- Suspensions and restorations, always with a reason, the administrator and the date.
create table admin_actions (
  action_id   uuid primary key default gen_random_uuid(),
  admin_id    uuid not null references admins (admin_id),
  student_id  text not null references students (university_id),
  action_type action_type not null,
  reason      text not null check (length(btrim(reason)) between 3 and 300),
  report_id   uuid references reports (report_id) on delete set null,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  restored_by uuid references admins (admin_id),
  restored_at timestamptz,
  check (active = (restored_at is null)),
  check (active = (restored_by is null))
);

create unique index admin_actions_one_active
  on admin_actions (student_id, action_type)
  where active;

-- Alerts shown to a student at every step of a request and a trip.
create table notifications (
  notification_id uuid primary key default gen_random_uuid(),
  student_id      text not null references students (university_id) on delete cascade,
  body            text not null check (length(btrim(body)) between 1 and 500),
  is_read         boolean not null default false,
  created_at      timestamptz not null default now()
);

-- My Commute: home district and campus of a student.
create table commute_profiles (
  student_id text primary key references students (university_id) on delete cascade,
  campus_id  text not null default 'ASFAN' references campuses (campus_id),
  district_id text not null references districts (district_id),
  home_area  text not null check (length(btrim(home_area)) between 2 and 60),
  home_lat   numeric(9, 6) check (home_lat between -90 and 90),
  home_lng   numeric(9, 6) check (home_lng between -180 and 180),
  updated_at timestamptz not null default now(),
  constraint commute_profiles_point_complete check ((home_lat is null) = (home_lng is null))
);

-- Class times per weekday, used for suggestions.
create table class_days (
  student_id text not null references commute_profiles (student_id) on delete cascade,
  weekday    smallint not null check (weekday between 0 and 6),
  arrive_by  time not null,
  leave_at   time not null,
  primary key (student_id, weekday),
  constraint class_days_long_enough check (leave_at - arrive_by >= interval '30 minutes')
);

-- Last time a student read each trip chat (for unread counts).
create table chat_reads (
  trip_id      uuid not null references trips (trip_id) on delete cascade,
  student_id   text not null references students (university_id),
  last_read_at timestamptz not null default now(),
  primary key (trip_id, student_id)
);

-- Star ratings between driver and passengers after a trip.
create table ratings (
  rating_id  uuid primary key default gen_random_uuid(),
  trip_id    uuid not null references trips (trip_id) on delete cascade,
  rater_id   text not null references students (university_id),
  rated_id   text not null references students (university_id),
  stars      smallint not null check (stars between 1 and 5),
  comment    text check (length(comment) <= 300),
  created_at timestamptz not null default now(),
  unique (trip_id, rater_id, rated_id),
  check (rater_id <> rated_id)
);

create index drivers_status_idx on drivers (approval_status);
create index drivers_reviewed_by_idx on drivers (reviewed_by);
create index vehicles_driver_idx on vehicles (driver_id);
create index vehicles_reviewed_by_idx on vehicles (reviewed_by);
create index trips_departure_idx on trips (status, departure_time);
create index trips_driver_idx on trips (driver_id, departure_time);
create index trips_vehicle_idx on trips (vehicle_id, driver_id);
create index trips_campus_idx on trips (campus_id, to_campus, departure_time);
create index commute_profiles_campus_idx on commute_profiles (campus_id);
create index trips_district_idx on trips (district_id);
create index commute_profiles_district_idx on commute_profiles (district_id);
create index ratings_rated_idx on ratings (rated_id);
create index ratings_rater_idx on ratings (rater_id);
create index chat_reads_student_idx on chat_reads (student_id);
create index bookings_trip_idx on bookings (trip_id, status);
create index bookings_passenger_idx on bookings (passenger_id, status);
create index journey_plans_passenger_idx on journey_plans (passenger_id);
create index journey_plans_outward_idx on journey_plans (outward_booking_id, passenger_id);
create index journey_plans_return_idx on journey_plans (return_booking_id, passenger_id);
create index messages_trip_idx on messages (trip_id, sent_at);
create index messages_sender_idx on messages (sender_id);
create index reports_status_idx on reports (status, created_at);
create index reports_reporter_idx on reports (reporter_id);
create index reports_reported_idx on reports (reported_id);
create index reports_trip_idx on reports (trip_id);
create index reports_reviewed_by_idx on reports (reviewed_by);
create index admin_actions_student_idx on admin_actions (student_id);
create index admin_actions_admin_idx on admin_actions (admin_id);
create index admin_actions_restored_by_idx on admin_actions (restored_by);
create index admin_actions_report_idx on admin_actions (report_id);
create index notifications_student_idx on notifications (student_id, is_read, created_at desc);

-- Read-only view of trips with free seats, used by search and the app screens.
create view trip_overview with (security_invoker = true) as
select
  t.trip_id,
  t.status,
  t.departure_time,
  t.origin,
  t.destination,
  t.meeting_point,
  t.same_gender_only,
  t.total_cost,
  t.offered_seats,
  t.offered_seats - coalesce(c.confirmed, 0) as available_seats,
  t.driver_id,
  s.full_name as driver_name,
  s.gender as driver_gender,
  v.model || ' (' || v.color || ')' as vehicle,
  v.plate_number,
  t.campus_id,
  t.to_campus
from trips t
join students s on s.university_id = t.driver_id
join vehicles v on v.vehicle_id = t.vehicle_id
left join (
  select trip_id, count(*)::integer as confirmed
  from bookings
  where status in ('CONFIRMED', 'COMPLETED')
  group by trip_id
) c on c.trip_id = t.trip_id;

-- Row level security: from here on, every table is closed by default and the policies
-- below decide which rows each signed-in user may read.
alter table students enable row level security;
alter table admins enable row level security;
alter table drivers enable row level security;
alter table vehicles enable row level security;
alter table trips enable row level security;
alter table bookings enable row level security;
alter table journey_plans enable row level security;
alter table messages enable row level security;
alter table reports enable row level security;
alter table admin_actions enable row level security;
alter table notifications enable row level security;
alter table commute_profiles enable row level security;
alter table class_days enable row level security;
alter table campuses enable row level security;
alter table districts enable row level security;
alter table ratings enable row level security;
alter table chat_reads enable row level security;

revoke all on students, admins, drivers, vehicles, trips, bookings, journey_plans, messages, reports,
  admin_actions, notifications, commute_profiles, class_days, campuses, districts, ratings, chat_reads, trip_overview from public, anon, authenticated;

grant select on students, admins, drivers, vehicles, trips, bookings, journey_plans, messages, reports,
  admin_actions, notifications, commute_profiles, class_days, campuses, districts, ratings, chat_reads, trip_overview to authenticated;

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

insert into admins (admin_id, full_name, email) values
  ('ad000000-0000-4000-8000-000000000001', 'Admin One (test)', 'admin1@ujride.test'),
  ('ad000000-0000-4000-8000-000000000002', 'Admin Two (test)', 'admin2@ujride.test');

insert into students (university_id, national_id, full_name, university_email, mobile_number, gender, account_status, created_at) values
  ('9900101', '1000001019', 'Abdullah Al-Ghamdi', 's9900101@test.uj.edu.sa', '0500000101', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900102', '1000001027', 'Mohammed Al-Zahrani', 's9900102@test.uj.edu.sa', '0500000102', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900103', '1000001035', 'Khalid Al-Harbi', 's9900103@test.uj.edu.sa', '0500000103', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900104', '1000001043', 'Faisal Al-Otaibi', 's9900104@test.uj.edu.sa', '0500000104', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900105', '1000001050', 'Omar Bakhsh', 's9900105@test.uj.edu.sa', '0500000105', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900106', '1000001068', 'Yousef Al-Shehri', 's9900106@test.uj.edu.sa', '0500000106', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900107', '1000001076', 'Turki Al-Qahtani', 's9900107@test.uj.edu.sa', '0500000107', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900108', '1000001084', 'Saud Al-Malki', 's9900108@test.uj.edu.sa', '0500000108', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900109', '1000001092', 'Hassan Al-Juhani', 's9900109@test.uj.edu.sa', '0500000109', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900110', '1000001100', 'Nawaf Al-Subaie', 's9900110@test.uj.edu.sa', '0500000110', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900111', '1000001118', 'Rayan Al-Amoudi', 's9900111@test.uj.edu.sa', '0500000111', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900112', '1000001126', 'Majed Al-Sulami', 's9900112@test.uj.edu.sa', '0500000112', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900113', '1000001134', 'Ziyad Al-Mutairi', 's9900113@test.uj.edu.sa', '0500000113', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900114', '1000001142', 'Bandar Al-Dosari', 's9900114@test.uj.edu.sa', '0500000114', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900115', '1000001159', 'Ammar Al-Jifri', 's9900115@test.uj.edu.sa', '0500000115', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900116', '1000001167', 'Hamad Al-Rashidi', 's9900116@test.uj.edu.sa', '0500000116', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900117', '1000001175', 'Sultan Al-Anazi', 's9900117@test.uj.edu.sa', '0500000117', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900118', '1000001183', 'Mazen Al-Hazmi', 's9900118@test.uj.edu.sa', '0500000118', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900119', '1000001191', 'Abdulaziz Al-Shammari', 's9900119@test.uj.edu.sa', '0500000119', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900120', '1000001209', 'Fahad Al-Sahli', 's9900120@test.uj.edu.sa', '0500000120', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900121', '1000001217', 'Waleed Al-Barqi', 's9900121@test.uj.edu.sa', '0500000121', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900122', '1000001225', 'Talal Al-Maliki', 's9900122@test.uj.edu.sa', '0500000122', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900123', '1000001233', 'Rakan Al-Sulaimani', 's9900123@test.uj.edu.sa', '0500000123', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900124', '1000001241', 'Osama Al-Harthi', 's9900124@test.uj.edu.sa', '0500000124', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900125', '1000001258', 'Ibrahim Al-Zubaidi', 's9900125@test.uj.edu.sa', '0500000125', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900126', '1000001266', 'Mansour Al-Qarni', 's9900126@test.uj.edu.sa', '0500000126', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900127', '1000001274', 'Badr Al-Ahmadi', 's9900127@test.uj.edu.sa', '0500000127', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900128', '1000001282', 'Khalil Al-Thaqafi', 's9900128@test.uj.edu.sa', '0500000128', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900129', '1000001290', 'Saleh Al-Hamdan', 's9900129@test.uj.edu.sa', '0500000129', 'MALE', 'ACTIVE', now() - interval '60 days'),
  ('9900130', '1000001308', 'Anas Al-Muwallad', 's9900130@test.uj.edu.sa', '0500000130', 'MALE', 'SUSPENDED', now() - interval '60 days'),
  ('9900201', '1000002017', 'Sara Al-Ghamdi', 's9900201@test.uj.edu.sa', '0500000201', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900202', '1000002025', 'Noura Al-Harbi', 's9900202@test.uj.edu.sa', '0500000202', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900203', '1000002033', 'Reem Al-Zahrani', 's9900203@test.uj.edu.sa', '0500000203', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900204', '1000002041', 'Lama Al-Otaibi', 's9900204@test.uj.edu.sa', '0500000204', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900205', '1000002058', 'Jood Al-Qahtani', 's9900205@test.uj.edu.sa', '0500000205', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900206', '1000002066', 'Haya Al-Shehri', 's9900206@test.uj.edu.sa', '0500000206', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900207', '1000002074', 'Raghad Al-Malki', 's9900207@test.uj.edu.sa', '0500000207', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900208', '1000002082', 'Shahad Al-Juhani', 's9900208@test.uj.edu.sa', '0500000208', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900209', '1000002090', 'Dana Al-Amoudi', 's9900209@test.uj.edu.sa', '0500000209', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900210', '1000002108', 'Maha Al-Sulami', 's9900210@test.uj.edu.sa', '0500000210', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900211', '1000002116', 'Rawan Al-Ghamdi', 's9900211@test.uj.edu.sa', '0500000211', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900212', '1000002124', 'Lina Al-Harbi', 's9900212@test.uj.edu.sa', '0500000212', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900213', '1000002132', 'Ghada Al-Shehri', 's9900213@test.uj.edu.sa', '0500000213', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900214', '1000002140', 'Asma Al-Zahrani', 's9900214@test.uj.edu.sa', '0500000214', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900215', '1000002157', 'Hind Al-Otaibi', 's9900215@test.uj.edu.sa', '0500000215', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900216', '1000002165', 'Nouf Al-Qahtani', 's9900216@test.uj.edu.sa', '0500000216', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900217', '1000002173', 'Afnan Al-Sulami', 's9900217@test.uj.edu.sa', '0500000217', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900218', '1000002181', 'Rahaf Al-Juhani', 's9900218@test.uj.edu.sa', '0500000218', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900219', '1000002199', 'Arwa Al-Malki', 's9900219@test.uj.edu.sa', '0500000219', 'FEMALE', 'ACTIVE', now() - interval '60 days'),
  ('9900220', '1000002207', 'Bayan Al-Amoudi', 's9900220@test.uj.edu.sa', '0500000220', 'FEMALE', 'ACTIVE', now() - interval '60 days');

insert into drivers (university_id, licence_number, licence_expiry, licence_document, approval_status, reviewed_by, reviewed_at, decision_reason, applied_at) values
  ('9900101', '9009900101', (current_date + interval '3 years')::date, 'licences/9900101.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900102', '9009900102', (current_date + interval '3 years')::date, 'licences/9900102.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900103', '9009900103', (current_date + interval '3 years')::date, 'licences/9900103.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900104', '9009900104', (current_date + interval '3 years')::date, 'licences/9900104.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900105', '9009900105', (current_date + interval '3 years')::date, 'licences/9900105.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900106', '9009900106', (current_date + interval '3 years')::date, 'licences/9900106.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900116', '9009900116', (current_date + interval '3 years')::date, 'licences/9900116.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900117', '9009900117', (current_date + interval '3 years')::date, 'licences/9900117.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900118', '9009900118', (current_date + interval '3 years')::date, 'licences/9900118.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900119', '9009900119', (current_date + interval '3 years')::date, 'licences/9900119.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900120', '9009900120', (current_date + interval '3 years')::date, 'licences/9900120.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900121', '9009900121', (current_date + interval '3 years')::date, 'licences/9900121.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900201', '9009900201', (current_date + interval '3 years')::date, 'licences/9900201.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900202', '9009900202', (current_date + interval '3 years')::date, 'licences/9900202.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900203', '9009900203', (current_date + interval '3 years')::date, 'licences/9900203.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900204', '9009900204', (current_date + interval '3 years')::date, 'licences/9900204.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900211', '9009900211', (current_date + interval '3 years')::date, 'licences/9900211.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900212', '9009900212', (current_date + interval '3 years')::date, 'licences/9900212.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900213', '9009900213', (current_date + interval '3 years')::date, 'licences/9900213.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900214', '9009900214', (current_date + interval '3 years')::date, 'licences/9900214.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('9900107', '9009900107', (current_date + interval '2 years')::date, 'licences/9900107.jpg', 'PENDING', null, null, null, now() - interval '1 day'),
  ('9900122', '9009900122', (current_date + interval '4 years')::date, 'licences/9900122.jpg', 'PENDING', null, null, null, now() - interval '5 hours'),
  ('9900205', '9009900205', (current_date + interval '1 year')::date, 'licences/9900205.jpg', 'REJECTED', 'ad000000-0000-4000-8000-000000000002', now() - interval '3 days', 'The licence photo is not clear', now() - interval '4 days');

insert into vehicles (vehicle_id, driver_id, plate_number, model, color, seats, registration_document, approval_status, reviewed_by, reviewed_at, decision_reason, created_at) values
  ('a0000000-0000-4000-8000-000000000001', '9900101', '4821 CFM', 'Toyota Camry', 'White', 5, 'registrations/9900101.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000002', '9900102', '7315 QWY', 'Hyundai Elantra', 'Silver', 5, 'registrations/9900102.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000003', '9900103', '2209 PIC', 'Nissan Sunny', 'Grey', 5, 'registrations/9900103.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000004', '9900104', '9154 MOF', 'Kia K5', 'Black', 5, 'registrations/9900104.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000005', '9900105', '6630 YQC', 'Toyota Corolla', 'White', 5, 'registrations/9900105.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000006', '9900106', '1187 WPM', 'GMC Yukon', 'Black', 7, 'registrations/9900106.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000007', '9900201', '3378 FOC', 'Hyundai Accent', 'Red', 5, 'registrations/9900201.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000008', '9900202', '5542 CQY', 'Honda Accord', 'Blue', 5, 'registrations/9900202.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000009', '9900203', '8016 IMW', 'Mazda 6', 'White', 5, 'registrations/9900203.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000010', '9900204', '4409 PFQ', 'Toyota Yaris', 'Silver', 5, 'registrations/9900204.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000011', '9900107', '2765 OYM', 'Chevrolet Malibu', 'Grey', 5, 'registrations/9900107.jpg', 'PENDING', null, null, null, now() - interval '1 day'),
  ('a0000000-0000-4000-8000-000000000012', '9900205', '1932 QCF', 'Kia Pegas', 'White', 5, 'registrations/9900205.jpg', 'REJECTED', 'ad000000-0000-4000-8000-000000000002', now() - interval '3 days', 'The licence photo is not clear', now() - interval '4 days'),
  ('a0000000-0000-4000-8000-000000000013', '9900116', '6127 FQM', 'Toyota Camry', 'Silver', 5, 'registrations/9900116.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000014', '9900117', '3984 YCW', 'Hyundai Staria', 'White', 7, 'registrations/9900117.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000015', '9900118', '5071 PMQ', 'Nissan Altima', 'Blue', 5, 'registrations/9900118.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000016', '9900119', '8243 CIF', 'Ford Taurus', 'Black', 5, 'registrations/9900119.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000017', '9900120', '1459 WOY', 'Kia Cerato', 'Red', 5, 'registrations/9900120.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000018', '9900121', '7702 QPC', 'Toyota Yaris', 'White', 5, 'registrations/9900121.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000019', '9900211', '2318 MFW', 'Hyundai Tucson', 'Grey', 5, 'registrations/9900211.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000020', '9900212', '9065 OQC', 'Mazda CX-5', 'White', 5, 'registrations/9900212.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000021', '9900213', '4630 YIP', 'Toyota Corolla', 'Beige', 5, 'registrations/9900213.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000022', '9900214', '6891 CWM', 'MG 5', 'Silver', 5, 'registrations/9900214.jpg', 'APPROVED', 'ad000000-0000-4000-8000-000000000001', now() - interval '20 days', null, now() - interval '21 days'),
  ('a0000000-0000-4000-8000-000000000023', '9900122', '3357 FPY', 'Honda Civic', 'Black', 5, 'registrations/9900122.jpg', 'PENDING', null, null, null, now() - interval '5 hours'),
  ('a0000000-0000-4000-8000-000000000024', '9900101', '9518 QMO', 'Toyota Land Cruiser', 'White', 7, 'registrations/9900101.jpg', 'PENDING', null, null, null, now() - interval '2 days');

insert into trips (trip_id, driver_id, vehicle_id, origin, destination, campus_id, to_campus, district_id, meeting_point, meeting_lat, meeting_lng,
                   departure_time, offered_seats, total_cost, same_gender_only, status,
                   started_at, completed_at, cancelled_at, cancel_reason, created_at)
select v.trip_id::uuid, v.driver_id, v.vehicle_id::uuid, v.origin, v.destination, v.campus_id, v.to_campus, v.district_id, v.meeting_point, v.lat, v.lng,
       d.dep, v.seats, v.cost, true, v.status::trip_status,
       case when v.status = 'COMPLETED' then d.dep + interval '5 minutes' end,
       case when v.status = 'COMPLETED' then d.dep + interval '50 minutes' end,
       case when v.status = 'CANCELLED' then least(now() - interval '6 hours', d.dep - interval '10 hours') end,
       case when v.status = 'CANCELLED' then 'Car problem' end,
       least(now() - interval '3 days', d.dep - interval '3 days')
from (values
  ('b0000000-0000-4000-8000-000000000001', '9900101', 'a0000000-0000-4000-8000-000000000001', 'Al-Rawdah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_RAWDAH', 'Al-Rawdah meeting point', 21.556000, 39.160000, interval '1 day 07:00', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000002', '9900102', 'a0000000-0000-4000-8000-000000000002', 'Al-Safa', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_SAFA', 'Al-Safa meeting point', 21.585000, 39.210000, interval '1 day 07:15', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000003', '9900103', 'a0000000-0000-4000-8000-000000000003', 'Al-Naeem', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_NAEEM', 'Al-Naeem meeting point', 21.608000, 39.150000, interval '1 day 07:30', 2, 50, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000004', '9900104', 'a0000000-0000-4000-8000-000000000004', 'Obhur Al-Janubiyah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'OBHUR_AL_JANUBIYAH', 'Obhur Al-Janubiyah meeting point', 21.690000, 39.110000, interval '1 day 07:00', 4, 60, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000005', '9900105', 'a0000000-0000-4000-8000-000000000005', 'Al-Salamah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_SALAMAH', 'Al-Salamah meeting point', 21.590000, 39.150000, interval '1 day 08:00', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000006', '9900103', 'a0000000-0000-4000-8000-000000000003', 'UJ Main Campus (Asfan)', 'Al-Naeem', 'ASFAN', false, 'AL_NAEEM', 'Campus main gate', 21.905000, 39.260000, interval '1 day 15:00', 3, 50, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000007', '9900201', 'a0000000-0000-4000-8000-000000000007', 'Al-Zahra', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_ZAHRA', 'Al-Zahra meeting point', 21.595000, 39.130000, interval '1 day 07:30', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000008', '9900202', 'a0000000-0000-4000-8000-000000000008', 'Al-Marwah', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_MARWAH', 'Al-Marwah meeting point', 21.625000, 39.205000, interval '1 day 08:00', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000009', '9900203', 'a0000000-0000-4000-8000-000000000009', 'Al-Basateen', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_BASATEEN', 'Al-Basateen meeting point', 21.640000, 39.140000, interval '1 day 07:15', 3, 50, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000010', '9900204', 'a0000000-0000-4000-8000-000000000010', 'Al-Rehab', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_REHAB', 'Al-Rehab meeting point', 21.555000, 39.210000, interval '1 day 07:45', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000011', '9900101', 'a0000000-0000-4000-8000-000000000001', 'UJ Main Campus (Asfan)', 'Al-Rawdah', 'ASFAN', false, 'AL_RAWDAH', 'Campus main gate', 21.905000, 39.260000, interval '1 day 14:00', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000012', '9900201', 'a0000000-0000-4000-8000-000000000007', 'UJ Al-Faisaliyah Campus', 'Al-Zahra', 'FAISALIYAH', false, 'AL_ZAHRA', 'Campus main gate', 21.578000, 39.182000, interval '1 day 14:30', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000013', '9900102', 'a0000000-0000-4000-8000-000000000002', 'Al-Safa', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_SAFA', 'Al-Safa meeting point', 21.585000, 39.210000, interval '-1 day 07:15', 3, 40, 'COMPLETED'),
  ('b0000000-0000-4000-8000-000000000014', '9900202', 'a0000000-0000-4000-8000-000000000008', 'Al-Marwah', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_MARWAH', 'Al-Marwah meeting point', 21.625000, 39.205000, interval '-1 day 08:00', 3, 40, 'COMPLETED'),
  ('b0000000-0000-4000-8000-000000000015', '9900104', 'a0000000-0000-4000-8000-000000000004', 'Obhur Al-Janubiyah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'OBHUR_AL_JANUBIYAH', 'Obhur Al-Janubiyah meeting point', 21.690000, 39.110000, interval '2 days 07:00', 4, 60, 'CANCELLED'),
  ('b0000000-0000-4000-8000-000000000016', '9900116', 'a0000000-0000-4000-8000-000000000013', 'Al-Faisaliyah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_FAISALIYAH', 'Al-Faisaliyah meeting point', 21.565000, 39.165000, interval '1 day 07:00', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000017', '9900117', 'a0000000-0000-4000-8000-000000000014', 'Al-Aziziyah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_AZIZIYAH', 'Al-Aziziyah meeting point', 21.555000, 39.195000, interval '1 day 07:15', 4, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000018', '9900118', 'a0000000-0000-4000-8000-000000000015', 'Al-Andalus', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_ANDALUS', 'Al-Andalus meeting point', 21.545000, 39.145000, interval '1 day 07:30', 3, 50, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000019', '9900119', 'a0000000-0000-4000-8000-000000000016', 'Al-Murjan', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_MURJAN', 'Al-Murjan meeting point', 21.665000, 39.110000, interval '1 day 06:45', 3, 55, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000020', '9900120', 'a0000000-0000-4000-8000-000000000017', 'Al-Shati', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_SHATI', 'Al-Shati meeting point', 21.590000, 39.110000, interval '1 day 07:45', 3, 50, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000021', '9900121', 'a0000000-0000-4000-8000-000000000018', 'Al-Hamra', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_HAMRA', 'Al-Hamra meeting point', 21.525000, 39.155000, interval '1 day 08:00', 2, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000022', '9900211', 'a0000000-0000-4000-8000-000000000019', 'Al-Nuzha', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_NUZHA', 'Al-Nuzha meeting point', 21.615000, 39.190000, interval '1 day 07:30', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000023', '9900212', 'a0000000-0000-4000-8000-000000000020', 'Al-Bawadi', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_BAWADI', 'Al-Bawadi meeting point', 21.600000, 39.165000, interval '1 day 07:15', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000024', '9900213', 'a0000000-0000-4000-8000-000000000021', 'Al-Rabwah', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_RABWAH', 'Al-Rabwah meeting point', 21.590000, 39.190000, interval '1 day 08:00', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000025', '9900214', 'a0000000-0000-4000-8000-000000000022', 'Al-Faiha', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_FAIHA', 'Al-Faiha meeting point', 21.505000, 39.215000, interval '1 day 07:45', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000026', '9900116', 'a0000000-0000-4000-8000-000000000013', 'UJ Main Campus (Asfan)', 'Al-Faisaliyah', 'ASFAN', false, 'AL_FAISALIYAH', 'Campus main gate', 21.905000, 39.260000, interval '1 day 14:00', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000027', '9900211', 'a0000000-0000-4000-8000-000000000019', 'UJ Al-Faisaliyah Campus', 'Al-Nuzha', 'FAISALIYAH', false, 'AL_NUZHA', 'Campus main gate', 21.578000, 39.182000, interval '1 day 15:00', 3, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000028', '9900117', 'a0000000-0000-4000-8000-000000000014', 'Al-Aziziyah', 'UJ Main Campus (Asfan)', 'ASFAN', true, 'AL_AZIZIYAH', 'Al-Aziziyah meeting point', 21.555000, 39.195000, interval '2 days 07:15', 4, 45, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000029', '9900202', 'a0000000-0000-4000-8000-000000000008', 'Al-Marwah', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_MARWAH', 'Al-Marwah meeting point', 21.625000, 39.205000, interval '2 days 08:00', 3, 40, 'PUBLISHED'),
  ('b0000000-0000-4000-8000-000000000030', '9900118', 'a0000000-0000-4000-8000-000000000015', 'Al-Andalus', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_ANDALUS', 'Al-Andalus meeting point', 21.545000, 39.145000, interval '-2 days 07:30', 3, 50, 'COMPLETED'),
  ('b0000000-0000-4000-8000-000000000031', '9900212', 'a0000000-0000-4000-8000-000000000020', 'Al-Bawadi', 'UJ Al-Faisaliyah Campus', 'FAISALIYAH', true, 'AL_BAWADI', 'Al-Bawadi meeting point', 21.600000, 39.165000, interval '-2 days 07:15', 3, 40, 'COMPLETED'),
  ('b0000000-0000-4000-8000-000000000032', '9900119', 'a0000000-0000-4000-8000-000000000016', 'Al-Murjan', 'UJ Al-Rehab Campus', 'REHAB', true, 'AL_MURJAN', 'Al-Murjan meeting point', 21.665000, 39.110000, interval '-1 day 06:45', 3, 55, 'CANCELLED')
) as v(trip_id, driver_id, vehicle_id, origin, destination, campus_id, to_campus, district_id, meeting_point, lat, lng, day_and_time, seats, cost, status)
cross join lateral (
  select (date_trunc('day', now() at time zone 'Asia/Riyadh') + v.day_and_time) at time zone 'Asia/Riyadh' as dep
) d;

insert into bookings (booking_id, trip_id, passenger_id, status, pickup_point, estimated_share, max_share, final_share,
                      boarded, payment_status, requested_at, confirmed_at, decided_at, decision_reason,
                      paid_declared_at, payment_confirmed_at)
select v.booking_id::uuid, t.trip_id, v.passenger_id, v.status::booking_status, t.meeting_point, v.est, v.max_share, v.final_share,
       v.boarded, v.payment::payment_status,
       t.created_at + v.after,
       case when v.status in ('CONFIRMED', 'COMPLETED') then t.created_at + v.after + interval '8 hours' end,
       case v.status
         when 'PENDING' then null
         when 'CANCELLED' then t.cancelled_at
         else t.created_at + v.after + interval '8 hours'
       end,
       case v.status
         when 'REJECTED' then 'Pickup point is far from my route'
         when 'CANCELLED' then 'Car problem'
       end,
       case when v.payment in ('PAID_DECLARED', 'CONFIRMED') then t.departure_time + interval '3 hours' end,
       case when v.payment = 'CONFIRMED' then t.departure_time + interval '5 hours' end
from (values
  ('c0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', '9900108', 'CONFIRMED', 45, 45, null::numeric, false, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000001', '9900109', 'PENDING', 22.5, 45, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000003', 'b0000000-0000-4000-8000-000000000002', '9900110', 'CONFIRMED', 40, 40, null, false, 'UNPAID', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000004', 'b0000000-0000-4000-8000-000000000002', '9900111', 'CONFIRMED', 20, 40, null, false, 'UNPAID', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000005', 'b0000000-0000-4000-8000-000000000003', '9900112', 'CONFIRMED', 50, 50, null, false, 'UNPAID', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000006', 'b0000000-0000-4000-8000-000000000003', '9900113', 'CONFIRMED', 25, 50, null, false, 'UNPAID', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000007', 'b0000000-0000-4000-8000-000000000007', '9900206', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000008', 'b0000000-0000-4000-8000-000000000007', '9900207', 'PENDING', 22.5, 45, null, false, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000009', 'b0000000-0000-4000-8000-000000000009', '9900208', 'CONFIRMED', 50, 50, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000010', 'b0000000-0000-4000-8000-000000000011', '9900108', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000011', 'b0000000-0000-4000-8000-000000000005', '9900114', 'REJECTED', 45, 45, null, false, 'UNPAID', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000012', 'b0000000-0000-4000-8000-000000000013', '9900110', 'COMPLETED', 40, 40, 20, true, 'CONFIRMED', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000013', 'b0000000-0000-4000-8000-000000000013', '9900115', 'COMPLETED', 20, 40, 20, true, 'PAID_DECLARED', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000014', 'b0000000-0000-4000-8000-000000000014', '9900209', 'COMPLETED', 40, 40, 20, true, 'CONFIRMED', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000015', 'b0000000-0000-4000-8000-000000000014', '9900210', 'COMPLETED', 20, 40, 20, true, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000016', 'b0000000-0000-4000-8000-000000000015', '9900113', 'CANCELLED', 60, 60, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000017', 'b0000000-0000-4000-8000-000000000016', '9900122', 'CONFIRMED', 40, 40, null, false, 'UNPAID', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000018', 'b0000000-0000-4000-8000-000000000016', '9900123', 'CONFIRMED', 20, 40, null, false, 'UNPAID', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000019', 'b0000000-0000-4000-8000-000000000016', '9900124', 'PENDING', 13.33, 40, null, false, 'UNPAID', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000020', 'b0000000-0000-4000-8000-000000000017', '9900125', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000021', 'b0000000-0000-4000-8000-000000000017', '9900126', 'CONFIRMED', 22.5, 45, null, false, 'UNPAID', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000022', 'b0000000-0000-4000-8000-000000000017', '9900127', 'CONFIRMED', 15, 45, null, false, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000023', 'b0000000-0000-4000-8000-000000000018', '9900128', 'CONFIRMED', 50, 50, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000024', 'b0000000-0000-4000-8000-000000000018', '9900129', 'PENDING', 25, 50, null, false, 'UNPAID', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000025', 'b0000000-0000-4000-8000-000000000019', '9900129', 'CONFIRMED', 55, 55, null, false, 'UNPAID', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000026', 'b0000000-0000-4000-8000-000000000020', '9900115', 'PENDING', 50, 50, null, false, 'UNPAID', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000027', 'b0000000-0000-4000-8000-000000000022', '9900215', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000028', 'b0000000-0000-4000-8000-000000000022', '9900216', 'CONFIRMED', 22.5, 45, null, false, 'UNPAID', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000029', 'b0000000-0000-4000-8000-000000000023', '9900217', 'CONFIRMED', 40, 40, null, false, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000030', 'b0000000-0000-4000-8000-000000000023', '9900218', 'PENDING', 20, 40, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000031', 'b0000000-0000-4000-8000-000000000024', '9900219', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000032', 'b0000000-0000-4000-8000-000000000025', '9900220', 'CONFIRMED', 40, 40, null, false, 'UNPAID', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000033', 'b0000000-0000-4000-8000-000000000025', '9900209', 'PENDING', 20, 40, null, false, 'UNPAID', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000034', 'b0000000-0000-4000-8000-000000000027', '9900215', 'CONFIRMED', 45, 45, null, false, 'UNPAID', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000035', 'b0000000-0000-4000-8000-000000000026', '9900122', 'CONFIRMED', 40, 40, null, false, 'UNPAID', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000036', 'b0000000-0000-4000-8000-000000000028', '9900126', 'PENDING', 45, 45, null, false, 'UNPAID', interval '5 hours'),
  ('c0000000-0000-4000-8000-000000000037', 'b0000000-0000-4000-8000-000000000029', '9900207', 'PENDING', 40, 40, null, false, 'UNPAID', interval '6 hours'),
  ('c0000000-0000-4000-8000-000000000038', 'b0000000-0000-4000-8000-000000000030', '9900124', 'COMPLETED', 50, 50, 25, true, 'CONFIRMED', interval '7 hours'),
  ('c0000000-0000-4000-8000-000000000039', 'b0000000-0000-4000-8000-000000000030', '9900127', 'COMPLETED', 25, 50, 25, true, 'PAID_DECLARED', interval '8 hours'),
  ('c0000000-0000-4000-8000-000000000040', 'b0000000-0000-4000-8000-000000000031', '9900217', 'COMPLETED', 40, 40, 20, true, 'CONFIRMED', interval '9 hours'),
  ('c0000000-0000-4000-8000-000000000041', 'b0000000-0000-4000-8000-000000000031', '9900218', 'COMPLETED', 20, 40, 20, true, 'UNPAID', interval '10 hours'),
  ('c0000000-0000-4000-8000-000000000042', 'b0000000-0000-4000-8000-000000000032', '9900130', 'CANCELLED', 55, 55, null, false, 'UNPAID', interval '4 hours'),
  ('c0000000-0000-4000-8000-000000000043', 'b0000000-0000-4000-8000-000000000021', '9900110', 'REJECTED', 40, 40, null, false, 'UNPAID', interval '5 hours')
) as v(booking_id, trip_id, passenger_id, status, est, max_share, final_share, boarded, payment, after)
join trips t on t.trip_id = v.trip_id::uuid
order by v.booking_id;

insert into journey_plans (passenger_id, outward_booking_id, return_booking_id) values
  ('9900108', 'c0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000010'),
  ('9900206', 'c0000000-0000-4000-8000-000000000007', null),
  ('9900122', 'c0000000-0000-4000-8000-000000000017', 'c0000000-0000-4000-8000-000000000035'),
  ('9900215', 'c0000000-0000-4000-8000-000000000027', 'c0000000-0000-4000-8000-000000000034'),
  ('9900125', 'c0000000-0000-4000-8000-000000000020', null);

insert into messages (trip_id, sender_id, body, sent_at) values
  ('b0000000-0000-4000-8000-000000000001', '9900101', 'I will be at the meeting point at 6:55.', now() - interval '2 hours'),
  ('b0000000-0000-4000-8000-000000000001', '9900108', 'Okay, see you there.', now() - interval '110 minutes'),
  ('b0000000-0000-4000-8000-000000000013', '9900115', 'I will pay my share by STC Pay after the trip.', (select departure_time from trips where trip_id = 'b0000000-0000-4000-8000-000000000013') - interval '1 hour'),
  ('b0000000-0000-4000-8000-000000000016', '9900116', 'Meeting at the petrol station on Prince Sultan Road.', now() - interval '3 hours'),
  ('b0000000-0000-4000-8000-000000000016', '9900122', 'Great, I will be there 5 minutes early.', now() - interval '170 minutes'),
  ('b0000000-0000-4000-8000-000000000016', '9900123', 'Same here, thanks.', now() - interval '160 minutes'),
  ('b0000000-0000-4000-8000-000000000022', '9900211', 'Please be on time, I have an 8 AM class.', now() - interval '4 hours'),
  ('b0000000-0000-4000-8000-000000000022', '9900215', 'Okay, see you tomorrow.', now() - interval '230 minutes'),
  ('b0000000-0000-4000-8000-000000000030', '9900127', 'I will send my share by bank transfer after the trip.', (select departure_time from trips where trip_id = 'b0000000-0000-4000-8000-000000000030') - interval '1 hour');

insert into reports (reporter_id, reported_id, trip_id, reason, details, status) values
  ('9900210', '9900202', 'b0000000-0000-4000-8000-000000000014', 'Late or did not show up', 'The driver arrived 20 minutes after the time in the app.', 'OPEN'),
  ('9900218', '9900212', 'b0000000-0000-4000-8000-000000000031', 'Other', 'The driver left two minutes after the departure time.', 'OPEN');

insert into reports (reporter_id, reported_id, trip_id, reason, details, status, reviewed_by) values
  ('9900124', '9900127', 'b0000000-0000-4000-8000-000000000030', 'Rude behaviour', 'The passenger was rude to the driver and the other passenger.', 'UNDER_REVIEW', 'ad000000-0000-4000-8000-000000000002');

insert into admin_actions (admin_id, student_id, action_type, reason, active, created_at, restored_by, restored_at) values
  ('ad000000-0000-4000-8000-000000000001', '9900115', 'ACCOUNT_SUSPENSION', 'Repeated no-shows (test record)', false, now() - interval '15 days', 'ad000000-0000-4000-8000-000000000001', now() - interval '10 days'),
  ('ad000000-0000-4000-8000-000000000002', '9900130', 'ACCOUNT_SUSPENSION', 'Did not show up three times (test record)', true, now() - interval '1 day', null, null);

insert into notifications (student_id, body, is_read) values
  ('9900108', 'Your seat from Al-Rawdah is confirmed. Meeting point: Al-Rawdah meeting point.', true),
  ('9900101', 'New seat request for your trip from Al-Rawdah.', false),
  ('9900102', 'A passenger says they paid SAR 20.00. Please confirm.', false),
  ('9900210', 'Trip completed. Your share is SAR 20.00. Pay the driver, then tap "I have paid".', false),
  ('9900205', 'Your driver application was rejected: The licence photo is not clear. You can apply again.', true),
  ('9900116', 'New seat request for your trip from Al-Faisaliyah.', false),
  ('9900122', 'Your seat from Al-Faisaliyah is confirmed. Meeting point: Al-Faisaliyah meeting point.', false),
  ('9900215', 'Your seat from Al-Nuzha is confirmed. Meeting point: Al-Nuzha meeting point.', false),
  ('9900118', 'A passenger says they paid SAR 25. Please confirm.', false),
  ('9900218', 'Trip completed. Your share is SAR 20. Pay the driver, then tap "I have paid".', false),
  ('9900110', 'Your seat request was not accepted: Pickup point is far from my route.', true),
  ('9900130', 'Your account was suspended: Did not show up three times (test record)', false);

insert into commute_profiles (student_id, campus_id, district_id, home_area, home_lat, home_lng, updated_at) values
  ('9900101', 'ASFAN', 'AL_RAWDAH', 'Al-Rawdah', 21.557200, 39.160000, now() - interval '30 days'),
  ('9900102', 'ASFAN', 'AL_SAFA', 'Al-Safa', 21.583800, 39.212400, now() - interval '30 days'),
  ('9900103', 'ASFAN', 'AL_NAEEM', 'Al-Naeem', 21.604400, 39.154800, now() - interval '30 days'),
  ('9900104', 'ASFAN', 'OBHUR_AL_JANUBIYAH', 'Obhur Al-Janubiyah', 21.694800, 39.106400, now() - interval '30 days'),
  ('9900105', 'ASFAN', 'AL_SALAMAH', 'Al-Salamah', 21.592400, 39.148800, now() - interval '30 days'),
  ('9900106', 'ASFAN', 'AL_ANDALUS', 'Al-Andalus', 21.545000, 39.146200, now() - interval '30 days'),
  ('9900107', 'ASFAN', 'AL_AZIZIYAH', 'Al-Aziziyah', 21.552600, 39.198600, now() - interval '30 days'),
  ('9900108', 'ASFAN', 'AL_RAWDAH', 'Al-Rawdah', 21.551200, 39.155200, now() - interval '30 days'),
  ('9900109', 'ASFAN', 'AL_RAWDAH', 'Al-Rawdah', 21.559600, 39.157600, now() - interval '30 days'),
  ('9900110', 'ASFAN', 'AL_SAFA', 'Al-Safa', 21.586200, 39.210000, now() - interval '30 days'),
  ('9900111', 'ASFAN', 'AL_SAFA', 'Al-Safa', 21.583800, 39.212400, now() - interval '30 days'),
  ('9900112', 'ASFAN', 'AL_NAEEM', 'Al-Naeem', 21.604400, 39.154800, now() - interval '30 days'),
  ('9900113', 'ASFAN', 'AL_NAEEM', 'Al-Naeem', 21.612800, 39.146400, now() - interval '30 days'),
  ('9900114', 'ASFAN', 'AL_SALAMAH', 'Al-Salamah', 21.592400, 39.148800, now() - interval '30 days'),
  ('9900115', 'ASFAN', 'AL_SAFA', 'Al-Safa', 21.585000, 39.211200, now() - interval '30 days'),
  ('9900116', 'ASFAN', 'AL_FAISALIYAH', 'Al-Faisaliyah', 21.562600, 39.168600, now() - interval '30 days'),
  ('9900117', 'ASFAN', 'AL_AZIZIYAH', 'Al-Aziziyah', 21.550200, 39.190200, now() - interval '30 days'),
  ('9900118', 'REHAB', 'AL_ANDALUS', 'Al-Andalus', 21.548600, 39.142600, now() - interval '30 days'),
  ('9900119', 'REHAB', 'AL_MURJAN', 'Al-Murjan', 21.666200, 39.110000, now() - interval '30 days'),
  ('9900120', 'REHAB', 'AL_SHATI', 'Al-Shati', 21.588800, 39.112400, now() - interval '30 days'),
  ('9900121', 'REHAB', 'AL_HAMRA', 'Al-Hamra', 21.521400, 39.159800, now() - interval '30 days'),
  ('9900122', 'ASFAN', 'AL_FAISALIYAH', 'Al-Faisaliyah', 21.569800, 39.161400, now() - interval '30 days'),
  ('9900123', 'ASFAN', 'AL_FAISALIYAH', 'Al-Faisaliyah', 21.567400, 39.163800, now() - interval '30 days'),
  ('9900124', 'ASFAN', 'AL_FAISALIYAH', 'Al-Faisaliyah', 21.565000, 39.166200, now() - interval '30 days'),
  ('9900125', 'ASFAN', 'AL_AZIZIYAH', 'Al-Aziziyah', 21.552600, 39.198600, now() - interval '30 days'),
  ('9900126', 'ASFAN', 'AL_AZIZIYAH', 'Al-Aziziyah', 21.550200, 39.190200, now() - interval '30 days'),
  ('9900127', 'ASFAN', 'AL_AZIZIYAH', 'Al-Aziziyah', 21.558600, 39.192600, now() - interval '30 days'),
  ('9900128', 'REHAB', 'AL_ANDALUS', 'Al-Andalus', 21.546200, 39.145000, now() - interval '30 days'),
  ('9900129', 'REHAB', 'AL_ANDALUS', 'Al-Andalus', 21.543800, 39.147400, now() - interval '30 days'),
  ('9900130', 'REHAB', 'AL_MURJAN', 'Al-Murjan', 21.661400, 39.114800, now() - interval '30 days'),
  ('9900201', 'FAISALIYAH', 'AL_ZAHRA', 'Al-Zahra', 21.593800, 39.132400, now() - interval '30 days'),
  ('9900202', 'FAISALIYAH', 'AL_MARWAH', 'Al-Marwah', 21.621400, 39.209800, now() - interval '30 days'),
  ('9900203', 'FAISALIYAH', 'AL_BASATEEN', 'Al-Basateen', 21.644800, 39.136400, now() - interval '30 days'),
  ('9900204', 'FAISALIYAH', 'AL_REHAB', 'Al-Rehab', 21.557400, 39.208800, now() - interval '30 days'),
  ('9900205', 'FAISALIYAH', 'AL_BASATEEN', 'Al-Basateen', 21.640000, 39.141200, now() - interval '30 days'),
  ('9900206', 'FAISALIYAH', 'AL_ZAHRA', 'Al-Zahra', 21.592600, 39.133600, now() - interval '30 days'),
  ('9900207', 'FAISALIYAH', 'AL_ZAHRA', 'Al-Zahra', 21.590200, 39.125200, now() - interval '30 days'),
  ('9900208', 'FAISALIYAH', 'AL_BASATEEN', 'Al-Basateen', 21.643600, 39.137600, now() - interval '30 days'),
  ('9900209', 'FAISALIYAH', 'AL_MARWAH', 'Al-Marwah', 21.626200, 39.205000, now() - interval '30 days'),
  ('9900210', 'FAISALIYAH', 'AL_MARWAH', 'Al-Marwah', 21.623800, 39.207400, now() - interval '30 days'),
  ('9900211', 'FAISALIYAH', 'AL_NUZHA', 'Al-Nuzha', 21.611400, 39.194800, now() - interval '30 days'),
  ('9900212', 'FAISALIYAH', 'AL_BAWADI', 'Al-Bawadi', 21.604800, 39.161400, now() - interval '30 days'),
  ('9900213', 'FAISALIYAH', 'AL_RABWAH', 'Al-Rabwah', 21.592400, 39.188800, now() - interval '30 days'),
  ('9900214', 'FAISALIYAH', 'AL_FAIHA', 'Al-Faiha', 21.505000, 39.216200, now() - interval '30 days'),
  ('9900215', 'FAISALIYAH', 'AL_NUZHA', 'Al-Nuzha', 21.612600, 39.193600, now() - interval '30 days'),
  ('9900216', 'FAISALIYAH', 'AL_NUZHA', 'Al-Nuzha', 21.610200, 39.185200, now() - interval '30 days'),
  ('9900217', 'FAISALIYAH', 'AL_BAWADI', 'Al-Bawadi', 21.603600, 39.162600, now() - interval '30 days'),
  ('9900218', 'FAISALIYAH', 'AL_BAWADI', 'Al-Bawadi', 21.601200, 39.165000, now() - interval '30 days'),
  ('9900219', 'FAISALIYAH', 'AL_RABWAH', 'Al-Rabwah', 21.588800, 39.192400, now() - interval '30 days'),
  ('9900220', 'FAISALIYAH', 'AL_FAIHA', 'Al-Faiha', 21.501400, 39.219800, now() - interval '30 days');

insert into class_days (student_id, weekday, arrive_by, leave_at) values
  ('9900101', 0, '09:00', '14:00'),
  ('9900101', 1, '08:00', '13:00'),
  ('9900101', 2, '08:30', '14:30'),
  ('9900101', 3, '10:00', '15:00'),
  ('9900101', 4, '08:30', '13:30'),
  ('9900102', 0, '08:00', '13:00'),
  ('9900102', 1, '08:30', '14:30'),
  ('9900102', 2, '10:00', '15:00'),
  ('9900102', 3, '08:30', '13:30'),
  ('9900102', 4, '09:00', '14:00'),
  ('9900103', 0, '08:30', '14:30'),
  ('9900103', 1, '10:00', '15:00'),
  ('9900103', 2, '08:30', '13:30'),
  ('9900103', 3, '09:00', '14:00'),
  ('9900103', 4, '08:00', '13:00'),
  ('9900104', 0, '10:00', '15:00'),
  ('9900104', 1, '08:30', '13:30'),
  ('9900104', 2, '09:00', '14:00'),
  ('9900104', 3, '08:00', '13:00'),
  ('9900104', 4, '08:30', '14:30'),
  ('9900105', 0, '08:30', '13:30'),
  ('9900105', 1, '09:00', '14:00'),
  ('9900105', 2, '08:00', '13:00'),
  ('9900105', 3, '08:30', '14:30'),
  ('9900105', 4, '10:00', '15:00'),
  ('9900106', 0, '09:00', '14:00'),
  ('9900106', 1, '08:00', '13:00'),
  ('9900106', 2, '08:30', '14:30'),
  ('9900106', 3, '10:00', '15:00'),
  ('9900106', 4, '08:30', '13:30'),
  ('9900107', 0, '08:00', '13:00'),
  ('9900107', 1, '08:30', '14:30'),
  ('9900107', 2, '10:00', '15:00'),
  ('9900107', 3, '08:30', '13:30'),
  ('9900107', 4, '09:00', '14:00'),
  ('9900108', 0, '08:30', '14:30'),
  ('9900108', 1, '10:00', '15:00'),
  ('9900108', 2, '08:30', '13:30'),
  ('9900108', 3, '09:00', '14:00'),
  ('9900108', 4, '08:00', '13:00'),
  ('9900109', 0, '10:00', '15:00'),
  ('9900109', 1, '08:30', '13:30'),
  ('9900109', 2, '09:00', '14:00'),
  ('9900109', 3, '08:00', '13:00'),
  ('9900109', 4, '08:30', '14:30'),
  ('9900110', 0, '08:30', '13:30'),
  ('9900110', 1, '09:00', '14:00'),
  ('9900110', 2, '08:00', '13:00'),
  ('9900110', 3, '08:30', '14:30'),
  ('9900110', 4, '10:00', '15:00'),
  ('9900111', 0, '09:00', '14:00'),
  ('9900111', 1, '08:00', '13:00'),
  ('9900111', 2, '08:30', '14:30'),
  ('9900111', 3, '10:00', '15:00'),
  ('9900111', 4, '08:30', '13:30'),
  ('9900112', 0, '08:00', '13:00'),
  ('9900112', 1, '08:30', '14:30'),
  ('9900112', 2, '10:00', '15:00'),
  ('9900112', 3, '08:30', '13:30'),
  ('9900112', 4, '09:00', '14:00'),
  ('9900113', 0, '08:30', '14:30'),
  ('9900113', 1, '10:00', '15:00'),
  ('9900113', 2, '08:30', '13:30'),
  ('9900113', 3, '09:00', '14:00'),
  ('9900113', 4, '08:00', '13:00'),
  ('9900114', 0, '10:00', '15:00'),
  ('9900114', 1, '08:30', '13:30'),
  ('9900114', 2, '09:00', '14:00'),
  ('9900114', 3, '08:00', '13:00'),
  ('9900114', 4, '08:30', '14:30'),
  ('9900115', 0, '08:30', '13:30'),
  ('9900115', 1, '09:00', '14:00'),
  ('9900115', 2, '08:00', '13:00'),
  ('9900115', 3, '08:30', '14:30'),
  ('9900115', 4, '10:00', '15:00'),
  ('9900116', 0, '09:00', '14:00'),
  ('9900116', 1, '08:00', '13:00'),
  ('9900116', 2, '08:30', '14:30'),
  ('9900116', 3, '10:00', '15:00'),
  ('9900116', 4, '08:30', '13:30'),
  ('9900117', 0, '08:00', '13:00'),
  ('9900117', 1, '08:30', '14:30'),
  ('9900117', 2, '10:00', '15:00'),
  ('9900117', 3, '08:30', '13:30'),
  ('9900117', 4, '09:00', '14:00'),
  ('9900118', 0, '08:30', '14:30'),
  ('9900118', 1, '10:00', '15:00'),
  ('9900118', 2, '08:30', '13:30'),
  ('9900118', 3, '09:00', '14:00'),
  ('9900118', 4, '08:00', '13:00'),
  ('9900119', 0, '10:00', '15:00'),
  ('9900119', 1, '08:30', '13:30'),
  ('9900119', 2, '09:00', '14:00'),
  ('9900119', 3, '08:00', '13:00'),
  ('9900119', 4, '08:30', '14:30'),
  ('9900120', 0, '08:30', '13:30'),
  ('9900120', 1, '09:00', '14:00'),
  ('9900120', 2, '08:00', '13:00'),
  ('9900120', 3, '08:30', '14:30'),
  ('9900120', 4, '10:00', '15:00'),
  ('9900121', 0, '09:00', '14:00'),
  ('9900121', 1, '08:00', '13:00'),
  ('9900121', 2, '08:30', '14:30'),
  ('9900121', 3, '10:00', '15:00'),
  ('9900121', 4, '08:30', '13:30'),
  ('9900122', 0, '08:00', '13:00'),
  ('9900122', 1, '08:30', '14:30'),
  ('9900122', 2, '10:00', '15:00'),
  ('9900122', 3, '08:30', '13:30'),
  ('9900122', 4, '09:00', '14:00'),
  ('9900123', 0, '08:30', '14:30'),
  ('9900123', 1, '10:00', '15:00'),
  ('9900123', 2, '08:30', '13:30'),
  ('9900123', 3, '09:00', '14:00'),
  ('9900123', 4, '08:00', '13:00'),
  ('9900124', 0, '10:00', '15:00'),
  ('9900124', 1, '08:30', '13:30'),
  ('9900124', 2, '09:00', '14:00'),
  ('9900124', 3, '08:00', '13:00'),
  ('9900124', 4, '08:30', '14:30'),
  ('9900125', 0, '08:30', '13:30'),
  ('9900125', 1, '09:00', '14:00'),
  ('9900125', 2, '08:00', '13:00'),
  ('9900125', 3, '08:30', '14:30'),
  ('9900125', 4, '10:00', '15:00'),
  ('9900126', 0, '09:00', '14:00'),
  ('9900126', 1, '08:00', '13:00'),
  ('9900126', 2, '08:30', '14:30'),
  ('9900126', 3, '10:00', '15:00'),
  ('9900126', 4, '08:30', '13:30'),
  ('9900127', 0, '08:00', '13:00'),
  ('9900127', 1, '08:30', '14:30'),
  ('9900127', 2, '10:00', '15:00'),
  ('9900127', 3, '08:30', '13:30'),
  ('9900127', 4, '09:00', '14:00'),
  ('9900128', 0, '08:30', '14:30'),
  ('9900128', 1, '10:00', '15:00'),
  ('9900128', 2, '08:30', '13:30'),
  ('9900128', 3, '09:00', '14:00'),
  ('9900128', 4, '08:00', '13:00'),
  ('9900129', 0, '10:00', '15:00'),
  ('9900129', 1, '08:30', '13:30'),
  ('9900129', 2, '09:00', '14:00'),
  ('9900129', 3, '08:00', '13:00'),
  ('9900129', 4, '08:30', '14:30'),
  ('9900130', 0, '08:30', '13:30'),
  ('9900130', 1, '09:00', '14:00'),
  ('9900130', 2, '08:00', '13:00'),
  ('9900130', 3, '08:30', '14:30'),
  ('9900130', 4, '10:00', '15:00'),
  ('9900201', 0, '09:00', '14:00'),
  ('9900201', 1, '08:00', '13:00'),
  ('9900201', 2, '08:30', '14:30'),
  ('9900201', 3, '10:00', '15:00'),
  ('9900201', 4, '08:30', '13:30'),
  ('9900202', 0, '08:00', '13:00'),
  ('9900202', 1, '08:30', '14:30'),
  ('9900202', 2, '10:00', '15:00'),
  ('9900202', 3, '08:30', '13:30'),
  ('9900202', 4, '09:00', '14:00'),
  ('9900203', 0, '08:30', '14:30'),
  ('9900203', 1, '10:00', '15:00'),
  ('9900203', 2, '08:30', '13:30'),
  ('9900203', 3, '09:00', '14:00'),
  ('9900203', 4, '08:00', '13:00'),
  ('9900204', 0, '10:00', '15:00'),
  ('9900204', 1, '08:30', '13:30'),
  ('9900204', 2, '09:00', '14:00'),
  ('9900204', 3, '08:00', '13:00'),
  ('9900204', 4, '08:30', '14:30'),
  ('9900205', 0, '08:30', '13:30'),
  ('9900205', 1, '09:00', '14:00'),
  ('9900205', 2, '08:00', '13:00'),
  ('9900205', 3, '08:30', '14:30'),
  ('9900205', 4, '10:00', '15:00'),
  ('9900206', 0, '09:00', '14:00'),
  ('9900206', 1, '08:00', '13:00'),
  ('9900206', 2, '08:30', '14:30'),
  ('9900206', 3, '10:00', '15:00'),
  ('9900206', 4, '08:30', '13:30'),
  ('9900207', 0, '08:00', '13:00'),
  ('9900207', 1, '08:30', '14:30'),
  ('9900207', 2, '10:00', '15:00'),
  ('9900207', 3, '08:30', '13:30'),
  ('9900207', 4, '09:00', '14:00'),
  ('9900208', 0, '08:30', '14:30'),
  ('9900208', 1, '10:00', '15:00'),
  ('9900208', 2, '08:30', '13:30'),
  ('9900208', 3, '09:00', '14:00'),
  ('9900208', 4, '08:00', '13:00'),
  ('9900209', 0, '10:00', '15:00'),
  ('9900209', 1, '08:30', '13:30'),
  ('9900209', 2, '09:00', '14:00'),
  ('9900209', 3, '08:00', '13:00'),
  ('9900209', 4, '08:30', '14:30'),
  ('9900210', 0, '08:30', '13:30'),
  ('9900210', 1, '09:00', '14:00'),
  ('9900210', 2, '08:00', '13:00'),
  ('9900210', 3, '08:30', '14:30'),
  ('9900210', 4, '10:00', '15:00'),
  ('9900211', 0, '09:00', '14:00'),
  ('9900211', 1, '08:00', '13:00'),
  ('9900211', 2, '08:30', '14:30'),
  ('9900211', 3, '10:00', '15:00'),
  ('9900211', 4, '08:30', '13:30'),
  ('9900212', 0, '08:00', '13:00'),
  ('9900212', 1, '08:30', '14:30'),
  ('9900212', 2, '10:00', '15:00'),
  ('9900212', 3, '08:30', '13:30'),
  ('9900212', 4, '09:00', '14:00'),
  ('9900213', 0, '08:30', '14:30'),
  ('9900213', 1, '10:00', '15:00'),
  ('9900213', 2, '08:30', '13:30'),
  ('9900213', 3, '09:00', '14:00'),
  ('9900213', 4, '08:00', '13:00'),
  ('9900214', 0, '10:00', '15:00'),
  ('9900214', 1, '08:30', '13:30'),
  ('9900214', 2, '09:00', '14:00'),
  ('9900214', 3, '08:00', '13:00'),
  ('9900214', 4, '08:30', '14:30'),
  ('9900215', 0, '08:30', '13:30'),
  ('9900215', 1, '09:00', '14:00'),
  ('9900215', 2, '08:00', '13:00'),
  ('9900215', 3, '08:30', '14:30'),
  ('9900215', 4, '10:00', '15:00'),
  ('9900216', 0, '09:00', '14:00'),
  ('9900216', 1, '08:00', '13:00'),
  ('9900216', 2, '08:30', '14:30'),
  ('9900216', 3, '10:00', '15:00'),
  ('9900216', 4, '08:30', '13:30'),
  ('9900217', 0, '08:00', '13:00'),
  ('9900217', 1, '08:30', '14:30'),
  ('9900217', 2, '10:00', '15:00'),
  ('9900217', 3, '08:30', '13:30'),
  ('9900217', 4, '09:00', '14:00'),
  ('9900218', 0, '08:30', '14:30'),
  ('9900218', 1, '10:00', '15:00'),
  ('9900218', 2, '08:30', '13:30'),
  ('9900218', 3, '09:00', '14:00'),
  ('9900218', 4, '08:00', '13:00'),
  ('9900219', 0, '10:00', '15:00'),
  ('9900219', 1, '08:30', '13:30'),
  ('9900219', 2, '09:00', '14:00'),
  ('9900219', 3, '08:00', '13:00'),
  ('9900219', 4, '08:30', '14:30'),
  ('9900220', 0, '08:30', '13:30'),
  ('9900220', 1, '09:00', '14:00'),
  ('9900220', 2, '08:00', '13:00'),
  ('9900220', 3, '08:30', '14:30'),
  ('9900220', 4, '10:00', '15:00');

insert into class_days (student_id, weekday, arrive_by, leave_at)
select c.student_id, x.dow, c.arrive_by, c.leave_at
  from class_days c
  join (select distinct extract(dow from (now() at time zone 'Asia/Riyadh')::date + n)::smallint as dow
          from generate_series(1, 2) as n) x on x.dow in (5, 6)
 where c.weekday = 0
on conflict do nothing;

insert into ratings (trip_id, rater_id, rated_id, stars, comment, created_at) values
  ('b0000000-0000-4000-8000-000000000013', '9900110', '9900102', 5, 'On time and a careful driver.', now() - interval '20 hours'),
  ('b0000000-0000-4000-8000-000000000013', '9900102', '9900110', 5, null, now() - interval '19 hours'),
  ('b0000000-0000-4000-8000-000000000013', '9900115', '9900102', 4, null, now() - interval '19 hours'),
  ('b0000000-0000-4000-8000-000000000013', '9900102', '9900115', 5, null, now() - interval '18 hours'),
  ('b0000000-0000-4000-8000-000000000014', '9900209', '9900202', 5, 'Friendly and the car was clean.', now() - interval '18 hours'),
  ('b0000000-0000-4000-8000-000000000014', '9900202', '9900209', 4, null, now() - interval '17 hours'),
  ('b0000000-0000-4000-8000-000000000014', '9900210', '9900202', 5, null, now() - interval '17 hours'),
  ('b0000000-0000-4000-8000-000000000014', '9900202', '9900210', 5, null, now() - interval '16 hours'),
  ('b0000000-0000-4000-8000-000000000030', '9900124', '9900118', 4, null, now() - interval '16 hours'),
  ('b0000000-0000-4000-8000-000000000030', '9900118', '9900124', 5, null, now() - interval '15 hours'),
  ('b0000000-0000-4000-8000-000000000030', '9900127', '9900118', 5, null, now() - interval '15 hours'),
  ('b0000000-0000-4000-8000-000000000030', '9900118', '9900127', 5, null, now() - interval '14 hours'),
  ('b0000000-0000-4000-8000-000000000031', '9900217', '9900212', 3, 'Left a few minutes late.', now() - interval '14 hours'),
  ('b0000000-0000-4000-8000-000000000031', '9900212', '9900217', 4, null, now() - interval '13 hours'),
  ('b0000000-0000-4000-8000-000000000031', '9900218', '9900212', 5, null, now() - interval '13 hours'),
  ('b0000000-0000-4000-8000-000000000031', '9900212', '9900218', 5, null, now() - interval '12 hours');

do $$
begin
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise notice 'UJ Ride: this database has no Supabase Storage, the document bucket was skipped';
    return;
  end if;

  execute $sql$
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('driver-documents', 'driver-documents', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update
      set public = false,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types
  $sql$;

  execute 'drop policy if exists "ujr documents upload" on storage.objects';
  execute $sql$
    create policy "ujr documents upload" on storage.objects
      for insert to authenticated
      with check (
        bucket_id = 'driver-documents'
        and array_length(storage.foldername(name), 1) = 1
        and (storage.foldername(name))[1] in ('licences', 'registrations')
        and storage.filename(name) like public.current_student_id() || '-%'
      )
  $sql$;

  execute 'drop policy if exists "ujr documents read" on storage.objects';
  execute $sql$
    create policy "ujr documents read" on storage.objects
      for select to authenticated
      using (
        bucket_id = 'driver-documents'
        and (
          storage.filename(name) like public.current_student_id() || '-%'
          or public.current_admin_id() is not null
        )
      )
  $sql$;
end $$;

select 'UJ Ride database installed' as result,
       (select count(*) from students) as students,
       (select count(*) from vehicles where approval_status = 'APPROVED') as approved_cars,
       (select count(*) from trips) as trips,
       (select count(*) from bookings) as bookings;
