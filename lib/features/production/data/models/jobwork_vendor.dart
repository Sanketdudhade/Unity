class MgRate {
  final String grade;
  final double milling;
  final double grinding;
  const MgRate(this.grade, this.milling, this.grinding);

  // Rupees per square mm, per operation, from PO 345/2026-27.
  static const otherDefault = .004;
  static const defaults = [MgRate('MS', .003, .003)];

  static String normalize(String grade) => grade.trim().toUpperCase().replaceAll(' ', '');

  bool get valid =>
      normalize(grade).isNotEmpty &&
      milling.isFinite &&
      grinding.isFinite &&
      milling >= 0 &&
      grinding >= 0 &&
      (milling + grinding) > 0;

  Map<String, dynamic> toMap() => {'grade': normalize(grade), 'milling': milling, 'grinding': grinding};

  static List<MgRate> decode(dynamic value) => [
    for (final row in (value as List? ?? const []))
      MgRate(
        normalize(row['grade'] as String),
        (row['milling'] as num).toDouble(),
        (row['grinding'] as num).toDouble(),
      ),
  ];
}

class VendorDirectory {
  final List<JobworkVendor> vendors;
  final Map<String, String> defaults;
  const VendorDirectory(this.vendors, this.defaults);

  JobworkVendor? preferred(String process) =>
      vendors.where((vendor) => vendor.id == defaults[process]).firstOrNull;
}

class JobworkVendor {
  final String id, name, address, gstin, phone, email, paymentTerms, process;
  final List<MgRate> rates;
  const JobworkVendor({
    this.id = '',
    required this.name,
    this.address = '',
    this.gstin = '',
    this.phone = '',
    this.email = '',
    this.paymentTerms = 'PAYMENT = 90 DAYS',
    this.process = 'M_G',
    this.rates = MgRate.defaults,
  });

  factory JobworkVendor.fromMap(String id, Map<String, dynamic> data) => JobworkVendor(
    id: id,
    name: data['name'] as String,
    address: data['address'] ?? '',
    gstin: data['gstin'] ?? '',
    phone: data['phone'] ?? '',
    email: data['email'] ?? '',
    paymentTerms: data['paymentTerms'] ?? '',
    process: data['process'] ?? 'M_G',
    rates: data['rates'] == null ? MgRate.defaults : MgRate.decode(data['rates']),
  );

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'address': address.trim(),
    'gstin': gstin.trim().toUpperCase(),
    'phone': phone.trim(),
    'email': email.trim(),
    'paymentTerms': paymentTerms.trim(),
    'process': process,
    'rates': rates.map((r) => r.toMap()).toList(),
  };
}
