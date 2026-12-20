class Sensor::Definitions::FinanceBase < Sensor::Definitions::Base
  # The daily share of the base fee, as Sensor::Query::Helpers::Sql::CteBuilder
  # puts it into every row of the daily CTE. The builder names the column from
  # this constant as well, so both ends of the contract read the same string.
  BASE_FEE_COLUMN = 'pb_base_fee_per_day'.freeze
  public_constant :BASE_FEE_COLUMN

  # The alias of each price in the daily CTE, in the order of the joins. The
  # columns of a price start with it, so the builder and the SQL here read
  # the same strings.
  PRICE_ALIASES = { electricity: 'pb', grid_fee: 'pg', feed_in: 'pf' }.freeze
  public_constant :PRICE_ALIASES

  def unit
    :money
  end

  def category
    :economic
  end

  def allowed_aggregations
    [:sum]
  end

  top10_permitted { ApplicationPolicy.finance_top10? }

  # Required price types (electricity, feed_in) - must be implemented by subclasses
  def required_prices
    # simplecov:disable
    raise NotImplementedError, 'Subclass must implement #required_prices'
    # simplecov:enable
  end

  # SQL calculation expression - must be implemented by subclasses
  # Available variables: s (sums table), pb (electricity price), pf (feed_in price)
  def sql_calculation
    # simplecov:disable
    raise NotImplementedError, 'Subclass must implement #sql_calculation'
    # simplecov:enable
  end

  # Ruby calculation for InfluxDB contexts - must be implemented by subclasses.
  # Receives the sensor's dependencies as keywords, plus the prices it declared
  # in #required_prices, keyed by price type.
  def calculate_with_prices(prices:, **)
    # simplecov:disable
    raise NotImplementedError, 'Subclass must implement #calculate_with_prices'
    # simplecov:enable
  end

  # The sensors whose energy this sensor prices at the electricity price. The
  # summaries store the energy of these sensors per tier of the tariff (see
  # Sensor::SummaryBuilder.tier_sensor_names). By default these are the
  # dependencies of a sensor with the electricity price.
  def electricity_sensors
    needs_price?(:electricity) ? dependencies : []
  end

  # The sensors whose energy this sensor prices at the feed-in price. On a
  # day with a dynamic feed-in price, the summaries store the money of
  # these sensors (see Sensor::SummaryDynamic). By default these are the
  # dependencies of a sensor with the feed-in price.
  def feed_in_sensors
    needs_price?(:feed_in) ? dependencies : []
  end

  # Helper method to check if this finance definition needs a specific price type
  def needs_price?(price_type)
    required_prices.include?(price_type.to_sym)
  end

  # The electricity tariff has two parts: a rate per kWh, and a fixed monthly
  # amount for the grid connection. Whether this sensor carries that monthly
  # amount.
  #
  # The fee is never split: it does not grow with the consumption, so a share
  # of it would bill a consumer for costs it does not cause. A sensor carries
  # all of it or nothing.
  #
  # Declared once and read by both backends - #with_base_fee_sql builds the SQL
  # term from it, #with_base_fee the InfluxDB one - so a sensor cannot bill the
  # fee in one backend and forget it in the other.
  def carries_base_fee?
    false
  end

  # `base_fee` added to what #calculate_with_prices returned, where this sensor
  # carries the fee. The InfluxDB counterpart of #with_base_fee_sql.
  #
  # A missing reading cancels the energy costs, but not the fee: the fee buys
  # the grid connection and falls due whether the meter reports or not. Without
  # a fee the value stays nil, so a gap in the data keeps reading as a gap.
  def with_base_fee(value, base_fee)
    return value if base_fee.zero? || !carries_base_fee?

    value ? value + base_fee : base_fee
  end

  # The consumers whose bonus of the supplier (see Bonus) this sensor carries,
  # as the categories of Bonus (see #with_bonus_sql). The values from InfluxDB,
  # like the chart of a day, have no bonus: it is known for whole days alone.
  def bonus_categories = []

  # What energy costs at the electricity price, by the tiers of the tariff
  # (#6250): the energy of tier 1 at its amount, of each other tier at its
  # own. Tier 1 is the energy minus the other tiers, so with three tiers
  #
  #   (E - E2 - E3) * p1 + E2 * p2 + E3 * p3 = E * p1 + E2 * (p2 - p1) + E3 * (p3 - p1)
  #
  # The grid fee is a layer on top (see PriceTiers): each of its tiers adds
  # the difference of its amount to its tier 1, so with the grid energy G2
  # and G3 of its tiers the cost grows by G2 * (g2 - g1) + G3 * (g3 - g1). The
  # cost is linear in the energy, so the energy of each layer is enough, and
  # no combination of the tiers of both is needed.
  #
  # `amounts` are { electricity: [p1, p2, ...], grid_fee: [g1, g2, ...] },
  # `tiers` the energy of tier 2 and up by its aggregation (see
  # Sensor::SummaryTiers::STORED_TIERS), as { sum_tier2: E2, ... }, the keys
  # also as the strings of a JSON column. A missing tier or price counts as
  # zero. Nil without an energy or an amount of tier 1 of the electricity
  # price. The unit follows the arguments.
  #
  # On a day with a dynamic electricity price, tier 1 has no amount. The
  # money of the energy at the spot prices of its quarter hours, in `tiers`
  # as :sum_dynamic, takes the place of the energy times the amount, with
  # the factor and the surcharge of the entry (see Sensor::SummaryDynamic).
  # The tiers of the grid fee add their differences as before.
  #
  # This is the one place of the tier formula for stored energy. Its SQL
  # twin is #electricity_cost_sql. The hourly totals of InfluxDB price each
  # tier through the calculation of the sensor instead, because that
  # calculation need not be linear (see
  # Sensor::Query::Helpers::Influx::FinanceCalculation#tiered_value).
  def self.electricity_cost(energy, amounts, tiers = {})
    base = energy && base_cost(energy, amounts, tiers)
    return unless base

    tiers.sum(base) { |aggregation, tier_energy| tier_energy ? tier_energy * tier_difference(amounts, aggregation) : 0 }
  end

  # The money of all of the energy at tier 1, or at the rates of a dynamic
  # price: the stored money at the spot prices with the Price::SpotTerms
  # that `amounts` holds as :electricity_spot.
  def self.base_cost(energy, amounts, tiers)
    first = amounts&.dig(:electricity)&.first
    return energy * first if first

    money = tiers[Sensor::SummaryDynamic::AGGREGATIONS[:electricity]]
    amounts&.dig(:electricity_spot)&.money(money, energy) if money
  end
  private_class_method :base_cost

  # The difference of the amount of a stored tier to tier 1 of its price,
  # zero for a tier or a price that the amounts do not have
  def self.tier_difference(amounts, aggregation)
    name, tier = Sensor::SummaryTiers::STORED_TIERS.key(aggregation.to_sym)
    list = amounts[name] if name
    amount = list&.dig(tier - 1)
    amount && list.first ? amount - list.first : 0
  end
  private_class_method :tier_difference

  # The column of the amount of tier 1 of a price with tiers in the daily
  # CTE. Tier 2 and up add their number.
  def self.amount_column(name) = "#{PRICE_ALIASES[name.to_sym]}_money_per_kwh"

  protected

  # The SQL twin of .electricity_cost. The block gives the SQL of the energy
  # for an aggregation of the summaries: :sum, :sum_tier2 and up (see
  # #energy_sql). Without a price with tiers, it is the plain product, the
  # same SQL as before the tiers. The daily CTE has the amounts of the
  # electricity price as pb_money_per_kwh and up, of the grid fee as
  # pg_money_per_kwh and up (see Sensor::Query::Helpers::Sql::CteBuilder). A
  # day without a grid fee has NULL, so its tiers add nothing.
  #
  # On a day with a dynamic electricity price, the amount is NULL, and the
  # money that the summary stores takes the place of the plain product (see
  # #priced_sql). The tiers of the grid fee add their differences as before.
  def electricity_cost_sql(&)
    plain = priced_sql(:electricity, &)
    return plain unless Price.tiers_in_use?

    tiers =
      Sensor::SummaryTiers.in_use.map do |(name, tier), aggregation|
        column = self.class.amount_column(name)
        "COALESCE(#{yield(aggregation)} * (#{column}_#{tier} - #{column}), 0)"
      end
    "(#{[plain, *tiers].join(' + ')})"
  end

  # What energy earns at the feed-in price, the SQL like
  # #electricity_cost_sql. The block gives the SQL of the energy for :sum
  # and for :sum_feed_in_dynamic.
  def feed_in_cost_sql(&) = priced_sql(:feed_in, &)

  # The energy at the amount of a price in the daily CTE. While the price is
  # dynamic somewhere, a day with a NULL amount takes the stored money of
  # its energy at the spot prices instead (see Sensor::SummaryDynamic),
  # times the factor of the entry, plus the energy times its surcharge (see
  # PriceDynamic). Its unit is the energy times the amount as well.
  # Otherwise the SQL stays as it was.
  def priced_sql(name)
    prefix = PRICE_ALIASES[name]
    plain = "#{yield(:sum)} * #{prefix}_money_per_kwh"
    aggregation = Sensor::SummaryDynamic.in_use[name]
    return plain unless aggregation

    "COALESCE(#{plain}, (#{yield(aggregation)} * #{prefix}_spot_factor) + (#{yield(:sum)} * #{prefix}_spot_surcharge))"
  end

  # The column of a sensor in the daily CTE. A sensor without tiers has no
  # tier columns (see Sensor::Query::Helpers::Sql::CteBuilder), so its tiers
  # above 1 are zero. Alike for the money of a dynamic price.
  #
  # The money of a sensor without energy is zero, like its energy. The money
  # of a sensor with energy on a day without the amounts of its dynamic price
  # is NULL, so the day has no money.
  def energy_sql(sensor_name, aggregation, coalesce: true)
    return '0' if aggregation != :sum && !stored_aggregation?(sensor_name, aggregation)

    column = "#{sensor_name}_#{aggregation}"
    return column unless coalesce
    return "COALESCE(#{column},0)" unless Sensor::SummaryDynamic.aggregation?(aggregation)

    "COALESCE(#{column}, CASE WHEN COALESCE(#{sensor_name}_sum,0) = 0 THEN 0 END)"
  end

  # The PV share of a sensor, for an aggregation of the summaries: its energy
  # minus its grid share, at least zero. The money of a dynamic price is the
  # difference of the money of both where the energy has a PV share. A clamp
  # of the money itself would cut a negative amount.
  def pv_part_sql(sensor_name, grid_sensor_name, aggregation)
    difference = "#{energy_sql(sensor_name, aggregation)} - #{energy_sql(grid_sensor_name, aggregation)}"
    return greatest(difference) unless Sensor::SummaryDynamic.aggregation?(aggregation)

    "CASE WHEN #{energy_sql(sensor_name, :sum)} > #{energy_sql(grid_sensor_name, :sum)} THEN #{difference} ELSE 0 END"
  end

  # Whether the summaries store the aggregation of the sensor, a tier or the
  # money of a dynamic price
  def stored_aggregation?(sensor_name, aggregation)
    name = Sensor::SummaryDynamic::AGGREGATIONS.key(aggregation.to_sym)
    list = name ? Sensor::SummaryDynamic.sensor_names(name) : Sensor::SummaryBuilder.tier_sensor_names
    list.include?(sensor_name.to_sym)
  end

  # `expression` plus the base fee that falls on one day of the daily CTE, where
  # this sensor carries the fee. Reads a NULL the way #with_base_fee reads a nil:
  # a missing expression leaves the fee alone, a missing fee the expression.
  def with_base_fee_sql(expression)
    return expression unless carries_base_fee?

    "COALESCE(#{expression} + #{BASE_FEE_COLUMN}, #{expression}, #{BASE_FEE_COLUMN})"
  end

  # The base fee term alone, zero on a day without a fee.
  def base_fee_sql
    coalesce(BASE_FEE_COLUMN)
  end

  # `expression` with the bonuses that fall on one day of the daily CTE.
  # Without a bonus for one of them, the SQL stays as it is, so the query runs
  # without the join of the bonuses. A bonus lowers costs. A sensor of savings
  # adds it instead, with the factor 1.
  def with_bonus_sql(expression, factor: -1)
    return expression if bonus_categories.empty?

    categories = bonus_categories & Bonus.consumers_in_use
    return expression if categories.empty?

    "(#{expression} + #{factor} * (#{categories.map { coalesce("bonus_#{it}") }.join(' + ')}))"
  end

  # Helper for Wh to kWh conversion
  def to_kwh(wh_expression)
    "(#{wh_expression}) / 1000.0"
  end

  # Helper for building GREATEST expressions (for PV calculations)
  def greatest(expression, fallback = 0)
    "GREATEST(#{expression}, #{fallback})"
  end

  # Helper for building COALESCE expressions
  def coalesce(expression, fallback = 0)
    "COALESCE(#{expression}, #{fallback})"
  end
end
