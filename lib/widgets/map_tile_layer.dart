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
      // 域名用 wprd：webrd 是网页端旧图源，CDN 缓存长期不刷新（实测 Age 达 11 天），
      // 底图数据明显滞后；wprd 为现行图源，同坐标瓦片内容更新。
      // scl=2：高德的 512px 高清瓦片开关（参数名是 scl 不是 scale，用 scale 无效），
      // 一块 512px 图绘制在 256 逻辑像素上，相当于把放大倍数从 3 倍降到 1.5 倍，
      // 高分屏下路网与文字明显变清楚；流量约为普通瓦片的 3 倍，由本地缓存分担。
      urlTemplate: 'https://wprd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=2&style=7&x={x}&y={y}&z={z}',
      subdomains: const ['1', '2', '3', '4'],
      userAgentPackageName: 'com.smartrun.mobile',
      // 本地瓦片缓存：减少流量与弱网卡顿，可在「我的-地图缓存」中查看与清理
      tileProvider: CachedNetworkTileProvider(
        urlTemplate: 'https://wprd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=2&style=7&x={x}&y={y}&z={z}',
        subdomains: const ['1', '2', '3', '4'],
        userAgentPackageName: 'com.smartrun.mobile',
      ),
      tileDisplay:
          fadeIn ? const TileDisplay.fadeIn() : const TileDisplay.instantaneous(),
      // retinaMode 需配合 URL 中的 {r} 占位符使用，高德瓦片没有该占位符，
      // 开启后 flutter_map 会按 z+1 请求并缩小绘制，实测整屏空白，故保持关闭。
      retinaMode: false,
      maxZoom: 19,
      maxNativeZoom: 18,
      panBuffer: 2,
      keepBuffer: 3,
    );
  }
}
