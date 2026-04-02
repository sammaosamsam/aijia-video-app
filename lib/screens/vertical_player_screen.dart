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
/// 
/// 修复说明：
/// 1. 使用 Overlay 替代 Video widget 内置 controls，彻底解决原生视图触摸拦截问题
/// 2. 控件完全独立于 Video widget，由 Flutter Overlay 系统管理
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
  
  // 控件显示相关
  bool _showControls = true;
  Timer? _hideTimer;
  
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
    // 使用 edgeToEdge 让系统状态栏显示，内容通过 SafeArea 适配
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // 设置系统状态栏样式：深色背景配白色图标/文字（适合视频播放）
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ));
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
        if (playing) {
          _startHideTimer();
        }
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
      _showControls = true;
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
  
  /// 切换控件显示
  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls && _isPlaying) {
      _startHideTimer();
    }
  }
  
  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }
  
  /// 切换选集面板显示
  void _toggleEpisodeSelector() {
    setState(() {
      _showEpisodeSelector = !_showEpisodeSelector;
      if (_showEpisodeSelector) {
        _showControls = true;
        _hideTimer?.cancel();
      } else if (_isPlaying) {
        _startHideTimer();
      }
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
    // 先取消所有 stream subscriptions，防止回调触发
    _playingSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _errorSubscription?.cancel();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    
    WidgetsBinding.instance.removeObserver(this);
    _restoreOrientation();
    
    // 先停止播放器（重要！防止 Callback invoked after deleted 闪退）
    // stop() 会释放 mpv 的所有资源，包括待处理的回调
    _player?.stop();
    _player?.dispose();
    _player = null;
    _videoController = null;
    
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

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
              );
            },
          ),
          
          // 全屏手势检测区域 - 透明层，用于切换控件显示
          // 这层放在视频之上，但用 translucent 让触摸可以穿透
          Positioned.fill(
            child: GestureDetector(
              onTap: _toggleControls,
              behavior: HitTestBehavior.translucent,
              child: Container(color: Colors.transparent),
            ),
          ),
          
          // 顶部导航栏（简化版）- 使用 SafeArea 确保不会被系统栏遮挡
          if (_showControls)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.7),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () async {
                          // 返回前先停止播放器，防止闪退
                          if (_player != null) {
                            await _player!.pause();
                            await _player!.stop();
                          }
                          if (mounted) {
                            Navigator.pop(context);
                          }
                        },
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
            ),
          
          // 页码指示
          if (_showControls)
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
          
          // 视频信息（底部左侧）- 独立于底部控件层
          if (_showControls && !_hasError && _videoItems.isNotEmpty)
            Positioned(
              left: 16,
              right: 80,
              bottom: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 标题
                  Text(
                    _videoItems[_currentIndex].title,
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
                  if (_videoItems[_currentIndex].source != null)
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
                        _videoItems[_currentIndex].source!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          
          // 底部控制栏 - 使用 Material widget 提升触摸优先级
          if (_showControls)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: _BottomControls(
                  player: _player!,
                  hasPrevious: _currentIndex > 0,
                  hasNext: _currentIndex < _videoItems.length - 1,
                  hasEpisodes: _videoItems.length > 1,
                  onPrevious: _previousVideo,
                  onNext: _nextVideo,
                  onEpisodeTap: _toggleEpisodeSelector,
                ),
              ),
            ),
          
          // 右侧悬浮选集按钮 - 使用 SafeArea 适配底部导航栏
          if (_showControls && !_hasError && _videoItems.length > 1)
            Positioned(
              right: 16,
              bottom: 140 + MediaQuery.of(context).padding.bottom,
              child: _FloatingEpisodeButton(
                currentIndex: _currentIndex,
                totalCount: _videoItems.length,
                onTap: _toggleEpisodeSelector,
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

/// 底部控制栏 - 使用 ValueListenableBuilder 避免 StreamBuilder 的生命周期问题
class _BottomControls extends StatefulWidget {
  final Player player;
  final bool hasPrevious;
  final bool hasNext;
  final bool hasEpisodes;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onEpisodeTap;

  const _BottomControls({
    required this.player,
    required this.hasPrevious,
    required this.hasNext,
    required this.hasEpisodes,
    required this.onPrevious,
    required this.onNext,
    required this.onEpisodeTap,
  });

  @override
  State<_BottomControls> createState() => _BottomControlsState();
}

class _BottomControlsState extends State<_BottomControls> {
  Duration _position = Duration.zero;
  bool _isDisposed = false;

  /// 直接从 player.state 获取 duration（同步获取，比 stream 更可靠）
  Duration get _duration => widget.player.state.duration;

  @override
  void initState() {
    super.initState();
    _setupListeners();
  }

  void _setupListeners() {
    // 使用 player.stream.position 获取位置
    widget.player.stream.position.listen((pos) {
      if (!_isDisposed && mounted) {
        setState(() => _position = pos);
      }
    }, onError: (e) {
      debugPrint('_BottomControls position stream error: $e');
    });

    // 监听 playing 状态变化来强制刷新 UI（获取 duration）
    widget.player.stream.playing.listen((playing) {
      if (!_isDisposed && mounted) {
        setState(() {});
      }
    }, onError: (e) {
      debugPrint('_BottomControls playing stream error: $e');
    });

    // 监听缓冲状态变化
    widget.player.stream.buffering.listen((buffering) {
      if (!_isDisposed && mounted) {
        setState(() {});
      }
    }, onError: (e) {
      debugPrint('_BottomControls buffering stream error: $e');
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _handleSeek(double value) {
    final dur = _duration;
    if (dur.inMilliseconds <= 0) {
      debugPrint('_BottomControls: duration is zero, cannot seek');
      return;
    }
    final newPosition = Duration(
      milliseconds: (value * dur.inMilliseconds).round(),
    );
    debugPrint('_BottomControls: seeking to ${newPosition.inSeconds}s (duration: ${dur.inSeconds}s)');
    widget.player.seek(newPosition);
  }

  @override
  Widget build(BuildContext context) {
    final dur = _duration;
    final progress = dur.inMilliseconds > 0
        ? _position.inMilliseconds / dur.inMilliseconds
        : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.8),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 进度条区域
          _ProgressBar(
            player: widget.player,
            progress: progress,
            position: _position,
            duration: dur,
            onSeek: _handleSeek,
          ),
          
          const SizedBox(height: 8),
          
          // 集数控制栏
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 上一集/下一集按钮
              Row(
                children: [
                  // 上一集按钮
                  if (widget.hasPrevious)
                    _ControlButton(
                      icon: Icons.skip_previous,
                      label: '上一集',
                      onTap: widget.onPrevious,
                    )
                  else
                    const SizedBox(width: 70),
                  
                  const SizedBox(width: 8),
                  
                  // 下一集按钮
                  if (widget.hasNext)
                    _ControlButton(
                      icon: Icons.skip_next,
                      label: '下一集',
                      onTap: widget.onNext,
                    )
                  else
                    const SizedBox(width: 70),
                ],
              ),
              
              // 选集按钮
              if (widget.hasEpisodes)
                _EpisodeButton(
                  onTap: widget.onEpisodeTap,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 进度条组件 - 使用 GestureDetector 实现
class _ProgressBar extends StatefulWidget {
  final Player player;
  final double progress;
  final Duration position;
  final Duration duration;
  final Function(double) onSeek;

  const _ProgressBar({
    required this.player,
    required this.progress,
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  bool _isDragging = false;
  double _dragValue = 0.0;
  Duration _lastKnownDuration = Duration.zero; // 缓存 duration

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    // 缓存 duration 以便在拖动时使用
    if (widget.duration != Duration.zero) {
      _lastKnownDuration = widget.duration;
    }
    
    // 使用当前拖动值或当前进度
    // 如果是拖动结束后的第一帧（_isDragging刚被设为false），也显示实际进度
    final displayProgress = _isDragging ? _dragValue : widget.progress;
    
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width <= 0) return const SizedBox.shrink();
        
        final progressWidth = displayProgress.clamp(0.0, 1.0) * width;
        
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            setState(() {
              _isDragging = true;
              _dragValue = value;
            });
          },
          onHorizontalDragUpdate: (details) {
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            setState(() {
              _dragValue = value;
            });
          },
          onHorizontalDragEnd: (details) {
            // 检查 duration 是否可用
            final targetDuration = _lastKnownDuration.inMilliseconds > 0 
                ? _lastKnownDuration 
                : widget.duration;
            if (targetDuration.inMilliseconds <= 0) {
              debugPrint('_ProgressBar: duration is zero, skipping seek');
              setState(() => _isDragging = false);
              return;
            }
            final newPosition = Duration(
              milliseconds: (_dragValue * targetDuration.inMilliseconds).round(),
            );
            widget.player.seek(newPosition);
            // 延迟重置拖动状态，让 seek 完成后再显示实际进度
            Future.delayed(const Duration(milliseconds: 100), () {
              if (mounted) {
                setState(() {
                  _isDragging = false;
                });
              }
            });
          },
          onTapDown: (details) {
            // 检查 duration 是否可用
            final targetDuration = _lastKnownDuration.inMilliseconds > 0 
                ? _lastKnownDuration 
                : widget.duration;
            if (targetDuration.inMilliseconds <= 0) {
              debugPrint('_ProgressBar: duration is zero, skipping seek');
              return;
            }
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            final newPosition = Duration(
              milliseconds: (value * targetDuration.inMilliseconds).round(),
            );
            widget.player.seek(newPosition);
          },
          child: Container(
            height: 32,
            color: Colors.transparent,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 背景
                Positioned(
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: Colors.white30,
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                ),
                // 进度
                Positioned(
                  left: 0,
                  child: Container(
                    height: 3,
                    width: progressWidth,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                ),
                // 滑块
                Positioned(
                  left: (progressWidth - 8).clamp(0.0, width - 8),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                  ),
                ),
                // 时间文字
                Positioned(
                  left: 0,
                  child: Container(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      _formatDuration(widget.position),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      _formatDuration(widget.duration),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 控制按钮样式
class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ControlButton({
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选集按钮样式
class _EpisodeButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _EpisodeButton({this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.playlist_play,
                color: Colors.white,
                size: 18,
              ),
              SizedBox(width: 4),
              Text(
                '选集',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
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
      ),
    );
  }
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

  const _VideoPage({
    required this.video,
    required this.player,
    required this.videoController,
    required this.isCurrentPage,
    required this.isLoading,
    required this.hasError,
    this.errorMessage,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 视频播放器 - 不使用内置 controls，我们自己管理
        // 使用 BoxFit.contain 保持画面完整（可能有少量黑边但不会裁切）
        if (isCurrentPage && video.url != null)
          Video(
            controller: videoController,
            controls: NoVideoControls, // 使用空的 controls
            fit: BoxFit.contain, // 保持画面完整，最大化显示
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
      ],
    );
  }
}

/// 空控件 - 我们不使用 Video widget 的内置控件
Widget NoVideoControls(VideoState state) => const SizedBox.shrink();
