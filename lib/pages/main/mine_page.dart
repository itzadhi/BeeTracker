import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_ui/status_pill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/app_update_providers.dart';
import '../../utils/website_urls.dart';
import '../settings/about_page.dart';
import '../settings/appearance_settings_page.dart';
import '../settings/automation_page.dart';
import '../settings/data_management_page.dart';
import '../settings/help_center_page.dart';
import '../shared/scaffold/widgets/page_scaffold.dart';
import '../shared/widgets/feature_dot.dart';
import 'mine/bindings/mine_actions.dart';
import 'mine/bindings/mine_cloud.dart';
import 'mine/widgets/mine_profile.dart';

class MinePage extends ConsumerWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    void open(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));

    Widget row(String title, String subtitle, String icon, VoidCallback onTap,
            {bool highlight = false, Widget? trailing}) =>
        BeeMenuRow(
            title: title,
            subtitle: subtitle,
            onTap: onTap,
            trailing: trailing,
            leading: highlight
                ? FeatureDot(
                    anchor: 'personalize', child: BeeLineIcon(icon, size: 19))
                : BeeLineIcon(icon, size: 19));

    Widget group(String label, List<Widget> rows) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(4, 21, 4, 10),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 11, color: Theme.of(context).hintColor))),
          BeeSurface(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, indent: 12, endIndent: 12),
                  rows[i]
                ]
              ]))
        ]);

    final appUpdate = ref.watch(appUpdateStateProvider).available;
    return V4PageScaffold(
        profileHeaderSkin: false,
        backgroundColor: BeeCardTheme.of(context).canvas,
        body: Column(children: [
          BeePageHeader(
              title: l.mineTitle,
              leading:
                  Navigator.of(context).canPop() ? const BackButton() : null,
              actions: [
            BeeIconButton(
                label: l.commonSettings,
                icon: const BeeLineIcon('Settings2'),
                onPressed: () => open(const AppearanceSettingsPage()))
          ]),
          Expanded(
              child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      17, 0, 17, MediaQuery.paddingOf(context).bottom + 16),
                  children: [
                const MineProfileBinding(),
                group(l.v4MineCloudGroup, [const MineCloudBinding()]),
                group(l.v4MineFeaturesGroup, [
                  row(l.dataManagement, l.dataManagementDesc, 'Database',
                      () => open(const DataManagementPage())),
                  row(l.automation, l.automationDesc, 'Clock',
                      () => open(const AutomationPage())),
                  row(l.appearanceSettings, l.appearanceSettingsDesc, 'Palette',
                      () => open(const AppearanceSettingsPage()),
                      highlight: true)
                ]),
                group(l.v4MineHelpGroup, [
                  row(l.about, l.aboutDesc, 'Info',
                      () => open(const AboutPage()),
                      trailing: appUpdate == null
                          ? null
                          : BeeStatusPill(
                              key: const ValueKey('mine-about-update'),
                              label: l.updateAvailablePill(appUpdate.version),
                              tone: BeeTone.warning,
                              icon: BeeLineIcon('Download',
                                  size: 12,
                                  color: beeToneColor(context, BeeTone.warning)))),
                  row(l.mineHelp, l.mineHelpSubtitle, 'CircleHelp', () async {
                    if (kHelpCenterInApp) {
                      open(const HelpCenterPage());
                    } else {
                      await tryOpenMineUrl(Uri.parse(
                          WebsiteUrls.docs(Localizations.localeOf(context))));
                    }
                  })
                ]),
              ]))
        ]));
  }
}
