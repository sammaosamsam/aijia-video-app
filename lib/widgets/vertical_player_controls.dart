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
    return Stack(
      children: [
        // 手势层 - 整个区域可点击切换控制栏显示
        Positioned.fill(
          child: GestureDetector(
            onTap: _toggleControls,
            behavior: HitTestBehavior.opaque, // 使用 opaque 确保手势被正确捕获
          ),
        ),
        
        // 中心播放/暂停按钮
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
        
        // 底部控制栏（进度条 + 按钮）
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
                    
                    // 进度条 - 使用 GestureDetector 包裹确保能响应手势
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) {
                          // 计算点击位置对应的进度
                          final RenderBox box = context.findRenderObject() as RenderBox;
                          final localPosition = box.globalToLocal(details.globalPosition);
                          final width = box.size.width;
                          // 粗略估算进度（因为这个区域在底部）
                          // 实际上 Slider 本身会处理这个
                        },
                        child: SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 14,
                            ),
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white30,
                            thumbColor: Colors.white,
                            overlayColor: Colors.white24,
                          ),
                          child: Slider(
                            value: progress.clamp(0.0, 1.0),
                            onChangeStart: (_) => _onDragStart(),
                            onChanged: (value) => _onDragUpdate(value),
                            onChangeEnd: (_) => _onDragEnd(),
                          ),
                        ),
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
      ],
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
