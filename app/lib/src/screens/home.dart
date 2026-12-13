import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../motion.dart';
import '../theme.dart';

import '../push.dart';
import 'inbox.dart';
import 'integrations.dart';
import 'request.dart';
import 'settings.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    Push.syncToken();
    _taps = Push.opened.listen(_openRequest);
    final launch = Push.takeLaunchRequest();
    if (launch != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openRequest(launch));
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
  }

  void _openRequest(String id) {
    if (!mounted) return;
    setState(() => _tab = 0);
    Navigator.of(context).popUntil((r) => r.isFirst);
    go(context, RequestScreen(requestId: id));
  }

  static const _tabs = [
    (PhosphorIconsLight.tray, PhosphorIconsFill.tray, 'Requests'),
    (PhosphorIconsLight.link, PhosphorIconsFill.link, 'Integrations'),
    (PhosphorIconsLight.faders, PhosphorIconsFill.faders, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        // Tabs stay alive (nothing replays on switch); the new one just fades up.
        body: TweenAnimationBuilder<double>(
          key: ValueKey(_tab),
          tween: Tween(begin: 0, end: 1),
          duration: fxFast,
          builder: (context, t, child) => Opacity(opacity: t, child: child),
          child: IndexedStack(index: _tab, children: const [InboxScreen(), IntegrationsScreen(), SettingsScreen()]),
        ),
        bottomNavigationBar: _NavBar(
          index: _tab,
          tabs: _tabs,
          onTap: (i) {
            if (i == _tab) return;
            HapticFeedback.selectionClick();
            setState(() => _tab = i);
          },
        ),
      );
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.tabs, required this.onTap});
  final int index;
  final List<(IconData, IconData, String)> tabs;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: C.bg, border: Border(top: BorderSide(color: C.line, width: 0.5))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 62,
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth / tabs.length;
              return Stack(children: [
                // the glowing indicator slides to the active tab
                AnimatedPositioned(
                  duration: fxMedium,
                  curve: fxCurve,
                  left: w * index + w * 0.3,
                  top: 0,
                  width: w * 0.4,
                  height: 2,
                  child: Container(decoration: BoxDecoration(color: C.signal, borderRadius: BorderRadius.circular(2), boxShadow: [BoxShadow(color: C.signal.withValues(alpha: 0.8), blurRadius: 10)])),
                ),
                Row(children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTap(i),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          AnimatedScale(
                            scale: i == index ? 1.1 : 1,
                            duration: fxFast,
                            child: Icon(i == index ? tabs[i].$2 : tabs[i].$1, size: 22, color: i == index ? C.signal : C.muted, shadows: i == index ? const [Shadow(color: C.signal, blurRadius: 12)] : null),
                          ),
                          const SizedBox(height: 5),
                          AnimatedDefaultTextStyle(
                            duration: fxFast,
                            style: monoStyle(size: 9.5, color: i == index ? C.signal : C.muted, spacing: 1.4),
                            child: Text(tabs[i].$3.toUpperCase()),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ]);
            }),
          ),
        ),
      );
}
