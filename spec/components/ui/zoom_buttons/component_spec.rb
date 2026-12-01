describe Ui::ZoomButtons::Component, type: :component do
  it 'renders the button that enlarges the chart and the one that shrinks it' do
    render_inline(described_class.new)

    aggregate_failures do
      expect(page).to have_css('button[type="button"][data-chart-zoom-target="maximizeBtn"][data-action="chart-zoom#maximize"]')
      expect(page).to have_css('.hidden button[data-action="chart-zoom#minimize"]', visible: :all)
      expect(page).to have_no_css('.max-lg\:hidden')
    end
  end

  it 'hides the button that enlarges the chart on a phone' do
    render_inline(described_class.new(desktop_only: true))

    expect(page).to have_css('.max-lg\:hidden button[data-action="chart-zoom#maximize"]')
  end
end
