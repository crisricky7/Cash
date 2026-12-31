import 'dart:convert';
import 'dart:math';

import 'models.dart';
import 'storage.dart';

/// Un identificador que se crea en el dispositivo, para que el servidor reconozca un movimiento repetido.
String newMovementId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Lo último que respondió el servidor, para abrir la app sin conexión.
class HouseholdSnapshot {
  final DateTime savedAt;
  final Map<String, dynamic> data;
  const HouseholdSnapshot(this.savedAt, this.data);

  static String _key(String userId) => 'cash_snapshot_v1_$userId';

  static HouseholdSnapshot? load(String userId) {
    final raw = globalPrefs.getString(_key(userId));
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return HouseholdSnapshot(DateTime.parse(json['savedAt']), json['data']);
  }

  Future<void> save(String userId) => globalPrefs.setString(_key(userId),
      jsonEncode({'savedAt': savedAt.toIso8601String(), 'data': data}));

  static Future<void> clear(String userId) => globalPrefs.remove(_key(userId));
}

/// Un movimiento anotado que todavía no confirma el servidor.
class PendingMovement {
  final TxItem movement;
  final String path;
  final Map<String, dynamic> body;
  final DateTime createdAt;
  final String? error;

  /// El servidor ya lo tiene, pero lo que se muestra es anterior.
  final bool isSent;

  /// Se intentó enviar, así que el servidor puede tenerlo aunque no haya respondido.
  final bool wasTried;

  /// La persona lo eliminó, pero falta confirmar que el servidor no lo tenga.
  final bool isDeleted;

  PendingMovement(this.movement, this.path, this.body,
      {DateTime? createdAt,
      this.error,
      this.isSent = false,
      this.wasTried = false,
      this.isDeleted = false})
      : createdAt = createdAt ?? DateTime.now();

  String get id => movement.id;

  PendingMovement withError(String error) =>
      PendingMovement(movement, path, body,
          createdAt: createdAt, error: error, wasTried: true);

  PendingMovement asTried() => PendingMovement(movement, path, body,
      createdAt: createdAt, error: error, wasTried: true);

  PendingMovement asDeleted() => PendingMovement(movement, path, body,
      createdAt: createdAt, wasTried: true, isDeleted: true);

  PendingMovement asSent() =>
      PendingMovement(movement, path, body, createdAt: createdAt, isSent: true);

  TxItem get shown => TxItem(
        id: id,
        description: movement.description,
        amount: movement.amount,
        type: movement.type,
        categoryName: movement.categoryName,
        accountName: movement.accountName,
        destinationAccountName: movement.destinationAccountName,
        memberName: movement.memberName,
        memberId: movement.memberId,
        date: movement.date,
        billId: movement.billId,
        isPending: !isSent,
        isExtra: true,
        sendError: error,
      );
}

/// Cada movimiento tiene su propia clave, así dos pestañas abiertas no se pisan la lista.
class PendingQueue {
  static String _prefix(String userId) => 'cash_pending_v1_${userId}_';

  static List<PendingMovement> load(String userId) => [
        for (final key in globalPrefs.getKeys())
          if (key.startsWith(_prefix(userId)))
            _read(jsonDecode(globalPrefs.getString(key)!))
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  static PendingMovement _read(Map<String, dynamic> json) => PendingMovement(
        TxItem.fromJson(json['movement']),
        json['path'],
        json['body'],
        createdAt: DateTime.parse(json['createdAt']),
        error: json['error'],
        isSent: json['isSent'],
        wasTried: json['wasTried'],
        isDeleted: json['isDeleted'],
      );

  static PendingMovement? find(String userId, String id) {
    final raw = globalPrefs.getString('${_prefix(userId)}$id');
    return raw == null ? null : _read(jsonDecode(raw));
  }

  static Future<void> save(String userId, PendingMovement item) =>
      globalPrefs.setString(
          '${_prefix(userId)}${item.id}',
          jsonEncode({
            'movement': item.movement.toJson(),
            'path': item.path,
            'body': item.body,
            'createdAt': item.createdAt.toIso8601String(),
            'error': item.error,
            'isSent': item.isSent,
            'wasTried': item.wasTried,
            'isDeleted': item.isDeleted,
          }));

  static Future<void> remove(String userId, String id) =>
      globalPrefs.remove('${_prefix(userId)}$id');

  static Future<void> clear(String userId) async {
    for (final item in load(userId)) {
      await remove(userId, item.id);
    }
  }
}
