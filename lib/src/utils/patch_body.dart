import 'dart:convert';

import 'package:fhir_at_rest/fhir_at_rest.dart';
import 'package:fhir_node/fhir_node.dart';

/// A PATCH body. http.html patch (R4B 3.1.0.6, R5/R6 3.2.0.6, read verbatim
/// 2026-11-21): "The body of a PATCH interaction SHALL be either: a JSON
/// Patch document with a content type of application/json-patch+json; an
/// XML Patch document with a content type of application/xml-patch+xml; a
/// FHIRPath Patch parameters resource with FHIR Content Type". [PatchBody]
/// is the first, [FhirPathPatch] the third.
abstract interface class FhirPatch {
  /// The Content-Type the body is sent with.
  String get contentType;

  /// The body.
  String toJson();
}

const Object _absent = _Absent();

class _Absent {
  const _Absent();
}

/// A JSON Patch document (RFC 6902).
class PatchBody implements FhirPatch {
  /// Constructor for [PatchBody]
  PatchBody() : operations = [];

  /// List of operations in the patch body
  final List<Map<String, dynamic>> operations;

  /// RFC 6902 §6: the media type application/json-patch+json.
  @override
  String get contentType => 'application/json-patch+json';

  /// Adds one operation. RFC 6902 (rfc-editor.org/rfc/rfc6902.txt, read
  /// 2026-11-21): add, replace and test: "The operation object MUST contain
  /// a "value" member" (§4.1, §4.3, §4.6); move and copy: "The operation
  /// object MUST contain a "from" member" (§4.4, §4.5). JSON `null` is a
  /// value, so `value: null` is sent as `"value": null`; leaving [value]
  /// out sends no member. A missing required member throws
  /// [ArgumentError].
  void addOperation(
    PatchOps op,
    String path, {
    Object? value = _absent,
    String? from,
  }) {
    final hasValue = !identical(value, _absent);
    switch (op) {
      case PatchOps.add:
      case PatchOps.replace:
      case PatchOps.test:
        if (!hasValue) {
          throw ArgumentError.value(op.value, 'op', 'needs a value');
        }
      case PatchOps.move:
      case PatchOps.copy:
        if (from == null) {
          throw ArgumentError.value(op.value, 'op', 'needs from');
        }
      case PatchOps.remove:
        break;
    }
    operations.add(<String, dynamic>{
      'op': op.value,
      if (from != null) 'from': from,
      'path': path,
      if (hasValue) 'value': value,
    });
  }

  /// Convert operations to JSON
  @override
  String toJson() => fhirJsonEncode(() => operations);

  /// This JSON Patch inside a Binary, for a PATCH entry of a batch or
  /// transaction. http.html (R5/R6 3.2.0.6.2, Patch Using JSON Patch): "servers
  /// may support submitting the JSON Patch as a part of a FHIR batch or
  /// transaction interaction using a Binary resource as the payload", with
  /// `contentType` `application/json-patch+json` and the document base64 in
  /// `data`.
  Map<String, dynamic> toBinary() => <String, dynamic>{
    'resourceType': 'Binary',
    'contentType': contentType,
    'data': base64.encode(utf8.encode(toJson())),
  };
}
