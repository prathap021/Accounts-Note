import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Draws the text and icons of a PDF report.
///
/// Text the app's own font (Figtree) covers, the rupee sign included, is
/// written as real text: small, sharp and searchable. Everything else (Hindi,
/// Tamil, Arabic, emoji) and the category icons are drawn by Flutter with the
/// phone's fonts, exactly as the app shows them, and placed as a picture. The
/// PDF library cannot join up those scripts itself, and it has no emoji.
class ReportInk {
  ReportInk._(this.theme, this._glyphs);

  /// Reads the fonts from the app bundle.
  static Future<ReportInk> load({AssetBundle? bundle}) async {
    Future<ByteData> font(String weight) async {
      final data = await (bundle ?? rootBundle).load(
        'assets/fonts/figtree/Figtree-$weight.ttf',
      );
      // The PDF library reads from the start of the buffer, so the font has
      // to own its buffer rather than be a window into a larger one.
      return ByteData.sublistView(
        Uint8List.fromList(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
      );
    }

    final regular = await font('Regular');
    final bold = await font('Bold');
    return ReportInk._(
      pw.ThemeData.withFont(base: pw.Font.ttf(regular), bold: pw.Font.ttf(bold)),
      TtfParser(regular).charToGlyphIndexMap.keys.toSet(),
    );
  }

  /// Pixels per PDF point for pictures: about 290 dpi, sharp in print.
  static const _scale = 4.0;

  /// The longest text a cell shows. A table row cannot be taller than a page.
  static const maxLength = 400;

  /// Sets the app's font for the whole document.
  final pw.ThemeData theme;

  final Set<int> _glyphs;
  final _pictures = <(String, double, int, double), _Picture>{};

  /// Whether the app's font has every character of [text].
  bool canWrite(String text) => text.runes.every(_glyphs.contains);

  /// [text] on one paragraph, wrapped to [maxWidth] points.
  Future<pw.Widget> text(
    String text, {
    required double fontSize,
    required double maxWidth,
    PdfColor color = PdfColors.black,
  }) async {
    final line = _tidy(text);
    if (line.isEmpty) return pw.SizedBox();
    if (canWrite(line)) {
      return pw.Text(line, style: pw.TextStyle(fontSize: fontSize, color: color));
    }
    return _picture(
      line,
      TextStyle(fontFamily: 'Figtree', fontSize: fontSize),
      Color(color.toInt()),
      maxWidth,
    );
  }

  /// [icon] at [size] points in [color].
  Future<pw.Widget> icon(
    IconData icon, {
    required double size,
    required Color color,
  }) => _picture(
    String.fromCharCode(icon.codePoint),
    TextStyle(
      fontFamily: icon.fontFamily,
      package: icon.fontPackage,
      fontSize: size,
      height: 1,
    ),
    color,
    double.infinity,
  );

  static String _tidy(String text) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final characters = line.characters;
    return characters.length <= maxLength
        ? line
        : '${characters.take(maxLength - 1)}…';
  }

  Future<pw.Widget> _picture(
    String text,
    TextStyle style,
    Color color,
    double maxWidth,
  ) async {
    final key = (text, style.fontSize!, color.toARGB32(), maxWidth);
    final drawn = _pictures[key] ??= await _draw(text, style, color, maxWidth);
    return pw.Image(drawn.image, width: drawn.width, height: drawn.height);
  }

  static Future<_Picture> _draw(
    String text,
    TextStyle style,
    Color color,
    double maxWidth,
  ) async {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(color: color)),
      textDirection: Bidi.detectRtlDirectionality(text)
          ? ui.TextDirection.rtl
          : ui.TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    final width = (painter.width * _scale).ceil().clamp(1, 1 << 14);
    final height = (painter.height * _scale).ceil().clamp(1, 1 << 14);

    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder)..scale(_scale), Offset.zero);
    painter.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final pixels = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    return _Picture(
      pw.RawImage(
        bytes: pixels!.buffer.asUint8List(),
        width: width,
        height: height,
      ),
      width / _scale,
      height / _scale,
    );
  }
}

class _Picture {
  const _Picture(this.image, this.width, this.height);

  final pw.ImageProvider image;
  final double width;
  final double height;
}
