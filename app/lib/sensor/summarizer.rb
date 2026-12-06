module Sensor
  class Summarizer
    # How many days one run pulls from InfluxDB in a single Flux program.
    #
    # Larger batches keep getting a little faster, but the gain flattens out
    # and a batch is also what one request, one failure and one step of the
    # progress bar cover. Measured over 7 days of data at the real 5s rate,
    # a batch stays at 1.7s even with InfluxDB throttled to half a core -
    # well inside the HTTP read timeout, which doubling this would start to
    # eat into.
    #
    # Note what the batching does and does not buy: InfluxDB reads the same
    # data either way (allocations differ by under 6%), so the speedup comes
    # from spreading a batch over the cores rather than from doing less. With
    # no spare cores it is a wash - while the single transaction per batch
    # helps regardless, and most of all on a spinning disk.
    CHUNK_SIZE = 7
    public_constant :CHUNK_SIZE

    # How many days a page builds in its own request. The page of the build
    # (see Summary::Builder::Component) costs a request of its own and then
    # loads the page again, which for a day or two takes longer than the build
    # itself. More days need it for its progress bar.
    INLINE_DAYS = 2
    public_constant :INLINE_DAYS

    # Builds a few days at once and returns the days that are left for the
    # page of the build: none, or all of them
    def self.build_few(dates)
      return dates if dates.size > INLINE_DAYS

      new(dates).call
      []
    end

    # Summarize a single date, a range of dates or a timeframe
    def self.call(date_or_timeframe)
      case date_or_timeframe
      when Date
        new([date_or_timeframe]).call
      when Range
        # Days that turn out to be fresh are dropped in #pending_summaries, so
        # a range with gaps costs no more than the days it really has to build.
        new(date_or_timeframe.to_a).call
      when Timeframe
        raise ArgumentError if date_or_timeframe.now?

        new(Summary.missing_or_stale_days_for(date_or_timeframe)).call
      else
        raise ArgumentError,
              "Expected Date, Range or Timeframe, got #{date_or_timeframe.class}"
      end
    end

    def initialize(dates)
      @dates = Array(dates)
    end

    attr_reader :dates

    # Returns the number of days that were (re)built
    def call
      dates.each_slice(CHUNK_SIZE).sum { |chunk| process(chunk) }
    end

    private

    # ============================================
    # One chunk of days
    # ============================================

    def process(chunk)
      pending = pending_summaries(chunk)
      return 0 if pending.empty?

      revision = read_tariff

      # Each step waits for InfluxDB, so it overlaps with the queries and the
      # build of the values. It needs no database once made.
      dates = pending.map(&:first)
      steps = start_steps(dates)
      schedule = schedule_for_build
      tiers = tiers_for(dates, schedule)
      dynamic = dynamic_for(dates, schedule)
      batch = batch_for(dates)

      # Building the values needs no transaction, and holding one open across
      # every InfluxDB query of a chunk would keep it running for as long as
      # the slowest of them.
      built = build(pending, batch ? batch.call : {}, batch, tiers:, dynamic:)
      steps.each(&:result)
      persist(built, steps, revision) ? built.size : 0
    end

    # The tariff as it is now, before the chunk queries InfluxDB. A change of
    # a price during an earlier chunk of the same run counts as well, so the
    # number of tiers is read again (see Price.tier_count_in_use).
    def read_tariff
      Current.tier_count_in_use = nil
      Current.dynamic_names = nil
      Price::Invalidation.revision
    end

    # Days whose summary is missing or stale, paired with the record to write.
    # Checked before any InfluxDB query, so a day that turns out to be fresh
    # costs nothing.
    def pending_summaries(chunk)
      existing = Summary.where(date: chunk).index_by(&:date)

      chunk.filter_map do |date|
        summary = existing[date] || Summary.new(date:)
        next unless summary.new_record? || summary.stale?(current_tolerance: 0)

        [date, summary]
      end
    end

    # A run of each step with something to do, on each day of the build (see
    # Summary::Steps)
    def start_steps(dates)
      steps = Summary::Steps.enabled
      return [] if steps.empty?

      # The steps share what they read alike, for example the curves of the
      # cars, so one Flux program reads it (see Summary::Steps.shared)
      shared = Summary::Steps.shared(dates)
      steps.map { StepRun.new(it, dates, shared) }
    end

    # Each day reads the meters and the states from the batch, the tiers and
    # the money of a dynamic price
    def build(pending, prefetched, batch, tiers:, dynamic:)
      pending.map do |date, summary|
        builder =
          Sensor::SummaryBuilder.new(
            Timeframe.new(date.iso8601),
            prefetched: prefetched[date],
            meter_diffs: batch&.meter_diffs,
            states: batch&.states,
            tiers:,
            dynamic:,
          )
        data = builder.call

        # The energy per tier and the money of a dynamic price come on top
        # (see Sensor::SummaryBuilder#tier_values and #dynamic_values)
        records = [data.raw_data, builder.tier_values, builder.dynamic_values].sum([]) { summary_records(date, it) }

        {
          date:,
          new_record: summary.new_record?,
          records:,
          # Zero is a value of its own (the battery simply did not charge),
          # only nil means there was no data at all
          valid_records: records.reject { |record| record[:value].nil? },
        }
      end
    end

    # A single day is left to the per-day queries: batching one day would only
    # build the same pipelines under a cache key nothing else shares.
    def batch_for(dates)
      return if dates.size < 2

      Sensor::Query::Helpers::Influx::DailyBatch.new(
        dates,
        sum_sensor_names: Sensor::SummaryBuilder.sum_sensor_names,
        aggregation_sensor_names:
          Sensor::SummaryBuilder.aggregation_sensor_names,
        meter_sensor_names: Sensor::SummaryBuilder.meter_sensor_names,
        state_sensor_names: Sensor::SummaryBuilder.state_sensor_names,
      )
    end

    # The prices of the tiers and of the dynamic prices, shared by both. A
    # fixed tariff reads no prices for the build.
    def schedule_for_build
      Price::Schedule.new if Price.tiers_in_use? || Price.dynamic_in_use?
    end

    # The energy per tier of the tariff (see Influx::DailyTiers), nil while
    # no price has tiers. It starts at once, so it runs beside the other
    # queries of the chunk.
    def tiers_for(dates, schedule)
      return unless Price.tiers_in_use?

      Sensor::Query::Helpers::Influx::DailyTiers.new(dates, Sensor::SummaryBuilder.tier_sensor_names, schedule:).tap do |tiers|
        Concurrent::Future.execute { tiers.call } if tiers.plans.any?
      end
    end

    # The money of the days with a dynamic price (see Sensor::SummaryDynamic),
    # nil while no price is dynamic. Its queries start at once as well.
    def dynamic_for(dates, schedule)
      return unless Price.dynamic_in_use?

      Sensor::SummaryDynamic.new(dates, schedule:).start
    end

    # ============================================
    # Database persistence
    # ============================================

    # Everything a chunk writes goes into one transaction: on a spinning disk
    # each commit costs an fsync, which dominated the writes when every day
    # committed on its own.
    #
    # The steps write in the same transaction (see StepRun#persist)
    #
    # A change of the tariff while the chunk waited for InfluxDB deleted its
    # days, and the values of the chunk follow the old tariff. The chunk
    # then writes nothing, so its days stay missing and build again later.
    # False in that case.
    def persist(built, steps, revision)
      ActiveRecord::Base.transaction do
        Price::Invalidation.lock
        raise ActiveRecord::Rollback if Price::Invalidation.revision != revision

        Writer.new(built).call
        steps.each(&:persist)
        true
      end
    end

    # ============================================
    # Record building
    # ============================================

    def summary_records(date, values)
      # Direct enumeration with each_with_object for better performance
      values.each_with_object([]) do |(key, value), records|
        next unless key.is_a?(Array) && key.length == 2

        sensor_name, aggregation = key
        next unless sensor_name.is_a?(Symbol) && aggregation.is_a?(Symbol)

        records << {
          field: sensor_name.to_s,
          aggregation: aggregation.to_s,
          value: (value if recorded?(sensor_name, date)),
          date:,
        }
      end
    end

    # A day on which the sensor records nothing, like a car outside its period
    # of use, gets no value, and #cleanup_empty_values removes an existing one
    def recorded?(sensor_name, date)
      definition = Sensor::Registry.find(sensor_name)
      definition.nil? || definition.recorded_on?(date)
    end
  end
end
