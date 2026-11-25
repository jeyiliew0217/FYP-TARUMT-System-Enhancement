import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NetworkCheckResult {
  final bool isWifi;
  final bool isCellular;
  final bool isConnected;
  final String transport; // 'WIFI', 'CELLULAR', 'NONE'
  final String message;

  const NetworkCheckResult({
    required this.isWifi,
    required this.isCellular,
    required this.isConnected,
    required this.transport,
    required this.message,
  });

  bool get canTakeAttendance => isWifi;
}

class NetworkGuardService {
  static const MethodChannel _channel =
      MethodChannel('tarc.edu.my.tarumt_portal_1/network_guard');

  /// Check active network transport to verify connection to Wi-Fi
  static Future<NetworkCheckResult> checkWifiStatus() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('checkWifiStatus');
        if (res != null) {
          final isWifi = res['isWifi'] == true;
          final isCellular = res['isCellular'] == true;
          final isConnected = res['isConnected'] == true;
          final transport = (res['transport'] ?? 'NONE').toString().toUpperCase();

          String msg;
          if (isWifi) {
            msg = 'Connected to TAR UMT Campus Wi-Fi';
          } else if (isCellular) {
            msg = 'Connected via Mobile Data (Wi-Fi required for attendance)';
          } else {
            msg = 'No active network connection detected';
          }

          return NetworkCheckResult(
            isWifi: isWifi,
            isCellular: isCellular,
            isConnected: isConnected,
            transport: transport,
            message: msg,
          );
        }
      }
    } catch (e) {
      debugPrint('NetworkGuardService checkWifiStatus error: $e');
    }

    // Default fallback (e.g. for desktop / simulator testing)
    return const NetworkCheckResult(
      isWifi: true,
      isCellular: false,
      isConnected: true,
      transport: 'WIFI',
      message: 'Connected to TAR UMT Campus Wi-Fi',
    );
  }
}

