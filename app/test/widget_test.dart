// Unit tests of the app helpers: money and date formats, status text, photos,
// document paths, map links, Arabic translation, campuses, districts and class times.
// Run with:  flutter test

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:uj_ride/api.dart';
import 'package:uj_ride/lang.dart';
import 'package:uj_ride/screens/commute.dart';
import 'package:uj_ride/screens/map.dart';

void main() {
  test('money drops .00 and keeps real decimals', () {
    expect(money(18), 'SAR 18');
    expect(money('22.5'), 'SAR 22.50');
    expect(money(null), '-');
  });

  test('dates are sent to the database as year-month-day', () {
    expect(dateParam(DateTime(2026, 11, 5)), '2026-11-05');
  });

  test('status text is readable', () {
    expect(pretty('PAID_DECLARED'), 'Paid declared');
  });

  test('initials use the first and last name', () {
    expect(initials('Yousef Al-Shehri'), 'YA');
    expect(initials('Sara'), 'S');
  });

  test('photos are recognised by their first bytes', () {
    expect(photoFromBytes(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]))?.contentType, 'image/jpeg');
    expect(photoFromBytes(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0]))?.extension, 'png');
    expect(photoFromBytes(Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0, 0, 0, 0, 0])), null);
  });

  test('a document path carries the student id', () {
    final path = documentPath('licences', '9900106', 1700000000000, 'jpg');
    expect(path, 'licences/9900106-1700000000000.jpg');
    expect(documentBelongsTo(path, '9900106'), true);
    expect(documentBelongsTo(path, '9900109'), false);
    expect(documentBelongsTo('licences/99001060-1.jpg', '9900106'), false);
    expect(documentBelongsTo(null, '9900106'), false);
  });

  test('map points come from the database numbers', () {
    expect(pointOf(21.556, 39.16)?.latitude, 21.556);
    expect(pointOf('21.556000', '39.160000')?.longitude, 39.16);
    expect(pointOf(null, 39.16), null);
    expect(pointOf(95, 39.16), null);
  });

  test('the Google Maps link carries the coordinates', () {
    final link = googleMapsLink(pointOf(21.556, 39.16)!).toString();
    expect(link, 'https://www.google.com/maps/search/?api=1&query=21.556000,39.160000');
  });

  test('English stays as it is', () {
    language.value = 'en';
    expect(tr('Sign In'), 'Sign In');
    expect(money(18), 'SAR 18');
    expect(pretty('PAID_DECLARED'), 'Paid declared');
  });

  test('Arabic words, amounts and statuses', () {
    language.value = 'ar';
    expect(tr('Sign In'), 'تسجيل الدخول');
    expect(money(18), '18 ر.س');
    expect(money(22.5), '22.50 ر.س');
    expect(pretty('PAID_DECLARED'), 'أُعلن الدفع');
    expect(tr('Hassan Al-Harbi'), 'Hassan Al-Harbi');
    language.value = 'en';
  });

  test('Arabic sentences from the app and the database', () {
    const cases = <List<String>>[
      ['3 seats left', 'المقاعد المتبقية: 3'],
      ['1 seat left', 'باقي مقعد واحد'],
      ['2 waiting', '2 بانتظار الرد'],
      ['The licence photo is not clear\nYou can correct the details and apply again.', 'The licence photo is not clear\nيمكنك تصحيح البيانات والتقديم من جديد.'],
      ['Account · Did not show up\nSince اليوم، 7:00 ص', 'إيقاف الحساب · Did not show up\nمنذ اليوم، 7:00 ص'],
      ['Driving · Unsafe driving\nRestored أمس، 3:15 م', 'إيقاف القيادة · Unsafe driving\nأُعيد أمس، 3:15 م'],
      ['Hassan Al-Harbi will be told. A reason is optional.', 'سيتم إبلاغ Hassan Al-Harbi. السبب اختياري.'],
      ['4 seat requests', 'طلبات المقاعد: 4'],
      ['1 seat request', 'طلب مقعد واحد'],
      ['2 of 3 free', '2 من 3 متاحة'],
      ['1 of 4 seats', '1 من 4 مقاعد'],
      ['7 rides', 'عدد الرحلات: 7'],
      ['1 ride', 'رحلة واحدة'],
      ['No rides', 'لا توجد رحلات'],
      ['Toyota Camry · White · 1234 CFM · 5 seats', 'Toyota Camry · White · 1234 CFM · 5 مقاعد'],
      ['Toyota Camry · 1234 CFM · 5 seats', 'Toyota Camry · 1234 CFM · 5 مقاعد'],
      ['1234 CFM · White · 5 seats', '1234 CFM · White · 5 مقاعد'],
      ['1234 CFM · 5 seats', '1234 CFM · 5 مقاعد'],
      ['1234 CFM · White\nRejected: Photo not clear', '1234 CFM · White\nمرفوضة: Photo not clear'],
      ['A trip can be started from 30 minutes before departure. This one opens غداً، 6:30 ص.', 'يمكن بدء الرحلة قبل موعد الانطلاق بـ30 دقيقة. يمكن بدء هذه الرحلة: غداً، 6:30 ص.'],
      ['About 12 ر.س, never more than 36 ر.س. The final share is the trip cost divided by the passengers on board. You pay the driver directly.', 'حوالي 12 ر.س، ولن تزيد عن 36 ر.س. الحصة النهائية هي تكلفة الرحلة مقسومة على الركاب في السيارة. تدفع للسائق مباشرة.'],
      ['About Hassan Al-Harbi', 'عن: Hassan Al-Harbi'],
      ['Driver: Yousef Al-Ghamdi', 'السائق: Yousef Al-Ghamdi'],
      ['Driver: موافق عليه', 'السائق: موافق عليه'],
      ['From Sara Ali, اليوم، 7:00 ص', 'من Sara Ali، اليوم، 7:00 ص'],
      ['Go غداً، 7:00 ص\nBack غداً، 2:00 م', 'الذهاب: غداً، 7:00 ص\nالعودة: غداً، 2:00 م'],
      ['Go غداً، 7:00 ص\nNo way back booked yet', 'الذهاب: غداً، 7:00 ص\nلم تُحجز رحلة العودة بعد'],
      ['Licence 1234567890, expires 5 نوفمبر 2028', 'الرخصة 1234567890، تنتهي 5 نوفمبر 2028'],
      ['Passengers split the total: 12 ر.س each with 3 on board, 36 ر.س with only one.', 'الركاب يتقاسمون الإجمالي: 12 ر.س لكل راكب إذا ركب 3، و36 ر.س إذا ركب واحد فقط.'],
      ['Pickup: Gate 3', 'نقطة الركوب: Gate 3'],
      ['Pickup: meeting point', 'نقطة الركوب: نقطة التجمع'],
      ['Registration 1234 CFM', 'استمارة 1234 CFM'],
      ['Report Hassan Al-Harbi', 'الإبلاغ عن Hassan Al-Harbi'],
      ['Restore Fahad Al-Otaibi?', 'إعادة Fahad Al-Otaibi؟'],
      ['Says paid 18 ر.س', 'يقول إنه دفع 18 ر.س'],
      ['Share 18 ر.س', 'الحصة 18 ر.س'],
      ['Signed in as s9900109@test.uj.edu.sa. Add your details once to start using UJ Ride.', 'سجّلت الدخول بـ s9900109@test.uj.edu.sa. أضف بياناتك مرة واحدة لتبدأ استخدام UJ Ride.'],
      ['Tap "I Have Paid" only after you gave 18 ر.س to the driver (cash, STC Pay or bank transfer).', 'اضغط "دفعت" فقط بعد أن تعطي السائق 18 ر.س (نقداً أو STC Pay أو تحويل بنكي).'],
      ['Total 36 ر.س', 'الإجمالي 36 ر.س'],
      ['Trip Started\nEach pays 18 ر.س', 'بدأت الرحلة\nكل راكب يدفع 18 ر.س'],
      ['We sent a confirmation link to a@uj.edu.sa. Open it, then come back and sign in.', 'أرسلنا رابط التأكيد إلى a@uj.edu.sa. افتحه، ثم ارجع وسجّل الدخول.'],
      ['Your passenger pays 36 ر.س.', 'الراكب يدفع 36 ر.س.'],
      ['Your seat from Al-Rawdah is confirmed. Meeting point: Al-Rawdah meeting point.', 'تم تأكيد مقعدك من Al-Rawdah. نقطة التجمع: Al-Rawdah meeting point.'],
      ['New seat request for your trip from Al-Rawdah.', 'طلب مقعد جديد لرحلتك من Al-Rawdah.'],
      ['A passenger says they paid SAR 20.00. Please confirm.', 'راكب يقول إنه دفع 20.00 ر.س. الرجاء التأكيد.'],
      ['Trip completed. Your share is SAR 20. Pay the driver, then tap "I have paid".', 'اكتملت الرحلة. حصتك 20 ر.س. ادفع للسائق ثم اضغط "دفعت".'],
      ['Your driver application was rejected: The licence photo is not clear. You can apply again.', 'رُفض طلبك كسائق: The licence photo is not clear. يمكنك التقديم من جديد.'],
      ['Your seat request was not accepted: Pickup point is far from my route.', 'لم يُقبل طلب المقعد: Pickup point is far from my route.'],
      ['Your account was suspended: Did not show up three times (test record)', 'تم إيقاف حسابك: Did not show up three times (test record)'],
      ['Your seat request was not accepted.', 'لم يُقبل طلب المقعد.'],
      ['Welcome to UJ Ride.', 'أهلاً بك في UJ Ride.'],
      ['This request is not pending (status: CONFIRMED)', 'هذا الطلب ليس بانتظار الرد (الحالة: مؤكد)'],
      ['A booking cannot go from COMPLETED to PENDING', 'لا يمكن تغيير الحجز من (مكتمل) إلى (قيد الانتظار)'],
      ['This trip is for female students only', 'هذه الرحلة للطالبات فقط'],
      ['The car has only 4 passenger seats', 'السيارة فيها 4 مقاعد للركاب فقط'],
      ['Your vehicle 1234 CFM was rejected: Photo unclear.', 'رُفضت سيارتك 1234 CFM: Photo unclear.'],
      ['Your vehicle 1234 CFM was approved.', 'تمت الموافقة على سيارتك 1234 CFM.'],
      ['The driver cancelled the trip from Al-Nuzha.', 'ألغى السائق الرحلة من Al-Nuzha.'],
      ['Pickup 0.9 km from your home', 'الركوب على بعد 0.9 كم من منزلك'],
      ['Drop-off 1.2 km from your home', 'النزول على بعد 1.2 كم من منزلك'],
      ['Arrives about 36 min before your 8:30 ص class', 'تصل قبل محاضرة 8:30 ص بحوالي 36 دقيقة'],
      ['Leaves 30 min after your last class (1:30 م)', 'تنطلق بعد نهاية آخر محاضرة (1:30 م) بـ30 دقيقة'],
      ['92% match', 'تطابق 92%'],
      ['Each day can be added only once', 'لا يمكن إضافة اليوم أكثر من مرة'],
      ['Sunday', 'الأحد'],
      ['Invalid login credentials', 'البريد أو كلمة المرور غير صحيحة'],
      ['Report Sent', 'تم إرسال البلاغ'],
      ['Report', 'بلاغ'],
      ['Pending', 'قيد الانتظار'],
      ['In progress', 'جارية'],
      ['Paid declared', 'أُعلن الدفع'],
      ['Cancel', 'إلغاء'],
      ['OK', 'حسناً'],
    ];
    for (final c in cases) {
      expect(toArabic(c[0]), c[1]);
    }
  });

  test('campuses are read from database rows and found by their code', () {
    expect(defaultCampuses.map((c) => c.id).toList(), <String>['ASFAN', 'FAISALIYAH', 'REHAB']);
    final loaded = campusesFromRows(<Json>[
      <String, dynamic>{'campus_id': 'ASFAN', 'name': 'UJ Main Campus (Asfan)'},
      <String, dynamic>{'campus_id': '', 'name': 'Broken row'},
      <String, dynamic>{'campus_id': 'REHAB', 'name': 'UJ Al-Rehab Campus'},
    ]);
    expect(loaded.length, 2);
    expect(loaded.last.id, 'REHAB');
    expect(campusById('FAISALIYAH')?.name, 'UJ Al-Faisaliyah Campus');
    expect(campusById('MARS'), null);
    expect(campusById(null), null);
  });

  test('campus names are shown in Arabic and district names stay as written', () {
    language.value = 'ar';
    expect(placeName('UJ Main Campus (Asfan)'), 'المقر الرئيسي (عسفان)');
    expect(placeName('UJ Al-Faisaliyah Campus'), 'مقر الفيصلية');
    expect(placeName('UJ Al-Rehab Campus'), 'مقر الرحاب');
    expect(placeName('Al-Rawdah'), 'Al-Rawdah');
    expect(placeName(null), '');
    expect(tr('To Campus'), 'إلى الجامعة');
    expect(tr('All Campuses'), 'كل المقرات');
    expect(
      tr('Choose a University of Jeddah campus as the start or the destination'),
      'اختر أحد مقرات جامعة جدة كنقطة انطلاق أو وجهة',
    );
    language.value = 'en';
    expect(placeName('UJ Al-Rehab Campus'), 'UJ Al-Rehab Campus');
  });

  test('class times are read and written as hours and minutes', () {
    expect(clockMinutes('08:30:00', 0), 510);
    expect(clockMinutes(null, 480), 480);
    expect(clockParam(510), '08:30');
    expect(clockParam(845), '14:05');
  });

  test('districts are found by English or Arabic spelling and shown in the app language', () {
    districts = districtsFromRows(<Json>[
      <String, dynamic>{'district_id': 'AL_RAWDAH', 'name': 'Al-Rawdah', 'name_ar': 'الروضة'},
      <String, dynamic>{'district_id': 'AL_SAFA', 'name': 'Al-Safa', 'name_ar': 'الصفا'},
      <String, dynamic>{'district_id': 'OBHUR_AL_JANUBIYAH', 'name': 'Obhur Al-Janubiyah', 'name_ar': 'أبحر الجنوبية'},
      <String, dynamic>{'district_id': '', 'name': 'Broken row', 'name_ar': 'x'},
    ]);
    expect(districts.length, 3);
    expect(districtById('AL_SAFA')?.name, 'Al-Safa');
    expect(districtById('MARS'), null);
    expect(findDistricts('').length, 3);
    expect(findDistricts('raw').single.id, 'AL_RAWDAH');
    expect(findDistricts('Al Rawdah').single.id, 'AL_RAWDAH');
    expect(findDistricts('al-rawdah').single.id, 'AL_RAWDAH');
    expect(findDistricts('الروضه').single.id, 'AL_RAWDAH');
    expect(findDistricts('روض').single.id, 'AL_RAWDAH');
    expect(findDistricts('ابحر').single.id, 'OBHUR_AL_JANUBIYAH');
    expect(findDistricts('janub').single.id, 'OBHUR_AL_JANUBIYAH');
    expect(findDistricts('ال').length, 3);
    expect(findDistricts('al').length, 3);
    expect(findDistricts('zzz').isEmpty, true);
    language.value = 'ar';
    expect(placeName('Al-Rawdah'), 'الروضة');
    expect(districtById('AL_SAFA')?.label, 'الصفا');
    expect(routeTitle('Al-Rawdah', 'UJ Main Campus (Asfan)'), 'الروضة → المقر الرئيسي (عسفان)');
    language.value = 'en';
    expect(placeName('Al-Rawdah'), 'Al-Rawdah');
    expect(districtById('AL_SAFA')?.label, 'Al-Safa');
    districts = <District>[];
  });

  test('report reasons, ratings and the suggested cost are translated', () {
    expect(reportReasons.length, 6);
    expect(reportReasons.last, 'Other');
    language.value = 'ar';
    for (final r in reportReasons) {
      expect(tr(r) == r, false);
    }
    expect(tr('Choose a reason from the list'), 'اختر سبباً من القائمة');
    expect(tr('Choose 1 to 5 stars'), 'اختر من نجمة إلى 5 نجوم');
    expect(tr('About 50 km by road. Tap to use it.'), 'حوالي 50 كم بالطريق. اضغط لاستخدامها.');
    expect(tr('Pickup about 2.6 km from your district'), 'الركوب على بعد حوالي 2.6 كم من حيّك');
    expect(tr('You have already rated this student for this trip'), 'سبق أن قيّمت هذا الطالب في هذه الرحلة');
    language.value = 'en';
    expect(tr('Other'), 'Other');
  });

  test('trip notifications show the district in Arabic once the district list is loaded', () {
    districts = districtsFromRows(<Json>[
      <String, dynamic>{'district_id': 'AL_SAFA', 'name': 'Al-Safa', 'name_ar': 'الصفا'},
    ]);
    placeTranslator = (text) => districtByName(text)?.nameAr;
    forgetTranslations();
    language.value = 'ar';
    expect(tr('Your trip from Al-Safa to UJ Main Campus (Asfan) has started.'), 'بدأت رحلتك من الصفا إلى المقر الرئيسي (عسفان).');
    expect(tr('You have 2 rides to pay for'), 'عندك 2 رحلات لم تدفعها');
    expect(tr('1 payment to collect'), 'دفعة واحدة بانتظار الاستلام');
    language.value = 'en';
    placeTranslator = null;
    districts = <District>[];
    forgetTranslations();
  });
}
