// lib/utils/tv.dart
//
// Android TV support layer for Axion Track.
//
// The app was built phone-first: navigation is done with GestureDetector /
// InkWell `onTap`, which a D-pad remote cannot activate (those widgets are
// not focusable), text entry relies on a soft keyboard most TV boxes don't
// ship, and the map assumes pinch/drag. Nothing here changes the phone
// build — every helper degrades to the exact touch behaviour it replaces
// when [TvPlatform.isTv] is false, so the same call sites serve both.
//
// What this file provides:
//   • [TvPlatform]     — leanback detection (MethodChannel to
//                        PackageManager.hasSystemFeature) plus a manual
//                        override so the TV UI can be exercised on a phone.
//   • [TvFocusable]    — drop-in replacement for GestureDetector/InkWell that
//                        is D-pad focusable and shows a focus ring.
//   • [TvTextField]    — drop-in TextField that opens an on-screen keyboard on
//                        TV instead of the system IME.
//   • [showTvKeyboard] — the self-contained QWERTY dialog.
//   • [TvRefreshButton]— explicit refresh, since pull-to-refresh has no
//                        remote equivalent.
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Platform detection
// ─────────────────────────────────────────────────────────────────────────────

/// Detects (and allows overriding) whether we're running on an Android TV.
///
/// Detection goes through a small MethodChannel implemented in MainActivity
/// that asks PackageManager for `android.software.leanback`. That feature flag
/// is the platform's own answer to "is this a TV", which beats inferring it
/// from screen size or input hardware. Note we deliberately do *not* also
/// require `android.hardware.touchscreen` to be absent — plenty of TV boxes
/// and Fire TV devices advertise a touchscreen anyway.
class TvPlatform {
  TvPlatform._();

  static const _channel = MethodChannel('com.axiontrack.technology/tv');

  /// Result of the leanback probe, or null until it completes.
  static bool? _detected;

  /// Manual override. When non-null it wins over [_detected] — used by the
  /// Settings toggle so the TV layout can be turned on (or off) by hand.
  static bool? _override;

  static bool _probed = false;

  /// Compile-time force switch: `flutter run --dart-define=AXION_TV=1`.
  ///
  /// The leanback probe only answers on Android, so a Windows desktop build has
  /// no way to reach the TV layout on its own. This flips [_detected] instead
  /// of [_override], which means the in-app Settings toggle still wins and can
  /// turn the TV layout back off for that install.
  static const bool forceTv = bool.fromEnvironment('AXION_TV');

  /// True when the TV layout should be used.
  static bool get isTv => _override ?? _detected ?? false;

  /// Runs the leanback probe. Safe to call repeatedly; the platform channel
  /// is only hit on the first call.
  static Future<bool> probe() async {
    if (_probed) return isTv;
    _probed = true;
    if (forceTv) {
      _detected = true;
      return true;
    }
    if (!Platform.isAndroid) {
      _detected = false;
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>('isLeanback');
      _detected = result ?? false;
    } on MissingPluginException {
      // Non-Android host, or an activity that isn't MainActivity — treat as
      // a phone rather than blocking startup on a failed probe.
      _detected = false;
    } catch (_) {
      _detected = false;
    }
    return isTv;
  }

  /// Forces TV mode on or off. Pass null to return to auto-detection.
  static void override(bool? value) => _override = value;
}

// ─────────────────────────────────────────────────────────────────────────────
// Focus visuals
// ─────────────────────────────────────────────────────────────────────────────

/// The colour used for the D-pad focus ring.
Color tvFocusColor(BuildContext context) => AppColors.electricBlue;

/// Extra text scaling on TV. TV panels are viewed from ~3 m away, so type
/// needs to be larger than the phone layout even though a 1080p panel at
/// 320dpi only gives ~960x540 logical pixels to work with.
const double tvTextScale = 1.2;

/// Wraps [child] so the whole app renders with TV-appropriate type without
/// touching any individual TextStyle — every screen picks up the scale for
/// free. User-set system font scaling is respected and multiplied on top.
class TvViewport extends StatelessWidget {
  final Widget child;
  const TvViewport({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!TvPlatform.isTv) return child;
    final mq = MediaQuery.of(context);
    double base = 1.0;
    try {
      base = mq.textScaler.scale(1.0);
    } catch (_) {
      base = 1.0;
    }
    return MediaQuery(
      data: mq.copyWith(
        textScaler: TextScaler.linear(base * tvTextScale),
      ),
      child: child,
    );
  }
}

/// Focus ring applied to a focused [TvFocusable].
///
/// Kept separate so the same treatment can be wrapped around something that
/// manages its own focus state (e.g. the map canvas).
class TvFocusRing extends StatelessWidget {
  final Widget child;
  final bool focused;
  final double radius;
  const TvFocusRing({
    super.key,
    required this.child,
    required this.focused,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    if (!TvPlatform.isTv) return child;
    final c = tvFocusColor(context);
    return AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.easeOut,
      decoration: BoxDecoration(
        // Always reserve the ring's width so gaining focus doesn't reflow
        // whatever is laid out around it.
        border: Border.all(
          color: focused ? c : Colors.transparent,
          width: 2.5,
        ),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: focused
            ? [BoxShadow(color: c.withOpacity(0.45), blurRadius: 18, spreadRadius: 1)]
            : null,
      ),
      child: child,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TvFocusable
// ─────────────────────────────────────────────────────────────────────────────

/// Keys that count as "activate" on a TV remote.
///
/// Not `const`: [LogicalKeyboardKey] overrides `==`/`hashCode`, so it can't be
/// an element of a constant set.
final _activateKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.space,
};

/// The four D-pad directions, used by `TvFocusable.onArrow`.
final _arrowKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
};

/// Makes any widget reachable with a D-pad and activatable with OK/Select.
///
/// On a phone this is exactly a [GestureDetector] with an opaque hit
/// behaviour, so it is a safe drop-in for the `GestureDetector(onTap: ...)`
/// sites it replaces. On TV it becomes a [Focus] node that:
///   • draws a focus ring and scales up slightly when focused,
///   • activates on Enter / Space / Select / NumpadEnter,
///   • scrolls itself into view when focus lands on an off-screen row.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onActivate;
  final bool enabled;

  /// Corner radius of the focus ring.
  final double ringRadius;

  /// Scale factor applied while focused. 1 disables it.
  final double focusScale;

  /// Optional D-pad arrow handling, for controls that treat left/right as a
  /// *value* axis rather than for focus traversal — scrubbers, segmented
  /// pickers, tab strips. Return true to swallow the key; returning false (or
  /// omitting this) leaves normal focus movement in place.
  ///
  /// Never called on phones, where there is no arrow axis to speak of.
  final bool Function(LogicalKeyboardKey key)? onArrow;

  const TvFocusable({
    super.key,
    required this.child,
    this.onActivate,
    this.enabled = true,
    this.ringRadius = 16,
    this.focusScale = 1.04,
    this.onArrow,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  final _focusNode = FocusNode(debugLabel: 'TvFocusable');
  final _childKey = GlobalKey();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() => _focused = _focusNode.hasPrimaryFocus);
    if (_focusNode.hasFocus) _reveal();
  }

  /// Scrolls this widget into view when it receives focus inside a
  /// scrollable. Flutter only does this automatically for editable text, so
  /// a vehicle 40 rows down would be focused but invisible.
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _childKey.currentContext;
      if (ctx == null) return;
      // Scrolling is pointless (and would throw) if we're not inside one.
      if (Scrollable.maybeOf(ctx) == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: AppMotion.standard,
        curve: AppMotion.easeOut,
        alignment: 0.1,
      );
    });
  }

  /// True when something inside this subtree owns primary focus — in that case
  /// we must not also act on Enter, or a card wrapping a button would fire
  /// both.
  bool _descendantHasPrimaryFocus() {
    bool found = false;
    void visit(FocusNode node) {
      if (found || !node.hasFocus) return;
      for (final child in node.children) {
        if (child.hasPrimaryFocus) {
          found = true;
          return;
        }
        visit(child);
      }
    }

    visit(_focusNode);
    return found;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Let any focused descendant (a button, a switch, a text field) consume
    // the key first — the event bubbles up to us only if they didn't.
    if (!_focusNode.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_descendantHasPrimaryFocus()) return KeyEventResult.ignored;

    // Arrow-as-value controls get first refusal, before activation.
    final arrow = widget.onArrow;
    if (arrow != null && _arrowKeys.contains(event.logicalKey)) {
      if (!widget.enabled) return KeyEventResult.handled;
      if (arrow(event.logicalKey)) return KeyEventResult.handled;
    }

    if (!_activateKeys.contains(event.logicalKey)) return KeyEventResult.ignored;

    final action = widget.onActivate;
    if (!widget.enabled || action == null) {
      // Swallow the key so an unfocusable decorative row doesn't let OK fall
      // through to a widget behind it.
      return KeyEventResult.handled;
    }
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final Widget content = KeyedSubtree(key: _childKey, child: widget.child);

    // Phone / tablet: identical to the GestureDetector it stands in for.
    if (!TvPlatform.isTv) {
      final action = widget.onActivate;
      if (action == null || !widget.enabled) return content;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: action,
        child: content,
      );
    }

    Widget tvContent = content;
    final action = widget.onActivate;
    if (action != null && widget.enabled) {
      tvContent = MouseRegion(
        onEnter: (_) {
          if (!_focusNode.hasFocus) {
            _focusNode.requestFocus();
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: action,
          onTapDown: (_) {
            if (!_focusNode.hasFocus) {
              _focusNode.requestFocus();
            }
          },
          child: content,
        ),
      );
    } else {
      tvContent = MouseRegion(
        onEnter: (_) {
          if (!_focusNode.hasFocus) {
            _focusNode.requestFocus();
          }
        },
        child: content,
      );
    }

    return Focus(
      focusNode: _focusNode,
      // Only take focus if there is something to do. A decorative card with no
      // onActivate would otherwise be a dead stop the D-pad lands on and OK
      // does nothing — reads as a broken remote.
      canRequestFocus: widget.enabled && (widget.onActivate != null || widget.onArrow != null),
      onKeyEvent: _onKey,
      child: TvFocusRing(
        focused: _focused,
        radius: widget.ringRadius,
        child: widget.focusScale == 1.0
            ? tvContent
            : AnimatedScale(
                scale: _focused ? widget.focusScale : 1.0,
                duration: AppMotion.fast,
                curve: AppMotion.easeOut,
                child: tvContent,
              ),
      ),
    );
  }
}

/// A run of [TvFocusable]s with predictable declared ordering. Flutter's
/// default reading-order policy infers 2D geometry, which misbehaves inside a
/// single-row toolbar; this pins traversal to widget order.
class TvFocusGroup extends StatelessWidget {
  final Widget child;
  const TvFocusGroup({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!TvPlatform.isTv) return child;
    return FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: child);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Text entry
// ─────────────────────────────────────────────────────────────────────────────

/// A [TextField] that, on TV, opens a bundled on-screen keyboard instead of
/// the system IME — most Android TV images ship no IME at all, so focusing a
/// plain TextField on a TV leaves you unable to type anything.
///
/// On a phone this is a pass-through to a normal TextField.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final String? hintText;
  final String? label;
  final String? helperText;
  final bool obscureText;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final bool dense;
  final TextStyle? style;
  final InputDecoration? decoration;

  const TvTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.label,
    this.helperText,
    this.obscureText = false,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.done,
    this.prefixIcon,
    this.suffixIcon,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.dense = false,
    this.style,
    this.decoration,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  @override
  void initState() {
    super.initState();
    // The TV shell renders the controller's value directly, so it needs to
    // rebuild whenever the text changes — TextField does that internally on
    // phones, but our shell has no such listener.
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final deco = widget.decoration ??
        InputDecoration(
          hintText: widget.hintText,
          labelText: widget.label,
          helperText: widget.helperText,
          prefixIcon: widget.prefixIcon,
          suffixIcon: widget.suffixIcon,
          border: widget.dense ? InputBorder.none : null,
          contentPadding: widget.dense
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
              : null,
        );

    if (!TvPlatform.isTv) {
      return TextField(
        controller: widget.controller,
        obscureText: widget.obscureText,
        autofocus: widget.autofocus,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        enabled: widget.enabled,
        style: widget.style,
        decoration: deco,
      );
    }

    return TvFocusable(
      ringRadius: AppRadius.small,
      onActivate: widget.enabled
          ? () async {
              final result = await showTvKeyboard(
                context,
                title: widget.label ?? widget.hintText ?? '',
                initial: widget.controller.text,
                obscure: widget.obscureText,
              );
              if (result != null) {
                widget.controller.text = result;
                // The shell renders controller.text, and assigning to it does
                // not rebuild anything — so repaint before notifying, or the
                // field keeps showing the old (or empty) value.
                if (mounted) setState(() {});
                widget.onChanged?.call(result);
                widget.onSubmitted?.call(result);
              }
            }
          : null,
      child: _TvFieldShell(
        text: widget.controller.text,
        hint: widget.hintText,
        obscure: widget.obscureText,
        prefixIcon: widget.prefixIcon,
        suffixIcon: widget.suffixIcon,
        dense: widget.dense,
        style: widget.style,
        enabled: widget.enabled,
      ),
    );
  }
}

/// The read-only presentation used by [TvTextField] on TV.
class _TvFieldShell extends StatelessWidget {
  final String text;
  final String? hint;
  final bool obscure;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool dense;
  final TextStyle? style;
  final bool enabled;

  const _TvFieldShell({
    required this.text,
    this.hint,
    this.obscure = false,
    this.prefixIcon,
    this.suffixIcon,
    this.dense = false,
    this.style,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final empty = text.isEmpty;
    final shown = empty ? '' : (obscure ? '•' * text.length : text);
    final fg = enabled ? AppColors.text1Of(context) : AppColors.text4Of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 14 : 16),
      decoration: BoxDecoration(
        color: AppColors.surface.withOpacity(0.6),
        borderRadius: BorderRadius.circular(AppRadius.small),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(children: [
        if (prefixIcon != null) ...[prefixIcon!, const SizedBox(width: 10)],
        Expanded(
          child: Text(
            empty ? (hint ?? '') : shown,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (style ?? const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))
                .copyWith(color: empty ? AppColors.text4Of(context) : fg),
          ),
        ),
        if (suffixIcon != null) ...[suffixIcon!, const SizedBox(width: 6)],
        // Not const: AppColors.text4Of(context) is a method call.
        Icon(Icons.keyboard_alt_outlined,
            size: 18, color: AppColors.text4Of(context)),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// On-screen keyboard
// ─────────────────────────────────────────────────────────────────────────────

/// Self-contained QWERTY keyboard dialog for TV.
///
/// Android TV images normally have no IME installed, so there is nothing to
/// invoke. This is a plain Flutter dialog: every key is a [TvFocusable], so
/// the D-pad walks the grid and OK types. Returns the new string, or null if
/// the user cancelled.
Future<String?> showTvKeyboard(
  BuildContext context, {
  String title = '',
  String initial = '',
  bool obscure = false,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _TvKeyboardDialog(
      title: title,
      initial: initial,
      obscure: obscure,
    ),
  );
}

const _kbLetters = [
  'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p',
  'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l',
  'z', 'x', 'c', 'v', 'b', 'n', 'm',
];
const _kbDigits = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
const _kbSymbols = [
  '@', '.', '-', '_', '/', ':', '#', '+', '=',
  '!', '?', '&', '%', ',', "'", '(', ')', '*',
];
const int _kbKeysPerRow = 10;

enum _KbPage { letters, digits, symbols }

class _TvKeyboardDialog extends StatefulWidget {
  final String title;
  final String initial;
  final bool obscure;
  const _TvKeyboardDialog({
    required this.title,
    required this.initial,
    required this.obscure,
  });

  @override
  State<_TvKeyboardDialog> createState() => _TvKeyboardDialogState();
}

class _TvKeyboardDialogState extends State<_TvKeyboardDialog> {
  late String _text = widget.initial;
  bool _shift = false;
  _KbPage _page = _KbPage.letters;

  void _insert(String s) => setState(() => _text += s);

  void _backspace() {
    if (_text.isEmpty) return;
    setState(() => _text = _text.substring(0, _text.length - 1));
  }

  List<String> get _chars => switch (_page) {
        _KbPage.letters => _kbLetters,
        _KbPage.digits => _kbDigits,
        _KbPage.symbols => _kbSymbols,
      };

  @override
  Widget build(BuildContext context) {
    final chars = _chars;
    final rowCount = (chars.length / _kbKeysPerRow).ceil();

    return Dialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.cardLg)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: TvFocusGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header + cancel
                Row(children: [
                  Expanded(
                    child: Text(
                      widget.title.isEmpty ? 'Enter text' : widget.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppColors.text3Of(context),
                      ),
                    ),
                  ),
                  TvFocusable(
                    ringRadius: AppRadius.pill,
                    onActivate: () => Navigator.pop(context),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.close_rounded, size: 16, color: AppColors.text3Of(context)),
                        const SizedBox(width: 4),
                        Text('Cancel', style: TextStyle(fontSize: 12, color: AppColors.text3Of(context))),
                      ]),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),

                // Value readout
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(AppRadius.small),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Text(
                    _text.isEmpty
                        ? '—'
                        : (widget.obscure ? '•' * _text.length : _text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _text.isEmpty ? AppColors.text4Of(context) : AppColors.text1Of(context),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Page selector + clear
                Row(children: [
                  _pageChip(context, _KbPage.letters, 'ABC'),
                  const SizedBox(width: 8),
                  _pageChip(context, _KbPage.digits, '123'),
                  const SizedBox(width: 8),
                  _pageChip(context, _KbPage.symbols, '@#'),
                  const Spacer(),
                  if (_text.isNotEmpty)
                    TvFocusable(
                      ringRadius: AppRadius.small,
                      onActivate: () => setState(() => _text = ''),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('Clear',
                            style: TextStyle(fontSize: 12, color: AppColors.text3Of(context))),
                      ),
                    ),
                ]),
                const SizedBox(height: 10),

                // Key grid
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (var r = 0; r < rowCount; r++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final ch in chars.sublist(
                                r * _kbKeysPerRow,
                                math.min((r + 1) * _kbKeysPerRow, chars.length),
                              ))
                                _KbKey(
                                  label: _shift && _page == _KbPage.letters
                                      ? ch.toUpperCase()
                                      : ch,
                                  onTap: () => _insert(ch),
                                ),
                            ],
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 6),

                // Modifier row
                Row(children: [
                  _KbKey(
                    label: '⇧',
                    wide: true,
                    active: _shift,
                    onTap: () => setState(() => _shift = !_shift),
                  ),
                  const SizedBox(width: 8),
                  _KbKey(label: 'Space', wide: true, onTap: () => _insert(' ')),
                  const SizedBox(width: 8),
                  _KbKey(label: '⌫', wide: true, onTap: _backspace),
                  const SizedBox(width: 8),
                  TvFocusable(
                    ringRadius: AppRadius.small,
                    onActivate: () => Navigator.pop(context, _text),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      decoration: BoxDecoration(
                        gradient: AppGradients.heroBlue,
                        borderRadius: BorderRadius.circular(AppRadius.small),
                      ),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.check_rounded, size: 18, color: Colors.white),
                        SizedBox(width: 6),
                        Text('Done',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      ]),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageChip(BuildContext context, _KbPage page, String label) {
    final selected = _page == page;
    return TvFocusable(
      ringRadius: AppRadius.pill,
      onActivate: () => setState(() => _page = page),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.electricBlue.withOpacity(0.16) : AppColors.background,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: selected ? AppColors.electricBlue : AppColors.divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? AppColors.electricBlue : AppColors.text3Of(context),
          ),
        ),
      ),
    );
  }
}

/// One keyboard key, sized for remote control.
class _KbKey extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool wide;
  final bool active;
  const _KbKey({
    required this.label,
    required this.onTap,
    this.wide = false,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: TvFocusable(
      ringRadius: 10,
      onActivate: onTap,
      child: Container(
        width: wide ? 80 : 46,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.electricBlue.withOpacity(0.18) : AppColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? AppColors.electricBlue : AppColors.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: active ? AppColors.electricBlue : AppColors.text1Of(context),
          ),
        ),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Refresh
// ─────────────────────────────────────────────────────────────────────────────

/// Pull-to-refresh ([RefreshIndicator]) is unreachable with a D-pad, so TV
/// surfaces need an explicit control.
class TvRefreshButton extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final bool busy;
  const TvRefreshButton({super.key, required this.onRefresh, this.busy = false});

  @override
  Widget build(BuildContext context) {
    if (!TvPlatform.isTv) return const SizedBox.shrink();
    return TvFocusable(
      ringRadius: AppRadius.pill,
      onActivate: busy ? null : () => onRefresh(),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.cardOf(context).withOpacity(0.9),
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 8)],
        ),
        child: busy
            ? const Padding(
                padding: EdgeInsets.all(13),
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.electricBlue),
              )
            : const Icon(Icons.refresh_rounded, size: 20, color: AppColors.electricBlue),
      ),
    );
  }
}