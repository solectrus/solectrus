describe Car::DayTimeline::Component, type: :component do
  subject(:html) { render_inline(described_class.new(timeline:)) }

  def at(hour, minute = 0) = Time.zone.local(2026, 6, 15, hour, minute)

  # A time from one clock to another, as the tooltip writes it
  def range(from, to) = "#{from}\u202F–\u202F#{to}"

  def car = Car.new(id: 1, name: 'Trabant')

  def soc = [[at(0), 80], [at(9), 40], [at(18), 90]]

  # The line of the readings, its fall on the drive and its rise on the charge
  def soc_line = Car::DayTimeline::SocLine.new(soc, ends_at: at(18), drives: [[drive.started_at || drive.ended_at, drive.ended_at]], charges: [[at(12), at(18)]]).call

  let(:drive) { Car::DayTimeline::Drive.new(started_at: at(6), ended_at: at(9), distance: 120) }
  let(:session) { ChargingSession.new(kind: :wallbox, car_id: 1, started_at: at(12), ended_at: at(18), kwh: 20, kwh_grid: 5, cost: 3.5, soc_from: 40, soc_to: 90) }
  let(:visits) { [] }
  let(:lanes) { [Car::DayTimeline::Lane.new(car:, drives: [drive], charges: [charge(session)], soc_line:, visits:)] }
  let(:timeline) { instance_double(Car::DayTimeline, lanes:, timeframe: Timeframe.new('2026-06-15'), now?: false) }

  def charge(session) = Car::DayTimeline::Charge.new(session:, spans: [[session.started_at, session.ended_at]])

  # The data of the chart of the first lane
  def chart = JSON.parse(html.at_css('script[type="application/json"]').text, symbolize_names: true)

  # The events of a kind, in the order of time
  def events(kind) = chart[:events].select { it[:kind] == kind }

  # The labels of all events for a screen reader
  def labels = html.css('ul.sr-only li').map { (it.at_css('a') || it).text.strip }

  def label(title) = labels.find { it.start_with?(title) }

  def ms(time) = time.to_i * 1000

  before do
    Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer'))
  end

  after { Sensor::Config.setup(ENV) }

  it 'places the drive and the charge on the day' do
    expect(chart).to include(from: ms(at(0)), to: ms(at(0) + 1.day), today: false, zone: Time.zone.name)
    expect(events('drive').sole).to include(from: ms(at(6)), to: ms(at(9)), badge: { amount: 120.0, unit: 'km' }, estimated: false)
    expect(events('charge').sole).to include(from: ms(at(12)), to: ms(at(18)), badge: { amount: 20.0, unit: 'kWh', detail: 'Home' }, estimated: false)
  end

  it 'tells the numbers of each event' do
    expect(label('Driving')).to eq("Driving, #{range('06:00', '09:00')}, Distance 120 km, SOC 80 → 40 %")
    expect(label('Charging')).to eq("Charging at the wallbox, #{range('12:00', '18:00')}, Charged 20.0 kWh, PV share 75 %, SOC 40 → 90 %, Cost 3.50 €")
  end

  # A high bonus of the supplier brings the cost below zero
  context 'with a bonus' do
    let(:session) { ChargingSession.new(kind: :wallbox, car_id: 1, started_at: at(12), ended_at: at(18), kwh: 20, kwh_grid: 5, cost: -1.5) }

    def charge(session) = Car::DayTimeline::Charge.new(session:, spans: [[at(12), at(18)]], bonus: 5.0)

    it 'tells how the cost comes about' do
      expect(label('Charging')).to end_with('Cost without bonus 3.50 €, Bonus -5.00 €, Cost -1.50 €')
    end

    # An amount from 10 euros on has no cents of its own
    it 'shows amounts that add up' do
      session.cost = 9.6
      expect(label('Charging')).to end_with('Cost without bonus 14.60 €, Bonus -5.00 €, Cost 9.60 €')
    end
  end

  # The readings lie far apart, so the fall on the drive and the rise on the
  # charge are estimates
  it 'draws the state of charge as a line that falls on the drive and rises on the charge' do
    expect(chart[:soc]).to eq(
      [[ms(at(0)), 80.0, 1], [ms(at(6)), 80.0, 0], [ms(at(9)), 40.0, 1], [ms(at(12)), 40.0, 0], [ms(at(18)), 90.0, 1]],
    )
  end

  it 'names the state of charge at the start and at the end for a screen reader' do
    expect(html.at_css('canvas[role="img"]')['aria-label']).to eq('SOC from 80 % to 90 %')
  end

  # A car reports whole percent, so a charge is a stair of small steps. The
  # line runs through the middle of each step, and holds where the car
  # holds its value for longer.
  context 'with a charge in steps of 1 %' do
    def soc = [[at(11, 30), 40], [at(12), 41], [at(12, 10), 42], [at(12, 20), 43]]

    def soc_line = Car::DayTimeline::SocLine.new(soc, ends_at: at(18)).call

    it 'draws a slope in place of the stair' do
      expect(chart[:soc].pluck(1)).to eq([40.0, 40.0, 40.5, 41.5, 42.5, 43.0, 43.0])
    end

    it 'keeps the readings for the tooltip' do
      expect(chart[:socReadings].filter_map { |time, percent, _| percent if time == ms(at(12, 10)) }.last).to eq(42.0)
    end
  end

  # The odometer tells only when the drive ended
  context 'with a drive without a start' do
    let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, assumed_at: at(8, 30), ended_at: at(9), distance: 20) }

    it 'starts at the assumed time and says so' do
      expect(events('drive').sole).to include(from: ms(at(8, 30)), to: ms(at(9)))
      expect(label('Driving')).to start_with('Driving, until 09:00').and include('so the start is estimated from the distance')
    end

    # The car reported nothing while it drove, so the window of the readings
    # is longer than the drive
    context 'with a longer window of the readings' do
      let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, earliest_at: at(7), assumed_at: at(8, 30), ended_at: at(9), distance: 20) }

      it 'names neither the window nor its estimated start' do
        expect(events('drive').sole).to include(from: ms(at(8, 30)), to: ms(at(9)))
        expect(label('Driving')).to start_with('Driving, until 09:00')
        expect(label('Driving')).not_to include('No readings in the hour before')
      end
    end
  end

  # A car that reports each hour: a short drive at some time in the hour
  context 'with a drive too slow for its time' do
    let(:drive) { Car::DayTimeline::Drive.new(started_at: at(8, 15), ended_at: at(9), distance: 1) }

    it 'names the window' do
      expect(label('Driving')).to include('the drive took place at some time in this window')
    end
  end

  context 'with a drive too fast for its time' do
    let(:drive) { Car::DayTimeline::Drive.new(started_at: at(8), ended_at: at(9), distance: 255) }

    it 'says so' do
      expect(label('Driving')).to include('The distance does not fit the duration')
    end
  end

  # A gap in the readings before the drive
  context 'with a drive with an estimated start' do
    let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, earliest_at: at(7), ended_at: at(9), distance: 120) }

    it 'starts at the earliest time and says so' do
      expect(events('drive').sole).to include(from: ms(at(7)), to: ms(at(9)))
      expect(label('Driving')).to start_with("Driving, #{range('07:00', '09:00')}").and include('No readings in the hour before, so the start is estimated')
    end

    context 'when it is too slow for its time' do
      let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, earliest_at: at(7), ended_at: at(9), distance: 1) }

      it 'names only the window' do
        expect(label('Driving')).to include('the drive took place at some time in this window')
        expect(label('Driving')).not_to include('so the start is estimated')
      end
    end
  end

  # The odometer did not tell the drive yet (see Car::DayTimeline::Drives)
  context 'with a drive that runs at now' do
    let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, earliest_at: at(7), ended_at: at(9), distance: nil, ongoing: true) }

    it 'names no end and no distance' do
      expect(events('drive').sole).not_to include(:badge)
      expect(label('Driving')).to start_with('Driving, since 07:00')
      expect(label('Driving')).not_to include('Distance')
    end

    # Neither end is a reading, so the tooltip has no time
    context 'with an assumed start' do
      let(:drive) { Car::DayTimeline::Drive.new(started_at: nil, assumed_at: at(7), ended_at: at(9), distance: 20, ongoing: true) }

      it 'names no time' do
        expect(events('drive').sole[:lines]).to eq([])
        expect(label('Driving')).to start_with('Driving, Distance')
      end
    end
  end

  it 'offers the zoom of a chart with a state of charge' do
    expect(html.css('[data-zoom-root] [data-chart-zoom-target="maximizeBtn"]').size).to eq(1)
  end

  # Only the admin gets the visits (see Car::DayTimeline)
  context 'with the visits of places' do
    let(:visits) do
      [
        PlaceVisit.new(started_at: at(0), ended_at: at(6), place: Place.new(name: 'Home')),
        PlaceVisit.new(started_at: at(9, 5), ended_at: at(17), place: Place.new(name: 'Office')),
      ]
    end

    it 'names the start and the goal of the drive' do
      expect(label('Driving')).to include('Home → Office')
    end

    # A place without a name says nothing
    context 'with one known place' do
      let(:visits) { [PlaceVisit.new(started_at: at(0), ended_at: at(6), place: Place.new(name: 'Home')), PlaceVisit.new(started_at: at(9, 5), ended_at: at(17), place: Place.new)] }

      it 'names this place alone' do
        expect(label('Driving')).to include(', From Home, ')
      end

      # An unsaved place, like where the car stands now, has no address to ask for
      it 'asks for no name of an unsaved place' do
        expect(events('drive').sole).not_to include(:goal)
      end
    end

    # A new place gets its address only when the user asks for it
    context 'with a goal without an address' do
      let(:visits) { [PlaceVisit.new(started_at: at(0), ended_at: at(6), place: Place.new(name: 'Home')), PlaceVisit.new(started_at: at(9, 5), ended_at: at(17), place: Place.create!(latitude: 50.92263, longitude: 1.40706))] }

      it 'gives the tooltip the address of its name and the lines for it' do
        expect(events('drive').sole[:goal]).to eq(url: "/cars/places/#{Place.last.id}/name", lines: [range('06:00', '09:00'), 'Home → :place'])
      end

      it 'names the goal alone without a known start' do
        visits.first.place.name = nil

        expect(events('drive').sole[:goal][:lines].last).to eq('To :place')
      end

      it 'does not ask again for a place whose address has no town' do
        visits.last.place.update!(geocoding: { 'address' => { 'road' => 'A road' } })

        expect(events('drive').sole).not_to include(:goal)
      end

      it 'asks nothing when Nominatim is off' do
        allow(Place::Nominatim).to receive(:enabled?).and_return(false)

        expect(events('drive').sole).not_to include(:goal)
      end
    end

    context 'with a known goal' do
      let(:visits) { [PlaceVisit.new(started_at: at(0), ended_at: at(6), place: Place.new), PlaceVisit.new(started_at: at(9, 5), ended_at: at(17), place: Place.new(name: 'Office'))] }

      it 'names the goal alone' do
        expect(label('Driving')).to include(', To Office, ')
      end
    end

    context 'with a drive back to its start' do
      let(:visits) { [PlaceVisit.new(started_at: at(0), ended_at: at(6), place: Place.new(name: 'Home')), PlaceVisit.new(started_at: at(9, 5), ended_at: at(17), place: Place.new(name: 'Home'))] }

      it 'names the place once' do
        expect(label('Driving')).to include(', Home, ')
      end
    end
  end

  # The place of an offsite session is personal data, like in the list
  context 'with an offsite session' do
    let(:session) { ChargingSession.new(id: 7, kind: :offsite, car_id: 1, started_at: at(12), ended_at: at(13), kwh: 30, address: 'Hauptstraße 1, Bensheim') }

    it 'says below its bar that it charged offsite' do
      expect(events('charge').sole[:badge]).to eq(amount: 30.0, unit: 'kWh', detail: 'Offsite', general: 'Offsite')
    end

    context 'with a town in its address' do
      let(:session) { ChargingSession.new(id: 7, kind: :offsite, car_id: 1, started_at: at(12), ended_at: at(13), kwh: 30, address: 'DE-12345 Chargeville, Station Road 1') }

      it 'names the town below its bar to the admin alone' do
        allow(vc_test_controller).to receive(:admin?).and_return(true)
        expect(events('charge').sole[:badge]).to include(detail: 'Chargeville', general: 'Offsite')
      end

      it 'hides the town from a visitor' do
        allow(vc_test_controller).to receive(:admin?).and_return(false)
        expect(html.to_html).not_to include('Chargeville')
      end
    end

    it 'names its place to the admin alone' do
      allow(vc_test_controller).to receive(:admin?).and_return(true)
      expect(html.css('a').map(&:text)).to all(include('Hauptstraße 1, Bensheim'))

      allow(vc_test_controller).to receive(:admin?).and_return(false)
      expect(render_inline(described_class.new(timeline:)).text).not_to include('Hauptstraße')
    end

    # In the modal on the desktop, in a sheet on a phone
    it 'opens its form for the admin with a click' do
      allow(vc_test_controller).to receive(:admin?).and_return(true)

      desktop, phone = html.css('a[href^="/cars/charging_sessions/7/edit"]').pluck('href')
      expect(desktop).not_to include('sheet=1')
      expect(phone).to include('sheet=1')
      expect(html.css('a[data-turbo-frame="modal"][href^="/cars/charging_sessions/7/edit"]').size).to eq(2)
    end

    it 'opens nothing for a visitor' do
      allow(vc_test_controller).to receive(:admin?).and_return(false)

      expect(html.css('a[href*="/edit"]')).to be_empty
    end
  end

  context 'with a day that runs' do
    before { travel_to at(18) }

    # The chart shades the rest of the day
    it 'tells the chart' do
      expect(chart[:today]).to be(true)
    end
  end

  context 'with several cars' do
    let(:lanes) do
      [
        Car::DayTimeline::Lane.new(car:, drives: [drive], charges: [], soc_line: [], visits: []),
        Car::DayTimeline::Lane.new(car: nil, drives: [], charges: [charge(session)], soc_line: [], visits: []),
      ]
    end

    it 'draws a timeline for each car and for the guest, each with its name' do
      expect(html.css('section').size).to eq(2)
      expect(html.css('h2').map { it.text.squish }).to eq([car.display_name, 'Guest'])
    end

    # Without readings on the day, a tile fills the place of the line. The
    # guest never has a state of charge, so it needs none.
    it 'tells that the car has no state of charge' do
      expect(html.css('section').map { it.text.include?('No state of charge') }).to eq([true, false])
    end

    # On the desktop, the timeline of a car grows into the height of the
    # cards, and that of the guest keeps its height
    context 'with a state of charge of one car' do
      let(:lanes) do
        [
          Car::DayTimeline::Lane.new(car:, drives: [drive], charges: [], soc_line:, visits: []),
          Car::DayTimeline::Lane.new(car: nil, drives: [], charges: [charge(session)], soc_line: [], visits: []),
        ]
      end

      it 'lets the timeline of this car grow on the desktop alone' do
        expect(html.text).not_to include('No state of charge')
        expect(html.css('section').map { it['class'].split.include?('lg:flex-1') }).to eq([true, false])
      end
    end
  end

  # Beside the cards of a day, in the place of the chart of a period
  it 'names no car in the title of a single timeline' do
    expect(html.css('h2').map { it.text.squish }).to eq(['Course of the day'])
  end

  # "all" with a single car in use on the day
  context 'when named' do
    subject(:html) { render_inline(described_class.new(timeline:, named: true)) }

    it 'names the car alone also on a single timeline' do
      expect(html.css('h2').map { it.text.squish }).to eq([car.display_name])
    end
  end

  # The guest has no drives and no state of charge, so its lane alone needs
  # no height
  context 'with the guest alone' do
    let(:lanes) { [Car::DayTimeline::Lane.new(car: nil, drives: [], charges: [charge(session)], soc_line: [], visits: [])] }

    it 'has the lane of the charges alone' do
      expect(chart).to include(charging: 'Charging')
      expect(chart).not_to include(:driving)
      expect(chart).not_to include(:soc)
      expect(html.at_css('.h-30 canvas')).to be_present
    end
  end

  # The wallbox sent no data from 15:00 to 16:30
  context 'with a gap in the data of the wallbox' do
    let(:lanes) do
      charge = Car::DayTimeline::Charge.new(session:, spans: [[at(12), at(18)]], gaps: [[at(15), at(16, 30)]])
      [Car::DayTimeline::Lane.new(car:, drives: [], charges: [charge], soc_line: [], visits: [])]
    end

    it 'says so' do
      expect(label('Charging')).to end_with('The wallbox sent no readings for a while')
    end
  end

  # The car stayed plugged in from 14:00 to 16:00 and after the charge
  context 'with a pause and a plug' do
    let(:lanes) do
      charge = Car::DayTimeline::Charge.new(session:, spans: [[at(12), at(14)], [at(16), at(18)]])
      [Car::DayTimeline::Lane.new(car:, drives: [], charges: [charge], soc_line: [], visits: [], plugged: [[at(18), at(20)]])]
    end

    it 'draws the charge as one event with its pause' do
      expect(events('charge').sole).to include(from: ms(at(12)), to: ms(at(18)), pauses: [[ms(at(14)), ms(at(16))]])
      # The end of the charge tells the start of the time plugged in
      expect(label('Plugged in')).to eq('Plugged in, until 20:00')
    end

    # On the running day, the car is plugged in up to now
    it 'keeps a time plugged in up to now open' do
      allow(timeline).to receive(:now?).and_return(true)

      expect(label('Plugged in')).to eq('Plugged in')
    end
  end

  # The car was plugged in from the night before and again over the next
  # midnight
  context 'with a time plugged in over midnight' do
    let(:lanes) { [Car::DayTimeline::Lane.new(car:, drives: [], charges: [], soc_line: [], visits: [], plugged: [[at(0), at(7)], [at(23), at(0) + 1.day]])] }

    it 'leaves the end at midnight open' do
      expect(labels).to eq(['Plugged in, until 07:00', 'Plugged in, since 23:00'])
    end
  end

  # The car charged from the evening before until the night, and again from
  # the evening over the next midnight
  context 'with offsite sessions over midnight' do
    def night = ChargingSession.new(kind: :offsite, car_id: 1, started_at: at(22) - 1.day, ended_at: at(3), kwh: 30, cost: 9)

    def evening = ChargingSession.new(kind: :offsite, car_id: 1, started_at: at(22), ended_at: at(2) + 1.day, kwh: 20, cost: 6)

    let(:lanes) do
      charges = [Car::DayTimeline::Charge.new(session: night, spans: [[at(0), at(3)]]), Car::DayTimeline::Charge.new(session: evening, spans: [[at(22), at(0) + 1.day]])]
      [Car::DayTimeline::Lane.new(car:, drives: [], charges:, soc_line: [], visits: [])]
    end

    before { allow(vc_test_controller).to receive(:admin?).and_return(false) }

    it 'leaves the end at midnight open' do
      expect(labels.first).to include('Offsite charging, until 03:00')
      expect(labels.last).to include('Offsite charging, since 22:00')
    end

    it 'says that a charge from the day before counts there' do
      expect(labels.map { it.include?('Counts for the day on which it started') }).to eq([true, false])
    end

    # Its energy is not in the figures of this day
    it 'has no energy above the bar of a charge from the day before' do
      expect(events('charge').map { it.key?(:badge) }).to eq([false, true])
    end
  end

  context 'with an offsite session without an end' do
    let(:session) { ChargingSession.new(kind: :offsite, car_id: 1, started_at: at(12), kwh: 30, cost: 9) }
    let(:lanes) { [Car::DayTimeline::Lane.new(car:, drives: [], charges: [Car::DayTimeline::Charge.new(session:, spans: [[at(12), at(14)]])], soc_line: [], visits: [])] }

    before { allow(vc_test_controller).to receive(:admin?).and_return(false) }

    it 'marks its time as an estimate' do
      expect(events('charge').sole[:estimated]).to be(true)
      expect(label('Offsite')).to include("Offsite charging, #{range('12:00', '14:00')}", 'Time estimated, as recorded without an end')
    end
  end

  it 'has a placeholder in its height' do
    html = render_inline(described_class.placeholder)

    expect(html.at_css('.min-h-80.flex-1')).to be_present
    expect(html.css('canvas')).to be_empty
    expect(html.css('h2').map { it.text.squish }).to eq(['Course of the day'])
  end

  it 'shows the title of the first timeline in a named placeholder' do
    html = render_inline(described_class.placeholder(named: true, car:))

    expect(html.css('h2').map { it.text.squish }).to eq([car.display_name])
  end
end
