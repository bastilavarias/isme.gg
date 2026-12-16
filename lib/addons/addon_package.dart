import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';

const addonRegistryUrl = 'https://raw.githubusercontent.com/bastilavarias/isme-addons-dist/main/beta/v11/registry.json';
const addonHostApi = 11;
const retiredMusicVersion = '0.0.9';
const addonPublicKey = 'MO+bXHqERoEW3buhi66PlBtKDchQxvjJr+ZnPdo6PBc=';
const maxAddonBytes = 2 * 1024 * 1024;
const maxRegistryBytes = 8192;
final _version = RegExp(r'^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$');
bool validAddonVersion(String value) => _version.hasMatch(value);
int compareAddonVersions(String a, String b) {
  if (!validAddonVersion(a) || !validAddonVersion(b)) throw const FormatException('Invalid version');
  final x = a.split('.').map(int.parse).toList(), y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {final c = x[i].compareTo(y[i]); if (c != 0) return c;}
  return 0;
}

class AddonPackage {
  final String version, url, sha256;
  final int size;
  const AddonPackage._(this.version, this.url, this.sha256, this.size);

  static Future<AddonPackage> verifyRegistry(String raw, {String publicKey = addonPublicKey}) async {
    if (utf8.encode(raw).length > maxRegistryBytes) throw const FormatException('Registry too large');
    final envelope = jsonDecode(raw);
    if (envelope is! Map || envelope['payload'] is! String || envelope['signature'] is! String) throw const FormatException('Invalid registry');
    final bytes = base64Decode(envelope['payload'] as String);
    final signature = base64Decode(envelope['signature'] as String);
    final key = SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519);
    if (signature.length != 64 || !await Ed25519().verify(bytes, signature: Signature(signature, publicKey: key))) {
      throw const FormatException('Untrusted add-on registry');
    }
    final m = jsonDecode(utf8.decode(bytes));
    if (m is! Map || m['schema'] != 1 || m['channel'] != 'beta' || m['id'] != 'gg.isme.music' || (m['minHostApi'] is! int || (m['minHostApi'] as int) < 1 || (m['minHostApi'] as int) > addonHostApi)) {
      throw const FormatException('Unsupported add-on');
    }
    final version = m['version'], url = m['url'], digest = m['sha256'], size = m['size'];
    if (version is! String || !validAddonVersion(version) ||
        url != 'https://github.com/bastilavarias/isme-addons-dist/releases/download/music-v$version/music-$version.zip' ||
        digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        size is! int || size <= 0 || size > maxAddonBytes) {
      throw const FormatException('Invalid add-on package');
    }
    return AddonPackage._(version, url as String, digest, size);
  }

  String open(Uint8List bytes) {
    if (bytes.length != size || hashes.sha256.convert(bytes).toString() != sha256) throw const FormatException('Package checksum mismatch');
    return readAddonHtml(bytes);
  }
}

// The beta format is intentionally limited to a single uncompressed index.html.
// Never extract files, follow archive paths, or decompress arbitrary payloads.
String readAddonHtml(Uint8List bytes) {
  if (bytes.length < 116 || bytes.length > maxAddonBytes) throw const FormatException('Invalid ZIP length');
  final b = ByteData.sublistView(bytes);
  int u16(int p) => b.getUint16(p, Endian.little);
  int u32(int p) => b.getUint32(p, Endian.little);
  Never invalid() => throw const FormatException('Unsupported ZIP layout');
  if (u32(0) != 0x04034b50 || u16(6) != 0 || u16(8) != 0 ||
      u16(26) != 10 || u16(28) != 0 || u32(18) != u32(22)) invalid();
  final length = u32(18), end = 40 + length;
  if (end + 56 + 22 != bytes.length || ascii.decode(bytes.sublist(30,40)) != 'index.html') invalid();
  if (u32(end) != 0x02014b50 || u16(end+8) != 0 || u16(end+10) != 0 ||
      u32(end+16) != u32(14) || u32(end+20) != length || u32(end+24) != length ||
      u16(end+28) != 10 || u16(end+30) != 0 || u16(end+32) != 0 ||
      u32(end+42) != 0 || ascii.decode(bytes.sublist(end+46,end+56)) != 'index.html') invalid();
  final e = end+56;
  if (u32(e) != 0x06054b50 || u16(e+4) != 0 || u16(e+6) != 0 ||
      u16(e+8) != 1 || u16(e+10) != 1 || u32(e+12) != 56 || u32(e+16) != end || u16(e+20) != 0) invalid();
  return utf8.decode(bytes.sublist(40,end));
}
