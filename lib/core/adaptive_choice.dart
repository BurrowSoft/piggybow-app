import 'package:flutter/foundation.dart';

/// The smallest shared scale at which a row of choices stays a pill of
/// segments; below it, the choices show as chips at full size.
const minPillScale = 0.75;

/// Tests only: every row a pill, to read the scale it draws at.
@visibleForTesting
bool debugForcePill = false;
