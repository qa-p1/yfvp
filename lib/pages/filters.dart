import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../data/library.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../youtube/extras.dart';
import '../data/settings.dart';
import '../youtube/models.dart';
import '../ui/pieces.dart' show bottomRoom;

/// A page of blocks that knows about the bar at the bottom.
class Blocks extends StatelessWidget {
  const Blocks({super.key, required this.title, required this.children, this.back = true, this.actions = const []});
  final String title;
  final List<Widget> children;
  final bool back;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 6, 20, bottomRoom(context)),
        child: Align(
          alignment: context.yfWide ? Alignment.topLeft : Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.blocks,
              children: [
                if (back)
                  YfTopBar(title: title, actions: actions)
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(title, style: YfType.headline.copyWith(color: context.yf.ink)),
                        ),
                        ...actions,
                      ],
                    ),
                  ),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class NewGroup extends StatefulWidget {
  const NewGroup(this.channel, {super.key});
  final String channel;
  @override
  State<NewGroup> createState() => _NewGroupState();
}

class _NewGroupState extends State<NewGroup> {
  final _c = TextEditingController();
  void _go() {
    final n = _c.text.trim(), lib = context.app.lib;
    if (n.isEmpty) return;
    final old = lib.groups.where((g) => g.name.toLowerCase() == n.toLowerCase()).firstOrNull;
    old == null ? lib.groups.add(Group(n, {widget.channel})) : old.channels.add(widget.channel);
    _c.clear();
    lib.save();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => YfField(
    controller: _c,
    hint: 'A new group, like Cooking',
    icon: Ph.plus,
    onPage: true,
    onSubmitted: (_) => _go(),
    trailing: YfIconButton(icon: Ph.check, label: 'Make it', onTap: _go),
  );
}

class FiltersPage extends StatefulWidget {
  const FiltersPage({super.key});
  @override
  State<FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends State<FiltersPage> {
  final _word = TextEditingController();

  void _add() {
    final lib = context.app.lib;
    for (final w in _word.text.split(',').map((w) => w.trim()).where((w) => w.isNotEmpty)) {
      if (!lib.words.any((x) => x.toLowerCase() == w.toLowerCase())) lib.words.add(w);
    }
    _word.clear();
    lib.save();
  }

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final p = context.yf, s = lib.settings;
        void set(void Function(Settings s) f) => lib.set(f);
        return Blocks(
          title: 'What I never want to see',
          children: [
            Text(
              'It counts everywhere: home, search, beside a video. Every list still says how many it left out, and why.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            YfCard.rows([
              YfSwitchRow(
                icon: Ph.lightning,
                title: 'Shorts',
                value: s.noShorts,
                onChanged: (v) => set((s) => s.noShorts = v),
              ),
              YfSwitchRow(
                icon: Ph.robot,
                title: 'Made by AI',
                detail: 'YouTube marks some videos. yfvp remembers their channels when it meets one',
                value: s.noAi,
                onChanged: (v) => set((s) => s.noAi = v),
              ),
              YfSwitchRow(
                icon: Ph.lock,
                title: 'Members only',
                detail: 'Videos you cannot play anyway',
                value: s.noMembers,
                onChanged: (v) => set((s) => s.noMembers = v),
              ),
              YfSwitchRow(
                icon: Ph.eye,
                title: 'Already watched',
                value: s.noWatched,
                onChanged: (v) => set((s) => s.noWatched = v),
              ),
              YfSwitchRow(
                icon: Ph.broadcast,
                title: 'Live streams',
                value: s.noLive,
                onChanged: (v) => set((s) => s.noLive = v),
              ),
              YfSwitchRow(
                icon: Ph.megaphone,
                title: 'Loud titles',
                detail: 'They are written calmly. “STOP doing THIS!!!” becomes “Stop doing this”',
                value: s.calmTitles,
                onChanged: (v) => set((s) => s.calmTitles = v),
              ),
              YfSwitchRow(
                icon: Ph.chatCircle,
                title: 'Advertising in comments',
                value: s.noSpam,
                onChanged: (v) => set((s) => s.noSpam = v),
              ),
            ]),
            const YfSection('Words'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    'A video with one of these in its title is gone.',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
                  if (lib.words.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final w in lib.words)
                          YfPress(
                            onTap: () {
                              lib.words.remove(w);
                              lib.save();
                            },
                            label: 'Show “$w” again',
                            radius: 12,
                            color: p.accentSoft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  Text(w, style: YfType.strong.copyWith(color: p.accentText)),
                                  Icon(Ph.x, size: 14, color: p.accentText),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  YfField(
                    controller: _word,
                    hint: 'A word, or several with commas',
                    icon: Ph.textT,
                    onSubmitted: (_) => _add(),
                    trailing: YfIconButton(icon: Ph.plus, label: 'Hide it', onTap: _add),
                  ),
                ],
              ),
            ),
            const YfSection('Channels'),
            YfCard(
              child: lib.blocked.isEmpty
                  ? Text(
                      'None yet. The menu of every video has “Never show this channel”.',
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    )
                  : Column(
                      spacing: 10,
                      children: [
                        for (final Channel c in lib.blocked)
                          Row(
                            spacing: 12,
                            children: [
                              Avatar(name: c.name, url: c.avatar),
                              Expanded(
                                child: Text(c.name, style: YfType.strong.copyWith(color: p.ink)),
                              ),
                              TextLink('Show again', onTap: () => lib.block(c, false)),
                            ],
                          ),
                      ],
                    ),
            ),
            YfSection('Parts of videos', note: 'by SponsorBlock'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  YfSwitchRow(
                    icon: Ph.scissors,
                    title: 'Skip what others marked',
                    detail: 'People mark these parts for each other',
                    value: s.sponsorBlock,
                    onChanged: (v) => set((s) => s.sponsorBlock = v),
                  ),
                  if (s.sponsorBlock)
                    for (final k in PartKind.values)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Text(k.title, style: YfType.strong.copyWith(color: p.ink)),
                          YfSegmented<PartDo>(
                            values: PartDo.values,
                            labels: const ['Skip', 'Ask me', 'Leave'],
                            value: s.parts[k] ?? PartDo.off,
                            onChanged: (d) => set((s) => s.parts[k] = d),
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
