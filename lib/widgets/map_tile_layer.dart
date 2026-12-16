import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:smart_run_mobile/services/student/tile_cache_service.dart';

/// 统一的国内合规地图瓦片层。
///
/// 使用天地图（国家地理信息公共服务平台）的球面墨卡托栅格瓦片，
/// 坐标系为 WGS84（CGCS2000），与 GPS 原始坐标一致。
/// 展示的 GCJ02 历史点位需先经 CoordinateUtils.gcj02ToWgs84 反算。
class MapTileLayer extends StatefulWidget {
  /// 是否启用瓦片淡入动画。静态展示（如成绩页截图式地图）建议关闭，
  /// 否则相机初始化时瓦片重载会停留在半透明状态，看起来像蒙了一层遮罩。
  final bool fadeIn;

  /// 高分屏下是否使用高清瓦片。
  /// 天地图没有独立的 @2x 瓦片地址，开启后由 flutter_map 请求 z+1 瓦片并缩小绘制。
  /// 仅用于缩放级别受限的静态地图，避免实时地图高缩放时超出瓦片层级。
  final bool highResolution;

  const MapTileLayer({
    super.key,
    this.fadeIn = true,
    this.highResolution = false,
  });

  @override
  State<MapTileLayer> createState() => _MapTileLayerState();
}

class _MapTileLayerState extends State<MapTileLayer> {
  /// 天地图开发者 Key（浏览器端类型，Android/iOS 通用）
  static const String _tk = '64658ce327c73bbbc25480d48f787a7e';
  static const List<String> _subdomains = ['0', '1', '2', '3', '4', '5', '6', '7'];

  /// 注记层（cva）显示的最小缩放级别。
  /// 低缩放下地名/路名小到无法辨认，且注记瓦片与底图瓦片一一对应，
  /// 叠加显示会让天地图配额请求量翻倍，故默认不加载。
  static const double _labelMinZoom = 13;

  /// 当前是否需要叠加注记层。
  bool _showLabels = true;

  /// 天地图 WMTS 瓦片地址。_w 后缀表示球面墨卡托，与 flutter_map 的 EPSG:3857 一致。
  static String _url(String layer) =>
      'https://t{s}.tianditu.gov.cn/${layer}_w/wmts?SERVICE=WMTS&REQUEST=GetTile'
      '&VERSION=1.0.0&LAYER=$layer&STYLE=default&TILEMATRIXSET=w'
      '&FORMAT=tiles&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}&tk=$_tk';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!mounted) return;
    final camera = MapCamera.maybeOf(context);
    if (camera == null) return;
    // 只在跨过阈值时重建，平移/缩放过程中的其它相机变化不再重建瓦片层
    final show = camera.zoom >= _labelMinZoom;
    if (show != _showLabels) {
      setState(() => _showLabels = show);
    }
  }

  @override
  Widget build(BuildContext context) {
    final display = widget.fadeIn
        ? const TileDisplay.fadeIn()
        : const TileDisplay.instantaneous();
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildLayer('vec', display),
        // cva 是地名与道路注记的独立透明图层，必须叠在路网之上，否则地图没有文字
        if (_showLabels)
          IgnorePointer(
            child: _buildLayer('cva', const TileDisplay.instantaneous()),
          ),
      ],
    );
  }

  Widget _buildLayer(String layer, TileDisplay display) {
    final url = _url(layer);
    return TileLayer(
      urlTemplate: url,
      subdomains: _subdomains,
      // 本地瓦片缓存：减少流量与弱网卡顿，可在「我的-地图缓存」中查看与清理
      // 瓦片请求 UA 由 CachedNetworkTileProvider 统一设为浏览器 UA（天地图反爬校验）
      tileProvider: CachedNetworkTileProvider(
        urlTemplate: url,
        subdomains: _subdomains,
      ),
      tileDisplay: display,
      retinaMode: widget.highResolution && RetinaMode.isHighDensity(context),
      maxZoom: 19,
      maxNativeZoom: 18,
      panBuffer: 2,
      keepBuffer: 3,
    );
  }
}
