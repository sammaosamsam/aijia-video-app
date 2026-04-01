import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/video_info.dart';

/// 短剧 API 服务
/// 后端地址: http://mtv.12222222.xyz
/// 账号: sanmao 密码: 5861520aa
class DramaService {
  static const String _baseUrl = 'http://mtv.12222222.xyz';
  static const Duration _timeout = Duration(seconds: 30);

  // 用户凭证
  static const String _username = 'sanmao';
  static const String _password = '5861520aa';

  static String? _authCookies;

  /// 登录获取认证
  static Future<bool> login() async {
    if (_authCookies != null) {
      return true;
    }

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': _username,
          'password': _password,
        }),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 0 || data['code'] == 200) {
          // 保存 cookies
          final cookies = response.headers['set-cookie'];
          if (cookies != null) {
            _authCookies = cookies;
          }
          return true;
        }
      }
    } catch (e) {
      debugPrint('Drama login error: $e');
    }
    return false;
  }

  /// 获取 headers
  static Map<String, String> _buildHeaders() {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (_authCookies != null) {
      headers['Cookie'] = _authCookies!;
    }
    return headers;
  }

  /// 获取短剧分类列表
  static Future<List<Map<String, dynamic>>> getCategories() async {
    await login();
    
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/categories'),
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 0 || data['code'] == 200) {
          return List<Map<String, dynamic>>.from(data['data'] ?? []);
        }
      }
    } catch (e) {
      debugPrint('Get categories error: $e');
    }
    return [];
  }

  /// 获取短剧列表
  static Future<List<VideoInfo>> getDramas({
    int page = 1,
    int pageSize = 20,
    String? category,
    String? keyword,
  }) async {
    await login();

    try {
      final queryParams = <String, String>{
        'page': page.toString(),
        'pageSize': pageSize.toString(),
      };
      if (category != null && category.isNotEmpty) {
        queryParams['category'] = category;
      }
      if (keyword != null && keyword.isNotEmpty) {
        queryParams['keyword'] = keyword;
      }

      final uri = Uri.parse('$_baseUrl/api/dramas').replace(queryParameters: queryParams);
      final response = await http.get(
        uri,
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 0 || data['code'] == 200) {
          final list = data['data']?['list'] ?? data['data'] ?? [];
          return _parseDramas(list);
        }
      }
    } catch (e) {
      debugPrint('Get dramas error: $e');
    }
    return [];
  }

  /// 解析短剧数据
  static List<VideoInfo> _parseDramas(dynamic listData) {
    if (listData is! List) return [];
    
    return listData.map((item) {
      final title = item['title'] ?? item['name'] ?? '未知短剧';
      return VideoInfo(
        id: item['id']?.toString() ?? '',
        title: title,
        source: 'drama',
        sourceName: '短剧',
        year: item['year']?.toString() ?? item['update_year']?.toString() ?? '',
        cover: item['cover'] ?? item['thumb'] ?? item['poster'] ?? '',
        index: 0,
        totalEpisodes: item['episodes'] ?? item['total_episodes'] ?? 0,
        playTime: 0,
        totalTime: 0,
        saveTime: 0,
        searchTitle: title,
      );
    }).toList();
  }

  /// 获取短剧详情
  static Future<Map<String, dynamic>?> getDramaDetail(String dramaId) async {
    await login();

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/drama/$dramaId'),
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 0 || data['code'] == 200) {
          return data['data'];
        }
      }
    } catch (e) {
      debugPrint('Get drama detail error: $e');
    }
    return null;
  }

  /// 获取短剧播放地址
  static Future<String?> getPlayUrl(String dramaId, {int episode = 1}) async {
    await login();

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/play/$dramaId?episode=$episode'),
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 0 || data['code'] == 200) {
          return data['data']?['url'] ?? data['url'];
        }
      }
    } catch (e) {
      debugPrint('Get play url error: $e');
    }
    return null;
  }

  /// 搜索短剧
  static Future<List<VideoInfo>> searchDramas(String keyword) async {
    return getDramas(keyword: keyword);
  }
}
