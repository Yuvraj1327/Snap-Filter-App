import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/link_launcher.dart';
import '../../../core/services/open_link.dart';
import '../../../shared/widgets/state_views.dart';

enum LegalDocument { terms, privacy }

/// Terms & Conditions / Privacy Policy.
///
/// The app contains no legal wording of its own. It links to the approved document
/// at the public URL set in configuration (TERMS_URL / PRIVACY_URL); until one is
/// set it says that the document is not published yet.
class LegalScreen extends ConsumerWidget {
  const LegalScreen({super.key, required this.document});

  final LegalDocument document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final config = ref.watch(appConfigProvider);
    final isTerms = document == LegalDocument.terms;
    final title = isTerms ? l10n.legalTermsTitle : l10n.legalPrivacyTitle;
    final name = isTerms ? l10n.legalDocTerms : l10n.legalDocPrivacy;
    final url = parseWebUrl(isTerms ? config.termsUrl : config.privacyUrl);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: EmptyState(
        icon: isTerms ? Icons.description_outlined : Icons.privacy_tip_outlined,
        title: title,
        message: url == null ? l10n.legalPlaceholder(name) : url.host,
        actionLabel: url == null ? null : l10n.legalReadOnline,
        onAction: url == null ? null : () => openLink(context, ref, url),
      ),
    );
  }
}
