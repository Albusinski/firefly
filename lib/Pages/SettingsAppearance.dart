import 'package:firefly/CustomUI/PlaceholderWidget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firefly/data/app_settings.dart';
import 'package:firefly/data/providers.dart';
import 'package:firefly/theme.dart';

class SettingsAppearance extends StatefulWidget {
  const SettingsAppearance({super.key});

  @override
  State<SettingsAppearance> createState() => _SettingsAppearanceState();
}

class _SettingsAppearanceState extends State<SettingsAppearance> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Appearance"),
        leading: InkWell(
          onTap: () {
            Navigator.pop(context);
          },
          child: Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: Column(
          // spacing: 80,
          children: [Themepicker()],
        ),
      ),
    );
  }
}

class Themepicker extends StatefulWidget {
  const Themepicker({super.key});

  @override
  State<Themepicker> createState() => _ThemepickerState();
}

class _ThemepickerState extends State<Themepicker> {
  double? _scale; // wartosc suwaka w trakcie przeciagania

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final selectedTheme = ref.watch(themeNotifierProvider);
        final s = ref.watch(appSettingsProvider);
        final scheme = Theme.of(context).colorScheme;
        final scale = _scale ?? s.textScale;

        Widget bubble(String text, bool out) => Align(
          alignment: out ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: out ? scheme.primary : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(out ? 18 : 4),
                bottomRight: Radius.circular(out ? 4 : 18),
              ),
            ),
            child: Text(
              text,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 16 * scale,
                color: out ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ),
        );

        return Column(
          spacing: 20,
          children: [
            SizedBox(height: 10),

            Placeholderwidget(
              height: 50,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: SegmentedButton<ThemeMode>(
                  selected: {selectedTheme},
                  segments: [
                    ButtonSegment(value: ThemeMode.light, label: Text("Light")),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text("System"),
                    ),
                    ButtonSegment(value: ThemeMode.dark, label: Text("Dark")),
                  ],
                  onSelectionChanged: (value) {
                    ref
                        .read(themeNotifierProvider.notifier)
                        .setTheme(value.first);
                    // zapamietaj wybor miedzy uruchomieniami
                    ref
                        .read(dbProvider)
                        .setPref('themeMode', AppSettings.modeName(value.first));
                  },
                ),
              ),
            ),

            // podglad czatu w wybranym rozmiarze tekstu
            Placeholderwidget(
              height: 120,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    bubble("Are you nearby?", false),
                    bubble("Right outside.", true),
                  ],
                ),
              ),
            ),

            // rozmiar tekstu
            Placeholderwidget(
              height: 80,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Text("A", style: TextStyle(fontSize: 14)),
                    Expanded(
                      child: Slider(
                        value: scale,
                        min: 0.85,
                        max: 1.3,
                        divisions: 9,
                        onChanged: (v) => setState(() => _scale = v),
                        onChangeEnd: (v) async {
                          await ref
                              .read(dbProvider)
                              .setPref('textScale', '$v');
                          if (mounted) setState(() => _scale = null);
                        },
                      ),
                    ),
                    const Text("A", style: TextStyle(fontSize: 24)),
                  ],
                ),
              ),
            ),

          ],
        );
      },
    );
  }
}
