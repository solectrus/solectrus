describe Price::SpotPrices do
  subject(:spot_prices) { described_class.new(->(_name, _date) { :electricity_price_1 }) }

  let(:dates) { Date.new(2026, 10, 1)..Date.new(2026, 10, 3) }

  def add_price(time, amount)
    add_influx_point(name: Sensor::Config.measurement(:electricity_price_1), fields: { Sensor::Config.field(:electricity_price_1) => amount }, time:)
  end

  before do
    influx_batch do
      add_price(Time.zone.local(2026, 10, 1, 23), 0.10)
      add_price(Time.zone.local(2026, 10, 3, 0), 0.30)
    end
    allow(Sensor::Query::Helpers::Influx::FluxProgram).to receive(:query).and_call_original
  end

  it 'reads many days in one query, each day from its own prices' do
    spot_prices.preload(%i[electricity], dates.to_a)

    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 1, 23, 45))).to eq(0.10)
    expect(spot_prices.amounts(:electricity, Date.new(2026, 10, 2))).to be_empty
    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 3, 0, 45))).to eq(0.30)
    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 3, 1))).to be_nil
    expect(Sensor::Query::Helpers::Influx::FluxProgram).to have_received(:query).once
  end

  # A collector of quarter hours that stops: its last price holds for its
  # quarter hour alone, an hourly price for its hour
  it 'holds a price for the step of its collector' do
    influx_batch do
      add_price(Time.zone.local(2026, 10, 2, 11, 30), 0.20)
      add_price(Time.zone.local(2026, 10, 2, 11, 45), 0.25)
      add_price(Time.zone.local(2026, 10, 2, 17), 0.40)
      add_price(Time.zone.local(2026, 10, 2, 18), 0.50)
    end

    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 2, 11, 45))).to eq(0.25)
    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 2, 12))).to be_nil
    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 2, 18, 45))).to eq(0.50)
    expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 2, 19))).to be_nil
  end

  # Both prices can read the same field of a supplier
  context 'with two sensors of one field' do
    subject(:spot_prices) { described_class.new(->(name, _date) { :"#{name}_price_1" }) }

    before do
      Sensor::Config.setup(ENV.to_hash.merge('INFLUX_SENSOR_FEED_IN_PRICE_1' => Sensor::Config.mapping(:electricity_price_1)))
      influx_batch { add_price(Time.zone.local(2026, 10, 2, 18), 0.50) }
    end

    after { Sensor::Config.setup(ENV) }

    it 'holds an hourly price for its hour' do
      spot_prices.preload(%i[electricity feed_in], [Date.new(2026, 10, 2)])

      expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 2, 18, 45))).to eq(0.50)
      expect(spot_prices.at(:feed_in, Time.zone.local(2026, 10, 2, 18, 45))).to eq(0.50)
    end
  end

  describe '#billed' do
    before { add_price(Time.zone.local(2026, 10, 3, 12), 0.50) }

    it 'gives a quarter hour without a price the mean of its day' do
      expect(spot_prices.billed_at(:electricity, Time.zone.local(2026, 10, 3, 0, 45))).to eq(0.30)
      expect(spot_prices.billed_at(:electricity, Time.zone.local(2026, 10, 3, 6)).round(4)).to eq(0.40)
      expect(spot_prices.billed(:electricity, Date.new(2026, 10, 3)).size).to eq(96)
      expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 3, 6))).to be_nil
    end

    it 'leaves a day without any price empty' do
      expect(spot_prices.billed(:electricity, Date.new(2026, 10, 2))).to be_empty
      expect(spot_prices.mean(:electricity, Time.zone.local(2026, 10, 2, 12), Time.zone.local(2026, 10, 2, 13))).to be_nil
    end
  end

  # One sensor for the past, another one from the change on (see PriceDynamic)
  context 'with a sensor for each entry' do
    subject(:spot_prices) { Price::Schedule.new.spot_prices }

    before do
      Price.delete_all
      Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true, spot_sensor: 2)
      Price.create!(name: :electricity, starts_at: '2026-10-03', dynamic: true, spot_sensor: 1)
      influx_batch do
        [[1, 0.05], [3, 0.06]].each do |day, amount|
          add_influx_point(name: Sensor::Config.measurement(:electricity_price_2), fields: { Sensor::Config.field(:electricity_price_2) => amount }, time: Time.zone.local(2026, 10, day, 12))
        end
      end
    end

    it 'reads each day from the sensor of its entry, in one query' do
      spot_prices.preload(%i[electricity], dates.to_a)

      expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 1, 12))).to eq(0.05)
      expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 3, 0, 45))).to eq(0.30)
      expect(spot_prices.at(:electricity, Time.zone.local(2026, 10, 3, 12))).to be_nil
      expect(Sensor::Query::Helpers::Influx::FluxProgram).to have_received(:query).once
    end
  end
end
