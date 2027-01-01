// Readings, history & reminder strings for the mobile app (Owner: Seyla).
// Covers screens/record/record_screen, reading_form_screen, screens/history/, and US-17 reminder.

const Map<String, String> readingsKm = {
  // record
  'recordTitle': 'កត់ត្រាលទ្ធផល',
  'recordQuestion': 'តើអ្នកចង់កត់ត្រាដោយរបៀបណា?',
  'methodPhotoBp': 'ថតរូបឧបករណ៍វាស់សម្ពាធឈាម',
  'methodPhotoBpHint': 'បំពេញ SYS, DIA និងជីពចរ ឲ្យអ្នក',
  'methodPhotoGlu': 'ថតរូបឧបករណ៍វាស់ជាតិស្ករ',
  'methodPhotoGluHint': 'បំពេញជាតិស្ករក្នុងឈាម ឲ្យអ្នក',
  'methodManual': 'វាយលេខដោយខ្លួនឯង',
  'methodManualHint': 'បញ្ចូលលេខដោយដៃ',
  'recordTip': 'គន្លឹះ៖ អង្គុយស្ងៀម ៥ នាទី មុនវាស់សម្ពាធឈាម។',
  'cannotRecord': 'តួនាទីរបស់អ្នកមិនអាចកត់ត្រាលទ្ធផលបានទេ។',

  // form
  'formNew': 'លទ្ធផលថ្មី',
  'formEdit': 'កែប្រែលទ្ធផល',
  'formFromPhoto': 'ពិនិត្យលេខ',
  'formFromPhotoHint':
      'លេខត្រូវបានអានពីរូបថត។ សូមផ្ទៀងផ្ទាត់លេខនីមួយៗជាមួយអេក្រង់ឧបករណ៍ មុនរក្សាទុក។',
  'checkThis': 'សូមពិនិត្យលេខនេះ',
  'takenOn': 'ពេលវាស់',
  'extraFields': 'ការវាស់ផ្សេងទៀត',
  'note': 'កំណត់ចំណាំ',
  'notePlaceholder': 'ឧ. វិលមុខ ភ្លេចលេបថ្នាំ',
  'errRange': 'សូមបញ្ចូលលេខពី {min} ដល់ {max}។',
  'errBpPair': 'សូមបញ្ចូលទាំងសម្ពាធខាងលើ និងខាងក្រោម។',
  'errSysDia': 'សម្ពាធខាងលើ ត្រូវតែធំជាងសម្ពាធខាងក្រោម។',
  'errEmpty': 'សូមបញ្ចូលសម្ពាធឈាម ឬជាតិស្ករក្នុងឈាម។',
  'errFixBelow': 'សូមកែប្រអប់ដែលបានសម្គាល់។',
  'outsideNormal':
      'ក្រៅកម្រិតធម្មតា ({min}–{max})។ វានឹងត្រូវបានសម្គាល់ឲ្យវេជ្ជបណ្ឌិតឃើញ។',
  'saveReading': 'រក្សាទុកលទ្ធផល',
  'saved': 'បានរក្សាទុកលទ្ធផល',
  'updated': 'បានកែប្រែលទ្ធផល',
  'deleted': 'បានលុបលទ្ធផល',
  'unitMgdl': 'mg/dL',
  'unitMmol': 'mmol/L',
  'glucoseUnit': 'ឯកតានៅលើឧបករណ៍',
  'dupTitle': 'ព្រឹកនេះបានកត់ត្រារួចហើយ',
  'dupBody':
      'មានលទ្ធផលម៉ោង {time} ថ្ងៃនេះរួចហើយ។ តើអ្នកចង់ជំនួសវា ឬរក្សាទុកទាំងពីរ?',
  'dupReplace': 'ជំនួស',
  'dupKeepBoth': 'រក្សាទាំងពីរ',
  'discardTitle': 'បោះបង់លទ្ធផលនេះ?',
  'discardBody': 'លេខដែលអ្នកបានបញ្ចូលនឹងមិនត្រូវបានរក្សាទុកទេ។',
  'discard': 'បោះបង់',
  'keepEditing': 'បន្តកែប្រែ',
  'method_manual': 'វាយដោយដៃ',
  'method_ocr': 'ពីរូបថត',
  'enteredBy': 'បញ្ចូលដោយ',
  'photo': 'រូបថត',

  // history
  'historyTitle': 'ប្រវត្តិ',
  'filterAll': 'ទាំងអស់',
  'nDays': '{n} ថ្ងៃ',
  'filterCustom': 'ជ្រើសថ្ងៃ',
  'readingsCount': '{n} លទ្ធផល',
  'onlyFlagged': 'តែក្រៅកម្រិតធម្មតា',
  'noResults': 'គ្មានលទ្ធផលក្នុងរយៈពេលនេះ',
  'deleteConfirmTitle': 'លុបលទ្ធផលនេះ?',
  'deleteConfirmBody': 'លទ្ធផលថ្ងៃ {date}។ អ្នកអាចធ្វើវិញបានភ្លាមៗក្រោយលុប។',
  'deleteReading': 'លុបលទ្ធផល',
  'readingDetail': 'លទ្ធផល',
  'cannotEditOthers': 'អ្នកអាចកែប្រែបានតែលទ្ធផលដែលអ្នកបានបញ្ចូលប៉ុណ្ណោះ។',

  // morning reminder (US-17)
  'reminder': 'ការរំលឹកពេលព្រឹក',
  'reminderTime': 'ម៉ោងរំលឹក',
  'reminderHint':
      'ការជូនដំណឹងនឹងមកដល់នៅម៉ោងដែលអ្នកជ្រើសរើស ប្រសិនបើមិនទាន់កត់ត្រាលទ្ធផលថ្ងៃនេះ។',
  'earlier': 'មុន',
  'later': 'ក្រោយ',
};

const Map<String, String> readingsEn = {
  // record
  'recordTitle': 'Record a reading',
  'recordQuestion': 'How do you want to record?',
  'methodPhotoBp': 'Photo of blood pressure monitor',
  'methodPhotoBpHint': 'Fills in SYS, DIA and pulse for you',
  'methodPhotoGlu': 'Photo of glucose meter',
  'methodPhotoGluHint': 'Fills in blood sugar for you',
  'methodManual': 'Type the numbers',
  'methodManualHint': 'Enter the numbers yourself',
  'recordTip':
      'Tip: sit quietly for 5 minutes before measuring blood pressure.',
  'cannotRecord': 'Your role cannot record readings.',

  // form
  'formNew': 'New reading',
  'formEdit': 'Edit reading',
  'formFromPhoto': 'Check the numbers',
  'formFromPhotoHint':
      'Numbers were read from the photo. Check each one against the device screen before saving.',
  'checkThis': 'Please check this number',
  'takenOn': 'Measured',
  'extraFields': 'Other measurements',
  'note': 'Note',
  'notePlaceholder': 'e.g. felt dizzy, forgot medicine',
  'errRange': 'Enter a number from {min} to {max}.',
  'errBpPair': 'Enter both systolic and diastolic.',
  'errSysDia': 'Systolic (top) must be higher than diastolic (bottom).',
  'errEmpty': 'Enter blood pressure or blood sugar.',
  'errFixBelow': 'Please fix the highlighted fields.',
  'outsideNormal':
      'Outside the normal range ({min}–{max}). It will be flagged for your doctor.',
  'saveReading': 'Save reading',
  'saved': 'Reading saved',
  'updated': 'Reading updated',
  'deleted': 'Reading deleted',
  'unitMgdl': 'mg/dL',
  'unitMmol': 'mmol/L',
  'glucoseUnit': 'Unit on your meter',
  'dupTitle': 'Already recorded this morning',
  'dupBody':
      'There is a reading from {time} today. Do you want to replace it, or keep both?',
  'dupReplace': 'Replace it',
  'dupKeepBoth': 'Keep both',
  'discardTitle': 'Discard this reading?',
  'discardBody': 'The numbers you entered will not be saved.',
  'discard': 'Discard',
  'keepEditing': 'Keep editing',
  'method_manual': 'Typed',
  'method_ocr': 'From photo',
  'enteredBy': 'Entered by',
  'photo': 'Photo',

  // history
  'historyTitle': 'History',
  'filterAll': 'All',
  'nDays': '{n} days',
  'filterCustom': 'Custom',
  'readingsCount': '{n} readings',
  'onlyFlagged': 'Only out of range',
  'noResults': 'No readings in this period',
  'deleteConfirmTitle': 'Delete this reading?',
  'deleteConfirmBody':
      'Reading from {date}. You can undo right after deleting.',
  'deleteReading': 'Delete reading',
  'readingDetail': 'Reading',
  'cannotEditOthers': 'You can only edit readings you entered.',

  // morning reminder (US-17)
  'reminder': 'Morning reminder',
  'reminderTime': 'Reminder time',
  'reminderHint':
      'The reminder arrives at your chosen time if today’s reading has not been recorded.',
  'earlier': 'Earlier',
  'later': 'Later',
};
