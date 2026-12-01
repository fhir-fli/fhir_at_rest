import 'dart:convert';

import 'package:fhir_at_rest/src/utils/error_outcome.dart';
import 'package:fhir_at_rest/src/utils/parse_request_result.dart';
import 'package:fhir_at_rest/src/utils/return_results.dart';
import 'package:fhir_node/fhir_node.dart';
import 'package:http/http.dart' as http;

/// What a FHIR server answered, sorted the way [parseRequestResult] sorts
/// a resource: the resources, the informational OperationOutcomes and the
/// error OperationOutcomes. A body that is not JSON, JSON that is not a
/// resource, or a resource [model] does not know is one error
/// OperationOutcome carrying the status and the body; an error status with
/// a resource that is not an OperationOutcome is reported the same way,
/// with that resource contained. Every caller in the family used to decode
/// the response by hand (drosophila five times, scarab twice) and none
/// reached [parseRequestResult].
ReturnResults<R, R> parseResponse<R extends FhirNode>(
  ResourceModel<R> model,
  http.Response response,
) {
  // No body is a complete answer when the status is not an error.
  // http.html (R4B, R5, R6 build, read verbatim 2026-11-21): delete "should
  // return either a 200 OK if the response contains a payload, or a 204 No
  // Content with no response payload"; "Prefer: return=minimal ... asks to
  // return no body"; conditional read SHALL accept "a 304 Not Modified";
  // HEAD is the "same response as a GET, but with no body"; and a 202
  // Accepted for an asynchronous request carries "Optionally, a
  // OperationOutcome Resource in the body" (R5 async-bundle.html). What the
  // server said is then in the headers: see FhirResponseHeaders.
  if (response.body.trim().isEmpty) {
    return response.statusCode < 400
        ? ReturnResults<R, R>()
        : _failure(model, response, 'The server answered with no body');
  }
  final Object? json;
  try {
    json = jsonDecode(response.body);
  } on FormatException {
    return _failure(model, response, 'The body is not JSON');
  }
  if (json is! Map<String, dynamic> || json['resourceType'] is! String) {
    return _failure(model, response, 'The body is not a FHIR resource');
  }
  // The checks above read a decoded copy; the model builds the resource
  // from the text itself, so a decimal keeps its exact text (`1.50`), which
  // a Dart map cannot hold (datatypes.html#decimal: precision SHALL be
  // preserved).
  final R resource;
  try {
    resource = model.fromJsonText(response.body);
  } on Object catch (e) {
    // The server's JSON is not ours: whatever the model rejects (an unknown
    // resourceType, a malformed element) is reported, not thrown.
    return _failure(
      model,
      response,
      'The body is not a resource of FHIR ${model.fhirVersion}: $e',
    );
  }
  if (response.statusCode >= 400 && resource.fhirType != 'OperationOutcome') {
    return ReturnResults<R, R>(
      errorOperationOutcomes: <R>[
        errorOutcome(
          model,
          details: 'HTTP ${response.statusCode}',
          diagnostics:
              'The server answered an error status with a '
              '${resource.fhirType}, contained here.',
          contained: [resource],
        ),
      ],
    );
  }
  return parseRequestResult(model, resource);
}

ReturnResults<R, R> _failure<R extends FhirNode>(
  ResourceModel<R> model,
  http.Response response,
  String what,
) => ReturnResults<R, R>(
  errorOperationOutcomes: <R>[
    errorOutcome(
      model,
      details: 'HTTP ${response.statusCode}: $what',
      diagnostics: response.body,
      code: 'structure',
    ),
  ],
);
