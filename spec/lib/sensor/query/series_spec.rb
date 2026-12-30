describe Sensor::Query::Series do
  subject(:series_query) { described_class.new([:house_power], timeframe) }

  before do
    # Mock ApplicationPolicy to allow heatpump sensors
    stub_feature(:heatpump)
  end

  describe '#call' do
    subject(:result) { series_query.call }

    before do
      # Pinned to a date in mid-month, not merely frozen: a window that reaches
      # over midnight into another month falls on two days that divide the
      # monthly base fee by a different number of days, and the hourly share is
      # then neither of the two.
      travel_to Time.zone.local(2025, 3, 15, 12, 0)

      # Setup test data with house_power and heatpump_power (which should be subtracted)
      influx_batch do
        add_influx_point(
          name: Sensor::Config.measurement(:house_power),
          fields: {
            Sensor::Config.field(:house_power) => 2000.0,
          },
          time: 90.minutes.ago,
        )

        add_influx_point(
          name: Sensor::Config.measurement(:heatpump_power),
          fields: {
            Sensor::Config.field(:heatpump_power) => 500.0,
          },
          time: 90.minutes.ago,
        )

        add_influx_point(
          name: Sensor::Config.measurement(:house_power),
          fields: {
            Sensor::Config.field(:house_power) => 2200.0,
          },
          time: 60.minutes.ago,
        )

        add_influx_point(
          name: Sensor::Config.measurement(:heatpump_power),
          fields: {
            Sensor::Config.field(:heatpump_power) => 600.0,
          },
          time: 60.minutes.ago,
        )
      end
    end

    context 'when timeframe is hours' do
      let(:timeframe) { Timeframe.new('P2H') }

      it 'returns time series data with proper structure' do
        expect(result).to be_a(Sensor::Data::Series)

        # Series data uses meta-aggregation access pattern: sensor(:meta_agg, :agg)
        house_power_series = result.house_power(:avg, :avg)
        expect(house_power_series).not_to be_empty

        # Check that each time point has the expected structure.
        # Values may be nil for empty aggregateWindow buckets (Flux emits
        # them by default), so charts can render real data gaps as breaks.
        house_power_series.each do |time, value|
          expect(time).to be_a(Time)

          next if value.nil?

          expect(value).to be_a(Numeric)
          expect(value).to be >= 0
          expect(value).to be <= 2200.0
        end
      end

      it 'returns series with proper time ordering' do
        house_power_series = result.house_power(:avg, :avg)
        dates = house_power_series.keys

        expect(dates).to eq(dates.sort)
      end

      it 'preserves nil values for empty aggregateWindow buckets' do
        # Only two data points were inserted across the 2-hour timeframe,
        # so most 5-minute buckets are empty. They must surface as nil
        # (not be filtered out) so Chart.js renders real data gaps as
        # visible breaks instead of bridging them.
        house_power_series = result.house_power(:avg, :avg)

        expect(house_power_series.values).to include(nil)
      end
    end

    context 'when timeframe is a day' do
      let(:timeframe) { Timeframe.day }

      it 'returns multiple data points for daily charts' do
        expect(result).to be_a(Sensor::Data::Series)

        house_power_series = result.house_power(:avg, :avg)
        expect(house_power_series.length).to be > 1
      end
    end

    context 'when timeframe is now' do
      let(:timeframe) { Timeframe.now }

      it 'returns empty result' do
        expect(result).to eq({})
      end
    end

    # A data point of a finance sensor is a rate here, not an amount: it comes
    # from a power reading. The base fee therefore joins as a rate as well, and
    # the same amount lands on every bucket.
    context 'with a base fee' do
      subject(:series_query) do
        described_class.new(%i[grid_import_power grid_costs], timeframe)
      end

      let(:timeframe) { Timeframe.new('P2H') }

      before do
        Price.delete_all
        Price.create!(
          name: :electricity,
          amount_per_kwh: 0.30,
          amount_per_month: 30,
          starts_at: 1.year.ago.to_date,
        )

        influx_batch do
          [90, 60].each do |minutes_ago|
            add_influx_point(
              name: Sensor::Config.measurement(:grid_import_power),
              fields: {
                Sensor::Config.field(:grid_import_power) => 1000.0,
              },
              time: minutes_ago.minutes.ago,
            )
          end
        end
      end

      it 'adds the hourly share of the base fee to every data point' do
        hourly_fee = 30.0 / Date.current.end_of_month.day / 24
        power = result.grid_import_power(:avg, :avg).values
        costs = result.grid_costs(:avg, :avg).values

        # A bucket without a reading draws nothing, but the connection it pays
        # for is there all the same, so the fee falls due on it as well.
        expected =
          power.map { |watt| (watt.to_f * 0.30 / 1000.0) + hourly_fee }

        expect(power.compact).not_to be_empty
        expect(costs).to match(expected.map { |value| be_within(0.0001).of(value) })
      end
    end

    # A rate as well, so it adds up with the base fee that it lowers
    context 'with a bonus of the contract' do
      subject(:series_query) do
        described_class.new(%i[grid_import_power grid_base_fee contract_bonus], timeframe)
      end

      let(:timeframe) { Timeframe.new('P2H') }

      before do
        Price.delete_all
        Price.create!(name: :electricity, amount_per_kwh: 0.30, starts_at: 1.year.ago.to_date)
        days = Date.current.beginning_of_month.prev_month..Date.current.end_of_month
        create_bonus(:contract, days.begin, days.count * 24, period_end: days.end)
        add_influx_point(
          name: Sensor::Config.measurement(:grid_import_power),
          fields: {
            Sensor::Config.field(:grid_import_power) => 1000.0,
          },
          time: 1.hour.ago,
        )
      end

      it 'gives its hourly share to every data point' do
        expect(result.contract_bonus(:avg, :avg).values).to be_present.and all(be_within(0.0001).of(1))
        expect(result.grid_base_fee(:avg, :avg).values).to be_present.and all(be_within(0.0001).of(-1))
      end
    end

    # 24 per day of the current month
    context 'with a flat reduction of the grid fee' do
      subject(:series_query) do
        described_class.new(%i[grid_import_power grid_base_fee grid_fee_reduction], Timeframe.new('P2H'))
      end

      before do
        Price.delete_all
        Price.create!(name: :electricity, amount_per_kwh: 0.30, starts_at: 1.year.ago.to_date)
        Price.create!(name: :grid_fee, reduction_per_year: Time.days_in_year(1.hour.ago.year) * 24, starts_at: 1.year.ago.to_date)
        add_influx_point(name: Sensor::Config.measurement(:grid_import_power), fields: { Sensor::Config.field(:grid_import_power) => 1000.0 }, time: 1.hour.ago)
      end

      it 'gives its hourly share to every data point' do
        expect(series_query.call.grid_fee_reduction(:avg, :avg).values).to be_present.and all(be_within(0.15).of(1))
        expect(series_query.call.grid_base_fee(:avg, :avg).values).to be_present.and all(be_within(0.15).of(-1))
      end
    end

    # Buckets are cut on the configured timezone, not on UTC - otherwise a
    # daily bucket in Europe/Berlin would end at 02:00 local time and every
    # local day would be split across two of them.
    context 'with daily buckets' do
      subject(:series_query) do
        described_class.new(
          [:house_power],
          timeframe,
          interval: 1.day,
          timestamp_method: :to_time,
        )
      end

      let(:timeframe) do
        Timeframe.new("#{Date.current - 2.days}..#{Date.current}")
      end

      it 'cuts them on local midnight' do
        times = result.house_power(:avg, :avg).keys

        # The last bucket ends with the timeframe, the earlier ones on
        # midnight - in UTC they would end at 02:00 local time instead.
        expect(times[..-2].map { |time| time.strftime('%H:%M') }).to all(eq('00:00'))
      end
    end
  end

  describe '#call with a non-default aggregation' do
    let(:base_day) { Date.current + 1.day }
    let(:timeframe) { Timeframe.new(base_day.to_s) }
    let(:morning) { base_day.in_time_zone.change(hour: 10) }

    # Both samples fall into the 10:00-11:00 bucket, right-edge stamped 11:00.
    let(:bucket) { morning + 1.hour }

    before do
      freeze_time

      influx_batch do
        add_influx_point(
          name: Sensor::Config.measurement(:house_power),
          fields: {
            Sensor::Config.field(:house_power) => 1000.0,
          },
          time: morning + 5.minutes,
        )
        add_influx_point(
          name: Sensor::Config.measurement(:house_power),
          fields: {
            Sensor::Config.field(:house_power) => 3000.0,
          },
          time: morning + 10.minutes,
        )
      end
    end

    def build_series(aggregation:)
      described_class.new(
        [:house_power],
        timeframe,
        timestamp_method: :to_time,
        interval: 1.hour,
        aggregation:,
      )
    end

    it 'sums the bucket when aggregation: :sum' do
      series = build_series(aggregation: :sum).call.house_power(:sum, :sum)
      expect(series[bucket]).to eq(4000.0)
    end

    it 'averages the bucket when aggregation: :avg (the default)' do
      series = build_series(aggregation: :avg).call.house_power(:avg, :avg)
      expect(series[bucket]).to eq(2000.0)
    end

    it 'rejects an unsupported aggregation' do
      expect do
        described_class.new([:house_power], timeframe, aggregation: :median)
      end.to raise_error(ArgumentError, /Unsupported aggregation/)
    end
  end

  describe 'forecast mode (with timestamp_method and interval)' do
    subject(:series_query) do
      described_class.new(
        [:house_power],
        timeframe,
        timestamp_method: :to_time,
        interval: 15.minutes,
      )
    end

    let(:timeframe) do
      Timeframe.new("#{Date.current + 1.day}..#{Date.current + 3.days}")
    end

    before do
      freeze_time

      influx_batch do
        # Create data at 15-minute intervals across multiple days
        96.times do |i|
          time = (Date.current + 1.day).beginning_of_day + (i * 15).minutes
          add_influx_point(
            name: Sensor::Config.measurement(:house_power),
            fields: {
              Sensor::Config.field(:house_power) =>
                (8...16).cover?(time.hour) ? 1000 : 0,
            },
            time:,
          )
        end

        48.times do |i|
          time = (Date.current + 2.days).beginning_of_day + (i * 15).minutes
          add_influx_point(
            name: Sensor::Config.measurement(:house_power),
            fields: {
              Sensor::Config.field(:house_power) =>
                (8...16).cover?(time.hour) ? 1000 : 0,
            },
            time:,
          )
        end
      end
    end

    it 'returns high-resolution timestamp data across multiple days' do
      result = series_query.call

      expect(result).to be_a(Sensor::Data::Series)

      series = result.house_power(:avg, :avg)
      expect(series).not_to be_empty

      # Should have many data points at 15-minute intervals
      timestamps = series.keys
      expect(timestamps.length).to be > 50

      # All keys should be timestamps, not dates
      expect(timestamps).to all(be_a(Time))

      # Verify 15-minute intervals (sample first few)
      intervals =
        timestamps.take(5).each_cons(2).map { |a, b| ((b - a) / 60).round }
      expect(intervals).to all(eq(15))

      # Data should span multiple days
      dates = timestamps.map(&:to_date)
      dates.uniq!
      expect(dates.length).to be >= 2
    end
  end

  describe 'forecast time-shift' do
    let(:base_day) { Date.current + 1.day }
    let(:timeframe) { Timeframe.new(base_day.to_s) }
    let(:start) { base_day.in_time_zone.change(hour: 10) }

    before { freeze_time }

    def add_point(sensor, time, value)
      add_influx_point(
        name: Sensor::Config.measurement(sensor),
        fields: {
          Sensor::Config.field(sensor) => value,
        },
        time:,
      )
    end

    context 'with only a forecast sensor' do
      subject(:series_query) do
        described_class.new(
          [:inverter_power_forecast],
          timeframe,
          timestamp_method: :to_time,
          interval: 15.minutes,
        )
      end

      before do
        influx_batch do
          8.times do |i|
            add_point(
              :inverter_power_forecast,
              start + (i * 15).minutes,
              (i + 1) * 1000,
            )
          end
        end
      end

      it 'shifts each sample back by 7.5 minutes (half the cadence)' do
        series =
          series_query.call.inverter_power_forecast(:avg, :avg)
        expect(series).not_to be_empty

        # Without the shift, the sample stored at 10:00 would land in the
        # 10:15 bucket; the -7.5 min shift moves it into the 10:00 bucket.
        expect(series[start]).to eq(1000)
        expect(series[start + 15.minutes]).to eq(2000)
        expect(series[start + 1.hour + 45.minutes]).to eq(8000)
      end
    end

    context 'with a forecast sensor mixed with a non-forecast sensor' do
      subject(:series_query) do
        described_class.new(
          %i[inverter_power_forecast house_power],
          timeframe,
          timestamp_method: :to_time,
          interval: 15.minutes,
        )
      end

      before do
        influx_batch do
          4.times do |i|
            time = start + (i * 15).minutes
            add_point(:inverter_power_forecast, time, (i + 1) * 1000)
            add_point(:house_power, time, (i + 1) * 500)
          end
        end
      end

      it 'aligns forecast and live data on the same right-edge grid' do
        result = series_query.call
        forecast = result.inverter_power_forecast(:avg, :avg)
        house = result.house_power(:avg, :avg)

        # Forecast sample at `start` is shifted to start-7.5m by the per-stream
        # -cadence/2 and lands in bucket [start-15m, start) stamped at `start`.
        expect(forecast[start]).to eq(1000)

        # House sample at `start` lands in bucket [start, start+15m) stamped
        # at start+15m. Both sensors share the 15-min right-edge grid so the
        # tooltip can pair them without index drift.
        expect(house[start + 15.minutes]).to eq(500)
      end
    end

    context 'when called with interpolate: true' do
      subject(:series_query) do
        described_class.new(
          [:inverter_power_forecast],
          timeframe,
          timestamp_method: :to_time,
          interval: 15.minutes,
        )
      end

      before do
        influx_batch do
          4.times do |i|
            add_point(
              :inverter_power_forecast,
              start + (i * 15).minutes,
              (i + 1) * 1000,
            )
          end
        end
      end

      it 'bypasses the time-shift (plain interpolation query)' do
        # Without other (non-forecast) sensors in the same query, alignment
        # is irrelevant: provider samples already sit on the requested grid,
        # so we keep the simpler plain pipeline.
        series =
          series_query.call(interpolate: true).inverter_power_forecast(
            :avg,
            :avg,
          )
        expect(series).not_to be_empty

        expect(series[start]).to be_nil
        expect(series[start + 15.minutes]).to be_present
      end
    end

    context 'when interpolate mixes a sparse forecast with a dense sensor' do
      subject(:series_query) do
        described_class.new(
          %i[inverter_power_forecast house_power],
          timeframe,
          timestamp_method: :to_time,
          interval: 15.minutes,
        )
      end

      before do
        influx_batch do
          # Sparse 30m forecast: values only at :00 and :30
          4.times do |i|
            add_point(
              :inverter_power_forecast,
              start + (i * 30).minutes,
              (i + 1) * 1000,
            )
          end

          # Dense house_power sensor: 1-second samples ramping linearly,
          # so the true 15-min mean differs from the instant value at the
          # bucket edge.
          (0..(2 * 3600)).step(1) do |sec|
            add_point(:house_power, start + sec.seconds, sec)
          end
        end
      end

      it 'right-stamps the dense sensor mean at the bucket end' do
        result = series_query.call(interpolate: true)
        house = result.house_power(:avg, :avg)

        # Bucket [start, start+15m): seconds 0..899, mean ~= 449.5, stamped
        # at start+15m by aggregateWindow. Live data keeps its right-edge
        # stamp so the latest bucket doesn't appear to lag near "now".
        bucket_value = house[start + 15.minutes]
        expect(bucket_value).to be_within(5).of(449.5)
      end

      it 'densifies the sparse forecast to the requested interval' do
        result = series_query.call(interpolate: true)
        forecast = result.inverter_power_forecast(:avg, :avg)

        # Original samples at +0/+30/+60/+90 plus interpolated +15/+45/+75,
        # shifted by -15m (half the 30m cadence), then bucketed by 15-min
        # aggregateWindow yield right-edge stamps at start, +15, +30, +45.
        expect(forecast[start]).to be_present
        expect(forecast[start + 15.minutes]).to be_present
        expect(forecast[start + 30.minutes]).to be_present
        expect(forecast[start + 45.minutes]).to be_present
      end
    end
  end

  # inverter_power is calculated here (INFLUX_SENSOR_INVERTER_POWER is unset in
  # .env.test), so it is the sum of the two individual inverters -- a big roof
  # one and a small balcony one.
  describe 'a calculated sum over inverters with independent gaps' do
    subject(:series_query) do
      described_class.new(
        [:inverter_power],
        timeframe,
        timestamp_method: :to_time,
        interval: 5.minutes,
      )
    end

    let(:base_day) { Date.current + 1.day }
    let(:timeframe) { Timeframe.new(base_day.to_s) }
    let(:morning) { base_day.in_time_zone.change(hour: 10) }

    # Right-edge stamps of the three 5-minute buckets the samples fall into.
    def first_bucket = morning + 5.minutes
    def gap_bucket = morning + 10.minutes
    def last_bucket = morning + 15.minutes

    def add_inverter_point(sensor_name, value, time)
      add_influx_point(
        name: Sensor::Config.measurement(sensor_name),
        fields: {
          Sensor::Config.field(sensor_name) => value,
        },
        time:,
      )
    end

    def add_roof_points
      [2, 7, 12].each do |minutes|
        add_inverter_point(:inverter_power_1, 1800.0, morning + minutes.minutes)
      end
    end

    before { freeze_time }

    context 'when the roof inverter misses a bucket the balcony one covers' do
      before do
        influx_batch do
          add_inverter_point(:inverter_power_1, 1800.0, morning + 2.minutes)
          add_inverter_point(:inverter_power_1, 1800.0, morning + 12.minutes)

          [2, 7, 12].each do |minutes|
            add_inverter_point(:inverter_power_2, 107.0, morning + minutes.minutes)
          end
        end
      end

      it 'reports the gap instead of the balcony inverter alone' do
        series = series_query.call.inverter_power(:avg, :avg)

        expect(series[first_bucket]).to eq(1907.0)
        expect(series[gap_bucket]).to be_nil
        expect(series[last_bucket]).to eq(1907.0)
      end
    end

    context 'when the balcony inverter has no data in the timeframe at all' do
      before do
        influx_batch do
          add_roof_points
        end
      end

      it 'sums the inverters that do report' do
        series = series_query.call.inverter_power(:avg, :avg)

        expect(series[first_bucket]).to eq(1800.0)
        expect(series[gap_bucket]).to eq(1800.0)
        expect(series[last_bucket]).to eq(1800.0)
      end
    end

    context 'when the balcony inverter starts within the timeframe' do
      before do
        influx_batch do
          add_roof_points

          add_inverter_point(:inverter_power_2, 107.0, morning + 12.minutes)
        end
      end

      it 'leaves the buckets before it at the roof inverter' do
        series = series_query.call.inverter_power(:avg, :avg)

        expect(series[first_bucket]).to eq(1800.0)
        expect(series[gap_bucket]).to eq(1800.0)
        expect(series[last_bucket]).to eq(1907.0)
      end
    end
  end

  # heatpump_power is excluded from house_power in .env.test. Its source here
  # writes only on change and repeats the value every 5 minutes, so most of
  # the 30-second buckets of the last hour carry no sample of it.
  describe 'a sparse consumer excluded from house_power' do
    subject(:result) { described_class.new(%i[house_power heatpump_power], timeframe).call }

    let(:timeframe) { Timeframe.new('P1H') }
    let(:start) { Time.zone.local(2025, 3, 15, 11, 0) }

    def add_point(sensor_name, value, time)
      add_influx_point(
        name: Sensor::Config.measurement(sensor_name),
        fields: {
          Sensor::Config.field(sensor_name) => value,
        },
        time:,
      )
    end

    # The right edge of the 30-second bucket that ends at +offset+.
    def bucket(offset) = start + offset

    before do
      travel_to start + 1.hour

      influx_batch do
        (0...120).each { |i| add_point(:house_power, 2000.0, start + (i * 30).seconds + 10.seconds) }

        add_point(:heatpump_power, 800.0, start - 3.minutes)
        add_point(:heatpump_power, 500.0, start + 10.minutes + 10.seconds)
        add_point(:heatpump_power, 500.0, start + 15.minutes + 10.seconds)
        add_point(:heatpump_power, 300.0, start + 30.minutes + 10.seconds)
      end
    end

    it 'holds the last value between two samples' do
      expect(result.heatpump_power(:avg, :avg)[bucket(12.minutes)]).to eq(500.0)
      expect(result.house_power(:avg, :avg)[bucket(12.minutes)]).to eq(1500.0)
    end

    it 'holds the value up to 6 minutes after the sample' do
      expect(result.heatpump_power(:avg, :avg)[bucket(21.minutes + 30.seconds)]).to eq(500.0)
      expect(result.heatpump_power(:avg, :avg)[bucket(22.minutes)]).to be_nil
      expect(result.house_power(:avg, :avg)[bucket(22.minutes)]).to eq(2000.0)
    end

    it 'holds the value of a sample before the window' do
      expect(result.heatpump_power(:avg, :avg)[bucket(30.seconds)]).to eq(800.0)
      expect(result.house_power(:avg, :avg)[bucket(30.seconds)]).to eq(1200.0)
      expect(result.heatpump_power(:avg, :avg)[bucket(3.minutes + 30.seconds)]).to eq(800.0)
      expect(result.heatpump_power(:avg, :avg)[bucket(4.minutes)]).to be_nil
    end

    it 'returns no bucket before the window' do
      expect(result.house_power(:avg, :avg).keys.min).to eq(bucket(30.seconds))
      expect(result.heatpump_power(:avg, :avg).keys.min).to eq(bucket(30.seconds))
    end

    context 'when the window reaches into the future' do
      let(:timeframe) { Timeframe.day }

      it 'leaves the buckets after now empty' do
        travel_to start + 32.minutes
        series = result.heatpump_power(:avg, :avg)

        expect(series[start + 35.minutes]).to eq(300.0)
        expect(series[start + 40.minutes]).to be_nil
      end
    end
  end
end
