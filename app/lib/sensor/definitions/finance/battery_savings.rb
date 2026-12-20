# What the home battery earned: PV that was stored instead of exported, and
# used later instead of buying from the grid.
#
# The PV share of the charge loses its feed-in revenue, the PV share of the
# discharge saves the electricity price.
#
# Grid energy passing through the battery is bought when it goes in, at the
# tier of the tariff of that time (see grid_energy_costs). The consumers that
# take it out again pay for it in their own grid share, at the tier of the
# time of use. So the savings add the grid share of the discharge at the
# prices of its tiers and take away the grid share of the charge at the
# prices of its tiers. The costs of the consumers minus this term are then
# exactly the grid energy costs (#6250). With one tier, the term is the price
# times the grid energy that the battery lost.
class Sensor::Definitions::BatterySavings < Sensor::Definitions::FinanceBase
  depends_on { static_dependencies + grid_dependencies }

  def static_dependencies
    %i[battery_discharging_power battery_charging_power]
  end

  # The grid shares are optional: without them nothing is attributed to the
  # grid, and the whole flow counts as PV, as it always did.
  #
  # #pv_sql has to ask the same question, because a column it references
  # only gets built when the sensor is part of the dependencies -- so both go
  # through here rather than each calling Sensor::Config on its own.
  def grid_dependencies
    %i[battery_discharging_power_grid battery_charging_power_grid].select do
      Sensor::Config.exists?(it)
    end
  end

  def required_prices
    %i[electricity feed_in]
  end

  # The discharge is priced at the electricity price, and so is the grid
  # energy that went into the battery. The rest of the charge is PV at the
  # feed-in price.
  #
  # The build of the summaries keeps this list (see
  # Sensor::SummaryBuilder.tier_sensor_names), so it does not ask for the
  # permission of the grid shares, like Sensor::Config.sensors_for_build.
  def electricity_sensors
    grid = %i[battery_discharging_power_grid battery_charging_power_grid].select { Sensor::Config.exists?(it, check_policy: false) }
    [:battery_discharging_power, *grid]
  end

  # The charge at the feed-in price: the charge and its grid share, whose
  # difference is the PV share
  def feed_in_sensors
    grid = Sensor::Config.exists?(:battery_charging_power_grid, check_policy: false) ? [:battery_charging_power_grid] : []
    [:battery_charging_power, *grid]
  end

  # The battery earns the bonus of the supplier for it
  def bonus_categories = [:battery]

  def sql_calculation
    # Resolved once: every #grid_dependencies asks Sensor::Config, which
    # resolves the feature flag behind the Power Splitter sensors.
    grid_deps = grid_dependencies

    # Savings from discharging (what you save by not buying from grid)
    # minus lost revenue from charging PV (what you lose by not feeding in)
    discharge = electricity_cost_sql { discharge_sql(it, grid_deps) }
    charge = feed_in_cost_sql { pv_sql(:battery_charging_power, it, grid_deps) }
    with_bonus_sql("(#{discharge} - #{charge}) / 1000.0", factor: 1)
  end

  def calculate_with_prices(
    battery_discharging_power:,
    battery_charging_power:,
    prices:,
    battery_discharging_power_grid: nil,
    battery_charging_power_grid: nil
  )
    electricity_price = prices[:electricity]
    feed_in_price = prices[:feed_in]
    return unless electricity_price && feed_in_price

    discharge =
      pv_share(battery_discharging_power, battery_discharging_power_grid) +
        (battery_discharging_power_grid || 0) - (battery_charging_power_grid || 0)
    charge = pv_share(battery_charging_power, battery_charging_power_grid)

    ((discharge * electricity_price) - (charge * feed_in_price)) / 1000.0
  end

  private

  # Whatever the Power Splitter did not attribute to the grid. Clamped at >= 0,
  # because the two are averaged separately and can cross by a rounding error.
  def pv_share(power, grid_share)
    [(power || 0) - (grid_share || 0), 0].max
  end

  # The energy at the electricity price, for an aggregation of the
  # summaries: the PV share of the discharge, its grid share, minus the grid
  # share of the charge
  def discharge_sql(aggregation, grid_deps)
    discharge = energy_sql(:battery_discharging_power, aggregation)
    return discharge if grid_deps.empty?

    discharge_grid = grid_energy_sql(:battery_discharging_power_grid, aggregation, grid_deps)
    charge_grid = grid_energy_sql(:battery_charging_power_grid, aggregation, grid_deps)
    discharge_pv = pv_sql(:battery_discharging_power, aggregation, grid_deps)
    "(#{discharge_pv} + #{discharge_grid} - #{charge_grid})"
  end

  # The PV share of the energy of a sensor of the battery, for an
  # aggregation of the summaries: all of it without its grid share
  def pv_sql(sensor_name, aggregation, grid_deps)
    grid = :"#{sensor_name}_grid"
    grid_deps.include?(grid) ? pv_part_sql(sensor_name, grid, aggregation) : energy_sql(sensor_name, aggregation)
  end

  def grid_energy_sql(sensor_name, aggregation, grid_deps)
    grid_deps.include?(sensor_name) ? energy_sql(sensor_name, aggregation) : '0'
  end
end
