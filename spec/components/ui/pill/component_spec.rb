describe Ui::Pill::Component, type: :component do
  it 'renders the content on a soft fill' do
    render_inline(described_class.new.with_content('Model 3'))

    expect(page).to have_css('span.bg-fill', text: 'Model 3')
  end

  it 'paints the attention tone amber' do
    render_inline(described_class.new(tone: :attention, title: 'Not assigned').with_content('?'))

    expect(page).to have_css('span.bg-attention[title="Not assigned"]', text: '?')
  end

  it 'puts the leading part before the content' do
    render_inline(described_class.new) do |pill|
      pill.with_leading { 'X' }
      'Zoe'
    end

    expect(page.find('span.bg-fill').text).to eq('XZoe')
  end
end
