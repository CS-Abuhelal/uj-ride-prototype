-- Example queries for checking the data in the Supabase SQL Editor.

select 'students' as item, count(*) as total from students
union all select 'students with an approved car', count(distinct driver_id) from vehicles where approval_status = 'APPROVED'
union all select 'driver applications', count(*) from drivers
union all select 'vehicles', count(*) from vehicles
union all select 'trips', count(*) from trips
union all select 'bookings', count(*) from bookings
union all select 'journey plans', count(*) from journey_plans
union all select 'messages', count(*) from messages
union all select 'reports', count(*) from reports
union all select 'admin actions', count(*) from admin_actions
union all select 'notifications', count(*) from notifications;

select s.university_id, s.full_name, s.gender, d.approval_status as driver_status, v.plate_number, v.model, v.color, v.seats
from students s
join drivers d on d.university_id = s.university_id
join vehicles v on v.driver_id = d.university_id
order by s.university_id;

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, available_seats,
       total_cost, driver_name, driver_gender, vehicle, meeting_point
from trip_overview
where status = 'PUBLISHED' and available_seats > 0 and departure_time > now()
order by departure_time;

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, available_seats,
       estimated_share, driver_name, vehicle_model, vehicle_color, my_request_status
from search_trips('9900109');

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, driver_name
from search_trips('9900207', 'Al-Zahra');

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, status, trip_status,
       estimated_share, final_share, payment_status, driver_name, plate_number
from my_bookings('9900108');

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, status,
       offered_seats, confirmed_seats, pending_requests, available_seats
from my_trips('9900101');

select passenger_name, passenger_gender, status, pickup_point, boarded, payment_status
from trip_requests('9900101', 'b0000000-0000-4000-8000-000000000001');

select sender_name, body, sent_at at time zone 'Asia/Riyadh' as sent
from trip_messages('9900108', 'b0000000-0000-4000-8000-000000000001');

select outward_origin, outward_departure at time zone 'Asia/Riyadh' as outward, has_return,
       return_origin, return_departure at time zone 'Asia/Riyadh' as return_time
from my_journey_plans('9900108');

select d.university_id, s.full_name, d.licence_number, d.licence_expiry, v.plate_number, v.model, d.applied_at
from drivers d
join students s on s.university_id = d.university_id
join vehicles v on v.driver_id = d.university_id
where d.approval_status = 'PENDING'
order by d.applied_at;

select r.created_at, rp.full_name as reporter, rd.full_name as reported, r.reason, r.details, r.status
from reports r
join students rp on rp.university_id = r.reporter_id
join students rd on rd.university_id = r.reported_id
where r.status <> 'CLOSED'
order by r.created_at;

select t.departure_time at time zone 'Asia/Riyadh' as trip_date, ds.full_name as driver, ps.full_name as passenger,
       b.final_share, b.payment_status
from bookings b
join trips t on t.trip_id = b.trip_id
join students ds on ds.university_id = t.driver_id
join students ps on ps.university_id = b.passenger_id
where b.status = 'COMPLETED' and b.payment_status <> 'CONFIRMED'
order by t.departure_time;

select s.full_name as driver,
       count(distinct t.trip_id) filter (where t.status = 'COMPLETED') as completed_trips,
       count(b.booking_id) filter (where b.status = 'COMPLETED') as passengers_carried
from drivers d
join students s on s.university_id = d.university_id
left join trips t on t.driver_id = d.university_id
left join bookings b on b.trip_id = t.trip_id
where d.approval_status = 'APPROVED'
group by s.full_name
order by passengers_carried desc, driver;

select a.created_at, ad.full_name as admin, s.full_name as student, a.action_type, a.reason, a.active, a.restored_at
from admin_actions a
join admins ad on ad.admin_id = a.admin_id
join students s on s.university_id = a.student_id
order by a.created_at desc;

select leg, trip_day, to_char(departure_time at time zone 'Asia/Riyadh', 'HH24:MI') as departs,
       origin, destination, class_time, gap_minutes, pickup_km,
       place_score, time_score, price_score, score, driver_name
from suggest_trips('9900109');

select c.name as campus,
       count(t.trip_id) filter (where t.to_campus) as trips_to_campus,
       count(t.trip_id) filter (where not t.to_campus) as trips_from_campus,
       (select count(*) from commute_profiles p where p.campus_id = c.campus_id) as students
from campuses c
left join trips t on t.campus_id = c.campus_id
group by c.campus_id, c.name, c.sort_order
order by c.sort_order;

select origin, destination, departure_time at time zone 'Asia/Riyadh' as departure, available_seats,
       estimated_share, driver_name
from search_trips('9900109', null, null, null, 'ASFAN', true);

select s.full_name, c.name as campus, p.home_area, p.home_lat, p.home_lng,
       string_agg(case d.weekday when 0 then 'Sun' when 1 then 'Mon' when 2 then 'Tue' when 3 then 'Wed'
                                 when 4 then 'Thu' when 5 then 'Fri' else 'Sat' end
                  || ' ' || to_char(d.arrive_by, 'HH24:MI') || '-' || to_char(d.leave_at, 'HH24:MI'),
                  ', ' order by d.weekday) as class_days
from commute_profiles p
join students s on s.university_id = p.student_id
join campuses c on c.campus_id = p.campus_id
left join class_days d on d.student_id = p.student_id
group by s.full_name, c.name, c.sort_order, p.home_area, p.home_lat, p.home_lng
order by c.sort_order, p.home_area, s.full_name;

select d.name, d.name_ar, d.lat, d.lng,
       (select count(*) from trips t where t.district_id = d.district_id) as trips,
       (select count(*) from commute_profiles p where p.district_id = d.district_id) as students
from districts d
order by d.sort_order;

select origin, destination, district_km, departure_time at time zone 'Asia/Riyadh' as departure,
       driver_name, driver_rating, driver_ratings
from search_trips('9900109', null, null, null, 'ASFAN', true, 'Al-Khalidiyah');

select d.name as district, c.name as campus, k.road_km, k.suggested_cost
from districts d
cross join campuses c
cross join lateral suggest_cost(d.district_id, c.campus_id) k
where d.name in ('Al-Rawdah', 'Al-Safa', 'Obhur Al-Janubiyah', 'Makkah')
order by c.sort_order, k.road_km;

select s.full_name, r.average as rating, r.total as ratings
from students s
cross join lateral ujr_rating_of(s.university_id) r
where r.total > 0
order by r.average desc, r.total desc, s.full_name;

select reason, count(*) as reports
from reports
group by reason
order by reports desc, reason;
