// ignore_for_file: avoid_returning_this

import 'dart:convert';

import 'package:fhir_at_rest/fhir_at_rest.dart';

/// A class to build query parameters for RESTful requests.
class RestfulParameters {
  /// The parameters to be added to the query.
  /// Values can be `String` or `List<String>` to support multiple values
  /// for the same key.
  final Map<String, dynamic> parameters = <String, dynamic>{};

  /// Helper method to add a value, converting to list if key already exists.
  void addParameterValue(String parameter, String value) {
    final existing = parameters[parameter];
    if (existing == null) {
      parameters[parameter] = value;
    } else if (existing is String) {
      parameters[parameter] = [existing, value];
    } else if (existing is List<String>) {
      existing.add(value);
    }
  }

  /// Add a parameter to the query.
  RestfulParameters add(String parameter, String value) {
    addParameterValue(parameter, value);
    return this;
  }

  /// Add a parameter to the query.
  RestfulParameters addCount(int value) {
    parameters['_count'] = value.toString();
    return this;
  }

  /// Add a parameter to the query.
  RestfulParameters addPage(int value) {
    parameters['_page'] = value.toString();
    return this;
  }

  /// Add a parameter to the query.
  RestfulParameters addFormat(String value) {
    parameters['_format'] = value;
    return this;
  }

  /// Add a parameter to the query.
  RestfulParameters requestPretty() {
    parameters['_pretty'] = 'true';
    return this;
  }

  /// Add a parameter to the query.
  RestfulParameters requestSummary(Summary summary) {
    parameters['_summary'] = summary.toString();
    return this;
  }

  /// Every name and value, in order, a repeated name once per value.
  Iterable<MapEntry<String, String>> get pairs sync* {
    for (final entry in parameters.entries) {
      final value = entry.value;
      if (value is String) {
        yield MapEntry(entry.key, value);
      } else if (value is List) {
        for (final v in value) {
          yield MapEntry(entry.key, '$v');
        }
      }
    }
  }

  /// A new [RestfulParameters] holding these pairs and then [other]'s; a
  /// name in both keeps every value. Neither input is changed.
  RestfulParameters mergedWith(RestfulParameters? other) {
    final merged = RestfulParameters();
    for (final pair in [...pairs, ...?other?.pairs]) {
      merged.addParameterValue(pair.key, pair.value);
    }
    return merged;
  }

  /// The parameters as `name=value` pairs joined by `&`, each name and
  /// value percent-encoded (see [encodeComponent]). This is the query part
  /// of a URL and also the body of an `application/x-www-form-urlencoded`
  /// POST.
  String buildQuery() => pairs
      .map((p) => '${encodeComponent(p.key)}=${encodeComponent(p.value)}')
      .join('&');

  /// Percent-encodes [text] for use as one name or one value in a query.
  ///
  /// http.html Style Guide, read verbatim 2026-11-21 in
  /// hl7.org/fhir/R4B/http.html (3.1.0.1.1) and the R6 build (3.2.0.1.1):
  /// "Implementations constructing URLs using these patterns SHOULD conform
  /// to RFC 3986 Section 6 Appendix A which requires percent-encoding for a
  /// number of characters that occasionally appear in the URLs (mainly in
  /// search parameters)"; R6 Service Base URL: "Clients SHOULD encode URLs
  /// using UTF-8". RFC 3986 §3.4 allows `pchar / "/" / "?"` in a query; of
  /// those, `&`, `=` and `+` carry meaning in a query or form body (pair
  /// separator, name/value separator, space), so they are encoded too.
  /// Kept as they are: the unreserved characters and `! $ ' ( ) * , ; : @ /
  /// ?`. The comma stays literal because it is FHIR search's OR separator;
  /// a literal comma inside a value is escaped by the caller as `\,`
  /// (search.html, Escaping), and the backslash is then encoded here.
  static String encodeComponent(String text) {
    final out = StringBuffer();
    for (final byte in utf8.encode(text)) {
      if (_keep(byte)) {
        out.writeCharCode(byte);
      } else {
        out
          ..write('%')
          ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return out.toString();
  }

  static bool _keep(int b) =>
      (b >= 0x30 && b <= 0x39) || // 0-9
      (b >= 0x41 && b <= 0x5A) || // A-Z
      (b >= 0x61 && b <= 0x7A) || // a-z
      _kept.contains(b);

  static final Set<int> _kept = r"-._~!$'()*,;:@/?".codeUnits.toSet();
}
