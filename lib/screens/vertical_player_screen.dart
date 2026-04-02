import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../services/drama_service.dart';
import '../models/video_info.dart';
import '../models/play_record.dart';
import '../services/page_cache_service.dart';
import '../widgets/vertical_player_controls.dart';

/// 竖屏视频播放器页面 - 参考红果短剧体验
/// 专为短剧等竖屏视频设计
class VerticalPlayerScreen extends StatefulWidget {
  /// 短剧ID（用于从API获取所有集数）
  /// 如果提供了 videos，则优先使用 videos 列表
  final String? dramaId;
  
  /// 页面标题
  final String? title;
  
  /// 视频列表（可选，如果提供则直接使用）
  final List<VideoInfo>? videos;
  
  /// 初始索引（用于 videos 列表）
  final int initialIndex;

  const VerticalPlayerScreen({
    super.key,
    this.dramaId,
    this.title,
    this.videos,
    this.initialIndex = 0,
  });

  @override
  State<VerticalPlayerScreen> createState() => _VerticalPlayerScreenState();
}

class _VerticalPlayerScreenState extends State<VerticalPlayerScreen>
    with WidgetsBindingObserver {
  late PageController _pageController;
  late int _currentIndex;
  late List<_VideoItem> _videoItems; // 存储所有集数
  
  // 播放器相关
  Player? _player;
  VideoController? _videoController;
  bool _isInitialized = false;
  bool _isPlaying = false;
  bool _isLoading = true;
  bool _hasError = false;
  String? _errorMessage;
  bool _isLoadingVideo = false; // 加载单个视频中
  
  // 选集相关
  bool _showEpisodeSelector = false;
  
  // 播放记录保存相关
  Timer? _saveTimer;
  DateTime? _lastSaveTime;
  int _lastSavePosition = 0;
  
  // Stream subscriptions - 用于正确清理（防止闪退）
  StreamSubscription? _playingSubscription;
  StreamSubscription? _positionSubscription;
  StreamSubscription? _durationSubscription;
  StreamSubscription? _errorSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
    _videoItems = [];
    
    // 设置竖屏方向
    _setPortraitOrientation();
    
    // 初始化播放器并加载集数
    _initializePlayer();
  }

  void _setPortraitOrientation() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _restoreOrientation() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _initializePlayer() async {
    // 先加载所有集数
    await _loadAllEpisodes();
    
    if (_videoItems.isEmpty) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = '暂无播放资源';
          _isLoading = false;
        });
      }
      return;
    }
    
    // 创建播放器
    _player = Player();
    _videoController = VideoController(_player!);
    
    // 设置 stream listeners（保存 subscription 用于清理 - 防止闪退）
    _playingSubscription = _player!.stream.playing.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
      }
    });
    
    _positionSubscription = _player!.stream.position.listen((pos) {
      if (mounted) {
        setState(() {});
        // 定期保存播放进度（每30秒）
        _checkAndSaveProgress();
      }
    });
    
    _durationSubscription = _player!.stream.duration.listen((duration) {
      if (mounted && duration != Duration.zero) {
        setState(() {
          _isLoading = false;
          _isLoadingVideo = false;
          _hasError = false;
        });
      }
    });
    
    _errorSubscription = _player!.stream.error.listen((error) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = error;
          _isLoading = false;
          _isLoadingVideo = false;
        });
      }
    });
    
    // 播放第一个视频
    await _loadAndPlayVideo(_currentIndex);
    
    if (mounted) {
      setState(() => _isInitialized = true);
    }
  }

  /// 加载一部短剧的所有集数
  Future<void> _loadAllEpisodes() async {
    try {
      // 确定使用哪个 dramaId
      String? dramaId = widget.dramaId;
      String dramaTitle = widget.title ?? '短剧';
      
      // 如果传入了 videos 列表但没有 dramaId，取第一个视频的 id
      if ((dramaId == null || dramaId.isEmpty) && 
          widget.videos != null && 
          widget.videos!.isNotEmpty) {
        dramaId = widget.videos!.first.id;
        dramaTitle = widget.videos!.first.title;
      }
      
      if (dramaId == null || dramaId.isEmpty) {
        debugPrint('No dramaId provided, cannot load episodes');
        return;
      }
      
      // 从 API 获取所有集数
      final playData = await DramaService.getPlayUrls(dramaId);
      
      if (playData != null && playData['urls'] != null) {
        final urls = playData['urls'] as List;
        final nameFromApi = playData['name'] ?? dramaTitle;
        final cover = playData['cover'] ?? '';
        
        // 构建所有集数的视频列表
        // 检查 vod_play_from，如果是来源标识符（如 wwm3u8），显示为"短剧"
        String sourceName = playData['vod_play_from'] ?? '短剧';
        if (sourceName.toLowerCase().contains('m3u8') || 
            sourceName.length < 3 || 
            RegExp(r'^[a-zA-Z0-9]+$').hasMatch(sourceName)) {
          sourceName = '短剧';
        }
        
        _videoItems = urls.map((item) {
          return _VideoItem(
            id: dramaId!,
            title: '$nameFromApi 第${item['index']}集',
            episodeIndex: item['index'].toString(),
            url: item['url'] as String,
            cover: cover,
            source: sourceName,
          );
        }).toList();
        
        debugPrint('Loaded ${_videoItems.length} episodes for drama: $nameFromApi');
      }
    } catch (e) {
      debugPrint('Load all episodes error: $e');
    }
  }

  Future<void> _loadAndPlayVideo(int index) async {
    if (index < 0 || index >= _videoItems.length || _player == null) return;
    
    setState(() {
      _isLoadingVideo = true;
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });
    
    final video = _videoItems[index];
    
    try {
      if (_player != null && video.url != null) {
        await _player!.open(
          Media(video.url!),
          play: true,
        );
      }
      
      // 重置保存状态
      _lastSaveTime = DateTime.now();
      _lastSavePosition = 0;
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = '加载失败: $e';
          _isLoading = false;
          _isLoadingVideo = false;
        });
      }
    }
  }

  void _onPageChanged(int index) {
    if (index != _currentIndex) {
      _currentIndex = index;
      _loadAndPlayVideo(index);
    }
  }

  void _nextVideo() {
    if (_currentIndex < _videoItems.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _previousVideo() {
    if (_currentIndex > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }
  
  /// 切换选集面板显示
  void _toggleEpisodeSelector() {
    setState(() {
      _showEpisodeSelector = !_showEpisodeSelector;
    });
  }
  
  /// 跳转到指定集数
  Future<void> _jumpToEpisode(int index) async {
    if (index < 0 || index >= _videoItems.length) return;
    
    setState(() {
      _showEpisodeSelector = false;
    });
    
    // 使用 PageController 切换到指定页面
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }
  
  /// 检查并保存播放进度
  void _checkAndSaveProgress() {
    if (_player == null || !_isInitialized) return;
    
    final now = DateTime.now();
    final position = _player!.state.position.inSeconds;
    
    // 每30秒保存一次
    if (_lastSaveTime != null && 
        now.difference(_lastSaveTime!).inSeconds >= 30 &&
        position > _lastSavePosition) {
      _saveProgress();
      _lastSaveTime = now;
      _lastSavePosition = position;
    }
  }
  
  /// 保存播放进度
  void _saveProgress() {
    if (_player == null || _currentIndex < 0 || _currentIndex >= _videoItems.length) return;
    
    final video = _videoItems[_currentIndex];
    final position = _player!.state.position.inSeconds;
    final duration = _player!.state.duration.inSeconds;
    
    if (duration <= 0) return;
    
    try {
      // 创建播放记录
      final playRecord = PlayRecord(
        id: video.id,
        source: 'drama', // 短剧来源标识
        title: video.title,
        sourceName: video.source ?? '短剧',
        year: '',
        cover: video.cover ?? '',
        index: _currentIndex + 1, // 转换为1开始的索引
        totalEpisodes: _videoItems.length,
        playTime: position,
        totalTime: duration,
        saveTime: DateTime.now().millisecondsSinceEpoch,
        searchTitle: video.title,
      );
      
      // 异步保存播放记录
      PageCacheService().savePlayRecord(playRecord, context).then((_) {
        debugPrint('保存短剧播放进度: ${video.title}, 第${_currentIndex + 1}集, 时间: ${position}秒');
      }).catchError((e) {
        debugPrint('保存播放进度失败: $e');
      });
    } catch (e) {
      debugPrint('保存播放进度异常: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_player == null) return;
    
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _player!.pause();
        _saveProgress(); // 保存进度
        break;
      case AppLifecycleState.resumed:
        _player!.play();
        _lastSaveTime = DateTime.now();
        _lastSavePosition = _player!.state.position.inSeconds;
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  @override
  void dispose() {
    // 取消所有 stream subscriptions（防止闪退 - Callback invoked after deleted）
    _playingSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _errorSubscription?.cancel();
    
    WidgetsBinding.instance.removeObserver(this);
    _restoreOrientation();
    _saveProgress(); // 退出前保存进度
    _saveTimer?.cancel();
    _player?.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 视频列表
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            onPageChanged: _onPageChanged,
            itemCount: _videoItems.length,
            itemBuilder: (context, index) {
              final video = _videoItems[index];
              return _VideoPage(
                video: video,
                player: _player!,
                videoController: _videoController!,
                isCurrentPage: index == _currentIndex,
                isLoading: _isLoadingVideo && index == _currentIndex,
                hasError: _hasError && index == _currentIndex,
                errorMessage: _errorMessage,
                onRetry: () => _loadAndPlayVideo(index),
                onEpisodeTap: _toggleEpisodeSelector,
                onPrevious: _previousVideo,
                onNext: _nextVideo,
                currentIndex: _currentIndex,
                totalCount: _videoItems.length,
              );
            },
          ),
          
          // 顶部导航栏（简化版）
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      widget.title ?? '短剧',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          
          // 页码指示
          Positioned(
            top: MediaQuery.of(context).padding.top + 50,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '${_currentIndex + 1}/${_videoItems.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          
          // 选集面板
          if (_showEpisodeSelector)
            _EpisodeSelector(
              currentIndex: _currentIndex,
              totalCount: _videoItems.length,
              titles: _videoItems.map((v) => v.title).toList(),
              onEpisodeSelected: _jumpToEpisode,
              onClose: _toggleEpisodeSelector,
            ),
        ],
      ),
    );
  }
}

/// 视频数据项（包含集数信息）
class _VideoItem {
  final String id;
  final String title;
  final String episodeIndex; // 集数索引（如 "01", "02"）
  final String? url;
  final String? cover;
  final String? source;

  _VideoItem({
    required this.id,
    required this.title,
    required this.episodeIndex,
    this.url,
    this.cover,
    this.source,
  });
}

/// 选集面板组件
class _EpisodeSelector extends StatelessWidget {
  final int currentIndex;
  final int totalCount;
  final List<String> titles;
  final Function(int) onEpisodeSelected;
  final VoidCallback onClose;

  const _EpisodeSelector({
    required this.currentIndex,
    required this.totalCount,
    required this.titles,
    required this.onEpisodeSelected,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onClose,
      child: Container(
        color: Colors.black54,
        child: Center(
          child: GestureDetector(
            onTap: () {}, // 防止点击穿透
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey[900],
                borderRadius: BorderRadius.circular(16),
              ),
              constraints: const BoxConstraints(maxHeight: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 标题栏
                  Row(
                    children: [
                      Text(
                        '选集播放 ($totalCount集)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 集数列表
                  Flexible(
                    child: GridView.builder(
                      shrinkWrap: true,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        childAspectRatio: 1.5,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: totalCount,
                      itemBuilder: (context, index) {
                        final isSelected = index == currentIndex;
                        return GestureDetector(
                          onTap: () => onEpisodeSelected(index),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected ? Colors.red : Colors.grey[800],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isSelected ? Colors.white : Colors.white70,
                                fontSize: 14,
                                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个视频页面
class _VideoPage extends StatelessWidget {
  final _VideoItem video;
  final Player player;
  final VideoController videoController;
  final bool isCurrentPage;
  final bool isLoading;
  final bool hasError;
  final String? errorMessage;
  final VoidCallback onRetry;
  final VoidCallback onEpisodeTap;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final int currentIndex;
  final int totalCount;

  const _VideoPage({
    required this.video,
    required this.player,
    required this.videoController,
    required this.isCurrentPage,
    required this.isLoading,
    required this.hasError,
    this.errorMessage,
    required this.onRetry,
    required this.onEpisodeTap,
    required this.onPrevious,
    required this.onNext,
    required this.currentIndex,
    required this.totalCount,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 视频播放器 - 使用 Video widget 并传入自定义 controls
        if (isCurrentPage && video.url != null)
          Video(
            controller: videoController,
            controls: (VideoState state) => VerticalPlayerControls(
              player: player,
              state: state,
              onPrevious: currentIndex > 0 ? onPrevious : null,
              onNext: currentIndex < totalCount - 1 ? onNext : null,
              onEpisodeTap: totalCount > 1 ? onEpisodeTap : null,
              hasPrevious: currentIndex > 0,
              hasNext: currentIndex < totalCount - 1,
              hasEpisodes: totalCount > 1,
            ),
          )
        else
          Container(
            color: Colors.black,
            child: video.cover != null
                ? Image.network(
                    video.cover!,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: Icon(
                          Icons.movie_outlined,
                          color: Colors.white30,
                          size: 64,
                        ),
                      );
                    },
                  )
                : const Center(
                    child: Icon(
                      Icons.movie_outlined,
                      color: Colors.white30,
                      size: 64,
                    ),
                  ),
          ),
        
        // 加载指示器
        if (isCurrentPage && isLoading)
          const Center(
            child: CircularProgressIndicator(
              color: Colors.white,
            ),
          ),
        
        // 错误提示
        if (isCurrentPage && hasError)
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.white54,
                  size: 48,
                ),
                const SizedBox(height: 16),
                Text(
                  errorMessage ?? '播放失败',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: onRetry,
                  child: const Text(
                    '重试',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        
        // 视频信息（底部左侧）
        if (isCurrentPage && !hasError && video.url != null)
          Positioned(
            left: 16,
            right: 80, // 留出右边选集按钮的空间
            bottom: 120,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 标题
                Text(
                  video.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    shadows: [
                      Shadow(
                        offset: Offset(1, 1),
                        blurRadius: 3,
                        color: Colors.black54,
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                // 来源标签
                if (video.source != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      video.source!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        
        // 右侧悬浮选集按钮（更明显的入口）
        if (isCurrentPage && !hasError && video.url != null && totalCount > 1)
          Positioned(
            right: 16,
            bottom: 140,
            child: _FloatingEpisodeButton(
              currentIndex: currentIndex,
              totalCount: totalCount,
              onTap: onEpisodeTap,
            ),
          ),
      ],
    );
  }
}

/// 悬浮选集按钮
class _FloatingEpisodeButton extends StatelessWidget {
  final int currentIndex;
  final int totalCount;
  final VoidCallback onTap;

  const _FloatingEpisodeButton({
    required this.currentIndex,
    required this.totalCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white30, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.playlist_play,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 6),
            Text(
              '${currentIndex + 1}/$totalCount',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
