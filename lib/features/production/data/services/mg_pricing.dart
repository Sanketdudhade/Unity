import '../models/jobwork_po_model.dart';
import '../models/jobwork_vendor.dart';

/// Price at full precision per operation and round each extended line once.
/// CGST and SGST are rounded independently, as in the two Excel tax rows.
class MgPricing {
  final Map<String, MgRate> rates;
  MgPricing(List<MgRate> source)
    : rates = {for (final rate in source) MgRate.normalize(rate.grade): rate};

  static double money(double value) => (double.parse((value * 100).toStringAsFixed(8))).round() / 100;

  static double? dimension(String text) {
    final value = double.tryParse(text.trim());
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  MgRate? rateFor(String grade) {
    final key = MgRate.normalize(grade);
    if (key.isEmpty) return null;
    return rates[key] ?? (key == 'MS' ? null : MgRate(key, MgRate.otherDefault, MgRate.otherDefault));
  }

  String? error(JobworkPoItemModel item) {
    if (item.rateOverridden) {
      if (item.nos <= 0) return 'Enter a positive whole quantity.';
      if (!item.rate.isFinite || item.rate <= 0 || item.rate >= 1e12 || money(item.rate) != item.rate) {
        return 'Enter a positive rate with up to two decimal places or restore the calculated rate.';
      }
      final amount = item.rate * item.nos;
      if (!amount.isFinite || amount >= 1e12 || money(amount) == 0) {
        return 'Check quantity and rate.';
      }
      return null;
    }
    final width = dimension(item.width);
    final length = dimension(item.length);
    final rate = rateFor(item.grade);
    if (width == null || length == null) return 'Enter positive width and length in mm.';
    if (rate == null || !rate.valid) return 'Choose a grade with configured milling and grinding rates.';
    if (item.nos <= 0) return 'Enter a positive whole quantity.';
    final calculated = width * length * (rate.milling + rate.grinding);
    if (!calculated.isFinite) return 'Check dimensions and operation rates.';
    final amount = calculated * item.nos;
    if (!amount.isFinite || amount >= 1e12 || money(amount) == 0) {
      return 'Check dimensions, quantity and operation rates.';
    }
    return null;
  }

  JobworkPoItemModel calculate(JobworkPoItemModel item) {
    // Preserve an entered rate while another field is temporarily empty.
    // Milling and grinding still show the calculated operation costs.
    final area = (dimension(item.width) ?? 0.0) * (dimension(item.length) ?? 0.0);
    final factors = rateFor(item.grade);
    final milling = area * (factors?.milling ?? 0.0);
    final grinding = area * (factors?.grinding ?? 0.0);
    final rate = item.rateOverridden ? item.rate : milling + grinding;
    return item.copyWith(
      milling: milling.isFinite ? milling : 0,
      grinding: grinding.isFinite ? grinding : 0,
      rate: rate.isFinite ? rate : 0,
      total: error(item) == null ? money(rate * item.nos) : 0,
    );
  }
}

class MgTotals {
  final double subtotal;
  final double taxRate;
  MgTotals(Iterable<JobworkPoItemModel> items, {this.taxRate = 18})
    : subtotal = MgPricing.money(items.fold<double>(0, (sum, item) => sum + item.total));

  double get cgst => MgPricing.money(subtotal * taxRate / 200);
  double get sgst => cgst;
  double get total => MgPricing.money(subtotal + cgst + sgst);
}
