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
  def call(date, kwh, kwh_grid, kwh_tiers = {}, kwh_grid_tiers = {})
    return [nil, nil] unless prices.at(:electricity, date)
    return [prices.electricity_cost(date, kwh, kwh_tiers).round(2), nil] unless kwh_grid

    feed_in = prices.at(:feed_in, date)
    return [nil, nil] unless feed_in

    grid = prices.electricity_cost(date, kwh_grid, kwh_grid_tiers)
    [(grid + ((kwh - kwh_grid) * feed_in)).round(2), grid.round(2)]
  end

  private

  attr_reader :prices
end
