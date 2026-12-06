module Sensor
  # SummaryBuilder handles the data collection logic for the Summarizer.
  # It uses Sensor::Query::Helpers::Influx::Integral and Sensor::Query::Helpers::Influx::Aggregation
  # to collect raw data and returns a single Sensor::Data::Single object.
  class SummaryBuilder # rubocop:disable Metrics/ClassLength
    # The aggregations of a state (see Influx::DailyStates)
    STATE_AGGREGATIONS = %i[min max avg last].freeze
    private_constant :STATE_AGGREGATIONS

    # Which sensors a summary is built from does not depend on the day, so
    # Sensor::Summarizer resolves this once for a whole batch of days and
    # Influx::DailyBatch queries them all in one go.
    class << self
      def needed_aggregations
        Sensor::Config
          .sensors_for_build
          .select(&:store_in_summary?)
          .flat_map(&:summary_aggregations)
          .uniq
      end

      def sum_sensor_names
        sensors_for_aggregation(:sum).map(&:name)
      end

      # A meter, like an odometer, stores its daily increase as :sum. It
      # comes from the readings around midnight (see Influx::DailyDiffs),
      # not from the integral of a power.
      def meter_sensor_names
        sensors_for_summary_aggregation(:sum).filter_map do |sensor|
          sensor.name if sensor.meter? && Sensor::Config.configured?(sensor.name)
        end
      end

      # A state, like the state of charge of a car, holds its value between
      # its readings. Its min, max, avg and last come from the buckets of the
      # day (see Influx::DailyStates), not from its readings alone.
      def state_sensor_names
        STATE_AGGREGATIONS
          .flat_map { sensors_for_summary_aggregation(it) }
          .uniq
          .filter_map { it.name if it.state? && Sensor::Config.configured?(it.name) }
      end

      # The sensors that the electricity price applies to. On a day with a tariff
      # of more than one tier, the summary stores their energy per tier as sum_tier2,
      # sum_grid_fee_tier2 and so on (see Sensor::SummaryTiers). Tier 1 is the
      # rest of the sum.
      def tier_sensor_names
        Sensor::Config.instance.memo(:tier_sensor_names) do
          sum_sensor_names & priced_sensor_names(:electricity_sensors)
        end
      end

      # The sensors that the feed-in price applies to. On a day with a dynamic
      # feed-in price, the summary stores their money as sum_feed_in_dynamic
      # (see Sensor::SummaryDynamic). Unlike the tiers, a stored sum of other
      # sensors counts too, like the generation of several inverters.
      def feed_in_sensor_names
        Sensor::Config.instance.memo(:feed_in_sensor_names) do
          sensors_for_summary_aggregation(:sum).filter_map { it.name if it.unit == :watt } & priced_sensor_names(:feed_in_sensors)
        end
      end

      # The sensors that the finance sensors of the build price, from the
      # list of each finance sensor, like :electricity_sensors
      def priced_sensor_names(list)
        Sensor::Config
          .sensors_for_build
          .select { it.is_a?(Sensor::Definitions::FinanceBase) && !it.calculated? }
          .flat_map(&list)
      end

      def aggregation_sensor_names
        names =
          (needed_aggregations - [:sum]).flat_map do |aggregation|
            sensors_for_aggregation(aggregation).map(&:name)
          end
        names.uniq!
        names
      end

      def sensors_for_aggregation(aggregation_type)
        case aggregation_type
        when :sum
          # Only sensors that have raw InfluxDB data (includes house_power
          # even if calculated)
          sensors_for_summary_aggregation(:sum).select do |sensor|
            sensor.unit == :watt && Sensor::Config.configured?(sensor.name)
          end
        when :max, :min, :avg
          # Only sensors that specifically support this aggregation type. A
          # state has its own query (see #state_sensor_names).
          sensors_for_summary_aggregation(aggregation_type).select do |sensor|
            !sensor.state? && Sensor::Config.configured?(sensor.name)
          end
        else
          []
        end
      end

      # The correction of the daily sums (see SummaryCorrector) on
      # { sensor_name => Wh }, in place. The tiers of the tariff correct their
      # values with it as well (see Sensor::SummaryTiers). `fallback` gives
      # the value of a sensor that `values` does not have.
      #
      # Both grid sources take part: the consumers' grid shares are scaled to
      # their sum, not to the grid import alone (see
      # SummaryCorrector#grid_total).
      def correct(values, &fallback)
        grid_sources = SummaryCorrector.grid_source_sensors.map(&:name)
        [main_consumer_sensor_names + grid_sources, custom_consumer_sensor_names].each do |names|
          input = names.index_with { values.fetch(it) { fallback&.call(it) } }.compact
          values.merge!(SummaryCorrector.new(input).adjusted) if input.any?
        end

        # The custom sensors of the second pass are part of the house, so
        # their grid shares cannot add up to more than the house's own. They
        # need not fill it though -- they only cover part of what the house
        # consumes -- so scale them down when they overshoot instead of
        # scaling them to match.
        house = values[:house_power_grid]
        scale_down(values, custom_consumer_sensor_names.select { it.end_with?('_grid') && values[it] }, house) if house
      end

      # Scales the values of `names` by one factor, so they add up to `limit`
      # at most
      def scale_down(values, names, limit)
        total = names.sum { values[it] }
        return if total <= limit

        factor = total.zero? ? 0 : limit.fdiv(total)
        names.each { values[it] = (values[it] * factor).round(1) }
      end

      private

      # The consumers and their grid shares that the correction scales to the
      # grid energy
      def main_consumer_sensor_names
        Sensor::Config.instance.memo(:main_consumer_sensor_names) do
          excluded = Sensor::Config.house_power_excluded_custom_sensors
          with_grid_shares(%i[house_power heatpump_power wallbox_power battery_charging_power] + excluded.map(&:name))
        end
      end

      # The custom consumers in the house and their grid shares
      def custom_consumer_sensor_names
        Sensor::Config.instance.memo(:custom_consumer_sensor_names) do
          excluded = Sensor::Config.house_power_excluded_sensors
          custom = Sensor::Config.sensors_for_build.grep(Sensor::Definitions::CustomPower) - excluded
          with_grid_shares(custom.map(&:name))
        end
      end

      def with_grid_shares(names)
        names + names.filter_map { :"#{it}_grid" if Sensor::Registry[:"#{it}_grid"] }
      end

      def sensors_for_summary_aggregation(aggregation_type)
        Sensor::Config.sensors_for_build.select do |sensor|
          sensor.store_in_summary? &&
            sensor.summary_aggregations.include?(aggregation_type)
        end
      end
    end

    # `prefetched` carries the query results Influx::DailyBatch has already
    # fetched for this day, as `{ sum:, aggregation: }`. Without it the two
    # queries are run here, one day at a time. `meter_diffs` is the
    # Influx::DailyDiffs of the batch. `states` is the
    # Influx::DailyStates of the batch. `tiers` is the Influx::DailyTiers of
    # the build, nil while no price has tiers. `dynamic` is the
    # Sensor::SummaryDynamic of the build, nil while no price is dynamic.
    def initialize(timeframe, prefetched: nil, meter_diffs: nil, states: nil, tiers: nil, dynamic: nil)
      raise ArgumentError unless timeframe.day?

      @timeframe = timeframe
      @prefetched = prefetched
      @meter_diffs = meter_diffs
      @states = states
      @tiers = tiers
      @dynamic = dynamic
    end

    attr_reader :timeframe, :prefetched

    # The energy per tier of the tariff after #call (see #tier_values_of)
    attr_reader :tier_values

    # The money of a dynamic price after #call (see Sensor::SummaryDynamic)
    attr_reader :dynamic_values

    def call
      raw_data = collect_all_sensor_data
      calculated_data = collect_calculated_sensor_data(raw_data)

      # Merge raw and calculated data
      all_data = raw_data.merge(calculated_data)

      # Data validation and cleanup
      clean_invalid_sensor_values(all_data)
      apply_value_corrections(all_data)
      @tier_values = tier_values_of(raw_data, all_data)
      @dynamic_values = @dynamic ? @dynamic.values(timeframe.date, all_data) : {}

      Sensor::Data::Single.new(all_data, timeframe:)
    end

    private

    # The energy per tier of the tariff: { [sensor_name, :sum_tier2] => Wh, ... }
    # (see Sensor::SummaryTiers). While a price has tiers, a day without the
    # tiers of a price gets a nil for each of its tier values, which removes
    # the values of an earlier build (see Writer#cleanup_empty_values).
    def tier_values_of(raw_data, all_data)
      return {} unless @tiers

      empty = self.class.tier_sensor_names.product(Sensor::SummaryTiers.in_use.values).index_with(nil)
      plan = @tiers.plans[timeframe.date]
      return empty unless plan

      queried = @tiers.call[timeframe.date]
      empty.merge(Sensor::SummaryTiers.new(queried:, derived: plan.derived, raw_sums: raw_data, sums: all_data).call)
    end

    def collect_all_sensor_data
      non_sum_aggregations = needed_aggregations - [:sum]

      tasks = [
        (defer { collect_sum_data } if needed_aggregations.include?(:sum)),
        (defer { collect_meter_data } if meter_sensor_names.any?),
        (defer { collect_state_data } if state_sensor_names.any?),
        (defer { collect_combined_non_sum_aggregations(non_sum_aggregations) } if non_sum_aggregations.any?),
      ]

      tasks.compact.each_with_object({}) { |task, result| result.merge!(task.call) }
    end

    # The queries are independent, so they run in parallel - unless the
    # rows already came in through a batch, where there is no IO left to
    # overlap and a thread would only add overhead.
    def defer(&block)
      return block if prefetched

      future = Concurrent::Future.execute(&block)
      -> { future.value! }
    end

    def collect_calculated_sensor_data(raw_data)
      # Create a temporary Data::Single object to access raw data for calculations
      temp_data = Sensor::Data::Single.new(raw_data, timeframe:)

      needed_aggregations.each_with_object({}) do |aggregation_type, result|
        calculated_sensors_for_aggregation(aggregation_type).each do |sensor|
          value = calculate_sensor_value(sensor, aggregation_type, temp_data)
          result[[sensor.name, aggregation_type]] = value if value.present?
        end
      end
    end

    def calculate_sensor_value(sensor, aggregation_type, summary_data)
      # Resolved once: #dependencies re-evaluates the definition's block on
      # every call, and this runs for every sensor of every summary row.
      dependencies = sensor.dependencies(context: :influx)

      # Build dependency data using Array-Key format for the calculated sensor
      dependency_data =
        dependencies.to_h do |dep_name|
          value = get_dependency_value(dep_name, aggregation_type, summary_data)
          [[dep_name, aggregation_type], value]
        end

      data = Sensor::Data::Single.new(dependency_data, timeframe:)
      # Extract dependency values as explicit parameters (keyword arguments)
      dependency_values =
        dependencies.index_with { |dep_name| data.public_send(dep_name) }
      sensor.calculate(**dependency_values)
    end

    def get_dependency_value(sensor_name, aggregation_type, summary_data)
      dep_sensor = Sensor::Registry[sensor_name]

      # If dependency is calculated and not stored, calculate it recursively
      if dep_sensor.calculated? && !dep_sensor.store_in_summary?
        calculate_sensor_value(dep_sensor, aggregation_type, summary_data)
      elsif dep_sensor.store_in_summary?
        # Otherwise get it from summary_data (if stored and available)
        # Only try to access if the sensor is actually stored in summary
        summary_data.public_send(sensor_name, aggregation_type)
      end
    end

    def calculated_sensors_for_aggregation(aggregation_type)
      Sensor::Config.sensors_for_build.select do |s|
        s.store_in_summary? &&
          s.summary_aggregations.include?(aggregation_type) && s.calculated? &&
          !sensor_has_influx_data?(s)
      end
    end

    def collect_sum_data
      sensors = sensors_for_aggregation(:sum)
      return {} if sensors.empty?

      # Use Integral query for sum values
      sum_query_result =
        prefetched&.dig(:sum) ||
          Sensor::Query::Helpers::Influx::Integral.new(
            sensors.map(&:name),
            timeframe,
          ).call

      sensors.to_h do |sensor|
        # Only try to access sensors that have accessor methods defined
        if sum_query_result.respond_to?(sensor.name)
          value = sum_query_result.public_send(sensor.name)
          [[sensor.name, :sum], value]
        else
          # Skip sensors that don't have data (not configured or no data available)
          [[sensor.name, :sum], nil]
        end
      end
    end

    # The daily increase of each meter, from the shared diffs. Without them
    # the day reads all meters in one program of its own.
    def collect_meter_data
      meter_diffs = @meter_diffs || Sensor::Query::Helpers::Influx::DailyDiffs.new([timeframe.date], meter_sensor_names)
      diffs = meter_diffs.call[timeframe.date]

      meter_sensor_names.to_h { [[it, :sum], diffs[it]] }
    end

    # The aggregations of each state that its sensor stores, from the states
    # of the batch. Without them the day reads all states in one program of
    # its own.
    def collect_state_data
      states = @states || Sensor::Query::Helpers::Influx::DailyStates.new([timeframe.date], state_sensor_names)
      values = states.call

      state_sensor_names.each_with_object({}) do |name, result|
        (Sensor::Registry[name].summary_aggregations & STATE_AGGREGATIONS).each do |aggregation|
          result[[name, aggregation]] = values.dig(timeframe.date, name, aggregation)
        end
      end
    end

    def collect_combined_non_sum_aggregations(aggregation_types)
      all_sensors = collect_sensors_for_aggregation_types(aggregation_types)
      return {} if all_sensors.empty?

      aggregation_query_result = fetch_aggregation_data(all_sensors)
      build_aggregation_result(
        all_sensors,
        aggregation_types,
        aggregation_query_result,
      )
    end

    def collect_sensors_for_aggregation_types(aggregation_types)
      aggregation_types
        .flat_map { |agg_type| sensors_for_aggregation(agg_type) }
        .uniq
    end

    def fetch_aggregation_data(all_sensors)
      prefetched&.dig(:aggregation) ||
        Sensor::Query::Helpers::Influx::Aggregation.new(
          all_sensors.map(&:name),
          timeframe,
        ).call
    end

    def build_aggregation_result(all_sensors, aggregation_types, query_result)
      result = {}

      all_sensors.each do |sensor|
        next unless query_result.respond_to?(sensor.name)

        collect_sensor_aggregations(
          sensor,
          aggregation_types,
          query_result,
          result,
        )
      end

      result
    end

    def collect_sensor_aggregations(
      sensor,
      aggregation_types,
      query_result,
      result
    )
      sensor.summary_aggregations.each do |aggregation_type|
        next if should_skip_aggregation?(aggregation_type, aggregation_types)

        value = query_result.public_send(sensor.name, aggregation_type)
        result[[sensor.name, aggregation_type]] = value
      end
    end

    def should_skip_aggregation?(aggregation_type, requested_types)
      aggregation_type == :sum || requested_types.exclude?(aggregation_type)
    end

    def sensors_for_aggregation(aggregation_type)
      self.class.sensors_for_aggregation(aggregation_type)
    end

    def sensor_has_influx_data?(sensor)
      Sensor::Config.configured?(sensor.name)
    end

    def needed_aggregations
      @needed_aggregations ||= self.class.needed_aggregations
    end

    def meter_sensor_names
      @meter_sensor_names ||= self.class.meter_sensor_names
    end

    def state_sensor_names
      @state_sensor_names ||= self.class.state_sensor_names
    end

    # ============================================
    # Data validation and cleanup
    # ============================================

    def clean_invalid_sensor_values(all_data)
      # Create temporary Data::Single object for helper methods
      temp_data = Sensor::Data::Single.new(all_data, timeframe:)
      nullify_sums_without_corresponding_max(temp_data, all_data)
      fix_grid_sensors_against_base_sensors(temp_data, all_data)
      clamp_values_to_sensor_ranges(all_data)
    end

    # The `integral()` function in InfluxDB returns `0` when no data is available,
    # but we want to store `nil` in this case.
    #
    # We can fix this, because we have the `max` values available, which ARE
    # `nil` when no data is available
    def nullify_sums_without_corresponding_max(summary_data, all_data)
      sensors_with_sum_and_max.each do |sensor|
        sensor_name = sensor.name

        # Check if sensor has both sum and max aggregations available
        has_sum = sensor_aggregation?(summary_data, sensor_name, :sum)
        has_max = sensor_aggregation?(summary_data, sensor_name, :max)

        next unless has_sum && has_max

        # Get max value to check if it's nil
        max_value =
          get_sensor_aggregation_value(summary_data, sensor_name, :max)

        # Nullify sum if max is nil
        if max_value.nil?
          set_sensor_aggregation_value(all_data, sensor_name, :sum, nil)
        end
      end
    end

    # Fix the power-splitter sums against the sensor they are a share of:
    # nullify them when that sensor has no value, and cap them at it, because a
    # share cannot exceed the whole. Without the cap a Power Splitter reporting
    # too much (meter failure, rounding) propagates: the PV share turns negative
    # and, for the grid sources, the target the consumers are scaled to grows.
    def fix_grid_sensors_against_base_sensors(summary_data, all_data)
      summary_data.sensor_names.each do |sensor_name|
        sensor = Sensor::Registry[sensor_name]
        next unless sensor.category == :power_splitter
        next unless sensor_aggregation?(summary_data, sensor_name, :sum)

        base_sensor_name = sensor.corresponding_base_sensor.name
        base_sum_value =
          get_sensor_aggregation_value(summary_data, base_sensor_name, :sum)
        sum_value = get_sensor_aggregation_value(summary_data, sensor_name, :sum)

        if base_sum_value.nil?
          set_sensor_aggregation_value(all_data, sensor_name, :sum, nil)
        elsif sum_value && sum_value > base_sum_value
          set_sensor_aggregation_value(
            all_data,
            sensor_name,
            :sum,
            base_sum_value,
          )
        end
      end
    end

    # Helper methods for working with Sensor::Data::Single objects
    def sensor_aggregation?(summary_data, sensor_name, aggregation)
      summary_data.respond_to?(sensor_name) &&
        summary_data.raw_data.key?([sensor_name, aggregation])
    end

    def get_sensor_aggregation_value(summary_data, sensor_name, aggregation)
      return unless sensor_aggregation?(summary_data, sensor_name, aggregation)

      summary_data.public_send(sensor_name, aggregation)
    end

    def set_sensor_aggregation_value(all_data, sensor_name, aggregation, value)
      # Modify the all_data hash directly
      key = [sensor_name, aggregation]
      all_data[key] = value
    end

    def sensors_with_sum_and_max
      @sensors_with_sum_and_max ||=
        Sensor::Config.sensors_for_build.select do |s|
          s.store_in_summary? && s.summary_aggregations.include?(:sum) &&
            s.summary_aggregations.include?(:max)
        end
    end

    # ============================================
    # Value correction
    # ============================================

    def apply_value_corrections(all_data)
      sums = all_data.each_with_object({}) { |((name, aggregation), value), result| result[name] = value if aggregation == :sum }
      self.class.correct(sums)
      sums.each { |name, value| all_data[[name, :sum]] = value }
    end

    # Clamp sensor values to their defined valid ranges
    # This ensures physically impossible values (like negative power generation) are corrected
    def clamp_values_to_sensor_ranges(all_data)
      all_data.each do |(sensor_name, aggregation), value|
        sensor = Sensor::Registry[sensor_name]
        all_data[[sensor_name, aggregation]] = sensor.clamp_value(value)
      end
    end
  end
end
