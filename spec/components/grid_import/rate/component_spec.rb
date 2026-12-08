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

  # A click with the middle button fires no click, and the link of the
  # segment around the price must not take it
  it 'opens the chart of the price on a click with the middle button' do
    render_inline(described_class.new(value: 0.12, timeframe: Timeframe.day))

    expect(page.find('[role=link]')['data-action']).to include('auxclick->stats-with-chart--component#openInNewTab')
  end
end
