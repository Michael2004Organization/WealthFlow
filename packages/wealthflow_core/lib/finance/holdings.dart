import '../database/app_database.dart';

/// Whether [investment] was deleted by the user while pieces were still
/// held; a position that was sold completely is closed, not deleted.
bool isDeletedHolding(Investment investment) =>
    investment.deletedAt != null && investment.quantity > 0;

/// The part of each purchase of [investment] that still counts, by purchase
/// id. Deleting a position takes back the pieces still held; pieces sold
/// before (oldest first) were really bought and stay. Everything counts for
/// all other positions.
Map<String, double> countedPurchaseShares({
  required Investment investment,
  required Iterable<InvestmentPurchase> purchases,
  required Iterable<PortfolioSale> sales,
}) {
  final own = [
    for (final row in purchases)
      if (row.investmentId == investment.id && row.deletedAt == null) row,
  ];
  final shares = {for (final row in own) row.id: 1.0};
  if (!isDeletedHolding(investment)) return shares;
  final sold = sales
      .where((row) => row.investmentId == investment.id)
      .fold<double>(0, (sum, row) => sum + row.quantity);
  for (final lot in AppDatabase.remainingLots(own, sold)) {
    shares[lot.purchase.id] = lot.purchase.quantity == 0
        ? 0
        : 1 - lot.quantity / lot.purchase.quantity;
  }
  return shares;
}
