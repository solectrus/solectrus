# The visits follow each other without a gap, because the car reports its
# place after the drive: the visit of the school lasts until the car
# arrives at work
describe Car::DayTimeline::Lane do
  def at(hour, minute = 0) = Time.zone.local(2025, 12, 28, hour, minute)

  def visit(name, from, to) = PlaceVisit.new(started_at: from, ended_at: to, place: Place.new(name:))

  let(:lane) do
    visits = [visit('Home', at(0), at(7, 41)), visit('School', at(7, 41), at(8, 26)), visit('Work', at(8, 26), at(23))]
    described_class.new(car: nil, drives: [], charges: [], soc_line: [], visits:)
  end

  it 'starts a drive at the last place where the car arrived before it' do
    drive = Car::DayTimeline::Drive.new(started_at: at(7, 45), ended_at: at(8, 15), distance: 11)

    expect([lane.origin(drive), lane.goal(drive)].map(&:name)).to eq(%w[School Work])
  end

  # The stop between was too short for a visit, so the visit at work goes on
  it 'ends a round trip at the place where it started' do
    drive = Car::DayTimeline::Drive.new(started_at: at(12), ended_at: at(13), distance: 33)

    expect([lane.origin(drive), lane.goal(drive)].map(&:name)).to eq(%w[Work Work])
  end

  # The car reports its arrival late, so the visit of the school lasts
  # some minutes past the end of a drive to a place without a visit
  it 'takes no goal from a visit that ends after the drive within the late report' do
    drive = Car::DayTimeline::Drive.new(started_at: at(7, 45), ended_at: at(8, 10), distance: 11)
    lane = described_class.new(car: nil, drives: [], charges: [], soc_line: [], visits: [visit('School', at(7, 41), at(8, 26))])

    expect([lane.origin(drive)&.name, lane.goal(drive)]).to eq(['School', nil])
  end

  # The drive ends at the arrival (see Car::DayTimeline::Drives#cut)
  it 'ends a drive without a start at the place where it arrived' do
    drive = Car::DayTimeline::Drive.new(started_at: nil, ended_at: at(8, 26), distance: 11)

    expect([lane.origin(drive), lane.goal(drive)].map(&:name)).to eq(%w[School Work])
  end

  # The car stands at the shop for less than Car::Rules::MIN_STAY, so the
  # build wrote no visit there yet
  context 'with the place where the car stands now' do
    let(:drives) do
      [
        Car::DayTimeline::Drive.new(started_at: at(7, 45), ended_at: at(8, 15), distance: 11),
        Car::DayTimeline::Drive.new(started_at: at(17, 5), ended_at: at(17, 15), distance: 8),
      ]
    end
    let(:lane) do
      visits = [visit('School', at(7, 41), at(8, 15)), visit('Work', at(8, 15), at(17, 12))]
      described_class.new(car: nil, drives:, charges: [], soc_line: [], visits:, current_place: Place.new(name: 'Shop'))
    end

    it 'ends the last drive there' do
      expect([lane.origin(drives.last), lane.goal(drives.last)].map(&:name)).to eq(%w[Work Shop])
    end

    it 'keeps the goal of an earlier drive' do
      expect(lane.goal(drives.first).name).to eq('Work')
    end
  end

  # The car stood at a shop for less than Car::Rules::MIN_STAY between two
  # drives, so the shop has no visit
  context 'with a stop without a visit between two drives' do
    let(:drives) do
      [
        Car::DayTimeline::Drive.new(started_at: at(10, 35), ended_at: at(10, 59), distance: 6),
        Car::DayTimeline::Drive.new(started_at: at(11, 18), ended_at: at(11, 26), distance: 4),
      ]
    end
    let(:lane) do
      visits = [visit('Work', at(7, 20), at(10, 44)), visit('Home', at(11, 26), at(23))]
      described_class.new(car: nil, drives:, charges: [], soc_line: [], visits:)
    end

    it 'leaves the goal of the drive to the stop open' do
      expect([lane.origin(drives.first).name, lane.goal(drives.first)]).to eq(['Work', nil])
    end

    it 'leaves the start of the drive from the stop open' do
      expect([lane.origin(drives.last), lane.goal(drives.last).name]).to eq([nil, 'Home'])
    end
  end
end
