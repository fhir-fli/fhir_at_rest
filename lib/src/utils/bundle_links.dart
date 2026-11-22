import 'package:fhir_node/fhir_node.dart';

/// The page links of a searchset or history Bundle.
///
/// http.html Paging (R4B 3.1.0.14, R5 3.2.0.16, R6 build 3.2.0.16, read
/// verbatim 2026-11-21): the links are `self`, `first`, `previous`, `next`
/// and `last`; "The links in the search are opaque to the client, have no
/// dictated structure, and only the server understands them. The client
/// must use the server supplied links in order to traverse the pages"; and
/// "the follow up page requests will be made via GET requests". Follow a
/// link with `FhirUrlRequest`, which sends the URL exactly as given.
enum BundleLinkRelation {
  /// The page this Bundle is.
  self('self'),

  /// The first page.
  first('first'),

  /// The page before. R6 Paging Best Practices also names it "prev", which
  /// [bundleLink] accepts.
  previous('previous'),

  /// The page after.
  next('next'),

  /// The last page.
  last('last');

  const BundleLinkRelation(this.code);

  /// `Bundle.link.relation`.
  final String code;
}

/// The URL of [bundle]'s link with [relation], or null when the Bundle has
/// none (R6 Paging Best Practices: servers "SHOULD NOT include a next link
/// when the server knows there are no more results"). A relative URL is
/// resolved against [base] when one is given.
Uri? bundleLink(FhirNode bundle, BundleLinkRelation relation, {Uri? base}) {
  final codes =
      relation == BundleLinkRelation.previous
          ? const {'previous', 'prev'}
          : {relation.code};
  for (final link in bundle.getChildrenByName('link')) {
    final rel = link.getChildByName('relation')?.primitiveValue;
    if (!codes.contains(rel)) continue;
    final url = link.getChildByName('url')?.primitiveValue;
    if (url is! String || url.isEmpty) continue;
    final uri = Uri.tryParse(url);
    if (uri == null) continue;
    return base == null || uri.hasScheme ? uri : base.resolveUri(uri);
  }
  return null;
}
