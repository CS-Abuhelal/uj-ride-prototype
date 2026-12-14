UJ RIDE DATABASE  -  version 8: unread chat messages, one-tap payment, districts, ratings  (Supabase / PostgreSQL 15 or newer)
======================================================================================

1. HOW TO INSTALL
-----------------
Open the Supabase project > SQL Editor > New query. For each file: paste the whole file, press Run.

Easiest way (one file):
  00_fresh_start_all_in_one.sql   deletes the old UJ Ride tables, then builds everything, loads the test data
                                  and prepares the private storage for driver documents
  04_test_scenarios.sql           runs 110 scenarios; every row must say PASS

Or file by file, in this order:
  99_reset_everything.sql   first, whenever UJ Ride tables already exist (any older version)
  01_schema.sql             8 types, 17 tables, constraints, indexes, the trip_overview view, row level security
  02_functions.sql          security helpers, guard triggers, read rules, all app actions
  03_seed_data.sql          fake test data
  04_test_scenarios.sql     creates run_test_scenarios() and runs it
  05_useful_queries.sql     example queries (select ONE query with the mouse, then Run; the editor shows only the last result)
  06_live_demo_step_by_step.sql   a full trip on the test data, 12 steps, for showing the system live
  07_document_storage.sql   private Storage bucket and its two access rules for licence and registration photos
                            (already inside 00; run it alone to add the storage without resetting the data)

Supabase shows a warning before the reset because it deletes tables. That is expected: press "Run this query".
The reset deletes only UJ Ride tables, functions and types. Logins in Authentication > Users are not touched.

Each version replaces the previous one completely, so always reset first (00_fresh_start_all_in_one.sql does it
for you). Do not run the files of two versions on top of each other.


2. HOW TO CHECK THAT IT WORKS
-----------------------------
  select * from run_test_scenarios();

110 rows, all PASS. The scenarios create their own students, drivers and trips, test them, then undo everything,
so you can run them at any time, as many times as you like, with or without the test data. Nothing is left behind.
SKIP is not a failure: it can appear only on the sign-in and row-security rows, and only means that the SQL
session was not allowed to create test logins or switch roles, so that one check was not run.


LIVE DEMO (06_live_demo_step_by_step.sql)
Select one statement at a time and press Run, and watch the trips, bookings and notifications tables change:
publish > search > two requests > accept > board > start (share is fixed) > complete > "I have paid" > driver confirms.
It uses driver 9900106 (he has no other trip) and passengers 9900109 and 9900114. Unlike the scenarios, the demo
keeps what it creates. It can be repeated; run 00_fresh_start_all_in_one.sql when you want clean data again.


3. TEST DATA (03_seed_data.sql)
-------------------------------
  50 students (30 male 9900101-9900130, 20 female 9900201-9900220), 1 of them suspended (9900130)
  23 driver applications: 20 approved (20 students with a car), 2 pending (9900107, 9900122), 1 rejected (9900205)
  24 vehicles: 20 approved, 3 waiting for review (one is a second car of 9900101), 1 rejected
  3 campuses: UJ Main Campus (Asfan), UJ Al-Faisaliyah Campus, UJ Al-Rehab Campus
  64 districts: 56 districts of Jeddah and 8 places outside it (Dhahban, Asfan, Thuwal, Khulais, Rabigh,
               Bahrah, Al-Jumum, Makkah), each with an English name, an Arabic name and an approximate map point
  16 ratings: on the 4 completed trips every passenger rated the driver and the driver rated every passenger
  32 trips: 24 open for tomorrow, 2 open for the day after, 4 completed, 2 cancelled
            (13 Main Campus, 13 Al-Faisaliyah, 6 Al-Rehab; every trip goes to a campus or leaves from one)
  43 bookings in every state (waiting, confirmed, declined, cancelled, completed and paid / not paid)
  5 journey plans, 9 chat messages, 3 reports (2 new, 1 in review), 2 suspensions (1 active, 1 restored),
  12 notifications, 2 admins
  50 commute profiles (a campus, a home district and a map point for every student: 23 Main Campus,
  20 Al-Faisaliyah, 7 Al-Rehab) and 250 class days
  (Sunday to Thursday for every student; if tomorrow or the day after is a Friday or a Saturday, those
  days are added too, so the suggestions can be shown on any day you load the data)

Nothing can match a real person or car:
  university IDs start with 99 (no such intake year), emails use test.uj.edu.sa (no such mailbox),
  national IDs fail the official check digit, plates use letters that Saudi plates never use (C F I M O P Q W Y),
  mobile numbers are 0500000xxx placeholders and the database never calls or texts anyone.

Trip dates are relative to the day you load the file ("tomorrow 07:00"). After a few days they are in the past.
For fresh dates run 00_fresh_start_all_in_one.sql again. Running 03 twice is refused (duplicate key) and changes nothing.


4. HOW THE APP USES THE DATABASE
--------------------------------
Rule 1  The app never writes to a table. Every action is a function call:
          await supabase.rpc('request_seat', params: {'p_passenger': myId, 'p_trip': tripId});
        If a rule is broken the function raises an error with a clear English message
        (PostgrestException.message), for example "This trip is full". Show it or translate it in the app.

Rule 2  Reading: a signed-in student can read only his own rows.
          students, drivers, vehicles     own row(s)
          trips                           trips he drives or has a booking on
          bookings                        his own, plus bookings on trips he drives
          messages                        chats of trips where he is the driver or a confirmed passenger
          journey_plans, notifications    own
          commute_profiles, class_days    own (nobody else can see where a student lives)
          reports                         reports he wrote (the reported student cannot see who reported him)
          admin_actions                   actions against him
        Admins can read everything. A user who is not signed in can read nothing and call nothing.
        Names of other students come only through the read functions below, never the national ID or mobile.

Rule 3  The first parameter says who is acting (p_student, p_driver, p_passenger, p_admin).
        From the app it must be the signed-in user, otherwise: "You can only act on your own account".
        In the SQL Editor (no sign-in) you can act as any student, which is what makes testing easy.
        Get the signed-in ids with:  select current_student_id();   select current_admin_id();

Sign up flow in the app
  1. supabase.auth.signUp(email, password)  with the university email; the student confirms the email.
  2. rpc register_student(p_university_id, p_national_id, p_full_name, p_email, p_mobile, p_gender)
     Refused unless the email is the confirmed login email and ends with uj.edu.sa.
  Keep "Confirm email" turned ON in Authentication > Sign In / Providers > Email.

Student
  register_student(p_university_id, p_national_id, p_full_name, p_email, p_mobile, p_gender)
  update_profile(p_student, p_full_name, p_mobile)
  mark_notifications_read(p_student, p_notification = null)        null = all
  report_student(p_reporter, p_reported, p_trip, p_reason, p_details = null)

Passenger
  search_trips(p_student, p_from = null, p_to = null, p_day = null, p_campus = null, p_to_campus = null,
               p_district = null)
      p_district is a district code or its English or Arabic name: the result is the trips of that district
      and of the districts up to 6 km away, nearest first, with district_km; every row also has
      driver_rating and driver_ratings
      open trips he is allowed to see; p_campus is a campus code (ASFAN, FAISALIYAH, REHAB) or its name,
      p_to_campus true = trips to the campus, false = trips from the campus, null = both
  set_commute(p_student, p_home_area, p_home_lat = null, p_home_lng = null, p_days = [], p_campus = null)
      p_home_area must be a district from the list (code, English name or Arabic name)
  rate_student(p_rater, p_trip, p_rated, p_stars, p_comment = null)   1 to 5 stars after a completed trip
  rating_summary(p_student)                                           his own average and number of ratings
  pending_actions(p_student)                                          rides he still has to pay for, payments he
                                                                      still has to collect (last 7 days) and his
                                                                      unread chat messages
  mark_chat_read(p_student, p_trip)                                   called when he opens a trip chat
      p_campus null keeps the campus he already has (the Main Campus for a new profile)
      p_days is a JSON list: [{"weekday": 0, "arrive_by": "08:30", "leave_at": "14:00"}, ...]   0 = Sunday
  suggest_trips(p_student, p_days = 7)                                trips that fit his home and class times, with a score
  request_seat(p_passenger, p_trip, p_pickup = null)                  returns booking id
  cancel_booking(p_passenger, p_booking)
  my_bookings(p_student)
  mark_paid(p_passenger, p_booking)                                   "I have paid"
  create_journey_plan(p_passenger, p_outward, p_return = null)
  remove_journey_plan(p_passenger, p_plan)
  my_journey_plans(p_student)

Driver
  apply_to_drive(p_student, p_licence_number, p_licence_expiry, p_licence_document,
                 p_plate, p_model, p_color, p_seats, p_registration_document)
  add_vehicle(p_driver, p_plate, p_model, p_color, p_seats, p_registration_document)
  publish_trip(p_driver, p_vehicle, p_origin, p_destination, p_meeting_point, p_departure, p_seats,
               p_total_cost, p_same_gender_only = true, p_meeting_lat = null, p_meeting_lng = null)
      exactly one of p_origin and p_destination must be a campus (its code or its name), the other a district
      from the list (its code, English name or Arabic name)
  suggest_cost(p_district, p_campus)                                  road distance and a suggested total cost
  cancel_trip(p_driver, p_trip, p_reason = null)
  my_trips(p_driver)
  trip_requests(p_driver, p_trip)
  respond_to_request(p_driver, p_booking, p_accept, p_reason = null)
  mark_boarded(p_driver, p_booking, p_boarded = true)
  start_trip(p_driver, p_trip)                                        returns the final share per passenger
  complete_trip(p_driver, p_trip)
  confirm_payment(p_driver, p_booking)

Trip chat (driver and confirmed passengers)
  send_message(p_sender, p_trip, p_body)
  trip_messages(p_student, p_trip)

Admin
  admin_review_driver(p_admin, p_driver, p_approve, p_reason = null)
  admin_review_vehicle(p_admin, p_vehicle, p_approve, p_reason = null)
  admin_start_review(p_admin, p_report)
  admin_close_report(p_admin, p_report, p_decision)
  admin_suspend(p_admin, p_student, p_type, p_reason, p_report = null)   p_type: ACCOUNT_SUSPENSION or DRIVING_SUSPENSION
  admin_restore(p_admin, p_action)


5. TEST LOGINS FOR THE APP
--------------------------
To sign in as a test student:
  1. Authentication > Users > Add user > Create new user
     email  s9900108@test.uj.edu.sa   (any student email from the students table), any password, tick "Auto Confirm User"
  2. SQL Editor:   select ujr_link_accounts_by_email();
The function connects every login to the student or admin row with the same email and returns how many it linked.

To make a real admin:
  1. Add the user in Authentication > Users (Auto Confirm).
  2. insert into admins (full_name, email) values ('Your Name', 'the same email in small letters');
  3. select ujr_link_accounts_by_email();


6. RULES THE DATABASE ENFORCES
------------------------------
Accounts    university ID 7 digits, national ID 10 digits, mobile 05xxxxxxxx, email must end with uj.edu.sa;
            each of them can be registered once; one login = one student.
Drivers     must be approved by an admin; licence must not be expired; rejection needs a reason; a rejected
            student can apply again (also with the same car); up to 3 cars; each car is reviewed.
Trips       only an approved driver with his own approved car; seats offered <= car seats - 1;
            cost more than 0 and at most SAR 500; departure between 15 minutes and 30 days from now;
            a driver cannot have two trips within 60 minutes of each other.
Booking     a seat is a request (PENDING) until the driver accepts (CONFIRMED) or rejects;
            same-gender trips accept only that gender, and other students do not even see them in search;
            a driver cannot book his own trip; one active request per trip; at most 5 waiting requests;
            a passenger cannot hold two confirmed seats, or drive and ride, within 60 minutes;
            the trip can never have more confirmed passengers than seats, even when two drivers or two
            passengers tap at the same moment, and even if someone edits the table by hand.
Money       estimate = cost / (confirmed + 1), maximum = full cost, both shown before requesting;
            final share = cost / passengers on board, fixed when the trip starts;
            paid outside the app: passenger "I have paid" (PAID_DECLARED), driver confirms (CONFIRMED).
Trip life   PUBLISHED > IN_PROGRESS > COMPLETED, or PUBLISHED > CANCELLED; nothing can go backwards;
            start is allowed from 30 minutes before departure and needs at least one passenger on board;
            confirmed passengers who did not board are cancelled, waiting requests expire;
            a passenger cannot cancel after the trip has started.
Suggest     suggest_trips gives every open trip a match score from 0 to 100 for one student:
              place 0-50   distance from his home to the meeting point: 50 up to 1 km, falling to 0 at 10 km;
                           without map points, the same district name gives 40
              time  0-40   way to campus: minutes between the estimated arrival and his first class;
                           way back: minutes between his last class and the departure;
                           10 to 45 minutes gives 40, under 10 gives 30, falling to 0 at 150 minutes
              price 0-10   estimated share: SAR 10 or less gives 10, SAR 40 or more gives 0
            estimated arrival = departure + (straight distance to the campus x 1.25, at 60 km/h) + 5 minutes;
            only trips of the student's own campus are suggested (commute_profiles.campus_id); a trip is a
            way to campus when trips.to_campus is true and a way back when it is false; the campus point
            comes from the campuses table;
            a trip that is too far, arrives after the class starts or leaves before the last class ends is
            not suggested; the same visibility rules as the search apply; nothing is stored.
Districts   the districts table is the fixed list of places a trip can start from or end in. Nobody types a
            district: publish_trip, set_commute and search_trips accept only a district of the list (by code,
            English name or Arabic name) and always store the official English name, so a trip can never be
            missed because of spelling or language. Every district has a map point (the middle of the
            district, approximate), which gives three things: the search also shows the districts up to 6 km
            away, the suggestions work for students and trips without a marked map point (by the distance
            between the two districts, at most 40 of the 50 place points), and the cost can be suggested.
            To add or correct a district an owner runs for example:
              insert into districts values ('AL_NAKHEEL', 'Al-Nakheel', 'النخيل', 21.63, 39.22, 65);
              update districts set lat = 21.56, lng = 39.15 where district_id = 'AL_RAWDAH';
Cost        suggest_cost gives the driver a starting figure: road distance = straight distance between the
            district and the campus x 1.25; suggested total = SAR 0.75 per km (fuel and running cost, an
            assumption that can be changed in the function), rounded to SAR 5, at least SAR 10. The driver
            can still enter any total up to SAR 500; passengers split it as before.
Reasons     the reason of a report is one of six fixed reasons: Late or did not show up, Unsafe driving,
            Rude behaviour, Payment problem, Trip or car details were wrong, Other. With Other a description
            is required; with the rest it is optional.
Payment     when the driver starts the trip every passenger on board is told; when it is completed every
            passenger is told his share. Either side can close the payment: the passenger taps I have paid
            (mark_paid) and the driver confirms, or the driver confirms directly when he gets the cash
            (confirm_payment now works from UNPAID as well, only after the trip is completed). pending_actions
            tells the app what is still open for a student in the last 7 days.
Chat        chat_reads keeps, for each student and trip, when he last opened the chat. A message from someone
            else that is newer than that is unread. my_bookings and my_trips return unread_messages for each
            trip, and pending_actions returns the total and the trip of the newest unread message, so the app
            can show a number on the chat button and a bar at the top. Sending a message or opening the chat
            (mark_chat_read) clears the count; a student's own messages are never counted.
Ratings     after a trip is completed, each passenger who was on board can rate the driver once, and the
            driver can rate each of those passengers once (1 to 5 stars, optional comment). Passengers do
            not rate each other. The rated student gets a notification without the number of stars. Students
            see only averages (in the search, the suggestions, their bookings and the driver's passenger
            list); a single rating can be read only by the student who gave it and by the administrators.
Campuses    the campuses table holds the fixed places a trip can go to or leave from: a code, a name, a map
            point and a typical travel time (used when a trip has no map point). Every trip has campus_id
            and to_campus; publish_trip refuses a trip between two districts or between two campuses and
            always stores the official campus name, so the search can never miss a trip because of spelling.
            The campus of a trip cannot be changed after it is published. Students can read the list and
            cannot change it. To correct a location or add a campus, an owner runs for example:
              update campuses set lat = 21.578, lng = 39.182 where campus_id = 'FAISALIYAH';
              insert into campuses values ('KHULAIS', 'UJ Khulais Campus', 22.14, 39.32, 60, 4);
            The three map points are approximate (the middle of each site as listed on Google Maps).
Plans       a journey plan links an outward booking and an optional return booking of the same passenger;
            if the return is cancelled, rejected or expires, the plan loses it and the passenger is warned.
Chat        only the driver and confirmed passengers; closed for writing when the trip ends.
Reports     students do not block each other; they report a student they shared a trip with; one open
            report per student per trip; only admins see them.
Suspension  only admins; account or driving; reason required and kept with the admin name and date;
            the student's open trips are cancelled and the passengers are told; open seats are released;
            restore brings the account or the driving back and keeps the history.


7. CLASS DIAGRAM -> TABLES
--------------------------
  Student         students
  Driver          drivers          same primary key as students = "Driver is a Student" (inheritance)
  Passenger       no table needed  a passenger has no extra attributes; it is the student in bookings.passenger_id
  Admin           admins
  Vehicle         vehicles
  Trip            trips            availableSeats is calculated (offered seats - confirmed), never stored
  Booking         bookings
  JourneyPlan     journey_plans
  Message         messages         deleted with its trip (composition)
  Report          reports
  Notification    notifications
  (CommuteProfile) commute_profiles   new in version 4, not in the class diagram yet
  (ClassDay)       class_days         new in version 4, not in the class diagram yet
  (Campus)         campuses           new in version 5, not in the class diagram yet
  (District)       districts          new in version 6, not in the class diagram yet
  (Rating)         ratings            new in version 6, not in the class diagram yet
  (AdminAction)   admin_actions    the record of every suspension and restore
  Enumerations    gender, account_status, approval_status, trip_status, booking_status, payment_status,
                  report_status, action_type


8. OPTIONAL
-----------
Automatic clean-up. ujr_expire_old_trips() closes trips that were never started 2 hours after their time and
completes trips whose driver forgot to press "complete" after 12 hours. Run it by hand, or every 10 minutes:
  Dashboard > Integrations > Cron (enable pg_cron), then
  select cron.schedule('ujr-expire-old-trips', '*/10 * * * *', 'select public.ujr_expire_old_trips()');

Live chat and notifications in the app:
  alter publication supabase_realtime add table messages, notifications;

Licence and registration photos (07_document_storage.sql)
  The tables store only the file path (drivers.licence_document, vehicles.registration_document).
  The files are in a PRIVATE Storage bucket named driver-documents (Storage in the dashboard), JPG, PNG or
  WebP, at most 5 MB each. File names:  licences/<university id>-<number>.jpg   registrations/<university id>-<number>.jpg
  Two rules on storage.objects:
    "ujr documents upload"   a signed-in student can add a file only in those two folders and only with
                             his own university ID at the start of the file name
    "ujr documents read"     a student can read his own files, an administrator can read all files
  Nobody can change or delete a file through the app. The reset (99) removes the two rules and 00 creates
  them again; the uploaded files themselves stay in the bucket until you delete them in the dashboard.
  The test drivers have file paths but no real files, so the app shows "No photo" for them.

Supabase Security Advisor may list the app functions as "security definer functions callable by signed-in users".
That is how this design works (the functions do the permission checks), so it is expected.


9. SAFETY
---------
Never put the service_role (secret) key or the database password in the app or in a chat.
The Flutter app needs only the project URL and the anon (publishable) key.
