describe Sensor::Query::Helpers::Influx::RangeIntegrals do
  subject(:energy) { described_class.new(%i[grid_import_power], ranges, within:).call }

  let(:from) { Time.zone.local(2026, 10, 1, 21) }
  let(:to) { Time.zone.local(2026, 10, 1, 23) }
  let(:edge) { Time.zone.local(2026, 10, 1, 22) }
  let(:ranges) { { sum_tier2: [[from, edge]], sum_tier3: [[edge, to]] } }
  let(:within) { nil }

  before do
    travel_to Time.zone.local(2026, 10, 1, 23, 30)

    # 1000 W before the edge, 3000 W after it, every ten minutes from 21:05,
    # so 21:55 and 22:05 are the samples around the edge
    influx_batch do
      (0...12).each do |slot|
        time = from + 5.minutes + (slot * 10).minutes
        add_influx_point(
          name: Sensor::Config.measurement(:grid_import_power),
          fields: { Sensor::Config.field(:grid_import_power) => time < edge ? 1000 : 3000 },
          time:,
        )
      end
    end
  end

  def wh(key) = energy[key][:grid_import_power]

  it 'integrates the samples of each range' do
    expect(wh(:sum_tier2)).to be_within(0.001).of(1000 * 50 / 60.0)
    expect(wh(:sum_tier3)).to be_within(0.001).of(3000 * 50 / 60.0)
  end

  context 'with a range of times to split the edges in' do
    let(:within) { from..to }

    # The value at 22:00 is 2000 W, halfway between the two samples
    it 'splits the segment at the edge' do
      expect(wh(:sum_tier2)).to be_within(0.001).of((1000 * 50 / 60.0) + ((1000 + 2000) / 2.0 * 5 / 60))
      expect(wh(:sum_tier3)).to be_within(0.001).of((3000 * 50 / 60.0) + ((2000 + 3000) / 2.0 * 5 / 60))
    end

    context 'with a range that starts at the edge' do
      let(:ranges) { { sum_tier2: [[edge, to]] } }

      it 'gives the range the part after the edge' do
        expect(wh(:sum_tier2)).to be_within(0.001).of((3000 * 50 / 60.0) + ((2000 + 3000) / 2.0 * 5 / 60))
      end
    end

    # An edge at 21:57 inside 21:00 to 21:58, after the last sample at 21:55
    context 'without a sample after the edge' do
      let(:within) { from..(edge - 2.minutes) }
      let(:ranges) { { sum_tier2: [[from, edge - 3.minutes]], sum_tier3: [[edge - 3.minutes, edge - 2.minutes]] } }

      it 'adds nothing to the integrals' do
        expect(wh(:sum_tier2) + wh(:sum_tier3)).to be_within(0.001).of(1000 * 50 / 60.0)
      end
    end
  end

  # A window for each side of 22:00, like two charging sessions: the edge at
  # 21:30 lies inside the first window, the edge at 22:00 inside none
  context 'with a list of windows' do
    let(:within) { [from..edge, edge..to] }
    let(:ranges) { { first: [[from, edge - 30.minutes]], second: [[edge - 30.minutes, edge]], third: [[edge, to]] } }

    it 'splits the edges inside a window alone' do
      expect(wh(:first)).to be_within(0.001).of((1000 * 20 / 60.0) + (1000 * 5 / 60.0))
      expect(wh(:second)).to be_within(0.001).of((1000 * 20 / 60.0) + (1000 * 5 / 60.0))
      expect(wh(:third)).to be_within(0.001).of(3000 * 50 / 60.0)
    end
  end
end
