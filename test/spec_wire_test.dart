import 'dart:convert';

import 'package:fhir_at_rest/fhir_at_rest.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'support/test_model.dart';

/// What goes on the wire, asserted against http.html (R4B, R5 and the R6
/// build, read verbatim 2026-11-21) through a MockClient that records the
/// request. These tests use only the API the client had in 0.13.0, so each
/// can be run against 0.13.0 to see it fail.
void main() {
  final base = Uri.parse('http://example.org/fhir');

  /// Sends [send] through a client that records the request and answers
  /// [status] with [body].
  Future<http.Request> wire(
    Future<http.Response> Function(http.Client client) send, {
    int status = 200,
    String body = '{"resourceType":"Bundle","type":"searchset"}',
  }) async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return http.Response(body, status);
    });
    await send(client);
    return seen;
  }

  group('percent-encoding (Style Guide: RFC 3986, UTF-8)', () {
    test('a + in a value goes as %2B, not as a space', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Observation',
              search:
                  RestfulParameters()
                    ..add('date', 'ge2020-01-01T00:00:00+05:00'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.queryParametersAll['date'], [
        'ge2020-01-01T00:00:00+05:00',
      ]);
    });

    test('an & in a value stays in the value', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Patient',
              search: RestfulParameters()..add('identifier', 'sys|a&b'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.queryParametersAll['identifier'], ['sys|a&b']);
      expect(r.url.queryParametersAll.keys, ['identifier', '_format']);
    });

    test('a # in a value is not a fragment', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Patient',
              search: RestfulParameters()..add('name', 'a#b'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.queryParametersAll['name'], ['a#b']);
      expect(r.url.hasFragment, isFalse);
    });

    test('non-ASCII text is sent as UTF-8', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Patient',
              search: RestfulParameters()..add('family', 'Müller'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.query, contains('family=M%C3%BCller'));
      expect(r.url.queryParameters['family'], 'Müller');
    });

    test(r'the search escape \, keeps its backslash', () async {
      // search.html Escaping: "param=xx\$xx indicates that the parameter has
      // the literal value xx$xx".
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Patient',
              search: RestfulParameters()..add('name', r'a\,b'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.queryParameters['name'], r'a\,b');
    });
  });

  group('POST search (search, HTTP POST)', () {
    test('the body is form data with the form Content-Type', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'Patient',
              search:
                  RestfulParameters()
                    ..add('name', 'Smith & Jones')
                    ..add('birthdate', 'ge2010-01-01'),
              parameters: RestfulParameters()..addCount(10),
              usePost: true,
              client: c,
            ).sendRequest(),
      );
      expect(r.method, 'POST');
      expect(r.url.toString(), 'http://example.org/fhir/Patient/_search');
      expect(
        r.headers['content-type'],
        startsWith('application/x-www-form-urlencoded'),
      );
      expect(Uri.splitQueryString(r.body), {
        'name': 'Smith & Jones',
        'birthdate': 'ge2010-01-01',
        '_count': '10',
        '_format': 'json',
      });
    });

    test('the system search posts to [base]/_search', () async {
      final r = await wire(
        (c) =>
            FhirSearchRequest(
              base: base,
              resourceType: 'All',
              search:
                  RestfulParameters()..add('_type', 'Condition,Observation'),
              usePost: true,
              client: c,
            ).sendRequest(),
      );
      expect(r.url.toString(), 'http://example.org/fhir/_search');
      expect(
        Uri.splitQueryString(r.body)['_type'],
        'Condition,Observation',
      );
    });
  });

  group('GET search', () {
    test('parameters and search are both sent, neither changed', () async {
      final search = RestfulParameters()..add('_include', 'A:b');
      final general = RestfulParameters()..add('_include', 'C:d');
      final request = FhirSearchRequest(
        base: base,
        resourceType: 'Patient',
        search: search,
        parameters: general,
      );
      final first = request.buildUri();
      final second = request.buildUri();
      expect(first.queryParametersAll['_include'], ['A:b', 'C:d']);
      expect(second, first);
      expect(search.parameters, {'_include': 'A:b'});
    });

    test('_elements on a read is added once however often built', () {
      final request = FhirReadRequest(
        base: base,
        resourceType: 'Patient',
        id: '1',
        parameters: RestfulParameters()..requestPretty(),
        elements: ['id', 'name'],
      );
      final once = request.buildUri();
      final twice = request.buildUri();
      expect(twice, once);
      expect(twice.queryParametersAll['_elements'], ['id,name']);
      expect(request.parameters!.parameters, {'_pretty': 'true'});
    });

    test('mode on capabilities is added once however often built', () {
      final request = FhirCapabilitiesRequest(
        base: base,
        mode: Mode.terminology,
        parameters: RestfulParameters(),
      );
      final once = request.buildUri();
      final twice = request.buildUri();
      expect(twice, once);
      expect(twice.queryParametersAll['mode'], ['terminology']);
    });
  });

  group('operations (operations.html, http.html Summary)', () {
    test('POST with parameters sends form data, not a JSON map', () async {
      final r = await wire(
        (c) =>
            FhirOperationRequest(
              base: base,
              resourceType: 'Patient',
              id: '1',
              operation: 'everything',
              usePost: true,
              parameters:
                  RestfulParameters()
                    ..add('start', '2020-01-01')
                    ..add('end', '2020-08-01'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.path, r'/fhir/Patient/1/$everything');
      expect(r.url.queryParameters.keys, ['_format']);
      expect(
        r.headers['content-type'],
        startsWith('application/x-www-form-urlencoded'),
      );
      expect(Uri.splitQueryString(r.body), {
        'start': '2020-01-01',
        'end': '2020-08-01',
      });
    });

    test('POST with no parameters has an empty body', () async {
      // operations.html: "invoked with a POST with an empty body".
      final r = await wire(
        (c) =>
            FhirOperationRequest(
              base: base,
              resourceType: 'Claim',
              id: 'example',
              operation: 'submit',
              usePost: true,
              client: c,
            ).sendRequest(),
      );
      expect(r.method, 'POST');
      expect(r.body, isEmpty);
      // No content, so no content type; package:http adds text/plain when a
      // String body is set without one (found by review 2026-11-21).
      expect(r.headers['content-type'], isNull);
    });

    test('a caller _format is not sent twice', () async {
      final r = await wire(
        (c) =>
            FhirReadRequest(
              base: base,
              resourceType: 'Patient',
              id: '1',
              parameters: RestfulParameters()..addFormat('xml'),
              client: c,
            ).sendRequest(),
      );
      expect(r.url.queryParametersAll['_format'], ['xml']);
    });
  });

  group('responses with no body', () {
    for (final status in [200, 201, 202, 204, 304]) {
      test('$status with no body is success, not an error', () {
        final results = parseResponse(testModel, http.Response('', status));
        expect(results.errorOperationOutcomes, isEmpty);
        expect(results.resources, isEmpty);
      });
    }

    test('404 with no body is an error naming the status', () {
      final results = parseResponse(testModel, http.Response('', 404));
      final oo = results.errorOperationOutcomes.single.json;
      expect(jsonEncode(oo), contains('HTTP 404'));
    });
  });

  group('_summary', () {
    test('requestSummary sends only values the spec defines', () {
      for (final s in Summary.values) {
        expect(
          ['true', 'false', 'text', 'count', 'data'],
          contains(
            RestfulParameters().requestSummary(s).parameters['_summary'],
          ),
        );
      }
    });
  });
}
