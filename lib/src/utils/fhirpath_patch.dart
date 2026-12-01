import 'package:fhir_at_rest/src/utils/patch_body.dart';
import 'package:fhir_node/fhir_node.dart';

/// A FHIRPath Patch: a Parameters resource of operations.
///
/// fhirpatch.html (hl7.org/fhir/R4B/fhirpatch.html and R5, read verbatim
/// 2026-11-21; the operations and the format are the same in both): "Each
/// operation is a Parameter named "operation"", with parts `type` (code),
/// `path` (string), `name` (string), `value` (*), `index` (integer),
/// `source` (integer) and `destination` (integer), and the five types add,
/// insert, delete, replace and move. Sent "with FHIR Content Type"
/// (http.html patch).
///
/// A [value] is the rest of the `value` part after its name: a typed value
/// such as `{'valueDate': '1930-01-01'}`, or, for anonymous types
/// (fhirpatch.html, Anonymous Types: "instead of providing a value, a set
/// of parts that are values are provided"), `{'part': [...]}`.
class FhirPathPatch implements FhirPatch {
  final List<Map<String, dynamic>> _operations = [];

  @override
  String get contentType => 'application/fhir+json';

  /// add: "The content will be appended to the element identified in the
  /// path, using the name specified."
  void add(String path, String name, Map<String, dynamic> value) =>
      _op('add', path, name: name, value: value);

  /// insert: "The content will be inserted into the nominated list at the
  /// index specified (0 based)."
  void insert(String path, Map<String, dynamic> value, int index) =>
      _op('insert', path, value: value, index: index);

  /// delete: "Only a single element can be deleted".
  void delete(String path) => _op('delete', path);

  /// replace: the element at [path] with [value].
  void replace(String path, Map<String, dynamic> value) =>
      _op('replace', path, value: value);

  /// move: "Move an element within a single list", from list index
  /// [source] to [destination].
  void move(String path, int source, int destination) =>
      _op('move', path, source: source, destination: destination);

  void _op(
    String type,
    String path, {
    String? name,
    Map<String, dynamic>? value,
    int? index,
    int? source,
    int? destination,
  }) => _operations.add({
    'name': 'operation',
    'part': [
      {'name': 'type', 'valueCode': type},
      {'name': 'path', 'valueString': path},
      if (name != null) {'name': 'name', 'valueString': name},
      if (value != null) {'name': 'value', ...value},
      if (index != null) {'name': 'index', 'valueInteger': index},
      if (source != null) {'name': 'source', 'valueInteger': source},
      if (destination != null)
        {'name': 'destination', 'valueInteger': destination},
    ],
  });

  /// The Parameters resource.
  Map<String, dynamic> toParameters() => {
    'resourceType': 'Parameters',
    'parameter': [..._operations],
  };

  @override
  String toJson() => fhirJsonEncode(toParameters);
}
