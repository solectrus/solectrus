describe Sensor::Chart::ElectricityRateForecast do
  subject(:chart) { described_class.new(timeframe:) }

  let(:timeframe) { Timeframe.new("#{Date.current}..#{Date.current + 1.day}") }

  def start = Date.current.beginning_of_day.in_time_zone
  def index_at(time) = chart.data[:labels].index(time.to_i * 1000)

  # Away from a change of the daylight saving time, so each day has 96
  # quarter hours
  before do
    travel_to Time.zone.local(2026, 6, 10, 12)
    Price.delete_all
  end

  context 'with a dynamic electricity price' do
    before do
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, dynamic: true, spot_surcharge: 0.1)
      add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => 0.2 }, time: start + 1.hour)
    end

    it 'gives each quarter hour of today and tomorrow its rate' do
      rate = chart.data[:datasets].first

      expect(chart.data[:labels].size).to eq(2 * 24 * 4)
      expect(rate).to include(id: 'electricity_rate', showLine: false)
      expect(rate[:data][index_at(start + 1.hour)]).to eq(30.0)
      expect(rate[:data][index_at(start + 3.hours)]).to be_nil
    end

    # Today's prices are known a day ahead, tomorrow's come in the afternoon
    it 'marks each quarter hour without a price with its reason' do
      gap = chart.data[:datasets].find { it[:id] == 'electricity_rate_gap' }

      expect(gap[:data][index_at(start + 1.hour)]).to be_nil
      expect(gap[:data][index_at(start + 3.hours)]).to eq(0)
      expect(gap[:tooltipTexts][index_at(start + 3.hours)]).to eq(I18n.t('forecast.price_gap.missing'))
      expect(gap[:tooltipTexts][index_at(start + 1.day + 1.hour)]).to eq(I18n.t('forecast.price_gap.pending'))
      expect(chart.options.dig(:plugins, :priceSteps, :gapDataset)).to eq('electricity_rate_gap')
    end

    # Their zero would else stretch the axis of the prices down to zero
    it 'keeps the gaps out of the axis of the prices' do
      gap = chart.data[:datasets].find { it[:id] == 'electricity_rate_gap' }

      expect(gap[:yAxisID]).to eq('electricity_rate_gap')
      expect(chart.options.dig(:scales, 'electricity_rate_gap')).to eq(axis: 'y', display: false)
    end

    it 'draws the bars on the axis of the forecast charts, not from zero' do
      expect(chart.options.dig(:plugins, :priceSteps)).to include(enabled: true, dataset: 'electricity_rate')
      expect(chart.options.dig(:scales, :x)).to include(min: start.to_i * 1000, max: (start + 2.days).to_i * 1000)
      expect(chart.options.dig(:scales, :y)).to include(widthGroup: Sensor::Chart::Concerns::Forecast::GROUP, beginAtZero: false)
      expect(chart.options.dig(:scales, :y)).to include(ticks: include(callback: 'formatUnitAtTop', topUnit: 'ct', unitAlone: true))
    end

    it 'marks the cheapest and the dearest quarter hour above its bar' do
      expect(chart.options.dig(:plugins, :extremes)).to eq(dataset: 'electricity_rate', step: 15.minutes.in_milliseconds, unit: 'ct', room: true)
    end

    it 'follows the hover and the zoom of the other charts of the outlook' do
      expect(chart.options.dig(:plugins, :chartSync)).to be(true)
      expect(chart.options.dig(:plugins, :zoom, :zoom)).to include(drag: include(enabled: true), mode: 'x')
    end

    it 'names the days below the chart, at their noon' do
      labels = chart.options.dig(:plugins, :customXAxisLabels, :labels)

      expect(labels.pluck(:x)).to eq([(start + 12.hours).to_i * 1000, (start + 1.day + 12.hours).to_i * 1000])
      expect(labels.map { it[:lines].pluck(:text) }).to eq([[I18n.t('forecast.today')], [I18n.t('forecast.tomorrow')]])
    end
  end

  context 'with a dynamic electricity price from tomorrow on' do
    before do
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, amount_per_kwh: 0.3)
      Price.create!(name: :electricity, starts_at: Date.current + 1.day, dynamic: true)
      add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => 0.2 }, time: start + 1.day + 1.hour)
    end

    it 'leaves today with its one fixed price empty' do
      rates, gaps = chart.data[:datasets].pluck(:data)

      expect(rates[index_at(start + 1.hour)]).to be_nil
      expect(gaps[index_at(start + 1.hour)]).to be_nil
      expect(rates[index_at(start + 1.day + 1.hour)]).to eq(20.0)
    end
  end

  it 'shows the gaps with a dynamic electricity price without any spot price' do
    Price.create!(name: :electricity, starts_at: Date.current - 1.year, dynamic: true)

    rates, gaps = chart.data[:datasets].values_at(0, 1)

    expect(rates[:data]).to all(be_nil)
    expect(gaps[:tooltipTexts][index_at(start + 1.hour)]).to eq(I18n.t('forecast.price_gap.missing'))
  end

  it 'has no data with a fixed electricity price' do
    Price.create!(name: :electricity, starts_at: Date.current - 1.year, amount_per_kwh: 0.3)

    expect(chart).not_to be_supported
    expect(chart.data).to be_nil
  end

  # The tiers are known for every day, so also the forecast of eight days
  # shows them
  context 'with price tiers' do
    let(:timeframe) { Timeframe.new("#{Date.current}..#{Date.current + 7.days}") }

    before do
      windows = Price::Window::DAY_TYPES.map { { tier: 2, day_type: it, from: '00:00', to: '06:00' } }
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, amount_per_kwh: 0.3, tier_amounts: [0.2], windows:)
    end

    it 'gives each quarter hour of the days its price' do
      rates = chart.data[:datasets].sole[:data]

      expect(chart.data[:labels].size).to eq(8 * 24 * 4)
      expect(rates[index_at(start + 1.hour)]).to eq(20.0)
      expect(rates[index_at(start + 7.days + 12.hours)]).to eq(30.0)
    end

    it 'shows the prices in cents' do
      expect(chart.unit).to eq('ct/kWh')
      expect(chart.decimals).to eq(2)
      expect(chart.options.dig(:scales, :y, :ticks)).to include(topUnit: 'ct')
    end

    # The frontend widens the axis for the pills of the extremes
    it 'spans the axis over the prices' do
      expect(chart.options.dig(:scales, :y)).to include(min: 20.0, max: 30.0)
    end

    context 'with a currency without a common symbol for its hundredth part' do
      before { allow(Rails.configuration.x).to receive(:currency).and_return('CHF') }

      it 'shows the prices in the currency' do
        expect(chart.data[:datasets].sole[:data][index_at(start + 1.hour)]).to eq(0.2)
        expect(chart.unit).to eq('CHF/kWh')
        expect(chart.decimals).to eq(4)
        expect(chart.options.dig(:scales, :y, :ticks)).to include(topUnit: 'CHF')
      end
    end

    it 'names the tier in a row of its own' do
      Price.electricity.sole.update!(tier_labels: %w[HT NT])
      rows = chart.data[:datasets].sole[:tooltipRows]

      expect(rows[index_at(start + 30.minutes)]).to eq(["#{I18n.t('forecast.price_tier')}: NT"])
    end

    it 'adds the tier of the grid fee in a row of its own' do
      Price.electricity.sole.update!(tier_labels: %w[Hochtarif Niedertarif])
      windows = Price::Window::DAY_TYPES.map { { tier: 2, day_type: it, from: '00:00', to: '01:00' } }
      Price.create!(name: :grid_fee, starts_at: Date.current - 1.year, amount_per_kwh: 0.08, tier_amounts: [0.02], windows:)
      dataset = chart.data[:datasets].sole
      grid_fee = Price.human_enum_name(:name, :grid_fee)

      expect(dataset[:tooltipRows][index_at(start + 30.minutes)]).to eq(["#{I18n.t('forecast.price_tier')}: Niedertarif", "#{grid_fee}: #{I18n.t('settings.tiers.tier', tier: 2)}"])
      expect(dataset[:tooltipRows][index_at(start + 12.hours)]).to eq(["#{I18n.t('forecast.price_tier')}: Hochtarif", "#{grid_fee}: #{I18n.t('settings.tiers.tier', tier: 1)}"])
    end
  end

  # The spot prices reach only to tomorrow, so the days after would be grey
  it 'supports a dynamic price for today and tomorrow, but not for eight days' do
    Price.create!(name: :electricity, starts_at: Date.current - 1.year, dynamic: true)

    expect(chart).to be_supported
    expect(described_class.new(timeframe: Timeframe.new("#{Date.current}..#{Date.current + 7.days}"))).not_to be_supported
  end
end
