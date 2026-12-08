describe GridCosts::Graph::Component, type: :component do
  subject(:component) { described_class.new(costs:, revenue:) }

  let(:costs) { 100 }
  let(:revenue) { 150 }

  describe '#costs_width' do
    subject { component.costs_width }

    it { is_expected.to eq(67) }

    context 'when max is zero' do
      let(:costs) { 0 }
      let(:revenue) { 0 }

      it { is_expected.to eq(0) }
    end

    # Negative costs, like at a negative price, have no bar
    context 'with negative costs' do
      let(:costs) { -20 }

      it { is_expected.to eq(0) }
    end
  end

  describe 'rendering' do
    before { render_inline(component) }

    context 'with negative costs' do
      let(:costs) { -20 }

      it 'shows the costs as a credit in green' do
        expect(page).to have_css('.sensor-grid-costs.text-signal-positive', text: '20')
      end
    end

    context 'with negative revenue' do
      let(:revenue) { -20 }

      it 'shows the revenue in red' do
        expect(page).to have_css('.sensor-grid-revenue.text-signal-negative', text: '20')
      end
    end
  end

  describe '#revenue_width' do
    subject { component.revenue_width }

    it { is_expected.to eq(100) }

    context 'when max is zero' do
      let(:costs) { 0 }
      let(:revenue) { 0 }

      it { is_expected.to eq(0) }
    end
  end

  describe '#amounts' do
    subject(:amounts) { component.amounts }

    it { expect(amounts.sum).to eq(50) }

    context 'when costs exceed revenue' do
      let(:costs) { 200 }
      let(:revenue) { 100 }

      it { expect(amounts.sum).to eq(-100) }
    end

    # Rounded on their own, 234 - 124 = 111
    context 'with amounts that round away from the balance' do
      let(:costs) { 123.6 }
      let(:revenue) { 234.3 }

      it 'rounds them to add up' do
        expect(amounts.sum).to eq(111)
        expect(amounts.parts.sum).to eq(111)
      end
    end

    # The tooltips of the finance badges show 1,25 and 0,99
    context 'with costs that keep their value' do
      let(:costs) { 1.2474 }
      let(:revenue) { 0.9827 }

      it 'lets the revenue take the rest' do
        expect(amounts.parts).to eq([-1.25, 0.99])
        expect(amounts.sum).to eq(-0.26)
      end
    end
  end

  # A short bar has no room for its amount, so the amount stands beside it on
  # the ground of the sheet
  describe 'an amount beside its bar' do
    let(:costs) { 3.62 }
    let(:revenue) { 0.47 }

    before { render_inline(component) }

    it 'takes the color of its sign' do
      expect(page).to have_css('.text-signal-positive', text: '0.47')
      expect(page).to have_no_css('.text-white')
    end

    it 'names the balance' do
      expect(page).to have_text('Balance')
    end
  end
end
