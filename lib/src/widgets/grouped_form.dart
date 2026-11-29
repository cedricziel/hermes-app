import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/app_icons.dart';
import '../theme/focus_ring.dart';
import '../theme/hermes_theme.dart';
import '../theme/platform_chrome.dart';
import 'adaptive_popup_menu_button.dart';
import 'adaptive_tab_bar.dart';
import 'grouped_list.dart';
import 'shrink_to_fit_text.dart';

/// A labelled value that opens a picker: on iOS the value muted before the
/// chevron, on Material under the label, and on the Mac in a pop-up button.
/// While [busy] it shows progress and ignores taps.
class GroupedValueRow extends StatelessWidget {
  const GroupedValueRow({
    super.key,
    required this.title,
    required this.value,
    this.caption,
    this.warning,
    this.busy = false,
    this.onTap,
  }) : _inMenu = false;

  const GroupedValueRow._inMenu({
    required this.title,
    required this.value,
    this.warning,
  }) : caption = null,
       busy = false,
       onTap = null,
       _inMenu = true;

  final String title;
  final String value;

  /// A muted line under the label, such as the model's provider.
  final String? caption;
  final String? warning;
  final bool busy;
  final VoidCallback? onTap;

  /// Drawn as tappable while the tap goes to the menu button around it.
  final bool _inMenu;

  @override
  Widget build(BuildContext context) {
    final chrome = platformChromeOf(context);
    final onTap = busy ? null : this.onTap;
    final enabled = onTap != null || _inMenu;
    final progress = busy
        ? SizedBox.square(
            dimension: chrome == PlatformChrome.macos ? 14 : 18,
            child: const CircularProgressIndicator.adaptive(strokeWidth: 2),
          )
        : null;
    return switch (chrome) {
      PlatformChrome.material => GroupedRow(
        title: title,
        subtitle: value,
        caption: caption,
        warning: warning,
        trailing: progress,
        chevron: false,
        onTap: onTap,
      ),
      // One semantics node for the row, as the row's own merge makes it, so
      // the LayoutBuilder above it adds no node of its own.
      PlatformChrome.macos => MergeSemantics(
        child: LayoutBuilder(
          builder: (context, box) => GroupedRow(
            title: title,
            // The pop-up takes the rest of the row, so the title keeps a third
            // of it and wraps.
            titleMaxLines: 2,
            caption: caption,
            warning: warning,
            // The pop-up draws its own ring, so the row must not draw a second
            // one round the whole row when the pop-up has focus.
            focusable: false,
            trailing:
                progress ??
                _PopUpValue(
                  value: value,
                  enabled: enabled,
                  onPressed: onTap,
                  maxWidth: _popUpMaxWidth(context, box.maxWidth, title),
                  tooltip: !_inMenu,
                  inMenu: _inMenu,
                ),
          ),
        ),
      ),
      // The value stays inside the row's tap target, which a trailing
      // widget beside a tappable GroupedRow would not.
      PlatformChrome.ios => _tappable(
        onTap,
        GroupedRow(
          title: title,
          caption: caption,
          warning: warning,
          // Beside the title while both fit on one line, under it otherwise.
          value: progress == null ? value : null,
          valueStyle: const TextStyle(),
          stackCrampedValue: true,
          wrapWhenStacked: true,
          trailing: progress,
          chevron: enabled,
        ),
      ),
    };
  }

  /// The widest the Mac pop-up gets in a row [rowWidth] wide: at most 260,
  /// and what is left once the title has its longest word or a third of the
  /// row inside its padding, whichever is wider, and the gap to the pop-up.
  /// The longest word is reserved only while the pop-up keeps room for its
  /// chrome and about three characters of the value and an ellipsis;
  /// otherwise the title gets a third.
  static double _popUpMaxWidth(
    BuildContext context,
    double rowWidth,
    String title,
  ) {
    final inner = rowWidth - 2 * GroupedMetrics.of(context).rowPadding;
    // The row draws its text over its Material's body style, so both the
    // title word and the pop-up text are measured in that.
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final style = base.copyWith(fontSize: GroupedMetrics.of(context).titleSize);
    var word = 0.0;
    for (final part in title.split(RegExp(r'(?<=-)|\s+'))) {
      if (part.isEmpty) continue;
      word = math.max(word, measureRowText(context, part, style));
    }
    // The pop-up's padding, gap and chevron, and "Abc…" at its 12 pt size.
    final readable =
        31 +
        measureRowText(
          context,
          'Abc…',
          base.merge(_popUpTextStyle(Colors.transparent)),
        );
    final wordMin = word + 1;
    final titleMin = inner - 8 - wordMin >= readable
        ? math.max(inner / 3, wordMin)
        : inner / 3;
    return math.max(32, math.min(260, inner - 8 - titleMin));
  }

  static Widget _tappable(VoidCallback? onTap, Widget row) => onTap == null
      ? row
      : MergeSemantics(
          child: Semantics(
            button: true,
            child: GroupedRowInk(onTap: onTap, child: row),
          ),
        );
}

TextStyle _popUpTextStyle(Color color) => TextStyle(fontSize: 12, color: color);

/// A Mac pop-up button showing [value].
class _PopUpValue extends StatelessWidget {
  const _PopUpValue({
    required this.value,
    required this.enabled,
    required this.onPressed,
    required this.inMenu,
    required this.maxWidth,
    required this.tooltip,
  });

  final String value;
  final bool enabled;

  /// Whether a menu button round the row takes the focus and the tap.
  final bool inMenu;
  final VoidCallback? onPressed;
  final double maxWidth;

  /// Whether a tooltip shows the whole [value], for a pop-up whose own menu
  /// does not.
  final bool tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = enabled ? scheme.onSurface : context.hermesColors.subtleText;
    final radius = BorderRadius.circular(6);
    final face = Padding(
      padding: const EdgeInsets.fromLTRB(9, 2, 6, 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _popUpTextStyle(color),
            ),
          ),
          AppIcon(AppIcons.expandMore, size: 12, color: color),
        ],
      ),
    );
    final onPressed = this.onPressed;
    final pill = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: scheme.outline),
        ),
        child: onPressed == null
            ? face
            : Semantics(
                button: true,
                value: value,
                onTap: onPressed,
                excludeSemantics: true,
                // The row has 12 pt of padding round it: the ring goes
                // outside.
                child: FocusRing.outside(
                  radius: 6,
                  child: InkWell(
                    borderRadius: radius,
                    onTap: onPressed,
                    child: face,
                  ),
                ),
              ),
      ),
    );
    // In a menu the button round the row takes the focus, not the face.
    final ringed = inMenu
        ? AncestorFocusRing.outside(radius: 6, child: pill)
        : pill;
    return tooltip
        ? Tooltip(message: value, excludeFromSemantics: true, child: ringed)
        : ringed;
  }
}

/// A [GroupedValueRow] whose tap opens a menu of [options], the [selected]
/// one checked.
class GroupedMenuRow<T> extends StatelessWidget {
  const GroupedMenuRow({
    super.key,
    required this.title,
    required this.options,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    this.placeholder = '',
    this.warning,
  });

  final String title;
  final List<T> options;
  final String Function(T option) labelOf;
  final T? selected;
  final ValueChanged<T> onSelected;

  /// The value shown while nothing is [selected].
  final String placeholder;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    final value = selected == null ? placeholder : labelOf(selected);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: AdaptivePopupMenuButton<T>(
          tooltip: '',
          focusRadius: GroupedMetrics.of(context).radius,
          focusInside: true,
          padding: EdgeInsets.zero,
          position: PopupMenuPosition.under,
          onSelected: onSelected,
          itemBuilder: (_) => [
            for (final option in options)
              CheckedPopupMenuItem<T>(
                value: option,
                checked: option == selected,
                child: Text(labelOf(option)),
              ),
          ],
          child: GroupedValueRow._inMenu(
            title: title,
            value: value,
            warning: warning,
          ),
        ),
      ),
    );
  }
}

/// A borderless text field in a group: on Apple platforms a one-line field
/// sits beside its [label] and a longer one shows [hint] (or the label) as
/// its placeholder, as iOS Settings does; on Material the label floats over
/// the text inside the card.
class GroupedTextFieldRow extends StatelessWidget {
  const GroupedTextFieldRow({
    super.key,
    required this.label,
    this.hint,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
    this.autofocus = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.monospace = false,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.enableIMEPersonalizedLearning = true,
    this.textInputAction,
    this.errorText,
    this.errorMaxLines,
    this.trailing,
    this.autofillHints,
    this.smartDashesType,
    this.smartQuotesType,
    this.labelWidth,
  }) : assert(controller == null || initialValue == null);

  final String label;
  final String? hint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final int? minLines;
  final int? maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final bool autofocus;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool monospace;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final bool enableIMEPersonalizedLearning;
  final TextInputAction? textInputAction;
  final String? errorText;
  final int? errorMaxLines;

  /// A control at the end of the row, such as a Show/Hide button.
  final Widget? trailing;

  /// What the platform may autofill. Null, the default, turns autofill off;
  /// any list, even an empty one, opts the field in.
  final Iterable<String>? autofillHints;
  final SmartDashesType? smartDashesType;
  final SmartQuotesType? smartQuotesType;

  /// The width of the label column on Apple platforms, so the fields of
  /// several rows start at the same x (see [groupedLabelWidth]). Null leaves
  /// the label and the field to share the row.
  final double? labelWidth;

  @override
  Widget build(BuildContext context) {
    final metrics = GroupedMetrics.of(context);
    final scheme = Theme.of(context).colorScheme;
    final muted = context.hermesColors.subtleText;
    final apple = platformChromeOf(context).isApple;
    final oneLine = maxLines == 1;
    final style = TextStyle(
      fontSize: monospace ? metrics.footerSize : metrics.titleSize,
      fontFamily: monospace ? 'monospace' : null,
      color: scheme.onSurface,
    );
    final hintStyle = TextStyle(fontSize: metrics.titleSize, color: muted);
    final InputDecoration decoration;
    if (apple) {
      // Borderless in every state: the group's card is the field's edge, and
      // the theme's focus outline is for a field that stands on its own.
      decoration =
          InputDecoration.collapsed(
            hintText: oneLine ? hint : hint ?? label,
            hintStyle: hintStyle,
          ).copyWith(
            filled: false,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          );
    } else {
      decoration = InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: hintStyle,
        filled: false,
        suffixIcon: trailing,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(
          vertical: metrics.rowVerticalPadding,
        ),
      );
    }
    final field = TextFormField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      readOnly: readOnly,
      obscureText: obscureText,
      enableIMEPersonalizedLearning: enableIMEPersonalizedLearning,
      textInputAction: textInputAction,
      initialValue: initialValue,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      textCapitalization: textCapitalization,
      autofocus: autofocus,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      autofillHints: autofillHints,
      smartDashesType: smartDashesType,
      smartQuotesType: smartQuotesType,
      style: style,
      decoration: decoration.copyWith(
        errorText: errorText,
        errorMaxLines: errorMaxLines,
      ),
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
    );
    final Widget content;
    // At a large text size the label would leave the field a sliver, so it
    // sits above the field instead.
    final stackLabel = MediaQuery.textScalerOf(context).scale(14) > 21;
    if (apple && oneLine && stackLabel) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: metrics.titleSize,
              color: scheme.onSurface,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Semantics(label: label, child: field),
              ),
              ?trailing,
            ],
          ),
        ],
      );
    } else if (apple && oneLine) {
      final width = labelWidth;
      final labelText = Text(
        label,
        style: TextStyle(fontSize: metrics.titleSize, color: scheme.onSurface),
      );
      content = Row(
        children: [
          if (width == null)
            Flexible(child: labelText)
          else
            SizedBox(width: width, child: labelText),
          SizedBox(width: metrics.leadingGap + 4),
          Expanded(
            child: Semantics(label: label, child: field),
          ),
          ?trailing,
        ],
      );
    } else if (apple) {
      content = trailing == null
          ? Semantics(label: label, child: field)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(label: label, child: field),
                ),
                trailing!,
              ],
            );
    } else {
      content = field;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.rowMinHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: metrics.rowPadding,
          vertical: apple ? metrics.rowVerticalPadding + 4 : 0,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: content,
        ),
      ),
    );
  }
}

/// A choice between a few [segments] across a group's row: a sliding
/// segmented control on Apple platforms, a [PillSegmentedControl] on
/// Material.
class GroupedSegmentedRow<T extends Object> extends StatelessWidget {
  const GroupedSegmentedRow({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final metrics = GroupedMetrics.of(context);
    final scheme = Theme.of(context).colorScheme;
    final chrome = platformChromeOf(context);
    final Widget control = chrome.isApple
        ? FocusRing.outside(
            radius: 9,
            child: CupertinoSlidingSegmentedControl<T>(
              groupValue: value,
              backgroundColor: scheme.surfaceContainerHighest,
              thumbColor: scheme.surface,
              padding: const EdgeInsets.all(2),
              children: {
                for (final MapEntry(key: segment, value: label)
                    in segments.entries)
                  segment: Semantics(
                    button: true,
                    selected: segment == value,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ShrinkToFitText(
                        label,
                        style: TextStyle(
                          fontSize: chrome == PlatformChrome.macos ? 12 : 13,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
              },
              onValueChanged: (segment) {
                if (segment != null) onChanged(segment);
              },
            ),
          )
        : PillSegmentedControl<T>(
            value: value,
            segments: segments,
            onChanged: onChanged,
          );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.rowPadding,
        vertical: 8,
      ),
      child: control,
    );
  }
}

/// A note under a group drawn apart from its [GroupedSection], such as a
/// preview that needs its own key, or with [error] why a form could not be
/// saved.
class GroupedFooter extends StatelessWidget {
  const GroupedFooter(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final metrics = GroupedMetrics.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.rowPadding,
        error ? 12 : 6,
        metrics.rowPadding,
        0,
      ),
      // A screen reader reads an error out as soon as it shows.
      child: Semantics(
        liveRegion: error,
        child: Text(
          text,
          style: TextStyle(
            fontSize: metrics.footerSize,
            color: error
                ? Theme.of(context).colorScheme.error
                : context.hermesColors.subtleText,
          ),
        ),
      ),
    );
  }
}

/// The label column to give every [GroupedTextFieldRow] of a form so their
/// fields start at the same x: the widest of [labels] at the row's text size,
/// at most [maxFraction] of [available].
double groupedLabelWidth(
  BuildContext context,
  Iterable<String> labels, {
  required double available,
  double maxFraction = .4,
}) {
  final metrics = GroupedMetrics.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  var widest = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(fontSize: metrics.titleSize),
      ),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (painter.width > widest) widest = painter.width;
    painter.dispose();
  }
  return math.min(widest.ceilToDouble() + 1, available * maxFraction);
}
