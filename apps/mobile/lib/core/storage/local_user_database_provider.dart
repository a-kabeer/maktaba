import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/core/identity/db_identity.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:path_provider/path_provider.dart';

/// Opens the Guest database in the app's private support directory.
/// Authenticated sessions continue using this same database until Gate 1 passes.
final localUserDatabaseProvider = FutureProvider<LocalUserDatabase>((
  ref,
) async {
  final supportDirectory = await getApplicationSupportDirectory();
  final usersDirectory = Directory(
    '${supportDirectory.path}${Platform.pathSeparator}users',
  );
  await usersDirectory.create(recursive: true);

  final database = LocalUserDatabase.open(
    '${usersDirectory.path}${Platform.pathSeparator}user_data_guest.db',
    context: const GuestSessionContext(),
  );
  ref.onDispose(database.close);
  return database;
});
