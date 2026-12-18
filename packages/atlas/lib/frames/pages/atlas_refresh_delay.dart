/// Leave enough time to see one full cycle of the fixture's refresh animation.
Future<void> simulateAtlasRefresh() =>
    Future<void>.delayed(const Duration(milliseconds: 1500));
