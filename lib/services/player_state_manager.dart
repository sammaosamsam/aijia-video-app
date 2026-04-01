import 'package:flutter/material.dart';

/// 全局播放器状态管理器
/// 用于在切换标签页时暂停播放器
class PlayerStateManager extends ChangeNotifier {
  static PlayerStateManager? _instance;
  
  // 当前是否有播放器在播放
  bool _isPlaying = false;
  
  // 暂停回调
  VoidCallback? _pauseCallback;
  
  PlayerStateManager._();
  
  static PlayerStateManager get instance {
    _instance ??= PlayerStateManager._();
    return _instance!;
  }
  
  bool get isPlaying => _isPlaying;
  
  /// 注册播放器暂停回调
  void registerPauseCallback(VoidCallback? callback) {
    _pauseCallback = callback;
  }
  
  /// 设置播放状态
  void setPlaying(bool playing) {
    if (_isPlaying != playing) {
      _isPlaying = playing;
      notifyListeners();
    }
  }
  
  /// 暂停所有播放器
  void pauseAll() {
    if (_isPlaying && _pauseCallback != null) {
      _pauseCallback!();
    }
  }
}
