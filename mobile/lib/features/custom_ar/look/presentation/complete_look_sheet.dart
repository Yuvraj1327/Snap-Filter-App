import 'package:flutter/material.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../theme/app_spacing.dart';
import '../../../filters/presentation/filter_preview_image.dart';
import '../../prototype/domain/custom_ar_catalog.dart';
import '../../prototype/domain/look_rules.dart';

/// "Preview Complete Look": pick one hairstyle, one beard and one moustache and see them together on the same face. Used by the
/// live camera (dark glass over the preview) and by the still-photo preview of the gallery (light card).
///
/// It only shows state and reports taps; the rules (one per layer, no second moustache next to a beard that has one) live in
/// [LookSelection.choose] and the engine applies them, so the camera and the photo behave identically.
class CompleteLookSheet extends StatelessWidget {
  const CompleteLookSheet({
    super.key,
    required this.library,
    required this.look,
    required this.loadingId,
    required this.onChoose,
    required this.onRemove,
    required this.onReset,
    this.photo = false,
    this.dark = true,
  });

  final CustomArLibrary library;
  final LookSelection look;

  /// The filter id whose model is being loaded right now, if any.
  final String? loadingId;
  final ValueChanged<CustomArFilterSpec> onChoose;
  final ValueChanged<LookSlot> onRemove;
  final VoidCallback onReset;

  /// A still photo (the intro says "this photo"), not the live camera.
  final bool photo;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final sub = dark ? Colors.white70 : Theme.of(context).colorScheme.onSurfaceVariant;
    final bg = dark ? const Color(0xE6121212) : Theme.of(context).colorScheme.surface;
    return Material(
      key: const Key('complete-look-sheet'),
      color: bg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.58),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.sm, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l10n.lookTitle, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: fg, fontWeight: FontWeight.w700)),
                    ),
                    TextButton(
                      key: const Key('look-reset'),
                      onPressed: look.isEmpty ? null : onReset,
                      child: Text(l10n.lookResetAll),
                    ),
                    TextButton(
                      key: const Key('look-done'),
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(l10n.lookClose),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                child: Text(photo ? l10n.lookIntroPhoto : l10n.lookIntro, style: TextStyle(color: sub, fontSize: 13)),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final slot in LookSlot.values) _SlotRow(slot: slot, sheet: this, fg: fg, sub: sub),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotRow extends StatelessWidget {
  const _SlotRow({required this.slot, required this.sheet, required this.fg, required this.sub});

  final LookSlot slot;
  final CompleteLookSheet sheet;
  final Color fg;
  final Color sub;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final chosen = sheet.look[slot];
    final blocked = slot == LookSlot.moustache && sheet.look.moustacheBlocked;
    final options = sheet.library.ofSlot(slot).toList();
    final title = switch (slot) {
      LookSlot.hair => l10n.lookSlotHair,
      LookSlot.beard => l10n.lookSlotBeard,
      LookSlot.moustache => l10n.lookSlotMoustache,
    };
    final status = blocked ? l10n.lookIncludedIn(sheet.look.beard!.name) : (chosen?.name ?? l10n.lookEmptySlot);
    return Padding(
      key: Key('look-row-${slot.name}'),
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Row(
              children: [
                Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    status,
                    key: Key('look-status-${slot.name}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: chosen != null ? fg : sub, fontSize: 13),
                  ),
                ),
                if (chosen != null)
                  IconButton(
                    key: Key('look-remove-${slot.name}'),
                    tooltip: l10n.lookRemove(chosen.name),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded, color: sub, size: 20),
                    onPressed: () => sheet.onRemove(slot),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 92,
            child: options.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: Align(alignment: Alignment.centerLeft, child: Text(l10n.lookNoStyles, style: TextStyle(color: sub, fontSize: 13))),
                  )
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    itemCount: options.length,
                    itemBuilder: (_, i) => _Option(
                      spec: options[i],
                      selected: chosen?.filterId == options[i].filterId,
                      loading: sheet.loadingId == options[i].filterId,
                      // A moustache next to a beard that has one is not offered (it would be drawn twice).
                      enabled: !blocked,
                      dark: sheet.dark,
                      onTap: () => sheet.onChoose(options[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.spec, required this.selected, required this.loading, required this.enabled, required this.dark, required this.onTap});

  final CustomArFilterSpec spec;
  final bool selected;
  final bool loading;
  final bool enabled;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring = selected ? (dark ? Colors.white : scheme.primary) : (dark ? Colors.white30 : scheme.outlineVariant);
    final text = dark ? Colors.white : scheme.onSurface;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Semantics(
        button: true,
        selected: selected,
        enabled: enabled,
        label: spec.name,
        child: InkWell(
          key: Key('look-option-${spec.filterId}'),
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 72,
            child: Column(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dark ? Colors.white12 : scheme.surfaceContainerHighest,
                    border: Border.all(color: ring, width: selected ? 3 : 1.2),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FilterPreviewImage(
                        asset: spec.thumbnailAsset,
                        url: spec.thumbnailUrl,
                        cacheWidth: 180,
                        placeholder: Icon(spec.slot == LookSlot.hair ? Icons.face_retouching_natural : Icons.face_6, color: dark ? Colors.white54 : scheme.outline),
                      ),
                      if (loading)
                        const ColoredBox(
                          color: Colors.black54,
                          child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  spec.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: selected ? text : text.withValues(alpha: 0.75), fontSize: 11, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
