describe Sensor::Chart::ElectricityRate do
  subject(:chart) { described_class.new(timeframe:) }

  # A Thursday
  let(:timeframe) { Timeframe.new('2026-10-01') }
  let(:evening) { Time.zone.local(2026, 10, 1, 22) }

  before do
    travel_to Time.zone.local(2026, 10, 2, 12)
    Price.delete_all
  end

  def values = chart.data[:datasets].first[:data]

  # { "HH:MM" => value } of the points of the chart
  def points
    chart.data[:labels].map { Time.zone.at(it / 1000).strftime('%H:%M') }.zip(values).to_h
  end

  it 'draws a fixed price as a flat line in steps' do
    Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)

    expect(values.size).to eq(97)
    expect(values).to all(eq(0.30))
    expect(chart.data[:datasets].first).to include(stepped: true, unit: :money_per_kwh)
  end

  it 'steps with the price tiers and the tiers of the grid fee' do
    Price.create!(
      name: :electricity,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.30,
      tier_amounts: [0.20],
      windows: [{ tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' }],
    )
    Price.create!(
      name: :grid_fee,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.08,
      tier_amounts: [0.02],
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
    )

    expect(points.values_at('05:45', '06:00', '21:45', '22:00')).to eq([0.24, 0.30, 0.30, 0.20])
  end

  it 'draws a dynamic price in steps of 15 minutes' do
    Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15)
    influx_batch do
      Price::SpotPrices.quarters_of(timeframe.date).each do |quarter|
        amount = quarter < evening ? 0.10 : 0.40
        add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => amount }, time: quarter)
      end
    end

    expect(points.values_at('21:45', '22:00', '23:45')).to eq([0.269, 0.626, 0.626])
  end

  context 'with the live view' do
    let(:timeframe) { Timeframe.now }

    before do
      travel_to Time.zone.local(2026, 10, 2, 12, 7)
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)
    end

    it 'draws the last hour in steps, from its start' do
      expect(points.keys).to eq(%w[11:07 11:15 11:30 11:45 12:00 12:07])
      expect(values).to all(eq(0.30))
    end
  end

  context 'with a timeframe of days' do
    let(:timeframe) { Timeframe.new('2026-W40') }

    # From Monday to Friday, the day the clock stands on
    before do
      Price.create!(
        name: :electricity,
        starts_at: '2026-01-01',
        amount_per_kwh: 0.30,
        tier_amounts: [0.20],
        windows: [{ tier: 2, day_type: 'weekday', from: '18:00', to: '24:00' }],
      )
    end

    def dataset(suffix) = chart.data[:datasets].find { it[:id] == "electricity_rate_#{suffix}" }

    it 'draws the price paid per kWh as a line in a band from the lowest to the highest price' do
      # 3 kWh at 0.30 and 1 kWh at 0.20 on Monday, nothing from the grid on Tuesday
      create_summary(
        date: Date.new(2026, 9, 28),
        values: [['grid_import_power', 'sum', 4000], ['grid_import_power', 'sum_tier2', 1000]],
      )
      create_summary(date: Date.new(2026, 9, 29), values: [['grid_import_power', 'sum', 0]])

      expect(chart.type).to eq('bar')
      expect(dataset(:paid)).to include(type: 'line', label: 'Price paid')
      expect(dataset(:paid)[:data].first(2)).to eq([0.275, nil])
      expect(dataset(:band_min)[:data]).to all(eq(0.20))
      expect(dataset(:band_min)).to include(tooltip: false)
      expect(dataset(:band_max)).to include(fill: 0, label: 'Daily range')
      expect(dataset(:band_max)[:data]).to all(eq(0.30))
      # The band of a day spans its extremes, so no note repeats them
      expect(dataset(:band_max)[:tooltipRows]).to all(be_nil)
    end

    # The tooltip leaves out a band without width
    it 'gives a day with one price a band without width' do
      Price.create!(name: :electricity, starts_at: '2026-10-01', amount_per_kwh: 0.25)

      expect(dataset(:band_min)[:data].last(2)).to eq([0.25, 0.25])
      expect(dataset(:band_max)[:data].last(2)).to eq([0.25, 0.25])
    end

    # Friday has no spot prices yet, so the band ends on Thursday
    it 'spans the band of a dynamic day from its lowest to its highest rate' do
      Price.create!(name: :electricity, starts_at: '2026-10-01', dynamic: true, spot_factor: 1, spot_surcharge: 0.10)
      influx_batch do
        { 3 => 0.05, 12 => -0.02, 19 => 0.25 }.each do |hour, amount|
          add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => amount }, time: Time.zone.local(2026, 10, 1, hour))
        end
      end

      expect(dataset(:band_min)[:data].last(2)).to eq([0.20, 0.08])
      expect(dataset(:band_max)[:data].last(2)).to eq([0.30, 0.35])
    end
  end

  context 'with a timeframe of months or years' do
    before do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)
      Price.create!(name: :electricity, starts_at: '2026-07-01', amount_per_kwh: 0.25)
      # 4 kWh at 0.30 in March
      create_summary(date: Date.new(2026, 3, 10), values: [['grid_import_power', 'sum', 4000]])
    end

    def dataset(suffix) = chart.data[:datasets].find { it[:id] == "electricity_rate_#{suffix}" }

    context 'with a year' do
      let(:timeframe) { Timeframe.new('2026') }

      it 'draws the price paid and the band of each month' do
        expect(dataset(:paid)[:data][2]).to eq(0.30)
        expect(dataset(:band_max)[:data].values_at(0, 5, 6, 9)).to eq([0.30, 0.30, 0.25, 0.25])
      end

      # A cheap night on Thursday, a narrow day on Friday: the band spans the
      # mean of their lowest and of their highest rates, the tooltip names
      # the extremes of the month
      it 'spans the band of a month over its typical day' do
        Price.create!(name: :electricity, starts_at: '2026-10-01', dynamic: true, spot_factor: 1, spot_surcharge: 0.10)
        influx_batch do
          { [1, 3] => 0.05, [1, 12] => -0.02, [1, 19] => 0.25, [2, 3] => 0.10, [2, 19] => 0.15 }.each do |(day, hour), amount|
            add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => amount }, time: Time.zone.local(2026, 10, day, hour))
          end
        end

        expect(dataset(:band_min)[:data][9]).to eq(0.14)
        expect(dataset(:band_max)[:data][9]).to eq(0.30)
        expect(dataset(:band_max)).to include(label: 'Avg. daily range')
        expect(dataset(:band_max)[:tooltipRows][9]).to eq(['Extremes: 0.0800 – 0.3500 €/kWh'])
        expect(dataset(:paid)[:tooltipRows][9]).to be_nil
      end
    end

    context 'with all years' do
      let(:timeframe) { Timeframe.all }

      # A fixed price has no spread within a day, so the band of the year
      # narrows to the mean of its days, and the tooltip names the two prices
      it 'draws the band of each year over its typical day' do
        expect(dataset(:band_min)[:data].last).to eq(dataset(:band_max)[:data].last)
        expect(dataset(:band_min)[:data].last).to be_between(0.25, 0.30).exclusive
        # The band has no width, so the extremes follow the price paid
        expect(dataset(:paid)[:tooltipRows].last).to eq(['Extremes: 0.2500 – 0.3000 €/kWh'])
        expect(dataset(:band_max)[:tooltipRows].last).to be_nil
      end
    end
  end

  it 'leaves the quarter hours before the first price empty' do
    Price.create!(name: :electricity, starts_at: '2026-10-02', amount_per_kwh: 0.30)

    expect(chart).to be_blank
  end
end
