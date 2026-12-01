describe Ui::Dot::Component, type: :component do
  it 'paints the strong amber on a light ground' do
    render_inline(described_class.new(tone: :attention))

    expect(page).to have_css('span.block.size-2\\.5.rounded-full.bg-attention-strong[aria-hidden="true"]', visible: :all)
  end

  it 'cuts the dot free on the bar, in the light amber' do
    render_inline(described_class.new(tone: :attention, cut_out: true, class: 'absolute'))

    expect(page).to have_css('span.absolute.bg-attention.ring-2.ring-chrome', visible: :all)
    expect(page).to have_no_css('.bg-attention-strong', visible: :all)
  end

  it 'stands behind a word' do
    render_inline(described_class.new(tone: :count, size: :small, inline: true))

    expect(page).to have_css('span.inline-block.align-middle.size-1\.5.bg-danger', visible: :all)
  end
end
