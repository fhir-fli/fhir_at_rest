import 'package:fhir_at_rest/src/utils/http_date.dart';
import 'package:fhir_at_rest/src/utils/request_headers.dart';
import 'package:http/http.dart' as http;

/// What a FHIR server says in its response headers, read.
///
/// http.html (R4B, R5, R6 build, read verbatim 2026-11-21), HTTP Headers
/// table: ETag is "The value from .meta.versionId as a "weak" ETag";
/// Last-Modified is "The value from .meta.lastUpdated"; Location is "Used
/// in the response to a create and an upsert to indicate where the
/// resource can be found"; Content-Location is "Used in the Async pattern
/// to indicate where the response to the request can be found". The async
/// pattern (R5 async-bundle.html, Status Request) adds Retry-After ("a
/// delay time in seconds ... or a http-date") and X-Progress ("a text
/// description of the status of the request"). A create answered with
/// `Prefer: return=minimal`, a 204 delete, a 202 or a HEAD has no body, so
/// these headers are all the client gets.
class FhirResponseHeaders {
  /// The headers of [response].
  factory FhirResponseHeaders.fromResponse(http.BaseResponse response) =>
      FhirResponseHeaders.fromMap(response.headers);

  /// The headers in [headers]; names are matched case-insensitively.
  factory FhirResponseHeaders.fromMap(Map<String, String> headers) {
    final lower = {
      for (final e in headers.entries) e.key.toLowerCase(): e.value,
    };
    Uri? uri(String name) {
      final v = lower[name]?.trim();
      return v == null || v.isEmpty ? null : Uri.tryParse(v);
    }

    final retry = lower['retry-after']?.trim();
    final seconds = retry == null ? null : int.tryParse(retry);
    return FhirResponseHeaders._(
      location: uri('location'),
      contentLocation: uri('content-location'),
      eTag: ETag.parse(lower['etag']),
      lastModified: parseHttpDate(lower['last-modified']),
      retryAfterSeconds: seconds,
      retryAfterDate: seconds == null ? parseHttpDate(retry) : null,
      progress: lower['x-progress'],
    );
  }

  FhirResponseHeaders._({
    this.location,
    this.contentLocation,
    this.eTag,
    this.lastModified,
    this.retryAfterSeconds,
    this.retryAfterDate,
    this.progress,
  });

  /// `Location`: `[base]/[type]/[id]/_history/[vid]` after a create or an
  /// update that created; http.html: "The Location MAY be an absolute or
  /// relative URL". Also on a 303 See Other to an existing record.
  final Uri? location;

  /// `Content-Location`: where to poll an asynchronous request (202).
  final Uri? contentLocation;

  /// `ETag`, whose [ETag.versionId] is the resource's meta.versionId.
  final ETag? eTag;

  /// The version id from [eTag].
  String? get versionId => eTag?.versionId;

  /// `Last-Modified`, the resource's meta.lastUpdated to the second, UTC.
  final DateTime? lastModified;

  /// `Retry-After` when given as seconds.
  final int? retryAfterSeconds;

  /// `Retry-After` when given as an HTTP date.
  final DateTime? retryAfterDate;

  /// `X-Progress` on an in-progress async status answer.
  final String? progress;

  /// The logical id named by [location] (`.../[type]/[id]` or
  /// `.../[type]/[id]/_history/[vid]`), or null.
  String? get locationId {
    final s = _locationSegments;
    if (s == null) return null;
    final h = s.indexOf('_history');
    if (h >= 2) return s[h - 1];
    return s.length >= 2 ? s.last : null;
  }

  /// The version id named by [location] (`.../_history/[vid]`), or null.
  String? get locationVersionId {
    final s = _locationSegments;
    if (s == null) return null;
    final h = s.indexOf('_history');
    return h >= 0 && h + 1 < s.length ? s[h + 1] : null;
  }

  List<String>? get _locationSegments =>
      location?.pathSegments.where((p) => p.isNotEmpty).toList();
}
