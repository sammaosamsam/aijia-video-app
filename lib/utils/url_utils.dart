/// URL 处理工具（兼容 IPv6 服务器地址）
class UrlUtils {
  /// 规范化服务器地址：
  /// - 去除首尾空格与末尾斜杠
  /// - 缺少协议时默认补 http://
  /// - 裸 IPv6 地址（如 2408:8207::1）自动补方括号为 [2408:8207::1]
  ///   （带端口时请写成 [2408:8207::1]:100）
  static String normalizeServerUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return url;

    if (!url.contains('://')) {
      url = 'http://$url';
    }

    final schemeEnd = url.indexOf('://');
    final scheme = url.substring(0, schemeEnd);
    var rest = url.substring(schemeEnd + 3);

    // 分离 authority 与 path
    var path = '';
    final slashIndex = rest.indexOf('/');
    if (slashIndex >= 0) {
      path = rest.substring(slashIndex);
      rest = rest.substring(0, slashIndex);
    }

    // 裸 IPv6 字面量（未加方括号、包含多个冒号且仅由 IPv6 合法字符组成）自动补 []
    final looksLikeBareIpv6 = RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(rest) &&
        ':'.allMatches(rest).length >= 2;
    if (!rest.startsWith('[') && looksLikeBareIpv6) {
      rest = '[$rest]';
    }

    // 去掉末尾斜杠
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    return '$scheme://$rest$path';
  }

  /// 校验服务器地址是否合法（支持 IPv4 / 域名 / IPv6 字面量）
  static bool isValidServerUrl(String raw) {
    if (raw.trim().isEmpty) return false;
    final normalized = normalizeServerUrl(raw);
    final uri = Uri.tryParse(normalized);
    return uri != null && uri.scheme.isNotEmpty && uri.host.isNotEmpty;
  }
}
