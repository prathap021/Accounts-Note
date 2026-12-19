import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/result.dart';
import 'queued_write.dart';
import '../../models/category_model.dart';

class CategoryRepository {
  final FirebaseFirestore _firestore;
  CategoryRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _firestore.collection(FirestorePaths.categories(uid));

  Stream<List<CategoryModel>> watchCategories(String uid, {TransactionType? type}) {
    Query<Map<String, dynamic>> query = _col(uid).where('isArchived', isEqualTo: false);
    if (type != null) {
      query = query.where('type', isEqualTo: type.name);
    }
    return query.snapshots().map(
          (snap) => snap.docs.map(CategoryModel.fromDoc).toList()
            ..sort((a, b) => a.name.compareTo(b.name)),
        );
  }

  Future<Result<CategoryModel>> addCategory(String uid, CategoryModel category) async {
    try {
      final ref = _col(uid).doc();
      await commitOrQueue(ref.set(category.toMap()));
      return Result.success(
        CategoryModel(
          id: ref.id,
          name: category.name,
          icon: category.icon,
          color: category.color,
          type: category.type,
          createdAt: category.createdAt,
        ),
      );
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  Future<Result<void>> updateCategory(String uid, CategoryModel category) async {
    try {
      await commitOrQueue(
          _col(uid).doc(category.id).update(category.toMap()));
      return Result.success(null);
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// The name every type's catch-all category has. Transactions from a
  /// deleted category move here, so it can never be deleted itself.
  static const fallbackName = 'Other';

  /// The "Other" category of [type], created if the user has none.
  Future<Result<CategoryModel>> findOrCreateFallback(
    String uid,
    TransactionType type,
  ) async {
    try {
      final query = _col(uid)
          .where('type', isEqualTo: type.name)
          .where('name', isEqualTo: fallbackName)
          .limit(1);
      // The device's copy first, so this answers at once offline; the server
      // only when the cache has nothing, and not for long.
      var snap = await query.get(const GetOptions(source: Source.cache));
      if (snap.docs.isEmpty) {
        try {
          snap = await query.get().timeout(kWriteAckTimeout);
        } on TimeoutException {
          // Offline with nothing cached: create one below.
        }
      }
      if (snap.docs.isNotEmpty) {
        final doc = snap.docs.first;
        if (doc.data()['isArchived'] == true) {
          await commitOrQueue(doc.reference.update({'isArchived': false}));
        }
        return Result.success(CategoryModel.fromDoc(doc));
      }
      return await addCategory(
        uid,
        CategoryModel(
          id: '',
          name: fallbackName,
          icon: 'category',
          color: 0xFF757575,
          type: type,
          isDefault: true,
          createdAt: DateTime.now(),
        ),
      );
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  Future<Result<void>> deleteCategory(String uid, String categoryId) async {
    try {
      await commitOrQueue(_col(uid).doc(categoryId).delete());
      return Result.success(null);
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }
}
