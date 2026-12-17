import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:smart_run_mobile/services/student/tile_cache_service.dart';

/// 底图样式。
enum MapTileStyle {
  /// 矢量底图：浅色路网，跑步过程中便于看清路名与走向。
  vector,

  /// 卫星影像：细节丰富、底色深，跑完回看轨迹时轨迹线更醒目。
  satellite,
}

/// 统一的国内合规地图瓦片层。
///
/// 使用天地图（国家地理信息公共服务平台）的球面墨卡托栅格瓦片，
/// 坐标系为 WGS84（CGCS2000），与 GPS 原始坐标及后端存储坐标完全一致，
/// 全链路无需任何坐标纠偏。
class MapTileLayer extends StatefulWidget {
  /// 是否启用瓦片淡入动画。静态展示（如成绩页截图式地图）建议关闭，
  /// 否则相机初始化时瓦片重载会停留在半透明状态，看起来像蒙了一层遮罩。
  final bool fadeIn;

  /// 高分屏下是否使用高清瓦片。
  /// 天地图没有独立的 @2x 瓦片地址，开启后由 flutter_map 请求 z+1 瓦片并缩小绘制。
  /// 仅用于缩放级别受限的静态地图，避免实时地图高缩放时超出瓦片层级。
  final bool highResolution;

  /// 底图样式，默认矢量底图。
  final MapTileStyle style;

  const MapTileLayer({
    super.key,
    this.fadeIn = true,
    this.highResolution = false,
    this.style = MapTileStyle.vector,
  });

  @override
  State<MapTileLayer> createState() => _MapTileLayerState();
}

class _MapTileLayerState extends State<MapTileLayer> {
  /// 天地图开发者 Key（浏览器端类型，Android/iOS 通用）
  static const String _tk = '64658ce327c73bbbc25480d48f787a7e';
  static const List<String> _subdomains = ['0', '1', '2', '3', '4', '5', '6', '7'];

  /// 注记层显示的最小缩放级别。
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
    final isSatellite = widget.style == MapTileStyle.satellite;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 卫星影像为 img，矢量底图为 vec
        _buildLayer(isSatellite ? 'img' : 'vec', display, isBase: true),
        // 注记层必须叠在底图之上，否则地图没有地名与路名。
        // 矢量底图对应 cva，卫星影像对应 cia。
        if (_showLabels)
          IgnorePointer(
            child: _buildLayer(
              isSatellite ? 'cia' : 'cva',
              const TileDisplay.instantaneous(),
            ),
          ),
      ],
    );
  }

  Widget _buildLayer(String layer, TileDisplay display, {bool isBase = false}) {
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
      // 底图瓦片加载失败时给出明确提示，避免整片空白被误认为“地图看不清”
      tileBuilder: isBase
          ? (context, tileWidget, tile) {
              if (tile.loadError) {
                return const ColoredBox(
                  color: Color(0xFF2B2F33),
                  child: Center(
                    child: Icon(
                      Icons.map_outlined,
                      size: 16,
                      color: Colors.white24,
                    ),
                  ),
                );
              }
              return tileWidget;
            }
          : null,
      retinaMode: widget.highResolution && RetinaMode.isHighDensity(context),
      maxZoom: 19,
      maxNativeZoom: 18,
      panBuffer: 2,
      keepBuffer: 3,
    );
  }
}
