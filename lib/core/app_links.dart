import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// App 對外的網址：隱私權政策、意見回饋、原始碼（階段 15）。
///
/// 專案放在 GitHub：
/// - 隱私權政策放在 GitHub Pages（`docs/privacy.html`，GitHub Pages 發布 docs 資料夾）
/// - 意見回饋用 GitHub Issues，不公開 email
///
/// [githubUser] 留空時，「關於」裡不顯示這些連結，不會出現打不開的網址。
const githubUser = 'FantasyFrancis';
const githubRepo = 'centsible';

class AppLinks {
  const AppLinks({required this.user, required this.repo});

  final String user;
  final String repo;

  String get privacyPolicy => 'https://$user.github.io/$repo/privacy.html';
  String get feedback => 'https://github.com/$user/$repo/issues';
  String get sourceCode => 'https://github.com/$user/$repo';
  String get downloads => 'https://github.com/$user/$repo/releases';
}

/// 還沒設定 GitHub 帳號時是 null。
final appLinksProvider = Provider<AppLinks?>(
  (ref) => githubUser.isEmpty
      ? null
      : const AppLinks(user: githubUser, repo: githubRepo),
);

/// 用瀏覽器打開網址。測試時換成只記錄網址的假實作。
abstract class UrlOpener {
  /// 打不開（手機沒有瀏覽器）時回傳 false。
  Future<bool> open(String url);
}

class SystemUrlOpener implements UrlOpener {
  const SystemUrlOpener();

  @override
  Future<bool> open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

final urlOpenerProvider = Provider<UrlOpener>((ref) => const SystemUrlOpener());
