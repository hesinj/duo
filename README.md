<p align="center">
  <img src="docs/images/duo-logo.svg" width="112" alt="Duo logo">
</p>

<h1 align="center">Duo · دوو</h1>

<p align="center"><b>Your Android phone's calls, texts, contacts and call history on your iPhone or a second Android
phone, over an end-to-end encrypted Bluetooth link. No server, no account.</b></p>

<p align="center">Developed by <b>Hesam Nejati</b> · Based on <a href="https://github.com/amirwmr/tether">Tether</a> (MIT)</p>

<div dir="rtl" lang="fa">

**دوو** تماس‌ها، پیامک‌ها، مخاطبین و تاریخچهٔ تماس گوشی اندرویدیِ سیم‌کارت‌دار را روی آیفون یا یک گوشی اندرویدی دیگر
می‌آورد؛ از راه بلوتوث، با رمزنگاری سرتاسری، بدون سرور و بدون حساب کاربری.

- گوشی سیم‌کارت‌دار در کیف می‌ماند و آیفون زنگ می‌خورد، شماره می‌گیرد و پیامک می‌فرستد.
- کپی رمز یک‌بارمصرف، کدهای USSD (مثل `*141#`)، دو سیم‌کارت، پیدا کردن گوشی، پیامک زمان‌بندی‌شده.
- **تازه در دوو:** ظاهر جدید با تم روشن و تیره، تاریخ شمسی در رابط فارسی، صفحهٔ «دربارهٔ دوو».

ساخته‌شده توسط **حسام نجاتی** · بر پایهٔ پروژهٔ متن‌باز [Tether](https://github.com/amirwmr/tether) (مجوز MIT)

</div>

## What is new in Duo

- **New look:** violet brand colors, a real light theme next to the dark one (follows the phone), gradient buttons,
  softer cards, and the Duo logo for the app icon, notifications and home screen.
- **Persian calendar:** with the app in Persian, day headers and scheduled-text dates use the Solar Hijri calendar.
- **About Duo:** a screen with the version, the developer, the original project and the licences.
- **Own identity:** its own Android package names (`com.hesamnejati.duo`, `com.hesamnejati.duo.client`) and iOS
  bundle id, so Duo installs next to Tether instead of over it.
- **Updates:** the in-app updater no longer pulls Tether's releases; it is off until you set your own GitHub
  repository (`duo.updateRepo` in `android/local.properties`).

Everything else (the protocol, call handling, SMS, contacts, encryption) is Tether's and works the same way; the
original documentation is in [docs/TETHER-README.md](docs/TETHER-README.md) and the [docs](docs) folder.

## Build

Android (JDK 17, Android SDK 36):

```sh
cd android
./gradlew :app:assembleDebug :client:assembleDebug
```

The SIM phone's app is `android/app/build/outputs/apk/debug/app-debug.apk`, the second-phone client
`android/client/build/outputs/apk/debug/client-debug.apk`. Networks that cannot reach Google's servers can set
`tether.googleMavenMirror=<url>` in `android/local.properties`.

iPhone: open `ios/Tether.xcodeproj` in Xcode on a Mac, set your team in `ios/Config/Local.xcconfig`, and run.

## Licence

MIT. Duo is a modified version of Tether: Copyright (c) 2026 The Tether authors, and the changes in Duo
Copyright (c) 2026 Hesam Nejati. See [LICENSE](LICENSE) and [NOTICE](NOTICE) for the libraries used.
