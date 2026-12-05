describe Heatpump::PowerCard::Component, type: :component do
  subject(:component) do
    described_class.new(
      data: Sensor::Data::Single.new(raw_data, timeframe: Timeframe.day),
      timeframe: Timeframe.day,
      css_class: nil,
    )
  end

  context 'when the parts add up to the total' do
    let(:raw_data) do
      { heatpump_power: 5_000, heatpump_power_pv: 1_234, heatpump_power_grid: 3_766 }
    end

    it 'rounds them to add up' do
      expect(component.tooltip_values.parts.sum).to eq(component.tooltip_values.sum)
      expect(component.tooltip_values.sum).to eq(5_000)
    end
  end

  context 'with tiers of the tariff' do
    subject(:component) do
      described_class.new(data: Sensor::Data::Single.new(raw_data, timeframe:), timeframe:, css_class: nil)
    end

    let(:timeframe) { Timeframe.new('2026-04') }
    let(:raw_data) do
      { heatpump_power: 12_345, heatpump_power_pv: 6_345, heatpump_power_grid: 6_000 }
    end

    before do
      stub_feature(:power_splitter)
      travel_to Time.zone.local(2026, 12, 1, 12)
      Price.delete_all
      Price.create!(
        name: :electricity,
        starts_at: '2026-01-01',
        amount_per_kwh: 0.32,
        tier_amounts: [0.22],
        tier_labels: %w[HT NT],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
      )
      create_summary(
        date: Date.new(2026, 4, 6),
        values: [[:heatpump_power, :sum, 12_345], [:heatpump_power_grid, :sum, 6_000], [:heatpump_power_grid, :sum_tier2, 4_567]],
      )
    end

    it 'lists the grid share as a sum, with its tiers below it' do
      rows = component.tooltip_rows

      expect(rows.pluck(:label)).to eq([I18n.t('splitter.pv_short'), I18n.t('splitter.grid_short'), 'NT', 'HT'])
      expect(rows.pluck(:value)).to eq([6_345, 6_000, 4_567, 1_433])
      expect(rows.pluck(:part)).to eq([nil, nil, true, true])
    end
  end
end
