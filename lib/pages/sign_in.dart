import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../data/feed.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import '../youtube/account.dart';
import 'bring.dart';
import 'filters.dart';
import 'trust.dart';

/// Signing in. Google's page opens in the person's own browser; here only a short code is shown.
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  Code? _code;
  bool _busy = false, _gone = false;
  Failure? _failure;
  int _turn = 0;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  Future<void> _begin() async {
    final app = context.app, turn = ++_turn;
    setState(() {
      _busy = true;
      _failure = null;
      _code = null;
    });
    try {
      final c = await app.account.begin();
      if (_gone || turn != _turn) return;
      setState(() {
        _code = c;
        _busy = false;
      });
      final yes = await app.account.wait(c, stopped: () => _gone || turn != _turn);
      if (turn != _turn) return;
      if (!yes) {
        if (!_gone) {
          setState(() {
            _code = null;
            _failure = const Failure('The code ran out, or Google was told no.', kind: Trouble.signIn);
          });
        }
        return;
      }
      app.accountChanged.value++;
      await _bringFollows(app);
      if (!_gone && mounted) setState(() => _code = null);
    } on Failure catch (e) {
      if (!_gone) setState(() => _failure = e);
    } on Object catch (e) {
      if (!_gone) setState(() => _failure = Failure('The sign-in did not work.', why: '$e', kind: Trouble.signIn));
    }
    if (!_gone && mounted) setState(() => _busy = false);
  }

  static Future<void> _bringFollows(App app) async {
    try {
      final l = await app.account.channels();
      final have = app.lib.follows.map((c) => c.id).toSet();
      app.lib.follows.addAll(l.where((c) => have.add(c.id)));
      app.lib.save();
      app.ctl.say('${l.length} channels are here.');
    } on Failure catch (e) {
      app.ctl.say(e.say);
    }
    await app.feeds.load(FeedKind.mine, fresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.accountChanged]),
      builder: (context, _) {
        final signed = app.account.signedIn, s = lib.settings, c = _code;
        return Blocks(
          title: 'Your YouTube',
          children: [
            Text(
              signed ? 'Your YouTube is here.' : 'Sign in on Google’s own page.',
              style: YfType.headline.copyWith(color: p.ink),
            ),
            if (!signed)
              Text(
                'It opens in your browser. yfvp never sees your password. Google gives it a key, and the key stays in this device’s own safe.',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
            if (c != null)
              YfCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    Text(
                      'Type this code there',
                      textAlign: TextAlign.center,
                      style: YfType.strong.copyWith(color: p.inkSoft),
                    ),
                    FittedBox(
                      child: SelectableText(c.text, style: YfType.display.copyWith(color: p.ink, letterSpacing: 1)),
                    ),
                    YfPrimaryButton(
                      label: 'Copy it and open Google',
                      icon: Ph.globe,
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: c.text));
                        await openOutside(c.page);
                      },
                    ),
                    Text(
                      'The address is ${c.page.host}${c.page.path}. Check that it is in your browser’s bar before you sign in. Google calls yfvp “YouTube on TV” there, because it signs in the way a television does.',
                      style: YfType.caption.copyWith(fontSize: 14, color: p.inkSoft),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 10,
                      children: [
                        SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                        ),
                        Text('Waiting for you', style: YfType.caption.copyWith(color: p.inkSoft)),
                      ],
                    ),
                  ],
                ),
              ),
            if (_failure != null) TroubleCard(_failure!),
            if (signed)
              YfCard.rows([
                YfRow(
                  icon: Ph.check,
                  title: 'Signed in on this device',
                  detail: 'The key lies in this device’s safe and nowhere else',
                  trailing: const SizedBox(),
                ),
                YfRow(
                  icon: Ph.users,
                  title: 'Bring my channels again',
                  detail: '${lib.follows.length} here now',
                  onTap: () => _bringFollows(app),
                ),
              ])
            else if (c == null) ...[
              YfPrimaryButton(label: 'Get a code', icon: Ph.user, busy: _busy, onTap: _begin),
              YfQuietButton(
                label: 'Bring a file, no sign-in',
                icon: Ph.file,
                onPage: true,
                onTap: () => openPage(context, const BringPage()),
              ),
            ],
            const YfSection('What yfvp may do'),
            YfCard.rows([
              const YfRow(
                icon: Ph.listBullets,
                title: 'Read your feed and your channels',
                detail: 'So home looks like you from the first minute',
                trailing: SizedBox(),
              ),
              const YfRow(
                icon: Ph.shield,
                title: 'Videos play without your account',
                detail: 'It is only used for the lists',
                trailing: SizedBox(),
              ),
              YfSwitchRow(
                icon: Ph.clockCounterClockwise,
                title: 'Tell YouTube what I watched',
                detail: 'Keeps your feed learning. Off: only yfvp remembers',
                value: s.tellWatched,
                onChanged: (v) => lib.set((s) => s.tellWatched = v),
              ),
              YfSwitchRow(
                icon: Ph.thumbsUp,
                title: 'Like and follow as me',
                detail: 'Your likes and follows go to YouTube too',
                value: s.actAsMe,
                onChanged: (v) => lib.set((s) => s.actAsMe = v),
              ),
            ]),
            const YfSection('Good to know'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'Google does not allow apps like yfvp. We know of nobody who lost an account only for using one, but nobody can promise it. If losing this account would hurt, use a second one, or bring a file instead.',
                    style: YfType.caption.copyWith(fontSize: 14, color: p.inkSoft),
                  ),
                  TextLink('How to check that yfvp keeps its word', onTap: () => openPage(context, const TrustPage())),
                ],
              ),
            ),
            if (signed)
              YfQuietButton(
                label: 'Sign out and forget the key',
                icon: Ph.signOut,
                danger: true,
                onPage: true,
                onTap: () async {
                  await app.account.leave();
                  app.feeds.lists[FeedKind.mine]!
                    ..videos = []
                    ..next = null
                    ..at = null;
                  app.accountChanged.value++;
                  app.ctl.say('Signed out. The key is gone, here and at Google.');
                },
              ),
          ],
        );
      },
    );
  }
}
