describe Ui::StatTile::Component, type: :component do
  it 'renders the label below a large figure on a centered tile' do
    render_inline(described_class.new(label: 'COP').with_content('3.4'))

    expect(page).to have_css('.ui-tile.items-center > .text-headline.md\:text-title-2 + .ui-caption', text: 'COP')
  end

  it 'puts a small figure below its label, with a note' do
    render_inline(described_class.new(label: 'Payback', size: :small)) do |tile|
      tile.with_note { 'in 7 years' }
      '2031'
    end

    aggregate_failures do
      expect(page).to have_css('.ui-tile > .ui-caption + .text-headline.font-semibold', text: '2031')
      expect(page).to have_css('.text-footnote', text: 'in 7 years')
    end
  end
end
