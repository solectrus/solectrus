describe Price::TierEnergy do
  subject(:rows) { described_class.new(Timeframe.new(timeframe)).rows }

  let(:timeframe) { '2026' }

  before do
    travel_to Time.zone.local(2026, 12, 1, 12)
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)
    Price.create!(
      name: :electricity,
      starts_at: '2026-04-01',
      amount_per_kwh: 0.32,
      tier_amounts: [0.22],
      tier_labels: %w[HT NT],
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
    )
    Price.create!(
      name: :electricity,
      starts_at: '2026-07-01',
      amount_per_kwh: 0.30,
      tier_amounts: [0.20, 0.40],
      tier_labels: %w[ST NT HT],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' },
      ],
    )

    create_summary(date: Date.new(2026, 2, 2), values: [[:grid_import_power, :sum, 5_000]])
    create_summary(date: Date.new(2026, 4, 6), values: [[:grid_import_power, :sum, 10_000], [:grid_import_power, :sum_tier2, 4_000]])
    create_summary(
      date: Date.new(2026, 7, 6),
      values: [[:grid_import_power, :sum, 8_000], [:grid_import_power, :sum_tier2, 3_000], [:grid_import_power, :sum_tier3, 1_000]],
    )
  end

  it 'joins the tiers of the same name, tier 1 and the days without tiers last' do
    expect(rows).to eq([['NT', 7_000.0], ['HT', 7_000.0], ['ST', 4_000.0], [nil, 5_000.0]])
  end

  it 'joins the names in any case, in the spelling of the newest price' do
    Price.find_by(starts_at: '2026-04-01').update!(tier_labels: [' ht ', 'nt'])

    expect(rows).to eq([['NT', 7_000.0], ['HT', 7_000.0], ['ST', 4_000.0], [nil, 5_000.0]])
  end

  context 'with days before the first price' do
    let(:timeframe) { '2025-12-31..2026-04-30' }

    before { create_summary(date: Date.new(2025, 12, 31), values: [[:grid_import_power, :sum, 1_000]]) }

    it 'adds them to the days without tiers' do
      expect(rows).to eq([['NT', 4_000.0], ['HT', 6_000.0], [nil, 6_000.0]])
    end
  end

  it 'adds up to the grid import' do
    expect(rows.sum(&:last)).to eq(23_000.0)
  end

  context 'with the grid share of a consumer' do
    subject(:tiers) { described_class.new(Timeframe.new('2026-04'), sensor_name) }

    let(:sensor_name) { :heatpump_power }

    before do
      stub_feature(:power_splitter)
      create_summary(
        date: Date.new(2026, 4, 7),
        values: [
          [:heatpump_power, :sum, 6_000],
          [:heatpump_power_grid, :sum, 2_500],
          [:heatpump_power_grid, :sum_tier2, 2_000],
          [:house_power_grid, :sum, 3_000],
          [:house_power_grid, :sum_tier2, 1_200],
          [:custom_power_01_grid, :sum, 1_000],
          [:custom_power_01_grid, :sum_tier2, 200],
        ],
      )
    end

    it 'splits the grid share into the tiers' do
      expect(tiers.rows).to eq([['NT', 2_000.0], ['HT', 500.0]])
    end

    it 'puts the PV share in front, as the rest of the energy' do
      expect(tiers.sources(6_000)).to eq([[:pv, nil, 3_500.0], [:grid, 'NT', 2_000.0], [:grid, 'HT', 500.0]])
    end

    context 'with the rest of the house' do
      let(:sensor_name) { :house_power_without_custom }

      it 'takes the grid share of the consumers inside the house away' do
        expect(tiers.rows).to eq([['NT', 1_000.0], ['HT', 1_000.0]])
      end
    end

    context 'without the Power Splitter' do
      before { stub_feature }

      it { expect(tiers.rows).to be_nil }
    end

    context 'with a sensor without tiers' do
      let(:sensor_name) { :inverter_power }

      it { expect(tiers.rows).to be_nil }
    end
  end

  context 'with a timeframe of a price without tiers' do
    let(:timeframe) { '2026-02' }

    it { is_expected.to be_nil }
  end

  # From Monday 12:00 to Tuesday 12:00: ST, HT from 17:00 to 20:00, ST, NT
  # from 00:00 to 06:00, ST. 1000 W every ten minutes from 12:05, so no
  # sample lies on a boundary.
  context 'with a timeframe of hours' do
    let(:timeframe) { 'P24H' }

    before do
      influx_batch do
        (0...144).each do |slot|
          add_influx_point(
            name: Sensor::Config.measurement(:grid_import_power),
            fields: { Sensor::Config.field(:grid_import_power) => 1000 },
            time: Time.zone.local(2026, 11, 30, 12, 5) + (slot * 10).minutes,
          )
        end
      end
    end

    # The samples cover 23:50 hours, and each boundary splits its segment
    it 'reads the tiers from InfluxDB' do
      expect(rows.map(&:first)).to eq(%w[NT HT ST])
      expect(rows.to_h.transform_values { it.round(2) }).to eq('NT' => 6_000.0, 'HT' => 3_000.0, 'ST' => 14_833.33)
    end

    context 'with a new price at midnight' do
      before { Price.create!(name: :electricity, starts_at: '2026-12-01', amount_per_kwh: 0.31) }

      it 'splits the timeframe at the start of the price' do
        expect(rows.to_h.transform_values { it.round(2) }).to eq('NT' => 0.0, 'HT' => 3_000.0, 'ST' => 8_916.67, nil => 11_916.67)
      end
    end
  end

  context 'without a price with tiers' do
    before { Price.tiered.delete_all }

    it { is_expected.to be_nil }
  end
end
