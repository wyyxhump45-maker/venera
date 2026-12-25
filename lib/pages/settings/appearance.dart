part of 'settings_page.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Appearance".tl)),
        if (App.isIOS)
          _SwitchSetting(
            title: Localizations.localeOf(context).languageCode == 'zh'
                ? '液态玻璃界面' : 'Liquid Glass',
            subtitle: Localizations.localeOf(context).languageCode == 'zh'
                ? 'iOS 26 使用液态玻璃，旧系统使用毛玻璃。关闭可恢复原版界面。'
                : 'Uses frosted glass before iOS 26. Turn off to restore the original interface.',
            settingKey: 'iosGlass',
            onChanged: App.forceRebuild,
          ).toSliver(),
        SelectSetting(
          title: "Theme Mode".tl,
          settingKey: "theme_mode",
          optionTranslation: {
            "system": "System".tl,
            "light": "Light".tl,
            "dark": "Dark".tl,
          },
          onChanged: () async {
            App.forceRebuild();
          },
        ).toSliver(),
        SelectSetting(
          title: "Theme Color".tl,
          settingKey: "color",
          optionTranslation: {
            "system": "System".tl,
            "red": "Red".tl,
            "pink": "Pink".tl,
            "purple": "Purple".tl,
            "green": "Green".tl,
            "orange": "Orange".tl,
            "blue": "Blue".tl,
          },
          onChanged: () async {
            await App.init();
            App.forceRebuild();
          },
        ).toSliver(),
      ],
    );
  }
}
