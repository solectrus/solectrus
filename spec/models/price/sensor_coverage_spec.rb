describe Price::SensorCoverage do
  let(:now) { Time.zone.local(2026, 12, 1, 12) }

  before { travel_to now }

  describe '#to_h' do
    it 'gives the dates of the first and the last price' do
      coverage = described_class.new(now - 30.days, now - 10.minutes)

      expect(coverage.to_h).to eq(first: '2026-11-01', last: '2026-12-01', current: true)
    end

    it 'has no current price after more than an hour' do
      expect(described_class.new(now - 30.days, now - 2.hours)).not_to be_current
    end

    it 'has neither dates nor a current price without prices' do
      expect(described_class.new(nil, nil).to_h).to eq(first: nil, last: nil, current: false)
    end
  end

  describe '.of' do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }
    let(:first_seen) { instance_double(Sensor::Query::FirstSeen, call: { electricity_price_1: now - 30.days }) }
    let(:last_seen) { instance_double(Sensor::Query::LastSeen, call: { electricity_price_1: now.end_of_day - 15.minutes }) }

    before do
      allow(Rails).to receive(:cache).and_return(cache)
      allow(Sensor::Query::FirstSeen).to receive(:new).and_return(first_seen)
      allow(Sensor::Query::LastSeen).to receive(:new).and_return(last_seen)
      allow(Price).to receive(:price_sensors).with('electricity').and_return(1 => :electricity_price_1, 2 => :electricity_price_2)
    end

    it 'reads the first and the last price of each configured sensor' do
      coverage = described_class.of('electricity')

      expect(coverage.transform_values(&:to_h)).to eq(
        1 => { first: '2026-11-01', last: '2026-12-01', current: true },
        2 => { first: nil, last: nil, current: false },
      )
      expect(Sensor::Query::FirstSeen).to have_received(:new).with(%i[electricity_price_1 electricity_price_2], since: Time.utc(1970))
    end

    it 'keeps the last price until its time' do
      2.times { described_class.of('electricity') }
      travel_to now + 10.minutes
      described_class.of('electricity')

      # The sensor without prices checks again after five minutes
      expect(Sensor::Query::FirstSeen).to have_received(:new).with(%i[electricity_price_1 electricity_price_2], since: Time.utc(1970)).once
      expect(Sensor::Query::FirstSeen).to have_received(:new).with([:electricity_price_2], since: Time.utc(1970)).once
      expect(Sensor::Query::LastSeen).to have_received(:new).with(%i[electricity_price_1 electricity_price_2], since: Time.utc(1970)).once
      expect(Sensor::Query::LastSeen).to have_received(:new).with([:electricity_price_2], since: Time.utc(1970)).once
    end
  end
end
