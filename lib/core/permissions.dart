import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

Future<bool> requestP2pPermissions() async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
  final status = sdk >= 33
      ? await Permission.nearbyWifiDevices.request()
      : await Permission.locationWhenInUse.request();
  debugPrint('P2P permission: $status');
  return status.isGranted;
}

Future<bool> hasP2pPermissions() async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
  return sdk >= 33
      ? Permission.nearbyWifiDevices.isGranted
      : Permission.locationWhenInUse.isGranted;
}

Future<bool> requestNotificationPermission() async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  return (await Permission.notification.request()).isGranted;
}

Future<bool> hasNotificationPermission() async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  return Permission.notification.isGranted;
}