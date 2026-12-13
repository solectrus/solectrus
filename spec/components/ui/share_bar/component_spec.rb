describe Ui::ShareBar::Component, type: :component do
  let(:segments) { described_class.segments('bg-sensor-pv' => 62, 'bg-sensor-grid' => 38, 'bg-sensor-battery' => 0) }

  it 'gives each part its share and leaves out an empty part' do
    render_inline(described_class.new(segments:, size: :small, label: '62 % PV'))

    aggregate_failures do
      expect(page).to have_css('[role="img"][aria-label="62 % PV"].h-2')
      expect(page).to have_css('.bg-sensor-pv[style="flex: 62.0 1 0%"]')
      expect(page).to have_css('[data-ui--share-bar--component-target="segment"]', count: 2)
    end
  end

  # Flex grows with a sum below 1 would fill only a part of the bar
  it 'fills the whole bar with values below 1' do
    render_inline(described_class.new(segments: described_class.segments('bg-sensor-pv' => 0.3, 'bg-sensor-grid' => 0.1)))

    expect(page.all('[data-ui--share-bar--component-target="segment"]').pluck('style')).to eq(['flex: 75.0 1 0%', 'flex: 25.0 1 0%'])
  end

  # A large bar stands beside the tiles, a smaller one in a row or a tooltip
  it 'renders an empty track that pulses while the figures load' do
    render_inline(described_class.new(segments: [], pulse: true))
    expect(page).to have_css('[aria-hidden="true"].bg-tile.animate-pulse', visible: :all)

    render_inline(described_class.new(segments: [], size: :small))
    expect(page).to have_css('[aria-hidden="true"].bg-fill-strong', visible: :all)
  end

  it 'renders the forms of a label in a large bar' do
    render_inline(described_class.new(segments: [described_class::Segment.new(value: 1, css: 'bg-car-pv', labels: ['Long label', 'Short'])]))

    expect(page).to have_css('span[hidden]', text: 'Short', visible: :all)
  end
end
