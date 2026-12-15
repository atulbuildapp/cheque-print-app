# चेक प्रिंट (Cheque Print) APK

चेक पर तारीख, पाने वाले का नाम, रकम (शब्दों + अंकों में) और A/c Payee क्रॉस print करने वाला app।
कोई भी printer चलेगा (WiFi, USB-OTG, Mopria, HP, Epson, Canon, Brother...), रंगीन printer भी।

## APK कैसे बनेगा (मुफ़्त, GitHub से)

1. github.com पर नई repository बनाइए (जैसे `cheque-print`).
2. इस ज़िप की **सारी फ़ाइलें और फ़ोल्डर** (`lib`, `.github`, `pubspec.yaml`, `.gitignore`) repository में upload कीजिए।
   - `.github/workflows/build.yml` सही फ़ोल्डर में होनी चाहिए, तभी APK अपने-आप बनेगा।
3. Repository में **Actions** टैब खोलिए → **Build APK** → **Run workflow**।
4. 5–8 मिनट बाद run खुलकर नीचे **Artifacts → cheque-print-apk** से APK डाउनलोड कीजिए (ज़िप में आएगा, खोलकर `app-release.apk` install कीजिए)।

## पहली बार इस्तेमाल (Calibration, बस एक बार)

1. App में ऊपर दाएँ **Calibration (⚙)** खोलिए।
2. अपने बैंक के चेक का असली नाप (चौड़ाई × ऊँचाई, mm में) भरिए।
3. मुख्य स्क्रीन पर **टेस्ट प्रिंट** दबाइए, पहले **सादे काग़ज़** पर print कीजिए (Scale 100% / Actual size)।
4. सादा काग़ज़ असली चेक के ऊपर रखकर रोशनी में देखिए, जो भी खाना खिसका हो उसे Calibration में **+ / −** से ठीक कीजिए (ऊपर preview उसी समय बदलता है)।
5. ठीक बैठ जाए तो **नई प्रोफ़ाइल** में बैंक/printer का नाम देकर सहेज लीजिए। हर बैंक की अलग प्रोफ़ाइल बन सकती है।

## Print करते समय

- Print dialog में **Colour = Black & white**, **Scale = 100% / Actual size**, काग़ज़ = Custom/Cheque size।
- अगर आपका printer सिर्फ़ A4 मानता है: Calibration में **A4 काग़ज़ पर print** चालू कीजिए और चेक A4 पर जहाँ रखा हो वह जगह (बाएँ/ऊपर से mm) भर दीजिए।
- हर printer की कागज़ खींचने की आदत अलग होती है, इसलिए हर printer के लिए एक बार Calibration ज़रूरी है।

## Fixed build (minimal safety updates)

This fixed copy keeps the original app flow, UI, cheque layout, PDF generation,
calibration controls, print dialog, and GitHub Actions workflow unchanged.
Only three targeted safeguards were added:

- Amount validation rejects more than two paise digits instead of silently truncating them.
- Malformed comma/decimal formats and amounts above INR 999,999,999,999 are rejected.
- Duplicate bank/printer profile names are blocked (case-insensitive); existing profiles are not overwritten.

The original ZIP is not modified. Flutter/Dart were unavailable in the editing
workspace, so this archive has been structurally checked but not compiled or
APK-tested. Run the included GitHub Actions workflow to perform the real build.
