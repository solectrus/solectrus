describe Ui::Meter::Component, type: :component do
  it 'renders the share as a bar' do
    render_inline(described_class.new(value: 0.62, label: 'PV share', color: 'bg-sensor-pv'))

    aggregate_failures do
      expect(page).to have_css('[role="meter"][aria-label="PV share"][aria-valuenow="62.0"].bg-line')
      expect(page).to have_css('.bg-sensor-pv[style="width: 62.0%"]')
    end
  end

  it 'keeps the share between 0 and 1' do
    render_inline(described_class.new(value: 1.4, label: 'Charge'))

    expect(page).to have_css('[aria-valuenow="100.0"] .bg-accent')
  end
end
