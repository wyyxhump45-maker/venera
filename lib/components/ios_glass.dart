import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

bool get useIOSGlass => App.isIOS && appdata.settings['iosGlass'] == true;

final _systemTabs = App.isIOS &&
    (int.tryParse(RegExp(r'\d+').firstMatch(Platform.operatingSystemVersion)?.group(0) ?? '') ?? 0) >= 26;

/// Inset only vertical scroll content. Keep the grid's cross-axis extent intact.
class GlassViewport extends StatelessWidget {
  const GlassViewport({super.key, required this.child, required this.tabs});
  final Widget child;
  final Widget tabs;
  static const height = 62.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom > 0;
    final bottom = media.padding.bottom.clamp(10.0, 24.0).toDouble();
    final nativeHeight = height + media.padding.bottom.clamp(16.0, 34.0).toDouble();
    final inset = keyboard ? 0.0 : (_systemTabs ? nativeHeight : bottom + height) + 12;
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(bottom: inset),
            viewPadding: media.viewPadding.copyWith(bottom: inset),
          ),
          child: child,
        ),
        if (!keyboard)
          Positioned(
            bottom: _systemTabs ? 0 : bottom,
            left: _systemTabs ? 0 : 14, right: _systemTabs ? 0 : 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SizedBox(height: _systemTabs ? nativeHeight : height, width: double.infinity, child: tabs),
              ),
            ),
          ),
      ],
    );
  }
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key, required this.child, this.radius = 28});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!useIOSGlass) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 3))],
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: UiKitView(
                  key: ValueKey((dark, radius)),
                  viewType: 'venera/glass',
                  creationParams: {'dark': dark, 'radius': radius},
                  creationParamsCodec: const StandardMessageCodec(),
                ),
              ),
            ),
          ),
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }
}

class GlassTabs extends StatefulWidget {
  const GlassTabs({super.key, required this.titles, required this.selected, required this.onSelect});
  final List<String> titles;
  final int selected;
  final ValueChanged<int> onSelect;
  @override
  State<GlassTabs> createState() => _GlassTabsState();
}

class _GlassTabsState extends State<GlassTabs> {
  MethodChannel? channel;

  void attach(int id) {
    if (!mounted) return;
    channel?.setMethodCallHandler(null);
    final link = MethodChannel('venera/tabs/$id');
    channel = link;
    link.setMethodCallHandler((call) async {
      final index = call.arguments;
      if (mounted && call.method == 'select' && index is int &&
          index >= 0 && index < widget.titles.length) {
        widget.onSelect(index);
      }
    });
    sync();
  }

  Future<void> sync() async {
    try {
      await channel?.invokeMethod<void>('sync', widget.selected);
    } on MissingPluginException {
      // A replaced platform view can disappear during a theme transition.
    }
  }

  @override
  void didUpdateWidget(GlassTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) unawaited(sync());
  }

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return UiKitView(
        key: ValueKey((dark, widget.titles.join('|'))),
        viewType: 'venera/glass',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: {'dark': dark, 'titles': widget.titles, 'selected': widget.selected, 'radius': 32.0},
        onPlatformViewCreated: attach,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
          Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
        },
    );
  }
}

/// A real UIKit UIButton. Keep the platform view across Flutter state
/// changes and read the current callbacks rather than retaining old routes.
class GlassControl extends StatefulWidget {
  const GlassControl({
    super.key, required this.symbol, required this.label,
    this.onPressed, this.text, this.prominent = false,
    this.menu = const [], this.size = 44, this.width,
  });
  final String symbol;
  final String label;
  final String? text;
  final bool prominent;
  final VoidCallback? onPressed;
  final List<({String label, String symbol, VoidCallback action})> menu;
  final double size;
  final double? width;

  @override
  State<GlassControl> createState() => _GlassControlState();
}

class _GlassControlState extends State<GlassControl> {
  MethodChannel? channel;

  void attach(int id) {
    if (!mounted) return;
    channel?.setMethodCallHandler(null);
    channel = MethodChannel('venera/control/$id');
    channel!.setMethodCallHandler((call) async {
      if (!mounted || call.method != 'action') return;
      final index = call.arguments;
      if (widget.menu.isEmpty) {
        widget.onPressed?.call();
      } else if (index is int && index >= 0 && index < widget.menu.length) {
        widget.menu[index].action();
      }
    });
  }

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null || widget.menu.isNotEmpty;
    final params = {
      'dark': Theme.of(context).brightness == Brightness.dark,
      'symbol': widget.symbol, 'text': widget.text, 'label': widget.label,
      'enabled': enabled, 'prominent': widget.prominent,
      'menu': [for (final entry in widget.menu) entry.label],
      'icons': [for (final entry in widget.menu) entry.symbol],
    };
    return SizedBox(
      height: widget.size,
      width: widget.width ?? widget.size,
      child: !useIOSGlass
          ? IconButton(tooltip: widget.label, icon: const Icon(Icons.circle_outlined),
              onPressed: widget.onPressed)
          : UiKitView(
              key: ValueKey(jsonEncode(params)),
              viewType: 'venera/glass',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: params,
              onPlatformViewCreated: attach,
              gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
                Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
              },
            ),
    );
  }
}

/// Preserve the Flutter gesture arena for scrollable and long-press actions.
class ElasticGlass extends StatefulWidget {
  const ElasticGlass({super.key, required this.child, this.surface = true});
  final Widget child;
  final bool surface;
  @override
  State<ElasticGlass> createState() => _ElasticGlassState();
}

class _ElasticGlassState extends State<ElasticGlass> {
  Offset? start;
  Offset delta = Offset.zero;
  int? finger;

  void release(PointerEvent event) {
    if (event.pointer != finger) return;
    setState(() { start = null; finger = null; delta = Offset.zero; });
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.surface ? GlassSurface(child: widget.child) : widget.child;
    if (MediaQuery.disableAnimationsOf(context) || !useIOSGlass) return child;
    final held = start != null;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (finger != null) return;
        setState(() { finger = event.pointer; start = event.position; });
      },
      onPointerMove: (event) {
        if (finger != event.pointer || start == null) return;
        final offset = event.position - start!;
        if (offset.distance > 42) return release(event);
        setState(() => delta = offset * (12 / (offset.distance + 24)));
      },
      onPointerCancel: release,
      onPointerUp: release,
      child: AnimatedContainer(
        duration: Duration(milliseconds: held ? 60 : 350),
        curve: held ? Curves.easeOut : Curves.easeOutBack,
        transformAlignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(delta.dx, delta.dy, 0, 1)
          ..scaleByDouble(held ? 1.05 : 1, held ? 1.07 : 1, 1, 1),
        child: child,
      ),
    );
  }
}

class GlassHeader extends StatelessWidget {
  const GlassHeader({super.key, required this.top, required this.title, this.leading, this.actions});
  final double top;
  final Widget title;
  final Widget? leading;
  final List<Widget>? actions;

  static Widget button(BuildContext context, Widget item) {
    if (item is GlassControl) return item;
    final inner = item is Tooltip ? item.child : item;
    if (inner == null) return const SizedBox.shrink();
    if (inner is BackButton) {
      return GlassControl(
        symbol: 'chevron.backward', label: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: inner.onPressed ?? () => Navigator.maybePop(context),
      );
    }
    if (inner is IconButton && inner.icon is Icon && inner.onLongPress == null) {
      final symbol = <IconData, String>{
        Icons.search: 'magnifyingglass', Icons.refresh: 'arrow.clockwise',
        Icons.more_horiz: 'ellipsis', Icons.more_vert: 'ellipsis',
        Icons.menu: 'line.3.horizontal', Icons.add: 'plus', Icons.close: 'xmark',
        Icons.settings: 'gearshape', Icons.arrow_back: 'chevron.backward',
        Icons.share: 'square.and.arrow.up', Icons.download: 'arrow.down.to.line',
        Icons.timer: 'timer', Icons.timer_sharp: 'timer',
        Icons.library_books: 'book', Icons.favorite_border: 'heart', Icons.favorite: 'heart.fill',
        Icons.check: 'checkmark', Icons.comment: 'bubble.left',
        Icons.delete_outline: 'trash', Icons.sort_rounded: 'line.3.horizontal.decrease',
      }[(inner.icon as Icon).icon];
      if (symbol != null && inner.onPressed != null) {
        return GlassControl(
          symbol: symbol,
          label: inner.tooltip ?? (item is Tooltip ? item.message : null) ??
              MaterialLocalizations.of(context).moreButtonTooltip,
          onPressed: inner.onPressed,
        );
      }
    }
    return ElasticGlass(child: item);
  }

  @override
  Widget build(BuildContext context) {
    final trailing = actions ?? const <Widget>[];
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [scheme.surface, scheme.surface.withValues(alpha: 0.93),
          scheme.surface.withValues(alpha: 0.76), scheme.surface.withValues(alpha: 0.0)],
        stops: const [0, 0.46, 0.81, 1],
      )),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, top + 3, 12, 3),
        child: SizedBox(
          height: 46,
          child: Row(children: [
            if (leading != null) button(context, leading!),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleMedium!.copyWith(
                    fontSize: 17, fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  child: Center(child: title),
                ),
              ),
            ),
            for (int i = 0; i < trailing.length; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              button(context, trailing[i]),
            ],
            if (leading != null && trailing.isEmpty) const SizedBox(width: 44),
          ]),
        ),
      ),
    );
  }
}

class GlassPageTitle extends StatelessWidget {
  const GlassPageTitle({super.key, required this.title, required this.counter, required this.jump});
  final Widget title;
  final String counter;
  final VoidCallback jump;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: title),
      const SizedBox(width: 6),
      Flexible(
        child: Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: jump,
            child: SizedBox(height: 44, child: FittedBox(fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(counter, style: Theme.of(context).textTheme.bodyMedium),
                const Icon(Icons.expand_more, size: 16),
              ]),
            )),
          ),
        ),
      ),
    ]);
  }
}

class GlassPageOverlay extends StatelessWidget {
  const GlassPageOverlay({
    super.key, required this.child, required this.previous, required this.next,
    required this.backLabel, required this.nextLabel, this.floatingCounter,
  });
  final Widget child;
  final VoidCallback? previous;
  final VoidCallback? next;
  final String backLabel;
  final String nextLabel;
  final Widget? floatingCounter;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(fit: StackFit.expand, children: [
      child,
      if (MediaQuery.viewInsetsOf(context).bottom == 0)
        Positioned.fill(
          bottom: bottom + 8,
          child: Align(
            alignment: const Alignment(0, 0.48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                GlassControl(symbol: 'chevron.left', label: backLabel, onPressed: previous),
                if (floatingCounter != null) Flexible(child: floatingCounter!),
                GlassControl(symbol: 'chevron.right', label: nextLabel, onPressed: next),
              ]),
            ),
          ),
        ),
    ]);
  }
}
