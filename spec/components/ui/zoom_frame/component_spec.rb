describe Ui::ZoomFrame::Component, type: :component do
  it 'frames the chart with the zoom, its title and the loading overlay' do
    render_inline(described_class.new(title: 'Generation', subtitle: 'November 2026', data: { controller: 'chart', chart_kind_value: 'bar' })) do
      '<canvas></canvas>'.html_safe
    end

    aggregate_failures do
      expect(page).to have_css('div.group\/zoom[data-controller="chart chart-zoom"][data-chart-kind-value="bar"] canvas')
      expect(page).to have_css('[data-chart-zoom-target="maximizeBtn"]')
      expect(page).to have_css('.hidden', text: 'November 2026', visible: :all)
      expect(page).to have_css('[data-chart-zoom-target="loading"]', visible: :all)
    end
  end

  it 'puts its controls before the zoom buttons' do
    render_inline(described_class.new(title: 'Return', desktop_only: true)) do |frame|
      frame.with_controls { '<span class="hint">?</span>'.html_safe }
    end

    expect(page).to have_css('.hint + span.max-lg\:hidden [data-chart-zoom-target="maximizeBtn"]')
  end
end
