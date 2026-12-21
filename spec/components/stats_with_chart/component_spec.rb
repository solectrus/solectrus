describe StatsWithChart::Component, type: :component do
  def interval(**)
    described_class.new(sensor_name: :car_range, timeframe: Timeframe.now, **).refresh_options[:'stats-with-chart--component-interval-value']
  end

  before { allow(Influx::PollInterval).to receive(:current).and_return(5.seconds) }

  it 'refreshes the live view at the rate of the data' do
    expect(interval).to eq(5.seconds)
  end

  # The values of a car change slowly, unlike the power of the house
  it 'refreshes less often with a minimum interval' do
    expect(interval(min_interval: 30.seconds)).to eq(30.seconds)
  end

  # The page adopts the interval of each stats answer, but not below the minimum
  it 'tells the page its minimum interval' do
    options = described_class.new(sensor_name: :car_range, timeframe: Timeframe.now, min_interval: 30.seconds).refresh_options

    expect(options[:'stats-with-chart--component-min-interval-value']).to eq(30)
  end

  # The tiles of the driving card cannot shrink, so the chart must not cover them
  it 'lets rigid stats grow to their content' do
    rigid = described_class.new(sensor_name: :car_distance, timeframe: Timeframe.now, rigid_stats: true)
    regular = described_class.new(sensor_name: :car_distance, timeframe: Timeframe.now)

    expect(rigid.stats_class).to include('min-h-fit')
    expect(regular.stats_class).not_to include('min-h-fit')
  end

  describe '.live_value_data' do
    let(:times) { { grid_import_power: 8.minutes.ago, heatpump_power: 1.second.ago } }
    let(:data) do
      Sensor::Data::Single.new({ grid_import_power: 500, heatpump_power: 400 }, timeframe: Timeframe.now, times:)
    end

    it 'names the time of the value beside the newest time of all sensors' do
      expect(described_class.live_value_data(data, :grid_import_power)).to include(
        'sensor-name': :grid_import_power,
        value: 500,
        time: times[:heatpump_power].to_i,
        'reading-time': times[:grid_import_power].to_i,
      )
    end
  end
end
