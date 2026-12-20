# A change of a price gives a new cost to the wallbox sessions on the days of
# that price (see Price), of each origin. The new cost comes from the stored
# energy, so the detection does not read InfluxDB again.
#
# The cost holds the part of the bonus of its car (see Bonus::SessionDiscount).
# All sessions of a car in the period share its bonus, so a session that comes,
# goes or changes its car gives the others a new cost as well.
module ChargingSession::Repricing
  extend ActiveSupport::Concern

  included do
    # The sessions of a period share one bonus, so two changes of a car, or a
    # change and a build of the summaries, wait for each other (see
    # Price::Invalidation.lock). Otherwise each one misses the energy of the
    # other.
    before_update -> { Price::Invalidation.lock }, if: -> { wallbox? && will_save_change_to_car_id? }
    after_update -> { self.class.reprice_bonus_periods([date]) }, if: -> { wallbox? && saved_change_to_car_id? }
  end

  class_methods do
    # { [car id, local date] => [kWh, kWh of the grid] } of the scope. The
    # energy of a session without a grid share counts as grid energy.
    def daily_energy
      group(:car_id, local_date_sql)
        .pluck(:car_id, local_date_sql, Arel.sql('SUM(kwh)'), Arel.sql('SUM(COALESCE(kwh_grid, kwh))'))
        .to_h { |car_id, date, kwh, kwh_grid| [[car_id, date.to_date], [kwh.to_f, kwh_grid.to_f]] }
    end

    # Prices the wallbox sessions again in the period of each bonus for a car
    # that holds one of the given dates
    def reprice_bonus_periods(dates)
      return if dates.empty?

      periods = Bonus.for_car.overlapping(dates.min..dates.max).distinct.pluck(:period_start, :period_end).map { |from, to| from..to }
      periods.each { |period| reprice(period) if dates.any? { period.cover?(it) } }
    end

    # Prices the wallbox sessions on the given dates again, with the prices of
    # their day (see ChargingSession::Cost). The end of the dates can be open.
    def reprice(dates)
      cost = ChargingSession::Cost.new
      discount = Bonus::SessionDiscount.new(dates)
      rows =
        wallbox
          .on_dates(dates)
          .pluck(:id, :origin, :car_id, :started_at, :ended_at, :kwh, :kwh_grid, :kwh_tiers, :kwh_grid_tiers, :cost, :cost_grid)
          .filter_map do |id, origin, car_id, started_at, ended_at, kwh, kwh_grid, kwh_tiers, kwh_grid_tiers, *stored| # rubocop:disable Metrics/ParameterLists
            # The JSON has keys as strings, the cost reads symbols
            date = started_at.in_time_zone.to_date
            bonus = discount.call(car_id, date, kwh.to_f, (kwh_grid || kwh).to_f)
            costs = cost.call(date, kwh.to_f, kwh_grid&.to_f, kwh_tiers.symbolize_keys, kwh_grid_tiers.symbolize_keys, bonus:)
            # A build prices the whole period of a bonus again with each of its
            # parts, so most sessions keep their cost
            next if costs.map { it&.to_f } == stored.map { it&.to_f }

            # The upsert updates the cost alone, but the new row must pass the
            # checks of the table
            { id:, origin:, started_at:, ended_at:, kind: 'wallbox', kwh:, cost: costs.first, cost_grid: costs.last }
          end
      return if rows.empty?

      # On the id and not on the index of the detection, which holds only
      # the rows of the detection
      upsert_all(rows, unique_by: :id, update_only: %i[cost cost_grid])
    end
  end
end
