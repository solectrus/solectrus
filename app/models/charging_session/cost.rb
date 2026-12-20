# The cost of a wallbox session from the prices of its day. The grid share
# costs the electricity price and the PV share the feed-in price. Without
# the power splitter there is no grid share, and the full energy gets the
# electricity price. Without a price there is no cost, because zero is a
# wrong number.
#
# With a tariff of tiers (#6250), each part of the energy costs the amount of
# its tier, with the difference of the tier of the grid fee. The session
# stores its energy in tier 2 and up, of all of it and of its grid share, so
# a price prices it again from stored data.
#
# With a dynamic price, the session stores the money of its energy at the
# amounts of its quarter hours beside the tiers, of all of it and of its grid
# share at the spot prices (see ChargingSession::Detection::Dynamic). The
# PV share earns the feed-in money of all of it minus the one of its grid
# share, with the factor and the surcharge of the entry (see PriceDynamic).
#
# The detection prices a session when it finds it, and a change of a price
# prices the sessions of its days again (see ChargingSession.reprice).
class ChargingSession::Cost
  def initialize(prices = Price::Schedule.new)
    @prices = prices
  end

  # [cost, cost of the grid share]. The cost of the PV share is the rest, so
  # the parts add up to the cost. The detection keeps the grid share within
  # the energy, so the PV share is never negative.
  #
  # `kwh_tiers` and `kwh_grid_tiers` hold the energy of tier 2 and up, as
  # { aggregation => kWh } (see Price::Schedule#electricity_cost)
  #
  # `bonus` is the part of the bonus of the supplier (see
  # Bonus::SessionDiscount). It lowers the cost of the grid share, or of the
  # full energy without one.
  def call(date, kwh, kwh_grid, kwh_tiers = {}, kwh_grid_tiers = {}, bonus: 0.0)
    return [nil, nil] unless prices.priced?(:electricity, date)

    unless kwh_grid
      cost = prices.electricity_cost(date, kwh, kwh_tiers)
      return [cost && (cost - bonus).round(2), nil]
    end

    grid = prices.electricity_cost(date, kwh_grid, kwh_grid_tiers)
    pv = feed_in_money(date, kwh - kwh_grid, kwh_tiers, kwh_grid_tiers)
    return [nil, nil] unless grid && pv

    grid -= bonus
    [(grid + pv).round(2), grid.round(2)]
  end

  private

  attr_reader :prices

  DYNAMIC = Sensor::SummaryDynamic::AGGREGATIONS[:feed_in]
  private_constant :DYNAMIC

  # What the PV share earns at the feed-in price, nil without one
  def feed_in_money(date, kwh_pv, kwh_tiers, kwh_grid_tiers)
    return unless prices.priced?(:feed_in, date)
    return kwh_pv * prices.at(:feed_in, date) unless prices.dynamic?(:feed_in, date)
    # The money of all of the energy and the one of its grid share come from
    # the shapes of two windows, so they differ even without a PV share (see
    # FinanceBase#pv_part_sql)
    return 0.0 unless kwh_pv.positive?

    total, grid = [kwh_tiers, kwh_grid_tiers].pluck(DYNAMIC)
    prices.spot_terms(:feed_in, date).money(total - grid, kwh_pv) if total && grid
  end
end
