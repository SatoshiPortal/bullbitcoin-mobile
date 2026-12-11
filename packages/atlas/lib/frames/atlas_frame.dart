import 'package:atlas/atlas_entry.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the frame of one manifest entry.
///
/// The frame receives its own record, so a page frame can resolve the path
/// parameters of the entry it is mounted at and a fixed frame can ignore it.
/// Frames are keyed by [AtlasEntry.id] in `atlasFrames`.
typedef AtlasFrameBuilder = Widget Function(AtlasEntry entry);
