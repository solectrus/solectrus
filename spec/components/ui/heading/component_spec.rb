describe Ui::Heading::Component, type: :component do
  it 'renders the title of a page' do
    render_inline(described_class.new.with_content('Charging sessions'))

    expect(page).to have_css('h1.text-title', text: 'Charging sessions')
  end

  it 'renders the title of a section and a label' do
    render_inline(described_class.new(level: :section).with_content('Comparison'))
    expect(page).to have_css('h2.text-title-2', text: 'Comparison')

    render_inline(described_class.new(level: :label, tag: :div).with_content('Tariffs'))
    expect(page).to have_css('div.ui-caption', text: 'Tariffs')
  end

  it 'renders the title of a subsection' do
    render_inline(described_class.new(level: :subsection).with_content('How it works'))

    expect(page).to have_css('h3.text-headline.font-semibold', text: 'How it works')
  end
end
