import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

/// 圖表的縱軸：整數刻度、格線、固定在左邊的金額（階段 13.1）。
///
/// fl_chart 的縱軸文字畫在圖表裡面，圖表左右捲動時會跟著捲走。所以縱軸改成自己畫：
/// 圖表本身不顯示左邊的文字，左邊另外放一欄 [ChartWithAxis]，用同一個 [AxisScale]
/// 算出每個刻度的高度，兩邊就會對齊。

/// 縱軸的範圍與刻度間隔。
class AxisScale {
  const AxisScale(this.min, this.max, this.step);

  final double min;
  final double max;
  final double step;

  /// 由下往上的每個刻度。
  List<double> get ticks => [
    for (var v = min; v <= max + step / 1000; v += step)
      // 浮點數累加會有誤差（0.1 + 0.2），四捨五入到 step 的倍數。
      (v / step).round() * step,
  ];

  /// 圖表的格線：每個刻度一條，0 那條深一點。
  FlGridData grid(ThemeData theme) => FlGridData(
    drawVerticalLine: false,
    horizontalInterval: step,
    checkToShowHorizontalLine: (_) => true,
    getDrawingHorizontalLine: (value) => FlLine(
      color: value.abs() < step / 1000
          ? theme.colorScheme.outline
          : theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
      strokeWidth: value.abs() < step / 1000 ? 1 : 0.6,
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is AxisScale &&
      other.min == min &&
      other.max == max &&
      other.step == step;

  @override
  int get hashCode => Object.hash(min, max, step);

  @override
  String toString() => 'AxisScale($min, $max, $step)';
}

/// 算出「好讀」的刻度：間隔是 1、2、2.5、5 乘上 10 的次方，
/// 例如 0、5千、1萬、1.5萬，而不是 0、2,026、4,052。
///
/// - 一定包含 0（長條從 0 開始畫）
/// - 刻度大約 [targetTicks] 格
/// - 全部是 0 時給 0～100，圖表才有高度可以畫
AxisScale niceScale(num minValue, num maxValue, {int targetTicks = 4}) {
  final lo = math.min(minValue, 0).toDouble();
  final hi = math.max(maxValue, 0).toDouble();
  if (hi - lo == 0) return const AxisScale(0, 100, 25);
  final rough = (hi - lo) / targetTicks;
  final magnitude = math.pow(10, (math.log(rough) / math.ln10).floor());
  final step = [
    for (final m in const [1, 2, 2.5, 5, 10]) m * magnitude,
  ].firstWhere((s) => s >= rough);
  final s = math.max(step.toDouble(), 1.0); // 金額是整數，間隔至少 1
  return AxisScale((lo / s).floor() * s, math.max((hi / s).ceil() * s, s), s);
}

/// 縱軸的金額：用「千」「萬」「億」縮短，縱軸才不會太寬。
///
/// 500 → `500`；5,000 → `5千`；2,500 → `2.5千`；15,000 → `1.5萬`；
/// 125,000 → `12.5萬`；120,000,000 → `1.2億`。
/// 刻度都是整齊的數字，最多兩位小數，不會有捨去誤差。
String formatAxisAmount(num value) {
  final v = value.round();
  final sign = v < 0 ? '-' : '';
  final n = v.abs();
  String scaled(int unit, String suffix) {
    final hundredths = (n * 100 / unit).round();
    final whole = hundredths ~/ 100;
    final frac = hundredths % 100;
    final decimals = frac == 0
        ? ''
        : frac % 10 == 0
        ? '.${frac ~/ 10}'
        : '.${frac.toString().padLeft(2, '0')}';
    return '$sign$whole$decimals$suffix';
  }

  if (n >= 100000000) return scaled(100000000, '億');
  if (n >= 10000) return scaled(10000, '萬');
  if (n >= 1000) return scaled(1000, '千');
  return '$sign$n';
}

/// 長條、點上方的簡短金額（數值標籤）：和縱軸同樣用千、萬，但只留一位小數。
/// 9,593 → `9.6千`；12,977 → `1.3萬`；850 → `850`。
String formatBarLabel(int value) {
  final sign = value < 0 ? '-' : '';
  final n = value.abs();
  String scaled(int unit, String suffix) {
    final tenths = (n * 10 / unit).round();
    final text = tenths % 10 == 0
        ? '${tenths ~/ 10}'
        : '${tenths ~/ 10}.${tenths % 10}';
    return '$sign$text$suffix';
  }

  if (n >= 100000000) return scaled(100000000, '億');
  if (n >= 10000) return scaled(10000, '萬');
  if (n >= 1000) return scaled(1000, '千');
  return '$sign$n';
}

/// 圖表下方月份、日期文字的高度（兩行），字體放大時跟著變高。
double bottomTitleHeight(BuildContext context, {int lines = 2}) =>
    MediaQuery.textScalerOf(context).scale(11) * 1.4 * lines + 8;

/// 圖表不顯示自己的縱軸文字（由 [ChartWithAxis] 畫）。
const noAxisTitles = AxisTitles();

/// 左邊固定的縱軸，右邊是圖表。圖表比可用寬度寬時，只有右邊可以左右捲動，
/// 一開始停在最右邊（最近的月份）。
///
/// [bottomReserved] 必須和圖表下方文字的 `reservedSize` 相同：
/// 縱軸的 0 才會和圖表的 0 在同一個高度。
class ChartWithAxis extends StatelessWidget {
  const ChartWithAxis({
    super.key,
    required this.scale,
    required this.height,
    required this.bottomReserved,
    required this.count,
    required this.perItem,
    required this.chart,
    this.hideLabels = false,
    this.widenWithText = true,
  });

  final AxisScale scale;
  final double height;
  final double bottomReserved;

  /// 有幾段（幾個月、幾天），每段至少要多寬。
  final int count;
  final double perItem;
  final Widget chart;

  /// 隱藏金額時，縱軸不顯示數字（格線照畫）。
  final bool hideLabels;

  /// 字體放大時，每段跟著加寬，下面的月份文字才不會擠在一起。
  final bool widenWithText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final labels = [
      for (final t in scale.ticks) (t, hideLabels ? '' : formatAxisAmount(t)),
    ];
    // 縱軸的寬度：量最長的那個刻度文字。
    var labelWidth = 0.0;
    for (final (_, text) in labels) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      labelWidth = math.max(labelWidth, painter.width);
      painter.dispose();
    }
    final axisWidth = hideLabels ? 8.0 : labelWidth + 8;
    final plotHeight = height - bottomReserved;
    final lineHeight = scaler.scale(style.fontSize ?? 11) * 1.4;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            key: const Key('chart-axis'),
            width: axisWidth,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (value, text) in labels)
                  Positioned(
                    right: 6,
                    top:
                        plotHeight *
                            (scale.max - value) /
                            (scale.max - scale.min) -
                        lineHeight / 2,
                    height: lineHeight,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(text, style: style, maxLines: 1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 「10月」三個字的寬度，再留一點間距。
                final per = widenWithText
                    ? math.max(perItem, scaler.scale(11) * 3.4)
                    : perItem;
                final width = count * per + 16;
                if (width <= constraints.maxWidth) return chart;
                // 左邊緣淡出：看得出左邊還有，可以往右滑看更早的月份。
                return ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => LinearGradient(
                    colors: const [Color(0x00000000), Color(0xFF000000)],
                    stops: [0, math.min(24 / rect.width, 1)],
                  ).createShader(rect),
                  child: SingleChildScrollView(
                    key: const Key('chart-scroll'),
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: SizedBox(width: width, height: height, child: chart),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 長條可以點的範圍：整個直欄（長條上方的空白也算），左右多 [horizontal]。
/// 不然很矮的長條（例如 100 元）幾乎點不到。
EdgeInsets columnTouch(double horizontal) =>
    EdgeInsets.fromLTRB(horizontal, 100000, horizontal, 100000);

/// 點到一根長條、一個點時浮出的提示框的樣子。
///
/// [beside] 不是 null 時，提示框放在長條的旁邊而不是上方，不會蓋住長條本身：
/// 選到的在右半邊時放左邊，在左半邊時放右邊。
BarTouchTooltipData barTooltip(
  ThemeData theme, {
  required BarTooltipItem? Function(BarChartGroupData group, int rodIndex) item,
  Color Function(BarChartGroupData group)? background,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  double margin = 6,
  ({int selected, int count})? beside,
}) => BarTouchTooltipData(
  tooltipHorizontalAlignment: beside == null
      ? FLHorizontalAlignment.center
      : beside.selected >= beside.count / 2
      ? FLHorizontalAlignment.left
      : FLHorizontalAlignment.right,
  tooltipHorizontalOffset: beside == null
      ? 0
      : beside.selected >= beside.count / 2
      ? -14
      : 14,
  getTooltipColor: background ?? (_) => theme.colorScheme.inverseSurface,
  tooltipPadding: padding,
  tooltipMargin: margin,
  maxContentWidth: 200,
  fitInsideHorizontally: true,
  fitInsideVertically: true,
  getTooltipItem: (group, groupIndex, rod, rodIndex) => item(group, rodIndex),
);

/// 提示框裡文字的樣式。
TextStyle tooltipTextStyle(ThemeData theme) => theme.textTheme.labelMedium!
    .copyWith(color: theme.colorScheme.onInverseSurface, height: 1.4);
