import '../data_broker.dart';

class RemoteAccessConfig {
  const RemoteAccessConfig({
    this.enabled = false,
    this.password = '',
    this.publicOrigin = '',
    this.allowTransmit = false,
  });

  final bool enabled;
  final String password;
  final String publicOrigin;
  final bool allowTransmit;

  static RemoteAccessConfig get current => RemoteAccessConfig(
    enabled: DataBroker.getValue<int>(0, 'webServerRemoteEnabled', 0) == 1,
    password: DataBroker.getValue<String>(0, 'webServerPassword', '') ?? '',
    publicOrigin:
        DataBroker.getValue<String>(0, 'webServerPublicOrigin', '') ?? '',
    allowTransmit:
        DataBroker.getValue<int>(0, 'webServerAllowTransmit', 0) == 1,
  );

  static String? validateOrigin(String value) {
    if (value.trim().isEmpty) return null;
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return '请输入 HTTPS 网站源地址，例如 https://radio.example.com';
    }
    return null;
  }

  String? get validationError {
    if (!enabled) return null;
    if (password.length < 12) return '远程访问密码至少需要 12 个字符';
    return validateOrigin(publicOrigin);
  }

  String? get externalOrigin => publicOrigin.trim().isEmpty
      ? null
      : Uri.parse(publicOrigin.trim()).origin;
}
