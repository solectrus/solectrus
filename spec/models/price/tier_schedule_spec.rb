describe Price::TierSchedule do
  # A row of 96 quarter hours with the tier of each given hour range
  def row(ranges = {})
    cells = Array.new(described_class::CELLS, 1)
    ranges.each { |hours, tier| ((hours.begin * 4)...(hours.end * 4)).each { cells[it] = tier } }
    cells.join
  end

  def window(tier, day_type, from, to, months = [])
    Price::Window.from_h(tier:, day_type:, from:, to:, months:)
  end

  def json(*seasons)
    { seasons: }.to_json
  end

  describe '.from_json' do
    subject(:windows) { described_class.from_json(text).windows.map(&:to_h) }

    context 'with one season' do
      let(:text) do
        json({ months: [], days: { weekday: row(0...6 => 2, 22...24 => 2, 17...20 => 3), saturday: row, sunday: row(0...24 => 2) } })
      end

      it 'gives a window for each run of tier 2 or tier 3, all year' do
        expect(windows).to eq(
          [
            window(2, 'weekday', '00:00', '06:00').to_h,
            window(3, 'weekday', '17:00', '20:00').to_h,
            window(2, 'weekday', '22:00', '24:00').to_h,
            window(2, 'sunday', '00:00', '24:00').to_h,
          ],
        )
      end
    end

    context 'with the highest tier' do
      let(:text) { json({ months: [], days: { weekday: row(8...10 => 3) } }) }

      it 'gives a window of that tier' do
        expect(windows).to eq([window(3, 'weekday', '08:00', '10:00').to_h])
      end
    end

    context 'with a second season' do
      let(:text) do
        json(
          { months: [], days: { weekday: row(22...24 => 2) } },
          { months: [3, 1, 2], days: { weekday: row(17...20 => 3) } },
        )
      end

      it 'gives the first season the months that no other season names' do
        expect(windows).to eq(
          [
            window(2, 'weekday', '22:00', '24:00', (4..12).to_a).to_h,
            window(3, 'weekday', '17:00', '20:00', [1, 2, 3]).to_h,
          ],
        )
      end
    end

    context 'with a second season without months' do
      let(:text) { json({ months: [], days: { weekday: row(22...24 => 2) } }, { months: [], days: { weekday: row(0...24 => 3) } }) }

      it 'drops the second season' do
        expect(windows).to eq([window(2, 'weekday', '22:00', '24:00').to_h])
      end
    end

    context 'when the other seasons take all months' do
      let(:text) do
        json(
          { months: [], days: { weekday: row(22...24 => 2) } },
          { months: (1..12).to_a, days: { weekday: row(0...6 => 2) } },
        )
      end

      it 'drops the first season' do
        expect(windows).to eq([window(2, 'weekday', '00:00', '06:00', (1..12).to_a).to_h])
      end
    end

    context 'with a short or broken row' do
      let(:text) { json({ months: [], days: { weekday: '2222x9' } }) }

      it 'reads the rest as tier 1' do
        expect(windows).to eq([window(2, 'weekday', '00:00', '01:00').to_h])
      end
    end

    it 'reads the amounts of a season besides the first one, an empty one as nil' do
      schedule = described_class.from_json(json({ months: [], days: {}, amounts: ['0.5'] }, { months: [11, 12], days: {}, amounts: ['0.34', ''] }))

      expect(schedule.season_amounts).to eq('11' => [0.34, nil], '12' => [0.34, nil])
    end

    it 'gives nil for a text that is no JSON' do
      expect(described_class.from_json('{')).to be_nil
    end

    it 'gives nil for JSON of another shape, and skips a season that is no object' do
      expect(described_class.from_json('[]')).to be_nil
      expect(described_class.from_json('{"seasons":[1]}').windows).to eq([])
    end
  end

  describe '.from_windows' do
    it 'gives the grids that give the same windows back' do
      windows = [
        window(2, 'weekday', '00:00', '06:00', (4..9).to_a),
        window(2, 'weekday', '22:00', '24:00', (4..9).to_a),
        window(3, 'saturday', '17:15', '20:00', [1, 2, 3, 10, 11, 12]),
      ]

      schedule = described_class.from_windows(windows)

      expect(schedule.seasons.map(&:months)).to eq([[], [1, 2, 3, 10, 11, 12]])
      expect(described_class.from_json(schedule.to_json).windows.map(&:to_h)).to eq(windows.map(&:to_h))
    end

    it 'keeps a window for all year in the months of another season' do
      all_year = window(2, 'weekday', '00:00', '06:00')
      winter = window(3, 'weekday', '17:00', '20:00', [1, 2, 11, 12])

      schedule = described_class.from_windows([all_year, winter])
      windows = described_class.from_json(schedule.to_json).windows

      expect(schedule.seasons.map(&:months)).to eq([[], [1, 2, 11, 12]])
      [1, 6].each do |month|
        expect(windows.select { it.applies_in?(month) && it.tier == 2 }.map { [it.from_text, it.to_text] }).to eq([%w[00:00 06:00]])
      end
    end

    it 'gives the amounts of a season with the same times back' do
          summer = window(2, 'weekday', '00:00', '06:00', (4..9).to_a)
          winter = window(2, 'weekday', '00:00', '06:00', [1, 2, 3, 10, 11, 12])
          amounts = { '11' => [0.34, nil] }.merge(%w[1 2 3 10 12].index_with { [0.34, nil] })

          schedule = described_class.from_windows([summer, winter], [[[1, 2, 3, 10, 11, 12], [0.34, nil]]])
          again = described_class.from_json(schedule.to_json)

          expect(schedule.seasons.map(&:months)).to eq([[], [1, 2, 3, 10, 11, 12]])
          expect(again.season_amounts).to eq(amounts)
          expect(again.windows.map(&:to_h)).to eq([summer, winter].map(&:to_h))
    end

    it 'gives a season to months with amounts but without windows of their own' do
      schedule = described_class.from_windows([window(2, 'weekday', '00:00', '06:00')], [[[12], [0.34]]])

      expect(schedule.seasons.map { [it.months, it.amounts] }).to eq([[[], []], [[12], [0.34]]])
      expect(described_class.from_json(schedule.to_json).season_amounts).to eq('12' => [0.34])
    end

    it 'gives the amounts back to two seasons with the same amounts' do
      rest = window(2, 'weekday', '00:00', '06:00', (3..10).to_a)
      winter = window(2, 'weekday', '01:00', '06:00', [11, 12])
      amounts = %w[1 2 11 12].index_with { [0.34, nil] }

      schedule = described_class.from_windows([rest, winter], [[[1, 2, 11, 12], [0.34, nil]]])

      expect(schedule.seasons.map { [it.months, it.amounts] }).to eq([[[], []], [[1, 2], [0.34, nil]], [[11, 12], [0.34, nil]]])
      expect(described_class.from_json(schedule.to_json).season_amounts).to eq(amounts)
    end

    it 'gives the amounts back to two seasons with the same amounts and windows of their own' do
      spring = window(2, 'weekday', '00:00', '06:00', [1, 2])
      winter = window(2, 'weekday', '01:00', '06:00', [11, 12])

      schedule = described_class.from_windows([spring, winter], [[[1, 2, 11, 12], [0.34, nil]]])

      expect(described_class.from_json(schedule.to_json).season_amounts).to eq(%w[1 2 11 12].index_with { [0.34, nil] })
    end

    it 'gives one empty season without windows' do
      schedule = described_class.from_windows([])

      expect(schedule.seasons.size).to eq(1)
      expect(schedule.seasons.first.days.values).to all(eq(Array.new(described_class::CELLS, 1)))
    end
  end
end
