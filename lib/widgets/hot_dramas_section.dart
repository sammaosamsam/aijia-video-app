import 'package:flutter/material.dart';
import '../models/play_record.dart';
import '../models/video_info.dart';
import '../services/drama_service.dart';
import 'recommendation_section.dart';
import 'video_menu_bottom_sheet.dart';

/// 热门短剧组件
class HotDramasSection extends StatefulWidget {
  final Function(PlayRecord)? onDramaTap;
  final VoidCallback? onMoreTap;
  final Function(VideoInfo, VideoMenuAction)? onGlobalMenuAction;
  /// 视频列表加载完成后的回调
  final Function(List<VideoInfo>)? onVideosLoaded;

  const HotDramasSection({
    super.key,
    this.onDramaTap,
    this.onMoreTap,
    this.onGlobalMenuAction,
    this.onVideosLoaded,
  });

  @override
  State<HotDramasSection> createState() => _HotDramasSectionState();

  /// 静态方法：刷新热门短剧数据
  static Future<void> refreshHotDramas() async {
    await _HotDramasSectionState._currentInstance?._loadHotDramas();
  }
}

class _HotDramasSectionState extends State<HotDramasSection> {
  List<VideoInfo> _dramas = [];
  bool _isLoading = true;
  bool _hasError = false;
  
  // 静态变量存储当前实例
  static _HotDramasSectionState? _currentInstance;

  @override
  void initState() {
    super.initState();
    // 设置当前实例
    _currentInstance = this;
    _loadHotDramas();
  }

  /// 加载热门短剧
  Future<void> _loadHotDramas() async {
    try {
      setState(() {
        _isLoading = true;
        _hasError = false;
      });

      // 调用 DramaService 获取推荐短剧
      final result = await DramaService.getRecommendedDramas(size: 8);

      if (result.isNotEmpty) {
        setState(() {
          _dramas = result;
          _isLoading = false;
        });
        // 通知父组件视频列表已加载
        widget.onVideosLoaded?.call(_dramas);
      } else {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    // 清除当前实例引用
    if (_currentInstance == this) {
      _currentInstance = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RecommendationSection(
      title: '热门短剧',
      moreText: '查看更多 >',
      onMoreTap: widget.onMoreTap,
      videoInfos: _dramas,
      onItemTap: (videoInfo) {
        // 转换为PlayRecord用于回调
        final playRecord = PlayRecord(
          id: videoInfo.id,
          source: videoInfo.source,
          title: videoInfo.title,
          sourceName: videoInfo.sourceName,
          year: videoInfo.year,
          cover: videoInfo.cover,
          index: videoInfo.index,
          totalEpisodes: videoInfo.totalEpisodes,
          playTime: videoInfo.playTime,
          totalTime: videoInfo.totalTime,
          saveTime: videoInfo.saveTime,
          searchTitle: videoInfo.searchTitle,
        );
        widget.onDramaTap?.call(playRecord);
      },
      onGlobalMenuAction: widget.onGlobalMenuAction,
      isLoading: _isLoading,
      hasError: _hasError,
      onRetry: _loadHotDramas,
      cardCount: 2.75,
    );
  }
}
