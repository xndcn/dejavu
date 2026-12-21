class ReleaseVersion implements Comparable<ReleaseVersion> {
  ReleaseVersion._(this.major, this.minor, this.patch);
  final int major, minor, patch;

  static ReleaseVersion? parse(String tag) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(tag);
    if (match == null) return null;
    final parts = match.groups([1, 2, 3]).map((s) => int.tryParse(s!)).toList();
    if (parts.contains(null)) return null;
    return ReleaseVersion._(parts[0]!, parts[1]!, parts[2]!);
  }

  @override
  int compareTo(ReleaseVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

const _releases = 'https://github.com/xndcn/dejavu/releases';

class ReleaseAsset {
  const ReleaseAsset._(this.name, this.size, this.digest, this.url);
  final String name;
  final int size;
  final String? digest;
  final Uri url;

  static final _hash = RegExp(r'^sha256:([a-fA-F0-9]{64})$');
  static final _safeName = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,199}$');
  static final _abis = RegExp(
    r'(?:^|[^a-z0-9])(arm64-v8a|armeabi-v7a|armeabi|x86_64|x86|riscv64|mips64|mips)(?=$|[^a-z0-9])',
  );
  String? get abi => _abis.firstMatch(name.toLowerCase())?[1];

  static ReleaseAsset? parse(Map<String, dynamic> data, String tag) {
    final name = data['name'];
    final size = data['size'];
    if (name is! String ||
        !_safeName.hasMatch(name) ||
        (name != 'SHA256SUMS' && !name.endsWith('.apk')) ||
        size is! int ||
        size <= 0) {
      return null;
    }
    // Derive the only allowed GitHub location, including when reading disk cache.
    final url = Uri.parse('$_releases/download/$tag/$name');
    final digest = _hash.firstMatch(data['digest']?.toString() ?? '')?[1];
    return ReleaseAsset._(name, size, digest?.toLowerCase(), url);
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'size': size,
    if (digest != null) 'digest': 'sha256:$digest',
  };
}

class AppRelease {
  AppRelease._(this.tag, this.version, this.notes, this.published, this.assets);
  final String tag, notes;
  final ReleaseVersion version;
  final DateTime? published;
  final List<ReleaseAsset> assets;
  String get label => 'v$version';
  Uri get htmlUrl => Uri.parse('$_releases/tag/$tag');

  static AppRelease? parse(Map<String, dynamic> data) {
    final tag = data['tag_name'];
    if (data['prerelease'] == true || data['draft'] == true || tag is! String) {
      return null;
    }
    final version = ReleaseVersion.parse(tag);
    if (version == null) return null;
    final assets = (data['assets'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map((a) => ReleaseAsset.parse(a, tag))
        .nonNulls
        .toList();
    return AppRelease._(
      tag,
      version,
      data['body'] as String? ?? '',
      DateTime.tryParse(data['published_at'] as String? ?? ''),
      assets,
    );
  }

  Map<String, Object?> toJson() => {
    'tag_name': tag,
    'body': notes,
    'published_at': published?.toIso8601String(),
    'assets': assets,
  };

  ReleaseAsset? apkFor(List<String> abis) {
    final apks = assets.where((a) => a.name.endsWith('.apk'));
    for (final abi in abis) {
      final match = apks.where((a) => a.abi == abi).firstOrNull;
      if (match != null) return match;
    }
    return apks.where((a) => a.abi == null).firstOrNull;
  }
}

String? checksumFor(String sums, String filename) {
  final line = RegExp(r'^([a-fA-F0-9]{64})[ \t]+\*?(.+)$');
  final matches = sums
      .split(RegExp(r'\r?\n'))
      .map(line.firstMatch)
      .nonNulls
      .where((m) => m[2] == filename);
  return matches.length == 1 ? matches.single[1]!.toLowerCase() : null;
}
