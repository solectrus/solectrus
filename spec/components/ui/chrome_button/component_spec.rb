describe Ui::ChromeButton::Component, type: :component do
  it 'renders a link with its label as the tooltip' do
    render_inline(described_class.new(label: 'Settings', href: '/settings')) { 'G' }

    link = page.find('a[href="/settings"]', text: 'G')

    expect(link['aria-label']).to eq('Settings')
    expect(link['title']).to eq('Settings')
    expect(link['data-controller']).to eq('tooltip')
    expect(link[:class]).to include('focus-ring-chrome')
  end

  it 'renders a button, whose type and data the caller can set' do
    render_inline(described_class.new(label: 'Discard', type: 'reset', data: { action: 'form#reset' })) { 'X' }

    expect(page).to have_css('button[type="reset"][aria-label="Discard"][data-controller="tooltip"][data-action="form#reset"]')
  end

  it 'keeps the controller of the caller' do
    render_inline(described_class.new(label: 'News', href: '/news', data: { controller: 'tooltip modal-launcher' })) { 'N' }

    expect(page).to have_css('a[data-controller="tooltip modal-launcher"]')
  end

  it 'leaves the tooltip away with tooltip: false' do
    render_inline(described_class.new(label: 'Navigation', tooltip: false, aria: { expanded: 'false' })) { 'M' }

    button = page.find('button[type="button"][aria-label="Navigation"][aria-expanded="false"]')

    expect(button['title']).to be_nil
    expect(button['data-controller']).to be_nil
  end
end
