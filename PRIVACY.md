# VitArca Privacy Policy

Effective date: 17 December 2026

VitArca is a health record app published by Softwareologists. VitArca stores your health records only on your device, and the developer never receives them. The app has no accounts, no analytics, no advertising and no tracking.

## Data the app handles

| Data | Where it is stored | Who receives it |
|---|---|---|
| Lab results, health measurements and profiles you enter or import | An encrypted database on your device | Nobody, unless you use one of the optional features below |
| Lab report PDFs you import | Your device, while VitArca reads them | Nobody, unless you turn on cloud AI extraction |
| Health Connect data (heart rate, blood pressure, weight, steps, blood glucose, oxygen saturation, respiratory rate) | The encrypted database on your device | Nobody, unless you use one of the optional features below |
| PIN and app lock settings | Encrypted with the Android Keystore on your device | Nobody |

## Optional features that send data off your device

Each feature below is off until you turn it on. Each one sends data only to the service you choose.

| Feature | What is sent | Where it goes |
|---|---|---|
| Google Drive backup | An encrypted backup file, which only your backup password can open | The app's private folder in your own Google Drive |
| Cloud AI extraction | The text of the lab report pages you import, including any name, address, phone number, date of birth or patient number printed on them, the PDF's file name, and test names, units and candidate codes when VitArca asks for help matching results | The AI provider you configure with your own API key, such as OpenAI or Google Gemini, under that provider's privacy policy |
| On-device AI model download | A download request only; no health data | Hugging Face, which hosts the model files |
| Sharing and export | The doctor summary PDF or FHIR file you create | The app or person you choose in the Android share sheet |
| QR transfer | The records you select, shown on screen as a sequence of QR codes, without encryption | The phone that scans them; no server is involved |

## Health Connect

VitArca reads the Health Connect data types you grant and saves them in the profile you select. VitArca writes to Health Connect only the data types you enable for export. VitArca does not use Health Connect data for advertising, does not sell it, and does not transfer it to anyone, except through the optional features above when you turn them on. You can revoke Health Connect permissions at any time in the Health Connect settings.

VitArca's use of information received from Health Connect follows the [Health Connect Permissions policy](https://support.google.com/googleplay/android-developer/answer/12991134), including its Limited Use requirements.

## Text recognition

VitArca reads scanned report pages with Google ML Kit text recognition, which runs on your device. ML Kit does not send the page images or the recognized text to Google. ML Kit may send Google anonymous usage and performance metrics, as described in the [ML Kit terms](https://developers.google.com/ml-kit/terms).

## Deleting your data

Uninstalling VitArca deletes every record stored on your device. You can delete a single profile inside the app. You can delete Google Drive backups from the app's cloud backup screen, or with "Delete hidden app data" next to VitArca under Manage apps in Google Drive settings. Report text sent to an AI provider is kept under that provider's policy, so ask that provider to delete it.

## Children

VitArca is not directed at children under 13. A parent can keep a child's records in a separate profile on the parent's own device.

## Changes to this policy

A change to this policy will be published at this address with a new effective date.

## Contact

Report questions or concerns on the [VitArca issue tracker](https://github.com/Softwareologists/VitArca/issues), or email [softwareologists@gmail.com](mailto:softwareologists@gmail.com).
