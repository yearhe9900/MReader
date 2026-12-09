// 宽屏内容宽度约束（平板 / 桌面）。
//
// 手机上内容天然小于上限，包一层无几何变化；桌面 / 超宽屏把阅读与设置内容
// 居中并限制最大宽度，避免「一行铺满 27 寸屏」。
import 'package:flutter/widgets.dart';

/// 设置 / 详情 / 统计等表单与列表页的最大内容宽度（dp）。
const double kAppMaxContentWidth = 1100;

/// 把 [child] 限制在 [maxWidth] 内并水平居中；高度取父级可用高度。
class AppContentConstraints extends StatelessWidget {
  const AppContentConstraints({
    super.key,
    required this.child,
    this.maxWidth = kAppMaxContentWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth > maxWidth
            ? maxWidth
            : constraints.maxWidth;
        final double? height =
            constraints.hasBoundedHeight ? constraints.maxHeight : null;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            height: height,
            child: child,
          ),
        );
      },
    );
  }
}
