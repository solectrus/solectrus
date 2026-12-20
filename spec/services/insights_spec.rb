describe Insights do
  subject(:insights) { described_class.new(sensor:, timeframe:) }

  let(:timeframe) { Timeframe.new('2025-01') }

  describe '#value' do
    subject { insights.value }

    context 'when sensor is :inverter_power' do
      let(:sensor) { Sensor::Registry[:inverter_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:inverter_power, :sum, 1000],
            [:inverter_power_1, :sum, 1000],
          ],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [
            [:inverter_power, :sum, 2000],
            [:inverter_power_1, :sum, 2000],
          ],
        )
      end

      it { is_expected.to eq(3000) }
    end

    context 'when sensor is :inverter_power_1' do
      let(:sensor) { Sensor::Registry[:inverter_power_1] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:inverter_power_1, :sum, 1000]],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [[:inverter_power_1, :sum, 2000]],
        )
      end

      it { is_expected.to eq(3000) }
    end

    context 'when sensor is :house_power' do
      let(:sensor) { Sensor::Registry[:house_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:house_power, :sum, 7000]],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [[:house_power, :sum, 6000]],
        )
      end

      it { is_expected.to eq(13_000) }
    end

    context 'when sensor is :custom_power_01' do
      let(:sensor) { Sensor::Registry[:custom_power_01] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:custom_power_01, :sum, 500]],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [[:custom_power_01, :sum, 600]],
        )
      end

      it { is_expected.to eq(1100) }
    end

    context 'when sensor is :grid_power (calculated from dependencies)' do
      let(:sensor) { Sensor::Registry[:grid_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:grid_export_power, :sum, 8000],
            [:grid_import_power, :sum, 3000],
          ],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [
            [:grid_export_power, :sum, 6000],
            [:grid_import_power, :sum, 2000],
          ],
        )
      end

      # grid_power = export - import
      # Day 1: 8000 - 3000 = 5000
      # Day 2: 6000 - 2000 = 4000
      # Total: 9000
      it { is_expected.to eq(9000) }
    end

    context 'when sensor is :heatpump_cop (uses avg aggregation)' do
      let(:sensor) { Sensor::Registry[:heatpump_cop] }

      before do
        stub_feature(:heatpump)

        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:heatpump_power, :sum, 1000],
            [:heatpump_heating_power, :sum, 4000],
          ],
        )
        create_summary(
          date: Date.new(2025, 1, 2),
          values: [
            [:heatpump_power, :sum, 1000],
            [:heatpump_heating_power, :sum, 2000],
          ],
        )
      end

      # COP Day 1: 4000/1000 = 4.0
      # COP Day 2: 2000/1000 = 2.0
      # Average: (4.0 + 2.0) / 2 = 3.0
      it { is_expected.to eq(3.0) }
    end
  end

  describe '#power_grid_ratio' do
    subject { insights.power_grid_ratio }

    let(:sensor) { Sensor::Registry[:battery_power] }

    before { stub_feature(:power_splitter) }

    context 'with the charging of the battery' do
      let(:sensor) { Sensor::Registry[:battery_charging_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:battery_charging_power, :sum, 8000],
            [:battery_charging_power_grid, :sum, 2000],
            [:battery_discharging_power, :sum, 6000],
          ],
        )
      end

      it { is_expected.to eq(25) }

      it 'says where the money for it went' do
        expect(insights.costs_note).to eq(
          'Grid electricity is attributed to the consumers.',
        )
      end
    end

    context 'when the battery was partly charged from the grid' do
      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:battery_charging_power, :sum, 8000],
            [:battery_charging_power_grid, :sum, 2000],
            [:battery_discharging_power, :sum, 6000],
          ],
        )
      end

      # The charging share, not the discharging one: that is where grid
      # electricity enters the battery.
      it { is_expected.to eq(25) }

      it 'says where the money for it went' do
        expect(insights.costs_note).to eq(
          'Grid electricity is attributed to the consumers.',
        )
      end
    end

    context 'when the battery was charged from PV alone' do
      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [
            [:battery_charging_power, :sum, 8000],
            [:battery_charging_power_grid, :sum, 0],
            [:battery_discharging_power, :sum, 6000],
          ],
        )
      end

      it { is_expected.to eq(0) }

      it 'has nothing to explain' do
        expect(insights.costs_note).to be_nil
      end
    end
  end

  describe '#bonus' do
    subject { insights.bonus }

    let(:sensor) { Sensor::Registry[:heatpump_power] }
    let(:january) { Date.new(2025, 1, 1) }

    before do
      stub_feature(:heatpump, :power_splitter)
      Price.create!(name: :electricity, starts_at: january, amount_per_kwh: 0.30)
      month_of_summaries(january) { { heatpump_power: 4000, heatpump_power_grid: 2000, grid_import_power: 5000 } }
    end

    it { is_expected.to be_nil }

    context 'with a bonus of the heat pump' do
      before { create_bonus(:heatpump, january, 10) }

      it { is_expected.to be_within(0.001).of(10) }

      it 'is the amount by which the grid costs are lower' do
        expect(insights.costs_grid).to be_within(0.001).of((31 * 2 * 0.30) - 10)
      end
    end

    # The house carries the base fee, which the bonus lowers
    context 'with a bonus of the contract' do
      let(:sensor) { Sensor::Registry[:house_power] }
      let(:timeframe) { Timeframe.new('2025-02') }

      before do
        month_of_summaries(january.next_month) { { house_power: 4000, house_power_grid: 2000, grid_import_power: 5000 } }
        create_bonus(:contract, january, 365, period_end: Date.new(2025, 12, 31))
      end

      it { is_expected.to be_within(0.001).of(28) }
    end

    context 'with a bonus and a sensor that has none' do
      let(:sensor) { Sensor::Registry[:inverter_power] }

      before { create_bonus(:heatpump, january, 10) }

      it { is_expected.to be_nil }
    end
  end

  describe '#related_sensor_name' do
    subject { insights.related_sensor_name }

    context 'with the inverter' do
      let(:sensor) { Sensor::Registry[:inverter_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:inverter_power, :sum, 10_000]],
        )
      end

      it { is_expected.to eq(:co2_reduction) }
    end

    context 'with the grid import and a price' do
      let(:sensor) { Sensor::Registry[:grid_import_power] }

      before do
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:grid_import_power, :sum, 10_000]],
        )
      end

      it { is_expected.to eq(:grid_costs) }
    end

    context 'with the grid import but no price' do
      let(:sensor) { Sensor::Registry[:grid_import_power] }

      before do
        Price.where(name: :electricity).delete_all
        create_summary(
          date: Date.new(2025, 1, 1),
          values: [[:grid_import_power, :sum, 10_000]],
        )
      end

      it { is_expected.to be_nil }
    end

    context 'with a sensor without a related one' do
      let(:sensor) { Sensor::Registry[:house_power] }

      it { is_expected.to be_nil }
    end
  end
end
