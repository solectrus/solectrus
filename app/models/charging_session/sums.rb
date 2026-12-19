# The sums of a set of charging sessions, from one SQL aggregate (see
# ChargingSession.sums and .daily_sums). The energy is in kWh. A sum ignores a
# missing value, so the cost of a session without a cost counts as 0, and
# `uncosted` counts these sessions. `kwh_unsplit` and `cost_unsplit` are the
# energy and the cost of the wallbox sessions without a grid share: the power
# splitter was missing, or it has not split a running charge yet.
#
# `count` counts the charges the user sees, so a charge over midnight counts
# once (see ChargingSession.joined). `rows` counts the sessions, so it also
# counts the part of a charge after midnight.
#
# `kwh_tiers` is the energy in tier 2 and up of the tariff, as
# { aggregation => kWh } (see ChargingSession::Cost). The SQL sums only the
# tiers that a price has (see Sensor::SummaryTiers.in_use), so without tiers
# it is the SQL of the sums before the tiers. It holds the money of a dynamic
# price as well (see ChargingSession::Detection::Dynamic).
ChargingSession::Sums = Data.define(:count, :rows, :kwh, :kwh_grid, :cost, :cost_grid, :uncosted, :kwh_unsplit, :cost_unsplit, :kwh_tiers)

# The methods sit in a class body and not in the block of Data.define. A
# static index (Lint/ArgumentMismatch) puts a `def self.` of that block on
# Object, where it clashes with each other `sum`.
class ChargingSession::Sums
  # A price without tiers has no energy in tier 2 and up
  def initialize(kwh_tiers: {}, **) = super

  UNSPLIT = "kind = 'wallbox' AND kwh_grid IS NULL".freeze
  private_constant :UNSPLIT

  # The SQL of each member, in the order of the members. The sessions need
  # the column `continued` (see ChargingSession.with_continued).
  def self.sql
    [
      'COUNT(*) FILTER (WHERE NOT continued)',
      'COUNT(*)',
      'COALESCE(SUM(kwh), 0)',
      'COALESCE(SUM(kwh_grid), 0)',
      'COALESCE(SUM(cost), 0)',
      'COALESCE(SUM(cost_grid), 0)',
      'COUNT(*) FILTER (WHERE cost IS NULL)',
      "COALESCE(SUM(kwh) FILTER (WHERE #{UNSPLIT}), 0)",
      "COALESCE(SUM(cost) FILTER (WHERE #{UNSPLIT}), 0)",
      *tier_aggregations.map { tier_sql(it) },
    ].map { Arel.sql(it) }
  end

  # The money of a dynamic price is a sum only where each session with
  # energy has it, else NULL. A part of the money with all of the energy
  # would price the rest at the surcharge alone.
  def self.tier_sql(aggregation)
    sum = "SUM((kwh_tiers ->> '#{aggregation}')::numeric)"
    return "COALESCE(#{sum}, 0)" unless Sensor::SummaryDynamic.aggregation?(aggregation)

    "CASE WHEN BOOL_AND(kwh_tiers ->> '#{aggregation}' IS NOT NULL OR kwh = 0) THEN #{sum} END"
  end
  private_class_method :tier_sql

  # A money of zero is a real sum, unlike an energy of zero in a tier
  def self.from_row(row)
    count, rows, kwh, kwh_grid, cost, cost_grid, uncosted, kwh_unsplit, cost_unsplit, *tiers = row
    kwh_tiers =
      tier_aggregations.zip(tiers).to_h { |aggregation, value| [aggregation, value&.to_f] }.reject do |aggregation, value|
        value.nil? || (value.zero? && !Sensor::SummaryDynamic.aggregation?(aggregation))
      end
    new(
      count:,
      rows:,
      kwh: kwh.to_f,
      kwh_grid: kwh_grid.to_f,
      cost: cost.to_f,
      cost_grid: cost_grid.to_f,
      uncosted:,
      kwh_unsplit: kwh_unsplit.to_f,
      cost_unsplit: cost_unsplit.to_f,
      kwh_tiers:,
    )
  end

  # The aggregations of the tiers and of the money that a price has
  def self.tier_aggregations = Sensor::SummaryTiers.in_use.values + Sensor::SummaryDynamic.in_use.values

  def self.empty = new(count: 0, rows: 0, kwh: 0.0, kwh_grid: 0.0, cost: 0.0, cost_grid: 0.0, uncosted: 0, kwh_unsplit: 0.0, cost_unsplit: 0.0)

  # The sum of a list of Sums in one pass, without a Sums for each step
  def self.sum(list)
    return empty if list.empty?

    new(
      **members.excluding(:kwh_tiers).index_with { |member| list.sum(&member) },
      kwh_tiers: list.map(&:kwh_tiers).reduce { |acc, elem| acc.merge(elem) { |_, a, b| a + b } },
    )
  end

  # A period can hold only the part of a charge after midnight, so the
  # sessions decide and not the charges
  def any? = rows.positive?
  def none? = !any?

  # Whether each session has a cost. A wallbox session has no cost on a
  # day without a price.
  def costed? = uncosted.zero?

  # Whether a session has a cost. Without a price for each of their days,
  # the sessions have none, and their sum of 0 is no cost.
  def cost? = uncosted < rows

  # The parts of wallbox sessions: PV and grid for the sessions with a grid
  # share, and the wallbox alone for those without one. So a running charge
  # that the power splitter has not split yet leaves the others split. Each
  # session has energy, so the energy tells which sessions there are.
  def wallbox_parts
    [*(%i[pv grid] if kwh_unsplit.zero? || kwh_unsplit < kwh), *(:wallbox if kwh_unsplit.positive?)]
  end

  # The PV share of the wallbox sessions with a grid share: the energy and
  # the cost that are not the grid share, in the decimals of the columns, so
  # no rest of a float counts as PV
  def kwh_pv = (kwh - kwh_unsplit - kwh_grid).round(3)
  def cost_pv = (cost - cost_unsplit - cost_grid).round(2)
end
