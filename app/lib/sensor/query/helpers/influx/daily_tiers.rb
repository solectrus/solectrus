module Sensor
  module Query
    module Helpers
      module Influx
        # The energy of the tiers of the prices with tiers (#6250), the
        # electricity price and the grid fee, on many days, in one Flux
        # program of RangeIntegrals. Each window is the integral over its
        # range, the pipeline of the daily sum (see DailyBatch): an explicit
        # range keeps the pushdown.
        #
        # One tier of each price on a day is never queried: it is the daily
        # sum minus the other tiers of that price (see Sensor::SummaryTiers). This is the tier with the
        # most windows, so a tariff with a cheap night (00:00-06:00 and
        # 22:00-24:00) reads one window per day, the day tier. A tier that
        # covers the whole day, like a Sunday in the night tier, needs no
        # query at all.
        #
        # The integral of a window covers its samples alone. The segment
        # between the last sample before a tier boundary and the first sample
        # after it is not split: it goes to the tier that is not queried.
        # Splitting it needs the samples around each boundary, which costs
        # more than all windows together. Midnight is no such boundary,
        # because the daily sums end there as well.
        #
        # Sensor::Summarizer runs it beside the programs of Influx::DailyBatch.
        class DailyTiers
          # How the tiers of a day are read: the tiers with their time ranges
          # to query, as { [name, tier] => ranges }, and the tier of each
          # price that is the rest, as { name => tier }
          Plan = ::Data.define(:queried, :derived)
          public_constant :Plan

          def initialize(dates, sensor_names, schedule:)
            @sensor_names = sensor_names
            @plans = dates.select { schedule.tiered_on?(it) }.index_with { plan(schedule, it) }
            # Read once, also when two threads ask (see Sensor::SummaryBuilder)
            @result = Concurrent::Delay.new { fetch }
          end

          attr_reader :plans

          # { Date => { [name, tier] => { sensor_name => Wh } } } of the queried
          # tiers
          def call = @result.value!

          private

          def fetch
            ranges = plans.each_with_object({}) do |(date, plan), result|
              plan.queried.each { |key, list| result[[date, *key]] = list }
            end
            values = RangeIntegrals.new(@sensor_names, ranges).call

            plans.to_h { |date, plan| [date, plan.queried.keys.index_with { values[[date, *it]] }.compact] }
          end

          # The tier of each price with the most ranges is the rest. Tier 1
          # wins a tie, so a tie reads the stored tiers directly. A price
          # without windows on the day has no stored tiers to read.
          def plan(schedule, date)
            queried = {}
            derived = {}
            PriceTiers::TIERED_NAMES.each do |name|
              next if schedule.windows_on(name, date).none?

              ranges = schedule.tier_ranges(name, date.in_time_zone, date.next_day.in_time_zone)
              derived[name.to_sym] = ranges.keys.max_by { |tier| [ranges[tier].size, tier == 1 ? 1 : 0] }
              ranges.except(derived[name.to_sym]).each { |tier, list| queried[[name.to_sym, tier]] = list }
            end

            Plan.new(queried:, derived:)
          end
        end
      end
    end
  end
end
