# File Share - version 1

Send files between devices on the same Wi-Fi. No internet needed.

## 1. Install the tools (on your Windows laptop)
1. Flutter SDK: https://docs.flutter.dev/get-started/install
2. Android Studio (for the Android app)
3. Visual Studio with "Desktop development with C++" (for the Windows app)
4. Turn on Developer Mode in Windows settings
5. Run `flutter doctor` and fix what it reports

## 2. Create the project
Open a terminal and run:

    flutter create --platforms=android,ios,windows file_share
    cd file_share
    flutter pub add file_picker:^10.3.0 share_plus:^11.0.0 path_provider media_kit media_kit_video media_kit_libs_video photo_manager webview_flutter url_launcher

Copy all the `.dart` files into `lib/`.
Delete `test/widget_test.dart`.

## 3. Permissions
Android: in `android/app/src/main/AndroidManifest.xml`, add this line above `<application`:

    <uses-permission android:name="android.permission.INTERNET"/>

iPhone: in `ios/Runner/Info.plist`, add these lines inside `<dict>`:

    <key>NSLocalNetworkUsageDescription</key>
    <string>Used to send and receive files on your Wi-Fi.</string>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>Used to choose photos and videos to send.</string>

## 4. Run it
- Android: turn on USB debugging, connect the phone, run `flutter run`
- Windows: run `flutter run -d windows` and allow it in the firewall (private network)
- iPhone: copy the project to your Mac, install Flutter and Xcode, open
  `ios/Runner.xcworkspace`, choose your Apple ID under Signing, then run `flutter run`

## 5. Use it
1. Connect both devices to the same Wi-Fi and open the app on both.
2. Tap RECEIVE on one device and SEND on the other. Tap the device, type its PIN, choose files.
   iPhone cannot list nearby devices yet, so type the IP there.
3. A device without the app can open `http://IP:8080` in a browser and send.
4. On phones, tap a received file to save or share it. On Windows, files go to Downloads.

## Limits of version 1
- Keep the receiving app open on screen.
- Transfers are not encrypted. Use it only on your own Wi-Fi.
- Office or guest Wi-Fi may block devices from seeing each other.
- Fix both of the first two security points (encryption and device approval) before publishing.
