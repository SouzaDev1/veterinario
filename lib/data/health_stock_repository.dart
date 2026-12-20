import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../core/reproduction/protocol_schedule.dart';
import 'veterinary_repository.dart';

class StockItemRecord {
  const StockItemRecord({
    required this.id,
    required this.farmId,
    required this.farmName,
    required this.productName,
    required this.category,
    required this.unit,
    required this.quantityOnHand,
    required this.minimumQuantity,
  });

  final String id;
  final String farmId;
  final String farmName;
  final String productName;
  final String category;
  final String unit;
  final double quantityOnHand;
  final double minimumQuantity;

  bool get isLow => quantityOnHand < minimumQuantity;

  factory StockItemRecord.fromRow(Map<String, Object?> row) => StockItemRecord(
        id: row['id']! as String,
        farmId: row['farm_id']! as String,
        farmName: row['farm_name']! as String,
        productName: row['product_name']! as String,
        category: row['category']! as String,
        unit: row['unit']! as String,
        quantityOnHand: (row['quantity_on_hand']! as num).toDouble(),
        minimumQuantity: (row['minimum_quantity']! as num).toDouble(),
      );
}

class TreatmentRecord {
  const TreatmentRecord({
    required this.id,
    required this.animalId,
    required this.earTag,
    required this.farmName,
    required this.product,
    required this.dose,
    required this.route,
    required this.treatedOn,
    required this.milkReleaseOn,
    required this.meatReleaseOn,
    required this.milkWithdrawalDays,
    required this.meatWithdrawalDays,
    this.notes,
  });

  final String id;
  final String animalId;
  final String earTag;
  final String farmName;
  final String product;
  final String dose;
  final String route;
  final DateTime treatedOn;
  final DateTime milkReleaseOn;
  final DateTime meatReleaseOn;
  final int milkWithdrawalDays;
  final int meatWithdrawalDays;
  final String? notes;

  factory TreatmentRecord.fromRow(Map<String, Object?> row) =>
      TreatmentRecord(
        id: row['id']! as String,
        animalId: row['animal_id']! as String,
        earTag: row['ear_tag']! as String,
        farmName: row['farm_name']! as String,
        product: row['product']! as String,
        dose: row['dose']! as String,
        route: row['route']! as String,
        treatedOn: DateTime.parse(row['treated_on']! as String),
        milkReleaseOn: DateTime.parse(row['milk_release_on']! as String),
        meatReleaseOn: DateTime.parse(row['meat_release_on']! as String),
        milkWithdrawalDays: row['milk_withdrawal_days']! as int,
        meatWithdrawalDays: row['meat_withdrawal_days']! as int,
        notes: row['notes'] as String?,
      );
}

class HealthStockRepository {
  HealthStockRepository(this._database);

  final Database _database;

  Future<List<StockItemRecord>> getStock({String? farmId}) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) return [];
    final rows = await _database.rawQuery(
      '''
      SELECT s.id, s.farm_id, f.name AS farm_name, s.product_name,
             s.category, s.unit, s.quantity_on_hand, s.minimum_quantity
      FROM stock_items s
      JOIN farms f ON f.id = s.farm_id
      WHERE f.veterinarian_id = ? AND f.archived_at IS NULL
        AND (? IS NULL OR s.farm_id = ?)
      ORDER BY f.name COLLATE NOCASE, s.product_name COLLATE NOCASE
      ''',
      [profile.id, farmId, farmId],
    );
    return rows.map(StockItemRecord.fromRow).toList();
  }

  Future<List<StockItemRecord>> getLowStockItems() async =>
      (await getStock()).where((item) => item.isLow).toList();

  Future<void> addStockItem({
    required String farmId,
    required String productName,
    required String category,
    required String unit,
    required double quantityOnHand,
    required double minimumQuantity,
  }) async {
    final product = productName.trim();
    final cleanCategory = category.trim();
    final cleanUnit = unit.trim();
    _validateQuantity(quantityOnHand, 'quantityOnHand');
    _validateQuantity(minimumQuantity, 'minimumQuantity');
    if (product.isEmpty || cleanCategory.isEmpty || cleanUnit.isEmpty) {
      throw ArgumentError('Produto, categoria e unidade são obrigatórios.');
    }

    final profile = await _requireProfile();
    await _database.transaction((transaction) async {
      await _requireFarm(transaction, farmId, profile.id);
      final duplicate = await transaction.query(
        'stock_items',
        columns: ['id'],
        where: 'farm_id = ? AND product_name = ? COLLATE NOCASE',
        whereArgs: [farmId, product],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw StateError('Esse produto já existe no estoque da fazenda.');
      }

      final itemId = newRecordId();
      await transaction.insert('stock_items', {
        'id': itemId,
        'farm_id': farmId,
        'product_name': product,
        'category': cleanCategory,
        'unit': cleanUnit,
        'quantity_on_hand': quantityOnHand,
        'minimum_quantity': minimumQuantity,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (quantityOnHand > 0) {
        await transaction.insert('stock_movements', {
          'id': newRecordId(),
          'stock_item_id': itemId,
          'quantity_delta': quantityOnHand,
          'reason': 'Estoque inicial',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    });
  }

  Future<void> adjustStock({
    required String stockItemId,
    required double quantityDelta,
    required String reason,
  }) async {
    _validateQuantity(quantityDelta.abs(), 'quantityDelta');
    final cleanReason = reason.trim();
    if (quantityDelta == 0 || cleanReason.isEmpty) {
      throw ArgumentError('Informe uma quantidade diferente de zero e o motivo.');
    }

    final profile = await _requireProfile();
    await _database.transaction((transaction) async {
      final rows = await transaction.rawQuery(
        '''
        SELECT s.quantity_on_hand
        FROM stock_items s JOIN farms f ON f.id = s.farm_id
        WHERE s.id = ? AND f.veterinarian_id = ? AND f.archived_at IS NULL
        ''',
        [stockItemId, profile.id],
      );
      if (rows.isEmpty) throw StateError('Produto não encontrado no estoque.');
      final current = (rows.single['quantity_on_hand']! as num).toDouble();
      final updated = current + quantityDelta;
      if (updated < 0) {
        throw StateError('A baixa excede a quantidade disponível.');
      }
      await transaction.update(
        'stock_items',
        {'quantity_on_hand': updated},
        where: 'id = ?',
        whereArgs: [stockItemId],
      );
      await transaction.insert('stock_movements', {
        'id': newRecordId(),
        'stock_item_id': stockItemId,
        'quantity_delta': quantityDelta,
        'reason': cleanReason,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<String> addTreatment({
    required String animalId,
    required String product,
    required String dose,
    required String route,
    required int milkWithdrawalDays,
    required int meatWithdrawalDays,
    required DateTime treatedOn,
    String? stockItemId,
    double? quantityUsed,
    String? notes,
  }) async {
    final cleanProduct = product.trim();
    final cleanDose = dose.trim();
    final cleanRoute = route.trim();
    if (cleanProduct.isEmpty || cleanDose.isEmpty || cleanRoute.isEmpty) {
      throw ArgumentError('Produto, dose e via são obrigatórios.');
    }
    if (milkWithdrawalDays < 0 || meatWithdrawalDays < 0) {
      throw ArgumentError('Carências não podem ser negativas.');
    }
    if (stockItemId != null) {
      if (quantityUsed == null || quantityUsed <= 0) {
        throw ArgumentError('Informe a quantidade retirada do estoque.');
      }
      _validateQuantity(quantityUsed, 'quantityUsed');
    } else if (quantityUsed != null) {
      if (quantityUsed <= 0) {
        throw ArgumentError('A quantidade usada deve ser maior que zero.');
      }
      _validateQuantity(quantityUsed, 'quantityUsed');
    }

    final profile = await _requireProfile();
    final treatmentId = newRecordId();
    final treatedDate = calendarDate(treatedOn);
    final milkRelease = treatedDate.add(Duration(days: milkWithdrawalDays));
    final meatRelease = treatedDate.add(Duration(days: meatWithdrawalDays));
    await _database.transaction((transaction) async {
      final animalRows = await transaction.rawQuery(
        '''
        SELECT a.farm_id
        FROM animals a JOIN farms f ON f.id = a.farm_id
        WHERE a.id = ? AND a.archived_at IS NULL
          AND f.archived_at IS NULL AND f.veterinarian_id = ?
        ''',
        [animalId, profile.id],
      );
      if (animalRows.isEmpty) {
        throw StateError('Animal não encontrado neste cadastro.');
      }

      if (stockItemId != null) {
        final stockRows = await transaction.query(
          'stock_items',
          columns: ['product_name'],
          where: 'id = ? AND farm_id = ?',
          whereArgs: [stockItemId, animalRows.single['farm_id']],
          limit: 1,
        );
        if (stockRows.isEmpty) {
          throw StateError('Selecione um produto do estoque da fazenda do animal.');
        }
        final stockProduct = stockRows.single['product_name']! as String;
        if (stockProduct.toLowerCase() != cleanProduct.toLowerCase()) {
          throw ArgumentError(
            'O produto do tratamento deve corresponder ao item do estoque.',
          );
        }
      }

      await transaction.insert('treatments', {
        'id': treatmentId,
        'animal_id': animalId,
        'stock_item_id': stockItemId,
        'product': cleanProduct,
        'dose': cleanDose,
        'route': cleanRoute,
        'quantity_used': quantityUsed,
        'milk_withdrawal_days': milkWithdrawalDays,
        'meat_withdrawal_days': meatWithdrawalDays,
        'treated_on': _dateString(treatedDate),
        'milk_release_on': _dateString(milkRelease),
        'meat_release_on': _dateString(meatRelease),
        'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (stockItemId != null) {
        await consumeStockItem(
          executor: transaction,
          farmId: animalRows.single['farm_id']! as String,
          stockItemId: stockItemId,
          quantity: quantityUsed!,
          reason: 'Tratamento $cleanProduct',
          treatmentId: treatmentId,
        );
      }
    });
    return treatmentId;
  }

  Future<List<TreatmentRecord>> getTreatments({
    String? animalId,
    DateTime? throughDate,
  }) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) return [];
    final cutoff = throughDate == null ? null : _dateString(throughDate);
    final rows = await _database.rawQuery(
      '''
      SELECT t.id, t.animal_id, a.ear_tag, f.name AS farm_name, t.product,
             t.dose, t.route, t.treated_on, t.milk_release_on,
             t.meat_release_on, t.milk_withdrawal_days,
             t.meat_withdrawal_days, t.notes
      FROM treatments t
      JOIN animals a ON a.id = t.animal_id
      JOIN farms f ON f.id = a.farm_id
      WHERE f.veterinarian_id = ?
        AND (? IS NULL OR t.animal_id = ?)
        AND (? IS NULL OR t.treated_on <= ?)
      ORDER BY t.treated_on DESC, t.created_at DESC
      ''',
      [profile.id, animalId, animalId, cutoff, cutoff],
    );
    return rows.map(TreatmentRecord.fromRow).toList();
  }

  Future<VeterinarianProfile> _requireProfile() async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    return profile;
  }

  Future<void> _requireFarm(
    Transaction transaction,
    String farmId,
    String veterinarianId,
  ) async {
    final farms = await transaction.query(
      'farms',
      columns: ['id'],
      where: 'id = ? AND veterinarian_id = ? AND archived_at IS NULL',
      whereArgs: [farmId, veterinarianId],
      limit: 1,
    );
    if (farms.isEmpty) throw StateError('Fazenda não encontrada neste cadastro.');
  }
}

Future<void> consumeStockItem({
  required DatabaseExecutor executor,
  required String farmId,
  required String stockItemId,
  required double quantity,
  required String reason,
  String? treatmentId,
  String? protocolStepId,
  String? inseminationId,
}) async {
  _validateQuantity(quantity, 'quantity');
  final cleanReason = reason.trim();
  if (quantity == 0 || cleanReason.isEmpty) {
    throw ArgumentError('Informe uma quantidade e o motivo da baixa.');
  }
  if (protocolStepId != null && inseminationId != null) {
    throw ArgumentError('Vincule a baixa a uma única etapa reprodutiva.');
  }

  final rows = await executor.rawQuery(
    '''
    SELECT s.quantity_on_hand
    FROM stock_items s
    JOIN farms f ON f.id = s.farm_id
    WHERE s.id = ? AND s.farm_id = ? AND f.archived_at IS NULL
    ''',
    [stockItemId, farmId],
  );
  if (rows.isEmpty) {
    throw StateError('O produto não pertence ao estoque da fazenda.');
  }
  final current = (rows.single['quantity_on_hand']! as num).toDouble();
  if (current < quantity) {
    throw StateError('Estoque insuficiente para registrar o consumo.');
  }
  final updated = await executor.update(
    'stock_items',
    {'quantity_on_hand': current - quantity},
    where: 'id = ? AND quantity_on_hand >= ?',
    whereArgs: [stockItemId, quantity],
  );
  if (updated != 1) {
    throw StateError('O estoque mudou; atualize os dados e tente novamente.');
  }
  await executor.insert('stock_movements', {
    'id': newRecordId(),
    'stock_item_id': stockItemId,
    'quantity_delta': -quantity,
    'reason': cleanReason,
    'treatment_id': treatmentId,
    'protocol_step_id': protocolStepId,
    'insemination_id': inseminationId,
    'created_at': DateTime.now().toUtc().toIso8601String(),
  });
}

void _validateQuantity(double quantity, String name) {
  if (!quantity.isFinite || quantity < 0) {
    throw ArgumentError.value(quantity, name, 'Informe uma quantidade válida.');
  }
}

String _dateString(DateTime date) {
  final day = calendarDate(date);
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
