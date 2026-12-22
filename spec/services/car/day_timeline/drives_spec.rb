describe Car::DayTimeline::Drives do
  subject(:drives) { described_class.new(readings, before:, soc:, stops:).call }

  let(:before) { nil }
  let(:soc) { [] }
  let(:stops) { [] }

  def at(hour, minute = 0) = Time.zone.local(2026, 6, 15, hour, minute)

  # [started_at, ended_at, distance] of each drive, the times as "HH:MM"
  def spans = drives.map { [it.started_at&.strftime('%H:%M'), it.ended_at.strftime('%H:%M'), it.distance] }

  context 'with a car that writes its odometer while it drives' do
    let(:readings) { [[at(9), 100], [at(9, 15), 104], [at(9, 30), 109], [at(12), 109], [at(12, 20), 112]] }

    it 'joins the increases one after the other into one drive' do
      expect(spans).to eq([['09:00', '09:30', 9], ['12:00', '12:20', 3]])
    end
  end

  # A car that reports every hour drove a short way and back: each rise is
  # a short drive somewhere within its hour
  context 'with two windows one after the other' do
    let(:readings) { [[at(9), 100], [at(10), 103], [at(11), 106]] }

    it 'keeps them apart' do
      expect(spans).to eq([['09:00', '10:00', 3], ['10:00', '11:00', 3]])
    end
  end

  # The odometer tells only that the car drove since the reading before
  context 'with a long gap before an increase' do
    let(:readings) { [[at(6), 100], [at(12, 30), 125]] }

    it 'knows the end of the drive, but not its start' do
      expect(spans).to eq([[nil, '12:30', 25]])
    end

    # 40 km/h for 25 km
    it 'assumes the start from the distance' do
      expect(drives.sole.assumed_at).to eq(at(12, 30) - 37.5.minutes)
    end

    # 16 km/h for 1 km
    context 'with a short drive' do
      let(:readings) { [[at(6), 100], [at(12, 30), 101]] }

      it 'assumes a lower speed' do
        expect(drives.sole.assumed_at).to eq(at(12, 30) - 3.75.minutes)
      end
    end

    # The first report after the gap came while the car drove on
    context 'with a drive on after the first report' do
      let(:readings) { [[at(6), 100], [at(12, 30), 125], [at(12, 45), 130]] }

      # 43 km/h for 30 km
      it 'assumes the start from the whole distance, before the first report' do
        expect(drives.sole).to have_attributes(ended_at: at(12, 45), distance: 30)
        expect(drives.sole.assumed_at).to be_within(1.minute).of(at(12, 3))
      end
    end

    context 'when the distance needs more time than the gap' do
      let(:readings) { [[at(6), 100], [at(12), 700]] }

      it 'starts the drive not before the reading before it' do
        expect(drives.sole.assumed_at).to eq(at(6))
      end
    end

    # The car stood at the charger until 12:10, so the drive started after it
    context 'with a recorded charge that ends in the gap' do
      it 'starts the drive not before the end of the charge' do
        drive = described_class.new(readings, charges: [[at(7), at(12, 10)]]).call.sole

        expect(drive).to have_attributes(assumed_at: at(12, 10), ended_at: at(12, 30), distance: 25)
      end
    end
  end

  # A car that reports each hour missed a reading during a long drive
  context 'with a gap of a missed reading before an increase' do
    let(:readings) { [[at(13, 20), 100], [at(15, 20), 310], [at(16, 20), 355]] }
    let(:soc) { [[at(13, 20), 75], [at(15, 20), 20], [at(16, 20), 13]] }

    it 'starts the drive at the earliest at the reading before the gap, as an estimate' do
      drive = drives.sole

      expect([drive.started_at, drive.earliest_at, drive.ended_at, drive.distance]).to eq([nil, at(13, 20), at(16, 20), 255])
      expect(drive).to be_estimated_start
    end
  end

  context 'with the first reading of the day above the reading before it' do
    let(:before) { [at(0) - 2.hours, 100] }
    let(:readings) { [[at(8), 104]] }

    it 'counts the increase, without a start' do
      expect(spans).to eq([[nil, '08:00', 4]])
    end
  end

  context 'without a reading before the day' do
    let(:readings) { [[at(8), 104], [at(8, 15), 106]] }

    it 'starts at the first reading of the day' do
      expect(spans).to eq([['08:00', '08:15', 2]])
    end
  end

  # Some collectors send 0 while the car is offline, and the source rounds
  context 'with a wrong reading and a small step back' do
    let(:readings) { [[at(8), 100], [at(8, 15), 0], [at(8, 30), 99.6], [at(8, 45), 100], [at(9), 103]] }

    it 'adds no drive for either' do
      expect(spans).to eq([['08:45', '09:00', 3]])
    end
  end

  # The car moved in front of the house, and the state of charge fell by a
  # point
  context 'with a short move' do
    let(:readings) { [[at(17), 1000], [at(17, 10), 1000.25], [at(18), 1000.25]] }
    let(:soc) { [[at(17), 24], [at(17, 10), 23]] }

    it 'adds no drive' do
      expect(spans).to be_empty
    end
  end

  context 'with a slow drive in short parts' do
    let(:readings) { [[at(9), 100], [at(9, 5), 100.25], [at(9, 10), 100.5]] }

    it 'joins the parts into one drive' do
      expect(spans).to eq([['09:00', '09:10', 0.5]])
    end
  end

  # The odometer of some cars stands still while they drive, but the state of
  # charge falls
  context 'with an odometer that catches up after the drive' do
    let(:readings) { [[at(9), 100], [at(9, 15), 100], [at(11), 100], [at(11, 15), 180]] }
    let(:soc) { [[at(9), 90], [at(9, 15), 90], [at(9, 30), 85], [at(10), 75], [at(10, 30), 65], [at(11), 60], [at(11, 15), 60]] }

    it 'takes the drive from the fall of the state of charge' do
      expect(spans).to eq([['09:15', '11:00', 80]])
    end
  end

  context 'with a short pause between two drives' do
    let(:readings) { [[at(9), 100], [at(9, 30), 110], [at(9, 38), 110], [at(9, 45), 120]] }

    it 'joins them' do
      expect(spans).to eq([['09:00', '09:45', 20]])
    end

    # The car stood at a place or charged, so the pause is a stop
    context 'with a stop in the pause' do
      let(:stops) { [[at(9, 31), at(9, 37)]] }

      it 'keeps them apart' do
        expect(spans).to eq([['09:00', '09:30', 10], ['09:38', '09:45', 10]])
      end
    end
  end

  # The car stood at a shop for less than a visit needs, and the odometer
  # did not rise over MIN_STOP
  context 'with an odometer that stood still in a short pause' do
    let(:readings) { [[at(9), 100], [at(9, 30), 106], [at(9, 49), 106], [at(9, 57), 110]] }
    let(:soc) { [[at(9), 33], [at(9, 30), 29], [at(9, 31), 29], [at(9, 54), 27]] }

    it 'keeps the drive there and the drive back apart' do
      expect(spans).to eq([['09:00', '09:30', 6], ['09:49', '09:57', 4]])
    end
  end

  # The car plugged in before it reported the odometer
  context 'with a charge that starts before the reading of the drive' do
    let(:readings) { [[at(9), 100], [at(9, 30), 110]] }
    let(:stops) { [[at(9, 25), at(11)]] }

    it 'ends the drive at the charge' do
      expect(spans).to eq([['09:00', '09:25', 10]])
    end
  end

  # The car drove to a shop and back. The state of charge fell by a point
  # while it stood there, which is no drive.
  context 'with a fall of the state of charge in a visit' do
    let(:readings) { [[at(9), 100], [at(9, 10), 104], [at(10, 20), 108]] }
    let(:soc) { [[at(9), 43], [at(9, 10), 42], [at(10, 10), 41], [at(10, 20), 39]] }
    let(:stops) { [[at(0), at(9, 5)], [at(9, 5), at(10, 18)], [at(10, 18), at(23)]] }

    it 'keeps the drive there and the drive back apart' do
      expect(spans).to eq([['09:00', '09:05', 4], ['10:10', '10:18', 4]])
    end
  end

  # A car that reports its place late: the visit at home lasts until the
  # car arrives at the next place. The state of charge falls by 6 points in
  # each quarter of an hour, which is a drive also within the visit.
  context 'with a long drive within the end of a visit' do
    let(:readings) { [[at(9, 45), 100], [at(10), 100], [at(10, 15), 169]] }
    let(:soc) { [[at(9), 99], [at(9, 15), 99], [at(9, 30), 93], [at(9, 45), 87], [at(10), 82], [at(10, 15), 82]] }
    let(:stops) { [[at(0), at(10, 13)], [at(10, 13), at(15, 43)]] }

    it 'takes the drive from the fall of the state of charge' do
      expect(spans).to eq([['09:15', '10:00', 69]])
    end
  end

  # A car that reports the odometer when it leaves and when it arrives. The
  # state of charge reports once while it drives, and next after the
  # arrival, so nothing shows that the car stood before the increase.
  context 'with a fall of the state of charge while the car drives' do
    let(:readings) { [[at(11, 13), 100], [at(11, 43), 100], [at(11, 54), 109]] }
    let(:soc) { [[at(11, 13), 57], [at(11, 47), 55], [at(11, 59), 54]] }
    let(:stops) { [[at(11, 13), at(11, 54)]] }

    it 'ends the drive with the increase of the odometer' do
      expect(spans).to eq([['11:43', '11:54', 9]])
    end
  end

  # The state of charge of each arrival comes a minute after the odometer.
  # The car reports no odometer when it leaves the shop, only its state of
  # charge.
  context 'with the state of charge of an arrival after the odometer' do
    let(:readings) { [[at(8, 58), 100], [at(9, 6), 104], [at(10, 18), 108]] }
    let(:soc) { [[at(8, 58), 43], [at(9, 7), 42], [at(10, 8), 41], [at(10, 19), 39]] }
    let(:stops) { [[at(0), at(9, 6)], [at(9, 6), at(10, 18)], [at(10, 18), at(23)]] }

    it 'gives the fall to the drive that arrived' do
      expect(spans).to eq([['08:58', '09:06', 4], ['10:08', '10:18', 4]])
    end
  end

  # The state of charge falls for both drives in readings one after the
  # other. The car stood from 13:14 to 13:21.
  context 'with a fall of each of two drives one after the other' do
    let(:readings) { [[at(12, 38), 100], [at(13, 14), 103], [at(13, 21), 103], [at(13, 27), 107]] }
    let(:soc) { [[at(12, 38), 69], [at(13, 15), 67], [at(13, 23), 66]] }
    let(:stops) { [[at(13, 14), at(13, 21)]] }

    it 'starts the second drive after the first one' do
      expect(spans).to eq([['12:38', '13:14', 3], ['13:21', '13:27', 4]])
    end
  end

  # The state of charge reads twice after the arrival, and falls by a point
  # between both readings
  context 'with a fall of the state of charge after the arrival' do
    let(:readings) { [[at(9), 100], [at(9, 30), 110]] }
    let(:soc) { [[at(9), 80], [at(9, 20), 76], [at(9, 31), 76], [at(9, 33), 75]] }

    it 'keeps the start before the end' do
      expect(spans).to eq([['09:00', '09:30', 10]])
    end
  end

  # A car on the way to school and on to work. Both drives touch, but the car
  # arrived at the school between them.
  context 'with an arrival between two drives that touch' do
    let(:readings) { [[at(7), 100], [at(7, 15), 100], [at(7, 30), 107], [at(7, 45), 117], [at(8), 117], [at(8, 15), 117], [at(8, 30), 128]] }
    let(:soc) { [[at(7), 58], [at(7, 15), 55], [at(7, 30), 52], [at(7, 45), 50], [at(8), 49], [at(8, 15), 47], [at(8, 30), 47]] }
    let(:stops) { [[at(0), at(7, 41)], [at(7, 41), at(8, 26)], [at(8, 26), at(23)]] }

    it 'keeps them apart, each up to its arrival' do
      expect(spans).to eq([['07:00', '07:41', 17], ['07:45', '08:15', 11]])
    end
  end

  # The car drove to a friend and back after a long stay. The state of charge
  # fell only on the way there, in the bucket of the first increase. The car
  # reports only when it parks, so the odometer reported the way back after
  # a gap in which the car stood there.
  context 'with a drive back after a long stay without a fall' do
    let(:readings) { [[at(13, 15), 100], [at(13, 25), 103], [at(15, 5), 107]] }
    let(:soc) { [[at(13, 5), 70], [at(13, 20), 72], [at(13, 25), 71], [at(15, 5), 71]] }
    let(:stops) { [[at(0), at(13, 21)], [at(13, 21), at(15, 3)], [at(15, 3), at(23)]] }

    it 'keeps the drive there and the drive back apart' do
      expect(drives.map { [it.start.strftime('%H:%M'), it.ended_at.strftime('%H:%M'), it.distance] }).to eq(
        [['13:20', '13:21', 3], ['14:52', '15:03', 4]],
      )
    end

    # 22 km/h for 4 km
    it 'assumes the start of the drive back from the distance' do
      expect(drives.last).to have_attributes(started_at: nil, earliest_at: nil)
      expect(drives.last.assumed_at).to be_within(1.second).of(at(15, 3) - 654.seconds)
    end
  end

  # The car drove to a friend and back after a long stay. The position of
  # each report came a second after its odometer, so the visit there starts
  # after the end of the drive there and after the earliest start of the
  # drive back.
  context 'with a visit that starts a second after the odometer' do
    let(:readings) { [[at(14, 3), 100], [at(14, 21), 108], [at(16, 12), 111]] }
    let(:soc) { [[at(14, 4), 78], [at(14, 10), 77], [at(14, 16), 76], [at(14, 23), 76], [at(16, 13), 75]] }
    let(:stops) { [[at(0), at(14, 21)], [at(14, 21) + 1.second, at(16, 12)], [at(16, 12) + 1.second, at(23)]] }

    # 20 km/h for 3 km
    it 'keeps the drive there and the drive back apart' do
      expect(drives.map { [it.start.strftime('%H:%M'), it.ended_at.strftime('%H:%M'), it.distance] }).to eq(
        [['14:04', '14:21', 8], ['16:03', '16:12', 3]],
      )
      expect(drives.last).to have_attributes(started_at: nil, earliest_at: nil)
    end
  end

  # A car that reports only when it parks or wakes up. It woke up at 10:15
  # and reported the drive when it parked at 11:00.
  context 'with no reading while the car drives' do
    let(:readings) { [[at(9), 100], [at(11), 125]] }
    let(:soc) { [[at(9), 80], [at(10, 15), 80], [at(11, 1), 74]] }

    # 40 km/h for 25 km
    it 'assumes the start from the distance, within the window of the readings' do
      drive = drives.sole

      expect(drive).to have_attributes(started_at: at(10, 15), assumed_at: at(11) - 37.5.minutes, ended_at: at(11))
      expect(drive.start).to eq(drive.assumed_at)
      expect(drive).to be_assumed_start
    end

    context 'when the distance needs more time than the window' do
      let(:soc) { [[at(9), 80], [at(10, 35), 80], [at(11, 1), 74]] }

      it 'keeps the window' do
        expect(drives.sole).to have_attributes(started_at: at(10, 35), assumed_at: nil)
      end
    end

    context 'with a reading while the car drives' do
      let(:soc) { [[at(9), 80], [at(10, 15), 80], [at(10, 40), 77], [at(11, 1), 74]] }

      it 'keeps the start of the readings' do
        expect(drives.sole).to have_attributes(started_at: at(10, 15), assumed_at: nil)
      end
    end
  end

  # The car drove within a gap of the readings, without a stop
  context 'with a short drive in a gap without a stop' do
    let(:readings) { [[at(13, 25), 100], [at(15, 5), 104]] }

    it 'keeps the window of the readings' do
      expect(drives.sole).to have_attributes(earliest_at: at(13, 25), ended_at: at(15, 5))
    end
  end

  # The odometer reported the last kilometres at 15:07, so the mean of its
  # bucket holds a part of them and the next bucket the rest. The car
  # arrived at 15:06.
  context 'with the rest of a drive in the bucket after the arrival' do
    let(:readings) { [[at(14, 40), 100], [at(15, 10), 110], [at(15, 15), 111], [at(16), 111]] }
    let(:stops) { [[at(15, 6), at(16, 30)]] }

    it 'adds the rest to the drive that arrived' do
      expect(spans).to eq([['14:40', '15:06', 11]])
    end

    # A drive later in the visit is no rest
    context 'with a drive after the arrival' do
      let(:readings) { [[at(14, 40), 100], [at(15, 10), 110], [at(15, 25), 110], [at(15, 40), 113], [at(16), 113]] }

      it 'keeps it apart' do
        expect(spans).to eq([['14:40', '15:06', 10], ['15:25', '15:40', 3]])
      end
    end

    # The car stood at home for three hours without a reading, then drove to
    # the next place. The odometer reported the drive when the car arrived.
    context 'with a drive after a long stay that ends at the next arrival' do
      let(:readings) { [[at(11, 43), 100], [at(11, 54), 109], [at(14, 58), 112]] }
      let(:stops) { [[at(11, 54), at(14, 58)], [at(14, 58), at(16)]] }

      it 'keeps it apart' do
        expect(spans).to eq([['11:43', '11:54', 9], [nil, '14:58', 3]])
      end
    end
  end

  # The state of charge read last before the arrival, so the fall of the next
  # drive reaches back over it. Nothing shows that the car stood before the
  # first increase, so it ends the first drive. The state of charge stood
  # before the second increase, so its fall ends the second drive.
  context 'with a fall of the next drive from a reading before the arrival' do
    let(:readings) { [[at(9, 30), 100], [at(9, 55), 110], [at(10, 45), 115]] }
    let(:soc) { [[at(9, 30), 80], [at(9, 50), 78], [at(10, 40), 76], [at(10, 45), 76]] }
    let(:stops) { [[at(10), at(10, 35)], [at(10, 50), at(23)]] }

    it 'starts the next drive at the arrival and keeps both apart' do
      expect(spans).to eq([['09:30', '09:55', 10], ['10:00', '10:40', 5]])
    end
  end

  # The car drove to a shop and back. The state of charge read only before
  # and after the stay, so its fall spans the stay. The odometer still stood
  # shortly before the drive back.
  context 'with a long fall of the state of charge over a stay' do
    let(:readings) { [[at(7, 45), 100], [at(7, 50), 104], [at(8, 35), 104], [at(8, 45), 108]] }
    let(:soc) { [[at(7, 45), 70], [at(7, 50), 70], [at(8, 40), 68], [at(8, 45), 68]] }
    let(:stops) { [[at(0), at(7, 48)], [at(7, 48), at(8, 40)], [at(8, 40), at(23)]] }

    it 'starts the drive back after the last reading of the odometer before it' do
      expect(spans).to eq([['07:45', '07:48', 4], ['08:35', '08:40', 4]])
    end
  end

  # The car arrived at a fast charger at 13:47 and reported the odometer in
  # the bucket up to 14:05, less than REPORT_LAG after it plugged in
  context 'with an odometer that reports at the charge after the drive' do
    let(:readings) { [[at(10, 35), 100], [at(13, 50), 100], [at(14, 5), 342]] }
    let(:soc) { [[at(10, 35), 92], [at(11, 35), 76], [at(12, 35), 46], [at(13, 35), 16], [at(13, 50), 12], [at(14, 5), 22]] }

    it 'ends the drive at the charge' do
      drives = described_class.new(readings, soc:, charges: [[at(13, 47), at(15, 41)]]).call

      expect(drives.map { [it.started_at&.strftime('%H:%M'), it.ended_at.strftime('%H:%M'), it.distance] }).to eq([['10:35', '13:47', 242]])
    end
  end

  # The car plugged in on the way, before the odometer read the drive
  context 'with a recorded charge in the drive' do
    let(:readings) { [[at(9), 100], [at(9, 50), 110]] }

    it 'ends the drive where the charge starts' do
      drives = described_class.new(readings, charges: [[at(9, 30), at(10)]]).call

      expect(drives.map { [it.started_at.strftime('%H:%M'), it.ended_at.strftime('%H:%M')] }).to eq([['09:00', '09:30']])
    end
  end

  # The odometer reported the drive only while the car charged, 7 minutes for
  # 2 km. A charge that runs on is no different.
  context 'with a drive that the odometer reported in a charge' do
    let(:readings) { [[at(9, 30), 100], [at(9, 45), 102]] }

    it 'ends the drive where the charge starts' do
      drive = described_class.new(readings, charges: [[at(9), at(10)]], ends_at: at(10)).call.sole

      expect([drive.start.strftime('%H:%M'), drive.ended_at, drive.assumed_start?]).to eq(['08:53', at(9), true])
    end
  end

  # The reading before is from the evening before
  context 'with a drive after a long gap that the odometer reported in a charge' do
    let(:before) { [at(0) - 6.hours, 100] }
    let(:readings) { [[at(9, 45), 102]] }

    it 'ends the drive where the charge starts' do
      drive = described_class.new(readings, before:, charges: [[at(9), at(10)]]).call.sole

      expect(drive.span.map { it.strftime('%H:%M') }).to eq(%w[08:53 09:00])
    end
  end

  # The state of charge fell from the end of the charge on, and the odometer
  # still stood in the middle of the drive, like the position up to its end
  context 'with a fall of the state of charge from the charge on' do
    let(:readings) { [[at(12, 7), 100], [at(12, 22), 100], [at(12, 37), 100], [at(12, 52), 100], [at(13, 7), 146]] }
    let(:soc) { [[at(12, 7), 82], [at(12, 22), 81], [at(12, 37), 75], [at(12, 52), 70], [at(13, 7), 69]] }

    it 'starts the drive at the end of the charge' do
      drive = described_class.new(readings, soc:, stops: [[at(10), at(13, 7)]], charges: [[at(10), at(12, 15)]]).call.sole

      expect(drive.span).to eq([at(12, 15), at(13, 7)])
    end
  end

  # The state of charge wavers by a point while the car charges
  context 'with a fall of the state of charge in a charge' do
    let(:readings) { [[at(14, 40), 100], [at(15, 40), 100], [at(15, 57), 104]] }
    let(:soc) { [[at(14, 40), 52], [at(14, 55), 51], [at(15, 25), 54], [at(15, 40), 56], [at(16, 10), 55]] }

    it 'starts the drive after the charge' do
      drive = described_class.new(readings, soc:, charges: [[at(12), at(15, 46)]]).call.sole

      expect(drive.span.map { it.strftime('%H:%M') }).to eq(%w[15:46 15:57])
    end
  end

  # The position came some seconds after the last reading in the charge
  context 'with a stop that starts in the charge before the drive' do
    let(:readings) { [[at(9, 55), 100], [at(10, 11), 104]] }

    it 'starts the drive after the charge' do
      drive = described_class.new(readings, stops: [[at(9, 56), at(10, 5)]], charges: [[at(9), at(10)]]).call.sole

      expect(drive.span.map { it.strftime('%H:%M') }).to eq(%w[10:00 10:11])
    end
  end

  # The odometer reported the last kilometres 35 minutes after the car
  # plugged in
  context 'with a late reading in the charge after the drive' do
    let(:readings) { [[at(9, 5), 100], [at(9, 15), 103], [at(9, 55), 103], [at(10), 106]] }

    def spans_with(charges) = described_class.new(readings, charges:).call.map { [it.ended_at.strftime('%H:%M'), it.distance] }

    it 'adds it to the drive that arrived at the charge' do
      expect(spans_with([[at(9, 20), at(11)]])).to eq([['09:15', 6]])
    end

    # The drive before ended more than ARRIVAL before the charge
    it 'keeps it apart from a drive that arrived elsewhere' do
      expect(spans_with([[at(9, 38), at(11)]])).to eq([['09:15', 3], ['09:38', 3]])
    end
  end

  # The odometer read before the charge and only after it again, so the last
  # kilometres can lie on both sides
  context 'with a charge between two readings of the odometer' do
    let(:charges) { [[at(11), at(13)]] }

    def spans_with(readings) = described_class.new(readings, soc:, charges:).call.map { [it.start.strftime('%H:%M'), it.ended_at.strftime('%H:%M'), it.distance] }

    # 9 minutes for 3 km
    it 'puts the drive after the charge where the time before is too short' do
      expect(spans_with([[at(10, 25), 100], [at(10, 58), 134], [at(13, 12), 137]])).to eq([['10:25', '10:58', 34], ['13:03', '13:12', 3]])
    end

    it 'keeps the drive before the charge where its time is enough' do
      expect(spans_with([[at(10, 40), 100], [at(13, 12), 103]])).to eq([['10:51', '11:00', 3]])
    end

    it 'adds the distance to the arrival where both sides are too short' do
      expect(spans_with([[at(10, 25), 100], [at(10, 58), 134], [at(13, 1), 137]])).to eq([['10:25', '10:58', 37]])
    end

    # A charge of more than Car::Rules::MAX_ESTIMATED_GAP
    it 'adds the distance to the arrival at a long charge' do
      charges.replace([[at(11), at(16)]])

      expect(spans_with([[at(10, 25), 100], [at(10, 58), 134], [at(16, 1), 137]])).to eq([['10:25', '10:58', 37]])
    end

    context 'with a fall of the state of charge before the charge' do
      let(:soc) { [[at(10, 50), 50], [at(10, 55), 48], [at(13, 12), 100]] }

      it 'keeps the drive before the charge' do
        expect(spans_with([[at(10, 50), 100], [at(13, 12), 103]])).to eq([['10:50', '11:00', 3]])
      end
    end
  end

  context 'with a longer pause between two drives' do
    let(:readings) { [[at(9), 100], [at(9, 30), 110], [at(10, 15), 110], [at(10, 30), 120]] }

    it 'keeps them apart' do
      expect(spans).to eq([['09:00', '09:30', 10], ['10:15', '10:30', 10]])
    end
  end

  # A car that reports nothing while it stands. It stood at a place from
  # 10:00 and drove on at 15:30. The state of charge reads again at 15:45,
  # already lower, and falls while the car drives.
  context 'with a fall of the state of charge over a gap in the readings' do
    let(:soc) { [[at(10), 70], [at(15, 45), 66], [at(15, 50), 64], [at(15, 55), 62], [at(16, 5), 58]] }
    let(:stops) { [[at(10), at(16, 10)]] }

    def drives_with(readings, ends_at: at(16, 10), running: true) = described_class.new(readings, soc:, stops:, ends_at:, running:).call

    def times(drive) = [drive.start, drive.ended_at, drive.distance, drive.estimated_start?, drive.ongoing]

    # The odometer reports when the car leaves and when it stops
    context 'with a reading of the odometer before the gap ends' do
      let(:readings) { [[at(10), 500], [at(15, 30), 500], [at(16, 45), 530]] }

      it 'starts the drive at that reading, so the car stood until then' do
        expect(times(drives_with(readings).sole)).to eq([at(15, 30), at(16, 45), 30, false, false])
      end
    end

    # The car wakes up only some minutes after it left
    context 'without a reading in the gap' do
      let(:readings) { [[at(10), 500], [at(16, 45), 530]] }

      it 'starts the drive at the reading of the state of charge after the gap' do
        expect(drives_with(readings).sole.start).to eq(at(15, 45))
      end
    end

    # The odometer did not report the drive yet
    context 'with a drive that still runs' do
      let(:readings) { [[at(10), 500], [at(15, 30), 500]] }

      it 'runs until now, without a distance' do
        expect(times(drives_with(readings).sole)).to eq([at(15, 30), at(16, 10), nil, false, true])
      end

      it 'adds no drive after the state of charge stopped to fall' do
        expect(drives_with(readings, ends_at: at(16, 40))).to be_empty
      end

      it 'adds no drive on a day before' do
        expect(drives_with(readings, running: false)).to be_empty
      end
    end

    # The odometer reports less often than the state of charge
    context 'with a drive that still runs after an increase' do
      let(:readings) { [[at(10), 500], [at(15, 30), 500], [at(15, 55), 515]] }

      it 'lets the drive run on with the distance so far' do
        expect(times(drives_with(readings).sole)).to eq([at(15, 30), at(16, 10), 15, false, true])
      end
    end
  end
end
