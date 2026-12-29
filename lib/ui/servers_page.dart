import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../library/folder_scanner.dart';
import '../network/cloud.dart';
import '../network/remote_folder.dart';
import '../network/remote_library.dart';
import '../network/servers.dart';
import '../network/web_connection.dart';
import '../security/secrets.dart';
import 'dialogs.dart';
import 'format.dart';

String remoteProblemText(AppLocalizations l10n, RemoteProblem problem) => switch (problem) {
  RemoteProblem.unreachable => l10n.serverUnreachable,
  RemoteProblem.refused => l10n.serverRefused,
  RemoteProblem.notFound => l10n.serverNotFound,
  RemoteProblem.untrusted => l10n.serverUntrusted,
  RemoteProblem.conflict || RemoteProblem.busy => l10n.serverBusy,
  RemoteProblem.storage => l10n.serverStorage,
  RemoteProblem.unexpected => l10n.serverUnexpected,
};

RemoteProblem _problemOf(Object error) => error is RemoteException ? error.problem : RemoteProblem.unexpected;

/// Shows a page of the server in the browser, and closes it where the system allows that. Replaced in tests.
final browserProvider = Provider<({Future<bool> Function(Uri page) open, Future<void> Function() close})>(
  (ref) => (
    open: launchUrl,
    close: () async {
      if (await supportsCloseForLaunchMode(LaunchMode.platformDefault)) await closeInAppWebView();
    },
  ),
);

/// The servers somebody has set up, and what is done with them.
final class ServersPage extends ConsumerWidget {
  const ServersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final servers = ref.watch(serversProvider).value ?? const <Server>[];
    void open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.servers)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final cloud = await showDialog<bool>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(l10n.serverAdd),
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(l10n.serverCloud),
                  onTap: () => Navigator.pop(context, true),
                ),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(l10n.serverOther),
                  subtitle: Text(l10n.serverOtherHint),
                  onTap: () => Navigator.pop(context, false),
                ),
              ],
            ),
          );
          if (cloud != null && context.mounted) open(ServerForm(cloud: cloud));
        },
        icon: const Icon(Icons.add),
        label: Text(l10n.serverAdd),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(l10n.serversExplanation)),
          for (final server in servers)
            ListTile(
              leading: Icon(server.isCloud ? Icons.cloud_outlined : Icons.dns_outlined),
              title: Text(server.name),
              subtitle: Text('${server.address}', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: l10n.serverEdit,
                onPressed: () => open(ServerForm(server: server)),
              ),
              onTap: () => open(RemotePage(server: server.id, title: server.name)),
            ),
          if (servers.isNotEmpty) ...[const _Shelves(), const Divider(), const _Sync()],
        ],
      ),
    );
  }
}

/// What is known about reading [shelf], or `null` for nothing.
String? _shelfStatus(AppLocalizations l10n, RemoteLibraryState state, RemoteShelf shelf, DateTime? checked) {
  if (state.reading == shelf) {
    return state.total == 0
        ? l10n.libraryLooking(state.done)
        : l10n.libraryReading((state.done + 1).clamp(1, state.total), state.total);
  }
  if (state.problems[shelf] case final problem?) return remoteProblemText(l10n, problem);
  return checked == null ? null : l10n.libraryChecked(checked);
}

/// The folders on servers that belong to the library.
final class _Shelves extends ConsumerWidget {
  const _Shelves();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shelves = ref.watch(remoteShelvesProvider).value ?? const {};
    if (shelves.isEmpty) return const SizedBox.shrink();
    final names = {for (final server in ref.watch(serversProvider).value ?? const <Server>[]) server.id: server.name};
    final state = ref.watch(remoteLibraryProvider);
    return Column(
      children: [
        const Divider(),
        ListTile(
          title: Text(l10n.libraryFolders, style: Theme.of(context).textTheme.titleMedium),
          trailing: IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.refresh,
            onPressed: state.reading == null ? ref.read(remoteLibraryProvider.notifier).refresh : null,
          ),
        ),
        for (final MapEntry(key: shelf, value: checked) in shelves.entries)
          ListTile(
            leading: const Icon(Icons.library_music_outlined),
            title: Text([names[shelf.server] ?? '', if (shelf.path.isNotEmpty) shelf.path].join(' · ')),
            subtitle: switch (_shelfStatus(l10n, state, shelf, checked)) {
              final status? => Text(status),
              _ => null,
            },
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RemotePage(
                  server: shelf.server,
                  title: shelf.path.isEmpty ? names[shelf.server] ?? '' : shelf.path.split('/').last,
                  path: shelf.path,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Whether a folder belongs to the library.
final class _InLibrary extends ConsumerWidget {
  const _InLibrary(this.folder);

  final RemoteShelf folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shelves = ref.watch(remoteShelvesProvider).value;
    if (shelves == null) return const SizedBox.shrink();
    final shelf = shelfOf(shelves.keys, folder.server, folder.path);
    final state = ref.watch(remoteLibraryProvider);
    final controller = ref.read(remoteLibraryProvider.notifier);
    final reading = shelf != null && state.reading == shelf;
    final above = shelf == null || shelf == folder
        ? null
        : shelf.path.isEmpty
        ? (ref.watch(serversProvider).value ?? const <Server>[])
              .where((server) => server.id == shelf.server)
              .firstOrNull
              ?.name
        : shelf.path.split('/').last;
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.library_music_outlined),
          title: Text(l10n.libraryInclude),
          subtitle: Text(
            above != null
                ? l10n.libraryPartOf(above)
                : (shelf == null ? null : _shelfStatus(l10n, state, shelf, shelves[shelf])) ?? l10n.libraryIncludeHint,
          ),
          value: shelf != null,
          onChanged: above != null
              ? null
              : (on) => on ? controller.include(folder).ignore() : controller.exclude(folder).ignore(),
        ),
        if (reading)
          LinearProgressIndicator(minHeight: 2, value: state.total == 0 ? null : state.done / state.total)
        else
          const Divider(height: 2),
      ],
    );
  }
}

final class _Sync extends ConsumerWidget {
  const _Sync();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final servers = ref.watch(serversProvider).value ?? const <Server>[];
    final setup = ref.watch(syncSetupProvider).value;
    final state = ref.watch(syncProvider);
    final controller = ref.read(syncProvider.notifier);
    final server = servers.where((server) => server.id == setup?.server).firstOrNull;
    Future<void> choose(bool on) async {
      if (!on) return controller.use(null);
      final chosen = servers.length == 1
          ? servers.single
          : await showDialog<Server>(
              context: context,
              builder: (context) => SimpleDialog(
                title: Text(l10n.syncWith),
                children: [
                  for (final server in servers)
                    SimpleDialogOption(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      onPressed: () => Navigator.pop(context, server),
                      child: Text(server.name),
                    ),
                ],
              ),
            );
      if (chosen != null) await controller.use(chosen);
    }

    final last = setup?.last;
    final status = state.running
        ? l10n.syncRunning
        : state.problem != null
        ? '${l10n.syncFailed} ${remoteProblemText(l10n, state.problem!)}'
        : last == null
        ? null
        : l10n.syncLast(last);
    return Column(
      children: [
        SwitchListTile(
          title: Text(server == null ? l10n.sync : l10n.syncOn(server.name)),
          subtitle: Text(l10n.syncHint),
          value: server != null,
          onChanged: state.running ? null : choose,
        ),
        if (server != null)
          ListTile(
            leading: const Icon(Icons.sync),
            title: Text(l10n.syncNow),
            subtitle: status == null ? null : Semantics(liveRegion: true, child: Text(status)),
            onTap: state.running ? null : controller.sync,
          ),
      ],
    );
  }
}

/// Sets up a server. It is only saved once it has answered.
final class ServerForm extends ConsumerStatefulWidget {
  const ServerForm({this.server, this._cloud = false, super.key});

  final Server? server;
  final bool _cloud;

  /// A Nextcloud or ownCloud, of which the address of the start page is enough.
  bool get cloud => server?.isCloud ?? _cloud;

  @override
  ConsumerState<ServerForm> createState() => _ServerFormState();
}

final class _ServerFormState extends ConsumerState<ServerForm> {
  final _form = GlobalKey<FormState>();
  late final _address = TextEditingController(text: widget.server?.address.toString());
  late final _name = TextEditingController(text: widget.server?.name);
  late final _user = TextEditingController(text: widget.server?.user);
  final _password = TextEditingController();
  bool _busy = false;
  String? _problem;

  /// Where the sign-in is going on in the browser.
  Uri? _page;

  /// Of the certificate that was confirmed.
  String? _fingerprint;

  @override
  void dispose() {
    for (final controller in [_address, _name, _user, _password]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<bool> _confirm(String title, String text) async {
    final l10n = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(text)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.connectAnyway)),
            ],
          ),
        ) ??
        false;
  }

  /// Tries again with the certificate of the server if that is unknown, but gets confirmed.
  Future<T> _trusting<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on RemoteException catch (error) {
      if (error.problem != RemoteProblem.untrusted || !mounted) rethrow;
      final l10n = AppLocalizations.of(context);
      final readable = error.detail.toUpperCase().replaceAllMapped(RegExp('.{4}(?!\$)'), (match) => '${match[0]} ');
      if (!await _confirm(l10n.serverUntrusted, l10n.serverUntrustedText(readable))) rethrow;
      _fingerprint = error.detail;
      return action();
    }
  }

  /// With [browser], the user signs in there instead of entering a password here.
  Future<void> _save({bool browser = false}) async {
    if (!_form.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);
    var address = parseServerAddress(_address.text)!;
    final old = widget.server;
    if (address.scheme == 'http' && old?.address != address && !await _confirm(l10n.serverOpen, l10n.serverOpenText)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final actions = ref.read(serverActionsProvider);
    // The stored password is for the place it was entered for, and for no other.
    final keepsPassword =
        old != null && _password.text.isEmpty && old.address.host == address.host && old.user == _user.text.trim();
    CloudAccount? account = (
      user: _user.text.trim(),
      password: keepsPassword ? await ref.read(secretsProvider).read(old.secretName) ?? '' : _password.text,
    );
    _fingerprint = old?.address.host == address.host ? old?.fingerprint : null;
    try {
      if (browser || widget.cloud && !isCloudAddress(address)) {
        final cloud = await _findCloud(address);
        if (cloud == null) return;
        try {
          if (browser) account = await _signIn(cloud);
          if (account == null) return;
          final files = await cloud.filesOf(account);
          // Somebody may have chosen a folder further down.
          if (!'$address/'.startsWith('$files/')) address = files;
        } finally {
          cloud.close();
        }
      }
      final (:user, :password) = account;
      Server server() => Server(
        id: old?.id ?? _id,
        name: _name.text.trim().isEmpty ? address.host : _name.text.trim(),
        address: address,
        user: user,
        fingerprint: _fingerprint,
      );
      await _trusting(() => actions.check(server(), password));
      await actions.save(server(), password);
      if (mounted) Navigator.pop(context);
    } on Exception catch (error) {
      if (mounted) setState(() => _problem = remoteProblemText(l10n, _problemOf(error)));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _page = null;
        });
      }
    }
  }

  late final _id = ServerActions.newId();

  /// Says so and returns `null` if there is none.
  Future<Cloud?> _findCloud(Uri address) async {
    final find = ref.read(findCloudProvider);
    try {
      return await _trusting(() => find(address, fingerprint: _fingerprint));
    } on RemoteException catch (error) {
      if (error.problem == RemoteProblem.unreachable || error.problem == RemoteProblem.untrusted) rethrow;
      if (mounted) setState(() => _problem = AppLocalizations.of(context).cloudNotFound);
      return null;
    }
  }

  /// `null` if it was given up, took too long, or is not possible.
  Future<CloudAccount?> _signIn(Cloud cloud) async {
    final browser = ref.read(browserProvider);
    final BrowserSignIn signIn;
    try {
      signIn = await cloud.signIn();
    } on RemoteException catch (error) {
      if (error.problem != RemoteProblem.unexpected) rethrow;
      if (mounted) setState(() => _problem = AppLocalizations.of(context).cloudNoBrowser);
      return null;
    }
    if (!mounted) return null;
    setState(() => _page = signIn.page);
    await browser.open(signIn.page);
    // Nextcloud waits for twenty minutes.
    for (var i = 0; i < 600; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || _page == null) return null;
      final account = await signIn.account();
      if (!mounted || _page == null) return null;
      if (account != null) {
        await browser.close();
        return account;
      }
    }
    return null;
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final server = widget.server!;
    if (!await confirmDeletion(context, title: l10n.deleteQuestion(server.name), text: l10n.serverDeleteText)) return;
    if ((await ref.read(syncSetupProvider.future))?.server == server.id) {
      await ref.read(syncProvider.notifier).use(null);
    }
    await ref.read(serverActionsProvider).delete(server);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cloud = widget.cloud;
    Widget field(TextEditingController controller, String label, {String? hint, bool isAddress = false, Key? key}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextFormField(
            key: key,
            controller: controller,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: isAddress ? TextInputType.url : TextInputType.text,
            obscureText: controller == _password,
            inputFormatters: [LengthLimitingTextInputFormatter(1000)],
            decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 4),
            validator: isAddress
                ? (text) => parseServerAddress(text!) == null ? l10n.serverAddressInvalid : null
                : null,
          ),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.server == null ? l10n.serverAdd : l10n.serverEdit),
        actions: [
          if (widget.server != null)
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: l10n.delete, onPressed: _busy ? null : _delete),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            field(
              _address,
              l10n.serverAddress,
              hint: cloud ? l10n.cloudAddressHint : l10n.serverAddressHint,
              isAddress: true,
            ),
            if (_page case final page?) ...[
              Semantics(liveRegion: true, child: Text(l10n.cloudWaiting)),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => ref.read(browserProvider).open(page),
                child: Text(l10n.cloudBrowserAgain),
              ),
              TextButton(onPressed: () => setState(() => _page = null), child: Text(l10n.cancel)),
              const SizedBox(height: 16),
            ] else if (cloud) ...[
              FilledButton.icon(
                onPressed: _busy ? null : () => _save(browser: true),
                icon: const Icon(Icons.open_in_browser),
                label: Text(l10n.cloudSignIn),
              ),
              const SizedBox(height: 8),
              Text(l10n.cloudSignInHint, style: Theme.of(context).textTheme.bodySmall),
              const Divider(height: 40),
              Text(l10n.cloudPasswordText),
              const SizedBox(height: 16),
            ],
            field(_user, l10n.serverUser, hint: cloud ? null : l10n.serverUserHint),
            field(
              _password,
              l10n.serverPassword,
              hint: widget.server == null ? l10n.serverPasswordHint : l10n.serverPasswordKept,
            ),
            field(_name, l10n.serverName),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(problem, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              ),
            if (_busy) const Padding(padding: EdgeInsets.only(bottom: 16), child: LinearProgressIndicator()),
            if (cloud)
              FilledButton.tonal(onPressed: _busy ? null : _save, child: Text(l10n.serverConnect))
            else
              FilledButton(onPressed: _busy ? null : _save, child: Text(l10n.serverConnect)),
          ],
        ),
      ),
    );
  }
}

/// A folder on a server.
final class RemotePage extends ConsumerStatefulWidget {
  const RemotePage({required this.server, required this.title, this.path = '', super.key});

  final String server;
  final String title;
  final String path;

  @override
  ConsumerState<RemotePage> createState() => _RemotePageState();
}

final class _RemotePageState extends ConsumerState<RemotePage> {
  /// How many of how many files are being copied to this device.
  ({int done, int total})? _download;

  Future<void> _get(List<RemoteEntry> files) async {
    final l10n = AppLocalizations.of(context);
    String message = l10n.downloaded(files.length);
    try {
      for (final (i, file) in files.indexed) {
        if (!mounted) return; // Leaving the page is the way to stop.
        setState(() => _download = (done: i, total: files.length));
        await ref.read(serverActionsProvider).download(widget.server, file);
      }
    } on RemoteException catch (error) {
      message = remoteProblemText(l10n, error.problem);
    } on Exception {
      message = l10n.downloadFailed;
    }
    if (!mounted) return;
    setState(() => _download = null);
    showMessage(context, message);
  }

  bool _collecting = false;

  Future<void> _playAll() async {
    final l10n = AppLocalizations.of(context);
    String? message;
    setState(() => _collecting = true);
    try {
      final found = await ref.read(serverActionsProvider).playFolder(widget.server, widget.path, goOn: () => mounted);
      if (!found) message = l10n.serverFolderEmpty;
    } on Exception catch (error) {
      message = remoteProblemText(l10n, _problemOf(error));
    }
    if (!mounted) return;
    setState(() => _collecting = false);
    if (message != null) showMessage(context, message);
  }

  Future<void> _play(List<RemoteEntry> files, int index) async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(serverActionsProvider).play(widget.server, files, index);
    } on Exception catch (error) {
      if (mounted) showMessage(context, remoteProblemText(l10n, _problemOf(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final place = (widget.server, widget.path);
    final list = ref.watch(remoteListProvider(place));
    final entries = list.value ?? const <RemoteEntry>[];
    final files = [...entries.where((entry) => !entry.isFolder)];
    void again() {
      // The connection itself may be what has failed.
      if (list.hasError) ref.invalidate(remoteFolderProvider(widget.server));
      ref.invalidate(remoteListProvider(place));
    }

    Widget message(String text) => Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    );
    final download = _download;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.play_arrow),
              tooltip: l10n.playFolder,
              onPressed: _collecting ? null : _playAll,
            ),
          if (files.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.download),
              tooltip: l10n.downloadAll,
              onPressed: download == null ? () => _get(files) : null,
            ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: l10n.refresh, onPressed: again),
        ],
      ),
      body: Column(
        children: [
          if (list.isLoading || _collecting) const LinearProgressIndicator(minHeight: 2),
          if (download != null)
            ListTile(
              leading: const Icon(Icons.downloading),
              title: Text(l10n.downloading(download.done + 1, download.total)),
              subtitle: LinearProgressIndicator(value: download.done / download.total),
            ),
          Expanded(
            child: ListView(
              children: [
                _InLibrary((server: widget.server, path: widget.path)),
                if (list.hasError && !list.isLoading) ...[
                  message(remoteProblemText(l10n, _problemOf(list.error!))),
                  Center(
                    child: OutlinedButton(onPressed: again, child: Text(l10n.tryAgain)),
                  ),
                ] else if (list.hasValue && entries.isEmpty)
                  message(l10n.serverFolderEmpty),
                for (final entry in entries)
                  if (entry.isFolder)
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(entry.name),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => RemotePage(server: widget.server, title: entry.name, path: entry.path),
                        ),
                      ),
                    )
                  else
                    ListTile(
                      leading: Icon(
                        mediaTypeOf(entry.name)!.startsWith('video/') ? Icons.movie_outlined : Icons.music_note,
                      ),
                      title: Text(entry.name),
                      subtitle: Text(formatBytes(entry.size)),
                      trailing: IconButton(
                        icon: const Icon(Icons.download),
                        tooltip: l10n.download,
                        onPressed: download == null ? () => _get([entry]) : null,
                      ),
                      onTap: () => _play(files, files.indexOf(entry)),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
