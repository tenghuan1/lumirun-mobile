import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:smart_run_mobile/services/student/tile_cache_service.dart';

/// 统一的国内合规地图瓦片层。
///
/// 使用高德矢量瓦片（GCJ02 坐标系）。
/// 定位坐标需先通过 [CoordinateUtils.wgs84ToGcj02] 纠偏后再显示在地图上。
class MapTileLayer extends StatelessWidget {
  /// 是否启用瓦片淡入动画。静态展示（如成绩页截图式地图）建议关闭，
  /// 否则相机初始化时瓦片重载会停留在半透明状态，看起来像蒙了一层遮罩。
  final bool fadeIn;

  const MapTileLayer({super.key, this.fadeIn = true});

  @override
  Widget build(BuildContext context) {
    return TileLayer(
      // 使用 HTTPS 加载高德瓦片，避免明文传输被篡改
      // style=7 为标准彩色矢量地图；style=8 是高德灰白极简风格，整张图发灰，
      // 看起来像蒙了一层遮罩，成绩页对比之下尤其明显。
      urlTemplate: 'https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}',
      subdomains: const ['1', '2', '3', '4'],
      userAgentPackageName: 'com.smartrun.mobile',
      // 本地瓦片缓存：减少流量与弱网卡顿，可在「我的-地图缓存」中查看与清理
      tileProvider: CachedNetworkTileProvider(
        urlTemplate: 'https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}',
        subdomains: const ['1', '2', '3', '4'],
        userAgentPackageName: 'com.smartrun.mobile',
      ),
      tileDisplay:
          fadeIn ? const TileDisplay.fadeIn() : const TileDisplay.instantaneous(),
      // 高密度屏（iOS 3x / 安卓 2.75x）下若按 1x 请求瓦片，每片会被放大 2~3 倍
      // 渲染，路网糊成一片。开启 retina 模拟后改请求 z+1 的瓦片并以半尺寸绘制，
      // 清晰度明显提升（请求量增加，由本地瓦片缓存分担）。
      retinaMode: true,
      maxZoom: 19,
      maxNativeZoom: 19,
      panBuffer: 2,
      keepBuffer: 3,
    );
  }
}
