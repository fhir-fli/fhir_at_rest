/// The values of the `_summary` parameter.
///
/// The set is closed and the same in every version: http.html read, read
/// verbatim 2026-11-21 in R4B, R5 and the R6 build, says `_summary` "can have
/// the values true, false, text, count and data". The meanings below are
/// from hl7.org/fhir/R4B/search.html, Summary.
enum Summary {
  /// Return a limited subset of elements from the resource: the supported
  /// elements marked as "summary" in the base definition
  /// (ElementDefinition.isSummary).
  true_,

  /// Return all parts of the resource(s).
  false_,

  /// Return only the "text" element, the "id" element, the "meta" element,
  /// and only top-level mandatory elements.
  text,

  /// Search only: just return a count of the matching resources, without
  /// returning the actual matches.
  count,

  /// Remove the text element.
  data;

  @override
  String toString() {
    switch (this) {
      case Summary.true_:
        return 'true';
      case Summary.false_:
        return 'false';
      case Summary.text:
        return 'text';
      case Summary.count:
        return 'count';
      case Summary.data:
        return 'data';
    }
  }
}
