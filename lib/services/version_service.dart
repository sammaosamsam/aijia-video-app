import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 版本检查结果状态
enum VersionCheckStatus {
  /// 已是最新版本（确实成功拿到了版本信息）
  upToDate,

  /// 发现新版本
  updateAvailable,

  /// 所有版本源都请求失败（网络/限流/解析异常）
  networkError,
}

class VersionCheckResult {
  final VersionCheckStatus status;
  final VersionInfo? info;
  final String message;

  const VersionCheckResult._(this.status, this.info, this.message);

  bool get hasUpdate =>
      status == VersionCheckStatus.updateAvailable && info != null;

  bool get isNetworkError => status == VersionCheckStatus.networkError;

  factory VersionCheckResult.upToDate(VersionInfo? info) =>
      VersionCheckResult._(VersionCheckStatus.upToDate, info, '当前已是最新版本');

  factory VersionCheckResult.updateAvailable(VersionInfo info) =>
      VersionCheckResult._(VersionCheckStatus.updateAvailable, info, '');

  factory VersionCheckResult.networkError(String message) =>
      VersionCheckResult._(VersionCheckStatus.networkError, null, message);
}

class VersionService {
  static const String githubRepoUrl =
      'https://github.com/sammaosamsam/aijia-video-app';
  static const String githubApiUrl =
      'https://api.github.com/repos/sammaosamsam/aijia-video-app/releases/latest';

  /// 备用版本源（按顺序尝试）：
  /// 1. GitHub 最新 Release 的 version.json 资产（跟随 latest 重定向，始终最新）
  /// 2. jsDelivr CDN 上的仓库 version.json（国内访问通常比 api.github.com 稳）
  /// 3. raw.githubusercontent.com 上的 version.json
  static const String latestVersionJsonUrl =
      '$githubRepoUrl/releases/latest/download/version.json';
  static const List<String> fallbackVersionJsonUrls = [
    'https://cdn.jsdelivr.net/gh/sammaosamsam/aijia-video-app@main/version.json',
    'https://fastly.jsdelivr.net/gh/sammaosamsam/aijia-video-app@main/version.json',
    'https://raw.githubusercontent.com/sammaosamsam/aijia-video-app/main/version.json',
  ];

  static const Duration _timeout = Duration(seconds: 7);
  static const String _lastCheckKey = 'last_version_check';
  static const String _dismissedVersionKey = 'dismissed_version';

  /// 检查是否有新版本（兼容旧调用：失败/无更新都返回 null）
  static Future<VersionInfo?> checkForUpdate() async {
    final result = await checkForUpdateDetailed();
    return result.hasUpdate ? result.info : null;
  }

  /// 带状态的版本检查：区分「已是最新」「有新版本」「网络失败」
  static Future<VersionCheckResult> checkForUpdateDetailed() async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version;

    final sources = <Future<VersionInfo?> Function()>[
      () => _fetchFromGithubApi(currentVersion),
      () => _fetchFromVersionJson(latestVersionJsonUrl, currentVersion),
      for (final url in fallbackVersionJsonUrls)
        () => _fetchFromVersionJson(url, currentVersion),
    ];

    Object? lastError;
    for (final fetch in sources) {
      try {
        final info = await fetch();
        if (info != null) {
          if (_isNewerVersion(info.currentVersion, info.latestVersion)) {
            return VersionCheckResult.updateAvailable(info);
          }
          return VersionCheckResult.upToDate(info);
        }
      } catch (e) {
        lastError = e;
        // 继续尝试下一个版本源
      }
    }

    print('检查版本更新失败（所有源均不可用）: $lastError');
    return VersionCheckResult.networkError('无法连接更新服务器，请检查网络后重试');
  }

  /// 源 1：GitHub Releases API
  static Future<VersionInfo?> _fetchFromGithubApi(String currentVersion) async {
    final response = await http.get(
      Uri.parse(githubApiUrl),
      headers: {'Accept': 'application/vnd.github.v3+json'},
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('GitHub API 返回 ${response.statusCode}');
    }

    final data = json.decode(response.body);
    if (data is! Map<String, dynamic>) {
      throw Exception('GitHub API 返回格式异常');
    }

    final tagName = (data['tag_name'] as String?) ?? '';
    final latestVersion = _normalizeVersion(tagName);
    if (latestVersion.isEmpty) {
      throw Exception('GitHub API 未返回版本号');
    }

    String? downloadUrl;
    final assets = data['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map &&
            (asset['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
          downloadUrl = asset['browser_download_url'] as String?;
          if (downloadUrl != null) break;
        }
      }
    }

    return VersionInfo(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      releaseNotes: (data['body'] as String?) ?? '',
      downloadUrl: downloadUrl ?? _defaultDownloadUrl(latestVersion),
      releaseUrl: _defaultReleaseUrl(latestVersion),
    );
  }

  /// 源 2/3：静态 version.json
  static Future<VersionInfo?> _fetchFromVersionJson(
      String url, String currentVersion) async {
    final response = await http.get(
      Uri.parse(url),
      headers: {'Accept': 'application/json'},
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('version.json 返回 ${response.statusCode}');
    }

    final data = json.decode(response.body);
    if (data is! Map<String, dynamic>) {
      throw Exception('version.json 格式异常');
    }

    final rawVersion = (data['latest_version'] ??
            data['tag_name'] ??
            data['version'] ??
            '') as String;
    final latestVersion = _normalizeVersion(rawVersion);
    if (latestVersion.isEmpty) {
      throw Exception('version.json 未包含版本号');
    }

    final downloadUrl = (data['download_url'] as String?)?.trim();
    final releaseUrl = (data['release_url'] as String?)?.trim();

    return VersionInfo(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      releaseNotes: ((data['release_notes'] ?? data['body'] ?? '') as String),
      downloadUrl: (downloadUrl != null && downloadUrl.isNotEmpty)
          ? downloadUrl
          : _defaultDownloadUrl(latestVersion),
      releaseUrl: (releaseUrl != null && releaseUrl.isNotEmpty)
          ? releaseUrl
          : _defaultReleaseUrl(latestVersion),
    );
  }

  static String _normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) v = v.substring(1);
    return v;
  }

  /// 默认 APK 下载地址
  static String defaultDownloadUrl(String version) =>
      _defaultDownloadUrl(_normalizeVersion(version));

  static String _defaultDownloadUrl(String version) =>
      '$githubRepoUrl/releases/download/v$version/aijia-video-v$version.apk';

  static String _defaultReleaseUrl(String version) =>
      '$githubRepoUrl/releases/tag/v$version';

  /// 获取 GitHub Release 页面 URL
  static String getReleaseUrl(String version) =>
      _defaultReleaseUrl(_normalizeVersion(version));

  /// 比较版本号，判断是否有新版本
  static bool _isNewerVersion(String current, String latest) {
    final currentParts = _parseVersion(current);
    final latestParts = _parseVersion(latest);

    final len = currentParts.length > latestParts.length
        ? currentParts.length
        : latestParts.length;
    for (int i = 0; i < len; i++) {
      final currentPart = i < currentParts.length ? currentParts[i] : 0;
      final latestPart = i < latestParts.length ? latestParts[i] : 0;
      if (latestPart > currentPart) return true;
      if (latestPart < currentPart) return false;
    }
    return false;
  }

  static List<int> _parseVersion(String version) {
    return _normalizeVersion(version).split('.').map((part) {
      final digits = RegExp(r'\d+').firstMatch(part)?.group(0);
      return int.tryParse(digits ?? '') ?? 0;
    }).toList();
  }

  /// 检查是否应该显示更新提示（避免频繁提示）
  static Future<bool> shouldShowUpdatePrompt(String version) async {
    final prefs = await SharedPreferences.getInstance();

    // 检查用户是否已忽略此版本
    final dismissedVersion = prefs.getString(_dismissedVersionKey);
    if (dismissedVersion == version) {
      return false;
    }

    // 检查上次检查时间（每天最多提示一次）
    final lastCheck = prefs.getInt(_lastCheckKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final dayInMs = 24 * 60 * 60 * 1000;

    if (now - lastCheck < dayInMs) {
      return false;
    }

    // 更新最后检查时间
    await prefs.setInt(_lastCheckKey, now);
    return true;
  }

  /// 标记用户已忽略某个版本
  static Future<void> dismissVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedVersionKey, version);
  }

  /// 清除忽略记录（用于测试或重置）
  static Future<void> clearDismissedVersion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_dismissedVersionKey);
  }
}

class VersionInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String releaseUrl;

  VersionInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    String? downloadUrl,
    String? releaseUrl,
  })  : downloadUrl =
            downloadUrl ?? VersionService.defaultDownloadUrl(latestVersion),
        releaseUrl = releaseUrl ?? VersionService.getReleaseUrl(latestVersion);
}
