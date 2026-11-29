import 'package:flutter/widgets.dart';
import 'package:flutter_otel/flutter_otel.dart' show AppEventLogger;
import 'package:provider/provider.dart';

import '../../telemetry/breadcrumbs.dart';

/// The telemetry an artifact surface may record into.
typedef ArtifactTelemetry = ({Breadcrumbs crumbs, AppEventLogger events});

/// What is provided above the chat, or nothing when telemetry is off. A
/// missing provider is the normal case in tests and the catalog, and telemetry
/// must never take a screen down, so both lookups fall back.
ArtifactTelemetry artifactTelemetryOf(BuildContext context) {
  var crumbs = Breadcrumbs.none;
  var events = _noop;
  try {
    crumbs = context.read<Breadcrumbs>();
  } on ProviderNotFoundException {
    // Telemetry is off.
  }
  try {
    events = context.read<AppEventLogger>();
  } on ProviderNotFoundException {
    // Telemetry is off.
  }
  return (crumbs: crumbs, events: events);
}

void _noop(String name, [Map<String, Object> attributes = const {}]) {}
