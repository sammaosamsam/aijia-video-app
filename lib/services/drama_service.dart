import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/video_info.dart';

/// 短剧 API 服务
/// 使用 wwzy.tv 作为主数据源
/// API文档: https://wwzy.tv/api.php/provide/vod
class DramaService {
  // 主API地址 (wwzy.tv)
  static const String _mainApiBase = 'https://wwzy.tv/api.php/provide/vod';
  // 后端地址 (用于列表和认证)
  static const String _backendUrl = 'http://152.32.173.196:100';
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
        Uri.parse('$_backendUrl/api/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': _username,
          'password': _password,
        }),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['ok'] == true) {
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

  /// 获取短剧分类列表（从后端动态加载真实分类）
  static Future<List<Map<String, dynamic>>> getCategories() async {
    await login();
    
    try {
      final response = await http.get(
        Uri.parse('$_backendUrl/api/shortdrama/categories'),
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is List && (data as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(data);
        }
      }
    } catch (e) {
      debugPrint('Get categories from backend error: $e');
    }
    
    // 备用：返回空列表（前端会只显示"全部"选项）
    return [];
  }

  /// 获取短剧列表
  /// [category] 为 type_id 的字符串，如 "1"、"2"，空字符串表示全部（后端自动选主分类）
  static Future<List<VideoInfo>> getDramas({
    int page = 1,
    int pageSize = 20,
    String? category,
    String? keyword,
  }) async {
    await login();

    try {
      // 从后端获取列表
      // category 为空时传 '0'，后端自动查找"短剧"父分类
      final dramaParams = <String, String>{
        'categoryId': (category != null && category.isNotEmpty) ? category : '0',
        'page': page.toString(),
        'size': pageSize.toString(),
      };
      
      final uri = Uri.parse('$_backendUrl/api/shortdrama/list').replace(queryParameters: dramaParams);
      final response = await http.get(
        uri,
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = data['list'] ?? [];
        return _parseDramas(list);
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
      final title = item['name'] ?? item['title'] ?? '未知短剧';
      // 尝试解析集数
      int episodes = 0;
      final epCount = item['episode_count'];
      if (epCount is int) {
        episodes = epCount;
      } else if (epCount is String) {
        episodes = int.tryParse(epCount.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
      }
      // 尝试从 vod_remarks 解析
      if (episodes == 0 && item['vod_remarks'] != null) {
        episodes = int.tryParse(item['vod_remarks'].toString().replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
      }
      
      return VideoInfo(
        id: item['id']?.toString() ?? '',
        title: title,
        source: 'drama',
        sourceName: item['type_name'] ?? '短剧',
        year: item['update_year']?.toString() ?? '',
        cover: item['cover'] ?? item['vod_pic'] ?? '',
        index: 0,
        totalEpisodes: episodes,
        playTime: 0,
        totalTime: 0,
        saveTime: 0,
        searchTitle: title,
      );
    }).toList();
  }

  /// 获取推荐短剧
  static Future<List<VideoInfo>> getRecommendedDramas({int size = 10}) async {
    await login();

    try {
      final uri = Uri.parse('$_backendUrl/api/shortdrama/recommend').replace(
        queryParameters: {'size': size.toString()},
      );
      final response = await http.get(
        uri,
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is List) {
          return _parseDramas(data);
        }
      }
    } catch (e) {
      debugPrint('Get recommended dramas error: $e');
    }
    return [];
  }

  /// 获取短剧详情
  static Future<Map<String, dynamic>?> getDramaDetail(String dramaId) async {
    try {
      // 直接从 wwzy.tv 获取详情（包含播放地址）
      final uri = Uri.parse('$_mainApiBase?ac=detail&ids=$dramaId');
      final response = await http.get(uri).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['list'] != null && (data['list'] as List).isNotEmpty) {
          return data['list'][0];
        }
      }
    } catch (e) {
      debugPrint('Get drama detail error: $e');
    }
    return null;
  }

  /// 获取短剧播放地址
  /// 返回格式: {urls: [...], totalEpisodes: int}
  static Future<Map<String, dynamic>?> getPlayUrls(String dramaId) async {
    try {
      // 直接从 wwzy.tv 获取详情
      final uri = Uri.parse('$_mainApiBase?ac=detail&ids=$dramaId');
      final response = await http.get(uri).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['list'] != null && (data['list'] as List).isNotEmpty) {
          final item = data['list'][0];
          final playUrl = item['vod_play_url'] as String? ?? '';
          
          // 解析播放地址 (格式: 01$url#02$url#...)
          final urls = <Map<String, dynamic>>[];
          if (playUrl.isNotEmpty) {
            final parts = playUrl.split('#');
            for (final part in parts) {
              if (part.contains('\$')) {
                final idxEnd = part.indexOf('\$');
                final idx = part.substring(0, idxEnd).trim();
                final url = part.substring(idxEnd + 1).trim();
                if (url.isNotEmpty) {
                  urls.add({'index': idx, 'url': url});
                }
              }
            }
          }
          
          return {
            'urls': urls,
            'totalEpisodes': urls.length,
            'cover': item['vod_pic'] ?? '',
            'name': item['vod_name'] ?? '',
            'vod_play_from': item['vod_play_from'] ?? '',
          };
        }
      }
    } catch (e) {
      debugPrint('Get play urls error: $e');
    }
    return null;
  }

  /// 获取指定集数的播放地址
  static Future<String?> getPlayUrl(String dramaId, {int episode = 1}) async {
    final playData = await getPlayUrls(dramaId);
    if (playData != null && playData['urls'] != null) {
      final urls = playData['urls'] as List;
      // episode 从1开始，但索引从01, 02...格式
      final episodeStr = episode.toString().padLeft(2, '0');
      for (final item in urls) {
        if ((item['index'] as String).startsWith(episodeStr)) {
          return item['url'] as String;
        }
      }
      // 如果没找到，尝试直接用索引访问
      if (episode <= urls.length) {
        return urls[episode - 1]['url'] as String;
      }
    }
    return null;
  }

  /// 获取所有播放地址
  static Future<List<String>> getAllPlayUrls(String dramaId) async {
    final playData = await getPlayUrls(dramaId);
    if (playData != null && playData['urls'] != null) {
      final urls = playData['urls'] as List;
      return urls.map((e) => e['url'] as String).toList();
    }
    return [];
  }

  /// 搜索短剧
  static Future<List<VideoInfo>> searchDramas(String keyword) async {
    await login();

    try {
      final uri = Uri.parse('$_backendUrl/api/shortdrama/search').replace(
        queryParameters: {'query': keyword, 'page': '1', 'size': '20'},
      );
      final response = await http.get(
        uri,
        headers: _buildHeaders(),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = data['list'] ?? data;
        return _parseDramas(list);
      }
    } catch (e) {
      debugPrint('Search dramas error: $e');
    }
    return [];
  }
}
