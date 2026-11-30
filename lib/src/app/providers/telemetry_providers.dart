import 'package:flutter_otel/flutter_otel.dart' show AppEventLogger;
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../../telemetry/breadcrumbs.dart';
import '../../telemetry/telemetry.dart';

/// The breadcrumb trail and the event logger.
List<SingleChildWidget> telemetryProviders(Telemetry telemetry) => [
  Provider<Breadcrumbs>.value(value: telemetry.breadcrumbs()),
  Provider<AppEventLogger>.value(value: telemetry.events()),
];
