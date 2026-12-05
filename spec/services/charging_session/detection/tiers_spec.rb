describe ChargingSession::Detection::Tiers do
  describe '.kwh' do
    subject(:kwh) { described_class.kwh(energy, 10.0, 4.0) }

    context 'when the tiers stay within the whole' do
      let(:energy) { { sum_tier2: { wallbox_power: 3_000.0, wallbox_power_grid: 1_000.0 }, sum_tier3: { wallbox_power: 2_000.0, wallbox_power_grid: 500.0 } } }

      it 'takes the energy of each tier' do
        expect(kwh).to eq(kwh_tiers: { sum_tier2: 3.0, sum_tier3: 2.0 }, kwh_grid_tiers: { sum_tier2: 1.0, sum_tier3: 0.5 })
      end
    end

    # The grid share reads a wider window than its clamped energy
    context 'when the tiers together hold more than the whole' do
      let(:energy) { { sum_tier2: { wallbox_power: 3_000.0, wallbox_power_grid: 3_000.0 }, sum_tier3: { wallbox_power: 2_000.0, wallbox_power_grid: 2_000.0 } } }

      it 'shrinks them by one factor, so tier 1 is never negative' do
        expect(kwh[:kwh_grid_tiers]).to eq(sum_tier2: 2.4, sum_tier3: 1.6)
        expect(kwh[:kwh_grid_tiers].values.sum).to be <= 4.0
      end
    end

    # The tiers of the electricity price and of the grid fee each cover the
    # whole energy
    context 'with the tiers of the grid fee' do
      let(:energy) { { sum_tier2: { wallbox_power: 6_000.0, wallbox_power_grid: 1_000.0 }, sum_grid_fee_tier2: { wallbox_power: 8_000.0, wallbox_power_grid: 3_000.0 } } }

      it 'keeps the tiers of each price within the whole' do
        expect(kwh).to eq(kwh_tiers: { sum_tier2: 6.0, sum_grid_fee_tier2: 8.0 }, kwh_grid_tiers: { sum_tier2: 1.0, sum_grid_fee_tier2: 3.0 })
      end
    end

    it 'has no grid tiers without a grid share' do
      expect(described_class.kwh({ sum_tier2: { wallbox_power: 1_000.0 } }, 10.0, nil)).to eq(kwh_tiers: { sum_tier2: 1.0 }, kwh_grid_tiers: {})
    end
  end
end
