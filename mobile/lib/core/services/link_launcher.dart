import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../utils/app_logger.dart';

/// Opens web links and `mailto:` addresses in another app. Behind an interface
/// so screens can be tested, and so a missing browser/mail app is handled in one place.
abstract interface class LinkLauncher {
  /// Returns false when nothing could handle [uri] (never throws).
  Future<bool> open(Uri uri);
}

class UrlLauncherLinkLauncher implements LinkLauncher {
  const UrlLauncherLinkLauncher();

  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object catch (e) {
      AppLogger.error('Could not open $uri', e);
      return false;
    }
  }
}

final linkLauncherProvider = Provider<LinkLauncher>((ref) => const UrlLauncherLinkLauncher());

/// Only http(s) links from configuration are ever opened.
Uri? parseWebUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !uri.hasAuthority) return null;
  return (uri.scheme == 'https' || uri.scheme == 'http') ? uri : null;
}

Uri mailtoUri(String email, {String? subject}) => Uri(
      scheme: 'mailto',
      path: email.trim(),
      // Uri.query would encode spaces as '+', which some mail apps show literally.
      query: subject == null ? null : 'subject=${Uri.encodeComponent(subject)}',
    );
