describe Sensor::Chart::InverterPowerForecast do
  let(:timeframe) { Timeframe.new("#{Date.current}..#{Date.current + 7.days}") }
  let(:chart) { described_class.new(timeframe: timeframe) }

  describe '#type' do
    it 'returns line chart type' do
      expect(chart.type).to eq('line')
    end
  end

  describe '#use_sql_for_timeframe?' do
    it 'always returns false for InfluxDB usage' do
      expect(chart.use_sql_for_timeframe?).to be false
    end
  end

  describe '#chart_sensor_names' do
    it 'returns configured power sensor names' do
      allow(Sensor::Config).to receive(:sensors).and_return(
        [
          double(name: :inverter_power),
          double(name: :inverter_power_forecast),
          double(name: :inverter_power_forecast_clearsky),
          double(name: :other_sensor),
        ],
      )

      expect(chart.chart_sensor_names).to contain_exactly(
        :inverter_power,
        :inverter_power_forecast,
        :inverter_power_forecast_clearsky,
      )
    end
  end

  describe '#actual_days' do
    before { allow(chart).to receive(:forecast_data).and_return(forecast_data) }

    context 'with 3 days of data' do
      let(:forecast_data) do
        {
          Date.current => {
            total_wh: 10,
          },
          Date.current + 1.day => {
            total_wh: 12,
          },
          Date.current + 2.days => {
            total_wh: 11,
          },
        }
      end

      it 'returns the number of forecast days' do
        expect(chart.actual_days).to eq(3)
      end
    end

    context 'with more than 14 days of data' do
      let(:forecast_data) do
        (0..20).to_h { |i| [Date.current + i.days, { total_wh: 10 }] }
      end

      it 'clamps to maximum of 14 days' do
        expect(chart.actual_days).to eq(14)
      end
    end

    context 'with no data' do
      let(:forecast_data) { {} }

      it 'returns minimum of 1 day' do
        expect(chart.actual_days).to eq(1)
      end
    end
  end

  describe '#data' do
    # Forecast data is sampled at 15-min intervals (see Concerns::Forecast).
    # The chart spans 7 days; the actual sensor only has data for today up
    # to "now", matching the real shape on the /outlook page.
    def build_15min_forecast_series
      start = Date.current.beginning_of_day.in_time_zone
      timestamps = Array.new(7 * 24 * 4) { |i| start + (i * 15).minutes }

      forecast = timestamps.to_h do |t|
        hours_from_noon = (t.hour + (t.min / 60.0) - 12).abs
        [t, [8000 - ((hours_from_noon**2) * 100), 0].max]
      end
      clearsky = forecast.transform_values { |v| v * 1.1 }
      now = Time.current
      actual = timestamps.take_while { |t| t <= now }.index_with { 600.0 }

      Sensor::Data::Series.new(
        {
          %i[inverter_power avg avg] => actual,
          %i[inverter_power_forecast avg avg] => forecast,
          %i[inverter_power_forecast_clearsky avg avg] => clearsky,
        },
        timeframe: timeframe,
      )
    end

    before do
      allow(chart).to receive_messages(
        chart_sensor_names: %i[
          inverter_power
          inverter_power_forecast
          inverter_power_forecast_clearsky
        ],
        series: build_15min_forecast_series,
      )
    end

    it 'emits a dataset for each configured sensor' do
      ids = chart.data[:datasets].pluck(:id) # rubocop:disable Rails/PluckId -- not AR
      expect(ids).to contain_exactly(
        'inverter_power',
        'inverter_power_forecast',
        'inverter_power_forecast_clearsky',
      )
    end

    it 'marks the current time and shades the future' do
      expect(chart.options.dig(:plugins, :nowLine)).to include(enabled: true, step: 15.minutes.in_milliseconds, shade: true)
    end

    it 'labels the days below the chart' do
      expect(chart.options.dig(:plugins, :customXAxisLabels)).to include(enabled: true)
    end

    it 'names the days above their energy' do
      lines = chart.options.dig(:plugins, :customXAxisLabels, :labels).first[:lines]
      expect(lines.size).to eq(3)
    end

    context 'with the chart of the price below' do
      before do
        allow(Sensor::Chart::ElectricityRateForecast).to receive(:new).and_return(instance_double(Sensor::Chart::ElectricityRateForecast, supported?: true))
      end

      it 'leaves the names of the days to that chart' do
        lines = chart.options.dig(:plugins, :customXAxisLabels, :labels).first[:lines]
        expect(lines.pluck(:text).last).to eq('kWh')
        expect(lines.size).to eq(2)
      end

      it 'names the days again in the whole window' do
        zoomed = chart.options.dig(:plugins, :customXAxisLabels, :zoomed)
        expect(zoomed[:labels].first[:lines].size).to eq(3)
        expect(zoomed[:paddingBottom]).to be > chart.options.dig(:layout, :padding, :bottom)
      end
    end

    it 'keeps the same labels in the whole window without the chart of the price' do
      expect(chart.options.dig(:plugins, :customXAxisLabels)).not_to have_key(:zoomed)
    end

    it 'keeps the forecast values on the dataset (not silently dropped)' do
      forecast_dataset =
        chart.data[:datasets].find { |d| d[:id] == 'inverter_power_forecast' }

      expect(forecast_dataset[:data].compact.max).to be > 0
    end

    # Regression for the spanGaps/cadence mismatch: Chart.js' numeric spanGaps
    # with a time scale breaks the line between consecutive non-null points
    # whose X-distance exceeds the value. If spanGaps is smaller than the data
    # cadence (15 min for forecast data), every step of the line is broken
    # and the curve disappears even though the data is present.
    it 'sets spanGaps wide enough to render every step of the data cadence' do
      labels = chart.data[:labels]

      chart.data[:datasets].each do |dataset|
        next unless dataset[:data].is_a?(Array)
        next unless dataset[:spanGaps].is_a?(Numeric)

        nn = dataset[:data].each_index.reject { |i| dataset[:data][i].nil? }
        next if nn.size < 2

        max_step = nn.each_cons(2).map { |a, b| labels[b] - labels[a] }.max
        expect(dataset[:spanGaps]).to be >= max_step,
                                      "#{dataset[:id]} has a #{max_step}ms step between consecutive samples but spanGaps is #{dataset[:spanGaps]}ms -- Chart.js will break the line at every step"
      end
    end
  end

  describe 'variability band' do
    let(:forecast) do
      timestamps = Array.new(3 * 24 * 4) { |i| start + (i * 15).minutes }
      timestamps.to_h do |t|
        hours_from_noon = (t.hour + (t.min / 60.0) - 12).abs
        [t, [8000 - ((hours_from_noon**2) * 100), 0].max.to_f]
      end
    end
    let(:datasets) { chart.data[:datasets] }

    def start = Date.current.beginning_of_day.in_time_zone
    def horizon = start + 40.hours
    def lower = datasets.find { |d| d[:id] == 'inverter_power_forecast_min' }
    def upper = datasets.find { |d| d[:id] == 'inverter_power_forecast_max' }

    # A band of +/- 20 % up to the horizon, flat beyond it
    def band(factor)
      forecast.to_h { |t, v| [t, width?(t) ? v * factor : v] }
    end

    def width?(time) = time < horizon

    before do
      allow(chart).to receive_messages(
        chart_sensor_names: %i[
          inverter_power_forecast
          inverter_power_forecast_min
          inverter_power_forecast_max
        ],
        series:
          Sensor::Data::Series.new(
            {
              %i[inverter_power_forecast avg avg] => forecast,
              %i[inverter_power_forecast_min avg avg] => band(0.8),
              %i[inverter_power_forecast_max avg avg] => band(1.2),
            },
            timeframe: timeframe,
          ),
      )
    end

    it 'fills the band from the upper limit down to the lower one' do
      expect(upper[:fill]).to eq(datasets.index(lower))
      expect(lower[:fill]).to be(false)
    end

    it 'shows the band as one tooltip row' do
      expect(upper).to include(label: I18n.t('forecast.range'))
      expect(upper).not_to have_key(:tooltip)
      expect(lower).to include(tooltip: false)
    end

    # The tooltip lists the datasets from the last to the first
    it 'lists the band after the forecast in the tooltip' do
      expect(datasets.first(2)).to eq([lower, upper])
    end

    it 'keeps the band where it has width' do
      noon = chart.data[:labels].index((start + 36.hours).to_i * 1000)

      expect(lower[:data][noon]).to be < upper[:data][noon]
    end

    it 'removes the band before now, where the actual generation shows' do
      travel_to(start + 12.hours) do
        noon = chart.data[:labels].index((start + 12.hours).to_i * 1000)

        expect(upper[:data][..noon]).to all(be_nil)
        expect(upper[:data][noon + 1]).to be_present
      end
    end

    # The fixture forecast is zero before 03:04 and rises from 03:15 on
    it 'removes the forecast at night, but keeps the zero next to the day' do
      forecast = datasets.find { |d| d[:id] == 'inverter_power_forecast' }
      labels = chart.data[:labels]
      night = labels.index((start + 1.hour).to_i * 1000)
      edge = labels.index((start + 3.hours).to_i * 1000)

      expect(forecast[:data][night]).to be_nil
      expect(forecast[:data][edge]).to eq(0)
    end

    it 'removes the band where it has no width' do
      labels = chart.data[:labels]
      beyond = labels.index((horizon + 12.hours).to_i * 1000)
      night = labels.index((start + 25.hours).to_i * 1000)

      expect(upper[:data].values_at(beyond, night)).to all(be_nil)
      expect(lower[:data].values_at(beyond, night)).to all(be_nil)
    end

    context 'with a later band beyond the horizon' do
      def later = start + 60.hours

      # Another band around the noon of the third day
      def width?(time) = super || (later...(later + 1.hour)).cover?(time)

      # The limits are smoothed, so both must cross the gap alike
      it 'keeps two points of no width at each end of the gap' do
        points = upper[:data].each_index.select { |index| upper[:data][index] }
        gap = points.each_cons(2).max_by { |a, b| b - a }
        around = points[points.index(gap.first) - 1, 4]

        expect(upper[:data].values_at(*around)).to eq(lower[:data].values_at(*around))
      end
    end
  end
end
