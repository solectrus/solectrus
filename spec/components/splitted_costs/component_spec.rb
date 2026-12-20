describe SplittedCosts::Component, type: :component do
  subject(:component) do
    described_class.new(costs:, power_grid_ratio:, grid_costs:, pv_costs:, note:)
  end

  let(:costs) { 12.34 }
  let(:power_grid_ratio) { 50 }
  let(:grid_costs) { nil }
  let(:pv_costs) { nil }
  let(:note) { nil }

  it 'renders' do
    render_inline(component)

    expect(page).to have_text '50 %'
    expect(page).to have_text '12 €'
  end

  it 'marks costs as negative (red)' do
    render_inline(component)

    expect(page).to have_css('.sensor-total-costs.text-signal-negative')
  end

  # The battery has a grid share worth showing, but no costs of its own
  context 'without costs' do
    let(:costs) { nil }

    it 'still renders the ratio' do
      render_inline(component)

      expect(page).to have_text '50 %'
    end

    it 'renders no costs at all' do
      render_inline(component)

      expect(page).to have_no_css('.sensor-total-costs')
      expect(page).to have_no_text '–'
    end

    context 'with a note' do
      let(:note) { 'Billed on discharge' }

      it 'explains where the costs went' do
        render_inline(component)

        expect(page).to have_text 'Billed on discharge'
      end
    end
  end

  context 'with two cost halves' do
    let(:grid_costs) { 1.45 }
    let(:pv_costs) { 1.52 }
    let(:costs) { 2.97 }

    before { render_inline(component) }

    it 'names both rows' do
      expect(page).to have_text 'Grid costs'
      expect(page).to have_text 'Economic costs'
    end

    context 'with a German locale' do
      around { |example| I18n.with_locale(:de) { example.run } }

      it 'names them too' do
        expect(page).to have_text 'Netzbezugskosten'
        expect(page).to have_text 'Entg. Einspeisevergütung'
        expect(page).to have_text 'Wirtschaftliche Kosten'
      end
    end
  end

  # The house carries the base fee in its grid costs. The breakdown splits them
  # into the fee and the energy costs, and the three rows add up to the total.
  context 'with a base fee in the grid costs' do
    subject(:component) do
      described_class.new(costs:, power_grid_ratio:, grid_costs:, pv_costs:, base_fee: 0.59)
    end

    let(:grid_costs) { 1.45 }
    let(:pv_costs) { 1.52 }
    let(:costs) { 2.97 }

    it 'adds up the rows as a calculation' do
      render_inline(component)

      expect(page.text).to match(/Base fee.*\+\s*Energy costs.*=\s*Grid costs.*1\.45.*\+\s*Opportunity costs.*=\s*Economic costs/m)
      expect(page).to have_text 'Opportunity costs'
      expect(page).to have_text '2.97 €'
    end

    it 'rounds the three parts to add up to the total' do
      expect(
        [component.base_fee, component.energy_costs, component.pv_costs],
      ).to eq([0.59, 0.86, 1.52])
      expect(component.grid_costs).to eq(1.45)
      expect(component.costs).to eq(2.97)
    end

    context 'with a German locale' do
      around { |example| I18n.with_locale(:de) { example.run } }

      it 'names the rows too' do
        render_inline(component)

        expect(page).to have_text 'Verbrauchspreis'
        expect(page).to have_text 'Grundpreis'
      end
    end

    # A reduced grid fee (section 14a EnWG, module 1) can turn the base fee
    # into a credit
    context 'with a negative fee' do
      subject(:component) do
        described_class.new(costs:, power_grid_ratio:, grid_costs:, pv_costs:, base_fee: -0.59)
      end

      it 'shows the fee as a credit in green' do
        render_inline(component)

        expect(page.text).to match(/Base fee.*\+\s*Energy costs.*=\s*Grid costs/m)
        expect(page).to have_css('.text-signal-positive', text: '0.59')
        expect(component.energy_costs).to eq(2.04)
      end
    end

    context 'without a fee' do
      subject(:component) do
        described_class.new(costs:, power_grid_ratio:, grid_costs:, pv_costs:, base_fee: 0)
      end

      it 'keeps the grid costs in one row' do
        render_inline(component)

        expect(page).to have_text 'Grid costs'
        expect(page).to have_no_text 'Base fee'
      end
    end

    context 'without grid costs' do
      let(:grid_costs) { nil }

      it 'renders no row for the fee' do
        render_inline(component)

        expect(page).to have_no_text 'Base fee'
      end
    end
  end

  # The grid costs and the base fee are already lower by the bonus
  context 'with a bonus in the grid costs' do
    subject(:component) do
      described_class.new(costs: -0.48, power_grid_ratio: 50, grid_costs: -2.0, pv_costs: 1.52, base_fee: -4.41, bonus: 5.0)
    end

    it 'adds up the rows as a calculation' do
      render_inline(component)

      expect(page.text).to match(/Base fee.*\+\s*Energy costs.*−\s*Bonus.*=\s*Grid costs.*\+\s*Opportunity costs.*=\s*Economic costs/m)
      expect(page).to have_css('.text-signal-positive', text: '5.00')
      expect(page).to have_css('.text-signal-positive', text: '−2.00')
      expect(page).to have_css('.sensor-total-costs.splitted-costs-amount', text: '−0.48')
      expect([component.base_fee, component.energy_costs, component.bonus, component.grid_costs, component.pv_costs, component.costs]).to eq([0.59, 2.41, -5.0, -2.0, 1.52, -0.48])
    end

    context 'without a base fee' do
      subject(:component) do
        described_class.new(costs: -0.48, power_grid_ratio: 50, grid_costs: -2.0, pv_costs: 1.52, bonus: 5.0)
      end

      it 'starts with the energy costs' do
        render_inline(component)

        expect(page).to have_no_text 'Base fee'
        expect(page.text).to match(/Energy costs.*−\s*Bonus.*=\s*Grid costs/m)
        expect(component.energy_costs).to eq(3.0)
      end
    end
  end

  describe '#costs' do
    context 'without breakdown' do
      it 'returns original costs' do
        expect(component.costs).to eq(12.34)
      end
    end

    # Rounded on their own, the parts show 2,32 and 3,50 -- 5,82 in sum,
    # while the key figure shows 5,83. The missing cent goes to the last part,
    # the rest of the total.
    context 'with parts that round away from the total' do
      let(:grid_costs) { 2.323 }
      let(:pv_costs) { 3.504 }
      let(:costs) { 5.827 }

      it 'keeps the total of the key figure' do
        expect(component.costs).to eq(5.83)
      end

      it 'rounds the parts to add up to it' do
        expect([component.grid_costs, component.pv_costs]).to eq([2.32, 3.51])
      end
    end

    # Money loses its decimals from 10 upwards. When all amounts are that
    # large, total and parts show whole amounts.
    context 'with amounts large enough to lose their decimals' do
      let(:grid_costs) { 43.28 }
      let(:pv_costs) { 12.35 }
      let(:costs) { 55.63 }

      it 'rounds total and parts to whole amounts that add up' do
        expect(component.precision).to eq(0)
        expect([component.grid_costs, component.pv_costs]).to eq([43.0, 13.0])
        expect(component.costs).to eq(56)
      end
    end
  end
end
