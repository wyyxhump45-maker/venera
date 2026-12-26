import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/cupertino.dart' as cu;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

bool get useIOSGlass => App.isIOS && appdata.settings['iosGlass'] != false;

final _systemTabs = App.isIOS &&
    (int.tryParse(RegExp(r'\d+').firstMatch(Platform.operatingSystemVersion)?.group(0) ?? '') ?? 0) >= 26;

/// Inset only vertical scroll content. Keep the grid's cross-axis extent intact.
class GlassViewport extends StatefulWidget {
  const GlassViewport({super.key, required this.child, required this.tabs, this.section = 0});
  final int section;
  final Widget child;
  final Widget tabs;
  static const height = 62.0;
  @override
  State<GlassViewport> createState() => _GlassViewportState();
}

class _GlassViewportState extends State<GlassViewport> {
  static const height = GlassViewport.height;
  final hidden = ValueNotifier(false);
  double travel = 0;
  Timer? restore;

  @override
  void didUpdateWidget(GlassViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) {
      hidden.value = false;
      travel = 0;
    }
  }

  @override
  void dispose() {
    restore?.cancel();
    hidden.dispose();
    super.dispose();
  }

  bool trackScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification) restore?.cancel();
    if (n is ScrollEndNotification && hidden.value) {
      restore?.cancel();
      restore = Timer(const Duration(milliseconds: 900), () {
        travel = 0;
        hidden.value = false;
      });
    }
    if (n.metrics.outOfRange ||
        n is! ScrollUpdateNotification) return false;
    final delta = n.scrollDelta ?? 0;
    if (n.metrics.extentBefore < 32 || n.metrics.extentAfter < 8) {
      travel = 0;
      hidden.value = false;
    } else if (n.dragDetails != null) {
      if (delta.sign != travel.sign) travel = 0;
      travel += delta;
      if (travel > 64) hidden.value = true;
      if (travel < -14) hidden.value = false;
    }
    return false;
  }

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
          child: NotificationListener<ScrollNotification>(
            onNotification: media.disableAnimations || media.accessibleNavigation
                ? null : trackScroll,
            child: widget.child,
          ),
        ),
        if (!keyboard)
          Positioned(
            bottom: _systemTabs ? 0 : bottom,
            left: _systemTabs ? 0 : 14, right: _systemTabs ? 0 : 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ValueListenableBuilder<bool>(
                  valueListenable: hidden,
                  child: SizedBox(height: _systemTabs ? nativeHeight : height,
                    width: double.infinity, child: widget.tabs),
                  builder: (context, hide, bar) {
                    final off = hide && !media.disableAnimations && !media.accessibleNavigation;
                    return IgnorePointer(ignoring: off, child: AnimatedSlide(
                      offset: off ? const Offset(0, 1.55) : Offset.zero,
                      duration: media.disableAnimations ? Duration.zero : const Duration(milliseconds: 210),
                      curve: Curves.easeOutCubic, child: bar,
                    ));
                  },
                ),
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
        setState(() => delta = offset * (4 / (offset.distance + 36)));
      },
      onPointerCancel: release,
      onPointerUp: release,
      child: AnimatedContainer(
        duration: Duration(milliseconds: held ? 80 : 200),
        curve: held ? Curves.easeOut : Curves.easeOutCubic,
        transformAlignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(delta.dx, delta.dy, 0, 1)
          ..scaleByDouble(held ? 1.015 : 1, held ? 1.018 : 1, 1, 1),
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
    final crowded = trailing.length * 49 + 162 > MediaQuery.sizeOf(context).width;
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
            if (trailing.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (crowded ? 0.59 : 0.64)),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (int i = 0; i < trailing.length; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      button(context, trailing[i]),
                    ],
                  ]),
                ),
              ),
            if (leading != null && trailing.isEmpty) const SizedBox(width: 44),
          ]),
        ),
      ),
    );
  }
}

/// Keep navigation and validation in Flutter. Only the input alert itself
/// lives in the host view controller, above all native rendering layers.
const presentation = MethodChannel('venera/presentation');

Future<int?> chooseIOS(BuildContext context, String title, List<String> items,
    int selected) async {
  final cancel = MaterialLocalizations.of(context).cancelButtonLabel;
  if (useIOSGlass) {
    try {
      return await presentation.invokeMethod<int>('choose', {
        'title': title, 'items': items, 'selected': selected, 'cancel': cancel,
        'dark': Theme.of(context).brightness == Brightness.dark,
      });
    } on PlatformException {
      // A system modal can already be open.
    } on MissingPluginException {
      // Covers non-UIKit hosts.
    }
  }
  if (!context.mounted) return null;
  return cu.showCupertinoModalPopup<int>(context: context, builder: (ctx) =>
    cu.CupertinoActionSheet(
      title: Text(title),
      actions: [
        for (var i = 0; i < items.length; i++)
          cu.CupertinoActionSheetAction(isDefaultAction: selected == i,
            onPressed: () => Navigator.pop(ctx, i), child: Text(items[i])),
      ],
      cancelButton: cu.CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx), child: Text(cancel)),
    ));
}

class GlassPageTitle extends StatelessWidget {
  const GlassPageTitle({super.key, this.title, required this.counter, required this.jump,
    required this.previous, required this.next});
  final Widget? title;
  final String counter;
  final VoidCallback jump;
  final VoidCallback? previous;
  final VoidCallback? next;

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, bounds) {
      final room = bounds.maxWidth;
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (title != null && room >= 174) ...[
        Expanded(child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.start, child: title!)),
        const SizedBox(width: 4),
      ],
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: room.clamp(0.0, 144.0).toDouble()),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (room >= 134) IconButton(tooltip: labels.previousPageTooltip, onPressed: previous,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: const Icon(Icons.chevron_left_rounded, size: 19)),
          Flexible(
            child: Semantics(button: true, child: GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: jump,
              child: SizedBox(height: 44, child: FittedBox(fit: BoxFit.scaleDown,
                child: Text(counter, maxLines: 1,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.primary)),
              )),
            )),
          ),
          if (room >= 134) IconButton(tooltip: labels.nextPageTooltip, onPressed: next,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: const Icon(Icons.chevron_right_rounded, size: 19)),
        ]),
      ),
    ]);
    });
  }
}

/// One bridge instance per control cluster; page changes only send a small
/// state update and never reconstruct the slider under the user's thumb.
class IOSPanel extends StatefulWidget {
  const IOSPanel({super.key, required this.options, required this.onEvent,
    this.values = const {}});
  final Map<String, Object?> options;
  final Map<String, Object?> values;
  final void Function(String, int) onEvent;

  @override
  State<IOSPanel> createState() => _IOSPanelState();
}

class _IOSPanelState extends State<IOSPanel> {
  MethodChannel? channel;
  void connect(int id) {
    if (!mounted) return;
    channel?.setMethodCallHandler(null);
    channel = MethodChannel('venera/widget/$id');
    channel!.setMethodCallHandler((call) async {
      final value = call.arguments;
      if (mounted && value is int) widget.onEvent(call.method, value);
    });
    if (widget.values.isNotEmpty) unawaited(sync());
  }

  Future<void> sync() async {
    try {
      await channel?.invokeMethod<void>('update', widget.values);
    } on MissingPluginException {
      // Channel is released during an OS theme or route transition.
    }
  }

  @override
  void didUpdateWidget(IOSPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!mapEquals(widget.values, oldWidget.values)) unawaited(sync());
  }

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = {...widget.options, 'dark': Theme.of(context).brightness == Brightness.dark};
    return UiKitView(
      viewType: 'venera/glass', key: ValueKey(jsonEncode(config)),
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {...config, ...widget.values},
      onPlatformViewCreated: connect,
      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
      },
    );
  }
}
