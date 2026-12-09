import '../database/app_database.dart';
import 'currency_conversion.dart';
import 'sale_tax.dart';

/// A position whose gains could use up the rest of the saver allowance
/// before the year ends (sell and buy back: the tax-free gain is locked in
/// and the higher purchase price lowers later tax).
class HarvestCandidate {
  const HarvestCandidate({
    required this.investment,
    required this.taxableGainPerShare,
    required this.shares,
  });

  final Investment investment;

  /// Gain per share in the standard currency that counts for tax, after
  /// the partial exemption of funds.
  final double taxableGainPerShare;

  /// Shares to sell so the gain fits the remaining allowance.
  final double shares;

  /// Tax-free gain this sale would realize.
  double get taxableGain => taxableGainPerShare * shares;
}

/// Positions with gains, largest usable gain first, each limited to the
/// shares held and to [remainingAllowance]. Crypto is left out: it is taxed
/// as a private sale, not under the flat-rate tax.
List<HarvestCandidate> allowanceHarvest(
  Iterable<Investment> investments,
  double remainingAllowance,
  CurrencyConverter converter,
) {
  if (remainingAllowance <= 0) return const [];
  final result = <HarvestCandidate>[];
  for (final investment in investments) {
    if (investment.deletedAt != null ||
        investment.quantity <= 0 ||
        !isFlatRateTaxed(investment.assetType)) {
      continue;
    }
    final currency = investment.instrumentCurrency.isEmpty
        ? converter.baseCurrency
        : investment.instrumentCurrency;
    final gain = converter.toBase(
      investment.currentPrice - investment.purchasePrice,
      currency,
    );
    final taxable =
        gain *
        (1 - partialExemptionRate(investment.assetType, investment.name));
    if (taxable <= 0.01) continue;
    final shares = remainingAllowance / taxable;
    result.add(
      HarvestCandidate(
        investment: investment,
        taxableGainPerShare: taxable,
        shares: shares < investment.quantity ? shares : investment.quantity,
      ),
    );
  }
  result.sort((a, b) => b.taxableGain.compareTo(a.taxableGain));
  return result;
}
