import '../../profile/presentation/widgets/visitor_identity_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/widgets/mitzone_card.dart';
import '../data/add_friends_repository.dart';

class AddFriendsPanel extends ConsumerStatefulWidget {
  const AddFriendsPanel({this.token, super.key});

  final String? token;

  @override
  ConsumerState<AddFriendsPanel> createState() => _AddFriendsPanelState();
}

class _AddFriendsPanelState extends ConsumerState<AddFriendsPanel> {
  final username = TextEditingController();
  final chosenHandle = TextEditingController();
  FriendSearchResult? result;
  String? searchMessage;
  bool searching = false;
  bool updating = false;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    final token = widget.token;
    if (token != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) search(token: token);
      });
    }
  }

  @override
  void dispose() {
    username.dispose();
    chosenHandle.dispose();
    super.dispose();
  }

  Future<void> search({String? token}) async {
    final repository = ref.read(addFriendsRepositoryProvider);
    if (repository == null || searching || sending) return;
    final query = username.text.trim().toLowerCase();
    if (token == null && !friendUsernamePattern.hasMatch(query)) {
      setState(() {
        result = null;
        searchMessage =
            'Enter a username with 3–24 letters, numbers or underscores.';
      });
      return;
    }
    setState(() {
      searching = true;
      result = null;
      searchMessage = null;
    });
    try {
      final found = await repository.find(
        username: token == null ? query : null,
        token: token,
      );
      if (!mounted) return;
      setState(() {
        result = found;
        searchMessage = found == null ? 'No available profile found.' : null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => searchMessage = 'Search is unavailable. Try again.');
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> scan() async {
    final token = await Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(builder: (_) => const _ProfileQrScanner()),
    );
    if (mounted && token != null) await search(token: token);
  }

  Future<void> setHandle(String name, bool enabled) async {
    final repository = ref.read(addFriendsRepositoryProvider);
    if (repository == null || updating) return;
    if (!friendUsernamePattern.hasMatch(name)) {
      feedback('Use 3–24 lowercase letters, numbers or underscores.');
      return;
    }
    setState(() => updating = true);
    try {
      await repository.setHandle(name, enabled);
      if (mounted) ref.invalidate(friendHandleProvider);
    } catch (_) {
      if (mounted) feedback('Could not save this username or setting.');
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  Future<void> send(FriendSearchResult person) async {
    final repository = ref.read(addFriendsRepositoryProvider);
    if (repository == null || sending) return;
    setState(() => sending = true);
    try {
      await repository.send(person.username);
      if (!mounted) return;
      setState(() {
        result = null;
        searchMessage = 'Connection request sent.';
      });
    } catch (_) {
      if (mounted) {
        feedback('Request unavailable. Check Requests or try again later.');
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void feedback(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    if (ref.watch(addFriendsRepositoryProvider) == null) {
      return const Center(
        child: Text('Add Friends requires a Mitzone account.'),
      );
    }
    final handle = ref.watch(friendHandleProvider);
    final person = result;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: username,
          decoration: const InputDecoration(labelText: 'Username'),
          autocorrect: false,
          textInputAction: TextInputAction.search,
          enabled: !searching && !sending,
          onSubmitted: (_) => search(),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: searching || sending ? null : () => search(),
              icon: const Icon(Icons.search),
              label: Text(searching ? 'Searching…' : 'Search'),
            ),
            OutlinedButton.icon(
              onPressed: searching || sending ? null : scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan QR code'),
            ),
          ],
        ),
        if (searchMessage case final message?)
          Semantics(liveRegion: true, child: Text(message)),
        if (person != null) ...[
          const SizedBox(height: 12),
          MitzoneCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VisitorIdentityButton(
                  name: person.displayName,
                  username: person.username,
                ),
                Text('@${person.username}'),
                TextButton(
                  onPressed: sending ? null : () => send(person),
                  child: Text(sending ? 'Sending…' : 'Send connection request'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        MitzoneCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your profile link',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              handle.when(
                data: (value) => value == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Choose a permanent username to let people find you and send requests. You can turn this off anytime.',
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: chosenHandle,
                            decoration: const InputDecoration(
                              labelText: 'Choose a username',
                            ),
                            maxLength: 24,
                            autocorrect: false,
                            enabled: !updating,
                          ),
                          TextButton(
                            onPressed: updating
                                ? null
                                : () => setHandle(
                                    chosenHandle.text.trim().toLowerCase(),
                                    true,
                                  ),
                            child: const Text('Enable discoverability'),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('@${value.username}'),
                            subtitle: const Text(
                              'Allow search, profile links and QR codes',
                            ),
                            value: value.discoverable,
                            onChanged: updating
                                ? null
                                : (enabled) =>
                                      setHandle(value.username, enabled),
                          ),
                          if (value.discoverable) ...[
                            Center(
                              child: QrImageView(
                                data: profileLink(value.shareToken).toString(),
                                size: 176,
                                backgroundColor: Colors.white,
                                semanticsLabel: 'Your Mitzone profile QR code',
                              ),
                            ),
                            Builder(
                              builder: (buttonContext) => TextButton.icon(
                                icon: const Icon(Icons.ios_share),
                                label: const Text('Share profile link'),
                                onPressed: () async {
                                  final box =
                                      buttonContext.findRenderObject()
                                          as RenderBox;
                                  try {
                                    await SharePlus.instance.share(
                                      ShareParams(
                                        text: profileLink(
                                          value.shareToken,
                                        ).toString(),
                                        sharePositionOrigin:
                                            box.localToGlobal(Offset.zero) &
                                            box.size,
                                      ),
                                    );
                                  } catch (_) {
                                    if (mounted) {
                                      feedback('Could not open sharing.');
                                    }
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => TextButton(
                  onPressed: () => ref.invalidate(friendHandleProvider),
                  child: const Text('Profile link unavailable. Retry'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileQrScanner extends StatefulWidget {
  const _ProfileQrScanner();

  @override
  State<_ProfileQrScanner> createState() => _ProfileQrScannerState();
}

class _ProfileQrScannerState extends State<_ProfileQrScanner> {
  bool completed = false;
  bool invalid = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan a Mitzone profile')),
    body: Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          errorBuilder: (_, _) => const Center(
            child: Text(
              'Camera unavailable. You can search by username instead.',
            ),
          ),
          onDetect: (capture) {
            if (completed) return;
            for (final barcode in capture.barcodes) {
              if (barcode.format != BarcodeFormat.qrCode) continue;
              final token = parseProfileLink(
                Uri.tryParse(barcode.rawValue ?? ''),
              );
              if (token == null) continue;
              completed = true;
              Navigator.of(context).pop(token);
              return;
            }
            if (!invalid) setState(() => invalid = true);
          },
        ),
        if (invalid)
          const Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Point the camera at a Mitzone profile QR code.'),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
