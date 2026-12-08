describe Forecast::Component do
  subject(:component) { described_class.new(days: 7) }

  let(:outdoor_temp_exists) { true }

  before do
    allow(Sensor::Config).to receive(:exists?).with(
      :outdoor_temp_forecast,
    ).and_return(outdoor_temp_exists)
  end

  describe '#show_outdoor_temp?' do
    context 'when outdoor_temp_forecast sensor exists' do
      let(:outdoor_temp_exists) { true }

      it 'returns true' do
        expect(component.show_outdoor_temp?).to be(true)
      end
    end

    context 'when outdoor_temp_forecast sensor does not exist' do
      let(:outdoor_temp_exists) { false }

      it 'returns false' do
        expect(component.show_outdoor_temp?).to be(false)
      end
    end
  end

  describe '#show_price_strip?' do
    before { Price.delete_all }

    it 'shows the strip for today and tomorrow with a dynamic price' do
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, dynamic: true)

      expect(described_class.new(days: 2).show_price_strip?).to be(true)
      expect(component.show_price_strip?).to be(false)
    end

    it 'shows no strip with a fixed price' do
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, amount_per_kwh: 0.3)

      expect(described_class.new(days: 2).show_price_strip?).to be(false)
    end

    it 'shows the strip for all days with price tiers' do
      windows = Price::Window::DAY_TYPES.map { { tier: 2, day_type: it, from: '00:00', to: '06:00' } }
      Price.create!(name: :electricity, starts_at: Date.current - 1.year, amount_per_kwh: 0.3, tier_amounts: [0.2], windows:)

      expect(described_class.new(days: 2).show_price_strip?).to be(true)
      expect(component.show_price_strip?).to be(true)
    end
  end
end
