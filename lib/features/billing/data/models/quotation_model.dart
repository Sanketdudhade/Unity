import 'package:cloud_firestore/cloud_firestore.dart';
import 'company_billing_config_model.dart';
import 'customer_billing_model.dart';
import 'invoice_item_model.dart';

/// Customer Quotation / Estimate model reusing Billing company, customer, and GST line-item models.
class QuotationModel {
  final String id;
  final String quotationNumber;
  final String financialYear;
  final int sequenceNumber;
  final String status; // 'DRAFT', 'SENT', 'APPROVED', 'REJECTED', 'CONVERTED'
  final DateTime quotationDate;
  final DateTime? validUntil;
  final String referenceNo;
  final String subject;
  final String deliverySchedule;
  final String paymentTerms;
  final String termsAndConditions;
  final CompanyBillingConfigModel companyDetails;
  final String? customerId;
  final CustomerBillingModel customerDetails;
  final List<InvoiceItemModel> items;
  final double totalQuantity;
  final double taxableAmount;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final double totalTaxAmount;
  final double otherCharges;
  final double roundOff;
  final double grandTotal;
  final String amountInWords;
  final bool isInterState;
  final String? convertedInvoiceId;
  final String? convertedInvoiceNumber;
  final String createdByUid;
  final String createdByName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  QuotationModel({
    required this.id,
    required this.quotationNumber,
    required this.financialYear,
    this.sequenceNumber = 1,
    String status = 'DRAFT',
    required this.quotationDate,
    this.validUntil,
    this.referenceNo = '',
    this.subject = '',
    this.deliverySchedule = '2-4 Weeks from PO',
    this.paymentTerms = '50% Advance, 50% Against Delivery',
    this.termsAndConditions = '',
    CompanyBillingConfigModel? companyDetails,
    this.customerId,
    CustomerBillingModel? customerDetails,
    this.items = const [],
    this.totalQuantity = 0.0,
    this.taxableAmount = 0.0,
    this.cgstAmount = 0.0,
    this.sgstAmount = 0.0,
    this.igstAmount = 0.0,
    this.totalTaxAmount = 0.0,
    this.otherCharges = 0.0,
    this.roundOff = 0.0,
    required this.grandTotal,
    this.amountInWords = '',
    this.isInterState = false,
    this.convertedInvoiceId,
    this.convertedInvoiceNumber,
    this.createdByUid = '',
    this.createdByName = 'Admin',
    this.createdAt,
    this.updatedAt,
  })  : status = status.toUpperCase(),
        companyDetails = companyDetails ?? CompanyBillingConfigModel.defaultConfig(),
        customerDetails = customerDetails ??
            const CustomerBillingModel(id: '', customerName: '');

  bool get isDraft => status == 'DRAFT';
  bool get isSent => status == 'SENT';
  bool get isApproved => status == 'APPROVED';
  bool get isRejected => status == 'REJECTED';
  bool get isConverted => status == 'CONVERTED';

  bool get isExpired {
    if (validUntil == null || isConverted || isRejected || isApproved) return false;
    final end = DateTime(validUntil!.year, validUntil!.month, validUntil!.day, 23, 59, 59, 999);
    return DateTime.now().isAfter(end);
  }

  factory QuotationModel.fromMap(Map<String, dynamic> data, String id) {
    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    final rawItems = data['items'] as List<dynamic>? ?? [];
    return QuotationModel(
      id: id,
      quotationNumber: data['quotationNumber'] as String? ?? 'DRAFT',
      financialYear: data['financialYear'] as String? ?? '',
      sequenceNumber: (data['sequenceNumber'] as num?)?.toInt() ?? 1,
      status: (data['status'] as String? ?? 'DRAFT').toUpperCase(),
      quotationDate: parseDate(data['quotationDate']) ?? DateTime.now(),
      validUntil: parseDate(data['validUntil']),
      referenceNo: data['referenceNo'] as String? ?? '',
      subject: data['subject'] as String? ?? '',
      deliverySchedule: data['deliverySchedule'] as String? ?? '',
      paymentTerms: data['paymentTerms'] as String? ?? '',
      termsAndConditions: data['termsAndConditions'] as String? ?? '',
      companyDetails: data['companyDetails'] != null
          ? CompanyBillingConfigModel.fromMap(Map<String, dynamic>.from(data['companyDetails'] as Map))
          : CompanyBillingConfigModel.defaultConfig(),
      customerId: data['customerId'] as String?,
      customerDetails: data['customerDetails'] != null
          ? CustomerBillingModel.fromMap(
              Map<String, dynamic>.from(data['customerDetails'] as Map),
              data['customerId'] as String? ?? '',
            )
          : const CustomerBillingModel(id: '', customerName: ''),
      items: rawItems
          .map((e) => InvoiceItemModel.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      totalQuantity: (data['totalQuantity'] as num?)?.toDouble() ?? 0.0,
      taxableAmount: (data['taxableAmount'] as num?)?.toDouble() ?? 0.0,
      cgstAmount: (data['cgstAmount'] as num?)?.toDouble() ?? 0.0,
      sgstAmount: (data['sgstAmount'] as num?)?.toDouble() ?? 0.0,
      igstAmount: (data['igstAmount'] as num?)?.toDouble() ?? 0.0,
      totalTaxAmount: (data['totalTaxAmount'] as num?)?.toDouble() ?? 0.0,
      otherCharges: (data['otherCharges'] as num?)?.toDouble() ?? 0.0,
      roundOff: (data['roundOff'] as num?)?.toDouble() ?? 0.0,
      grandTotal: (data['grandTotal'] as num?)?.toDouble() ?? 0.0,
      amountInWords: data['amountInWords'] as String? ?? '',
      isInterState: data['isInterState'] as bool? ?? false,
      convertedInvoiceId: data['convertedInvoiceId'] as String?,
      convertedInvoiceNumber: data['convertedInvoiceNumber'] as String?,
      createdByUid: data['createdByUid'] as String? ?? '',
      createdByName: data['createdByName'] as String? ?? 'Admin',
      createdAt: parseDate(data['createdAt']),
      updatedAt: parseDate(data['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'quotationNumber': quotationNumber.trim(),
      'financialYear': financialYear.trim(),
      'sequenceNumber': sequenceNumber,
      'status': status.toUpperCase(),
      'quotationDate': Timestamp.fromDate(quotationDate),
      'validUntil': validUntil != null ? Timestamp.fromDate(validUntil!) : null,
      'referenceNo': referenceNo.trim(),
      'subject': subject.trim(),
      'deliverySchedule': deliverySchedule.trim(),
      'paymentTerms': paymentTerms.trim(),
      'termsAndConditions': termsAndConditions.trim(),
      'companyDetails': companyDetails.toMap(),
      'customerId': customerId,
      'customerDetails': customerDetails.toMap(),
      'items': items.map((e) => e.toMap()).toList(),
      'totalQuantity': totalQuantity,
      'taxableAmount': taxableAmount,
      'cgstAmount': cgstAmount,
      'sgstAmount': sgstAmount,
      'igstAmount': igstAmount,
      'totalTaxAmount': totalTaxAmount,
      'otherCharges': otherCharges,
      'roundOff': roundOff,
      'grandTotal': grandTotal,
      'amountInWords': amountInWords.trim(),
      'isInterState': isInterState,
      'convertedInvoiceId': convertedInvoiceId,
      'convertedInvoiceNumber': convertedInvoiceNumber,
      'createdByUid': createdByUid,
      'createdByName': createdByName,
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  QuotationModel copyWith({
    String? id,
    String? quotationNumber,
    String? financialYear,
    int? sequenceNumber,
    String? status,
    DateTime? quotationDate,
    DateTime? validUntil,
    String? referenceNo,
    String? subject,
    String? deliverySchedule,
    String? paymentTerms,
    String? termsAndConditions,
    CompanyBillingConfigModel? companyDetails,
    String? customerId,
    CustomerBillingModel? customerDetails,
    List<InvoiceItemModel>? items,
    double? totalQuantity,
    double? taxableAmount,
    double? cgstAmount,
    double? sgstAmount,
    double? igstAmount,
    double? totalTaxAmount,
    double? otherCharges,
    double? roundOff,
    double? grandTotal,
    String? amountInWords,
    bool? isInterState,
    String? convertedInvoiceId,
    String? convertedInvoiceNumber,
    String? createdByUid,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return QuotationModel(
      id: id ?? this.id,
      quotationNumber: quotationNumber ?? this.quotationNumber,
      financialYear: financialYear ?? this.financialYear,
      sequenceNumber: sequenceNumber ?? this.sequenceNumber,
      status: status ?? this.status,
      quotationDate: quotationDate ?? this.quotationDate,
      validUntil: validUntil ?? this.validUntil,
      referenceNo: referenceNo ?? this.referenceNo,
      subject: subject ?? this.subject,
      deliverySchedule: deliverySchedule ?? this.deliverySchedule,
      paymentTerms: paymentTerms ?? this.paymentTerms,
      termsAndConditions: termsAndConditions ?? this.termsAndConditions,
      companyDetails: companyDetails ?? this.companyDetails,
      customerId: customerId ?? this.customerId,
      customerDetails: customerDetails ?? this.customerDetails,
      items: items ?? this.items,
      totalQuantity: totalQuantity ?? this.totalQuantity,
      taxableAmount: taxableAmount ?? this.taxableAmount,
      cgstAmount: cgstAmount ?? this.cgstAmount,
      sgstAmount: sgstAmount ?? this.sgstAmount,
      igstAmount: igstAmount ?? this.igstAmount,
      totalTaxAmount: totalTaxAmount ?? this.totalTaxAmount,
      otherCharges: otherCharges ?? this.otherCharges,
      roundOff: roundOff ?? this.roundOff,
      grandTotal: grandTotal ?? this.grandTotal,
      amountInWords: amountInWords ?? this.amountInWords,
      isInterState: isInterState ?? this.isInterState,
      convertedInvoiceId: convertedInvoiceId ?? this.convertedInvoiceId,
      convertedInvoiceNumber: convertedInvoiceNumber ?? this.convertedInvoiceNumber,
      createdByUid: createdByUid ?? this.createdByUid,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
