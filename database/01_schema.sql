-- UJ Ride database schema: 8 types, 17 tables, constraints, indexes, the trip_overview view
-- and row level security (each user can read only what they are allowed to see).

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
