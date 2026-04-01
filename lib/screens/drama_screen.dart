import 'package:flutter/material.dart';
import '../services/drama_service.dart';
import '../models/video_info.dart';
import '../widgets/video_card.dart';
import '../widgets/custom_refresh_indicator.dart';
import '../widgets/pulsing_dots_indicator.dart';
import '../widgets/filter_options_selector.dart';
import '../widgets/filter_pill_hover.dart';
import '../utils/device_utils.dart';
import '../utils/font_utils.dart';
import 'player_screen.dart';

class DramaScreen extends StatefulWidget {
  const DramaScreen({super.key});

  @override
  State<DramaScreen> createState() => _DramaScreenState();
}

class _DramaScreenState extends State<DramaScreen> {
  // 分类选项
  final List<SelectorOption> _categoryOptions = const [
    SelectorOption(label: '全部', value: ''),
    SelectorOption(label: '甜宠', value: 'sweet'),
    SelectorOption(label: '虐恋', value: 'bitter'),
    SelectorOption(label: '都市', value: 'urban'),
    SelectorOption(label: '古言', value: 'ancient'),
    SelectorOption(label: '现言', value: 'modern'),
    SelectorOption(label: '豪门', value: 'rich'),
    SelectorOption(label: '总裁', value: 'ceo'),
    SelectorOption(label: '穿越', value: 'time_travel'),
  ];

  String _selectedCategory = '';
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
    _fetchDramas(isRefresh: true);
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PlayerScreen(
          title: videoInfo.title,
          stype: 'drama',
          year: videoInfo.year,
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _categoryOptions.map((option) {
                final isSelected = _selectedCategory == option.value;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterPillHover(
                    isPC: DeviceUtils.isPC(),
                    isDefault: !isSelected,
                    title: option.label,
                    selectedOption: option,
                    onTap: () {
                      setState(() {
                        _selectedCategory = option.value;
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
