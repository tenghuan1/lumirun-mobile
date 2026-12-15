import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:smart_run_mobile/services/student/tile_cache_service.dart';

/// 统一的国内合规地图瓦片层。
///
/// 使用天地图（国家地理信息公共服务平台）的球面墨卡托栅格瓦片，
/// 坐标系为 WGS84（CGCS2000），与 GPS 原始坐标一致。
/// 展示的 GCJ02 历史点位需先经 CoordinateUtils.gcj02ToWgs84 反算。
class MapTileLayer extends StatelessWidget {
  /// 是否启用瓦片淡入动画。静态展示（如成绩页截图式地图）建议关闭，
  /// 否则相机初始化时瓦片重载会停留在半透明状态，看起来像蒙了一层遮罩。
  final bool fadeIn;

  const MapTileLayer({super.key, this.fadeIn = true});

  /// 天地图开发者 Key（浏览器端类型，Android/iOS 通用）
  static const String _tk = '64658ce327c73bbbc25480d48f787a7e';
  static const List<String> _subdomains = ['0', '1', '2', '3', '4', '5', '6', '7'];

  /// 天地图 WMTS 瓦片地址。_w 后缀表示球面墨卡托，与 flutter_map 的 EPSG:3857 一致。
  static String _url(String layer) =>
      'https://t{s}.tianditu.gov.cn/${layer}_w/wmts?SERVICE=WMTS&REQUEST=GetTile'
      '&VERSION=1.0.0&LAYER=$layer&STYLE=default&TILEMATRIXSET=w'
      '&FORMAT=tiles&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}&tk=$_tk';

  @override
  Widget build(BuildContext context) {
    final display = fadeIn
        ? const TileDisplay.fadeIn()
        : const TileDisplay.instantaneous();
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildLayer('vec', display),
        // cva 是地名与道路注记的独立透明图层，必须叠在路网之上，否则地图没有文字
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
      userAgentPackageName: 'com.smartrun.mobile',
      // 本地瓦片缓存：减少流量与弱网卡顿，可在「我的-地图缓存」中查看与清理
      tileProvider: CachedNetworkTileProvider(
        urlTemplate: url,
        subdomains: _subdomains,
        userAgentPackageName: 'com.smartrun.mobile',
      ),
      tileDisplay: display,
      retinaMode: false,
      maxZoom: 19,
      maxNativeZoom: 18,
      panBuffer: 2,
      keepBuffer: 3,
    );
  }
}
