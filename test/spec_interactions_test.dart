import 'dart:convert';

import 'package:fhir_at_rest/fhir_at_rest.dart';
import 'package:fhir_node/fhir_node.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'support/test_model.dart';

/// The interactions, headers and response fields of http.html that 0.13.0
/// could not express, asserted against the page's own paths and examples
/// (hl7.org/fhir/R4B/http.html, hl7.org/fhir/R5/http.html and the R6 build
/// 6.0.0-snapshot1, read verbatim 2026-11-21). Against 0.13.0 this file does
/// not compile: every API it calls is new.
void main() {
  final base = Uri.parse('http://example.org/fhir');

  Future<http.Request> wire(
    Future<http.Response> Function(http.Client client) send, {
    int status = 200,
    String body = '',
    Map<String, String> headers = const {},
  }) async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return http.Response(body, status, headers: headers);
    });
    await send(client);
    return seen;
  }

  group('compartment search (search, Variant Searches)', () {
    const c = FhirCompartment('Encounter', '23423445');

    test('GET [base]/[Compartment]/[id]/[type]', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'Observation',
        compartment: c,
        search: RestfulParameters()..add('code', '2951-2'),
      );
      // The spec's example: GET [base]/Encounter/23423445/Observation?code=2951-2
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir/Encounter/23423445/Observation'
        '?code=2951-2&_format=json',
      );
    });

    test('GET [base]/[Compartment]/[id]/* for all types', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'All',
        compartment: c,
      );
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir/Encounter/23423445/*?_format=json',
      );
    });

    test('POST [base]/[Compartment]/[id]/[type]/_search', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'Observation',
        compartment: c,
        usePost: true,
        search: RestfulParameters()..add('code', '2951-2'),
      );
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir/Encounter/23423445/Observation/_search',
      );
      expect(r.buildBody(), 'code=2951-2&_format=json');
    });

    test('POST [base]/[Compartment]/[id]/_search for all types (R5+)', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'All',
        compartment: c,
        usePost: true,
      );
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir/Encounter/23423445/_search',
      );
    });
  });

  group('history', () {
    test('type level: GET [base]/[type]/_history', () {
      final r = FhirHistoryRequest(base: base, resourceType: 'Patient');
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir/Patient/_history?_format=json',
      );
    });

    test('_sort (R5+) goes in the parameters', () {
      final r = FhirHistoryRequest(
        base: base,
        resourceType: 'Patient',
        parameters: RestfulParameters()..add('_sort', '-_lastUpdated'),
      );
      expect(r.buildUri().queryParameters['_sort'], '-_lastUpdated');
    });
  });

  group('conditional update', () {
    test('PUT [base]/[type]?[search parameters]', () async {
      // The spec's example: PUT path/Observation?identifier=http://my-lab-system|123
      final r = await wire(
        (c) =>
            FhirUpdateRequest(
              base: base,
              resourceType: 'Observation',
              conditions:
                  RestfulParameters()
                    ..add('identifier', 'http://my-lab-system|123'),
              resource: jsonEncode({
                'resourceType': 'Observation',
                'status': 'final',
              }),
              client: c,
            ).sendRequest(),
      );
      expect(r.method, 'PUT');
      expect(r.url.path, '/fhir/Observation');
      expect(
        r.url.queryParameters['identifier'],
        'http://my-lab-system|123',
      );
      expect(jsonDecode(r.body), {
        'resourceType': 'Observation',
        'status': 'final',
      });
    });

    test('If-Match W/"23" (Managing Resource Contention)', () async {
      final r = await wire(
        (c) =>
            FhirUpdateRequest(
              base: base,
              resourceType: 'Patient',
              id: 'f001',
              resource: jsonEncode({'resourceType': 'Patient', 'id': 'f001'}),
              ifMatch: const ETag.version('23'),
              client: c,
            ).sendRequest(),
      );
      expect(r.headers['If-Match'], 'W/"23"');
    });

    test('If-None-Match, a version or * (R5+)', () {
      String? header(ETag tag) =>
          FhirUpdateRequest(
            base: base,
            resourceType: 'Patient',
            conditions: RestfulParameters()..add('identifier', 'a|1'),
            resource: jsonEncode({'resourceType': 'Patient'}),
            ifNoneMatch: tag,
          ).buildHeaders()['If-None-Match'];
      expect(header(const ETag.version('7')), 'W/"7"');
      expect(header(ETag.any), '*');
    });

    test('needs an id or conditions, not both, not neither', () {
      final resource = {'resourceType': 'Patient'};
      expect(
        () => FhirUpdateRequest(
          base: base,
          resourceType: 'Patient',
          resource: jsonEncode(resource),
        ),
        throwsArgumentError,
      );
      expect(
        () => FhirUpdateRequest(
          base: base,
          resourceType: 'Patient',
          id: '1',
          conditions: RestfulParameters()..add('identifier', 'a|1'),
          resource: jsonEncode(resource),
        ),
        throwsArgumentError,
      );
    });
  });

  group('patch', () {
    test('conditional patch: PATCH [base]/[type]?[search parameters]', () {
      final r = FhirPatchRequest(
        base: base,
        resourceType: 'Patient',
        conditions: RestfulParameters()..add('identifier', 'a|1'),
        patchBody:
            PatchBody()
              ..addOperation(PatchOps.replace, '/active', value: false),
        ifMatch: const ETag.version('2'),
      );
      expect(r.buildUri().path, '/fhir/Patient');
      expect(r.buildUri().queryParameters['identifier'], 'a|1');
      expect(r.buildHeaders()['Content-Type'], 'application/json-patch+json');
      expect(r.buildHeaders()['If-Match'], 'W/"2"');
    });

    test('FHIRPath Patch is a Parameters body with FHIR content type', () {
      final patch =
          FhirPathPatch()..add('Specimen', 'processing', {
            'part': [
              {'name': 'description', 'valueString': 'testProcessing'},
              {
                'name': 'time',
                'valueDateTime': '2021-08-18T11:32:55.6462761+02:00',
              },
            ],
          });
      final r = FhirPatchRequest(
        base: base,
        resourceType: 'Specimen',
        id: '1',
        patchBody: patch,
      );
      expect(r.buildHeaders()['Content-Type'], 'application/fhir+json');
      // R5 fhirpatch.html, Choice Elements: the published JSON example.
      expect(jsonDecode(r.buildBody()), {
        'resourceType': 'Parameters',
        'parameter': [
          {
            'name': 'operation',
            'part': [
              {'name': 'type', 'valueCode': 'add'},
              {'name': 'path', 'valueString': 'Specimen'},
              {'name': 'name', 'valueString': 'processing'},
              {
                'name': 'value',
                'part': [
                  {'name': 'description', 'valueString': 'testProcessing'},
                  {
                    'name': 'time',
                    'valueDateTime': '2021-08-18T11:32:55.6462761+02:00',
                  },
                ],
              },
            ],
          },
        ],
      });
    });

    test('FHIRPath Patch: the R4B add example, and every type', () {
      final patch =
          FhirPathPatch()
            ..add('Patient', 'birthDate', {'valueDate': '1930-01-01'})
            ..insert('Patient.name', {
              'valueHumanName': {'text': 'x'},
            }, 0)
            ..delete('Patient.telecom[0]')
            ..replace('Patient.gender', {'valueCode': 'female'})
            ..move('Patient.name', 1, 0);
      final ops =
          (patch.toParameters()['parameter'] as List)
              .map((p) => (p as Map)['part'])
              .toList();
      // R4B fhirpatch.html Parameters Format example, in JSON.
      expect(ops[0], [
        {'name': 'type', 'valueCode': 'add'},
        {'name': 'path', 'valueString': 'Patient'},
        {'name': 'name', 'valueString': 'birthDate'},
        {'name': 'value', 'valueDate': '1930-01-01'},
      ]);
      expect(ops[1], [
        {'name': 'type', 'valueCode': 'insert'},
        {'name': 'path', 'valueString': 'Patient.name'},
        {
          'name': 'value',
          'valueHumanName': {'text': 'x'},
        },
        {'name': 'index', 'valueInteger': 0},
      ]);
      expect(ops[2], [
        {'name': 'type', 'valueCode': 'delete'},
        {'name': 'path', 'valueString': 'Patient.telecom[0]'},
      ]);
      expect(ops[3], [
        {'name': 'type', 'valueCode': 'replace'},
        {'name': 'path', 'valueString': 'Patient.gender'},
        {'name': 'value', 'valueCode': 'female'},
      ]);
      expect(ops[4], [
        {'name': 'type', 'valueCode': 'move'},
        {'name': 'path', 'valueString': 'Patient.name'},
        {'name': 'source', 'valueInteger': 1},
        {'name': 'destination', 'valueInteger': 0},
      ]);
    });

    test('JSON Patch in a Binary for a transaction (R5+)', () {
      // R6 http.html Patch Using JSON Patch: the example's data decodes to
      // [ { "op":"replace", "path":"/active", "value":false } ].
      const example =
          'WyB7ICJvcCI6InJlcGxhY2UiLCAicGF0aCI6Ii9hY3RpdmUiLCAidmFs'
          'dWUiOmZhbHNlIH0gXQ==';
      final binary =
          (PatchBody()..addOperation(PatchOps.replace, '/active', value: false))
              .toBinary();
      expect(binary['resourceType'], 'Binary');
      expect(binary['contentType'], 'application/json-patch+json');
      expect(
        jsonDecode(utf8.decode(base64.decode(binary['data'] as String))),
        jsonDecode(utf8.decode(base64.decode(example))),
      );
    });
  });

  group('delete', () {
    test('conditional: DELETE [base]/[type]?[search parameters]', () async {
      final r = await wire(
        (c) =>
            FhirDeleteRequest(
              base: base,
              resourceType: 'Observation',
              conditions:
                  RestfulParameters()
                    ..add('identifier', 'http://my-lab-system|123'),
              client: c,
            ).sendRequest(),
        status: 204,
      );
      expect(r.method, 'DELETE');
      expect(r.url.path, '/fhir/Observation');
      expect(
        r.url.queryParameters['identifier'],
        'http://my-lab-system|123',
      );
    });

    test('system level: DELETE [base]?[search parameters] (R5+)', () {
      final r = FhirDeleteRequest(
        base: base,
        conditions: RestfulParameters()..add('_tag', 'test'),
      );
      expect(
        r.buildUri().toString(),
        'http://example.org/fhir?_tag=test&_format=json',
      );
    });

    test('If-Match on delete (R6)', () {
      final r = FhirDeleteRequest(
        base: base,
        resourceType: 'Patient',
        id: '1',
        ifMatch: const ETag.version('4'),
      );
      expect(r.buildHeaders()['If-Match'], 'W/"4"');
    });

    test('by id needs a type; needs an id or conditions', () {
      expect(() => FhirDeleteRequest(base: base, id: '1'), throwsArgumentError);
      expect(
        () => FhirDeleteRequest(base: base, resourceType: 'Patient'),
        throwsArgumentError,
      );
    });

    test('delete history (R6): DELETE [base]/[type]/[id]/_history', () async {
      final r = await wire(
        (c) =>
            FhirDeleteHistoryRequest(
              base: base,
              resourceType: 'Patient',
              id: '1',
              client: c,
            ).sendRequest(),
        status: 204,
      );
      expect(r.method, 'DELETE');
      expect(r.url.path, '/fhir/Patient/1/_history');
    });

    test('delete history version (R6): .../_history/[vid]', () {
      final r = FhirDeleteHistoryRequest(
        base: base,
        resourceType: 'Patient',
        id: '1',
        vid: '3',
        ifMatch: const ETag.version('5'),
      );
      expect(r.buildUri().path, '/fhir/Patient/1/_history/3');
      expect(r.buildHeaders()['If-Match'], 'W/"5"');
    });
  });

  group('conditional create', () {
    test('If-None-Exist holds what would follow the ?', () {
      final r = FhirCreateRequest(
        base: base,
        resourceType: 'Observation',
        resource: jsonEncode({'resourceType': 'Observation'}),
        ifNoneExist:
            RestfulParameters()..add('identifier', 'http://my-lab-system|123'),
      );
      final header = r.buildHeaders()['If-None-Exist']!;
      expect(Uri.splitQueryString(header), {
        'identifier': 'http://my-lab-system|123',
      });
    });
  });

  group('conditional read', () {
    test('If-None-Match and If-Modified-Since', () {
      final r = FhirReadRequest(
        base: base,
        resourceType: 'Patient',
        id: '1',
        ifNoneMatch: const ETag.version('23'),
        ifModifiedSince: DateTime.utc(2013, 2, 2, 12, 2, 47),
      );
      expect(r.buildHeaders()['If-None-Match'], 'W/"23"');
      // The date in http.html's Managing Resource Contention example.
      expect(
        r.buildHeaders()['If-Modified-Since'],
        'Sat, 02 Feb 2013 12:02:47 GMT',
      );
    });

    test('a 304 is success', () {
      final results = parseResponse(testModel, http.Response('', 304));
      expect(results.errorOperationOutcomes, isEmpty);
    });
  });

  group('HEAD (Support for HEAD)', () {
    test('read, vread, search, history, capabilities send HEAD', () async {
      final requests = <HeadRequest Function(http.Client)>[
        (c) => FhirReadRequest(
          base: base,
          resourceType: 'Patient',
          id: '1',
          client: c,
        ),
        (c) => FhirVReadRequest(
          base: base,
          resourceType: 'Patient',
          id: '1',
          vid: '2',
          client: c,
        ),
        (c) => FhirSearchRequest(
          base: base,
          resourceType: 'Patient',
          client: c,
        ),
        (c) => FhirHistoryRequest(
          base: base,
          resourceType: 'Patient',
          client: c,
        ),
        (c) => FhirHistoryAllRequest(base: base, client: c),
        (c) => FhirCapabilitiesRequest(base: base, client: c),
        (c) => FhirOperationRequest(
          base: base,
          resourceType: 'Patient',
          operation: 'meta',
          client: c,
        ),
      ];
      for (final make in requests) {
        final r = await wire((c) => make(c).sendHeadRequest());
        expect(r.method, 'HEAD');
        expect(r.body, isEmpty);
      }
    });

    test('HEAD on a POST search is refused', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'Patient',
        usePost: true,
      );
      expect(r.sendHeadRequest, throwsStateError);
    });
  });

  group('Prefer', () {
    test('return=minimal on create', () {
      final r = FhirCreateRequest(
        base: base,
        resourceType: 'Patient',
        resource: jsonEncode({'resourceType': 'Patient'}),
        prefer: const Prefer(returnPreference: PreferReturn.minimal),
      );
      expect(r.buildHeaders()['Prefer'], 'return=minimal');
    });

    test('the three return values', () {
      expect(
        PreferReturn.values.map((p) => p.code),
        ['minimal', 'representation', 'OperationOutcome'],
      );
    });

    test('handling=strict on search', () {
      final r = FhirSearchRequest(
        base: base,
        resourceType: 'Patient',
        prefer: const Prefer(handling: PreferHandling.strict),
      );
      expect(r.buildHeaders()['Prefer'], 'handling=strict');
    });

    test('several preferences in one header (RFC 7240: 1#preference)', () {
      const p = Prefer(
        returnPreference: PreferReturn.representation,
        handling: PreferHandling.lenient,
        respondAsync: true,
      );
      expect(p.value, 'return=representation, handling=lenient, respond-async');
      expect(const Prefer().value, isNull);
    });
  });

  group('client timezone (R5+)', () {
    test('a UTC instant, then with a timezone name', () {
      final t = DateTime.utc(2026, 11, 21, 16, 40, 5);
      expect(clientTimezoneValue(t), '2026-11-21T16:40:05Z');
      expect(
        clientTimezoneValue(t, tzNames: ['Etc/UTC']),
        '2026-11-21T16:40:05Z;;Etc/UTC',
      );
      expect(
        clientTimezoneValue(t, posixTz: 'UTC0'),
        '2026-11-21T16:40:05Z;UTC0',
      );
    });

    test('a local time carries its offset', () {
      final local = DateTime(2026, 11, 21, 9, 5, 7);
      final value = clientTimezoneValue(local);
      expect(
        value,
        matches(RegExp(r'^2026-11-21T09:05:07(Z|[+-]\d{2}:\d{2})$')),
      );
    });

    test('sent on any request', () {
      final r = FhirReadRequest(
        base: base,
        resourceType: 'Patient',
        id: '1',
        clientTimezone: '2026-11-21T16:40:05Z;;Etc/UTC',
      );
      expect(
        r.buildHeaders()[clientTimezoneHeaderName],
        '2026-11-21T16:40:05Z;;Etc/UTC',
      );
    });
  });

  group('response headers', () {
    test('Location, ETag and Last-Modified after a create', () {
      final h = FhirResponseHeaders.fromResponse(
        http.Response(
          '',
          201,
          headers: {
            'location': 'http://example.org/fhir/Patient/123/_history/4',
            'etag': 'W/"4"',
            'last-modified': 'Sat, 02 Feb 2013 12:02:47 GMT',
          },
        ),
      );
      expect(h.locationId, '123');
      expect(h.locationVersionId, '4');
      expect(h.versionId, '4');
      expect(h.lastModified, DateTime.utc(2013, 2, 2, 12, 2, 47));
    });

    test('a relative Location without a version', () {
      final h = FhirResponseHeaders.fromMap({'Location': 'Patient/123'});
      expect(h.locationId, '123');
      expect(h.locationVersionId, isNull);
    });

    test('async: Content-Location, Retry-After, X-Progress', () {
      final h = FhirResponseHeaders.fromMap({
        'Content-Location': 'http://example.org/status/9',
        'Retry-After': '120',
        'X-Progress': 'in progress',
      });
      expect(h.contentLocation, Uri.parse('http://example.org/status/9'));
      expect(h.retryAfterSeconds, 120);
      expect(h.progress, 'in progress');
      final d = FhirResponseHeaders.fromMap({
        'Retry-After': 'Fri, 31 Dec 1999 23:59:59 GMT',
      });
      expect(d.retryAfterDate, DateTime.utc(1999, 12, 31, 23, 59, 59));
    });

    test('ETag forms', () {
      expect(ETag.parse('W/"3141"')?.versionId, '3141');
      expect(ETag.parse('"3141"')?.versionId, '3141');
      expect(ETag.parse('*'), same(ETag.any));
      expect(ETag.parse(null), isNull);
    });
  });

  group('HTTP dates (RFC 7231 §7.1.1.1)', () {
    final t = DateTime.utc(1994, 11, 6, 8, 49, 37);
    test('the three forms, from the RFC', () {
      expect(formatHttpDate(t), 'Sun, 06 Nov 1994 08:49:37 GMT');
      expect(parseHttpDate('Sun, 06 Nov 1994 08:49:37 GMT'), t);
      expect(parseHttpDate('Sunday, 06-Nov-94 08:49:37 GMT'), t);
      expect(parseHttpDate('Sun Nov  6 08:49:37 1994'), t);
      expect(parseHttpDate('not a date'), isNull);
      // Impossible dates are not rolled into real ones.
      expect(parseHttpDate('Sun, 31 Feb 1994 08:49:37 GMT'), isNull);
      expect(parseHttpDate('Sun, 06 Nov 1994 25:49:37 GMT'), isNull);
    });
  });

  group('paging (Paging)', () {
    // The spec's third-page example, in JSON.
    final page = JsonNode.resource({
      'resourceType': 'Bundle',
      'type': 'searchset',
      'link': [
        {
          'relation': 'self',
          'url': 'http://example.org/Patient?name=peter&stateid=23&page=3',
        },
        {
          'relation': 'first',
          'url': 'http://example.org/Patient?name=peter&stateid=23&page=1',
        },
        {
          'relation': 'previous',
          'url': 'http://example.org/Patient?name=peter&stateid=23&page=2',
        },
        {
          'relation': 'next',
          'url': 'http://example.org/Patient?name=peter&stateid=23&page=4',
        },
        {
          'relation': 'last',
          'url': 'http://example.org/Patient?name=peter&stateid=23&page=26',
        },
      ],
    });

    test('each relation', () {
      final pages = {
        BundleLinkRelation.self: '3',
        BundleLinkRelation.first: '1',
        BundleLinkRelation.previous: '2',
        BundleLinkRelation.next: '4',
        BundleLinkRelation.last: '26',
      };
      for (final e in pages.entries) {
        expect(bundleLink(page, e.key)?.queryParameters['page'], e.value);
      }
    });

    test('prev is read as previous; a missing link is null', () {
      final b = JsonNode.resource({
        'resourceType': 'Bundle',
        'link': [
          {'relation': 'prev', 'url': 'http://example.org/p?page=1'},
        ],
      });
      expect(bundleLink(b, BundleLinkRelation.previous)?.query, 'page=1');
      expect(bundleLink(b, BundleLinkRelation.next), isNull);
    });

    test('the next page is a GET of the link exactly as given', () async {
      final next = bundleLink(page, BundleLinkRelation.next)!;
      final r = await wire(
        (c) => FhirUrlRequest(url: next, client: c).sendRequest(),
      );
      expect(r.method, 'GET');
      expect(r.url, next);
    });
  });

  group('operation body', () {
    test('POST a Parameters resource', () async {
      final parameters = {
        'resourceType': 'Parameters',
        'parameter': [
          {'name': 'url', 'valueUri': 'http://hl7.org/fhir/ValueSet/body-site'},
        ],
      };
      final r = await wire(
        (c) =>
            FhirOperationRequest(
              base: base,
              resourceType: 'ValueSet',
              operation: 'expand',
              usePost: true,
              body: jsonEncode(parameters),
              client: c,
            ).sendRequest(),
      );
      expect(r.headers['content-type'], startsWith('application/fhir+json'));
      expect(jsonDecode(r.body), parameters);
      expect(r.url.queryParameters.keys, ['_format']);
    });

    test('a body without usePost is refused', () {
      expect(
        () => FhirOperationRequest(
          base: base,
          operation: 'validate',
          body: jsonEncode({'resourceType': 'Patient'}),
        ),
        throwsArgumentError,
      );
    });
  });

  group('asynchronous request (R5 async-bundle.html)', () {
    test('kick-off, poll, complete, cancel', () async {
      final answers = <http.Response>[
        http.Response(
          '',
          202,
          headers: {'content-location': 'http://example.org/status/9'},
        ),
        http.Response('', 202, headers: {'x-progress': '50%'}),
        http.Response(
          jsonEncode({
            'resourceType': 'Bundle',
            'type': 'batch-response',
            'entry': [
              {
                'response': {'status': '200 OK', 'location': 'Patient/1'},
                'resource': {'resourceType': 'Patient', 'id': '1'},
              },
            ],
          }),
          200,
        ),
        http.Response('', 202),
      ];
      final sent = <http.Request>[];
      final client = MockClient((request) async {
        sent.add(request);
        return answers[sent.length - 1];
      });

      final kickoff =
          await FhirSearchRequest(
            base: base,
            resourceType: 'Patient',
            prefer: const Prefer(respondAsync: true),
            client: client,
          ).sendRequest();
      expect(sent.first.headers['Prefer'], 'respond-async');
      expect(kickoff.statusCode, 202);
      expect(parseResponse(testModel, kickoff).errorOperationOutcomes, isEmpty);
      final status = FhirResponseHeaders.fromResponse(kickoff).contentLocation!;

      final poll = FhirUrlRequest(url: status, client: client);
      final inProgress = await poll.sendRequest();
      expect(FhirResponseHeaders.fromResponse(inProgress).progress, '50%');

      final done = parseResponse(testModel, await poll.sendRequest());
      expect(done.resources.single.fhirType, 'Patient');

      final cancel = await poll.sendDeleteRequest();
      expect(sent.last.method, 'DELETE');
      expect(sent.last.url, status);
      expect(cancel.statusCode, 202);
    });
  });
}
