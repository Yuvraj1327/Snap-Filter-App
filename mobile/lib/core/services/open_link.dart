import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/messages.dart';
import '../l10n/l10n.dart';
import 'link_launcher.dart';

/// Opens [uri] in another app; tells the user plainly when nothing can open it.
Future<void> openLink(BuildContext context, WidgetRef ref, Uri uri) async {
  final opened = await ref.read(linkLauncherProvider).open(uri);
  if (!opened && context.mounted) {
    AppMessages.error(context, context.l10n.linkOpenFailed);
  }
}

/// Opens the mail app addressed to [email]. If there is no mail app, the address is
/// shown so the customer can write to it from anywhere.
Future<void> openEmail(BuildContext context, WidgetRef ref, String email, {String? subject}) async {
  final opened = await ref.read(linkLauncherProvider).open(mailtoUri(email, subject: subject));
  if (!opened && context.mounted) {
    AppMessages.error(context, context.l10n.supportNoEmailApp(email));
  }
}
