import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:unity/core/constants/firestore_paths.dart';
import 'package:unity/core/errors/app_exceptions.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Repository for managing the factory product and parts catalog.
class ProductRepository {
  final FirebaseFirestore firestore;

  ProductRepository({required this.firestore});

  /// Real-time stream of products in [orgId] (bounded by [limit]).
  Stream<List<ProductModel>> getProductsStream(String orgId, {int limit = 200}) {
    return firestore
        .collection(FirestorePaths.productsCollection(orgId))
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => ProductModel.fromFirestore(doc))
          .toList()
        ..sort((a, b) => a.partCode.toLowerCase().compareTo(b.partCode.toLowerCase()));
    });
  }

  /// Adds a new product / part definition to Firestore.
  Future<void> createProduct(String orgId, ProductModel product) async {
    try {
      final docRef = firestore.collection(FirestorePaths.productsCollection(orgId)).doc();
      await docRef.set(product.toMap());
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to create product: ${e.message}', code: e.code);
    }
  }

  /// Updates an existing product definition.
  Future<void> updateProduct(String orgId, ProductModel product) async {
    try {
      await firestore
          .collection(FirestorePaths.productsCollection(orgId))
          .doc(product.id)
          .update(product.toMap());
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update product: ${e.message}', code: e.code);
    }
  }

  /// Toggles product active status.
  Future<void> toggleProductStatus(String orgId, String productId, bool isActive) async {
    try {
      await firestore
          .collection(FirestorePaths.productsCollection(orgId))
          .doc(productId)
          .update({
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to toggle product status: ${e.message}', code: e.code);
    }
  }

  /// Permanently deletes a product and all related work orders (including `- Mod N` batches).
  /// Returns the number of related work orders deleted.
  Future<int> deleteProduct(String orgId, ProductModel product) async {
    try {
      final targets = <String>{
        product.name.trim().toLowerCase(),
        product.partCode.trim().toLowerCase(),
      }..removeWhere((s) => s.isEmpty);

      final ordersSnap = await firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .get();

      final toDelete = <DocumentReference>[];
      for (final doc in ordersSnap.docs) {
        final rawName = (doc.data()['productName'] as String? ?? '').trim();
        final baseLower = ProductionOrder.baseProductName(rawName).toLowerCase();
        if (targets.contains(baseLower)) {
          toDelete.add(doc.reference);
        }
      }

      final deletedOrdersCount = toDelete.length;
      toDelete.add(
        firestore.collection(FirestorePaths.productsCollection(orgId)).doc(product.id),
      );

      for (var i = 0; i < toDelete.length; i += 450) {
        final batch = firestore.batch();
        final end = (i + 450 < toDelete.length) ? i + 450 : toDelete.length;
        for (var j = i; j < end; j++) {
          batch.delete(toDelete[j]);
        }
        await batch.commit();
      }
      return deletedOrdersCount;
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to delete product: ${e.message}', code: e.code);
    }
  }
}
