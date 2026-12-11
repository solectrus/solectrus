describe Sensor::Config do
  let(:instance) { described_class.instance }

  let(:env) do
    {
      'INFLUX_SENSOR_INVERTER_POWER' => 'pv:inverter_power',
      'INFLUX_SENSOR_HOUSE_POWER' => 'pv:house_power',
      'INFLUX_SENSOR_GRID_IMPORT_POWER' => 'pv:grid_import_power',
      'INFLUX_SENSOR_HEATPUMP_POWER' => 'heatpump:power',
      'INFLUX_EXCLUDE_FROM_HOUSE_POWER' => 'HEATPUMP_POWER',
    }
  end

  before { described_class.setup(env) }

  describe '.setup' do
    it 'configures the singleton instance' do
      expect { described_class.setup(env) }.not_to raise_error
    end

    context 'with logging' do
      it 'logs sensor initialization' do
        allow(Rails.logger).to receive(:info)

        described_class.setup(env)

        expect(Rails.logger).to have_received(:info).with(
          include('SENSOR INITIALIZATION'),
        )
      end

      it 'logs configured sensors' do
        allow(Rails.logger).to receive(:info)

        described_class.setup(env)

        expect(Rails.logger).to have_received(:info).with(
          include('INVERTER_POWER', 'pv:inverter_power'),
        )
        expect(Rails.logger).to have_received(:info).with(
          include('HOUSE_POWER', 'pv:house_power'),
        )
      end

      it 'logs house power exclusions when configured' do
        allow(Rails.logger).to receive(:info)

        described_class.setup(env)

        expect(Rails.logger).to have_received(:info).with(
          include('HOUSE_POWER will be reduced by HEATPUMP_POWER'),
        )
      end

      context 'when no exclusions are configured' do
        let(:env_without_exclusions) do
          {
            'INFLUX_SENSOR_INVERTER_POWER' => 'pv:inverter_power',
            'INFLUX_SENSOR_HOUSE_POWER' => 'pv:house_power',
          }
        end

        it 'logs house power unchanged' do
          allow(Rails.logger).to receive(:info)

          described_class.setup(env_without_exclusions)

          # This is now logged after the sensor list
          expect(Rails.logger).to have_received(:info).with(
            '  HOUSE_POWER is used without modification',
          )
        end
      end

      context 'when duplicate configurations exist' do
        let(:env_with_duplicates) do
          {
            'INFLUX_SENSOR_INVERTER_POWER' => 'pv:inverter_power',
            'INFLUX_SENSOR_WALLBOX_POWER' => 'senec:wallbox_power',
            'INFLUX_SENSOR_HEATPUMP_POWER' => 'senec:wallbox_power', # duplicate!
          }
        end

        it 'warns about duplicate configurations' do
          allow(Rails.logger).to receive(:info)

          described_class.setup(env_with_duplicates)

          expect(Rails.logger).to have_received(:info).with(
            include('DUPLICATE CONFIGURATIONS'),
          )
          expect(Rails.logger).to have_received(:info).with(
            include(
              'WALLBOX_POWER',
              'HEATPUMP_POWER',
              'senec:wallbox_power',
            ),
          )
        end
      end

      context 'with the variables of several cars' do
        let(:env_with_cars) do
          {
            'INFLUX_SENSOR_GRID_IMPORT_POWER' => 'pv:grid',
            'INFLUX_SENSOR_CAR_ODOMETER_1' => 'car:odometer',
            'INFLUX_SENSOR_CAR_ODOMETER_2' => 'car:odometer',
            'INFLUX_SENSOR_CAR_ODOMETER_6' => 'car6:odometer',
          }
        end

        before { allow(Rails.logger).to receive(:info) }

        after { described_class.setup(ENV) }

        it 'warns about a number above the limit' do
          described_class.setup(env_with_cars)

          expect(Rails.logger).to have_received(:info).with(
            include('INFLUX_SENSOR_CAR_ODOMETER_6 is ignored', 'between 1 and 5'),
          )
        end

        it 'warns about two cars that read the same field' do
          described_class.setup(env_with_cars)

          expect(Rails.logger).to have_received(:info).with(include('CAR_ODOMETER_2 and CAR_ODOMETER_1 both use car:odometer'))
        end
      end
    end
  end

  describe '.exists?' do
    it 'returns true for configured sensors' do
      expect(described_class.exists?(:inverter_power)).to be(true)
      expect(described_class.exists?(:house_power)).to be(true)
    end

    it 'raises error for non-existent sensors' do
      expect { described_class.exists?(:non_existent_sensor) }.to raise_error(
        ArgumentError,
        'Unknown sensor: non_existent_sensor',
      )
    end

    it 'respects check_policy parameter' do
      expect(
        described_class.exists?(:inverter_power, check_policy: false),
      ).to be(true)
      expect(
        described_class.exists?(:inverter_power, check_policy: true),
      ).to be(true)
    end

    it 'returns true when check_policy is false even if sensor is not permitted' do
      allow(Sensor::Registry[:inverter_power]).to receive(
        :permitted?,
      ).and_return(false)

      expect(
        described_class.exists?(:inverter_power, check_policy: false),
      ).to be(true)
      expect(
        described_class.exists?(:inverter_power, check_policy: true),
      ).to be(false)
    end

    context 'with calculated sensors' do
      before { stub_feature(:heatpump) }

      it 'returns false when dependencies are not configured' do
        # heatpump_cop depends on heatpump_power and heatpump_heating_power
        env_missing_dependency = {
          'INFLUX_SENSOR_HEATPUMP_POWER' => 'heatpump:power',
          # heatpump_heating_power is NOT configured
        }
        described_class.setup(env_missing_dependency)

        expect(described_class.exists?(:heatpump_cop)).to be(false)
      end

      it 'returns true when all dependencies are configured' do
        env_with_dependencies = {
          'INFLUX_SENSOR_HEATPUMP_POWER' => 'heatpump:power',
          'INFLUX_SENSOR_HEATPUMP_HEATING_POWER' => 'heatpump:heating_power',
        }
        described_class.setup(env_with_dependencies)

        expect(described_class.exists?(:heatpump_cop)).to be(true)
      end
    end

    # The per-consumer split/cost sensors derive their dependencies from the
    # consumer number via a block-form depends_on. Without a static view of
    # those deps, exists? cannot prune them and every one of the MAX slots
    # leaks in as a phantom sensor (null everywhere).
    context 'with per-consumer split/cost sensors' do
      before do
        described_class.setup({ 'INFLUX_SENSOR_CUSTOM_POWER_01' => 'consumer:power' })
      end

      it 'prunes split/cost sensors whose consumer is not configured' do
        %i[
          custom_power_02_pv
          custom_02_costs
          custom_02_costs_grid
          custom_02_costs_pv
        ].each do |name|
          expect(
            described_class.exists?(name, check_policy: false),
          ).to be(false), "expected #{name} to be pruned"
        end
      end

      it 'keeps split sensors of a configured consumer' do
        expect(
          described_class.exists?(:custom_power_01_pv, check_policy: false),
        ).to be(true)
      end
    end
  end

  describe '.withheld?' do
    before do
      described_class.setup(env.merge('INFLUX_SENSOR_HEATPUMP_HEATING_POWER' => 'heatpump:heating_power'))
      allow(described_class.instance).to receive(:granted?).and_return(features.any?)
    end

    context 'without a permission' do
      let(:features) { [] }

      it 'is true for a sensor the permission holds back' do
        expect(described_class.withheld?(:heatpump_heating_power)).to be(true)
      end

      # heatpump_costs needs no permission of its own, but its split does
      it 'is true for a sensor whose dependency the permission holds back' do
        expect(described_class.withheld?(:heatpump_costs)).to be(true)
      end

      # A sensor the installation lacks is no question of the permission
      it 'is false for a sensor the installation lacks' do
        expect(described_class.withheld?(:car_odometer_1)).to be(false)
      end

      it 'is false for a sensor without a permission' do
        expect(described_class.withheld?(:inverter_power)).to be(false)
      end
    end

    context 'with the permission' do
      let(:features) { %i[heatpump] }

      it 'is false' do
        expect(described_class.withheld?(:heatpump_heating_power)).to be(false)
      end
    end
  end

  describe '.granted?' do
    include_context 'with signature verification'

    before do
      allow(UpdateCheck.instance).to receive(:latest).and_return(
        sign_data(registration_status: 'complete', **answer),
      )
    end

    context 'with a grant' do
      let(:answer) { { premium_reason: 'sponsoring' } }

      it { expect(described_class.granted?).to be(true) }
    end

    context 'without a grant' do
      let(:answer) { {} }

      it { expect(described_class.granted?).to be(false) }

      it 'holds back a sensor of a sponsor feature, whatever the policy says' do
        allow(ApplicationPolicy.instance).to receive(:feature_enabled?).and_return(true)

        expect(Sensor::Registry[:heatpump_heating_power]).not_to be_permitted
      end
    end
  end

  # `depends_on` blocks branch on this answer, so a nil - which is what
  # `configurations&.key?` gave before anything had built the configuration -
  # hands a sensor dependencies it does not have.
  describe '.configured?' do
    it 'answers for a configured and an unconfigured sensor' do
      expect(described_class.configured?(:inverter_power)).to be(true)
      expect(described_class.configured?(:wallbox_power)).to be(false)
    end

    context 'when the configuration has not been materialized yet' do
      before { instance.instance_variable_set(:@configurations, nil) }

      after { described_class.setup(env) }

      it 'materializes it instead of answering nil' do
        # ENV, not the `env` above: that is what a cold process would read.
        expect(described_class.configured?(:house_power)).to be(true)
      end

      it 'answers false rather than nil for a sensor ENV does not configure' do
        expect(described_class.configured?(:non_existent_sensor)).to be(false)
      end
    end

    context 'when the setup configured no sensor at all' do
      before { instance.instance_variable_set(:@configurations, {}) }

      after { described_class.setup(env) }

      it 'raises instead of answering' do
        expect { described_class.configured?(:inverter_power) }.to raise_error(
          StandardError,
          /Sensor configurations not present/,
        )
      end
    end
  end

  describe '.measurement' do
    it 'returns correct measurement for configured sensors' do
      expect(described_class.measurement(:inverter_power)).to eq('pv')
      expect(described_class.measurement(:heatpump_power)).to eq('heatpump')
    end

    it 'returns nil for non-configured sensors' do
      expect(described_class.measurement(:non_existent_sensor)).to be_nil
    end
  end

  describe '#field' do
    it 'returns correct field for configured sensors' do
      expect(instance.field(:inverter_power)).to eq('inverter_power')
      expect(instance.field(:heatpump_power)).to eq('power')
    end

    it 'returns nil for non-configured sensors' do
      expect(instance.field(:non_existent_sensor)).to be_nil
    end
  end

  describe '#find_by' do
    it 'finds sensor by measurement and field' do
      expect(
        instance.find_by(measurement: 'pv', field: 'inverter_power'),
      ).to eq(:inverter_power)
      expect(instance.find_by(measurement: 'heatpump', field: 'power')).to eq(
        :heatpump_power,
      )
    end

    it 'returns nil when not found' do
      expect(
        instance.find_by(measurement: 'nonexistent', field: 'field'),
      ).to be_nil
    end
  end

  describe '#house_power_excluded_sensors' do
    it 'returns excluded sensor names' do
      expect(instance.house_power_excluded_sensors).to eq(
        [Sensor::Registry[:heatpump_power]],
      )
    end
  end

  context 'when INFLUX_EXCLUDE_FROM_HOUSE_POWER is empty' do
    let(:env) { { 'INFLUX_SENSOR_HOUSE_POWER' => 'pv:house_power' } }

    it 'returns empty array for excluded sensors' do
      expect(described_class.instance.house_power_excluded_sensors).to eq([])
    end
  end

  context 'when house_power is not configured' do
    let(:env) { { 'INFLUX_SENSOR_INVERTER_POWER' => 'pv:inverter_power' } }

    it 'returns empty array for excluded sensors' do
      expect(described_class.instance.house_power_excluded_sensors).to eq([])
    end
  end

  context 'when INFLUX_EXCLUDE_FROM_HOUSE_POWER contains unknown sensors' do
    let(:invalid_env) do
      {
        'INFLUX_SENSOR_HOUSE_POWER' => 'pv:house_power',
        'INFLUX_EXCLUDE_FROM_HOUSE_POWER' => 'HEATPUMP_POWER,UNKNOWN_SENSOR',
      }
    end

    it 'raises error for unknown sensors' do
      expect { described_class.setup(invalid_env) }.to raise_error(
        ArgumentError,
        'Unknown sensor: unknown_sensor',
      )
    end
  end

  describe 'sensor filtering methods' do
    describe '#nameable_sensors' do
      it 'returns sensors that are nameable' do
        sensors = instance.nameable_sensors
        expect(sensors).to be_an(Array)
        expect(sensors.all?(&:nameable?)).to be(true)
      end
    end

    describe '#chart_sensors' do
      it 'returns sensors that are chart enabled' do
        sensors = instance.chart_sensors
        expect(sensors).to be_an(Array)
        expect(sensors.all?(&:chart_enabled?)).to be(true)
      end
    end

    describe '#top10_sensors' do
      it 'returns sensors that are top10 enabled' do
        sensors = instance.top10_sensors
        expect(sensors).to be_an(Array)
        expect(sensors.all?(&:top10_enabled?)).to be(true)
      end

      context 'when heatpump_power is configured but heatpump_heating_power is not' do
        # Simulates user with air-to-air heat pump (no heating power measurement)
        let(:env) do
          {
            'INFLUX_SENSOR_INVERTER_POWER' => 'pv:inverter_power',
            'INFLUX_SENSOR_HEATPUMP_POWER' => 'heatpump:power',
          }
        end

        before do
          stub_feature(:heatpump)
          described_class.setup(env)
        end

        it 'does not include heatpump_cop (missing dependency)' do
          sensor_names = instance.top10_sensors.map(&:name)

          expect(sensor_names).to include(:heatpump_power)
          expect(sensor_names).not_to include(:heatpump_cop)
        end
      end
    end
  end

  context 'with PowerSplitter integration' do
    before do
      stub_feature(:power_splitter)
    end

    it 'automatically configures power_splitter sensors when base sensors are present' do
      env_with_base =
        env.merge('INFLUX_SENSOR_WALLBOX_POWER' => 'senec:wallbox_power')

      described_class.setup(env_with_base)

      # Base sensor should be configured
      expect(described_class.exists?(:wallbox_power)).to be true

      # PowerSplitter sensor should be auto-configured
      expect(described_class.exists?(:wallbox_power_grid)).to be true
      expect(
        described_class.measurement(:wallbox_power_grid),
      ).to eq 'power_splitter'
      expect(
        described_class.field(:wallbox_power_grid),
      ).to eq 'wallbox_power_grid'
    end

    it 'does not configure power_splitter sensors when base sensors are missing' do
      # Setup without wallbox_power
      described_class.setup(env)

      # PowerSplitter sensor should NOT be configured
      expect(described_class.exists?(:wallbox_power_grid)).to be false
    end
  end

  it 'reads the price of PublicGrid from its fixed source' do
    allow(Rails.logger).to receive(:info)
    described_class.setup(env.merge('INFLUX_SENSOR_PUBLIC_GRID_PRICE' => 'spot:price'))

    expect(Rails.logger).not_to have_received(:info).with(/PUBLIC_GRID_PRICE/)

    expect(described_class.measurement(:public_grid_price)).to eq('PublicGrid')
    expect(described_class.field(:public_grid_price)).to eq('price')
  end

  # Energy-Charts quotes the exchange price in euros alone
  it 'has no price of PublicGrid for another currency' do
    allow(Rails.application.config.x).to receive(:currency).and_return('CHF')
    described_class.setup(env)

    expect(described_class.configured?(:public_grid_price)).to be false
  end
end
