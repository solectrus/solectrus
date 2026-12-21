describe Insights::HeatmapTile::Component, type: :component do
  subject(:component) { described_class.new(data:, sensor:, timeframe:) }

  let(:timeframe) { Timeframe.new('2025') }

  describe 'a year with data for some months only' do
    let(:sensor) { Sensor::Registry[:inverter_power] }
    let(:data) { { 1 => { 1 => 1000 }, 2 => { 1 => 2000 } } }

    it 'shows all twelve months' do
      page = render_inline(component)

      # Each month is a row of its name and 31 cells, see the template
      expect(page.css('.heatmap-year > *').size).to eq((12 * 32) + 32)
      expect(page.css('.upright\:invisible').size).to eq(6)
    end

    it 'hides the months without data in the wide grid' do
      page = render_inline(component)

      # The ten months without data hide from md on, each with its 32 cells
      expect(page.css('.heatmap-year > .md\:hidden').size).to eq(10 * 32)
    end
  end

  describe 'the color of the cells' do
    def styles = render_inline(component).css('.heatmap-cell').pluck('style')

    context 'with a sensor of one color' do
      let(:sensor) { Sensor::Registry[:grid_import_power] }
      let(:data) { { 1 => { 1 => 0, 2 => 1000, 3 => 2000 } } }

      it 'names the color of the sensor, except without a value' do
        expect(styles).to eq([nil, '--heatmap-color: var(--color-sensor-grid); opacity: 0.5', '--heatmap-color: var(--color-sensor-grid); opacity: 1.0'])
      end
    end

    context 'with the balance of the grid' do
      let(:sensor) { Sensor::Registry[:grid_power] }
      let(:data) do
        {
          1 => {
            1 => { grid_costs: 10, grid_revenue: 0, grid_balance: -10 },
            2 => { grid_costs: 5, grid_revenue: 5, grid_balance: 0 },
            3 => { grid_costs: 0, grid_revenue: 20, grid_balance: 20 },
          },
        }
      end

      it 'tells the import from the feed-in' do
        expect(styles).to match([/color-sensor-grid.*0\.5/, nil, /color-sensor-revenue.*1/])
      end
    end
  end

  describe '#use_range_based_opacity?' do
    subject(:use_range_based_opacity?) do
      component.send(:use_range_based_opacity?) # rubocop:disable Style/Send
    end

    context 'when sensor uses sum aggregation' do
      let(:sensor) { Sensor::Registry[:inverter_power] }
      let(:data) { {} }

      it { is_expected.to be false }
    end

    context 'when sensor uses avg aggregation' do
      let(:sensor) { Sensor::Registry[:heatpump_cop] }
      let(:data) { {} }

      it { is_expected.to be true }
    end
  end

  describe '#standard_opacity' do
    subject(:opacity) do
      component.send(:standard_opacity, value) # rubocop:disable Style/Send
    end

    context 'with sum aggregation sensor (absolute opacity)' do
      let(:sensor) { Sensor::Registry[:inverter_power] }
      let(:data) do
        {
          1 => {
            1 => 1000,
            2 => 2000,
            3 => 3000,
          },
          2 => {
            1 => 4000,
            2 => 5000,
          },
        }
      end
      let(:value) { 2500 }

      it 'calculates opacity relative to max value' do
        # max_value = 5000
        # opacity = 2500 / 5000 = 0.5
        expect(opacity).to eq(0.5)
      end
    end

    context 'with avg aggregation sensor (range-based opacity)' do
      let(:sensor) { Sensor::Registry[:heatpump_cop] }
      let(:data) do
        {
          1 => {
            1 => 2.0,
            2 => 3.0,
            3 => 4.0,
            4 => 0,
          },
          2 => {
            1 => 2.5,
            2 => 4.5,
            3 => 0,
          },
        }
      end

      context 'with zero value (no heating)' do
        let(:value) { 0 }

        it 'returns zero opacity (invisible)' do
          expect(opacity).to eq(0)
        end
      end

      context 'with minimum non-zero value' do
        let(:value) { 2.0 }

        it 'returns minimum opacity (0.2)' do
          # Zeros are excluded from range calculation
          # min = 2.0, max = 4.5, range = 2.5
          # normalized = (2.0 - 2.0) / 2.5 = 0.0
          # opacity = 0.2 + (0.0 * 0.8) = 0.2
          expect(opacity).to eq(0.2)
        end
      end

      context 'with maximum value' do
        let(:value) { 4.5 }

        it 'returns maximum opacity (1.0)' do
          # normalized = (4.5 - 2.0) / 2.5 = 1.0
          # opacity = 0.2 + (1.0 * 0.8) = 1.0
          expect(opacity).to eq(1.0)
        end
      end

      context 'with middle value' do
        let(:value) { 3.25 }

        it 'returns interpolated opacity' do
          # normalized = (3.25 - 2.0) / 2.5 = 0.5
          # opacity = 0.2 + (0.5 * 0.8) = 0.6
          expect(opacity).to eq(0.6)
        end
      end
    end
  end

  describe '#min_value' do
    subject(:min_value) do
      component.send(:min_value) # rubocop:disable Style/Send
    end

    let(:sensor) { Sensor::Registry[:heatpump_cop] }
    let(:data) do
      {
        1 => {
          1 => 2.0,
          2 => 3.0,
          3 => 4.0,
          4 => 0,
        },
        2 => {
          1 => 2.5,
          2 => 4.5,
          3 => 0,
        },
      }
    end

    it 'returns the minimum non-zero value from all data' do
      # Zeros (no heating days) are excluded
      expect(min_value).to eq(2.0)
    end
  end

  describe '#max_value' do
    subject(:max_value) do
      component.send(:max_value) # rubocop:disable Style/Send
    end

    let(:sensor) { Sensor::Registry[:heatpump_cop] }
    let(:data) do
      {
        1 => {
          1 => 2.0,
          2 => 3.0,
          3 => 4.0,
          4 => 0,
        },
        2 => {
          1 => 2.5,
          2 => 4.5,
          3 => 0,
        },
      }
    end

    it 'returns the maximum value from all data' do
      # Zeros (no heating days) are excluded
      expect(max_value).to eq(4.5)
    end
  end

  describe '#link_path_for_date' do
    subject(:path) do
      component.send(:link_path_for_date, '2025-03-01') # rubocop:disable Style/Send
    end

    let(:data) { {} }

    # Rendering first, because `helpers` needs the view context
    before { render_inline(component) }

    # Which page a sensor belongs to is covered in spec/lib/sensor/home_page_spec.rb.
    # Here it only matters that the tile follows that decision, for both URL
    # shapes: routing by category alone sent a custom consumer to the power
    # balance, which does not show it.
    context 'with a custom consumer' do
      let(:sensor) { Sensor::Config.house_power_included_custom_sensors.first }

      it { is_expected.to start_with('/house/') }
    end

    context 'with a sensor of the power balance' do
      let(:sensor) { Sensor::Registry[:house_power] }

      it { is_expected.to start_with('/house_power/') }
    end
  end
end
