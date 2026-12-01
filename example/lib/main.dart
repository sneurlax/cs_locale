import 'dart:async';

import 'package:cs_locale/cs_locale.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MaterialApp(home: Readings()));

/// Shows what cs_locale reads and each time it reports the settings, next
/// to a number field for comparing with the separator the system's keypad
/// types.
class Readings extends StatefulWidget {
  const Readings({super.key});

  @override
  State<Readings> createState() => _ReadingsState();
}

class _ReadingsState extends State<Readings> {
  late final StreamSubscription<LocaleSettings> _settings;
  String _shown = 'Reading…';
  final _reported = <String>[];

  @override
  void initState() {
    super.initState();
    // The stream starts with the settings as they are, so there is nothing
    // to ask for first.
    _settings = const CsLocale().settings.listen(_show, onError: _showError);
  }

  @override
  void dispose() {
    _settings.cancel();
    super.dispose();
  }

  void _show(LocaleSettings settings) {
    // Whether the app was in the foreground tells which path reported it.
    final state = WidgetsBinding.instance.lifecycleState?.name;
    setState(() {
      _reported.add('${_reported.length + 1}. while $state: $settings');
      _shown =
          'Locale: ${settings.locale}\n'
          'App language: ${settings.appLanguage}\n'
          'System language: ${settings.systemLanguage}\n'
          'Region: ${settings.region}\n'
          'Decimal separator: ${settings.decimalSeparator}\n'
          'Grouping separator: ${settings.groupingSeparator}\n'
          'Group sizes: ${settings.groupSizes}\n'
          'Zero digit: ${settings.zeroDigit}';
    });
  }

  void _showError(Object error) => setState(() => _shown = 'Failed: $error');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('cs_locale')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_shown, key: const Key('settings')),
            const SizedBox(height: 16),
            const TextField(
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Type a number'),
            ),
            const SizedBox(height: 16),
            Text(
              'Reported:\n${_reported.join('\n')}\n\n'
              'Change the language, region or number format in the system '
              'settings to see it reported again.',
              key: const Key('reported'),
            ),
          ],
        ),
      ),
    );
  }
}
