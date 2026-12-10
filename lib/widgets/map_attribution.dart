import 'package:flutter/material.dart';

/// 地图版权署名组件。
///
/// 当前使用高德地图瓦片，需保留高德地图版权信息。
/// 如后续切换其他瓦片源，请同步更新此组件。
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 8,
      bottom: 8,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.75),
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Text(
          '© 高德地图',
          style: TextStyle(fontSize: 9, color: Colors.black87),
        ),
      ),
    );
  }
}
