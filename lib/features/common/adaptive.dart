import 'package:material_ui/material_ui.dart';

/// 大螢幕（iPad、手機橫放）的版面規則（階段 17）。
///
/// 分界參考 Material Design 的「視窗大小分類」：
/// - 寬度小於 600：手機直放，底部導覽列，內容佔滿寬度
/// - 600 以上：導覽列改到左側；清單、表單限制寬度置中
/// - 內容區有 640 以上：統計頁的圓餅圖和排行、報表的表格和排行左右並排
const wideLayoutBreakpoint = 600.0;
const twoColumnBreakpoint = 640.0;

/// 清單、表單最寬多少。再寬的話，左邊的名稱和右邊的金額離太遠，眼睛要跑很遠。
const readableMaxWidth = 720.0;

/// 整個視窗夠不夠寬，要不要用大螢幕的版面（左側導覽列）。
bool isWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideLayoutBreakpoint;

/// 把內容限制在 [maxWidth] 以內、水平置中。窄螢幕上完全沒有作用。
///
/// 用在各畫面 Scaffold 的 body：AppBar 仍然佔滿寬度（和 iPad 內建的 App 一樣），
/// 只有內容縮到中間。
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({
    super.key,
    this.maxWidth = readableMaxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// 內容區夠寬時，[first] 和 [second] 左右並排；不夠寬時上下排。
///
/// 用 LayoutBuilder 量的是「這個元件拿到的寬度」，不是整個螢幕：
/// iPad 上左側導覽列佔掉的寬度已經扣掉了。
class TwoColumns extends StatelessWidget {
  const TwoColumns({
    super.key,
    required this.first,
    required this.second,
    this.divider,
  });

  final Widget first;
  final Widget second;

  /// 上下排時，兩塊中間要放的東西（例如分隔線）；並排時不用。
  final Widget? divider;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < twoColumnBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, ?divider, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}
