import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
/// Configured for project `tarumt-fyp-firebase`.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return android;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDijVj2Ulo8TcAhgIOYlGvOa8byxvA4dzM',
    appId: '1:602848153484:android:74d09fd7ff3b3037b190a9',
    messagingSenderId: '602848153484',
    projectId: 'tarumt-fyp-firebase',
    authDomain: 'tarumt-fyp-firebase.firebaseapp.com',
    storageBucket: 'tarumt-fyp-firebase.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDijVj2Ulo8TcAhgIOYlGvOa8byxvA4dzM',
    appId: '1:602848153484:android:74d09fd7ff3b3037b190a9',
    messagingSenderId: '602848153484',
    projectId: 'tarumt-fyp-firebase',
    storageBucket: 'tarumt-fyp-firebase.firebasestorage.app',
  );
}

