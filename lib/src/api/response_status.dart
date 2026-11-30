/// The HTTP status of a response, recorded before its body is decoded.
///
/// A request that carries one of these in its [RequestOptions.extra] lets the
/// managed client see a 401 even when the body stream fails, and lets the
/// caller tell a refusal from a lost answer after a retry.
class ResponseStatus {
  int? value;
}

/// The [RequestOptions.extra] key of a [ResponseStatus].
const kResponseStatusExtra = 'hermes_response_status';
