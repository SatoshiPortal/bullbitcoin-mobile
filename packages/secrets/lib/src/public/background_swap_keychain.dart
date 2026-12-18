import 'package:secrets/src/public/keychains.dart';

/// The headless swap claim task's view of the swap keychain: it reads a
/// swap's own stored secrets and the Boltz server credentials, never the swap
/// master key or its index, and writes nothing. Like every owner keychain it
/// needs no session.
SwapKeychain backgroundSwapKeychain() => SwapKeychain.background();
