// 关于页（P2）：版本 / 开源许可 / 隐私说明。
//
// 版本常量与 `pubspec.yaml` 的 `version` 人工同步（当前 0.0.1+1）；不引入
// package_info 插件只为读一个字符串。
import 'package:flutter/material.dart';

import 'content_constraints.dart';
import 'home_shell.dart' show kShellBottomInset;
import 'mi_like_ui/mi_like_ui.dart'
    show
        MiColors,
        MiDialog,
        MiDialogAction,
        MiDialogActionStyle,
        MiScrollBinder,
        MiThemeMode,
        MiTopBar,
        MiTopBarMetrics,
        showMiDialog;
import 'settings_kit.dart';

/// 应用版本（与 `pubspec.yaml` `version: 0.0.1+1` 同步）。
const String kAppVersion = '0.0.1（1）';

/// 关于页。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final MiThemeMode mode = Theme.of(context).brightness == Brightness.light
        ? MiThemeMode.light
        : MiThemeMode.dark;
    return ColoredBox(
      color: MiColors.pageBackgroundFor(mode),
      child: Material(
        type: MaterialType.transparency,
        child: MiScrollBinder(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AppContentConstraints(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      MiTopBarMetrics.contentTopInset,
                      16,
                      kShellBottomInset,
                    ),
                    children: <Widget>[
                      const SizedBox(height: 12),
                      Center(
                        child: Column(
                          children: <Widget>[
                            const Icon(Icons.menu_book,
                                size: 64, color: MiColors.accent),
                            const SizedBox(height: 12),
                            Text(
                              '阅读M',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '版本 $kAppVersion',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      SettingsGroupCard(
                        children: <Widget>[
                          SettingsTile(
                            icon: Icons.article_outlined,
                            accent: SettingsAccents.blue,
                            title: '开源许可',
                            subtitle: '查看第三方依赖与字体许可',
                            onTap: () => showLicensePage(
                              context: context,
                              applicationName: '阅读M',
                              applicationVersion: kAppVersion,
                            ),
                          ),
                          SettingsTile(
                            icon: Icons.shield_outlined,
                            accent: SettingsAccents.green,
                            title: '隐私说明',
                            subtitle: '阅读数据本地保存，AI 只发送必要片段',
                            onTap: () => _showPrivacy(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '阅读M 是一个本地优先的电子书阅读器。'
                        '没有商城、没有社交，阅读进度、书签、生词与设置默认只保存在本机。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color:
                                  Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: MiTopBar(
                  title: '关于',
                  showBack: true,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPrivacy(BuildContext context) async {
    await showMiDialog(
      context,
      dialog: MiDialog(
        title: '隐私说明',
        message: '1. 书籍、进度、书签、生词、统计与设置保存在本机应用私有目录。\n'
            '2. AI 功能只向你在设置中配置的接口发送请求；最保守模式下仅发送选中文本。\n'
            '3. API 密钥优先写入系统安全存储；平台不支持时会在设置页明确标注明文存储。\n'
            '4. 应用不包含广告、统计上报或第三方追踪。',
        messageAlign: TextAlign.start,
        actions: <MiDialogAction>[
          MiDialogAction(
            label: '知道了',
            style: MiDialogActionStyle.filled,
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}
