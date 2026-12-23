import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

final class PasswordDigest {
  const PasswordDigest({required this.hash, required this.salt});

  final String hash;
  final String salt;
}

/// PBKDF2-HMAC-SHA-256 implementation for the offline account vault.
final class PasswordHasher {
  const PasswordHasher({this.iterations = 210000, this.keyLength = 32});

  final int iterations;
  final int keyLength;

  PasswordDigest hash(String password) {
    final saltBytes = Uint8List.fromList(
      List<int>.generate(16, (_) => Random.secure().nextInt(256)),
    );
    final derived = _derive(utf8.encode(password), saltBytes);
    return PasswordDigest(
      hash: base64UrlEncode(derived),
      salt: base64UrlEncode(saltBytes),
    );
  }

  bool verify(String password, String encodedSalt, String expectedHash) {
    try {
      final actual = _derive(
        utf8.encode(password),
        base64Url.decode(encodedSalt),
      );
      final expected = base64Url.decode(expectedHash);
      if (actual.length != expected.length) return false;
      var difference = 0;
      for (var index = 0; index < actual.length; index++) {
        difference |= actual[index] ^ expected[index];
      }
      return difference == 0;
    } on FormatException {
      return false;
    }
  }

  /// PBKDF2 with HMAC-SHA-256 (RFC 8018). The HMAC key pads are hashed
  /// once and reused for every round, and each round works on fixed
  /// buffers: the same result as a plain HMAC loop, at about twice the speed.
  Uint8List _derive(List<int> password, List<int> salt) {
    var key = password;
    if (key.length > 64) key = sha256.convert(key).bytes;
    final inner = Uint32List.fromList(_sha256Init);
    final outer = Uint32List.fromList(_sha256Init);
    final pad = Uint8List(64);
    for (var i = 0; i < 64; i++) {
      pad[i] = (i < key.length ? key[i] : 0) ^ 0x36;
    }
    _compress(inner, _words(pad));
    for (var i = 0; i < 64; i++) {
      pad[i] ^= 0x36 ^ 0x5c;
    }
    _compress(outer, _words(pad));

    final blockCount = (keyLength / 32).ceil();
    final output = BytesBuilder(copy: false);
    final state = Uint32List(8);
    // One 64-byte block holding a 32-byte digest plus SHA-256 padding for
    // a total message length of 64 + 32 bytes.
    final block = Uint32List(16)
      ..[8] = 0x80000000
      ..[15] = (64 + 32) * 8;
    for (var index = 1; index <= blockCount; index++) {
      final first = Hmac(sha256, password).convert([
        ...salt,
        (index >> 24) & 0xff,
        (index >> 16) & 0xff,
        (index >> 8) & 0xff,
        index & 0xff,
      ]).bytes;
      final u = _words(Uint8List.fromList(first), count: 8);
      final result = Uint32List.fromList(u);
      for (var round = 1; round < iterations; round++) {
        for (var i = 0; i < 8; i++) {
          block[i] = u[i];
        }
        state.setAll(0, inner);
        _compress(state, block);
        for (var i = 0; i < 8; i++) {
          block[i] = state[i];
        }
        state.setAll(0, outer);
        _compress(state, block);
        for (var i = 0; i < 8; i++) {
          u[i] = state[i];
          result[i] ^= state[i];
        }
      }
      final bytes = ByteData(32);
      for (var i = 0; i < 8; i++) {
        bytes.setUint32(i * 4, result[i]);
      }
      output.add(bytes.buffer.asUint8List());
    }
    return Uint8List.fromList(output.takeBytes().take(keyLength).toList());
  }
}

Uint32List _words(Uint8List bytes, {int count = 16}) {
  final data = ByteData.sublistView(bytes);
  return Uint32List.fromList([
    for (var i = 0; i < count; i++) data.getUint32(i * 4),
  ]);
}

const _sha256Init = [
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, //
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
];

const _k = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, //
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

final _schedule = Uint32List(64);

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;

/// One SHA-256 compression of [block] (16 big-endian words) into [state].
void _compress(Uint32List state, Uint32List block) {
  final w = _schedule;
  for (var i = 0; i < 16; i++) {
    w[i] = block[i];
  }
  for (var i = 16; i < 64; i++) {
    final a = w[i - 15], b = w[i - 2];
    final s0 = _rotr(a, 7) ^ _rotr(a, 18) ^ (a >> 3);
    final s1 = _rotr(b, 17) ^ _rotr(b, 19) ^ (b >> 10);
    w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
  }
  var a = state[0], b = state[1], c = state[2], d = state[3];
  var e = state[4], f = state[5], g = state[6], h = state[7];
  for (var i = 0; i < 64; i++) {
    final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
    final ch = (e & f) ^ (~e & 0xffffffff & g);
    final t1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
    final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
    final maj = (a & b) ^ (a & c) ^ (b & c);
    final t2 = (s0 + maj) & 0xffffffff;
    h = g;
    g = f;
    f = e;
    e = (d + t1) & 0xffffffff;
    d = c;
    c = b;
    b = a;
    a = (t1 + t2) & 0xffffffff;
  }
  state[0] = (state[0] + a) & 0xffffffff;
  state[1] = (state[1] + b) & 0xffffffff;
  state[2] = (state[2] + c) & 0xffffffff;
  state[3] = (state[3] + d) & 0xffffffff;
  state[4] = (state[4] + e) & 0xffffffff;
  state[5] = (state[5] + f) & 0xffffffff;
  state[6] = (state[6] + g) & 0xffffffff;
  state[7] = (state[7] + h) & 0xffffffff;
}
