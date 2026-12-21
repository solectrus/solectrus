class DataTest < Sensor::Data::Base
  def sensor_names
    %i[inverter_power battery_soc wallbox_car_connected case_temp system_status]
  end

  def get_sensor_value(sensor_name, _args)
    convert_value(raw_data[sensor_name], sensor_name)
  end
end

describe Sensor::Data::Base do
  subject(:data) { DataTest.new(raw_data, timeframe:) }

  let(:timeframe) { Timeframe.day }
  let(:raw_data) do
    {
      inverter_power: '1000',
      battery_soc: '85.5',
      wallbox_car_connected: '1',
      case_temp: '25.3',
      system_status: 'foo',
    }
  end

  describe 'initialization' do
    it 'accepts Hash as raw_data' do
      expect { data }.not_to raise_error
    end
  end

  describe 'accessors' do
    it 'creates accessors for each sensor' do
      expect(data.inverter_power).to eq(1000)
      expect(data.battery_soc).to eq(85.5)
      expect(data.wallbox_car_connected).to be(true)
      expect(data.case_temp).to eq(25.3)

      expect(data.timeframe).to eq(timeframe)
    end
  end

  describe '#power_time' do
    subject(:data) { DataTest.new(raw_data, timeframe:, times:) }

    let(:times) { { inverter_power: 1.hour.ago, battery_soc: 1.minute.ago } }

    it 'takes the newest time of a power sensor only' do
      expect(data.power_time).to eq(times[:inverter_power])
      expect(data.time).to eq(times[:battery_soc])
    end
  end

  describe '#reading_time' do
    subject(:data) { Sensor::Data::Single.new(raw_data, timeframe:, times:) }

    let(:raw_data) { { house_power: 500, heatpump_power: 400, grid_import_power: 900, total_consumption: 900 } }
    let(:times) { { house_power: 8.minutes.ago, grid_import_power: 8.minutes.ago, heatpump_power: 1.minute.ago } }

    it 'takes the time of the own field, also when another sensor corrects the value' do
      expect(data.reading_time(:house_power)).to eq(times[:house_power])
    end

    it 'takes the newest time of a sum, which needs one of its parts only' do
      expect(data.reading_time(:total_consumption)).to eq(times[:heatpump_power])
    end

    it 'takes the time of an old input that the value cannot do without' do
      expect(data.reading_time(:autarky)).to eq(times[:grid_import_power])
    end

    context 'with a consumer outside of house_power as an input' do
      let(:raw_data) { { heatpump_power: 400, heatpump_heating_power: 1600 } }

      it 'takes the time of the other input when the consumer is older' do
        times.merge!(heatpump_power: 9.minutes.ago, heatpump_heating_power: 1.minute.ago)

        expect(data.reading_time(:heatpump_cop)).to eq(times[:heatpump_heating_power])
        expect(data.reading_time(:heatpump_power_env)).to eq(times[:heatpump_heating_power])
      end
    end

    it 'is nil without an input that the value needs' do
      raw_data.delete(:grid_import_power)

      expect(data.reading_time(:autarky)).to be_nil
    end
  end

  describe 'type conversion' do
    let(:raw_data) do
      {
        inverter_power: '4200', # watt unit
        battery_soc: '85.5', # percent unit
        wallbox_car_connected: false, # boolean unit
        case_temp: '25.3', # celsius unit
        system_status: 'online', # string unit
      }
    end

    it 'converts watt values to float' do
      expect(data.inverter_power).to eq(4200.0)
    end

    it 'converts percent values to float' do
      expect(data.battery_soc).to eq(85.5)
    end

    it 'converts boolean values correctly' do
      expect(data.wallbox_car_connected).to be(false)
    end

    it 'converts celsius values to float' do
      expect(data.case_temp).to eq(25.3)
    end

    it 'converts string values to string' do
      expect(data.system_status).to eq('online')
    end

    it 'preserves nil values' do
      nil_data = DataTest.new({ inverter_power: nil }, timeframe:)
      expect(nil_data.inverter_power).to be_nil
    end
  end

  describe 'validation' do
    it 'rejects invalid timeframe types' do
      expect { DataTest.new({}, timeframe: 'invalid') }.to raise_error(
        ArgumentError,
        'timeframe must be a Timeframe, got String',
      )
    end
  end

  describe 'a subclass without #get_sensor_value' do
    let(:incomplete) do
      Class.new(described_class) do
        def sensor_names = [:inverter_power]
      end
    end

    it 'raises NotImplementedError on reading a sensor' do
      expect { incomplete.new({}, timeframe:).inverter_power }.to raise_error(NotImplementedError)
    end
  end
end
