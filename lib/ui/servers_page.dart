import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/folder_scanner.dart';
import '../network/remote_folder.dart';
import '../network/servers.dart';
import '../security/secrets.dart';
import 'dialogs.dart';
import 'format.dart';
import 'mini_player.dart';

String remoteProblemText(AppLocalizations l10n, RemoteProblem problem) => switch (problem) {
  RemoteProblem.unreachable => l10n.serverUnreachable,
  RemoteProblem.refused => l10n.serverRefused,
  RemoteProblem.notFound => l10n.serverNotFound,
  RemoteProblem.untrusted => l10n.serverUntrusted,
  RemoteProblem.conflict || RemoteProblem.unexpected => l10n.serverUnexpected,
};

RemoteProblem _problemOf(Object error) => error is RemoteException ? error.problem : RemoteProblem.unexpected;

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
        onPressed: () => open(const ServerForm()),
        icon: const Icon(Icons.add),
        label: Text(l10n.serverAdd),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(l10n.serversExplanation)),
          for (final server in servers)
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(server.name),
              subtitle: Text('${server.address}', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: l10n.serverEdit,
                onPressed: () => open(ServerForm(server: server)),
              ),
              onTap: () => open(RemotePage(server: server.id, title: server.name)),
            ),
          if (servers.isNotEmpty) ...[const Divider(), const _Sync()],
        ],
      ),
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
  const ServerForm({this.server, super.key});

  final Server? server;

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

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);
    final address = parseServerAddress(_address.text)!;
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
    final password = keepsPassword ? await ref.read(secretsProvider).read(old.secretName) ?? '' : _password.text;
    Server server(String? fingerprint) => Server(
      id: old?.id ?? ServerActions.newId(),
      name: _name.text.trim().isEmpty ? address.host : _name.text.trim(),
      address: address,
      user: _user.text.trim(),
      fingerprint: fingerprint,
    );
    var candidate = server(old?.address.host == address.host ? old?.fingerprint : null);
    try {
      try {
        await actions.check(candidate, password);
      } on RemoteException catch (error) {
        if (error.problem != RemoteProblem.untrusted || !mounted) rethrow;
        final readable = error.detail.toUpperCase().replaceAllMapped(RegExp('.{4}(?!\$)'), (match) => '${match[0]} ');
        if (!await _confirm(l10n.serverUntrusted, l10n.serverUntrustedText(readable))) rethrow;
        candidate = server(error.detail);
        await actions.check(candidate, password);
      }
      await actions.save(candidate, password);
      if (mounted) Navigator.pop(context);
    } on Exception catch (error) {
      if (mounted) setState(() => _problem = remoteProblemText(l10n, _problemOf(error)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
            field(_address, l10n.serverAddress, hint: l10n.serverAddressHint, isAddress: true),
            field(_user, l10n.serverUser, hint: l10n.serverUserHint),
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
          if (files.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.download),
              tooltip: l10n.downloadAll,
              onPressed: download == null ? () => _get(files) : null,
            ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: l10n.refresh, onPressed: again),
        ],
      ),
      bottomNavigationBar: const SafeArea(child: MiniPlayer()),
      body: Column(
        children: [
          if (list.isLoading) const LinearProgressIndicator(minHeight: 2),
          if (download != null)
            ListTile(
              leading: const Icon(Icons.downloading),
              title: Text(l10n.downloading(download.done + 1, download.total)),
              subtitle: LinearProgressIndicator(value: download.done / download.total),
            ),
          Expanded(
            child: ListView(
              children: [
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
