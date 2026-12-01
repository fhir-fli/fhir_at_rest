# fhir_at_rest

A client for the FHIR [RESTful API](https://hl7.org/fhir/http.html) that
works with every FHIR version. It builds and sends the requests, and sorts
what the server answers.

FHIR® is the registered trademark of HL7 and is used with the permission of
HL7. Use of the FHIR trademark does not constitute endorsement of this
product by HL7.

Most apps depend on a version's binding instead of this package directly:
[fhir_r4_at_rest](https://pub.dev/packages/fhir_r4_at_rest) (R4B),
[fhir_r5_at_rest](https://pub.dev/packages/fhir_r5_at_rest) or
[fhir_r6_at_rest](https://pub.dev/packages/fhir_r6_at_rest). A binding
re-exports this package and adds that version's typed search builders
(`SearchPatient().family(...)`) and typed response parsing.

Resources go in as JSON text (`resource.toJsonString()`), and requests ask
for `application/fhir+json`. Text, not a map: a Dart map holds a decimal as
a `double`, so `1.50` would be sent as `1.5`, and FHIR requires decimal
precision be kept ([datatypes.html#decimal](https://hl7.org/fhir/R4B/datatypes.html#decimal)).
Responses are read the same way: the version's model parses the body text.

## Say Hello!

I'd love to hear from you if you're working in this space. You can email me
at <grey@fhirfli.dev>, or
[join our Slack](https://join.slack.com/t/fhir-fli/shared_invite/zt-ofv2cycm-9yjdMj8a~zXp7nDBeB_sNQ).

## Interactions

Every request takes `base`, optional `headers`, general `parameters`
(`_format`, `_pretty`, `_summary`, `_elements`), `prefer`, `clientTimezone`
and an `http.Client`. Send it with `sendRequest()`; anything that is a GET
can also be sent with `sendHeadRequest()`.

| Interaction | Request |
|---|---|
| read, conditional read | `FhirReadRequest(resourceType:, id:, ifNoneMatch:, ifModifiedSince:)` |
| vread | `FhirVReadRequest(resourceType:, id:, vid:)` |
| update, conditional update | `FhirUpdateRequest(resourceType:, resource:, id: or conditions:, ifMatch:, ifNoneMatch:)` |
| patch, conditional patch | `FhirPatchRequest(resourceType:, patchBody:, id: or conditions:, ifMatch:)` |
| delete, conditional delete | `FhirDeleteRequest(resourceType:, id: or conditions:, ifMatch:)` |
| delete history (R6) | `FhirDeleteHistoryRequest(resourceType:, id:, vid:)` |
| create, conditional create | `FhirCreateRequest(resourceType:, resource:, ifNoneExist:)` |
| search: type, system, compartment | `FhirSearchRequest(resourceType: 'Patient' or 'All', search:, compartment:, usePost:)` |
| history: instance, type | `FhirHistoryRequest(resourceType:, id:)` |
| history: system | `FhirHistoryAllRequest()` |
| capabilities | `FhirCapabilitiesRequest(mode:)` |
| batch, transaction | `FhirBatchRequest(bundle:)`, `FhirTransactionRequest(bundle:)` |
| operation | `FhirOperationRequest(operation:, resourceType:, id:, usePost:, body:)` |
| a server's own URL (next page, async status) | `FhirUrlRequest(url:)` |

```dart
final base = Uri.parse('https://hapi.fhir.org/baseR4');

// GET [base]/Patient/123
final read = await FhirReadRequest(
  base: base,
  resourceType: 'Patient',
  id: '123',
).sendRequest();

// GET [base]/Observation?code=http://loinc.org|2951-2&date=ge2024-01-01
final search = await FhirSearchRequest(
  base: base,
  resourceType: 'Observation',
  search: RestfulParameters()
    ..add('code', 'http://loinc.org|2951-2')
    ..add('date', 'ge2024-01-01'),
).sendRequest();
```

Names and values are percent-encoded for you. Escape FHIR's own separators
in a literal value yourself, as search.html says: `\,` `\|` `\$` `\\`.

### Search by POST, and in a compartment

`usePost: true` posts to `.../_search` with the parameters as
`application/x-www-form-urlencoded` form data.

```dart
// GET [base]/Patient/123/Observation?code=2951-2
FhirSearchRequest(
  base: base,
  resourceType: 'Observation',
  compartment: const FhirCompartment('Patient', '123'),
  search: RestfulParameters()..add('code', '2951-2'),
);

// POST [base]/Patient/123/_search  (every type in the compartment)
FhirSearchRequest(
  base: base,
  resourceType: 'All',
  compartment: const FhirCompartment('Patient', '123'),
  usePost: true,
);
```

### Conditional create, update, patch and delete

```dart
// POST [base]/Observation, If-None-Exist: identifier=...
FhirCreateRequest(
  base: base,
  resourceType: 'Observation',
  resource: observation.toJsonString(),
  ifNoneExist: RestfulParameters()
    ..add('identifier', 'http://my-lab-system|123'),
);

// PUT [base]/Observation?identifier=...
FhirUpdateRequest(
  base: base,
  resourceType: 'Observation',
  resource: observation.toJsonString(),
  conditions: RestfulParameters()
    ..add('identifier', 'http://my-lab-system|123'),
);

// PUT [base]/Patient/f001, If-Match: W/"23"  (version-aware update)
FhirUpdateRequest(
  base: base,
  resourceType: 'Patient',
  id: 'f001',
  resource: patient.toJsonString(),
  ifMatch: const ETag.version('23'),
);
```

### Patch

A JSON Patch (`PatchBody`) or a FHIRPath Patch (`FhirPathPatch`); each is
sent with its own Content-Type.

```dart
FhirPatchRequest(
  base: base,
  resourceType: 'Patient',
  id: '123',
  patchBody: PatchBody()
    ..addOperation(PatchOps.test, '/active', value: true)
    ..addOperation(PatchOps.replace, '/active', value: false),
);

FhirPatchRequest(
  base: base,
  resourceType: 'Patient',
  id: '123',
  patchBody: FhirPathPatch()
    ..add('Patient', 'birthDate', {'valueDate': '1930-01-01'}),
);
```

### Operations

```dart
// GET [base]/ValueSet/$expand?url=...
FhirOperationRequest(
  base: base,
  resourceType: 'ValueSet',
  operation: 'expand',
  parameters: RestfulParameters()
    ..add('url', 'http://hl7.org/fhir/ValueSet/body-site'),
);

// POST [base]/ValueSet/$expand with a Parameters resource
FhirOperationRequest(
  base: base,
  resourceType: 'ValueSet',
  operation: 'expand',
  usePost: true,
  body: parameters.toJsonString(),
);
```

### Paging

```dart
final next = bundleLink(bundle, BundleLinkRelation.next);
if (next != null) {
  final page = await FhirUrlRequest(url: next).sendRequest();
}
```

### Headers

* `Prefer(returnPreference: PreferReturn.minimal)`, `Prefer(handling:
  PreferHandling.strict)`, `Prefer(respondAsync: true)`.
* `clientTimezone: clientTimezoneValue(DateTime.now(), tzNames:
  ['America/New_York'])` (R5 and R6 say clients SHOULD send it).
* What the server sent back: `FhirResponseHeaders.fromResponse(response)`
  gives `location`, `locationId`, `locationVersionId`, `versionId` (from the
  ETag), `lastModified`, `contentLocation`, `retryAfterSeconds`,
  `retryAfterDate` and `progress`.

### Asynchronous requests (R5 and later)

```dart
final kickoff = await FhirSearchRequest(
  base: base,
  resourceType: 'Patient',
  prefer: const Prefer(respondAsync: true),
).sendRequest();                                   // 202 Accepted
final status = FhirResponseHeaders.fromResponse(kickoff).contentLocation!;
final poll = FhirUrlRequest(url: status);
final answer = await poll.sendRequest();           // 202 until done, then 200
await poll.sendDeleteRequest();                    // or cancel
```

## Responses

`parseResponse(model, response)` sorts an answer into `resources`,
`informationOperationOutcomes` and `errorOperationOutcomes`. Bundles are
opened; a body that is not a resource, or an error status, becomes an error
OperationOutcome. A non-error answer with no body (204, 304, 202,
`return=minimal`, HEAD) is success with nothing in it. The bindings supply
the model, so there it is `parseResponse(response)`.

## Version differences

The library builds every interaction for every version. Some exist only in
later versions, and a server that lacks one answers with an error:

* R5 and later: POST search at system and compartment level, system-level
  conditional delete, `If-None-Match` on conditional update, history
  `_sort`, asynchronous requests, client timezone, JSON Patch in a
  transaction.
* R6: delete history and delete history version, `If-Match` on deletes.
