import 'package:flutter/material.dart';

import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/theme/app_colors.dart';

/// 像素角色资源索引。所有素材随 App 打包，完全离线。
class MindlingMeta {
  static const List<String> artIds = <String>[
    'core',
    'finance',
    'strategy',
    'life',
    'tech',
    'inspector',
    'social',
    'expert',
  ];

  static String normalize(String artId) =>
      artIds.contains(artId) ? artId : 'expert';

  static String asset(String artId, MemberVisualState state) =>
      'assets/mindlings/${normalize(artId)}_${state.assetSuffix}.png';

  static String nameOf(String artId) => switch (normalize(artId)) {
    'core' => '主脑核心 · 零',
    'finance' => '财政议员 · 衡',
    'strategy' => '战略议员 · 辰',
    'life' => '生活议员 · 绒',
    'tech' => '科技议员 · 枢',
    'inspector' => '监察议员 · 棱',
    'social' => '社交议员 · 双',
    _ => '通用形态 · 自定义 / 临时专家',
  };

  static String formOf(String artId) => switch (normalize(artId)) {
    'core' => '菱形能量体 · 悬浮光核',
    'finance' => '几何晶体 · 切面',
    'strategy' => '漂浮星体 · 轨道环',
    'life' => '柔软不规则三瓣体',
    'tech' => '方形电路芯片 · 引脚',
    'inspector' => '不对称楔形 · 单眼',
    'social' => '双瓣生命体 · 触须',
    _ => '中性八边形 · 菱形徽记',
  };

  static Color accentOf(String artId) => switch (normalize(artId)) {
    'core' => AppColors.violet,
    'finance' => AppColors.amber,
    'strategy' => AppColors.blue,
    'life' => const Color(0xFFE88FA8),
    'tech' => AppColors.accent,
    'inspector' => AppColors.coral,
    'social' => AppColors.violet,
    _ => AppColors.graphite,
  };
}
