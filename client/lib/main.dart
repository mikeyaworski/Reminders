import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'ui/home.dart';
import 'ui/login.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(RemindersApp(app: AppModel()..start()));
}

class RemindersApp extends StatelessWidget {
  final AppModel app;
  const RemindersApp({super.key, required this.app});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: app.accent,
    builder: (_, accent, _) => MaterialApp(
      title: 'Reminders',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(accent),
      home: ListenableBuilder(
        listenable: app,
        builder: (_, _) => !app.loaded
            ? const Scaffold()
            : app.signedIn
            ? Home(app: app)
            : LoginPage(app: app),
      ),
    ),
  );
}
