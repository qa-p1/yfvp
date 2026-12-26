import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../data/talk.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'linked.dart';
import 'menu.dart';

/// The comments of the video that is on.
class TalkList extends StatefulWidget {
  const TalkList(this.v, {super.key});
  final Video v;
  @override
  State<TalkList> createState() => _TalkListState();
}

class _TalkListState extends State<TalkList> {
  late Talk _talk = context.app.talks.of(widget.v.id);

  @override
  void didUpdateWidget(TalkList old) {
    super.didUpdateWidget(old);
    if (old.v.id != widget.v.id) _talk = context.app.talks.of(widget.v.id);
  }

  /// Not in the middle of drawing.
  void _soon(VoidCallback f) => WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? f() : null);

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl, talk = _talk;
    final first = ctl.about?.commentsToken;
    if (first != null && !talk.started) _soon(() => talk.begin(first));
    if (!talk.started && ctl.about == null && ctl.aboutFailure != null) {
      return SliverToBoxAdapter(child: TroubleCard(ctl.aboutFailure!, again: ctl.askAround));
    }
    if (ctl.about != null && first == null) {
      return const SliverToBoxAdapter(
        child: YfEmpty(icon: Ph.chatCircle, title: 'No comments here.', detail: 'The channel turned them off.'),
      );
    }
    return ListenableBuilder(
      listenable: talk,
      builder: (context, _) => SliverMainAxisGroup(
        slivers: [
          if (talk.canSort)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: YfChips<bool>(
                  value: talk.byNew,
                  choices: const [YfChoice(false, 'Best first'), YfChoice(true, 'Newest first')],
                  onChanged: (n) => talk.sort(newest: n),
                ),
              ),
            ),
          SliverList.builder(
            itemCount: talk.all.length + 1,
            itemBuilder: (context, i) {
              if (i < talk.all.length) {
                final c = talk.all[i];
                return KeyedSubtree(key: ValueKey(c.id), child: _comment(context, c));
              }
              if (talk.failure != null) return TroubleCard(talk.failure!, again: talk.go);
              if (talk.more && !talk.busy) _soon(() => talk.busy ? null : talk.go());
              if (talk.busy || talk.more || !talk.started) return const Waiting();
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  talk.hidden > 0 ? 'That is all. ${talk.hidden} with advertising left out.' : 'That is all.',
                  textAlign: TextAlign.center,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _comment(BuildContext context, Comment c, {bool reply = false}) {
    final p = context.yf;
    // A reply has no replies of its own, whatever YouTube sends.
    final r = reply ? null : _talk.replies[c.id];
    return Padding(
      padding: EdgeInsets.only(bottom: 16, left: reply ? 44 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          GestureDetector(
            onTap: c.channelId == null ? null : () => openChannel(context, c.channelId!, name: c.by, avatar: c.avatar),
            child: Avatar(name: c.by, url: c.avatar, size: reply ? 28 : 34),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(c.by, style: YfType.strong.copyWith(fontSize: 14, color: c.maker ? p.accentText : p.ink)),
                    Text(
                      [
                        if (c.pinned) 'pinned',
                        if (c.when.isNotEmpty) c.when,
                        if (c.hearted) 'loved by the channel',
                      ].join(', '),
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
                Folded(c.text),
                Row(
                  children: [
                    if (c.likes != null) ...[
                      Icon(Ph.thumbsUp, size: 15, color: p.inkSoft),
                      const SizedBox(width: 5),
                      Text(c.likes!, style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                      const SizedBox(width: 8),
                    ],
                    if (c.repliesToken != null && !reply)
                      TextLink(
                        r?.open ?? false ? 'Hide the replies' : '${c.replies} ${c.replies == 1 ? 'reply' : 'replies'}',
                        onTap: () => _talk.answers(c),
                      ),
                  ],
                ),
                if (r != null && r.open) ...[
                  for (final x in r.list)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Transform.translate(
                        offset: const Offset(-44, 0),
                        child: _comment(context, x, reply: true),
                      ),
                    ),
                  if (r.busy)
                    const Align(alignment: Alignment.centerLeft, child: Waiting())
                  else if (r.failure != null)
                    TextLink('${r.failure!.say} Try again', onTap: () => _talk.moreAnswers(c))
                  else if (r.next != null)
                    TextLink('More replies', onTap: () => _talk.moreAnswers(c)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
