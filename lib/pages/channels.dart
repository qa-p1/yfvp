import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/feed.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../youtube/models.dart';
import 'bring.dart';
import 'filters.dart';
import 'sign_in.dart';

/// Followed channels, those with the newest video first, and which of them have something new since yesterday.
({List<Channel> order, Set<String> fresh, Map<String, DateTime> last}) channelsNow(BuildContext context) {
  final app = context.app, last = <String, DateTime>{}, fresh = <String>{};
  for (final v in app.feeds.lists[FeedKind.following]!.videos) {
    final id = v.channelId, at = v.at;
    if (id == null || at == null) continue;
    if (last[id]?.isBefore(at) ?? true) last[id] = at;
    if (DateTime.now().difference(at).inHours < 24 && !app.lib.seen.containsKey(v.id)) fresh.add(id);
  }
  final old = DateTime(2000);
  final order = [...app.lib.follows]..sort((a, b) => (last[b.id] ?? old).compareTo(last[a.id] ?? old));
  return (order: order, fresh: fresh, last: last);
}

/// The channels the person follows, and everything new from them, newest first, with an end.
class ChannelsPage extends StatefulWidget {
  const ChannelsPage({super.key});
  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends State<ChannelsPage> {
  String? _group;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load({bool fresh = false}) => mounted ? context.app.feeds.load(FeedKind.following, fresh: fresh) : null;

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.feeds]),
      builder: (context, _) {
        final f = app.feeds.lists[FeedKind.following]!, now = channelsNow(context);
        final group = lib.groups.where((g) => g.name == _group).firstOrNull;
        final all = f.videos.where((v) => group?.channels.contains(v.channelId) ?? true).take(150);
        final r = app.rules.sift(all);
        return ShelfPage(
          title: 'Channels',
          maxWidth: 1400,
          actions: [
            if (f.loading && app.feeds.progress.$2 > 0)
              Text(
                '${app.feeds.progress.$1} of ${app.feeds.progress.$2}',
                style: YfType.numberSmall.copyWith(color: p.inkSoft),
              )
            else if (lib.follows.isNotEmpty)
              YfIconButton(icon: Ph.arrowClockwise, label: 'Look for new videos', onTap: () => _load(fresh: true)),
          ],
          slivers: [
            if (lib.follows.isEmpty)
              const SliverToBoxAdapter(child: NoChannels())
            else ...[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Head(
                      '${lib.follows.length} ${lib.follows.length == 1 ? 'channel' : 'channels'}',
                      onTap: () => openPage(context, const AllChannelsPage()),
                    ),
                    // The strip goes to the edge of the screen, past the page's own margin.
                    SizedBox(
                      height: 98 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.4),
                      child: LayoutBuilder(
                        builder: (_, c) => OverflowBox(
                          maxWidth: c.maxWidth + 40,
                          child: FaceRail([
                            for (final c in now.order)
                              if (group?.channels.contains(c.id) ?? true) c,
                          ], fresh: now.fresh),
                        ),
                      ),
                    ),
                    if (lib.groups.isNotEmpty)
                      YfChips<String?>(
                        scroll: true,
                        value: group?.name,
                        choices: [const YfChoice(null, 'All'), for (final g in lib.groups) YfChoice(g.name, g.name)],
                        onChanged: (g) => setState(() => _group = g),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              VideoGrid(count: r.show.length, builder: (_, i) => VideoCard(r.show[i])),
              SliverToBoxAdapter(
                child: f.failure != null
                    ? TroubleCard(f.failure!, again: () => _load(fresh: true))
                    : f.loading && r.show.isEmpty
                    ? const Waiting()
                    : FeedEnd(
                        title: r.show.isEmpty ? 'Nothing new.' : 'That is everything new.',
                        text: 'New videos come when your channels make them.',
                        hidden: r.hidden,
                      ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Nobody is followed yet. Three ways to change that.
class NoChannels extends StatelessWidget {
  const NoChannels({super.key});
  @override
  Widget build(BuildContext context) => YfEmpty(
    icon: Ph.users,
    title: 'You follow nobody yet.',
    detail: 'Search for a channel you like, or bring those you already follow.',
    action: Column(
      spacing: 8,
      children: [
        YfPrimaryButton(label: 'Bring my YouTube', icon: Ph.user, onTap: () => openPage(context, const SignInPage())),
        YfQuietButton(
          label: 'Use a file',
          icon: Ph.file,
          onPage: true,
          onTap: () => openPage(context, const BringPage()),
        ),
        YfQuietButton(
          label: 'Search',
          icon: Ph.magnifyingGlass,
          onPage: true,
          onTap: () {
            context.app.nav.currentState?.popUntil((r) => r.isFirst);
            context.app.tab.value = 1;
          },
        ),
      ],
    ),
  );
}

/// The feed is over. That is good news, so it is said.
class FeedEnd extends StatelessWidget {
  const FeedEnd({super.key, required this.title, required this.text, this.hidden = const {}, this.more});
  final String title, text;
  final Map<Hidden, int> hidden;
  final VoidCallback? more;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 34, 12, 8),
      child: Column(
        spacing: 8,
        children: [
          Icon(Ph.checkCircle, size: 30, color: p.inkSoft),
          Text(
            title,
            textAlign: TextAlign.center,
            style: YfType.title.copyWith(color: p.ink),
          ),
          Text(
            text,
            textAlign: TextAlign.center,
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
          if (more != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: YfQuietButton(label: 'Show more', icon: Ph.plus, onPage: true, expand: false, onTap: more),
            ),
          if (hidden.isNotEmpty)
            TextLink('Hidden: ${Rules.say(hidden)}', onTap: () => openPage(context, const FiltersPage())),
        ],
      ),
    );
  }
}

enum _By { fresh, name }

class AllChannelsPage extends StatefulWidget {
  const AllChannelsPage({super.key});
  @override
  State<AllChannelsPage> createState() => _AllChannelsPageState();
}

class _AllChannelsPageState extends State<AllChannelsPage> {
  _By _by = _By.fresh;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.feeds]),
      builder: (context, _) {
        final now = channelsNow(context);
        final l = now.order.where((c) => c.name.toLowerCase().contains(_q)).toList();
        if (_by == _By.name) l.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return ShelfPage(
          title: 'All channels',
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    YfField(
                      hint: 'Find one of ${lib.follows.length}',
                      icon: Ph.magnifyingGlass,
                      onPage: true,
                      onChanged: (t) => setState(() => _q = t.trim().toLowerCase()),
                    ),
                    YfChips<_By>(
                      value: _by,
                      choices: const [YfChoice(_By.fresh, 'Newest video'), YfChoice(_By.name, 'A to Z')],
                      onChanged: (b) => setState(() => _by = b),
                    ),
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: l.length,
              itemBuilder: (_, i) => ChannelRow(
                l[i],
                line: now.last[l[i].id] == null ? null : 'New video ${ago(now.last[l[i].id]!)}',
                fresh: now.fresh.contains(l[i].id),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A channel in a list.
class ChannelRow extends StatelessWidget {
  const ChannelRow(this.c, {super.key, this.line, this.fresh = false});
  final Channel c;
  final String? line;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final facts = line ?? [?c.handle, if (c.followers != null) '${count(c.followers!)} followers'].join(', ');
    return Row(
      children: [
        Expanded(
          child: YfPress(
            onTap: () => openChannel(context, c.id, name: c.name, avatar: c.avatar),
            onLongPress: () => showChannelMenu(context, c),
            radius: 16,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 14,
                children: [
                  Avatar(name: c.name, url: c.avatar, id: c.id, size: 50),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 1,
                      children: [
                        Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.strong.copyWith(color: p.ink),
                        ),
                        if (facts.isNotEmpty)
                          Text(
                            facts,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.caption.copyWith(color: p.inkSoft),
                          ),
                      ],
                    ),
                  ),
                  if (fresh)
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                    ),
                ],
              ),
            ),
          ),
        ),
        YfIconButton(icon: Ph.dotsThree, label: 'More for this channel', onTap: () => showChannelMenu(context, c)),
      ],
    );
  }
}
