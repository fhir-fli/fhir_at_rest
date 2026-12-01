// A resource crosses fhir_at_rest as JSON text, so a decimal keeps its exact
// text. https://hl7.org/fhir/R4B/datatypes.html#decimal (read 2026-11-29),
// verbatim: "Implementations SHALL handle decimal values in ways that
// preserve and respect the precision of the value as represented for
// presentation purposes". End-to-end checks with a real model are in the
// fhir_r4/r5/r6_at_rest bindings.
import 'package:fhir_at_rest/fhir_at_rest.dart';
import 'package:fhir_node/fhir_node.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'support/test_model.dart';

/// Records the text it is handed, and writes a decimal the way a model
/// does: its exact text inside fhirJsonEncode, a double outside.
class _RecordingModel extends TestModel {
  final List<String> texts = [];

  @override
  JsonNode fromJsonText(String json) {
    texts.add(json);
    return super.fromJsonText(json);
  }

  @override
  Map<String, dynamic> toJson(JsonNode resource) => {
    ...resource.json,
    'value': fhirJsonKeepsNumberText ? const FhirJsonNumber('1.50') : 1.5,
  };
}

const _observation =
    '{"resourceType":"Observation","valueQuantity":{"value":1.50}}';
const _bundle =
    '{"resourceType":"Bundle","type":"transaction","entry":[{"resource":'
    '$_observation,"request":{"method":"POST","url":"Observation"}}]}';

void main() {
  final base = Uri.parse('http://example.org/fhir');

  test('create sends the resource text as given', () {
    final r = FhirCreateRequest(
      base: base,
      resourceType: 'Observation',
      resource: _observation,
    );
    expect(r.buildBody(), _observation);
  });

  test('update sends the resource text as given', () {
    final r = FhirUpdateRequest(
      base: base,
      resourceType: 'Observation',
      id: '1',
      resource: _observation,
    );
    expect(r.buildBody(), _observation);
  });

  test('transaction and batch send the Bundle text as given', () {
    expect(
      FhirTransactionRequest(base: base, bundle: _bundle).buildBody(),
      _bundle,
    );
    final batch = _bundle.replaceFirst('transaction', 'batch');
    expect(FhirBatchRequest(base: base, bundle: batch).buildBody(), batch);
  });

  test('a Bundle that is not JSON is refused before sending', () {
    expect(
      () => FhirTransactionRequest(base: base, bundle: '{').buildBody(),
      throwsFormatException,
    );
    expect(
      () => FhirTransactionRequest(base: base, bundle: '[]').buildBody(),
      throwsFormatException,
    );
  });

  test('an operation sends its body text as given', () {
    const parameters =
        '{"resourceType":"Parameters","parameter":'
        '[{"name":"x","valueDecimal":0.010}]}';
    final r = FhirOperationRequest(
      base: base,
      operation: 'op',
      usePost: true,
      body: parameters,
    );
    expect(r.buildBody(), parameters);
  });

  test('parseResponse hands the model the body text', () {
    final model = _RecordingModel();
    parseResponse(model, http.Response(_observation, 200));
    expect(model.texts, [_observation]);
  });

  test('a patch value given as a FhirJsonNumber is sent as its text', () {
    final jsonPatch =
        PatchBody()..addOperation(
          PatchOps.replace,
          '/valueQuantity/value',
          value: const FhirJsonNumber('1.50'),
        );
    expect(jsonPatch.toJson(), contains('"value":1.50'));
    final fhirPathPatch =
        FhirPathPatch()..replace('Observation.valueQuantity.value', {
          'valueDecimal': const FhirJsonNumber('0.010'),
        });
    expect(fhirPathPatch.toJson(), contains('"valueDecimal":0.010'));
  });

  test('a resource contained in an error outcome keeps its decimals', () {
    final model = _RecordingModel();
    final results = parseResponse(model, http.Response(_observation, 404));
    expect(results.errorOperationOutcomes, hasLength(1));
    expect(model.texts.last, contains('"value":1.50'));
  });
}
