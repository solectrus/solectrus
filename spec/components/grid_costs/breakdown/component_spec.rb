describe GridCosts::Breakdown::Component, type: :component do
  subject(:component) { described_class.new(data:) }

  let(:timeframe) { Timeframe.new('2024-06') }
  let(:values) do
    {
      %i[grid_import_power sum] => 2000.0,
      %i[grid_energy_costs sum] => grid_costs - base_fee,
      %i[grid_base_fee sum] => base_fee,
      %i[grid_costs sum] => grid_costs,
    }
  end
  let(:data) { PowerBalance.new(Sensor::Data::Single.new(values, timeframe:)) }
  let(:grid_costs) { 50.0 }

  before { render_inline(component) }

  def numbers
    page.all('.sensor-value-number').map(&:text)
  end

  context 'with a base fee' do
    let(:base_fee) { 15.0 }

    it 'shows base fee, energy costs and their sum' do
      expect(page).to have_text('Base fee')
      expect(page).to have_text('Energy costs')
      expect(page).to have_text('Grid costs')
      expect(numbers).to eq(%w[15 35 50])
    end

    it 'marks all amounts as negative (red)' do
      expect(page).to have_css('.sensor-grid-base-fee.text-signal-negative')
      expect(page).to have_css('.sensor-grid-energy-costs.text-signal-negative')
      expect(page).to have_css('.sensor-grid-costs.text-signal-negative')
    end
  end

  # A reduced grid fee (section 14a EnWG, module 1) can turn the base fee
  # into a credit
  context 'with a negative base fee' do
    let(:base_fee) { -5.0 }

    it 'shows the fee as a credit in green' do
      expect(page).to have_css('.sensor-grid-base-fee.text-signal-positive')
      expect(page).to have_css('.sensor-grid-energy-costs.text-signal-negative')
      expect(page).to have_css('.sensor-grid-costs.text-signal-negative')
      expect(numbers).to eq(%w[5.00 55.00 50.00])
    end
  end

  # A negative dynamic price makes the energy costs negative, and with them
  # the grid costs
  context 'with negative energy costs' do
    let(:base_fee) { 12.79 }
    let(:grid_costs) { -3.54 }

    it 'shows the energy costs and the grid costs as a credit in green' do
      expect(page).to have_css('.sensor-grid-base-fee.text-signal-negative')
      expect(page).to have_css('.sensor-grid-energy-costs.text-signal-positive')
      expect(page).to have_css('.sensor-grid-costs.text-signal-positive')
      expect(numbers).to eq(%w[12.79 16.33 −3.54])
    end
  end

  # Rounding every row on its own reads "0.57 + 0.63 = 1.21"
  context 'with parts that round away from their sum' do
    let(:grid_costs) { 1.2065 }
    let(:base_fee) { 0.5726 }

    it 'prints rows that add up to the sum' do
      expect(numbers).to eq(%w[0.57 0.64 1.21])
    end
  end

  context 'without a base fee' do
    let(:base_fee) { 0.0 }

    it 'shows the grid costs alone' do
      expect(page).to have_no_text('Base fee')
      expect(numbers).to eq(%w[50])
    end
  end

  # The bonus is a part of the energy costs of the query
  context 'with a bonus of the supplier' do
    let(:base_fee) { 15.0 }
    let(:values) { super().merge(%i[grid_bonus sum] => 20.0) }

    it 'takes the bonus off the energy costs of the tariff' do
      expect(page.text).to match(/Base fee.*Energy costs.*−[[:space:]]*Bonus.*=[[:space:]]*Grid costs/m)
      expect(page).to have_css('.sensor-grid-bonus.text-signal-positive')
      expect(numbers).to eq(%w[15 55 20 50])
    end

    context 'without a base fee' do
      let(:base_fee) { 0.0 }

      it 'shows the energy costs and the bonus' do
        expect(page).to have_no_text('Base fee')
        expect(numbers).to eq(%w[70 20 50])
      end
    end
  end

  # The bonus of the contract is a part of the base fee of the query
  context 'with a bonus of the contract' do
    let(:base_fee) { 5.0 }
    let(:values) { super().merge(%i[contract_bonus sum] => 10.0) }

    it 'shows the base fee of the tariff and the bonus' do
      expect(numbers).to eq(%w[15 45 10 50])
    end

    context 'without a base fee in the tariff' do
      let(:base_fee) { -10.0 }

      it 'shows the energy costs and the bonus' do
        expect(page).to have_no_text('Base fee')
        expect(numbers).to eq(%w[60 10 50])
      end
    end

    context 'with a bonus of a consumer' do
      let(:values) { super().merge(%i[grid_bonus sum] => 20.0) }

      it 'adds both up in one row' do
        expect(numbers).to eq(%w[15 65 30 50])
      end
    end
  end

  # The reduction is a part of the base fee of the query as well
  context 'with a flat reduction of the grid fee' do
    let(:base_fee) { 5.0 }
    let(:values) { super().merge(%i[grid_fee_reduction sum] => 10.0) }

    it 'shows the base fee of the tariff and the reduction' do
      expect(page.text).to match(/Base fee.*Energy costs.*−[[:space:]]*Grid fee reduction.*=[[:space:]]*Grid costs/m)
      expect(page).to have_no_text('Bonus')
      expect(numbers).to eq(%w[15 45 10 50])
    end

    context 'with a bonus of the contract' do
      let(:values) { super().merge(%i[contract_bonus sum] => 20.0) }

      it 'keeps them apart' do
        expect(numbers).to eq(%w[35 45 20 10 50])
      end
    end
  end

  # An install without a grid meter has neither half
  context 'without the halves' do
    let(:base_fee) { 0.0 }
    let(:values) do
      super().except(%i[grid_energy_costs sum], %i[grid_base_fee sum])
    end

    it 'shows the grid costs alone' do
      expect(page).to have_no_text('Base fee')
      expect(numbers).to eq(%w[50])
    end
  end
end
