import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 竖屏播放器控制组件 - 参考红果短剧布局
/// 特点：
/// 1. 上一集/下一集按钮放在底部，与进度条同行
/// 2. 选集按钮放在底部控制栏右侧
/// 3. 所有控制项自动隐藏（播放时）
/// 4. 支持播放过程中拖动进度条
class VerticalPlayerControls extends StatefulWidget {
  final Player player;
  final VideoState state;
  final VoidCallback? onPrevious; // 上一集回调
  final VoidCallback? onNext; // 下一集回调
  final VoidCallback? onEpisodeTap; // 选集按钮回调
  final bool hasPrevious; // 是否有上一集
  final bool hasNext; // 是否有下一集
  final bool hasEpisodes; // 是否有多个集数

  const VerticalPlayerControls({
    super.key,
    required this.player,
    required this.state,
    this.onPrevious,
    this.onNext,
    this.onEpisodeTap,
    this.hasPrevious = false,
    this.hasNext = false,
    this.hasEpisodes = false,
  });

  @override
  State<VerticalPlayerControls> createState() => _VerticalPlayerControlsState();
}

class _VerticalPlayerControlsState extends State<VerticalPlayerControls> {
  bool _showControls = true;
  Timer? _hideTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isDragging = false; // 是否正在拖动进度条
  double _dragValue = 0.0; // 拖动时的进度值

  @override
  void initState() {
    super.initState();
    _setupListeners();
    _startHideTimer();
  }

  void _setupListeners() {
    widget.player.stream.position.listen((pos) {
      if (mounted) {
        setState(() {
          if (!_isDragging) {
            _position = pos;
          }
        });
      }
    });
    
    widget.player.stream.duration.listen((dur) {
      if (mounted) {
        setState(() => _duration = dur);
      }
    });
    
    widget.player.stream.playing.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
        if (playing && !_isDragging) {
          _startHideTimer();
        }
      }
    });
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isPlaying && !_isDragging) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startHideTimer();
    }
  }

  void _onDragStart() {
    setState(() {
      _isDragging = true;
      _dragValue = _duration.inMilliseconds > 0 
          ? _position.inMilliseconds / _duration.inMilliseconds 
          : 0.0;
    });
    _hideTimer?.cancel();
  }

  void _onDragUpdate(double value) {
    setState(() {
      _dragValue = value;
      _position = Duration(
        milliseconds: (value * _duration.inMilliseconds).round(),
      );
    });
  }

  void _onDragEnd() {
    widget.player.seek(_position);
    setState(() {
      _isDragging = false;
    });
    if (_isPlaying) {
      _startHideTimer();
    }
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

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showControls) {
      return const SizedBox.shrink();
    }

    final progress = _duration.inMilliseconds > 0
        ? (_isDragging ? _dragValue : _position.inMilliseconds / _duration.inMilliseconds)
        : 0.0;

    // 使用与 mobile_player_controls.dart 相同的结构
    // 关键：底部控制栏放在手势层之前，这样在 Stack 中它会显示在更高的层级
    return Stack(
      children: [
        // 中心播放/暂停按钮（最底层）
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.4),
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: Icon(
                _isPlaying ? Icons.pause : Icons.play_arrow,
                color: Colors.white,
                size: 48,
              ),
              onPressed: () {
                if (_isPlaying) {
                  widget.player.pause();
                } else {
                  widget.player.play();
                }
              },
            ),
          ),
        ),
        
        // 底部渐变背景
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: 150, // 给底部留出足够空间
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.7),
                ],
              ),
            ),
          ),
        ),
        
        // 底部控制栏（进度条 + 按钮）- 放在手势层之前，在 Stack 中显示在更高层级
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 进度条区域
                Row(
                  children: [
                    // 当前时间
                    SizedBox(
                      width: 50,
                      child: Text(
                        _formatDuration(_position),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    
                    // 进度条 - 使用自定义手势检测确保能响应
                    Expanded(
                      child: _VideoProgressBar(
                        progress: progress,
                        onSeek: (value) {
                          _onDragStart();
                          _onDragUpdate(value);
                          _onDragEnd();
                        },
                      ),
                    ),
                    
                    // 总时长
                    SizedBox(
                      width: 50,
                      child: Text(
                        _formatDuration(_duration),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
                
                // 集数控制栏（红果风格）
                const SizedBox(height: 8),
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
                    
                    // 选集按钮（更明显的样式）
                    if (widget.hasEpisodes)
                      _EpisodeButton(
                        onTap: widget.onEpisodeTap,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        
        // 手势层 - 整个区域可点击切换控制栏显示
        // 放在最上层，但它不会拦截已经声明在下层的控件的触摸事件
        Positioned.fill(
          child: GestureDetector(
            onTap: _toggleControls,
            behavior: HitTestBehavior.translucent, // translucent 让手势继续传递
          ),
        ),
      ],
    );
  }
}

/// 自定义进度条 - 完全使用 Flutter widget，避免原生视图的触摸问题
class _VideoProgressBar extends StatefulWidget {
  final double progress;
  final Function(double) onSeek;

  const _VideoProgressBar({
    required this.progress,
    required this.onSeek,
  });

  @override
  State<_VideoProgressBar> createState() => _VideoProgressBarState();
}

class _VideoProgressBarState extends State<_VideoProgressBar> {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final progressWidth = widget.progress.clamp(0.0, 1.0) * width;
        
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            widget.onSeek(value);
          },
          onHorizontalDragUpdate: (details) {
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            widget.onSeek(value);
          },
          onTapDown: (details) {
            final value = (details.localPosition.dx / width).clamp(0.0, 1.0);
            widget.onSeek(value);
          },
          child: Container(
            height: 24,
            color: Colors.transparent,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                // 背景
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
                // 进度
                Container(
                  height: 3,
                  width: progressWidth,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
                // 滑块
                Positioned(
                  left: (progressWidth - 6).clamp(0.0, width - 12),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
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
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque, // 确保按钮能响应手势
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
    );
  }
}

/// 选集按钮样式（更醒目）
class _EpisodeButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _EpisodeButton({this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque, // 确保按钮能响应手势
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
    );
  }
}
