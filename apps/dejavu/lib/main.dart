import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const DejavuPlaceholderApp());
}

class DejavuPlaceholderApp extends StatelessWidget {
  const DejavuPlaceholderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Dejavu',
      home: Scaffold(body: Center(child: Text('DÉJÀ VU'))),
    );
  }
}
