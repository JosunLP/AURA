import 'dart:typed_data';

/// [path] is relative to the folder of the server, with `/` between its parts. [modified] is in milliseconds since the
/// epoch, or 0 if the server does not say.
typedef RemoteEntry = ({String name, String path, bool isFolder, int size, int modified});

/// A folder on a server the user has set up. Whatever a server sends is untrusted.
abstract interface class RemoteFolder {
  /// What is in the folder [path]; an empty one means the top.
  Future<List<RemoteEntry>> list(String path);

  /// All audio and video files anywhere in the folder [path], as far as the server has a list of them, and the folders
  /// it may not know well enough, which are to be looked at one by one. `null` if it cannot tell.
  Future<({List<RemoteEntry> files, List<String> unsure})?> find(String path);

  /// The bytes from [start] to [end].
  Stream<List<int>> read(String path, int start, int end);

  /// A small file as a whole, and what tells its state. `null` if there is none.
  Future<({Uint8List content, String version})?> load(String path);

  /// Replaces a small file, unless it is no longer in the state [version], with `null` for none.
  Future<void> store(String path, Uint8List content, {required String? version});

  Future<void> close();
}

/// A server that is [busy] is overloaded, in maintenance or has the file locked, and may do the same later.
/// With [storage] it is this device that cannot keep what it needs to.
enum RemoteProblem { unreachable, busy, storage, refused, notFound, untrusted, conflict, unexpected }

final class RemoteException implements Exception {
  const RemoteException(this.problem, [this.detail = '']);

  final RemoteProblem problem;

  /// For [RemoteProblem.untrusted] the fingerprint of the certificate.
  final String detail;

  @override
  String toString() => 'RemoteException: ${problem.name} $detail';
}

/// Small files are for AURA itself; anything longer is not one of them.
const maxSmallFile = 20 * 1024 * 1024;

/// Whether a server may call a file like this. Anything else could lead out of the folder.
bool isPlainName(String name) => name.isNotEmpty && name != '.' && name != '..' && !name.contains(RegExp(r'[/\\\x00]'));
