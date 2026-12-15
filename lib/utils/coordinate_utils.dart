import 'dart:math';

import 'package:latlong2/latlong.dart';

/// WGS84（GPS 原始坐标）与 GCJ02（火星坐标，国内地图通用）互转。
///
/// 国内地图瓦片（高德、腾讯）使用 GCJ02；GPS 芯片返回 WGS84。
/// 在地图上显示前，必须将 WGS84 转换为 GCJ02，否则会出现显著偏移。
class CoordinateUtils {
  static const double _pi = 3.1415926535897932384626;
  static const double _a = 6378245.0;
  static const double _ee = 0.00669342162296594323;

  /// 判断坐标是否在中国境外（境外不需要纠偏）。
  static bool _outOfChina(double lat, double lng) {
    return lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271;
  }

  static double _transformLat(double x, double y) {
    double ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(x.abs());
    ret += (20.0 * sin(6.0 * x * _pi) + 20.0 * sin(2.0 * x * _pi)) * 2.0 / 3.0;
    ret += (20.0 * sin(y * _pi) + 40.0 * sin(y / 3.0 * _pi)) * 2.0 / 3.0;
    ret += (160.0 * sin(y / 12.0 * _pi) + 320 * sin(y * _pi / 30.0)) * 2.0 / 3.0;
    return ret;
  }

  static double _transformLng(double x, double y) {
    double ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(x.abs());
    ret += (20.0 * sin(6.0 * x * _pi) + 20.0 * sin(2.0 * x * _pi)) * 2.0 / 3.0;
    ret += (20.0 * sin(x * _pi) + 40.0 * sin(x / 3.0 * _pi)) * 2.0 / 3.0;
    ret += (150.0 * sin(x / 12.0 * _pi) + 300.0 * sin(x / 30.0 * _pi)) * 2.0 / 3.0;
    return ret;
  }

  /// WGS84 -> GCJ02
  static ({double lat, double lng}) wgs84ToGcj02(double lat, double lng) {
    if (_outOfChina(lat, lng)) return (lat: lat, lng: lng);

    double dLat = _transformLat(lng - 105.0, lat - 35.0);
    double dLng = _transformLng(lng - 105.0, lat - 35.0);
    double radLat = lat / 180.0 * _pi;
    double magic = sin(radLat);
    magic = 1 - _ee * magic * magic;
    double sqrtMagic = sqrt(magic);
    dLat = (dLat * 180.0) / ((_a * (1 - _ee)) / (magic * sqrtMagic) * _pi);
    dLng = (dLng * 180.0) / (_a / sqrtMagic * cos(radLat) * _pi);
    return (lat: lat + dLat, lng: lng + dLng);
  }

  /// GCJ02 -> WGS84（粗略反算，通常用于测试）
  static ({double lat, double lng}) gcj02ToWgs84(double lat, double lng) {
    if (_outOfChina(lat, lng)) return (lat: lat, lng: lng);

    double dLat = _transformLat(lng - 105.0, lat - 35.0);
    double dLng = _transformLng(lng - 105.0, lat - 35.0);
    double radLat = lat / 180.0 * _pi;
    double magic = sin(radLat);
    magic = 1 - _ee * magic * magic;
    double sqrtMagic = sqrt(magic);
    dLat = (dLat * 180.0) / ((_a * (1 - _ee)) / (magic * sqrtMagic) * _pi);
    dLng = (dLng * 180.0) / (_a / sqrtMagic * cos(radLat) * _pi);
    return (lat: lat - dLat, lng: lng - dLng);
  }

  /// 业务坐标（GCJ02）转地图绘制坐标。
  ///
  /// 存储、上传、围栏判定统一使用 GCJ02；地图瓦片已换成天地图（WGS84），
  /// 所有点位在交给地图渲染前都要经过本方法反算，否则轨迹会整体偏移约 500 米。
  static LatLng gcj02ToLatLng(double lat, double lng) {
    final w = gcj02ToWgs84(lat, lng);
    return LatLng(w.lat, w.lng);
  }
}
