describe Sensor::Definitions::HousePowerWithoutCustomGrid do # rubocop:disable RSpec/SpecFilePathFormat
  subject(:sensor) { described_class.new }

  describe '#calculate' do
    subject { sensor.calculate(**params) }

    context 'with the grid share of the custom consumers' do
      let(:params) { { house_power_grid: 250, custom_power_total_grid: 50 } }

      it { is_expected.to eq(200) }
    end

    # No custom consumer takes power from the grid
    context 'without the grid share of the custom consumers' do
      let(:params) { { house_power_grid: 250, custom_power_total_grid: nil } }

      it { is_expected.to eq(250) }
    end

    context 'without the grid share of the house' do
      let(:params) { { house_power_grid: nil, custom_power_total_grid: 50 } }

      it { is_expected.to be_nil }
    end
  end
end
