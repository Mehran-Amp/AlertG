import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/utils/format_utils.dart';

/// Resolved presentation model for a rich Android/iOS OS notification banner.
class NotificationBannerPresentation {
  final String cleanTitle;
  final String collapsedBody;
  final String expandedBody;
  final String summarySubText;
  final String tickerSymbol;
  final bool isUpward;
  final bool isDownward;
  final Color accentColor;
  final Uint8List avatarPngBytes;

  const NotificationBannerPresentation({
    required this.cleanTitle,
    required this.collapsedBody,
    required this.expandedBody,
    required this.summarySubText,
    required this.tickerSymbol,
    required this.isUpward,
    required this.isDownward,
    required this.accentColor,
    required this.avatarPngBytes,
  });
}

/// Pure-Dart, zero-latency notification formatter and circular symbol avatar generator.
/// Safe to execute in any isolate (UI, BackgroundService, FCM background, and unit tests)
/// with zero network calls and zero GPU/raster thread dependencies.
class NotificationBannerPresenter {
  NotificationBannerPresenter._();

  static const Color emeraldUp = Color(0xFF10B981);
  static const Color coralDown = Color(0xFFF43F5E);
  static const Color skyNeutral = Color(0xFF0284C7);

  static final Map<String, Uint8List> _avatarCache = <String, Uint8List>{};

  /// Formats raw alert `title` and `body` into a clean terminal-grade OS notification
  /// and generates an offline circular symbol avatar PNG for Android `largeIcon`.
  static NotificationBannerPresentation present({
    required String title,
    required String body,
    String lang = 'fa',
    bool? persianDigits,
  }) {
    final isFa = lang.trim().toLowerCase() == 'fa';
    final useFaDigits = persianDigits ?? isFa;

    final combined = '$title\n$body';
    final isUpward = _detectUpward(combined);
    final isDownward = !isUpward && _detectDownward(combined);

    final Color accentColor = isUpward
        ? emeraldUp
        : (isDownward ? coralDown : skyNeutral);

    final tickerSymbol = extractShortTicker(title, body);
    final exchangeOrMarket = _extractMarketLabel(title, body, isFa: isFa);
    final cleanTitle = _formatCleanTitle(
      title,
      isUpward: isUpward,
      isDownward: isDownward,
      useFaDigits: useFaDigits,
    );

    final (collapsedBody, expandedBody) = _formatBodies(
      body: body,
      exchangeOrMarket: exchangeOrMarket,
      isFa: isFa,
      useFaDigits: useFaDigits,
    );

    final summarySubText = exchangeOrMarket.isNotEmpty
        ? exchangeOrMarket
        : (isFa ? 'رادار هوشمند قیمت' : 'Alarmer Pro');

    final avatarPngBytes = generateCircularAvatarPng(
      ticker: tickerSymbol,
      isUpward: isUpward,
      isDownward: isDownward,
    );

    return NotificationBannerPresentation(
      cleanTitle: cleanTitle,
      collapsedBody: collapsedBody,
      expandedBody: expandedBody,
      summarySubText: summarySubText,
      tickerSymbol: tickerSymbol,
      isUpward: isUpward,
      isDownward: isDownward,
      accentColor: accentColor,
      avatarPngBytes: avatarPngBytes,
    );
  }

  static bool _detectUpward(String text) {
    return text.contains('🟢') ||
        text.contains('▲') ||
        text.contains('↗️') ||
        text.contains('صعود') ||
        text.contains('صف خرید') ||
        text.contains('بالاتر') ||
        text.contains('سقف') ||
        text.contains('Surged') ||
        text.contains('Above') ||
        text.contains('Bullish') ||
        text.contains('Buy Queue');
  }

  static bool _detectDownward(String text) {
    return text.contains('🔴') ||
        text.contains('▼') ||
        text.contains('↘️') ||
        text.contains('افت') ||
        text.contains('ریزش') ||
        text.contains('صف فروش') ||
        text.contains('پایین') ||
        text.contains('کف') ||
        text.contains('Dropped') ||
        text.contains('Below') ||
        text.contains('Bearish') ||
        text.contains('Sell Queue');
  }

  /// Extracts a 2..4 character badge ticker from the notification title/body.
  /// For ASCII symbols (e.g., `BTC/USDT`, `NVDA`, `XAUUSD`), returns `BTC`, `NVDA`, `XAU`.
  /// For Persian/Bourse symbols (e.g., `فولاد`, `طلای ۱۸ عیار`), returns `UP` / `DN` / `IR`
  /// indicator or known English code so the bitmap renderer draws crisp vector glyphs.
  static String extractShortTicker(String title, String body) {
    final cleaned = title
        .replaceAll(RegExp(r'^[\s🟢🔴🟡🔵⚡🔔🏛️📈📉↗️↘️▲▼]+'), '')
        .trim();

    // Check known Iranian asset keywords first
    if (cleaned.contains('طلا') || cleaned.contains('مثقال') || cleaned.contains('آبشده')) {
      return 'GOLD';
    }
    if (cleaned.contains('سکه') || cleaned.contains('نیم') || cleaned.contains('ربع')) {
      return 'COIN';
    }
    if (cleaned.contains('دلار')) return 'USD';
    if (cleaned.contains('یورو')) return 'EUR';
    if (cleaned.contains('تتر')) return 'USDT';
    if (cleaned.contains('درهم')) return 'AED';
    if (cleaned.contains('پوند')) return 'GBP';
    if (cleaned.contains('لیر')) return 'TRY';

    // Try extracting uppercase Latin symbol (e.g. BTC/USDT -> BTC, NVDA -> NVDA)
    final latinMatch = RegExp(r'\b([A-Z]{2,5})(?:/[A-Z0-9]+|\b)').firstMatch(cleaned.toUpperCase());
    if (latinMatch != null) {
      final candidate = latinMatch.group(1)!;
      if (candidate != 'USD' || !cleaned.contains('/')) {
        return candidate.length > 4 ? candidate.substring(0, 4) : candidate;
      }
    }

    // Bourse or Persian symbol -> use directional trend glyph marker
    if (_detectUpward('$title $body')) return '▲';
    if (_detectDownward('$title $body')) return '▼';
    return '⚡';
  }

  static String _extractMarketLabel(String title, String body, {required bool isFa}) {
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('🏛️') || line.startsWith('🏛')) {
        final extracted = line.replaceFirst(RegExp(r'^🏛️?\s*'), '').trim();
        if (extracted.isNotEmpty) {
          return _localizeExchangeName(extracted, isFa: isFa);
        }
      }
    }
    final combined = '$title $body';
    if (combined.contains('ریال') ||
        combined.contains('صف خرید') ||
        combined.contains('صف فروش') ||
        combined.toLowerCase().contains('tsetmc')) {
      return isFa ? 'بورس تهران' : 'Iran Bourse';
    }
    if (combined.contains('تومان') || combined.toLowerCase().contains('iran market')) {
      return isFa ? 'بازار ایران' : 'Iran Market';
    }
    return '';
  }

  static String _localizeExchangeName(String raw, {required bool isFa}) {
    final lower = raw.toLowerCase().trim();
    if (lower == 'tsetmc' || lower == 'iran bourse' || lower.contains('بورس')) {
      return isFa ? 'بورس تهران' : 'Iran Bourse';
    }
    if (lower == 'iran_market' || lower == 'iran market' || lower.contains('بازار ایران')) {
      return isFa ? 'بازار ایران' : 'Iran Market';
    }
    if (lower == 'global_stocks' || lower == 'global stocks' || lower == 'wallst') {
      return isFa ? 'سهام جهانی' : 'Global Stocks';
    }
    return raw;
  }

  static String _formatCleanTitle(
    String rawTitle, {
    required bool isUpward,
    required bool isDownward,
    required bool useFaDigits,
  }) {
    var s = rawTitle
        .replaceAll(RegExp(r'^[🟢🔴🟡🔵⚡🔔]+\s*'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) s = rawTitle.trim();

    // Ensure directional arrow is present at a single clean spot if not already there
    if (isUpward && !s.contains('▲') && !s.contains('↗')) {
      s = '▲ $s';
    } else if (isDownward && !s.contains('▼') && !s.contains('↘')) {
      s = '▼ $s';
    }

    return useFaDigits ? FormatUtils.localizeNumericDisplay(s, persianDigits: true) : s;
  }

  static (String, String) _formatBodies({
    required String body,
    required String exchangeOrMarket,
    required bool isFa,
    required bool useFaDigits,
  }) {
    final rawLines = body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final contentLines = <String>[];
    String? noteLine;

    for (final line in rawLines) {
      // Skip redundant exchange line since it is elevated to summarySubText
      if (line.startsWith('🏛️') || line.startsWith('🏛')) {
        continue;
      }
      if (line.startsWith('📝')) {
        final cleanedNote = line.replaceFirst(RegExp(r'^📝\s*'), '').trim();
        if (cleanedNote.isNotEmpty) {
          noteLine = isFa ? '📝 یادداشت: $cleanedNote' : '📝 Note: $cleanedNote';
        }
        continue;
      }
      final localizedLine = useFaDigits
          ? FormatUtils.localizeNumericDisplay(line, persianDigits: true)
          : line;
      contentLines.add(localizedLine);
    }

    String collapsed;
    if (contentLines.isNotEmpty) {
      collapsed = contentLines.first;
      if (noteLine != null) {
        collapsed = '$collapsed · $noteLine';
      } else if (exchangeOrMarket.isNotEmpty && !collapsed.contains(exchangeOrMarket)) {
        collapsed = '$collapsed · $exchangeOrMarket';
      }
    } else if (noteLine != null) {
      collapsed = noteLine;
    } else {
      collapsed = useFaDigits
          ? FormatUtils.localizeNumericDisplay(body.trim(), persianDigits: true)
          : body.trim();
    }

    final expandedParts = <String>[
      ...contentLines,
      if (noteLine != null) noteLine,
    ];
    final expanded = expandedParts.isNotEmpty ? expandedParts.join('\n') : collapsed;

    return (collapsed, expanded);
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart Offline Circular Avatar PNG Generator (< 0.5 ms, zero GPU/IO)
  // ---------------------------------------------------------------------------

  /// Generates a 64x64 RGBA PNG featuring an anti-aliased dark obsidian circle,
  /// a 3.5px directional status ring (emerald green, coral red, or sky blue),
  /// and crisp vector-pixel ticker glyphs in the center.
  static Uint8List generateCircularAvatarPng({
    required String ticker,
    required bool isUpward,
    required bool isDownward,
  }) {
    final normTicker = ticker.trim().toUpperCase();
    final cacheKey = '$normTicker|$isUpward|$isDownward';
    final cached = _avatarCache[cacheKey];
    if (cached != null) return cached;

    const int size = 64;
    final rgba = Uint8List(size * size * 4);

    // Resolve directional ring RGB & inner badge tint RGB
    final (int ringR, int ringG, int ringB) = isUpward
        ? (16, 185, 129) // #10B981 Emerald
        : (isDownward
            ? (244, 63, 94) // #F43F5E Coral Red
            : _brandColorForTicker(normTicker));

    final (int bgR, int bgG, int bgB) = (15, 23, 42); // #0F172A Deep Obsidian

    const double cx = (size - 1) / 2.0;
    const double cy = (size - 1) / 2.0;
    const double outerR = 30.5;
    const double innerR = 26.2;

    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final dx = x - cx;
        final dy = y - cy;
        final dist = _sqrt(dx * dx + dy * dy);
        final idx = (y * size + x) * 4;

        if (dist > outerR + 0.8) {
          // Transparent outside
          rgba[idx] = 0;
          rgba[idx + 1] = 0;
          rgba[idx + 2] = 0;
          rgba[idx + 3] = 0;
        } else if (dist >= innerR) {
          // Directional outer ring with smooth edge anti-aliasing
          final alphaFactor = ((outerR + 0.8 - dist).clamp(0.0, 1.0));
          rgba[idx] = ringR;
          rgba[idx + 1] = ringG;
          rgba[idx + 2] = ringB;
          rgba[idx + 3] = (alphaFactor * 255).round();
        } else {
          // Subtle radial gradient inside dark circle
          final t = (dist / innerR).clamp(0.0, 1.0);
          rgba[idx] = (bgR + (ringR - bgR) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 1] = (bgG + (ringG - bgG) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 2] = (bgB + (ringB - bgB) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 3] = 255;
        }
      }
    }

    // Draw crisp centered ticker or directional arrow in white/accent
    _drawCenteredLabel(
      rgba,
      size: size,
      label: normTicker,
      r: 248,
      g: 250,
      b: 252,
    );

    final png = _encodeUncompressedRgbaPng(size, size, rgba);
    if (_avatarCache.length < 64) {
      _avatarCache[cacheKey] = png;
    }
    return png;
  }

  static (int, int, int) _brandColorForTicker(String ticker) {
    switch (ticker) {
      case 'BTC':
        return (247, 147, 26); // Bitcoin Orange
      case 'ETH':
        return (98, 126, 234); // Ethereum Indigo
      case 'GOLD':
      case 'XAU':
      case 'COIN':
        return (245, 158, 11); // Gold Amber
      case 'USDT':
      case 'USD':
        return (16, 185, 129); // Dollar/Tether Emerald
      case 'SOL':
        return (153, 69, 255); // Solana Purple
      default:
        return (56, 189, 248); // Sky Blue
    }
  }

  static double _sqrt(double x) {
    if (x <= 0) return 0;
    double r = x;
    for (int i = 0; i < 6; i++) {
      r = 0.5 * (r + x / r);
    }
    return r;
  }

  static void _drawCenteredLabel(
    Uint8List rgba, {
    required int size,
    required String label,
    required int r,
    required int g,
    required int b,
  }) {
    final clean = label.length > 4 ? label.substring(0, 4) : label;
    final scale = clean.length <= 2 ? 3 : 2;
    const glyphW = 5;
    const glyphH = 7;
    final spacing = scale;
    final totalW = clean.length * glyphW * scale + (clean.length - 1) * spacing;
    final totalH = glyphH * scale;
    final startX = ((size - totalW) ~/ 2).clamp(0, size - 1);
    final startY = ((size - totalH) ~/ 2).clamp(0, size - 1);

    for (int ci = 0; ci < clean.length; ci++) {
      final pattern = _glyph5x7(clean[ci]);
      final gx = startX + ci * (glyphW * scale + spacing);
      for (int row = 0; row < glyphH; row++) {
        final rowBits = pattern[row];
        for (int col = 0; col < glyphW; col++) {
          if (((rowBits >> (4 - col)) & 1) == 1) {
            for (int dy = 0; dy < scale; dy++) {
              for (int dx = 0; dx < scale; dx++) {
                final px = gx + col * scale + dx;
                final py = startY + row * scale + dy;
                if (px >= 0 && px < size && py >= 0 && py < size) {
                  final idx = (py * size + px) * 4;
                  rgba[idx] = r;
                  rgba[idx + 1] = g;
                  rgba[idx + 2] = b;
                  rgba[idx + 3] = 255;
                }
              }
            }
          }
        }
      }
    }
  }

  static List<int> _glyph5x7(String ch) {
    switch (ch) {
      case 'A':
        return const [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11];
      case 'B':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E];
      case 'C':
        return const [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E];
      case 'D':
        return const [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C];
      case 'E':
        return const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F];
      case 'F':
        return const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10];
      case 'G':
        return const [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0E];
      case 'H':
        return const [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11];
      case 'I':
        return const [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E];
      case 'J':
        return const [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C];
      case 'K':
        return const [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11];
      case 'L':
        return const [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F];
      case 'M':
        return const [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11];
      case 'N':
        return const [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11];
      case 'O':
      case '0':
        return const [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E];
      case 'P':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10];
      case 'Q':
        return const [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D];
      case 'R':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11];
      case 'S':
        return const [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E];
      case 'T':
        return const [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04];
      case 'U':
        return const [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E];
      case 'V':
        return const [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04];
      case 'W':
        return const [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11];
      case 'X':
        return const [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11];
      case 'Y':
        return const [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04];
      case 'Z':
        return const [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F];
      case '▲':
        return const [0x04, 0x0E, 0x1F, 0x04, 0x04, 0x04, 0x04];
      case '▼':
        return const [0x04, 0x04, 0x04, 0x04, 0x1F, 0x0E, 0x04];
      default:
        return const [0x04, 0x0E, 0x15, 0x04, 0x15, 0x0E, 0x04];
    }
  }

  /// Encodes raw RGBA pixels into a valid standard PNG file using uncompressed
  /// zlib blocks (RFC 1950 / RFC 1951 + Adler32 + CRC32) with zero native/io dependencies.
  static Uint8List _encodeUncompressedRgbaPng(int width, int height, Uint8List rgba) {
    final rowSize = width * 4 + 1;
    final rawData = Uint8List(rowSize * height);
    for (int y = 0; y < height; y++) {
      final rowStart = y * rowSize;
      rawData[rowStart] = 0; // Filter type 0 (None)
      final srcStart = y * width * 4;
      rawData.setRange(rowStart + 1, rowStart + rowSize, rgba, srcStart);
    }

    // Wrap rawData in stored (BTYPE=00) deflate blocks inside a zlib stream
    final zlibBytes = BytesBuilder(copy: false);
    zlibBytes.add(const [0x78, 0x01]); // Zlib header (CM=8, CINFO=7, FCHECK=1)

    int offset = 0;
    final totalLen = rawData.length;
    while (offset < totalLen) {
      final chunkLen = (totalLen - offset) > 65535 ? 65535 : (totalLen - offset);
      final isLast = (offset + chunkLen) >= totalLen;
      zlibBytes.addByte(isLast ? 0x01 : 0x00);
      zlibBytes.addByte(chunkLen & 0xFF);
      zlibBytes.addByte((chunkLen >> 8) & 0xFF);
      final nlen = (~chunkLen) & 0xFFFF;
      zlibBytes.addByte(nlen & 0xFF);
      zlibBytes.addByte((nlen >> 8) & 0xFF);
      zlibBytes.add(Uint8List.sublistView(rawData, offset, offset + chunkLen));
      offset += chunkLen;
    }

    final adler = _adler32(rawData);
    zlibBytes.add(_u32be(adler));

    final idatPayload = zlibBytes.toBytes();

    final ihdr = Uint8List(13);
    final ihdrView = ByteData.view(ihdr.buffer);
    ihdrView.setUint32(0, width, Endian.big);
    ihdrView.setUint32(4, height, Endian.big);
    ihdr[8] = 8; // bit depth 8
    ihdr[9] = 6; // color type 6 (RGBA)
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;

    final out = BytesBuilder(copy: false);
    out.add(const [137, 80, 78, 71, 13, 10, 26, 10]); // PNG signature
    _writePngChunk(out, 'IHDR', ihdr);
    _writePngChunk(out, 'IDAT', idatPayload);
    _writePngChunk(out, 'IEND', Uint8List(0));
    return out.toBytes();
  }

  static void _writePngChunk(BytesBuilder out, String type, Uint8List data) {
    out.add(_u32be(data.length));
    final typeBytes = ascii.encode(type);
    out.add(typeBytes);
    out.add(data);
    final crcInput = Uint8List(typeBytes.length + data.length);
    crcInput.setRange(0, typeBytes.length, typeBytes);
    crcInput.setRange(typeBytes.length, crcInput.length, data);
    out.add(_u32be(_crc32(crcInput)));
  }

  static List<int> _u32be(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];

  static int _adler32(Uint8List data) {
    int a = 1;
    int b = 0;
    for (int i = 0; i < data.length; i++) {
      a = (a + data[i]) % 65521;
      b = (b + a) % 65521;
    }
    return ((b << 16) | a) & 0xFFFFFFFF;
  }

  static int _crc32(Uint8List data) {
    int crc = 0xFFFFFFFF;
    for (int i = 0; i < data.length; i++) {
      crc ^= data[i];
      for (int j = 0; j < 8; j++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (~crc) & 0xFFFFFFFF;
  }
}
