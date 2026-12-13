import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RequestScreen(requestId: id)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: const [InboxScreen(), IntegrationsScreen(), SettingsScreen()]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.inbox_outlined), selectedIcon: Icon(Icons.inbox), label: 'Requests'),
            NavigationDestination(icon: Icon(Icons.link), label: 'Integrations'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
          ],
        ),
      );
}
