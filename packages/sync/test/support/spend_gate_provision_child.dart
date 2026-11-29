import 'dart:io';

import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';

Future<void> main(List<String> args) async {
  final root = args[0];
  final count = int.parse(args[1]);
  stdout.writeln('start');
  await stdout.flush();
  for (var index = 0; index < count; index++) {
    SpendGateStoreDatasource.provision('$root/s$index/spend_gate.sqlite');
  }
  stdout.writeln('done');
  await stdout.flush();
  await stdin.drain<void>();
}
