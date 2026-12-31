import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/constants/firestore_paths.dart';
import '../models/company_billing_config_model.dart';
import '../models/customer_billing_model.dart';
import '../models/invoice_model.dart';
import '../models/invoice_payment_model.dart';
import '../models/quotation_model.dart';
import '../services/invoice_number_service.dart';

class BillingRepository {
  final FirebaseFirestore _firestore;
  final String? orgId;
  final InvoiceNumberService _numberService;

  BillingRepository({
    FirebaseFirestore? firestore,
    this.orgId,
    InvoiceNumberService? numberService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _numberService = numberService ??
            InvoiceNumberService(firestore: firestore, orgId: orgId);

  String _requireOrgId() {
    if (orgId == null || orgId!.trim().isEmpty) {
      throw StateError('Organization ID is required for billing operations.');
    }
    return orgId!.trim();
  }

  String _invoicesPath() => FirestorePaths.invoicesCollection(_requireOrgId());

  String _quotationsPath() => FirestorePaths.quotationsCollection(_requireOrgId());

  String _customersPath() => FirestorePaths.billingCustomersCollection(_requireOrgId());

  String _billingConfigDocPath() => FirestorePaths.billingConfigDoc(_requireOrgId());

  // ==================== INVOICES ====================

  Stream<List<InvoiceModel>> streamInvoices({
    int limit = 100,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    Query<Map<String, dynamic>> query = _firestore
        .collection(_invoicesPath())
        .orderBy('invoiceDate', descending: true);

    if (startDate != null) {
      final startOfDay = DateTime(startDate.year, startDate.month, startDate.day);
      query = query.where(
        'invoiceDate',
        isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay),
      );
    }
    if (endDate != null) {
      final endOfDay = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999);
      query = query.where(
        'invoiceDate',
        isLessThanOrEqualTo: Timestamp.fromDate(endOfDay),
      );
    }

    return query.limit(limit).snapshots().map((snapshot) => snapshot.docs
        .map((doc) => InvoiceModel.fromMap(doc.data(), doc.id))
        .toList());
  }

  Future<InvoiceModel?> getInvoice(String invoiceId) async {
    final doc = await _firestore.collection(_invoicesPath()).doc(invoiceId).get();
    if (!doc.exists || doc.data() == null) return null;
    return InvoiceModel.fromMap(doc.data()!, doc.id);
  }

  /// Creates a new invoice. Generates a sequential invoice number only when issuing.
  Future<String> createInvoice(InvoiceModel invoice, {required String userId}) async {
    final docRef = _firestore.collection(_invoicesPath()).doc();
    String finalInvoiceNumber = invoice.invoiceNumber;

    final needsNumber = finalInvoiceNumber.isEmpty ||
        finalInvoiceNumber.toUpperCase() == 'DRAFT' ||
        finalInvoiceNumber.startsWith('PREVIEW');

    if (invoice.isIssued && needsNumber) {
      finalInvoiceNumber = await _numberService.generateNextInvoiceNumber(
        date: invoice.invoiceDate,
      );
    } else if (invoice.isDraft && needsNumber) {
      finalInvoiceNumber = 'DRAFT';
    }

    final toSave = invoice.copyWith(
      id: docRef.id,
      invoiceNumber: finalInvoiceNumber,
      createdBy: userId,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      outstandingAmount: invoice.grandTotal - invoice.totalPaid,
    );

    await docRef.set(toSave.toMap());
    return docRef.id;
  }

  /// Updates an existing draft invoice atomically so concurrent edits or cancellations cannot race.
  /// Assigns a sequential invoice number atomically when transitioning from DRAFT to ISSUED.
  Future<void> updateDraftInvoice(InvoiceModel invoice, {required String userId}) async {
    final org = _requireOrgId();
    final docRef = _firestore.collection(_invoicesPath()).doc(invoice.id);
    final fy = InvoiceNumberService.getFinancialYear(invoice.invoiceDate);
    final counterRef = _firestore
        .collection(FirestorePaths.invoiceCountersCollection(org))
        .doc('FY_$fy');

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(docRef);
      if (!snapshot.exists) {
        throw Exception('Invoice ${invoice.id} not found.');
      }

      final existingStatus = snapshot.data()?['status'] as String? ??
          snapshot.data()?['invoiceStatus'] as String?;
      if (existingStatus != null &&
          existingStatus.toUpperCase() != 'DRAFT') {
        throw Exception('Only draft invoices can be edited directly.');
      }

      String finalInvoiceNumber = invoice.invoiceNumber;
      final needsNumber = finalInvoiceNumber.isEmpty ||
          finalInvoiceNumber.toUpperCase() == 'DRAFT' ||
          finalInvoiceNumber.startsWith('PREVIEW');

      if (invoice.isIssued && needsNumber) {
        final counterSnap = await transaction.get(counterRef);
        int nextSeq = 1;
        if (counterSnap.exists && counterSnap.data() != null) {
          nextSeq = (counterSnap.data()!['lastSequence'] as int? ?? 0) + 1;
          transaction.update(counterRef, {
            'lastSequence': nextSeq,
            'financialYear': fy,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else {
          transaction.set(counterRef, {
            'lastSequence': nextSeq,
            'financialYear': fy,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        finalInvoiceNumber = 'UT/$fy/${nextSeq.toString().padLeft(4, '0')}';
      } else if (invoice.isDraft && needsNumber) {
        finalInvoiceNumber = 'DRAFT';
      }

      final toSave = invoice.copyWith(
        invoiceNumber: finalInvoiceNumber,
        updatedAt: DateTime.now(),
        outstandingAmount: invoice.grandTotal - invoice.totalPaid,
      );

      transaction.update(docRef, toSave.toMap());
    });
  }

  /// Cancels an issued invoice with an audit reason
  Future<void> cancelInvoice({
    required String invoiceId,
    required String reason,
    required String userId,
  }) async {
    final docRef = _firestore.collection(_invoicesPath()).doc(invoiceId);
    await docRef.update({
      'status': 'CANCELLED',
      'cancellationReason': reason,
      'cancelledAt': FieldValue.serverTimestamp(),
      'cancelledBy': userId,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes draft invoice permanently inside a transaction (allowed only for drafts).
  Future<void> deleteDraftInvoice(String invoiceId) async {
    final docRef = _firestore.collection(_invoicesPath()).doc(invoiceId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(docRef);
      if (!snapshot.exists) {
        throw Exception('Invoice $invoiceId not found.');
      }
      if (snapshot.data()?['status'] == 'DRAFT' ||
          snapshot.data()?['invoiceStatus'] == 'DRAFT') {
        transaction.delete(docRef);
      } else {
        throw Exception('Only draft invoices can be deleted.');
      }
    });
  }

  // ==================== PAYMENTS ====================

  Stream<List<InvoicePaymentModel>> streamPayments(String invoiceId, {int limit = 50}) {
    return _firestore
        .collection(_invoicesPath())
        .doc(invoiceId)
        .collection('payments')
        .orderBy('paymentDate', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => InvoicePaymentModel.fromMap(doc.data(), doc.id))
            .toList());
  }

  Future<void> recordPayment({
    required String invoiceId,
    required InvoicePaymentModel payment,
    required String userId,
  }) async {
    if (payment.amount <= 0) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }

    final invoiceRef = _firestore.collection(_invoicesPath()).doc(invoiceId);
    final paymentRef = invoiceRef.collection('payments').doc();

    await _firestore.runTransaction((transaction) async {
      final invoiceDoc = await transaction.get(invoiceRef);
      if (!invoiceDoc.exists || invoiceDoc.data() == null) {
        throw Exception('Invoice $invoiceId does not exist.');
      }

      final data = invoiceDoc.data()!;
      final status = (data['status'] as String? ?? 'DRAFT').toUpperCase();
      if (status == 'CANCELLED' || status == 'DRAFT') {
        throw Exception('Payments can only be recorded on issued invoices.');
      }

      final grandTotal = (data['grandTotal'] as num?)?.toDouble() ?? 0.0;
      final currentPaid = (data['totalPaid'] as num?)?.toDouble() ?? 0.0;
      final remaining = max(0.0, grandTotal - currentPaid);
      if (payment.amount > remaining + 0.01) {
        throw Exception('Payment exceeds remaining balance (${remaining.toStringAsFixed(2)}).');
      }

      final newTotalPaid = currentPaid + payment.amount;
      final newOutstanding = max(0.0, grandTotal - newTotalPaid);

      String newPaymentStatus;
      if (newOutstanding <= 0.01) {
        newPaymentStatus = 'PAID';
      } else if (newTotalPaid > 0) {
        newPaymentStatus = 'PARTIAL';
      } else {
        newPaymentStatus = 'PENDING';
      }

      final paymentData = payment.copyWith(
        id: paymentRef.id,
        invoiceId: invoiceId,
        recordedBy: userId,
        createdAt: DateTime.now(),
      );

      transaction.set(paymentRef, paymentData.toMap());
      transaction.update(invoiceRef, {
        'totalPaid': newTotalPaid,
        'outstandingAmount': newOutstanding,
        'paymentStatus': newPaymentStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // ==================== CUSTOMERS ====================

  Stream<List<CustomerBillingModel>> streamCustomers({int limit = 200}) {
    return _firestore
        .collection(_customersPath())
        .orderBy('customerName')
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => CustomerBillingModel.fromMap(doc.data(), doc.id))
            .toList());
  }

  Future<void> saveCustomer(CustomerBillingModel customer) async {
    final docRef = customer.id.isNotEmpty
        ? _firestore.collection(_customersPath()).doc(customer.id)
        : _firestore.collection(_customersPath()).doc();

    await docRef.set(customer.copyWith(id: docRef.id).toMap(), SetOptions(merge: true));
  }

  // ==================== COMPANY CONFIG ====================

  Future<CompanyBillingConfigModel> getCompanyBillingConfig() async {
    final doc = await _firestore.doc(_billingConfigDocPath()).get();

    if (doc.exists && doc.data() != null) {
      return CompanyBillingConfigModel.fromMap(doc.data()!);
    }
    return CompanyBillingConfigModel.defaultConfig();
  }

  Future<void> saveCompanyBillingConfig(CompanyBillingConfigModel config) async {
    await _firestore
        .doc(_billingConfigDocPath())
        .set(config.toMap(), SetOptions(merge: true));
  }

  // ==================== QUOTATIONS ====================

  Stream<List<QuotationModel>> streamQuotations({int limit = 100}) {
    return _firestore
        .collection(_quotationsPath())
        .orderBy('quotationDate', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => QuotationModel.fromMap(doc.data(), doc.id))
            .toList());
  }

  Future<QuotationModel?> getQuotation(String quotationId) async {
    final doc = await _firestore.collection(_quotationsPath()).doc(quotationId).get();
    if (!doc.exists || doc.data() == null) return null;
    return QuotationModel.fromMap(doc.data()!, doc.id);
  }

  Future<String> createQuotation(
    QuotationModel quotation, {
    required String userId,
    required String userName,
  }) async {
    final docRef = _firestore.collection(_quotationsPath()).doc();
    String qNumber = quotation.quotationNumber;

    final needsNumber = qNumber.isEmpty ||
        qNumber.toUpperCase() == 'DRAFT' ||
        qNumber.startsWith('PREVIEW');

    if (!quotation.isDraft && needsNumber) {
      qNumber = await _numberService.generateNextInvoiceNumber(
        prefix: 'QT',
        counterDocPrefix: 'QT_FY',
        date: quotation.quotationDate,
      );
    } else if (quotation.isDraft && needsNumber) {
      qNumber = 'DRAFT';
    }

    final toSave = quotation.copyWith(
      id: docRef.id,
      quotationNumber: qNumber,
      createdByUid: userId,
      createdByName: userName,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await docRef.set(toSave.toMap());
    return docRef.id;
  }

  Future<void> updateQuotation(QuotationModel quotation) async {
    final docRef = _firestore.collection(_quotationsPath()).doc(quotation.id);
    String qNumber = quotation.quotationNumber;
    final needsNumber = qNumber.isEmpty ||
        qNumber.toUpperCase() == 'DRAFT' ||
        qNumber.startsWith('PREVIEW');

    if (!quotation.isDraft && needsNumber) {
      qNumber = await _numberService.generateNextInvoiceNumber(
        prefix: 'QT',
        counterDocPrefix: 'QT_FY',
        date: quotation.quotationDate,
      );
    }

    await docRef.update(
      quotation.copyWith(quotationNumber: qNumber, updatedAt: DateTime.now()).toMap(),
    );
  }

  Future<void> updateQuotationStatus(String quotationId, String newStatus) async {
    await _firestore.collection(_quotationsPath()).doc(quotationId).update({
      'status': newStatus.toUpperCase(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteDraftQuotation(String quotationId) async {
    final docRef = _firestore.collection(_quotationsPath()).doc(quotationId);
    final snap = await docRef.get();
    if (!snap.exists) return;
    if ((snap.data()?['status'] as String? ?? '').toUpperCase() != 'DRAFT') {
      throw Exception('Only draft quotations can be deleted.');
    }
    await docRef.delete();
  }

  Future<void> deleteQuotation(String quotationId) async {
    final docRef = _firestore.collection(_quotationsPath()).doc(quotationId);
    final snap = await docRef.get();
    if (!snap.exists) return;
    if ((snap.data()?['status'] as String? ?? '').toUpperCase() == 'CONVERTED') {
      throw Exception('Converted quotations cannot be deleted.');
    }
    await docRef.delete();
  }

  /// Converts an approved/sent quotation into a Draft GST Invoice and marks the quotation CONVERTED.
  Future<String> convertQuotationToInvoice(
    QuotationModel quotation, {
    required String userId,
    required String userName,
  }) async {
    final fy = InvoiceNumberService.getFinancialYear(DateTime.now());
    final invoice = InvoiceModel(
      id: '',
      invoiceNumber: 'DRAFT',
      financialYear: fy,
      status: 'DRAFT',
      paymentStatus: 'UNPAID',
      invoiceDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 30)),
      paymentTerms: quotation.paymentTerms,
      referenceNo: quotation.quotationNumber,
      referenceDate: quotation.quotationDate,
      termsOfDelivery: quotation.deliverySchedule,
      companyDetails: quotation.companyDetails,
      customerId: quotation.customerId,
      customerDetails: quotation.customerDetails,
      items: quotation.items,
      totalQuantity: quotation.totalQuantity,
      taxableAmount: quotation.taxableAmount,
      cgstAmount: quotation.cgstAmount,
      sgstAmount: quotation.sgstAmount,
      igstAmount: quotation.igstAmount,
      totalTaxAmount: quotation.totalTaxAmount,
      otherCharges: quotation.otherCharges,
      roundOff: quotation.roundOff,
      grandTotal: quotation.grandTotal,
      amountInWords: quotation.amountInWords,
      isInterState: quotation.isInterState,
      createdByUid: userId,
      createdByName: userName,
    );

    final invoiceId = await createInvoice(invoice, userId: userId);

    await _firestore.collection(_quotationsPath()).doc(quotation.id).update({
      'status': 'CONVERTED',
      'convertedInvoiceId': invoiceId,
      'convertedInvoiceNumber': 'DRAFT',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return invoiceId;
  }
}
