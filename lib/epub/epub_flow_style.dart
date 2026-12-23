part of '../engine.dart';

class _FlowStyle {
  const _FlowStyle({
    this.inline = _unmarked,
    this.alignment,
    this.indent,
    this.whitespace = 'normal',
    this.display,
  });
  final _Style inline;
  final String? alignment, display;
  final double? indent;
  final String whitespace;

  _FlowStyle apply(String tag, Map<String, String> p, {String? ruby}) {
    final weight = p['font-weight'];
    final italic = p['font-style'];
    final decoration = p['text-decoration'];
    final vertical = p['vertical-align'];
    final rawAlign = p['text-align'];
    final rawWhite = p['white-space'];
    return _FlowStyle(
      inline: (
        bold: weight == 'normal'
            ? false
            : inline.bold ||
                  weight == 'bold' ||
                  (int.tryParse(weight ?? '') ?? 0) >= 600 ||
                  tag == 'strong' ||
                  tag == 'b',
        italic: italic == 'normal'
            ? false
            : inline.italic ||
                  italic == 'italic' ||
                  italic == 'oblique' ||
                  tag == 'em' ||
                  tag == 'i',
        underline:
            inline.underline ||
            tag == 'u' ||
            (decoration?.split(_spaces).contains('underline') ?? false),
        code:
            inline.code ||
            tag == 'code' ||
            tag == 'kbd' ||
            tag == 'samp' ||
            tag == 'pre',
        subscript: inline.subscript || tag == 'sub' || vertical == 'sub',
        superscript: inline.superscript || tag == 'sup' || vertical == 'super',
        ruby: ruby ?? inline.ruby,
      ),
      alignment:
          const {
            'left',
            'right',
            'start',
            'end',
            'center',
            'justify',
          }.contains(rawAlign)
          ? rawAlign
          : alignment,
      indent: _indent(p['text-indent']) ?? indent,
      whitespace: _flowWhite.contains(rawWhite)
          ? rawWhite!
          : (tag == 'pre' ? 'pre' : whitespace),
      // The layout role of a parent is not inherited.
      display: p['display'],
    );
  }

  static double? _indent(String? raw) {
    if (raw == null) return null;
    final match = RegExp(
      r'^([+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))(em|rem|px|pt|%)?$',
    ).firstMatch(raw);
    if (match == null) return null;
    final number = double.parse(match[1]!);
    return switch (match[2]) {
      'em' || 'rem' => number.clamp(-8.0, 8.0),
      'px' => (number / 16).clamp(-8.0, 8.0),
      'pt' => (number / 12).clamp(-8.0, 8.0),
      _ => number == 0 ? 0.0 : null,
    };
  }
}

Map<String, String> _declarations(String source) {
  final p = <String, String>{};
  for (final fragment in source.split(';')) {
    final split = fragment.indexOf(':');
    if (split <= 0) continue;
    final key = fragment.substring(0, split).trim().toLowerCase();
    if (!const {
      'display',
      'text-align',
      'text-indent',
      'white-space',
      'font-style',
      'font-weight',
      'text-decoration',
      'vertical-align',
      'visibility',
    }.contains(key))
      continue;
    final val = fragment
        .substring(split + 1)
        .toLowerCase()
        .replaceFirst(RegExp(r'\s*!important$'), '')
        .trim();
    if (val.length < 80) p[key] = val;
  }
  return p;
}

/// Skip grouped @rules rather than applying print/conditional CSS globally.
Iterable<(String, String)> _topLevelRules(String source) sync* {
  var start = 0, value = 0, depth = 0, quote = 0;
  var escaped = false;
  for (var i = 0; i < source.length; i++) {
    final c = source.codeUnitAt(i);
    if (escaped) {
      escaped = false;
      continue;
    }
    if (c == 92) {
      escaped = true;
      continue;
    }
    if (quote != 0) {
      if (c == quote) quote = 0;
      continue;
    }
    if (c == 34 || c == 39) {
      quote = c;
      continue;
    }
    if (c == 59 && depth == 0) {
      start = i + 1;
      continue;
    }
    if (c == 123) {
      if (depth++ == 0) value = i + 1;
    } else if (c == 125 && depth > 0) {
      if (--depth == 0) {
        final selector = source.substring(start, value - 1).trim();
        if (selector.isNotEmpty && !selector.startsWith('@')) {
          yield (selector, source.substring(value, i));
        }
        start = i + 1;
      }
    }
  }
}

Map<html.Element, Map<String, String>> _documentStyles(
  _EpubDocument source,
  String path,
  html.Document doc,
  int nodeCount,
) {
  final applied = <html.Element, Map<String, String>>{};
  final rank = <html.Element, Map<String, int>>{};
  const maxRules = 400;
  var ruleOrder = 0;
  var scanBudget = 5 * 1000 * 1000;
  void apply(String text) {
    if (text.length > 256 * 1024 ||
        ruleOrder >= maxRules ||
        scanBudget < nodeCount)
      return;
    final raw = text.replaceAll(RegExp(r'/\*[^]*?\*/'), '');
    for (final rule in _topLevelRules(raw)) {
      if (++ruleOrder >= maxRules) break;
      final css = _declarations(rule.$2);
      if (css.isEmpty) continue;
      for (final selector in rule.$1.split(',')) {
        final small = selector.trim();
        // Keep the supported selector set bounded: no pseudos, animation,
        // @import, selector functions, or external resource fetching.
        if (small.isEmpty ||
            small.length > 150 ||
            RegExp(r'[@():]').hasMatch(small))
          continue;
        final score =
            RegExp('#').allMatches(small).length * 10000000 +
            RegExp(r'[.\[]').allMatches(small).length * 100000 +
            RegExp(r'(^|[ >+~])\w').allMatches(small).length * 1000 +
            ruleOrder;
        if (scanBudget < nodeCount) return;
        scanBudget -= nodeCount;
        try {
          for (final element in doc.querySelectorAll(small)) {
            final priorities = rank[element] ??= {};
            final target = applied[element] ??= {};
            for (final entry in css.entries) {
              if ((priorities[entry.key] ?? -1) <= score) {
                priorities[entry.key] = score;
                target[entry.key] = entry.value;
              }
            }
          }
        } on FormatException {
          // A malformed publisher selector must not hide page text.
        }
      }
    }
  }

  for (final tag in doc.querySelectorAll('style, link[rel]')) {
    if (ruleOrder >= maxRules) break;
    final media = (tag.attributes['media'] ?? '').trim().toLowerCase();
    if (media.isNotEmpty && media != 'screen' && media != 'all') continue;
    if (tag.localName == 'style') {
      apply(tag.text);
      continue;
    }
    if (!_tokens(tag, 'rel').contains('stylesheet')) continue;
    final destination = _resolve(path, tag.attributes['href'] ?? '')?.$1;
    if (destination == null ||
        (source.files.size(destination) ?? (256 * 1024 + 1)) > 256 * 1024)
      continue;
    try {
      apply(
        source._stylesheets.putIfAbsent(
          destination,
          () => source._load(destination),
        ),
      );
    } on FormatException {
      // Optional CSS must not suppress otherwise readable content.
    }
  }

  return applied;
}

