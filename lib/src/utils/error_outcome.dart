import 'package:fhir_node/fhir_node.dart';

/// [errorOperationOutcomeJson] built into a resource of [model], through
/// JSON text so a [contained] resource keeps its decimals' exact text
/// (`1.50`), which a map from `toJson()` cannot carry
/// (https://hl7.org/fhir/R4B/datatypes.html#decimal: precision SHALL be
/// preserved). The contained resources' `toJson` runs inside
/// [fhirJsonEncode], where a model's decimal hands back its text.
R errorOutcome<R extends FhirNode>(
  ResourceModel<R> model, {
  String? details,
  String? diagnostics,
  String code = 'invalid',
  List<R> contained = const [],
}) => model.fromJsonText(
  fhirJsonEncode(
    () => errorOperationOutcomeJson(
      details: details,
      diagnostics: diagnostics,
      code: code,
      contained: [for (final r in contained) model.toJson(r)],
    ),
  ),
);
