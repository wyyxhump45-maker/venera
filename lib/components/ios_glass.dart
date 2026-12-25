import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

bool get useIOSGlass => App.isIOS && appdata.settings['iosGlass'] == true;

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
    final inset = keyboard ? 0.0 : bottom + height + 12;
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
            bottom: bottom, left: 14, right: 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SizedBox(height: height, width: double.infinity, child: tabs),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: const [BoxShadow(color: Color(0x21000000), blurRadius: 18, offset: Offset(0, 5))],
      ),
      child: UiKitView(
        key: ValueKey((dark, widget.titles.join('|'))),
        viewType: 'venera/glass',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: {'dark': dark, 'titles': widget.titles, 'selected': widget.selected, 'radius': 32.0},
        onPlatformViewCreated: attach,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
          Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
        },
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(10, top + 3, 10, 3),
      child: GlassSurface(
        child: SizedBox(
          height: 46,
          child: Row(
            children: [
              SizedBox(width: leading == null ? 16 : 2),
              if (leading != null) leading!,
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleMedium!.copyWith(
                    fontSize: 17, fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1, overflow: TextOverflow.ellipsis, child: title,
                ),
              ),
              ...?actions,
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
