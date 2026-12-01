describe Ui::Message::Component, type: :component do
  it 'renders its slots' do
    render_inline(described_class.new) do |c|
      c.with_title { 'Not found' }
      c.with_body { 'The page does not exist.' }
      c.with_footer { 'Home' }
    end

    aggregate_failures do
      expect(page).to have_css('h1', text: 'Not found')
      expect(page).to have_text('The page does not exist.')
      expect(page).to have_text('Home')
    end
  end

  it 'leaves out an empty slot' do
    render_inline(described_class.new) { |c| c.with_title { 'Error' } }

    expect(page).to have_no_css('.mt-10')
  end

  it 'draws a named icon in a circle, with the content of its block' do
    render_inline(described_class.new) do |c|
      c.with_icon(name: 'lock') { '<span class="count">3</span>'.html_safe }
      c.with_title { 'Locked' }
    end

    expect(page).to have_css('.relative > .rounded-full.bg-selected:has(svg) + .count', text: '3')
  end
end
