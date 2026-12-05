describe Sensor::SummaryTiers do
  subject(:values) { described_class.new(queried:, derived:, raw_sums:, sums:).call }

  let(:derived) { { electricity: 2 } }
  let(:queried) do
    {
      [:electricity, 1] => { grid_import_power: 6000.0, house_power: 9000.0, house_power_grid: 5000.0, wallbox_power_grid: 500.0 },
      [:electricity, 3] => { grid_import_power: 1000.0, house_power: 1500.0, house_power_grid: 1100.0, wallbox_power_grid: 0.0 },
    }
  end
  let(:raw_sums) do
    {
      %i[grid_import_power sum] => 10_000.0,
      %i[house_power sum] => 14_000.0,
      %i[house_power_grid sum] => 8_500.0,
      %i[wallbox_power_grid sum] => 1_500.0,
    }
  end
  let(:sums) { raw_sums.merge(%i[wallbox_power sum] => 2000.0) }

  before { stub_feature(:car, :power_splitter) }

  it 'derives the tier that was not queried from the daily sum' do
    expect(values[%i[grid_import_power sum_tier2]]).to eq(3000.0)
    expect(values[%i[grid_import_power sum_tier3]]).to eq(1000.0)
    expect(values[%i[house_power sum_tier2]]).to eq(3500.0)
  end

  it 'scales the grid shares of a tier to its grid import' do
    expect(values[%i[house_power_grid sum_tier2]] + values[%i[wallbox_power_grid sum_tier2]]).to be_within(0.1).of(3000.0)
    expect(values[%i[house_power_grid sum_tier3]] + values[%i[wallbox_power_grid sum_tier3]]).to be_within(0.1).of(1000.0)
  end

  context 'when the tiers hold more than the corrected daily sum' do
    let(:sums) { raw_sums.merge(%i[house_power_grid sum] => 2_000.0) }

    it 'shrinks tier 2 and tier 3 by the same factor' do
      z2 = values[%i[house_power_grid sum_tier2]]
      z3 = values[%i[house_power_grid sum_tier3]]

      expect(z2 + z3).to be <= 2_000.0
      expect(z2 / z3).to be_within(0.01).of(3000.0 / 1000.0)
    end
  end

  # The custom consumers in the house cannot draw more grid energy in a tier
  # than the house
  context 'with custom consumers above the house' do
    let(:queried) do
      {
        [:electricity, 1] => { grid_import_power: 6000.0, house_power_grid: 6000.0, custom_power_01_grid: 5000.0, custom_power_02_grid: 3000.0 },
        [:electricity, 3] => { grid_import_power: 1000.0, house_power_grid: 1000.0, custom_power_01_grid: 1000.0, custom_power_02_grid: 1000.0 },
      }
    end
    let(:raw_sums) do
      {
        %i[grid_import_power sum] => 10_000.0,
        %i[house_power_grid sum] => 10_000.0,
        %i[custom_power_01_grid sum] => 8_000.0,
        %i[custom_power_02_grid sum] => 6_000.0,
      }
    end
    let(:sums) { raw_sums.merge(%i[custom_power_01 sum] => 9_000.0, %i[custom_power_02 sum] => 7_000.0) }

    before { stub_feature(:custom_consumer, :power_splitter) }

    it 'scales them down to the grid share of the house' do
      customs = values[%i[custom_power_01_grid sum_tier3]] + values[%i[custom_power_02_grid sum_tier3]]

      expect(customs).to be <= values[%i[house_power_grid sum_tier3]] + 0.1
    end
  end

  # The grid fee has tiers of its own, which the daily sum holds as well
  context 'with the tiers of the grid fee' do
    let(:derived) { { electricity: 2, grid_fee: 1 } }
    let(:queried) do
      {
        [:electricity, 1] => { grid_import_power: 6000.0 },
        [:electricity, 3] => { grid_import_power: 1000.0 },
        [:grid_fee, 2] => { grid_import_power: 7000.0 },
      }
    end

    it 'stores the tiers of each price, each within the daily sum' do
      expect(values[%i[grid_import_power sum_tier2]]).to eq(3000.0)
      expect(values[%i[grid_import_power sum_tier3]]).to eq(1000.0)
      expect(values[%i[grid_import_power sum_grid_fee_tier2]]).to eq(7000.0)
      expect(values).not_to have_key(%i[grid_import_power sum_grid_fee_tier3])
    end
  end

  context 'without a daily sum' do
    let(:sums) { raw_sums.merge(%i[house_power sum] => nil) }

    it 'stores no tiers for the sensor' do
      expect(values).not_to have_key(%i[house_power sum_tier2])
    end
  end
end
