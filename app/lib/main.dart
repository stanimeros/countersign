import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'src/device.dart';
import 'src/history.dart';
import 'src/motion.dart';
import 'src/push.dart';
import 'src/screens/home.dart';
import 'src/screens/setup.dart';
import 'src/screens/sign_in.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await Future.wait([History.instance.load(), Push.init()]);
  runApp(const CountersignApp());
}

class CountersignApp extends StatelessWidget {
  const CountersignApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Countersign',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      home: const _Root(),
    );
  }
}

/// Signed out → sign in. Signed in without keys on this phone → set up. Otherwise → home.
class _Root extends StatefulWidget {
  const _Root();
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  final _auth = FirebaseAuth.instance.authStateChanges();
  String? _loadedFor;

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: _auth,
        builder: (context, auth) {
          if (auth.connectionState == ConnectionState.waiting) return const _Splash();
          final user = auth.data;
          if (user == null) {
            _loadedFor = null;
            return const StepSwitcher(child: SignInScreen(key: ValueKey('signin')));
          }
          if (_loadedFor != user.uid) {
            _loadedFor = user.uid;
            DeviceStore.instance.load();
          }
          return ListenableBuilder(
            listenable: DeviceStore.instance,
            builder: (context, _) {
              final store = DeviceStore.instance;
              if (!store.loaded || (store.device != null && store.device!.uid != user.uid)) return const _Splash();
              return StepSwitcher(child: store.device == null ? const SetupScreen(key: ValueKey('setup')) : const HomeScreen(key: ValueKey('home')));
            },
          );
        },
      );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const FxSplash();
}
