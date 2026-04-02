import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../widgets/vertical_player_controls.dart';
import '../services/drama_service.dart';
import '../models/video_info.dart';
import '../models/play_record.dart';
import '../services/page_cache_service.dart';

/// 竖屏视频播放器页面 - 参考红果短剧体验
/// 专为短剧等竖屏视频设计
class VerticalPlayerScreen extends StatefulWidget {
  /// 初始播放的视频列表（VideoInfo 格式）
  final List<VideoInfo> videos;
  
  /// 初始索引
  final int initialIndex;
  
  /// 页面标题（可选）
  final String? title;

  const VerticalPlayerScreen({
    super.key,
    required this.videos,
    this.initialIndex = 0,
    this.title,
  });

  @override
  State<VerticalPlayerScreen> createState() => _VerticalPlayerScreenState();
}

class _VerticalPlayerScreenState extends State<VerticalPlayerScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late PageController _pageController;
  late int _currentIndex;
  late List<_VideoItem> _videoItems;
  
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
  Map<String, dynamic>? _dramaDetail; // 短剧详情（包含集数列表）
  
  // 播放记录保存相关
  Timer? _saveTimer;
  DateTime? _lastSaveTime;
  int _lastSavePosition = 0;

  // 生命周期
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
    
    // 转换视频数据
    _videoItems = widget.videos.map((v) => _VideoItem(
      id: v.id,
      title: v.title,
      cover: v.cover,
      source: v.sourceName ?? '短剧',
    )).toList();
    
    // 设置竖屏方向
    _setPortraitOrientation();
    
    // 初始化播放器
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
    if (_videoItems.isEmpty) return;
    
    _player = Player();
    _videoController = VideoController(_player!);
    
    _player!.stream.playing.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
      }
    });
    
    _player!.stream.position.listen((pos) {
      if (mounted) {
        setState(() {});
        // 定期保存播放进度（每30秒）
        _checkAndSaveProgress();
      }
    });
    
    _player!.stream.duration.listen((duration) {
      if (mounted && duration != Duration.zero) {
        setState(() {
          _isLoading = false;
          _isLoadingVideo = false;
          _hasError = false;
        });
      }
    });
    
    _player!.stream.error.listen((error) {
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

  Future<void> _loadAndPlayVideo(int index) async {
    if (index < 0 || index >= _videoItems.length) return;
    
    setState(() {
      _isLoadingVideo = true;
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });
    
    final video = _videoItems[index];
    
    try {
      // 获取播放链接
      final playUrls = await DramaService.getAllPlayUrls(video.id);
      
      if (playUrls.isEmpty) {
        if (mounted) {
          setState(() {
            _hasError = true;
            _errorMessage = '暂无播放资源';
            _isLoading = false;
            _isLoadingVideo = false;
          });
        }
        return;
      }
      
      // 更新视频URL
      video.url = playUrls.first;
      
      if (_player != null) {
        await _player!.open(
          Media(video.url!),
          play: true,
        );
      }
      
      // 重置保存状态
      _lastSaveTime = DateTime.now();
      _lastSavePosition = 0;
      
      // 加载短剧详情（用于选集）
      _loadDramaDetail(video.id);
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

  Future<void> _loadDramaDetail(String dramaId) async {
    try {
      final detail = await DramaService.getDramaDetail(dramaId);
      if (mounted && detail != null) {
        setState(() {
          _dramaDetail = detail;
        });
      }
    } catch (e) {
      debugPrint('Load drama detail error: $e');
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
                  if (widget.title != null)
                    Expanded(
                      child: Text(
                        widget.title!,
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

/// 视频数据项
class _VideoItem {
  final String id;
  final String title;
  String? url;
  final String? cover;
  final String? source;

  _VideoItem({
    required this.id,
    required this.title,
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
                      const Text(
                        '选集播放',
                        style: TextStyle(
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
        // 视频播放器
        if (isCurrentPage && video.url != null)
          Video(
            controller: videoController,
            controls: (state) => VerticalPlayerControls(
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
                      color: Colors.red.withOpacity(0.8),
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
          color: Colors.black.withOpacity(0.6),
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
