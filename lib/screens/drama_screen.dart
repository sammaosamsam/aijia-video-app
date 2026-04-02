import 'package:flutter/material.dart';
import '../services/drama_service.dart';
import '../models/video_info.dart';
import '../widgets/video_card.dart';
import '../widgets/custom_refresh_indicator.dart';
import '../widgets/pulsing_dots_indicator.dart';
import '../widgets/filter_pill_hover.dart';
import '../utils/device_utils.dart';
import '../utils/font_utils.dart';
import 'vertical_player_screen.dart';

class DramaScreen extends StatefulWidget {
  const DramaScreen({super.key});

  @override
  State<DramaScreen> createState() => _DramaScreenState();
}

class _DramaScreenState extends State<DramaScreen> {
  // 动态分类（从后端加载）
  List<Map<String, dynamic>> _categories = [];
  bool _categoriesLoaded = false;

  // "全部"选项固定在首位，value 为空字符串
  static const _allOption = {'type_id': 0, 'type_name': '全部'};

  String _selectedCategory = ''; // 空字符串表示"全部"
  final ScrollController _scrollController = ScrollController();
  final List<VideoInfo> _dramas = [];
  int _page = 1;
  final int _pageLimit = 20;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 从后端加载真实分类
  Future<void> _loadCategories() async {
    try {
      final cats = await DramaService.getCategories();
      if (mounted) {
        setState(() {
          _categories = cats;
          _categoriesLoaded = true;
        });
      }
    } catch (e) {
      debugPrint('Load categories error: $e');
      if (mounted) {
        setState(() {
          _categoriesLoaded = true;
        });
      }
    }
    // 分类加载完毕后再加载内容
    _fetchDramas(isRefresh: true);
  }

  void _handleScroll() {
    if (_scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.maxScrollExtent <= 0) {
        if (_hasMore && !_isLoading && !_isLoadingMore && _dramas.isNotEmpty) {
          _loadMoreDramas();
        }
        return;
      }
      const double threshold = 50.0;
      if (position.pixels >= position.maxScrollExtent - threshold) {
        _loadMoreDramas();
      }
    }
  }

  Future<void> _fetchDramas({bool isRefresh = false}) async {
    setState(() {
      _isLoading = true;
      if (isRefresh) {
        _dramas.clear();
        _page = 1;
        _hasMore = true;
      }
      _errorMessage = null;
    });

    try {
      final result = await DramaService.getDramas(
        page: _page,
        pageSize: _pageLimit,
        category: _selectedCategory.isEmpty ? null : _selectedCategory,
      );

      if (mounted) {
        setState(() {
          _dramas.addAll(result);
          _page++;
          if (result.isEmpty) {
            _hasMore = false;
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = '加载失败: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreDramas() async {
    if (_isLoading || _isLoadingMore || !_hasMore) return;

    setState(() {
      _isLoadingMore = true;
    });

    try {
      final result = await DramaService.getDramas(
        page: _page,
        pageSize: _pageLimit,
        category: _selectedCategory.isEmpty ? null : _selectedCategory,
      );

      if (mounted) {
        setState(() {
          _dramas.addAll(result);
          _page++;
          if (result.isEmpty) {
            _hasMore = false;
          }
          _isLoadingMore = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _refreshDramasData() async {
    await _fetchDramas(isRefresh: true);
  }

  void _onDramTap(VideoInfo videoInfo) {
    // 获取当前分类下的所有短剧列表，用于竖屏播放器的上下滑动切换
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => VerticalPlayerScreen(
          videos: _dramas,
          initialIndex: _dramas.indexWhere((v) => v.id == videoInfo.id),
          title: '短剧',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StyledRefreshIndicator(
      onRefresh: _refreshDramasData,
      refreshText: '刷新短剧数据...',
      primaryColor: const Color(0xFF27AE60),
      child: SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            _buildFilterSection(),
            const SizedBox(height: 16),
            _buildDramasGrid(),
            if (_isLoadingMore)
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: PulsingDotsIndicator(),
              )
            else if (!_hasMore && _dramas.isNotEmpty && !_isLoading)
              _buildEndOfListIndicator()
            else
              const SizedBox(height: 50),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '短剧',
            style: FontUtils.poppins(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).textTheme.titleLarge?.color,
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 20,
            child: Text(
              '精彩短剧，任意观看',
              style: FontUtils.poppins(
                fontSize: 14,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSection() {
    final themeService = Theme.of(context);

    // 构建完整分类列表：全部 + 后端返回的分类
    final allOptions = [
      _allOption,
      ..._categories,
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: themeService.brightness == Brightness.dark
            ? Colors.white.withOpacity(0.1)
            : Colors.white.withOpacity(0.8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '分类',
            style: FontUtils.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).textTheme.bodyMedium?.color,
            ),
          ),
          const SizedBox(height: 8),
          // 分类尚未加载完显示骨架
          if (!_categoriesLoaded)
            SizedBox(
              height: 36,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: const Color(0xFF27AE60),
                  ),
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: allOptions.map((option) {
                  final typeId = option['type_id'] as int;
                  final typeName = option['type_name'] as String;
                  // type_id==0 代表"全部"，value 为空字符串
                  final value = typeId == 0 ? '' : typeId.toString();
                  final isSelected = _selectedCategory == value;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterPillHover(
                      isPC: DeviceUtils.isPC(),
                      isDefault: !isSelected,
                      title: typeName,
                      selectedOption: SelectorOption(label: typeName, value: value),
                      onTap: () {
                        setState(() {
                          _selectedCategory = value;
                        });
                        _fetchDramas(isRefresh: true);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDramasGrid() {
    if (_isLoading && _dramas.isEmpty) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(
                color: Color(0xFF27AE60),
              ),
              const SizedBox(height: 16),
              Text(
                '加载中...',
                style: FontUtils.poppins(
                  fontSize: 14,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null && _dramas.isEmpty) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: FontUtils.poppins(
                  fontSize: 14,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _refreshDramasData,
                child: const Text('点击重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (_dramas.isEmpty) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.movie_outlined,
                size: 48,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
              const SizedBox(height: 16),
              Text(
                '暂无短剧',
                style: FontUtils.poppins(
                  fontSize: 14,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 使用 GridView 显示短剧
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.65,
          crossAxisSpacing: 12,
          mainAxisSpacing: 16,
        ),
        itemCount: _dramas.length,
        itemBuilder: (context, index) {
          final drama = _dramas[index];
          return VideoCard(
            key: ValueKey('drama_${drama.id}'),
            videoInfo: drama,
            onTap: () => _onDramTap(drama),
          );
        },
      ),
    );
  }

  Widget _buildEndOfListIndicator() {
    final themeService = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 2,
            decoration: BoxDecoration(
              color: themeService.brightness == Brightness.dark
                  ? Colors.white.withOpacity(0.3)
                  : Colors.grey.withOpacity(0.4),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '已经到底啦~',
            style: FontUtils.poppins(
              fontSize: 14,
              color: themeService.brightness == Brightness.dark
                  ? Colors.white.withOpacity(0.6)
                  : Colors.grey[600],
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '共 ${_dramas.length} 部短剧',
            style: FontUtils.poppins(
              fontSize: 12,
              color: themeService.brightness == Brightness.dark
                  ? Colors.white.withOpacity(0.4)
                  : Colors.grey[500],
              fontWeight: FontWeight.w300,
            ),
          ),
        ],
      ),
    );
  }
}
