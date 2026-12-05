import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../data/repositories/category_repository.dart';
import '../models/category_model.dart';
import 'auth_provider.dart';
import 'sync_provider.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  return CategoryRepository();
});

/// Every live category, from one Firestore listener for the whole session.
///
/// Home starts it on launch (through [categoryLookupProvider]), so by the
/// time the add form opens its categories are already in memory — offline
/// too, from Firestore's cache — instead of the form starting a query of its
/// own and showing a progress bar.
final allCategoriesStreamProvider = StreamProvider<List<CategoryModel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(categoryRepositoryProvider).watchCategories(uid);
});

/// The categories of [type] (or all of them, for null), sorted by name.
/// Filtered from [allCategoriesStreamProvider] rather than queried again.
final categoriesStreamProvider =
    Provider.family<AsyncValue<List<CategoryModel>>, TransactionType?>(
        (ref, type) {
  final all = ref.watch(allCategoriesStreamProvider);
  if (type == null) return all;
  return all.whenData(
    (list) => [for (final c in list) if (c.type == type) c],
  );
});

/// Categories keyed by id, so transaction lists can render each row with its
/// own category icon and colour without a lookup per row. Archived categories
/// are absent, and callers fall back to a generic icon for those.
final categoryLookupProvider = Provider<Map<String, CategoryModel>>((ref) {
  final categories =
      ref.watch(categoriesStreamProvider(null)).asData?.value ?? const [];
  return {for (final c in categories) c.id: c};
});

class CategoryActionsNotifier extends Notifier<AsyncValue<void>> {
  late CategoryRepository _repo;
  String? _uid;

  @override
  AsyncValue<void> build() {
    _repo = ref.watch(categoryRepositoryProvider);
    _uid = ref.watch(currentUidProvider);
    return const AsyncData(null);
  }

  Future<bool> addCategory(CategoryModel category) async {
    if (_uid == null) return false;
    state = const AsyncLoading();
    final result = await _repo.addCategory(_uid!, category);
    return result.when(
      success: (_) {
        state = const AsyncData(null);
        return true;
      },
      failure: (f) {
        state = AsyncError(f, StackTrace.current);
        return false;
      },
    );
  }

  Future<bool> updateCategory(CategoryModel category) async {
    if (_uid == null) return false;
    final result = await _repo.updateCategory(_uid!, category);
    return result.isSuccess;
  }

  /// Deletes [category]. Its transactions move to the type's "Other"
  /// category first, so no entry is left pointing at nothing. Returns how
  /// many moved, or null if it failed.
  Future<int?> removeCategory(CategoryModel category) async {
    if (_uid == null || isFallback(category)) return null;
    final transactions = ref.read(offlineTransactionRepositoryProvider);
    final using = transactions
        .currentTransactions()
        .where((t) => t.categoryId == category.id)
        .toList();
    if (using.isNotEmpty) {
      final other = await _repo.findOrCreateFallback(_uid!, category.type);
      final fallback = other.when(success: (c) => c, failure: (_) => null);
      if (fallback == null) return null;
      for (final t in using) {
        await transactions.updateTransaction(
          t.copyWith(categoryId: fallback.id, categoryName: fallback.name),
        );
      }
    }
    final result = await _repo.deleteCategory(_uid!, category.id);
    return result.isSuccess ? using.length : null;
  }

  /// "Other" is where removed categories' entries go, so it stays.
  static bool isFallback(CategoryModel c) =>
      c.name == CategoryRepository.fallbackName;

}

final categoryActionsProvider =
    NotifierProvider<CategoryActionsNotifier, AsyncValue<void>>(
  CategoryActionsNotifier.new,
);
