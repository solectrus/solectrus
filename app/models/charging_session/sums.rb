# The sums of a set of charging sessions, from one SQL aggregate (see
# ChargingSession.sums and .daily_sums). The energy is in kWh. A sum ignores a
# missing value, so the cost of a session without a cost counts as 0, and
# `uncosted` counts these sessions. `unsplit` counts the wallbox sessions
# without a grid share, because the power splitter was missing.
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
ChargingSession::Sums = Data.define(:count, :rows, :kwh, :kwh_grid, :cost, :cost_grid, :uncosted, :unsplit, :kwh_tiers)

# The methods sit in a class body and not in the block of Data.define. A
# static index (Lint/ArgumentMismatch) puts a `def self.` of that block on
# Object, where it clashes with each other `sum`.
class ChargingSession::Sums
  # A price without tiers has no energy in tier 2 and up
  def initialize(kwh_tiers: {}, **) = super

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
      "COUNT(*) FILTER (WHERE kind = 'wallbox' AND kwh_grid IS NULL)",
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
    count, rows, kwh, kwh_grid, cost, cost_grid, uncosted, unsplit, *tiers = row
    kwh_tiers =
      tier_aggregations.zip(tiers).to_h { |aggregation, value| [aggregation, value&.to_f] }.reject do |aggregation, value|
        value.nil? || (value.zero? && !Sensor::SummaryDynamic.aggregation?(aggregation))
      end
    new(count:, rows:, kwh: kwh.to_f, kwh_grid: kwh_grid.to_f, cost: cost.to_f, cost_grid: cost_grid.to_f, uncosted:, unsplit:, kwh_tiers:)
  end

  # The aggregations of the tiers and of the money that a price has
  def self.tier_aggregations = Sensor::SummaryTiers.in_use.values + Sensor::SummaryDynamic.in_use.values

  def self.empty = new(count: 0, rows: 0, kwh: 0.0, kwh_grid: 0.0, cost: 0.0, cost_grid: 0.0, uncosted: 0, unsplit: 0)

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

  # Whether each wallbox session has a grid share
  def split? = unsplit.zero?

  # The PV share of wallbox sessions: the energy and the cost that are not
  # the grid share. Nil without a split.
  def kwh_pv = (kwh - kwh_grid if split?)
  def cost_pv = (cost - cost_grid if split?)

  # The PV share in whole percent, nil without a split or energy
  def pv_percent
    (kwh_pv * 100 / kwh).round if split? && kwh.positive?
  end
end
