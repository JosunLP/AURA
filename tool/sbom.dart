import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:yaml/yaml.dart';

/// Lists everything the app is made of, as CycloneDX: `dart run tool/sbom.dart <android|ios> <output> [gradle output]`
///
/// The last one is what `gradlew app:dependencies --configuration releaseRuntimeClasspath` prints.
void main(List<String> arguments) {
  final [platform, output, ...rest] = arguments;
  final app = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
  final flutter = _run('flutter', ['--version', '--machine']) as Map<String, Object?>;
  final deps = _run('flutter', ['pub', 'deps', '--json']) as Map<String, Object?>;
  final packages = {
    for (final package in (deps['packages']! as List<Object?>).cast<Map<String, Object?>>())
      package['name']! as String: package,
  };
  final locked = (loadYaml(File('pubspec.lock').readAsStringSync()) as YamlMap)['packages'] as YamlMap;

  // What only tests or tools need is not part of the app.
  final used = <String>{};
  void use(String name) {
    if (!used.add(name)) return;
    ((packages[name]?['directDependencies'] ?? packages[name]?['dependencies'] ?? const <Object?>[]) as List<Object?>)
        .cast<String>()
        .forEach(use);
  }

  (app['dependencies'] as YamlMap).keys.cast<String>().forEach(use);

  final components = <Map<String, Object?>>[
    {
      'type': 'framework',
      'name': 'flutter',
      'version': flutter['frameworkVersion'],
      'purl': 'pkg:github/flutter/flutter@${flutter['frameworkVersion']}',
    },
    for (final name in used.toList()..sort())
      if (locked[name] case {'source': 'hosted', 'version': final String version, 'description': final YamlMap from})
        {
          'type': 'library',
          'name': name,
          'version': version,
          'purl': 'pkg:pub/$name@$version',
          'hashes': [
            {'alg': 'SHA-256', 'content': from['sha256']},
          ],
        },
    for (final library in (jsonDecode(
      File('assets/licenses/libraries.json').readAsStringSync(),
    ) as List<Object?>).cast<Map<String, Object?>>())
      if ((library['platforms']! as List<Object?>).contains(platform))
        {
          'type': 'library',
          'name': library['name'],
          'version': library['version'],
          'purl': 'pkg:generic/${library['name']}@${library['version']}',
          'licenses': [
            {
              'license': {'id': library['license']},
            },
          ],
          'externalReferences': [
            {'type': 'website', 'url': library['url']},
            if (library['source'] case final source?) {'type': 'source-distribution', 'url': source},
          ],
        },
    if (rest case [final gradle]) ..._gradle(File(gradle).readAsStringSync()),
  ];

  final content = {
    'component': {
      'type': 'application',
      'name': 'AURA',
      'version': (app['version'] as String).split('+').first,
      'licenses': [
        {
          'license': {'id': 'MIT'},
        },
      ],
    },
    'properties': [
      {'name': 'platform', 'value': platform},
    ],
  };
  final digest = sha256.convert(utf8.encode(jsonEncode([content, components]))).toString();
  File(output).writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert({
      'bomFormat': 'CycloneDX',
      'specVersion': '1.6',
      // The same content always gives the same file.
      'serialNumber':
          'urn:uuid:${digest.substring(0, 8)}-${digest.substring(8, 12)}-5${digest.substring(13, 16)}'
          '-8${digest.substring(17, 20)}-${digest.substring(20, 32)}',
      'version': 1,
      'metadata': content,
      'components': components,
    }),
  );
  stdout.writeln('${components.length} components');
}

/// Lines look like `|    +--- androidx.media:media:1.6.0 -> 1.7.0 (*)`.
Iterable<Map<String, Object?>> _gradle(String output) {
  final line = RegExp(r'--- ([\w.\-]+):([\w.\-]+)(?::([\w.\-]+))?(?: -> ([\w.\-]+))?(?: \([*c]\))?$', multiLine: true);
  final found = {
    for (final match in line.allMatches(output))
      if (match[4] ?? match[3] case final version?) (match[1]!, match[2]!, version),
  };
  if (found.isEmpty) throw const FormatException('Gradle lists nothing');
  return [
    for (final (group, name, version) in found)
      {'type': 'library', 'group': group, 'name': name, 'version': version, 'purl': 'pkg:maven/$group/$name@$version'},
  ];
}

Object? _run(String command, List<String> arguments) {
  final result = Process.runSync(command, arguments);
  if (result.exitCode != 0) throw ProcessException(command, arguments, '${result.stderr}', result.exitCode);
  final text = result.stdout as String;
  return jsonDecode(text.substring(text.indexOf('{'), text.lastIndexOf('}') + 1));
}
