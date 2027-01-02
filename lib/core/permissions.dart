import 'package:permission_handler/permission_handler.dart';

/// 每次进入应用都检查通知权限；未授权就发起申请。
/// 已永久拒绝时 request() 不会再弹系统框，返回状态供上层提示。
Future<PermissionStatus> ensureNotificationPermission() async {
  final status = await Permission.notification.status;
  if (status.isGranted) return status;
  return Permission.notification.request();
}
