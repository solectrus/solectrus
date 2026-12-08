describe Sensor::Query::Helpers::Influx::QuarterShapes do
  describe '.leaves' do
    it 'takes a measured sensor itself' do
      expect(described_class.leaves(:grid_import_power)).to eq([:grid_import_power])
    end

    # The test configuration measures two inverters, not their sum
    it 'takes the measured parts of a sum' do
      expect(described_class.leaves(:inverter_power)).to eq(%i[inverter_power_1 inverter_power_2])
    end

    # The house names itself among the sensors it depends on
    it 'takes no part of an unmeasured house' do
      allow(Sensor::Config).to receive(:configured?).and_call_original
      allow(Sensor::Config).to receive(:configured?).with(:house_power).and_return(false)
      allow(Sensor::Config).to receive(:house_power_excluded_sensors).and_return([])

      expect(described_class.leaves(:house_power)).to eq([])
    end
  end

  describe '#shape' do
    subject(:shapes) { described_class.new(%i[grid_import_power wallbox_power], [[from, from + 30.minutes]]).call }

    let(:from) { Time.zone.parse('2026-06-10 10:00') }

    def write(measurement, field, values)
      influx_batch do
        values.each_with_index do |value, index|
          add_influx_point(name: measurement, fields: { field => value }, time: from + (index * 15).minutes)
        end
      end
    end

    def configure(grid, wallbox)
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_GRID_IMPORT_POWER' => grid, 'INFLUX_SENSOR_WALLBOX_POWER' => wallbox))
    end

    def shape_of(sensor_name) = shapes.shape(sensor_name, from, from + 30.minutes)

    after { Sensor::Config.setup(ENV) }

    it 'weights the mean of each quarter hour with its seconds' do
      configure('pv:grid', 'car:charge')
      write('pv', 'grid', [100, 200])
      write('car', 'charge', [300, 400])

      expect(shape_of(:grid_import_power)).to eq(from.to_i => 90_000.0, (from + 15.minutes).to_i => 180_000.0)
      expect(shape_of(:wallbox_power)).to eq(from.to_i => 270_000.0, (from + 15.minutes).to_i => 360_000.0)
    end

    # The pivot joins the measurement and the field with "_", which gives
    # "pv_grid_power" for both sensors
    it 'keeps apart two sensors whose joined names are equal' do
      configure('pv:grid_power', 'pv_grid:power')
      write('pv', 'grid_power', [100, 200])
      write('pv_grid', 'power', [300, 400])

      expect(shape_of(:grid_import_power)).to eq(from.to_i => 90_000.0, (from + 15.minutes).to_i => 180_000.0)
      expect(shape_of(:wallbox_power)).to eq(from.to_i => 270_000.0, (from + 15.minutes).to_i => 360_000.0)
    end
  end
end
