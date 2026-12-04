describe Ui::SegmentedControl::Component, type: :component do
  before do
    render_inline(
      described_class.new(
        label: 'Kinds',
        items: [
          { name: 'Wallbox', href: '/wallbox', current: true },
          { name: 'Offsite', href: '/offsite', current: false },
        ],
      ),
    )
  end

  it 'renders a link for each segment and marks the current one' do
    aggregate_failures do
      expect(page).to have_css('nav[aria-label="Kinds"] a', count: 2)
      expect(page).to have_link('Wallbox', href: '/wallbox')
      expect(page.find_link('Wallbox')['aria-current']).to eq('page')
      expect(page.find_link('Offsite')['aria-current']).to be_nil
    end
  end

  it 'renders the icon of an item before its name' do
    render_inline(described_class.new(label: 'Lists', items: [{ name: 'Places', icon: 'location-dot', href: '/places', current: true }]))

    expect(page).to have_css('a[href="/places"] svg[data-icon="location-dot"]')
  end

  it 'renders an item with params as a button of a form' do
    items = [
      { name: 'DE', href: '/locale', params: { locale: :de }, current: true },
      { name: 'EN', href: '/locale', params: { locale: :en } },
    ]
    render_inline(described_class.new(label: 'Language', size: :small, items:))

    aggregate_failures do
      expect(page).to have_css('nav[data-controller="segment-slide"] form[action="/locale"] input[name="_method"][value="patch"]', visible: :all)
      expect(page).to have_button('DE', disabled: true)
      expect(page).to have_css('input[name="locale"][value="en"]', visible: :all)
    end
  end
end
