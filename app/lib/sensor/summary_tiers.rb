module Sensor
  # The energy of tier 2 and up of the tariff on one day, for the sensors
  # that the electricity price applies to (#6250). The summary stores it for
  # each price with tiers (see PriceTiers): the tiers of the electricity
  # price as sum_tier2 and sum_tier3, the tiers of the grid fee as
  # sum_grid_fee_tier2 and sum_grid_fee_tier3. Tier 1 of each is the rest of
  # the daily sum. The cost is linear in the energy, so the tiers of each
  # price are enough, and no combination of the tiers of both is needed.
  #
  # The raw values come from the windows that Influx::DailyTiers queried. The
  # tier of a price that it did not query is the raw daily sum minus the
  # other tiers of that price.
  #
  # The grid shares of the consumers then get the correction of the daily sums
  # once more for each stored tier, with the grid energy of that tier as the
  # target (see SummaryCorrector). A consumer whose own energy has no tiers,
  # like a custom consumer in the house, is capped by its corrected daily
  # sum.
  #
  # The house power of InfluxDB holds the consumers that the configuration
  # excludes from the house, while its daily sum does not. Each queried tier
  # takes them away as well, so the tier that is the rest matches.
  #
  # Last, the tiers of a price of a sensor never hold more than its corrected
  # daily sum, so tier 1 is never negative. Where they do, after a meter
  # failure for example, the tiers above 1 shrink by the same factor.
  class SummaryTiers
    # The aggregation of each stored tier: { [name, tier] => aggregation }
    STORED_TIERS =
      PriceTiers::TIERED_NAMES
        .product(PriceTiers::TIERS.to_a)
        .to_h { |name, tier| [[name.to_sym, tier], name == 'electricity' ? :"sum_tier#{tier}" : :"sum_#{name}_tier#{tier}"] }
        .freeze
    public_constant :STORED_TIERS

    # The stored tiers up to the highest number of tiers of the prices of
    # each name. The queries read these alone, so a tariff of two tiers pays
    # for one, and a tariff without a grid fee for none of the grid fee.
    def self.in_use
      STORED_TIERS.select { |(name, tier), _| tier <= Price.tier_count_in_use(name) }
    end

    # { sensor_name => Wh } of InfluxDB in one tier, the consumers that the
    # configuration excludes from the house taken away from the house. The
    # hourly totals need the same (see Influx::Total).
    def self.without_excluded(values)
      return values unless values.key?(:house_power)

      excluded = Sensor::Config.house_power_excluded_sensors.sum { values[it.name] || 0.0 }
      values.merge(house_power: [values[:house_power] - excluded, 0.0].max)
    end

    # The sensors that #without_excluded needs beside the house
    def self.excluded_sensor_names(names)
      names.include?(:house_power) ? Sensor::Config.house_power_excluded_sensors.map(&:name) : []
    end

    # `queried`: { [name, tier] => { sensor_name => Wh } } of
    # Influx::DailyTiers, `derived`: { name => tier } of the tier of each
    # price that is the rest, `raw_sums`: the daily sums before the
    # correction, `sums`: the corrected daily sums, all keyed by
    # [sensor_name, :sum]
    def initialize(queried:, derived:, raw_sums:, sums:)
      @queried = queried.transform_values { self.class.without_excluded(it) }
      @derived = derived
      @raw_sums = raw_sums
      @sums = sums
    end

    # { [sensor_name, :sum_tier2] => Wh, [sensor_name, :sum_tier3] => Wh, ... }
    def call
      tiers = STORED_TIERS.keys.index_with { raw_tier(*it) }.compact
      tiers.each_value { correct(it) }
      by_price = tiers.group_by { |(price_name, _), _| price_name }.values

      sensor_names.each_with_object({}) do |name, result|
        next if sums[[name, :sum]].nil?

        by_price.each { result.merge!(capped(name, it)) }
      end
    end

    private

    # { [sensor_name, aggregation] => Wh } of the tiers of one price of a
    # sensor, within its corrected daily sum
    def capped(name, tiers)
      values = tiers.to_h { |key, energy| [key, energy[name] || 0.0] }
      Sensor::SummaryBuilder.scale_down(values, values.keys, sums[[name, :sum]])
      values.to_h { |key, value| [[name, STORED_TIERS[key]], value] }
    end

    attr_reader :queried, :derived, :raw_sums, :sums

    def sensor_names
      @sensor_names ||= queried.values.flat_map(&:keys).uniq.presence || Sensor::SummaryBuilder.tier_sensor_names
    end

    # { sensor_name => Wh } of a stored tier of a price, nil if the day does
    # not have it
    def raw_tier(price_name, tier)
      return queried[[price_name, tier]]&.dup unless tier == derived[price_name]

      others = queried.filter_map { |(other, _), values| values if other == price_name }
      sensor_names.index_with do |name|
        sum = raw_sums[[name, :sum]] || 0.0
        [sum - others.sum { it[name] || 0.0 }, 0.0].max
      end
    end

    # The correction of the daily sums (see Sensor::SummaryBuilder.correct),
    # with the values of one tier. A consumer without a tier value is capped
    # by its corrected daily sum.
    def correct(values)
      Sensor::SummaryBuilder.correct(values) { |name| sums[[name, :sum]] unless name.end_with?('_grid') }
    end
  end
end
