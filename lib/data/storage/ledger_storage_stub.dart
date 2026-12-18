import 'package:capsule_ledger/data/storage/ledger_storage.dart';

/// Fallback stub returning an in-memory [LedgerStorage].
LedgerStorage createPlatformLedgerStorage() => MemoryLedgerStorage();
