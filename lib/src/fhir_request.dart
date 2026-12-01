import 'dart:convert';

import 'package:fhir_at_rest/fhir_at_rest.dart';
import 'package:http/http.dart' as http;

// Every interaction here is from http.html, read verbatim 2026-11-21 in
// hl7.org/fhir/R4B/http.html, hl7.org/fhir/R5/http.html and the R6 build
// (6.0.0-snapshot1, build.fhir.org). R4 4.0.1 and R4B do not differ on this
// page except for version strings. The page's Summary table is the
// checklist: each row's path, verb, Content-Type, body, Prefer and
// conditional header is built by one class below. Interactions that are
// only in later versions say so; a server that lacks one answers with an
// error status, which parseResponse reports.

/// Base of every request: where it goes, its headers, and how it is sent.
abstract class FhirRequest {
  /// Main constructor for [FhirRequest]
  FhirRequest({
    required this.base,
    required this.headers,
    this.parameters,
    this.prefer,
    this.clientTimezone,
    http.Client? client,
  }) : client = client ?? http.Client();

  /// Base URL for the FHIR server
  final Uri base;

  /// Headers to include in the request. They are applied last, so a header
  /// here replaces the one this request would have built.
  final Map<String, String> headers;

  /// The HTTP client the request is sent with.
  final http.Client client;

  /// General parameters for the URL (`_format`, `_pretty`, `_summary`,
  /// `_elements`, ...).
  final RestfulParameters? parameters;

  /// The `Prefer` header: `return=` for create, update, patch, transaction
  /// and batch; `handling=` for search; `respond-async` for any interaction
  /// (http.html, HTTP Headers: Prefer).
  final Prefer? prefer;

  /// The client timezone header value, built with [clientTimezoneValue] and
  /// sent as [clientTimezoneHeaderName]. R5/R6 http.html, Client Timezone:
  /// "clients SHOULD always populate this header".
  final String? clientTimezone;

  /// Function to send the request
  Future<http.Response> sendRequest();

  /// The URL the request is sent to.
  Uri buildUri() => throw UnimplementedError();

  /// [baseUri] with [queryParams] and `_format=json`.
  /// A `_format` the caller set is kept and not sent a second time.
  Uri buildUriWithParams(Uri baseUri, String? queryParams) {
    if (queryParams == null || queryParams.isEmpty) {
      return Uri.parse('$baseUri?_format=json');
    }
    return _hasFormat.hasMatch(queryParams)
        ? Uri.parse('$baseUri?$queryParams')
        : Uri.parse('$baseUri?$queryParams&_format=json');
  }

  static final _hasFormat = RegExp('(^|&)_format=');

  /// The Content-Type of the body.
  String get contentType => 'application/fhir+json';

  /// The headers this kind of request adds (If-Match, If-None-Exist, ...).
  Map<String, String> requestHeaders() => const <String, String>{};

  /// Function to build the headers
  Map<String, String> buildHeaders() {
    final preferValue = prefer?.value;
    return <String, String>{
      'Content-Type': contentType,
      'Accept': 'application/fhir+json',
      if (preferValue != null) 'Prefer': preferValue,
      if (clientTimezone != null) clientTimezoneHeaderName: clientTimezone!,
      ...requestHeaders(),
      ...headers,
    };
  }

  /// Function to build the body
  String? buildBody();
}

/// A request that may also be sent as HEAD. http.html, Support for HEAD:
/// "Anywhere that a GET request can be used, a HEAD request is also
/// allowed. HEAD requests are treated as specified in HTTP: same response
/// as a GET, but with no body." The answer's headers are read with
/// FhirResponseHeaders.
mixin HeadRequest on FhirRequest {
  /// Whether this request is a GET (and so may be a HEAD).
  bool get isGet => true;

  /// Sends this request as HEAD. Throws [StateError] when the request is
  /// not a GET.
  Future<http.Response> sendHeadRequest() {
    if (!isGet) {
      throw StateError('HEAD is allowed only where GET is; this is a POST');
    }
    return client.head(buildUri(), headers: buildHeaders());
  }
}

/// The weak ETag of a version, or `*`, as a header map entry.
Map<String, String> _eTagHeader(String name, ETag? tag) =>
    tag == null ? const {} : {name: tag.value};

/// Checks that exactly one of [id] and [conditions] says which resource.
void _oneTarget(String interaction, String? id, RestfulParameters? conditions) {
  final hasConditions = conditions != null && conditions.pairs.isNotEmpty;
  if ((id == null) == !hasConditions) {
    throw ArgumentError(
      '$interaction needs either an id or search conditions, not '
      '${id == null ? 'neither' : 'both'}',
    );
  }
}

/// 1. Read Request (GET)
///
/// `GET [base]/[type]/[id]`. Conditional read (http.html, conditional
/// read): "Clients may use the If-Modified-Since, or If-None-Match HTTP
/// header on a read request. If so, they SHALL accept either a 304 Not
/// Modified as a valid status code on the response ... or full content".
class FhirReadRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirReadRequest]
  FhirReadRequest({
    required super.base,
    required this.resourceType,
    required this.id,
    super.headers = const <String, String>{},
    super.parameters,
    this.elements = const <String>[],
    this.ifNoneMatch,
    this.ifModifiedSince,
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// ID of the resource to read
  final String id;

  /// Resource type to read
  final String resourceType;

  /// `_elements`
  final List<String> elements;

  /// `If-None-Match`: the version the client holds.
  final ETag? ifNoneMatch;

  /// `If-Modified-Since`, sent as an HTTP date.
  final DateTime? ifModifiedSince;

  @override
  Uri buildUri() {
    final baseUri = Uri.parse('$base/$resourceType/$id');
    final query = RestfulParameters().mergedWith(parameters);
    if (elements.isNotEmpty) {
      query.add('_elements', elements.join(','));
    }
    return buildUriWithParams(baseUri, query.buildQuery());
  }

  @override
  Map<String, String> requestHeaders() => {
    ..._eTagHeader('If-None-Match', ifNoneMatch),
    if (ifModifiedSince != null)
      'If-Modified-Since': formatHttpDate(ifModifiedSince!),
  };

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.get(buildUri(), headers: buildHeaders());
  }
}

/// 2. vRead Request (GET specific version)
///
/// `GET [base]/[type]/[id]/_history/[vid]`.
class FhirVReadRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirVReadRequest ]
  FhirVReadRequest({
    required super.base,
    required this.resourceType,
    required this.id,
    required this.vid,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// Id of the resource to read
  final String id;

  /// Version ID of the resource to read
  final String vid;

  /// Resource type to read
  final String resourceType;

  @override
  Uri buildUri() {
    final baseUri = Uri.parse('$base/$resourceType/$id/_history/$vid');
    return buildUriWithParams(baseUri, parameters?.buildQuery());
  }

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.get(buildUri(), headers: buildHeaders());
  }
}

/// 3. Update Request (PUT)
///
/// `PUT [base]/[type]/[id]`, or conditional update `PUT
/// [base]/[type]?[search parameters]` when [conditions] are given instead
/// of an [id]. `If-Match` makes it version aware (Managing Resource
/// Contention); `If-None-Match` (R5 and later, Conditional update) updates
/// "only if a specified version of the resource does not already exist",
/// with [ETag.any] for "no existing versions".
class FhirUpdateRequest extends FhirRequest {
  /// Main constructor for [FhirUpdateRequest ]
  FhirUpdateRequest({
    required super.base,
    required this.resourceType,
    required this.resource,
    this.id,
    this.conditions,
    this.ifMatch,
    this.ifNoneMatch,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) {
    _oneTarget('update', id, conditions);
  }

  /// Resource type to update
  final String resourceType;

  /// ID of the resource to update; null for a conditional update.
  final String? id;

  /// The search that finds the resource, for a conditional update.
  final RestfulParameters? conditions;

  /// `If-Match`: the version being replaced.
  final ETag? ifMatch;

  /// `If-None-Match`.
  final ETag? ifNoneMatch;

  /// The resource to update,
  /// as JSON text: `patient.toJsonString()`. Text, not a map, because a
  /// Dart map holds a decimal as a `double` (`1.50` becomes `1.5`) and FHIR
  /// requires the precision be kept
  /// (https://hl7.org/fhir/R4B/datatypes.html#decimal). Sent as given.
  final String resource;

  @override
  Uri buildUri() =>
      id != null
          ? buildUriWithParams(
            Uri.parse('$base/$resourceType/$id'),
            parameters?.buildQuery(),
          )
          : buildUriWithParams(
            Uri.parse('$base/$resourceType'),
            conditions!.mergedWith(parameters).buildQuery(),
          );

  @override
  Map<String, String> requestHeaders() => {
    ..._eTagHeader('If-Match', ifMatch),
    ..._eTagHeader('If-None-Match', ifNoneMatch),
  };

  @override
  String buildBody() => resource;

  @override
  Future<http.Response> sendRequest() {
    return client.put(buildUri(), headers: buildHeaders(), body: buildBody());
  }
}

/// 4. Patch Request (PATCH)
///
/// `PATCH [base]/[type]/[id]`, or conditional patch `PATCH
/// [base]/[type]?[search parameters]`. The body is a JSON Patch
/// ([PatchBody]) or a FHIRPath Patch ([FhirPathPatch]), each sent with its
/// own Content-Type. http.html: "servers that support PATCH SHALL support
/// Resource Contention on the PATCH interaction. Clients SHOULD always
/// consider using version specific PATCH interactions", that is [ifMatch].
class FhirPatchRequest extends FhirRequest {
  /// Main constructor for [FhirPatchRequest ]
  FhirPatchRequest({
    required super.base,
    required this.resourceType,
    required this.patchBody,
    this.id,
    this.conditions,
    this.ifMatch,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) {
    _oneTarget('patch', id, conditions);
  }

  /// Resource type to patch
  final String resourceType;

  /// ID of the resource to patch; null for a conditional patch.
  final String? id;

  /// The search that finds the resource, for a conditional patch.
  final RestfulParameters? conditions;

  /// `If-Match`: the version being patched.
  final ETag? ifMatch;

  /// Patch body
  final FhirPatch patchBody;

  @override
  Uri buildUri() =>
      id != null
          ? buildUriWithParams(
            Uri.parse('$base/$resourceType/$id'),
            parameters?.buildQuery(),
          )
          : buildUriWithParams(
            Uri.parse('$base/$resourceType'),
            conditions!.mergedWith(parameters).buildQuery(),
          );

  @override
  String get contentType => patchBody.contentType;

  @override
  Map<String, String> requestHeaders() => _eTagHeader('If-Match', ifMatch);

  @override
  String buildBody() => patchBody.toJson();

  @override
  Future<http.Response> sendRequest() {
    return client.patch(buildUri(), headers: buildHeaders(), body: buildBody());
  }
}

/// 5. Delete Request (DELETE)
///
/// `DELETE [base]/[type]/[id]`; conditional delete `DELETE
/// [base]/[type]?[search parameters]`; and, from R5, `DELETE
/// [base]?[search parameters]` across all types (leave [resourceType]
/// null). Whether several matches are all deleted is the server's choice
/// (R6: delete-conditional-single answers 412, delete-conditional-multiple
/// deletes them all). R6 allows `If-Match` on every form.
class FhirDeleteRequest extends FhirRequest {
  /// Main constructor for [FhirDeleteRequest ]
  FhirDeleteRequest({
    required super.base,
    this.resourceType,
    this.id,
    this.conditions,
    this.ifMatch,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) {
    _oneTarget('delete', id, conditions);
    if (id != null && resourceType == null) {
      throw ArgumentError('delete by id needs a resourceType');
    }
  }

  /// Resource type to delete; null only for a system-wide conditional
  /// delete.
  final String? resourceType;

  /// ID of the resource to delete; null for a conditional delete.
  final String? id;

  /// The search that finds what to delete, for a conditional delete.
  final RestfulParameters? conditions;

  /// `If-Match`: the version being deleted.
  final ETag? ifMatch;

  @override
  Uri buildUri() {
    if (id != null) {
      return buildUriWithParams(
        Uri.parse('$base/$resourceType/$id'),
        parameters?.buildQuery(),
      );
    }
    return buildUriWithParams(
      Uri.parse(resourceType == null ? '$base' : '$base/$resourceType'),
      conditions!.mergedWith(parameters).buildQuery(),
    );
  }

  @override
  Map<String, String> requestHeaders() => _eTagHeader('If-Match', ifMatch);

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.delete(buildUri(), headers: buildHeaders());
  }
}

/// Delete history (R6, trial use): `DELETE [base]/[type]/[id]/_history`
/// removes "all versions of the resource except the current version";
/// with [vid], delete history version: `DELETE
/// [base]/[type]/[id]/_history/[vid]` removes that one version. Both "O:
/// If-Match" in the R6 Summary table.
class FhirDeleteHistoryRequest extends FhirRequest {
  /// Main constructor for [FhirDeleteHistoryRequest]
  FhirDeleteHistoryRequest({
    required super.base,
    required this.resourceType,
    required this.id,
    this.vid,
    this.ifMatch,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// Resource type
  final String resourceType;

  /// ID of the resource whose history is deleted
  final String id;

  /// The one version to delete; null deletes every past version.
  final String? vid;

  /// `If-Match`.
  final ETag? ifMatch;

  @override
  Uri buildUri() => buildUriWithParams(
    Uri.parse(
      '$base/$resourceType/$id/_history${vid == null ? '' : '/$vid'}',
    ),
    parameters?.buildQuery(),
  );

  @override
  Map<String, String> requestHeaders() => _eTagHeader('If-Match', ifMatch);

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.delete(buildUri(), headers: buildHeaders());
  }
}

/// 6. Create Request (POST)
///
/// `POST [base]/[type]`. Conditional create (http.html): "the client ...
/// supplying a FHIR search query using an HL7 defined extension header
/// "If-None-Exist" ... The parameter just contains the search parameters
/// (what would be in the URL following the "?")", that is [ifNoneExist].
class FhirCreateRequest extends FhirRequest {
  /// Main constructor for [FhirCreateRequest ]
  FhirCreateRequest({
    required super.base,
    required this.resourceType,
    required this.resource,
    this.ifNoneExist,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// Resource type to create
  final String resourceType;

  /// The resource to create,
  /// as JSON text: `patient.toJsonString()`. Text, not a map, because a
  /// Dart map holds a decimal as a `double` (`1.50` becomes `1.5`) and FHIR
  /// requires the precision be kept
  /// (https://hl7.org/fhir/R4B/datatypes.html#decimal). Sent as given.
  final String resource;

  /// The search that must find nothing for the create to happen.
  final RestfulParameters? ifNoneExist;

  @override
  Uri buildUri() {
    final baseUri = Uri.parse('$base/$resourceType');
    return buildUriWithParams(baseUri, parameters?.buildQuery());
  }

  @override
  Map<String, String> requestHeaders() {
    final query = ifNoneExist?.buildQuery();
    return query == null || query.isEmpty ? const {} : {'If-None-Exist': query};
  }

  @override
  String buildBody() => resource;

  @override
  Future<http.Response> sendRequest() {
    return client.post(buildUri(), headers: buildHeaders(), body: buildBody());
  }
}

/// A compartment instance to search in: `[base]/[type]/[id]/...`.
class FhirCompartment {
  /// The compartment [type] (`Patient`, `Encounter`, ...) and the [id] of
  /// its focal resource.
  const FhirCompartment(this.type, this.id);

  /// The compartment type.
  final String type;

  /// The id of the compartment's resource.
  final String id;
}

/// 7. Search Request (GET or POST)
///
/// [resourceType] is a type, or `All` for every type. The paths, from the
/// http.html search section:
///
/// | | GET | POST |
/// |---|---|---|
/// | system | `[base]?` | `[base]/_search` |
/// | type | `[base]/[type]?` | `[base]/[type]/_search` |
/// | compartment, all types | `[base]/[C]/[id]/*?` | `[base]/[C]/[id]/_search` |
/// | compartment, one type | `[base]/[C]/[id]/[type]?` | `[base]/[C]/[id]/[type]/_search` |
///
/// The two POST compartment rows and the POST system row are written out in
/// R5 and R6; R4B gives GET for compartments and the system. A POST sends
/// every parameter in the body: "search parameters included as
/// x-www-form-urlencoded content for the post" with "Content-Type:
/// application/x-www-form-urlencoded", and "servers SHALL support search
/// parameters encoded in the POST body" (R6), while query parameters on a
/// POST are only "MAY". `Prefer: handling=strict|lenient` goes in
/// [prefer].
class FhirSearchRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirSearchRequest ]
  FhirSearchRequest({
    required super.base,
    required this.resourceType,
    RestfulParameters? search,
    this.compartment,
    super.parameters,
    this.usePost = false,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) : search = search ?? RestfulParameters();

  /// Resource type to search, or `All`.
  final String resourceType;

  /// The compartment to search in, if any.
  final FhirCompartment? compartment;

  /// Holds the search parameters: a [RestfulParameters], or a binding's
  /// generated per-resource search builder over it
  final RestfulParameters search;

  /// Use POST request
  final bool usePost;

  bool get _allTypes => resourceType == 'All';

  Uri get _path {
    final c = compartment;
    final root = c == null ? '$base' : '$base/${c.type}/${c.id}';
    if (usePost) {
      return Uri.parse(
        _allTypes ? '$root/_search' : '$root/$resourceType/_search',
      );
    }
    if (_allTypes) return Uri.parse(c == null ? root : '$root/*');
    return Uri.parse('$root/$resourceType');
  }

  @override
  bool get isGet => !usePost;

  @override
  String get contentType =>
      usePost ? 'application/x-www-form-urlencoded' : super.contentType;

  @override
  Uri buildUri() =>
      usePost
          ? _path
          : buildUriWithParams(
            _path,
            search.mergedWith(parameters).buildQuery(),
          );

  @override
  String? buildBody() {
    if (!usePost) return null;
    final form = search.mergedWith(parameters);
    if (!form.parameters.containsKey('_format')) form.addFormat('json');
    return form.buildQuery();
  }

  @override
  Future<http.Response> sendRequest() {
    if (usePost) {
      return client.post(
        buildUri(),
        headers: buildHeaders(),
        body: buildBody(),
      );
    } else {
      return client.get(buildUri(), headers: buildHeaders());
    }
  }
}

/// 8. History Request (GET)
///
/// `GET [base]/[type]/[id]/_history`, or, with no [id], the type's history
/// `GET [base]/[type]/_history`. The history parameters (`_count`,
/// `_since`, `_at`, `_list`, and from R5 `_sort`) go in [parameters].
class FhirHistoryRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirHistoryRequest ]
  FhirHistoryRequest({
    required super.base,
    required this.resourceType,
    this.id,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// Resource type to get history for
  final String resourceType;

  /// ID of the resource to get history for; null for the whole type.
  final String? id;

  @override
  Uri buildUri() {
    final baseUri = Uri.parse(
      id == null
          ? '$base/$resourceType/_history'
          : '$base/$resourceType/$id/_history',
    );
    return buildUriWithParams(baseUri, parameters?.buildQuery());
  }

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.get(buildUri(), headers: buildHeaders());
  }
}

/// 9. History All (GET): `GET [base]/_history`.
class FhirHistoryAllRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirHistoryAllRequest ]
  FhirHistoryAllRequest({
    required super.base,
    super.headers = const <String, String>{},
    super.parameters,
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  @override
  Uri buildUri() {
    final baseUri = Uri.parse('$base/_history');
    return buildUriWithParams(baseUri, parameters?.buildQuery());
  }

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.get(buildUri(), headers: buildHeaders());
  }
}

/// 10. Capabilities Request (GET): `GET [base]/metadata{?mode=[mode]}`.
class FhirCapabilitiesRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirCapabilitiesRequest]
  FhirCapabilitiesRequest({
    required super.base,
    this.mode,
    super.headers = const <String, String>{},
    super.parameters,
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// Mode parameter
  final Mode? mode;

  @override
  Uri buildUri() {
    final baseUri = Uri.parse('$base/metadata');
    final query = RestfulParameters().mergedWith(parameters);
    if (mode != null) {
      query.add('mode', mode.toString());
    }
    return buildUriWithParams(baseUri, query.buildQuery());
  }

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() {
    return client.get(buildUri(), headers: buildHeaders());
  }
}

/// Checks a batch or transaction Bundle before it is sent.
///
/// http.html batch/transaction: "The content of the post submission is a
/// Bundle with Bundle.type = batch or transaction. Each entry SHALL carry
/// request details (Bundle.entry.request)"; and (Transaction Processing
/// Rules) "It is not an error if the submitted bundle has no resources in
/// it", so an empty Bundle is sent.
///
/// The checks read a decoded copy; [text] itself is what is sent, so its
/// decimals keep their exact text.
String _bundleBody(String text) {
  final Object? decoded = jsonDecode(text);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('A Bundle must be a JSON object.');
  }
  final bundle = decoded;
  if (bundle['resourceType'] != 'Bundle') {
    throw const FormatException(
      'Bundle must have "resourceType" set to "Bundle".',
    );
  }
  final validTypes = ['transaction', 'batch'];
  if (!validTypes.contains(bundle['type'])) {
    throw FormatException(
      'Bundle type must be one of ${validTypes.join(', ')}.',
    );
  }
  final entries = bundle['entry'];
  if (entries != null && entries is! List) {
    throw const FormatException('Bundle "entry" must be an array.');
  }
  for (final entry in (entries as List<dynamic>?) ?? const <dynamic>[]) {
    final request =
        entry is Map<String, dynamic>
            ? entry['request'] as Map<String, dynamic>?
            : null;
    if (request == null) {
      throw const FormatException(
        'Each bundle entry must include a "request".',
      );
    }
    if (!request.containsKey('method')) {
      throw const FormatException(
        'Each request in a bundle entry must include a "method".',
      );
    }
    if (!request.containsKey('url')) {
      throw const FormatException(
        'Each request in a bundle entry must include a "url".',
      );
    }
  }
  return text;
}

/// 11. Transaction Request (POST): `POST [base]` with a transaction Bundle.
class FhirTransactionRequest extends FhirRequest {
  /// Main constructor for [FhirTransactionRequest ]
  FhirTransactionRequest({
    required super.base,
    required this.bundle,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// The Bundle to send in the transaction,
  /// as JSON text: `bundle.toJsonString()`. Text, not a map, because a
  /// Dart map holds a decimal as a `double` (`1.50` becomes `1.5`) and FHIR
  /// requires the precision be kept
  /// (https://hl7.org/fhir/R4B/datatypes.html#decimal). Sent as given.
  final String bundle;

  @override
  Uri buildUri() => buildUriWithParams(base, parameters?.buildQuery());

  @override
  String buildBody() => _bundleBody(bundle);

  @override
  Future<http.Response> sendRequest() {
    return client.post(buildUri(), headers: buildHeaders(), body: buildBody());
  }
}

/// 12. Batch Request (POST): `POST [base]` with a batch Bundle.
class FhirBatchRequest extends FhirRequest {
  /// Main constructor for [FhirBatchRequest ]
  FhirBatchRequest({
    required super.base,
    required this.bundle,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  });

  /// The Bundle to send in the batch,
  /// as JSON text: `bundle.toJsonString()`. Text, not a map, because a
  /// Dart map holds a decimal as a `double` (`1.50` becomes `1.5`) and FHIR
  /// requires the precision be kept
  /// (https://hl7.org/fhir/R4B/datatypes.html#decimal). Sent as given.
  final String bundle;

  @override
  Uri buildUri() => buildUriWithParams(base, parameters?.buildQuery());

  @override
  String buildBody() => _bundleBody(bundle);

  @override
  Future<http.Response> sendRequest() {
    return client.post(buildUri(), headers: buildHeaders(), body: buildBody());
  }
}

/// 13. Operation Request (POST or GET)
///
/// `[base]/$[name]`, `[base]/[type]/$[name]` or `[base]/[type]/[id]/$[name]`.
/// From operations.html (hl7.org/fhir/R4B/operations.html, read verbatim
/// 2026-11-21) and the http.html Summary table:
///
/// * GET: the parameters in the URL ("all of the values of the parameters
///   are appended to the URL in the search portion").
/// * POST with [body]: a Parameters resource ("The submitted content is the
///   special Parameters format"), or the one resource when "there is exactly
///   one input parameter of type Resource ... (and no parameters on the
///   url)". [parameters], if any, still go in the URL.
/// * POST without a body: [parameters] as form data (http.html Summary:
///   "POST application/x-www-form-urlencoded form data"), or, with no
///   parameters, "a POST with an empty body".
class FhirOperationRequest extends FhirRequest with HeadRequest {
  /// Main constructor for [FhirOperationRequest ]
  FhirOperationRequest({
    required super.base,
    required this.operation,
    this.id,
    this.resourceType,
    this.usePost = false,
    this.body,
    super.parameters,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) {
    if (body != null && !usePost) {
      throw ArgumentError('An operation with a body is a POST: set usePost');
    }
    if (id != null && resourceType == null) {
      throw ArgumentError('An instance operation needs a resourceType');
    }
  }

  /// Operation to perform
  final String operation;

  /// ID of the resource to perform the operation on
  final String? id;

  /// Resource type to perform the operation on
  final String? resourceType;

  /// Use POST request
  final bool usePost;

  /// The POST body: a Parameters resource, or the single resource input,
  /// as JSON text: `parameters.toJsonString()`. Text, not a map, because a
  /// Dart map holds a decimal as a `double` (`1.50` becomes `1.5`) and FHIR
  /// requires the precision be kept
  /// (https://hl7.org/fhir/R4B/datatypes.html#decimal). Sent as given.
  final String? body;

  bool get _formBody =>
      usePost &&
      body == null &&
      parameters != null &&
      parameters!.pairs.isNotEmpty;

  @override
  bool get isGet => !usePost;

  Uri get _path => Uri.parse(
    '$base'
    "${resourceType != null ? '/$resourceType' : ''}"
    "${id != null ? '/$id' : ''}"
    '/\$$operation',
  );

  @override
  Uri buildUri() =>
      buildUriWithParams(_path, _formBody ? null : parameters?.buildQuery());

  @override
  String get contentType =>
      _formBody ? 'application/x-www-form-urlencoded' : super.contentType;

  @override
  Map<String, String> buildHeaders() {
    final h = super.buildHeaders();
    // An empty POST body has no content to type.
    if (usePost &&
        body == null &&
        !_formBody &&
        !headers.containsKey('Content-Type')) {
      h.remove('Content-Type');
    }
    return h;
  }

  @override
  String? buildBody() {
    if (!usePost) return null;
    if (body != null) return body;
    if (_formBody) return parameters!.buildQuery();
    return '';
  }

  @override
  Future<http.Response> sendRequest() {
    if (usePost) {
      final body = buildBody()!;
      return client.post(
        buildUri(),
        headers: buildHeaders(),
        // An empty String body makes package:http add Content-Type
        // text/plain (request.dart, body setter); empty bytes add nothing.
        body: body.isEmpty ? <int>[] : body,
      );
    } else {
      return client.get(buildUri(), headers: buildHeaders());
    }
  }
}

/// A URL the server gave, fetched exactly as given: a Bundle page link
/// (see [bundleLink]) or an asynchronous request's status location (the
/// `Content-Location` of a 202, in FhirResponseHeaders).
///
/// http.html Paging: "The client must use the server supplied links in
/// order to traverse the pages", by GET. R5 async-bundle.html: "the client
/// MAY poll the status URL provided in the Content-Location header by
/// issuing HTTP GET requests to the location" (202 while in progress, 200
/// with a batch-response Bundle when complete), and "a client MAY send a
/// http DELETE request to the URL provided in the Content-Location header
/// to cancel the request", which is [sendDeleteRequest]. No `_format` is
/// added: the URL is the server's.
class FhirUrlRequest extends FhirRequest with HeadRequest {
  /// The request for [url].
  FhirUrlRequest({
    required Uri url,
    super.headers = const <String, String>{},
    super.prefer,
    super.clientTimezone,
    super.client,
  }) : super(base: url);

  /// The URL.
  Uri get url => base;

  @override
  Uri buildUri() => base;

  @override
  String? buildBody() => null;

  @override
  Future<http.Response> sendRequest() =>
      client.get(buildUri(), headers: buildHeaders());

  /// DELETE [url]: cancels an asynchronous request.
  Future<http.Response> sendDeleteRequest() =>
      client.delete(buildUri(), headers: buildHeaders());
}
