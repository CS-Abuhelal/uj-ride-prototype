-- Live demo: one full trip on the test data, one statement at a time
-- (publish, search, requests, accept, board, start, complete, "I have paid", driver confirms).

select '1. Driver Yousef publishes a trip that leaves in 20 minutes (3 seats, SAR 36)' as step,
       publish_trip('9900106', 'a0000000-0000-4000-8000-000000000006', 'Al-Hamdaniyah', 'UJ Main Campus (Asfan)',
                    'Al-Hamdaniyah meeting point', now() + interval '20 minutes', 3, 36) as trip_id;

select '2. Passenger Hassan searches and finds the trip' as step, origin, destination,
       departure_time at time zone 'Asia/Riyadh' as departure, available_seats, estimated_share, driver_name
from search_trips('9900109', 'Al-Hamdaniyah');

select '3. Hassan requests a seat' as step,
       request_seat('9900109', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1)) as booking_id;

select '4. Bandar requests a seat on the same trip' as step,
       request_seat('9900114', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1)) as booking_id;

select '5. The driver sees the two requests' as step, passenger_name, status, estimated_share
from trip_requests('9900106', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1));

select '6. The driver accepts both requests' as step, passenger_id, respond_to_request('9900106', booking_id, true) as new_status
from bookings
where trip_id = (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1) and status = 'PENDING';

select '7. Both passengers get in the car and the driver marks them as on board' as step, passenger_id,
       mark_boarded('9900106', booking_id) as on_board
from bookings
where trip_id = (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1) and status = 'CONFIRMED';

select '8. The driver starts the trip; the final share is fixed (36 / 2 passengers)' as step,
       start_trip('9900106', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1)) as final_share_sar;

select '9. The driver completes the trip' as step,
       complete_trip('9900106', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1)) as completed_bookings;

select '10. Hassan pays the driver outside the app and taps "I have paid"' as step, mark_paid('9900109', booking_id) as payment
from bookings
where passenger_id = '9900109'
  and trip_id = (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1);

select '11. The driver confirms that he received the money' as step, confirm_payment('9900106', booking_id) as payment
from bookings
where passenger_id = '9900109'
  and trip_id = (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1);

select '12. Final state of the trip' as step, passenger_name, status, boarded, final_share, payment_status
from trip_requests('9900106', (select trip_id from trips where driver_id = '9900106' order by created_at desc limit 1));
