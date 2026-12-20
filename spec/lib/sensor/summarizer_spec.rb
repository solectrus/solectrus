describe Sensor::Summarizer do
  subject(:summarizer) { described_class.new([date]) }

  describe '.call' do
    context 'with Date parameter' do
      subject(:call) { described_class.call(date) }

      let(:date) { Date.current }
      let(:summarizer_instance) { instance_double(described_class, call: 1) }

      before do
        allow(described_class).to receive(:new).with([date]).and_return(
          summarizer_instance,
        )
      end

      it 'creates and calls instance with the given date' do
        call

        expect(described_class).to have_received(:new).with([date])
        expect(summarizer_instance).to have_received(:call)
      end
    end

    context 'with Range parameter' do
      subject(:call) { described_class.call(range) }

      let(:range) { Date.parse('2023-01-01')..Date.parse('2023-01-03') }
      let(:summarizer_instance) { instance_double(described_class, call: 3) }

      before do
        allow(described_class).to receive(:new).and_return(summarizer_instance)
      end

      # Which of them still need work is decided per day while building, so
      # the range is handed over as it is
      it 'creates one instance for all days of the range' do
        call

        expect(described_class).to have_received(:new).with(range.to_a)
      end
    end

    context 'with Timeframe parameter' do
      let(:timeframe) { Timeframe.new('2023-01-02') }
      let(:dates) { [Date.parse('2023-01-01'), Date.parse('2023-01-02')] }
      let(:summarizer_instance) { instance_double(described_class, call: 2) }

      before do
        allow(Summary).to receive(:missing_or_stale_days).and_return(dates)
        allow(described_class).to receive(:new).and_return(summarizer_instance)
      end

      it 'calls Summary.missing_or_stale_days with correct parameters' do
        described_class.call(timeframe)

        expect(Summary).to have_received(:missing_or_stale_days).with(
          from: timeframe.effective_beginning_date,
          to: timeframe.effective_ending_date,
          current_tolerance: Summary::CURRENT_TOLERANCE,
        )
      end

      it 'creates a single instance for all missing days' do
        described_class.call(timeframe)

        expect(described_class).to have_received(:new).with(dates)
        expect(summarizer_instance).to have_received(:call).once
      end

      it 'returns count of processed dates' do
        expect(described_class.call(timeframe)).to eq(2)
      end
    end

    context 'with invalid parameter' do
      it 'raises ArgumentError when parameter is neither Date nor Timeframe' do
        expect do
          described_class.call('invalid')
        end.to raise_error(
          ArgumentError,
          'Expected Date, Range or Timeframe, got String',
        )
      end

      it 'raises ArgumentError when timeframe is now' do
        now_timeframe = Timeframe.now

        expect { described_class.call(now_timeframe) }.to raise_error(
          ArgumentError,
        )
      end
    end
  end

  describe '.build_few' do
    subject(:build_few) { described_class.build_few(dates) }

    let(:summarizer_instance) { instance_double(described_class, call: dates.size) }

    before { allow(described_class).to receive(:new).and_return(summarizer_instance) }

    context 'with as many days as a page builds itself' do
      let(:dates) { [Date.yesterday, Date.current] }

      it 'builds them and leaves none' do
        expect(build_few).to eq([])
        expect(summarizer_instance).to have_received(:call)
      end
    end

    context 'with more days' do
      let(:dates) { ((Date.current - 2)..Date.current).to_a }

      it 'leaves all of them to the page of the build' do
        expect(build_few).to eq(dates)
        expect(described_class).not_to have_received(:new)
      end
    end
  end

  describe '#call' do
    subject(:call) { summarizer.call }

    let(:raw_data) do
      {
        grid_import_power: 100,
        #
        inverter_power_1: 210,
        inverter_power_2: 40,
        inverter_power_forecast: 30,
        house_power: 200,
        heatpump_power: 50,
        grid_export_power: 50,
        battery_charging_power: 10,
        battery_discharging_power: 20,
        wallbox_power: 30,
        custom_power_01: 10,
        custom_power_02: 20,
        custom_power_03: nil,
        custom_power_04: nil,
        custom_power_05: nil,
        custom_power_06: 30,
        custom_power_07: nil,
        custom_power_08: 40,
        custom_power_09: 50,
        custom_power_10: nil,
        custom_power_11: nil,
        custom_power_12: nil,
        custom_power_13: nil,
        custom_power_14: nil,
        custom_power_15: nil,
        custom_power_16: nil,
        custom_power_17: nil,
        custom_power_18: nil,
        custom_power_19: nil,
        custom_power_20: 60,
        #
        house_power_grid: 100,
        wallbox_power_grid: 20,
        heatpump_power_grid: 30,
        battery_charging_power_grid: 10,
        custom_power_01_grid: 10,
        custom_power_02_grid: 20,
        custom_power_03_grid: nil,
        custom_power_04_grid: nil,
        custom_power_05_grid: nil,
        custom_power_06_grid: 30,
        custom_power_07_grid: nil,
        custom_power_08_grid: 40,
        custom_power_09_grid: 50,
        custom_power_10_grid: nil,
        custom_power_11_grid: nil,
        custom_power_12_grid: nil,
        custom_power_13_grid: nil,
        custom_power_14_grid: nil,
        custom_power_15_grid: nil,
        custom_power_16_grid: nil,
        custom_power_17_grid: nil,
        custom_power_18_grid: nil,
        custom_power_19_grid: nil,
        custom_power_20_grid: 80,
        #
        heatpump_heating_power: 200,
        inverter_power: 250,
      }
    end

    let(:sum_result) { double('Sensor::Data::Single', raw_data) }

    let(:aggregation_result) do
      Sensor::Data::Single.new(
        {
          %i[battery_charging_power max] => 10,
          %i[battery_discharging_power max] => 20,
          %i[battery_soc max] => 30,
          %i[battery_soc min] => 30,
          %i[battery_soc avg] => 30,
          %i[case_temp max] => 50,
          %i[case_temp min] => 50,
          %i[case_temp avg] => 50,
          %i[grid_export_power max] => 60,
          %i[grid_import_power max] => 70,
          %i[heatpump_power max] => 80,
          %i[house_power max] => 90,
          %i[inverter_power_1 max] => 100,
          %i[inverter_power_2 max] => 50,
          %i[wallbox_power max] => 110,
          %i[inverter_power max] => 260,
          %i[outdoor_temp max] => 40,
          %i[outdoor_temp min] => 20,
          %i[outdoor_temp avg] => 30,
          %i[heatpump_tank_temp max] => 60,
          %i[heatpump_tank_temp min] => 33,
          %i[heatpump_tank_temp avg] => 40,
        },
        timeframe: Timeframe.now,
      )
    end

    before do
      stub_feature(:power_splitter, :heatpump, :car)

      # Add prices for calculated sensors
      Price.create!(name: :electricity, starts_at: 1.year.ago, amount_per_kwh: 0.25)
      Price.create!(name: :feed_in, starts_at: 1.year.ago, amount_per_kwh: 0.08)

      allow(Sensor::Query::Helpers::Influx::Integral).to receive(:new).and_return(
        instance_double(
          Sensor::Query::Helpers::Influx::Integral,
          call: sum_result,
        ),
      )

      allow(Sensor::Query::Helpers::Influx::Aggregation).to receive(:new).and_return(
        instance_double(
          Sensor::Query::Helpers::Influx::Aggregation,
          call: aggregation_result,
        ),
      )

      # The same states on each day
      allow(Sensor::Query::Helpers::Influx::DailyStates).to receive(:new).and_return(
        instance_double(
          Sensor::Query::Helpers::Influx::DailyStates,
          call: Hash.new { { car_battery_soc_1: { min: 40, max: 40, avg: 40 } } },
        ),
      )
    end

    context 'when no summary exists for the given date' do
      let(:date) { Date.current }
      let(:summary) { Summary.last }

      it 'initializes with the dates to build' do
        expect(summarizer.dates).to eq([date])
      end

      it 'creates Summary' do
        expect { call }.to change(Summary, :count).from(0).to(1)
      end

      it 'creates SummaryValues' do
        expect { call }.to change(SummaryValue, :count).from(0).to(53)

        expect(summary.values.pluck(:field, :aggregation)).to contain_exactly(
          %w[battery_charging_power max],
          %w[battery_charging_power sum],
          %w[battery_charging_power_grid sum],
          %w[battery_discharging_power max],
          %w[battery_discharging_power sum],
          %w[battery_soc avg],
          %w[battery_soc max],
          %w[battery_soc min],
          %w[car_battery_soc_1 avg],
          %w[car_battery_soc_1 max],
          %w[car_battery_soc_1 min],
          %w[case_temp avg],
          %w[case_temp max],
          %w[case_temp min],
          %w[custom_power_01 sum],
          %w[custom_power_01_grid sum],
          %w[custom_power_02 sum],
          %w[custom_power_02_grid sum],
          %w[custom_power_06 sum],
          %w[custom_power_06_grid sum],
          %w[custom_power_08 sum],
          %w[custom_power_08_grid sum],
          %w[custom_power_09 sum],
          %w[custom_power_09_grid sum],
          %w[custom_power_20 sum],
          %w[custom_power_20_grid sum],
          %w[grid_export_power max],
          %w[grid_export_power sum],
          %w[grid_import_power max],
          %w[grid_import_power sum],
          %w[heatpump_heating_power sum],
          %w[heatpump_power max],
          %w[heatpump_power sum],
          %w[heatpump_power_grid sum],
          %w[heatpump_tank_temp avg],
          %w[heatpump_tank_temp max],
          %w[heatpump_tank_temp min],
          %w[house_power max],
          %w[house_power sum],
          %w[house_power_grid sum],
          %w[inverter_power max],
          %w[inverter_power sum],
          %w[inverter_power_1 max],
          %w[inverter_power_1 sum],
          %w[inverter_power_2 max],
          %w[inverter_power_2 sum],
          %w[inverter_power_forecast sum],
          %w[outdoor_temp avg],
          %w[outdoor_temp max],
          %w[outdoor_temp min],
          %w[wallbox_power max],
          %w[wallbox_power sum],
          %w[wallbox_power_grid sum],
        )
      end

      it 'corrects values when needed' do
        call

        # Corrected
        expect(value_for(:house_power_grid)).to eq(62.5) # instead of 100
        expect(value_for(:wallbox_power_grid)).to eq(12.5) # instead of 20
        expect(value_for(:heatpump_power_grid)).to eq(18.8) # instead of 30
        expect(value_for(:battery_charging_power_grid)).to eq(6.3) # instead of 10

        # The custom sensors sit inside the house, so their grid shares are
        # capped first at their own consumption (custom_power_20: 80 -> 60) and
        # then scaled down together to fit under the house's 62.5
        expect(value_for(:custom_power_01_grid)).to eq(3) # instead of 10
        expect(value_for(:custom_power_02_grid)).to eq(6) # instead of 20
        expect(value_for(:custom_power_06_grid)).to eq(8.9) # instead of 30
        expect(value_for(:custom_power_08_grid)).to eq(11.9) # instead of 40
        expect(value_for(:custom_power_09_grid)).to eq(14.9) # instead of 50
        expect(value_for(:custom_power_20_grid)).to eq(17.9) # instead of 80

        # Not changed
        expect(value_for(:inverter_power_1)).to eq(210)
        expect(value_for(:inverter_power_2)).to eq(40)
        expect(value_for(:inverter_power_forecast)).to eq(30)
        expect(value_for(:house_power)).to eq(200)
        expect(value_for(:heatpump_power)).to eq(50)
        expect(value_for(:grid_import_power)).to eq(100)
        expect(value_for(:grid_export_power)).to eq(50)
      end

      # A Power Splitter reporting more grid than the sensor it is a share of
      # (meter failure, rounding) must not propagate: the grid sources define
      # the target the consumers are scaled to, so an inflated one would inflate
      # every consumer's costs with it.
      context 'when a grid share exceeds the sensor it belongs to' do
        let(:raw_data) do
          super().merge(
            battery_discharging_power: 20,
            battery_discharging_power_grid: 50,
          )
        end

        it 'caps the grid share at that sensor' do
          call

          expect(value_for(:battery_discharging_power_grid)).to eq(20)
        end

        it 'scales the consumers to the capped grid total' do
          call

          # 100 grid import + 20 from the battery, not + 50
          expect(
            value_for(:house_power_grid) + value_for(:wallbox_power_grid) +
              value_for(:heatpump_power_grid) +
              value_for(:battery_charging_power_grid),
          ).to be_within(0.1).of(120)
        end
      end

      private

      def value_for(field, aggregation: 'sum')
        summary.values.find_by(field:, aggregation:).value
      end
    end

    context 'when the day is outside the period of the car' do
      let(:date) { Date.yesterday }

      before { Car.create!(id: 1, active_until: date - 1) }

      it 'stores no value of the car' do
        call

        expect(SummaryValue.where(date:, field: 'car_battery_soc_1')).to be_empty
        expect(SummaryValue.where(date:, field: 'battery_soc')).to be_present
      end

      it 'removes an existing value of the car' do
        Summary.create!(date:, updated_at: date.middle_of_day)
        SummaryValue.create!(date:, field: 'car_battery_soc_1', aggregation: 'avg', value: 40)

        call

        expect(SummaryValue.where(date:, field: 'car_battery_soc_1')).to be_empty
      end
    end

    context 'when fresh summary from today exists' do
      let(:date) { Date.current }

      let!(:summary) { Summary.create!(date:, updated_at: 1.minute.ago) }

      it 'removes a value that has no data anymore' do
        SummaryValue.create!(date:, field: 'custom_power_03', aggregation: 'sum', value: 5)
        SummaryValue.create!(date:, field: 'custom_power_04', aggregation: 'sum', value: 6)

        call

        expect(SummaryValue.where(date:, field: %w[custom_power_03 custom_power_04])).to be_empty
        expect(SummaryValue.where(date:, field: 'custom_power_01')).to be_present
      end

      it 'does not create Summary' do
        expect { call }.not_to change(Summary, :count)
      end

      it 'updates Summary' do
        expect { call }.to(change { summary.reload.updated_at })
      end
    end

    context 'when fresh summary from the past exists' do
      let(:date) { Date.yesterday }

      let!(:summary) { Summary.create!(date:, updated_at: 1.minute.ago) }

      it 'does not create Summary' do
        expect { call }.not_to change(Summary, :count)
      end

      it 'does not update Summary' do
        expect { call }.not_to(change { summary.reload.updated_at })
      end

      it 'runs no step' do
        allow(ChargingSession::Detection).to receive(:new).and_call_original

        call

        expect(ChargingSession::Detection).not_to have_received(:new)
      end
    end

    context 'when stale summary already exists' do
      let(:date) { Date.yesterday }

      let!(:summary) { Summary.create!(date:, updated_at: date.middle_of_day) }

      it 'does not create Summary' do
        expect { call }.not_to change(Summary, :count)
      end

      it 'updates Summary' do
        expect { call }.to(change { summary.reload.updated_at })
      end

      it 'runs each step with something to do on the day' do
        allow(ChargingSession::Detection).to receive(:new).and_call_original
        allow(Place::VisitDetection).to receive(:new).and_call_original

        call

        expect(ChargingSession::Detection).to have_received(:new).with([date], hash_including(:curves))
        expect(Place::VisitDetection).not_to have_received(:new)
      end
    end

    # The car reports on Monday at 18:00 and then not until Thursday at
    # 10:00. Monday to Wednesday were built during the gap. The reading of
    # Monday holds until Thursday, so the gap changes none of these days.
    context 'when the days before were built during a gap of the odometer' do
      let(:monday) { Date.new(2024, 3, 4) }
      let(:date) { monday + 3 }

      def gap_days = (monday..(date - 1)).to_a

      before do
        stub_const('ENV', ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:mileage'))
        Sensor::Config.setup(ENV)

        # The day after the gap reads InfluxDB itself
        allow(Sensor::Query::Helpers::Influx::Integral).to receive(:new).and_call_original
        allow(Sensor::Query::Helpers::Influx::Aggregation).to receive(:new).and_call_original

        influx_batch do
          {
            monday.beginning_of_day - 4.hours => 980,
            monday.beginning_of_day + 8.hours => 990,
            monday.beginning_of_day + 18.hours => 1000,
            date.beginning_of_day + 10.hours => 1300,
            date.beginning_of_day + 36.hours => 1310,
          }.each { |time, value| add_influx_point(name: 'Trabant', fields: { 'mileage' => value.to_f }, time:) }
        end

        gap_days.each do |day|
          Summary.create!(date: day, updated_at: date.beginning_of_day + 2.hours)
          SummaryValue.create!(date: day, field: 'car_odometer_1', aggregation: 'sum', value: day == monday ? 20 : 0)
        end
      end

      def distance(day) = SummaryValue.find_by(field: 'car_odometer_1', date: day).value

      it 'does not build these days again' do
        expect(call).to eq(1)
      end

      # From the reading of Monday, 18:00, to the reading of Thursday, 10:00
      it 'gives the distance of the gap to the day of the next reading' do
        call

        expect(distance(date)).to eq(300)
      end
    end

    context 'with several days' do
      subject(:call) { described_class.new(dates).call }

      let(:dates) { [Date.current - 2, Date.current - 1, Date.current] }
      let(:prefetched) do
        dates.index_with { { sum: sum_result, aggregation: aggregation_result } }
      end

      before do
        allow(Sensor::Query::Helpers::Influx::DailyBatch).to receive(
          :new,
        ).and_return(
          instance_double(
            Sensor::Query::Helpers::Influx::DailyBatch,
            call: prefetched,
            meter_diffs: Sensor::Query::Helpers::Influx::DailyDiffs.new(dates, []),
            states: Sensor::Query::Helpers::Influx::DailyStates.new(dates, []),
          ),
        )
      end

      it 'fetches all days in one batch' do
        call

        expect(Sensor::Query::Helpers::Influx::DailyBatch).to have_received(
          :new,
        ).with(
          dates,
          sum_sensor_names: Sensor::SummaryBuilder.sum_sensor_names,
          aggregation_sensor_names:
            Sensor::SummaryBuilder.aggregation_sensor_names,
          meter_sensor_names: Sensor::SummaryBuilder.meter_sensor_names,
          state_sensor_names: Sensor::SummaryBuilder.state_sensor_names,
        )
      end

      it 'creates a Summary per day' do
        expect { call }.to change(Summary, :count).by(3)
      end

      it 'returns the number of days built' do
        expect(call).to eq(3)
      end

      # On a spinning disk every commit costs an fsync, so a day must not get
      # its own write
      it 'writes the values of all days in one statement' do
        statements = []
        collect = ->(*, payload) { statements << payload[:sql] }

        ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') do
          call
        end

        expect(statements.grep(/INSERT INTO "summary_values"/).size).to eq(1)
      end

      context 'when one of them is already fresh' do
        before { Summary.create!(date: dates.first, updated_at: Time.current) }

        it 'skips it' do
          expect(call).to eq(2)
        end

        it 'leaves it out of the batch' do
          call

          expect(Sensor::Query::Helpers::Influx::DailyBatch).to have_received(
            :new,
          ).with(dates.drop(1), any_args)
        end
      end
    end
  end
end
