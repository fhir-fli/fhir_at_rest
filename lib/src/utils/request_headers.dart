/// The HTTP headers FHIR names for requests, as values: [ETag] for
/// If-Match / If-None-Match, [Prefer], and the client timezone.
///
/// Source for every rule here: http.html, read verbatim 2026-11-21 in
/// hl7.org/fhir/R4B/http.html, hl7.org/fhir/R5/http.html and the R6 build
/// (6.0.0-snapshot1), HTTP Headers table and the sections it links.
library;

/// A resource version as an HTTP entity tag.
///
/// http.html, Resource Metadata and Versioning: "The Version Id is
/// considered a "weak" ETag and ETag headers should be prefixed with W/ and
/// enclosed in quotes, for example: ETag: W/"3141"".
class ETag {
  /// The weak ETag of [versionId]: `W/"[versionId]"`.
  const ETag.version(String this.versionId);

  const ETag._any() : versionId = null;

  /// `*`, any version. http.html, Conditional update (R5 and R6): "Servers
  /// MAY choose to only support the wildcard variant of "If-None-Match"
  /// using an asterisk "*" value to indicate where no existing versions of
  /// the resource exist".
  static const ETag any = ETag._any();

  /// The version id, or null for [any].
  final String? versionId;

  /// The header value.
  String get value => versionId == null ? '*' : 'W/"$versionId"';

  /// Reads an ETag header value: `W/"3"`, `"3"` or `*`. Null when [header]
  /// is null or empty.
  static ETag? parse(String? header) {
    final h = header?.trim();
    if (h == null || h.isEmpty) return null;
    if (h == '*') return any;
    var v = h.startsWith('W/') ? h.substring(2) : h;
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
      v = v.substring(1, v.length - 1);
    }
    return ETag.version(v);
  }

  @override
  String toString() => value;
}

/// `Prefer: return=...`. http.html, create/update/patch/transaction:
/// "Prefer: return=minimal / Prefer: return=representation / Prefer:
/// return=OperationOutcome. The first of these asks to return no body. The
/// second asks to return the full resource. The third asks the server to
/// return an OperationOutcome resource containing hints and warnings about
/// the interaction rather than the full resource."
enum PreferReturn {
  /// No body.
  minimal('minimal'),

  /// The full resource.
  representation('representation'),

  /// An OperationOutcome with hints and warnings.
  operationOutcome('OperationOutcome');

  const PreferReturn(this.code);

  /// The value on the wire (case sensitive, RFC 7240 §2).
  final String code;
}

/// `Prefer: handling=...`, for search. search.html, Handling Errors (R4B
/// 3.1.1.3, R5 3.2.1.3): "Prefer: handling=strict: Client requests that the
/// server return an error for any unknown or unsupported parameter";
/// "Prefer: handling=lenient: Client requests that the server ignore any
/// unknown or unsupported parameter".
enum PreferHandling {
  /// Error on an unknown or unsupported parameter.
  strict,

  /// Ignore an unknown or unsupported parameter.
  lenient,
}

/// The `Prefer` request header (RFC 7240: `Prefer = "Prefer" ":"
/// 1#preference`, so several preferences go in one header, separated by
/// commas).
class Prefer {
  /// Any combination of the preferences FHIR defines.
  const Prefer({
    this.returnPreference,
    this.handling,
    this.respondAsync = false,
  });

  /// What a create, update, patch or transaction returns.
  final PreferReturn? returnPreference;

  /// How a search treats unknown parameters.
  final PreferHandling? handling;

  /// `respond-async`: the Asynchronous Interaction Request Pattern
  /// (async-bundle.html, Kick-off Request): "Setting this to respond-async
  /// triggers this async pattern"; the server answers 202 Accepted with a
  /// Content-Location to poll.
  final bool respondAsync;

  /// The header value, or null when no preference is set.
  String? get value {
    final parts = <String>[
      if (returnPreference != null) 'return=${returnPreference!.code}',
      if (handling != null) 'handling=${handling!.name}',
      if (respondAsync) 'respond-async',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

/// The value of the client timezone header for the instant [now].
///
/// http.html, Client Timezone (R5 3.2.0.1.14, R6 3.2.0.1.14): "the client
/// timezone may be communicated to the server using the client-timezone
/// header defined in this RFC" (draft-sharhalakis-httptz-05), and "clients
/// SHOULD always populate this header". The draft, read verbatim
/// 2026-11-21 at ietf.org/archive/id/draft-sharhalakis-httptz-05.txt §2.1:
/// `client-timezone = "Timezone" ":" tzdescr`, `tzdescr = rfctime [ ";"
/// posixtz [ ";" tznames ] ]`, where rfctime is "A local time string as
/// specified in [RFC3339]. It includes the current time offset", and "If a
/// client does not provide a part of the header and there is another part
/// following that is provided, the client MUST use the empty string for the
/// part that is not provided". Example from its Appendix A:
/// `1977-07-30T12:00+0200;;Europe/Athens`.
///
/// The header is sent under [clientTimezoneHeaderName]. [tzNames] are
/// timezone database names (`America/New_York`); Dart has no portable way
/// to read the device's, so the caller supplies them.
String clientTimezoneValue(
  DateTime now, {
  String? posixTz,
  List<String> tzNames = const [],
}) {
  final local = now.isUtc ? now : now.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final zone =
      local.isUtc ? 'Z' : '$sign${two(abs.inHours)}:${two(abs.inMinutes % 60)}';
  final rfctime =
      '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}T${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}$zone';
  if (tzNames.isNotEmpty) {
    return '$rfctime;${posixTz ?? ''};${tzNames.join(',')}';
  }
  if (posixTz != null) return '$rfctime;$posixTz';
  return rfctime;
}

/// The header field name the timezone draft defines (`"Timezone" ":"
/// tzdescr`). FHIR's text calls it "the client-timezone header", which is
/// the draft's ABNF rule name, not a field name; which name servers read is
/// unknown.
const String clientTimezoneHeaderName = 'Timezone';
