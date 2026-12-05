describe Ui::SideNav::Component, type: :component do
  let(:pages) do
    [
      { name: 'Cars', href: '/settings/cars' },
      { name: 'Places', href: '/settings/places', title: 'Visited places' },
    ]
  end
  let(:cars) { { name: 'Cars', href: '/settings/cars', icon: 'car', current: true, items: pages } }
  let(:system) { { name: 'System', href: '/settings/system', icon: 'gear', current: false } }
  let(:groups) { [[cars], [system]] }

  def render_nav(url = '/settings/places')
    with_request_url(url) { render_inline(described_class.new(groups:, label: 'Settings')) { 'Content' } }
  end

  it 'shows the sections below their name, beside the content' do
    render_nav

    aggregate_failures do
      expect(page).to have_css('nav[aria-labelledby] > h2', text: 'Settings')
      expect(page).to have_link('System', href: '/settings/system')
      expect(page).to have_text('Content')
    end
  end

  it 'shows the pages of the current section, marks the current page and heads the content with its title' do
    render_nav

    aggregate_failures do
      expect(page).to have_link('Places', href: '/settings/places') { it['aria-current'] == 'page' }
      expect(page).to have_link('Cars', href: '/settings/cars') { it['aria-current'] == 'true' }
      expect(page).to have_css('h1', text: 'Visited places')
    end
  end

  it 'marks a current section of one page as the page and heads the content with its name' do
    cars[:current] = false
    system[:current] = true
    render_nav('/settings/system')

    aggregate_failures do
      expect(page).to have_link('System') { it['aria-current'] == 'page' }
      expect(page).to have_no_link('Places')
      expect(page).to have_css('h1', text: 'System')
    end
  end

  it 'shows the actions in the head' do
    with_request_url('/settings/places') do
      render_inline(described_class.new(groups:, label: 'Settings')) do |nav|
        nav.with_actions { 'Save' }
        'Content'
      end
    end

    expect(page).to have_xpath('//h1/parent::div[contains(., "Save")]')
  end

  it 'links a section to its address on the desktop' do
    system[:desktop_href] = '/settings/system/summaries'
    render_nav

    expect(page).to have_link('System', href: '/settings/system/summaries')
  end
end
