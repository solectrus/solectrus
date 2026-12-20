describe GridImport::Rate::Component, type: :component do
  describe '.value_for the live view' do
    subject(:value) { described_class.value_for(data: nil, timeframe: Timeframe.now) }

    let(:price) { Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.32, tier_amounts: [0.12], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }]) }

    before do
      Price.delete_all
      price
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      travel_to Time.zone.local(2026, 4, 8, 12, 50)
    end

    it 'reads the prices once in a quarter hour' do
      allow(Price::Schedule).to receive(:new).and_call_original

      2.times { expect(described_class.value_for(data: nil, timeframe: Timeframe.now)).to eq(0.32) }
      expect(Price::Schedule).to have_received(:new).once
    end

    it 'gives the price of the next quarter hour' do
      described_class.value_for(data: nil, timeframe: Timeframe.now)
      travel 10.minutes

      expect(value).to eq(0.12)
    end

    it 'gives a saved price at once' do
      described_class.value_for(data: nil, timeframe: Timeframe.now)
      price.update!(amount_per_kwh: 0.35)

      expect(value).to eq(0.35)
    end
  end

  describe 'the point of the live chart' do
    before { travel_to Time.zone.local(2026, 4, 8, 13, 0, 5) }

    # The newest reading of a collector can be older than the price of now
    it 'takes the current time' do
      render_inline(described_class.new(value: 0.12, timeframe: Timeframe.now))

      expect(page.find('[role=link]')['data-time']).to eq(Time.current.to_i.to_s)
    end
  end

  describe 'the sign of the mean' do
    before { Price.delete_all }

    def figure(timeframe) = render_inline(described_class.new(value: 0.31, timeframe:, variant: :tooltip)).text

    it 'leaves it out on a day with one price' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)

      expect(figure(Timeframe.new('2026-04-08'))).not_to include('Ø')
    end

    it 'shows it on a day with windows of a tier' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.32, tier_amounts: [0.12], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }])

      expect(figure(Timeframe.new('2026-04-08'))).to include('Ø')
    end

    it 'shows it on a day with a dynamic price' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true)

      expect(figure(Timeframe.new('2026-04-08'))).to include('Ø')
    end

    it 'leaves it out for a week with one price' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)

      expect(figure(Timeframe.new('2026-W15'))).not_to include('Ø')
    end

    it 'shows it for a week in a month with a bonus' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)
      create_bonus(:battery, Date.new(2026, 4, 1), 10)

      expect(figure(Timeframe.new('2026-W15'))).to include('Ø')
      expect(figure(Timeframe.new('2026-W10'))).not_to include('Ø')
    end

    it 'shows it for a week with a new price' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)
      Price.create!(name: :electricity, starts_at: '2026-04-08', amount_per_kwh: 0.33)

      expect(figure(Timeframe.new('2026-W15'))).to include('Ø')
    end

    it 'leaves it out for a weekend without windows' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31, tier_amounts: [0.21], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])

      expect(figure(Timeframe.new('2026-10-24..2026-10-25'))).not_to include('Ø')
    end

    # The windows apply on weekdays alone, but the amount changes with the
    # month
    it 'shows it for a weekend with the amount of a new month' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31, tier_amounts: [0.21], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }], season_amounts: { '11' => [0.34, nil] })

      expect(figure(Timeframe.new('2026-10-31..2026-11-01'))).to include('Ø')
    end

    it 'shows it for a week with tiers of the grid fee' do
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)
      Price.create!(name: :grid_fee, starts_at: '2026-01-01', amount_per_kwh: 0.08, tier_amounts: [0.05], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }])

      expect(figure(Timeframe.new('2026-W15'))).to include('Ø')
    end
  end

  describe 'the price in the bar' do
    before do
      Price.delete_all
      Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.31)
    end

    def bar(timeframe) = render_inline(described_class.new(value: 0.31, timeframe:)).text

    it 'leaves out one price for the whole timeframe' do
      expect(bar(Timeframe.new('2026-W15'))).to be_empty
    end

    it 'leaves out a new fixed price in the timeframe' do
      Price.create!(name: :electricity, starts_at: '2026-04-08', amount_per_kwh: 0.33)

      expect(bar(Timeframe.new('2026-W15'))).to be_empty
    end

    it 'shows the mean of a price with tiers' do
      Price.create!(name: :electricity, starts_at: '2026-04-08', amount_per_kwh: 0.32, tier_amounts: [0.12], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }])

      expect(bar(Timeframe.new('2026-W15'))).to include('Ø')
    end

    # The live chart of the price takes its point from the bar
    it 'hides one price of today in the live view' do
      render_inline(described_class.new(value: 0.31, timeframe: Timeframe.now))

      expect(page).to have_css('[role=link].hidden\![data-sensor-name=electricity_rate]')
    end

    it 'shows the price of now on a day with windows of a tier' do
      travel_to Time.zone.local(2026, 4, 8, 12, 0)
      Price.create!(name: :electricity, starts_at: '2026-04-01', amount_per_kwh: 0.32, tier_amounts: [0.12], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }])
      render_inline(described_class.new(value: 0.12, timeframe: Timeframe.now))

      expect(page).to have_css('[role=link]:not(.hidden\!)', text: '12.00 ct/kWh')
    end

    it 'shows the price in the currency without a common symbol for its hundredth part' do
      allow(Rails.configuration.x).to receive(:currency).and_return('CHF')
      render_inline(described_class.new(value: 0.12, timeframe: Timeframe.now))

      expect(page).to have_css('[role=link]', text: '0.12 CHF/kWh')
    end
  end

  # A click with the middle button fires no click, and the link of the
  # segment around the price must not take it
  it 'opens the chart of the price on a click with the middle button' do
    render_inline(described_class.new(value: 0.12, timeframe: Timeframe.now))

    expect(page.find('[role=link]')['data-action']).to include('auxclick->stats-with-chart--component#openInNewTab')
  end
end
