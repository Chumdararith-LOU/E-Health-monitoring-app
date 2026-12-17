// OCR camera & fallback strings for the mobile app (Owner: Phak).
// Covers screens/record/ocr_screen.dart.

const Map<String, String> ocrKm = {
  'bpDemoWarning': 'លេខសម្ពាធឈាមគឺជាទិន្នន័យសាកល្បង។ សូមវាយលេខដោយខ្លួនឯងសម្រាប់លទ្ធផលពិត។',
  'ocrTitleBp': 'ថតឧបករណ៍វាស់សម្ពាធ',
  'ocrTitleGlu': 'ថតឧបករណ៍វាស់ជាតិស្ករ',
  'ocrHowTo': 'របៀបថតរូបឲ្យច្បាស់',
  'ocrTip1': 'កាន់ទូរស័ព្ទឲ្យត្រង់ពីលើអេក្រង់',
  'ocrTip2': 'ត្រូវឲ្យលេខទាំងអស់នៅក្នុងរូប',
  'ocrTip3': 'ជៀសវាងពន្លឺចាំងពីភ្លើង ឬព្រះអាទិត្យ',
  'openCamera': 'បើកកាមេរ៉ា',
  'chooseGallery': 'ជ្រើសរូបពីវិចិត្រសាល',
  'demoPhotoClear': 'ប្រើរូបសាកល្បង (ច្បាស់)',
  'demoPhotoBlurry': 'ប្រើរូបសាកល្បង (ព្រិល)',
  'demoOcrNote': 'រូបសាកល្បង៖ លេខត្រូវបានបង្កើតដើម្បីសាកល្បងដំណើរការ។ រូបថតឧបករណ៍ពិត ត្រូវបានអាននៅលើទូរស័ព្ទ។',
  'reading': 'កំពុងអានលេខ…',
  'ocrFailTitle': 'យើងមិនអាចអានលេខបានទេ',
  'ocrFailBody': 'រូបថតមិនច្បាស់គ្រប់គ្រាន់។ សូមវាយលេខ ដោយមើលរូបថត។',
  'typeInstead': 'វាយលេខដោយខ្លួនឯង',
  'retakePhoto': 'ថតរូបម្តងទៀត',
  'cameraDenied': 'មិនបានអនុញ្ញាតកាមេរ៉ាទេ។ អ្នកនៅតែអាចវាយលេខបាន។',
  // OCR spike (#70), shown in debug builds only.
  'ocrBenchTitle': 'ការធ្វើតេស្ត OCR (សម្រាប់អ្នកអភិវឌ្ឍន៍)',
  'ocrBenchNote': 'ជ្រើសរូបថតឧបករណ៍វាស់ជាតិស្ករ (glu_01.jpg …)។ កម្មវិធីអានរូបទាំងអស់ ហើយចែករំលែកឯកសារ tokens_mlkit.jsonl សម្រាប់ bench.py។',
  'ocrBenchPick': 'ជ្រើសរូបថតសម្រាប់ការធ្វើតេស្ត',
  'ocrBenchDone': 'បានអានរូបថត {n}។',
};

const Map<String, String> ocrEn = {
  'bpDemoWarning': 'Blood pressure photos return simulated numbers. Type the values to record your own reading.',
  'ocrTitleBp': 'Photo of BP monitor',
  'ocrTitleGlu': 'Photo of glucose meter',
  'ocrHowTo': 'How to take a good photo',
  'ocrTip1': 'Hold the phone straight above the screen',
  'ocrTip2': 'Make sure all numbers are inside the photo',
  'ocrTip3': 'Avoid glare from lights or the sun',
  'openCamera': 'Open camera',
  'chooseGallery': 'Choose from gallery',
  'demoPhotoClear': 'Use demo photo (clear)',
  'demoPhotoBlurry': 'Use demo photo (blurry)',
  'demoOcrNote': 'Demo photos: the numbers are simulated so you can test the flow. Real photos of the devices are read on the phone.',
  'reading': 'Reading the numbers…',
  'ocrFailTitle': 'We could not read the numbers',
  'ocrFailBody': 'The photo is not clear enough. Please type the numbers while looking at the photo.',
  'typeInstead': 'Type the numbers',
  'retakePhoto': 'Take another photo',
  'cameraDenied': 'Camera permission was not given. You can still type the numbers.',
  // OCR spike (#70), shown in debug builds only.
  'ocrBenchTitle': 'OCR benchmark (developers)',
  'ocrBenchNote': 'Pick the glucose meter photos (glu_01.jpg …). The app reads them all and shares tokens_mlkit.jsonl for bench.py.',
  'ocrBenchPick': 'Pick photos for the benchmark',
  'ocrBenchDone': 'Read {n} photos.',
};
