describe ChargingSession::Cost do
  context 'with a bonus of the supplier' do
    before do
      Price.electricity.create!(starts_at: '2025-01-01', value: 0.50)
      Price.feed_in.create!(starts_at: '2025-01-01', value: 0.10)
    end

    def cost(...) = described_class.new.call(Date.new(2026, 1, 13), ...)

    # 3.004 - 0.008 = 2.996
    it 'rounds once, after the bonus' do
      expect(cost(6.008, 6.008, bonus: 0.008)).to eq([3.0, 3.0])
    end
  end

  context 'with dynamic prices' do
    before do
      Price.electricity.create!(starts_at: '2025-01-01', dynamic: true)
      Price.feed_in.create!(starts_at: '2025-01-01', dynamic: true)
    end

    # The money of all of the energy and the one of its grid share come from
    # the shapes of two windows, so they differ a little
    it 'gives a session without a PV share no feed-in money' do
      cost = described_class.new.call(Date.new(2026, 1, 13), 5.0, 5.0, { sum_dynamic: 1.5, sum_feed_in_dynamic: 0.57 }, { sum_dynamic: 1.5, sum_feed_in_dynamic: 0.63 })

      expect(cost).to eq([1.5, 1.5])
    end

    it 'gives the PV share the difference of the feed-in money' do
      cost = described_class.new.call(Date.new(2026, 1, 13), 5.0, 3.0, { sum_dynamic: 1.5, sum_feed_in_dynamic: 0.5 }, { sum_dynamic: 0.9, sum_feed_in_dynamic: 0.3 })

      expect(cost).to eq([1.1, 0.9])
    end
  end
end
