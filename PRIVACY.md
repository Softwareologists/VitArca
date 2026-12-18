# WellStrand Privacy Policy

Effective date: 17 December 2026

WellStrand is a health record app published by Softwareologists. WellStrand stores your health records only on your device, and the developer never receives them. The app has no accounts, no analytics, no advertising and no tracking.

## Data the app handles

| Data | Where it is stored | Who receives it |
|---|---|---|
| Lab results, health measurements and profiles you enter or import | An encrypted database on your device | Nobody, unless you use one of the optional features below |
| Lab report PDFs you import | Your device, while WellStrand reads them | Nobody |
| Health Connect data (heart rate, blood pressure, weight, steps, blood glucose, oxygen saturation, respiratory rate) | The encrypted database on your device | Nobody, unless you use one of the optional features below |
| Heart rhythm data from Health Connect or Apple Health (resting heart rate, heart rate variability) | The encrypted database on your device | Nobody, unless you use one of the optional features below |
| Sleep and exercise sessions from Health Connect or Apple Health | The encrypted database on your device | Nobody, unless you use one of the optional features below |
| Body measurements from Health Connect or Apple Health (height, body fat) | The encrypted database on your device | Nobody, unless you use one of the optional features below |
| Menstrual cycle data from Health Connect or Apple Health (period start dates), only if you turn it on | The encrypted database on your device; used only to show the cycle day next to hormone and iron results; never shared or exported; included only in your encrypted backup | Nobody |
| PIN and app lock settings | Encrypted with the Android Keystore on your device | Nobody |

## Optional features that send data off your device

Each feature below that is available is off until you turn it on. Each one sends data only to the service you choose.

| Feature | What is sent | Where it goes |
|---|---|---|
| Cloud AI extraction | Not available in this version of WellStrand. | Nobody |
| On-device AI model download | A download request only; no health data. WellStrand requests the model file from Hugging Face after you choose Download now or Wait for Wi-Fi. | Hugging Face, which hosts the model files |
| Sharing and export | The doctor summary PDF, the visit preparation PDF (which contains your notes) or the FHIR file you create | The app or person you choose in the Android share sheet |
| QR transfer | The records you select, shown on screen as a sequence of QR codes, without encryption | The phone that scans them; no server is involved |

## Health Connect

WellStrand reads the Health Connect data types you grant and saves them in the profile you select. WellStrand writes to Health Connect only the data types you enable for export. WellStrand does not use Health Connect data for advertising, does not sell it, and does not transfer it to anyone, except through the optional features above when you turn them on. You can revoke Health Connect permissions at any time in the Health Connect settings.

WellStrand's use of information received from Health Connect follows the [Health Connect Permissions policy](https://support.google.com/googleplay/android-developer/answer/12991134), including its Limited Use requirements.

## Text recognition

WellStrand reads scanned report pages with Google ML Kit text recognition, which runs on your device. ML Kit does not send the page images or the recognized text to Google. ML Kit may send Google anonymous usage and performance metrics, as described in the [ML Kit terms](https://developers.google.com/ml-kit/terms).

## Deleting your data

Uninstalling WellStrand deletes every record stored on your device. You can delete a single profile inside the app. Backup files you saved are yours to delete wherever you stored them. Report text sent to an AI provider is kept under that provider's policy, so ask that provider to delete it.

## Children

WellStrand is not directed at children under 13. A parent can keep a child's records in a separate profile on the parent's own device.

## Changes to this policy

A change to this policy will be published at this address with a new effective date.

## Contact

Report questions or concerns on the [WellStrand issue tracker](https://github.com/Softwareologists/WellStrand/issues), or email [softwareologists@gmail.com](mailto:softwareologists@gmail.com).
