import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/library.dart';
import '../data/saver.dart';
import '../pages/library.dart' show DownloadsPage;
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'menu.dart';
import 'sheets.dart';

String savedAs(SavedVideo s) =>
    s.onlySound ? 'Only sound' : qualityText(s.picture == null ? s.height : rung(s.picture!.width, s.picture!.height));

/// Everything about keeping one video on this device: what to choose from, how far it is, and what went wrong.
Future<void> showDownload(BuildContext context, Video v) => openSheet<void>(context, builder: (_) => _Download(v));

class _Download extends StatefulWidget {
  const _Download(this.v);
  final Video v;
  @override
  State<_Download> createState() => _DownloadState();
}

class _DownloadState extends State<_Download> {
  List<Offer>? _offers;
  Failure? _failure;
  int? _chosen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  Future<void> _look() async {
    final app = context.app;
    if (app.lib.saved[widget.v.id] != null) return;
    setState(() => _failure = null);
    try {
      final l = await app.saver.offers(widget.v);
      if (l.isEmpty) throw const Failure('YouTube does not give this one away.');
      if (!mounted) return;
      final want = app.lib.settings.downloadHeight;
      setState(() {
        _offers = l;
        _chosen = want == 0 && l.last.height == 0
            ? 0
            : l.where((o) => o.height > 0 && o.height <= want).firstOrNull?.height ?? l.first.height;
      });
    } on Failure catch (e) {
      if (mounted) setState(() => _failure = e);
    } on Object catch (e) {
      if (mounted) setState(() => _failure = Failure('The choices do not want to load.', why: '$e'));
    }
  }

  void _start() {
    final app = context.app, h = _chosen!;
    app.lib.set((s) => s.downloadHeight = h);
    app.saver.save(widget.v, h);
    Navigator.pop(context);
    app.ctl.say('Downloading.', action: 'Show', run: () => openPageOf(app, const DownloadsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, p = context.yf, v = widget.v;
    return ListenableBuilder(
      listenable: Listenable.merge([app.saver, app.lib]),
      builder: (context, _) {
        final s = app.lib.saved[v.id], part = app.saver.part[v.id], broken = app.saver.trouble[v.id];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              spacing: 12,
              children: [
                SizedBox(width: 104, child: VideoThumb(v, radius: 14)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        s == null
                            ? 'Download'
                            : s.done
                            ? 'On this device'
                            : part != null
                            ? 'Downloading'
                            : 'Download stopped',
                        style: YfType.heading.copyWith(color: p.ink),
                      ),
                      Text(
                        app.rules.title(v),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.caption.copyWith(color: p.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (s != null && s.done) ...[
              Text(
                '${savedAs(s)}, ${size(s.bytes)}. It plays without internet.',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
              YfPrimaryButton(
                label: 'Play',
                icon: PhFill.play,
                onTap: () {
                  Navigator.pop(context);
                  app.ctl.open(s.video);
                },
              ),
              YfQuietButton(
                label: 'Delete from this device',
                icon: Ph.trash,
                onPage: true,
                onTap: () {
                  Navigator.pop(context);
                  app.saver.leave(v.id);
                  app.ctl.say('Deleted from this device.', action: 'Undo', run: () => app.saver.stay(v.id));
                },
              ),
            ] else if (s != null) ...[
              if (part != null)
                Going(part)
              else
                Text(broken?.say ?? 'It waits for the internet.', style: YfType.body.copyWith(color: p.ink)),
              if (part == null)
                YfPrimaryButton(label: 'Go on', icon: Ph.arrowClockwise, onTap: () => app.saver.again(v.id)),
              YfQuietButton(
                label: part == null ? 'Forget it' : 'Stop',
                icon: Ph.x,
                onPage: true,
                onTap: () {
                  Navigator.pop(context);
                  app.saver.remove(v.id);
                },
              ),
            ] else if (_failure != null)
              TroubleCard(_failure!, again: _look)
            else if (_offers == null)
              const Waiting()
            else ...[
              Column(
                spacing: 2,
                children: [
                  for (final o in _offers!.where((o) => o.height == 0 || o.height >= 240 || _offers!.length < 4))
                    _Choice(
                      icon: o.height == 0 ? Ph.headphones : Ph.filmStrip,
                      title: o.height == 0 ? 'Only sound' : qualityText(o.height),
                      detail: size(o.bytes),
                      on: _chosen == o.height,
                      onTap: () => setState(() => _chosen = o.height),
                    ),
                ],
              ),
              YfPrimaryButton(
                label: 'Download',
                icon: Ph.downloadSimple,
                trailing: size(_offers!.where((o) => o.height == _chosen).firstOrNull?.bytes ?? 0),
                onTap: _start,
              ),
              if (Platform.isIOS)
                Text(
                  'An iPhone pauses it soon after you leave yfvp, unless a video is playing. It goes on when you come back.',
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.title, required this.detail, required this.on, required this.onTap});
  final IconData icon;
  final String title, detail;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      selected: on,
      radius: 14,
      color: on ? p.accentSoft : null,
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            spacing: 12,
            children: [
              Icon(icon, size: 20, color: on ? p.ink : p.inkSoft),
              Expanded(
                child: Text(title, style: YfType.strong.copyWith(color: p.ink)),
              ),
              Text(detail, style: YfType.numberSmall.copyWith(color: p.inkSoft)),
              Icon(on ? PhFill.checkCircle : Ph.circle, size: 21, color: on ? p.accent : p.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// How far a download is.
class Going extends StatelessWidget {
  const Going(this.part, {super.key});
  final double part;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: part == 0 ? null : part,
              minHeight: 6,
              color: p.accent,
              backgroundColor: p.line,
            ),
          ),
        ),
        Text('${(part * 100).round()}%', style: YfType.numberSmall.weight(600).copyWith(color: p.ink)),
      ],
    );
  }
}
