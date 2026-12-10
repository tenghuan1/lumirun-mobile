/// 学期筛选工具类
///
/// 提供“当前学期”以及大学四年（大一上~大四下）共 8 个学期的判断与标签。
class SemesterHelper {
  /// 全部学期
  static const int all = -1;

  /// 当前学期
  static const int current = 0;

  /// 大一上 ~ 大四下：1~8
  static const List<int> indexes = [1, 2, 3, 4, 5, 6, 7, 8];

  static String label(int? value) {
    switch (value) {
      case all:
        return '全部学期';
      case current:
        return '当前学期';
      case 1:
        return '大一上';
      case 2:
        return '大一下';
      case 3:
        return '大二上';
      case 4:
        return '大二下';
      case 5:
        return '大三上';
      case 6:
        return '大三下';
      case 7:
        return '大四上';
      case 8:
        return '大四下';
      default:
        return '未知';
    }
  }

  /// 判断某条记录的跑步时间是否属于选中的学期。
  /// [gradeYear] 为学生入学届，如 2024。
  static bool matches(int? semester, DateTime runTime, int? gradeYear) {
    if (semester == null || semester == all) return true;
    if (semester == current) {
      final range = _currentSemesterRange(DateTime.now());
      return !runTime.isBefore(range[0]) && !runTime.isAfter(range[1]);
    }
    if (gradeYear == null) return false;
    final range = _semesterRange(gradeYear, semester);
    return !runTime.isBefore(range[0]) && !runTime.isAfter(range[1]);
  }

  /// 根据当前时间返回当前学期范围。
  static List<DateTime> _currentSemesterRange(DateTime now) {
    final month = now.month;
    if (month >= 2 && month <= 7) {
      // 春季学期：2月1日 - 7月31日
      return [
        DateTime(now.year, 2, 1),
        DateTime(now.year, 7, 31, 23, 59, 59),
      ];
    } else if (month >= 9 && month <= 12) {
      // 秋季学期：9月1日 - 次年1月31日
      return [
        DateTime(now.year, 9, 1),
        DateTime(now.year + 1, 1, 31, 23, 59, 59),
      ];
    } else if (month == 8) {
      return [
        DateTime(now.year, 9, 1),
        DateTime(now.year + 1, 1, 31, 23, 59, 59),
      ];
    } else {
      // 1月属于上一年秋季学期
      return [
        DateTime(now.year - 1, 9, 1),
        DateTime(now.year, 1, 31, 23, 59, 59),
      ];
    }
  }

  /// 返回某个入学届的第 [semesterIndex] 个学期（1~8）的时间范围。
  static List<DateTime> _semesterRange(int gradeYear, int semesterIndex) {
    // 第1学期：入学当年 9月 ~ 次年1月
    // 第2学期：入学次年 2月 ~ 7月
    // 第3学期：入学次年 9月 ~ 再次年1月
    // 依此类推
    final baseYear = gradeYear + ((semesterIndex - 1) ~/ 2);
    if (semesterIndex % 2 == 1) {
      // 奇数学期：秋季学期 9月 ~ 次年1月
      return [
        DateTime(baseYear, 9, 1),
        DateTime(baseYear + 1, 1, 31, 23, 59, 59),
      ];
    } else {
      // 偶数学期：春季学期 2月 ~ 7月
      return [
        DateTime(baseYear + 1, 2, 1),
        DateTime(baseYear + 1, 7, 31, 23, 59, 59),
      ];
    }
  }

  /// 根据跑步时间和入学届，返回属于第几学期（1~8），不属于则返回 null。
  static int? semesterOf(DateTime runTime, int gradeYear) {
    for (var i = 1; i <= 8; i++) {
      final range = _semesterRange(gradeYear, i);
      if (!runTime.isBefore(range[0]) && !runTime.isAfter(range[1])) {
        return i;
      }
    }
    return null;
  }
}
