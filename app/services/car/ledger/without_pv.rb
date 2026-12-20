# A ledger as if the grid gave all the energy of the wallbox: each kWh at the
# electricity price of the day, at the amount of its tier of the tariff
# (#6250). An offsite session keeps its cost. A day
# before the first electricity price has no cost for its wallbox sessions. A
# bonus of the supplier counts in full, because it is there without the PV
# system too.
# The car without the PV system of the comparison with a combustion car
# drives on it (see Car::Comparison), and each other value is the one of the
# ledger.
class Car::Ledger::WithoutPv < SimpleDelegator
  def daily_sessions(car, date)
    sessions = super
    wallbox = daily_kind_sessions(car, date, 'wallbox')
    return sessions if wallbox.rows.zero?

    offsite = daily_kind_sessions(car, date, 'offsite')
    cost = electricity_cost(date, wallbox)
    cost -= daily_bonus(car, date) if cost
    sessions.with(
      cost: offsite.cost + (cost || 0.0),
      uncosted: offsite.uncosted + (cost ? 0 : wallbox.rows),
    )
  end

  private

  # The cost of the energy of the wallbox sessions at the electricity price
  # of a date, nil before the first price
  def electricity_cost(date, wallbox)
    (@price_schedule ||= Price::Schedule.new).electricity_cost(date, wallbox.kwh, wallbox.kwh_tiers)
  end
end
