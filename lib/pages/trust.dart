import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/net_log.dart';
import '../ui/app.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import 'filters.dart';

/// Which code this app was made from. GitHub writes it in when it builds.
const builtFrom = String.fromEnvironment('COMMIT');

class TrustPage extends StatelessWidget {
  const TrustPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: Listenable.merge([app.log, lib, app.accountChanged]),
      builder: (context, _) {
        final p = context.yf, s = lib.settings, n = app.log.counts;
        Widget number(Friend f) => Text('${n[f] ?? 0}', style: YfType.numberSmall.weight(600).copyWith(color: p.ink));
        Widget off(IconData i, Friend f, bool on, ValueChanged<bool> set) => YfSwitchRow(
          icon: i,
          title: '${f.title}, ${on ? n[f] ?? 0 : 'off'}',
          detail: f.what,
          value: on,
          onChanged: set,
        );
        Widget here(IconData i, String t, String d) => YfRow(icon: i, title: t, detail: d, trailing: const SizedBox());
        return Blocks(
          title: 'Check it yourself',
          children: [
            Text('Don’t trust us. Look.', style: YfType.headline.copyWith(color: p.ink)),
            Text(
              'yfvp has no server, no account of its own and nothing that counts what you do. Here is how you can see that.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            YfSection(
              'Who it talked to',
              note: 'since ${app.log.since.hour}:${app.log.since.minute.toString().padLeft(2, '0')}',
            ),
            YfCard.rows([
              YfRow(
                icon: PhFill.play,
                title: Friend.youtube.title,
                detail: Friend.youtube.what,
                trailing: number(Friend.youtube),
              ),
              off(Ph.scissors, Friend.sponsorBlock, s.sponsorBlock, (v) => lib.set((s) => s.sponsorBlock = v)),
              off(Ph.thumbsDown, Friend.dislikes, s.dislikes, (v) => lib.set((s) => s.dislikes = v)),
              YfRow(
                icon: Ph.user,
                title: Friend.google.title,
                detail: Friend.google.what,
                trailing: number(Friend.google),
              ),
              if ((n[Friend.github] ?? 0) > 0)
                YfRow(
                  icon: Ph.githubLogo,
                  title: Friend.github.title,
                  detail: Friend.github.what,
                  trailing: number(Friend.github),
                ),
              if ((n[Friend.other] ?? 0) > 0)
                YfRow(
                  icon: Ph.globe,
                  title: Friend.other.title,
                  detail: Friend.other.what,
                  trailing: number(Friend.other),
                ),
              YfRow(
                icon: Ph.prohibit,
                title: 'The people who make yfvp',
                detail: 'There is nothing to talk to',
                trailing: Text('0', style: YfType.numberSmall.weight(600).copyWith(color: p.ink)),
              ),
            ]),
            TextLinkCentre('See every single one', onTap: () => openPage(context, const _LogPage())),
            const YfSection('Is this the real yfvp?'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    builtFrom.isEmpty
                        ? 'This copy was not built by GitHub. Somebody made it on a computer of their own.'
                        : 'Built in the open by GitHub from public code, never on somebody’s laptop. This is the exact code it was made from. Every download has a number beside it, so you can compare the file too.',
                    style: YfType.caption.copyWith(fontSize: 14, color: p.inkSoft),
                  ),
                  if (builtFrom.isNotEmpty) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: SelectableText(
                          builtFrom.length > 12 ? builtFrom.substring(0, 12) : builtFrom,
                          style: YfType.number.copyWith(color: p.ink),
                        ),
                      ),
                    ),
                    YfQuietButton(
                      label: 'See this code on GitHub',
                      icon: Ph.githubLogo,
                      onTap: () => openOutside(Uri.https('github.com', '/qa-p1/yfvp/tree/$builtFrom')),
                    ),
                  ],
                ],
              ),
            ),
            const YfSection('What stays on this device'),
            YfCard.rows([
              here(
                Ph.key,
                'The key to your YouTube',
                app.account.signedIn
                    ? 'In the device’s own safe, never in a backup'
                    : 'There is none. You are not signed in',
              ),
              here(
                Ph.clockCounterClockwise,
                'History, playlists, channels',
                'In files here. Only you can take them out',
              ),
              here(
                Ph.funnel,
                'Your rules and what you search for',
                'The rules are never sent. A search goes to YouTube, without your name',
              ),
            ]),
            YfQuietButton(
              label: 'Erase all of it',
              icon: Ph.trash,
              danger: true,
              onPage: true,
              onTap: () async {
                if (!await ask(
                  context,
                  title: 'Erase everything on this device?',
                  text: 'History, playlists, channels, rules, saved videos and the key to your YouTube. It cannot be undone.',
                  yes: 'Erase',
                ))
                  return;
                await app.erase();
                app.accountChanged.value++;
                app.nav.currentState?.popUntil((r) => r.isFirst);
              },
            ),
            const YfSection('What nobody can promise'),
            YfCard(
              child: Text(
                'YouTube still sees your internet address and which videos you play, like in a browser. Google does not allow apps like this, and some days YouTube will break it until an update comes.',
                style: YfType.caption.copyWith(fontSize: 14, color: p.inkSoft),
              ),
            ),
          ],
        );
      },
    );
  }
}

class TextLinkCentre extends StatelessWidget {
  const TextLinkCentre(this.text, {super.key, required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => YfPress(
    onTap: onTap,
    radius: 12,
    child: SizedBox(
      height: YfSize.minTap,
      child: Center(
        child: Text(text, style: YfType.strong.copyWith(color: context.yf.accentText)),
      ),
    ),
  );
}

class _LogPage extends StatelessWidget {
  const _LogPage();
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return ListenableBuilder(
      listenable: app.log,
      builder: (context, _) {
        final p = context.yf;
        String two(int n) => n.toString().padLeft(2, '0');
        return Blocks(
          title: 'Every single one',
          children: [
            Text(
              'The newest 200. This list is only in memory: it is never written down and never sent. The video itself is loaded by the player, always from googlevideo.com.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  for (final l in app.log.last)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Text(
                          '${two(l.at.hour)}:${two(l.at.minute)}:${two(l.at.second)}',
                          style: YfType.numberSmall.copyWith(color: p.inkSoft),
                        ),
                        Expanded(
                          child: Text(
                            '${l.host}${l.path.length > 60 ? '${l.path.substring(0, 60)}…' : l.path}',
                            style: YfType.caption.copyWith(color: p.ink),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
